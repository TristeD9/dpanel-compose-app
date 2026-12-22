# DCompose

基于 Flutter + Material 3 开发的 [DPanel](https://github.com/donknap/dpanel) 独立 Android 客户端，聚焦手机端高频 Docker 运维场景（**Compose 编排 · 容器管理 · 镜像管理 · 多服务器切换**），直接对接 DPanel 原生 HTTP API 与 WebSocket，无需改动服务端。

## 界面与美学

- **「宋瓷雅韵」三页面区分配色**：
  - **Compose（青花霁蓝）**：浅青瓷底色与青花蓝主调，搭配翠绿（运行中）、暖赭黄（已停止）、素胚暖灰（未部署）、朱砂红（异常）四态卡片区分。
  - **容器（汝窑竹青）**：双列紧凑看板布局，状态分组排序（运行中 → 已暂停 → 异常 → 已停止），筛选胶囊直接内嵌计数。
  - **镜像（紫砂赭石）**：宣纸暖底与双色磁盘空间占用条（使用中 vs 可清理），一目了然。
- **液态玻璃底部导航栏**：悬浮毛玻璃 + 动态折射高光，高亮色随当前页面自动切换。
- **浅色 / 深色模式自适应**：针对深色模式独立调校暗瓷配色，支持窄屏与大字号防溢出。

## 核心功能

### 1. Compose 编排管理
- **极速新建**：自动识别剪贴板中的 `docker-compose.yml`、Raw YAML 链接或 Git 仓库地址并一键导入；支持空白创建与远程 URL/Git 拉取。
- **移动端 YAML & `.env` 编辑器**：
  - YAML 语法高亮、行号、实时端侧语法校验与服务解析。
  - 键盘上方代码辅助栏（`2格`、`退格`、`: `、`- `、`""`、`${}`、全选浮动菜单、撤销/重做）。
  - `.env` 支持**可视化表单**与**纯文本**双模式，自动提取 YAML 中的 `${VAR}` / `${VAR:-default}` 并脱敏展示敏感项。
- **可靠部署与全生命周期控制**：
  - 支持「不拉取 / 面板拉取 / 命令拉取」三种镜像拉取策略，并兼容指定服务部署与失败自动回滚（`backupId`）。
  - 启停、重启与销毁直走 Docker SDK 链路，规避 `io: read/write on closed pipe` 错误；销毁弹窗明确区分容器删除、任务记录删除与宿主机配置目录联动清理。

### 2. 容器管理（双列看板）
- 状态分组排序、关键词搜索与一键清理已停止容器。
- 单卡一键启停、快捷日志入口与完整详情页（端口直达、网络 IP、目录挂载、敏感环境变量自动掩码、重启策略等）。
- **实时资源监控**：CPU、内存、网络 I/O、磁盘读写实时展示（WebSocket 实时流 + HTTP 轮询自动兜底）。
- **实时容器日志**：支持流式追加、时间戳开关、行数切换、暂停/复制，并内置历史日志快照兜底。
- **交互式终端**：在运行中容器的卡片菜单或详情页打开，默认使用 `/bin/sh`，右上角可新建 Bash 或 Ash 会话。支持方向键、Tab、Esc、Ctrl+C 与复制粘贴。需要镜像内有对应的 Shell，反向代理需支持 WebSocket。离开页面将断开会话。

### 3. 镜像管理
- 镜像体积/时间/名称排序、使用状态筛选、批量多选删除与一键清理未使用镜像。
- 支持在线搜索镜像与指定平台拉取，展示分层下载实时进度。
- 镜像详情页支持 Tag 增删管理、拉取更新与**一键基于此镜像生成 Compose 模板**。

### 4. 安全登录与多实例管理
- 账号密码一次登录，兼容 DPanel **安全入口**、**2FA 双因素认证**与**自签名 HTTPS 证书**。
- 凭据通过 Android Keystore（`flutter_secure_storage`）加密保存，服务端重启导致 JWT 失效时自动静默重登。
- 支持多 DPanel 服务器与多 Docker 环境毛玻璃弹窗无缝切换。

## 项目结构

```text
lib/
├── core/
│   ├── models/        # Compose、容器、镜像、服务器模型与解析
│   ├── network/       # Dio API 客户端（JWT 静默重登、AuthorizationFd 注入）
│   ├── providers/     # Riverpod 全局会话、设置与客户端状态
│   ├── router/        # GoRouter 路由与液态玻璃底部 Tab 栏
│   ├── storage/       # Keystore 安全存储与偏好设置
│   ├── theme/         # 宋瓷雅韵多页配色系统（Light / Dark）
│   └── ws/            # DPanel WebSocket 通知与进度通道服务
└── features/
    ├── compose/       # Compose 列表、详情、剪贴板嗅探与快速操作
    ├── container/     # 双列容器看板、详情实时监控与容器日志
    ├── editor/        # YAML 高亮编辑器与 .env 可视化表单
    ├── image/         # 镜像列表、空间占用条、拉取搜索与详情
    ├── logs/          # Compose 实时日志与部署进度弹窗
    └── server/        # 服务器连接登录与偏好设置
```

## 本地构建与测试

环境要求：Flutter SDK（Dart `^3.12`）+ Android SDK。

```bash
# 1. 安装依赖
flutter pub get

# 2. 静态分析与单元测试（含 320px + 1.3x 窄屏防溢出校验）
dart analyze
flutter test

# 3. 编译 Android arm64 正式版 APK
flutter build apk --release --target-platform android-arm64
```

> 首次在 Windows 本地编译若提示 Android SDK 许可未同意，请先执行 `flutter doctor --android-licenses`。

## 致谢

- 服务端面板：[donknap/dpanel](https://github.com/donknap/dpanel)

## License

MIT License — 详见 [LICENSE](LICENSE)。
