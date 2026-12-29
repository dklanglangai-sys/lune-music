# Lune · LocalMusic

> **Feel the music. Live the moment.**

Lune 是一款以「本地优先、安静播放」为核心的高端沉浸式 Flutter 本地音乐播放器：深色深空黑 / 浅色珍珠白双主题、月光紫品牌色；支持本地音乐扫描与导入、专辑 / 歌手分类与多维度排序、歌词解析与多种歌词动画、SQLite 持久化、歌曲缓存、MusicFree 插件与 LXMUSIC 自定义源聚合搜索、在线解析播放、歌单与单曲分享、下载与歌词同步、一起听、均衡器、听歌统计、Android MediaSession 通知栏与桌面小组件；另附带一个可选的 **Java + Spring Boot + MySQL** 伴生服务（歌单分享 / 一起听房间）。

- 应用名：**LuneMusic**（界面显示 Lune）· 包名 `com.lune.music` · 当前版本 `5.0.0`（`pubspec.yaml`：`5.0.0+1000000001`）
- 技术栈：Flutter 3.27.4 / Dart 3.6 · Provider · SQLite（sqflite）· just_audio · audio_session · flutter_js（QuickJS）
- 详细功能文档：[`docs/功能说明.md`](docs/功能说明.md)
- 伴生服务文档：[`server/README.md`](server/README.md)

> 说明：App **不内置任何音源、示例歌曲或演示歌单**。本地音乐需自行导入 / 扫描；在线搜索与播放需自行在「设置 → 数据源管理」导入 MusicFree 插件或 LXMUSIC 源。所有曲库、歌单、收藏、统计均保存在本机 SQLite（`lune.db`），不联网也能完整使用本地功能。

---

## 一、功能一览

| 模块 | 说明 |
| --- | --- |
| 首页 | 品牌头部 + 可滑动封面轮播 Hero（圆点指示）、四格数据概览、最近播放、我的歌单、热门推荐、最近添加 |
| 搜索 | 本地优先 + 多在线音源并发聚合（380ms 防抖）、搜索历史（最近 3 条）、热门搜索卡片、结果按「本地歌曲 / 各音源 / 全部」筛选、失败重试与分页 |
| 本地音乐 | 导入 / 扫描、搜索、歌曲 / 专辑 / 歌手分类、10 种歌曲排序 / 3 种专辑排序 / 2 种歌手排序、批量收藏、下拉刷新、深色沉浸式界面 |
| 播放页 | 封面 + 歌词双页（左滑进歌词、右滑返回封面）、沉浸式背景、收藏 / 下载 / 队列 / 更多 / 分享、进度与时间、上一首 / 播放暂停 / 下一首 |
| 播放队列 | 左侧滑出全宽圆角面板：当前播放进度、四种播放模式（顺序 / 列表循环 / 单曲循环 / 随机）、黑名单、清空队列、当前行高亮、内嵌迷你播放器 |
| 迷你播放器 | 全局常驻，4 种样式（经典底栏 / 玻璃悬浮 / 霓虹沉浸 / 极简胶囊）可在设置切换，均含队列 · 上一首 · 播放暂停 · 下一首与进度条 |
| 我的 | LuneMusic 品牌卡、听歌统计（日 / 月 / 年切换 + 趋势图）、听歌排行榜、均衡器 / 定时关闭 / 在线服务 / 下载管理 / 我喜欢的音乐 / 最近播放 / 设置中心 |
| 歌词 | LRC / 翻译解析、9 种动画样式、手动滑动 3 秒后恢复跟随 |
| 下载 | 下载目录可配置、下载音频同时保存同名 `.lrc`、独立下载记录页、公共目录权限引导 |
| 分享 | 歌单分享（服务器优先，失败导出 `.lune / .m3u8 / .txt` 或离线链接）、单曲分享（`lune://track/...` 链接可直接播放，或发送音频文件）、Android 原生分享面板直发微信 / QQ |
| 在线能力 | 服务器歌单分享、一起听房间、LXMUSIC / MusicFree 双数据源、歌词与封面解析 |
| 系统集成 | Android MediaSession 通知栏（播放 / 关闭 / 收藏）、桌面小组件 3 套布局与自定义尺寸、主页返回键后台保活、手势导航（首页左滑搜索 / 右滑队列等） |
| 其他 | 主题模式（跟随系统 / 浅色 / 深色，默认深色）+ 6 种主题色、播放方式、队列重复歌曲策略、音频焦点冲突策略、黑名单、桌面主控件二级设置页 |

---

## 二、仓库结构

