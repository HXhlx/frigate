# 2026-11-25 Flutter 本地感知服务：引擎与事件 spec

工作树 `D:/project/audio/cochlearimplant_flutter-frigate`（分支 `flutter-perception`，
基点 `3bca9b8`）。纯 Dart 复刻 Frigate 感知引擎，不依赖 hx-ARB33P 远程服务、不依赖
Python/OpenCV。面板另开 spec（依赖本 spec 的事件/API 模型）。

**包位置**：工作树子目录 `flutter_perception/` 为独立 Dart 包（`pubspec.yaml`、
`lib/`、`test/`），与上游 Python 树并存、Python 部分零改动。主 App 以 path 依赖引用。
根目录 `web/` 已是 React 前端，故 Flutter 包不进根目录。

## 1. 目标与非目标

### 目标
- 本机采集（RTSP/本地视频文件/Android 内置摄像头）→ 运动门控 → 本地 ONNX 物体检测
  → 事件落库 → 保留清理。语义描述经现有 `VideoService`（千问）可选附加。
- API 与事件模型对齐 Frigate：`SeverityEnum{alert,detection}`、`ReviewSegment`
  字段集、`thumb` 快照、事件对象列表。
- 三平台：Windows(RTSP/文件)、Android(内置摄像头)、本地文件回放。
- 接现有 `omi_frigate_bridge.py` 契约（Dart 引擎是实现 `OmiEventSink` 的一端）。

### 非目标（本 spec 不做）
- Web/Flutter 面板（第二个 spec）。
- MQTT/ZMQ/HA 集成、Frighthouse 硬件(TensorRT/Coral/Hailo)、Frigate+ 云。
- 网页端 WebRTC/MSE 播流第一步（面板 spec 范畴）。

## 2. 架构

```
┌ 采集层  FFmpeg 子进程(RTSP/文件) │ Android Camera2 {capture_profile 复用}
│         → 帧流 → 带时间戳帧
├ 感知引擎 运动门控(纯 Dart 帧差分) → ONNX 本地检测(ssdlite_mobilenet_v2)
│          → 检测对象 ≥ 阈值 → 事件事件起始 → 片段累积 → 事件结束
│          → (可选) 片段封装 mp4 → VideoService 千问语义 → ReviewEvent.description
├ 事件层  SQLite ReviewSegment + Recordings 表(Frigate 模型字段) → 保留清理
└ API层   本机 HTTP/REST(读事件、thumbs、录像) 供面板/App 消费    [面板 spec 细化]
```

### 模块划分（`lib/` 下，纯 Dart 包 `fl_frigate`）
- `lib/src/capture/` — 帧源抽象：`FrameSource`(tick→Frame)、`FfmpegFrameSource`、
  `AndroidCameraFrameSource`、`FileFrameSource`。统一 `Frame{rgb,bgr,width,height,ts,frameIndex}`。
- `lib/src/motion/` — `MotionGate`（帧差分、阈值、面积门控，镜像 `frigate/motion/improved_motion.py`
  语义）。
- `lib/src/detect/` — `ObjectDetector` 接口 + `OnnxDetector`（onnxruntime 插件）+ `SsdSim`。
  默认 `ssdlite_mobilenet_v2` ONNX，启动时下载到 model cache；labelmap COCO 91/80。
  `Detection{label,score,ymin,xmin,ymax,xmax}`。
- `lib/src/track/` — `CentroidTracker`（镜像 frigate `track/centroid_tracker.py`）。
- `lib/src/events/` — 事件状态机：门控启动→持续检测→超时结束→`ReviewEvent`。
- `lib/src/archive/` — SQLite（表 `review_segment`、`event`、`recordings`，字段对齐
  Frigate `models.py`）+ thumb 快照 jpeg + 保留清理。
- `lib/src/perception_service.dart` — 编排：接 camera 与 recorder、路由事件。
- `lib/src/sink.dart` — `OmiEventSink`/`NullSink` 移植，Dart 侧实现契约。

### 关键取舍
1. **检测降级链**：`OnnxDetector` 初始化失败（模型/运行时不可用）→ 纯运动门控 + 事件仅
   `detection/无 objects`，可选附千问描述。不阻断采集。
2. **onnxruntime 包**：`onnxruntime` 1.4.1（ffi，Android/iOS/Windows/Linux 官方插件）。
   弃用 `flutter_onnxruntime`（版本旧、web 非目标是多余面）。
3. **模型资产**：默认模型镜像 Frigate——`ssdlite_mobilenet_v2`。运行时下载（Frigate
   model hash/下载纪律），本地缓存目录 `model_cache/`。模型缺失→降级链。
4. **门控粒度**：实时门控事件（快）为默认；周期摘要（后台定时抓拍→千问→Rewind）由
   App 侧周期任务组合，本引擎暴露 `captureThumb`/`describeClip`。**两者都要**满足。

## 3. 数据模型（对齐 Frigate `models.py`）

- `ReviewSegment`: `id, camera, start_time, end_time, severity, thumb_path, data(json)`
  - `data`: `{objects:[label,...], labels:[...], description?}`
- `Event`: 事件明细（检测对象、boxes、起始触发器）。
- `Recordings`: `id, camera, path, start_time, end_time, frame_count, ...`
- Thumb：事件起始快照 jpeg；snapshot 含检测框（复刻 hx-ARB33P 已验证的
  `has_snapshot=True` + 绿色框行为）。

## 4. 错误处理
- FFmpeg 退出/源断开 → `FrameSource` 抛 `SourceException` → 感知服务日志 + 重连退避
  （镜像 frigate 重连纪律）。
- 模型下载失败 → 降级链（见取舍 3），可读中文状态。
- 保留清理失败 → 保留元数据下次重试（复用 `ObserverMediaStore._deleteRows` 纪律）。

## 5. 测试（每个核心件一个 runnable check）
- `motion`: 合成帧（含/无移动块）→ 门控开/关。
- `detect`: 样例图跑 `OnnxDetector` → 断言输出 label/box 合理；模型缺失→降级。
- `track`: 合成对象序列 → centroid 跟踪 id 稳定。
- `events`: 门控→事件开始→结束→`ReviewEvent` 字段正确。
- `archive`: 落库→查询→保留清理删除过期行+文件。
- `perception_service`: debug mp4 回放→检测事件落库全程（复刻 hx-ARB33P 的
  person 事件闭环验证）。

命令：`flutter analyze && flutter test`。

## 6. 交付顺序
1. 本 spec（引擎+事件+存档）验收通过
2. 面板 spec：Frigate 页面集全量复刻（Live/Events/Review/Recording/Explore/MotionSearch/
   Replay/Settings/ConfigEditor/System/ClassificationModel/FaceLibrary/Exports），
   底层 WebRTC/MSE 播流 + ws 订阅 + SQLite 分页

## 7. 验收
- Windows + debug mp4：运动→检测 person/car/bicycle→事件落库→thumb 带框→保留清理。
- RTSP 摄像头：连续采集稳定、事件持续落库（对齐 hx-ARB33P 7+ 条结果）。
- Android：内置摄像头经 capture_profile 采集→检测→事件。
- 全离线：无云密钥时检测+事件+存档全链路通（千问仅作可选描述）。