```
LocalMusic/
├─ lib/                    Flutter 客户端源码
│  ├─ screens/             页面（首页 / 搜索 / 我的 / 本地音乐 / 播放页 / 歌单 / 设置 …）
│  ├─ widgets/             公共组件（迷你播放器 / 队列抽屉 / 封面 / 通用按钮 …）
│  ├─ services/            控制器与服务（播放器、曲库、SQLite、缓存、下载、统计、分享 …）
│  ├─ models/              数据模型与设置项
│  ├─ theme/               设计 Token（颜色 / 字体 / 阴影 / 主题构建）
│  └─ utils/               歌词解析、歌单编解码、格式化等工具
├─ android/                Android 原生（MediaSession、桌面小组件、分享、保活）
├─ test/                   单元与组件测试
├─ docs/                   功能说明文档与截图（docs/功能说明.md、docs/screenshots/）
├─ server/                 可选伴生服务（Spring Boot 3.3 + MySQL 8）
├─ .workflow/build-apk.yml Gitee Go 流水线：推送自动构建 Release APK
├─ pubspec.yaml            依赖与版本号
└─ dist/                   本地构建产物输出目录（不提交，见 .gitignore）
```

---

## 三、环境要求

| 工具 | 版本 |
| --- | --- |
| Flutter | 3.27.4（stable，Dart 3.6.2） |
| Android SDK | compileSdk 35、minSdk 21，建议安装 build-tools 34.0.0 / 35.0.0 |
| JDK | 17（Android Gradle Plugin 需要） |
| （可选）伴生服务 | JDK 17、Maven 3.6+、MySQL 8.0 |

---

## 四、本地运行与打包

```bash
# 1. 拉取代码
git clone https://gitee.com/chenmingxiang/lune-music.git
cd lune-music

# 2. 安装依赖
flutter pub get

# 3. 连接 Android 设备 / 模拟器运行
flutter run

# 4. 构建 Release 通用 APK
flutter build apk --release
# 产物：build/app/outputs/apk/release/app-release.apk
# （Flutter 同时会复制一份到 build/app/outputs/flutter-apk/app-release.apk）

# 5. 需要分 ABI 包时
flutter build apk --release --split-per-abi
```

- 构建产物统一放在 `build/app/outputs/apk/release/app-release.apk`，需要分发时复制到 `dist/`（如 `dist/lune-music-<版本>-universal.apk`）。
- 当前 Release 包使用项目默认的 debug 签名（`android/app/build.gradle` 中 `signingConfig = signingConfigs.debug`），可直接安装体验；正式发布请替换为自己的 release keystore。
- **版本号规则**：`pubspec.yaml` 的 `version: 5.0.0+1000000001` 中，`5.0.0` 是显示版本名，`1000000001` 是 Android `versionCode`。升级安装时系统只比较 `versionCode`，它必须比已安装版本更大，否则会提示「已安装更高版本」而无法覆盖安装。

### 测试与静态分析

```bash
flutter analyze     # 期望 0 error / 0 warning
flutter test        # 107 项单元与组件测试
```

---

## 五、权限与数据说明

- 存储 / 音频权限：Android 13+ 申请 `READ_MEDIA_AUDIO`；下载到公共目录时按系统要求申请 `MANAGE_EXTERNAL_STORAGE` 并给出设置引导。
- 通知权限：Android 13+ 首次播放时申请，用于 MediaSession 播放通知，可在设置中关闭。
- 本地数据：曲库、歌单、收藏、搜索历史、播放统计、设置均写入应用私有目录下的 SQLite 数据库 `lune.db`；旧版 `library.json / settings.json` 仅在首次启动时一次性迁移。
- 网络：仅在使用在线搜索、在线播放、分享、一起听、推荐时访问对应数据源或你配置的伴生服务；不收集、不上传本地曲库信息。

---

## 六、Gitee Go 流水线：推送自动构建 APK

仓库已内置流水线配置 [`.workflow/build-apk.yml`](.workflow/build-apk.yml)：推送 `master` 分支后自动在云端安装 Flutter 3.27.4 与 Android SDK，执行 `flutter build apk --release`，并把 `app-release.apk` 作为构建制品上传。

### 首次开启步骤

1. 打开 Gitee 仓库页面 → 顶部「**流水线**」（Gitee Go），按提示开通（需要实名认证并绑定手机号；免费额度为每月 1000 核分，2C4G 约 500 分钟）。
2. 在流水线页面选择仓库中的 `.workflow/build-apk.yml` 创建流水线（或新建流水线后引用该 YAML），保存并启用。
3. 之后每次 `git push` 到 `master` 会自动触发；也可以在流水线页面手动点击「运行」。
4. 构建完成后，在流水线详情的「**制品**」页下载 `lune-music-apk`（即 `app-release.apk`）。

### 流水线做了什么

| 步骤 | 内容 |
| --- | --- |
| 环境 | 借 `build@maven` 插件（JDK 17）作为执行壳，安装 `unzip wget xz git` |
| Flutter | 从国内镜像下载 Flutter 3.27.4 stable 并解压到 `$HOME/flutter` |
| Android SDK | 下载 commandline-tools，接受许可并安装 `platform-tools`、`platforms;android-35`、`build-tools;34.0.0 / 35.0.0` |
| 构建 | `flutter pub get` → `flutter build apk --release` → 复制 `app-release.apk` 为 `lune-music-release.apk` |
| 制品 | 通过 `publish@general_artifacts` 上传 `lune-music-release.apk` |

### 注意事项

- 首次构建需要下载 Flutter / Android SDK / Gradle 依赖，耗时较长（约 10–20 分钟）；Gitee Go 每个 stage 是独立容器，因此「装环境 + 编译」全部放在同一个 step 内。
- 若你的网络访问 `dl.google.com` 较慢，可把 `build-apk.yml` 中 Android SDK 的下载地址替换为国内镜像（如 `https://mirrors.cloud.tencent.com/AndroidSDK/`）。
- 流水线里使用的是 debug 签名，产物可直接安装；如需正式签名，请在 Gitee Go 的「变量设置」中配置 keystore（Base64）与密码，并在构建命令中写入 `key.properties` 后调整 `android/app/build.gradle` 的 `signingConfigs`。
- 仓库内 `.workflow/` 目录名与文件名不要修改，否则 Gitee Go 不会识别。

---

## 七、伴生服务（可选）

```bash
cd server
mvn test                       # 集成测试（使用独立库 lune_music_test）
mvn -DskipTests package
java -jar target/lune-music-server-1.2.0.jar
```

- Java 17 + Spring Boot 3.3.4 + MySQL 8；默认端口 `8080`，可用环境变量 `SERVER_PORT`、`DB_URL`、`DB_USERNAME`、`DB_PASSWORD` 覆盖。
- 手机连接：真机用 `http://<电脑局域网 IP>:8080`，Android 模拟器用 `http://10.0.2.2:8080`，或 `adb reverse tcp:8080 tcp:8080` 后使用 `http://127.0.0.1:8080`。
- 接口与权限矩阵详见 [`server/README.md`](server/README.md)。不启动服务、不配置地址时，Lune 的全部本地功能照常可用。

---

## 八、版本记录

### 5.0.0
- 修复播放队列：顶部播放方式图标与四模式按钮（顺序播放 / 列表循环 / 单曲循环 / 随机播放）不同步；顶部圆钮改为动态图标并支持点击循环切换（顺序 → 列表循环 → 单曲循环 → 随机 → 顺序）。
- 修复「我的 → 最近播放」面板内展开 / 收起无反应的问题（改为独立面板组件，即时生效）；最近播放改为**按天记录**：同一首歌当天重复播放只保留一条并刷新时间，不同日期各自保留，面板内按「今天 / 昨天 / 日期」分组显示。
- 重新整理 README，新增 Gitee Go 自动构建 APK 流水线（`.workflow/build-apk.yml`）。

### 4.0.0
- 按参考图重做首页（封面轮播 Hero、四格概览、竖条区块标题、柔和渐变歌单卡）、播放队列（全宽顶部圆角面板、四模式操作条、当前行高亮、双底部按钮、内嵌迷你播放器）、搜索页（胶囊搜索框、历史、热门搜索、结果筛选胶囊）、我的页（淡紫品牌卡、统计卡、听歌排行榜、快捷列表）；底部导航改为品牌下划线指示。

### 3.0.0
- 浅色主题升级为珍珠白体系；迷你播放器轻量化重做（默认玻璃悬浮样式）；播放队列重做；首页、搜索、我的页按参考图细化。

### 2.0.0
- Lune 2.0 品牌视觉：深空黑 + 月光紫 / 银蓝，默认深色主题，收敛发光与渐变；首页、播放页、本地音乐、迷你播放器统一色板。

### 1.4.0 – 1.9.0
- SQLite 全面替代 JSON 持久化、歌曲缓存（默认 1GB）、歌词同步下载、独立下载记录页、搜索历史、本地音乐页沉浸式改版、单曲分享（`lune://track/...`）、歌单文件直发微信 / QQ、统一手势导航、播放队列去重策略、桌面小组件多布局 / 尺寸 / 控件缩放、后台保活、启动自动播放开关、9 种歌词动画与手动选中防回顶。

更早版本与逐项实现细节见 [`docs/功能说明.md`](docs/功能说明.md)。

---

## 九、已知限制

- 状态栏播放信息依赖 Android 原生 MediaSession + MediaStyle 通知；未使用前台服务，系统强杀进程后通知会消失。
- 桌面小组件依赖启动器支持 `requestPinAppWidget`（Android 8.0+），旧启动器需在桌面长按 → 小组件 → LuneMusic 手动添加。
- 一起听为轮询同步模型（房主心跳 2 秒、成员轮询 1.2 秒），适合自建小规模使用；本地歌曲不会跨设备传输，对方设备会跳过并提示失败。
- 分享的是歌单快照（标题、简介与歌曲元信息），不包含本地音频与歌词；单曲分享链接是否可直接播放取决于音源是否仍可用。
- 第三方音源上游接口可能不稳定，失败时会显示原因且不会无限重试；封面 CDN 加载失败时自动回退为渐变封面。
- Web 端因 `flutter_js` 无 Web 实现暂不支持；Windows / macOS / Linux 桌面端未做正式验证，以 Android 为主要目标平台。

---

## 十、License

本项目基于 [`LICENSE`](LICENSE) 开源，仅供学习与个人使用；音乐版权归各版权方所有，请勿用于商业分发。
