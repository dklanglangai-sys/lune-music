# Lune · LocalMusic

> **Feel the music. Live the moment.**

Lune 是一款以「本地优先、安静播放」为核心的高端沉浸式 Flutter 本地音乐播放器：深色深空黑 / 浅色珍珠白双主题、月光紫品牌色；支持本地音乐扫描与导入、专辑 / 歌手分类与多维度排序、歌词解析与多种歌词动画、SQLite 持久化、歌曲缓存、MusicFree 插件与 LXMUSIC 自定义源聚合搜索、在线解析播放、歌单与单曲分享、下载与歌词同步、一起听、均衡器、听歌统计、Android MediaSession 通知栏与桌面小组件；另附带一个可选的 **Java + Spring Boot + MySQL** 伴生服务（歌单分享 / 一起听房间）。

- 应用名：**LuneMusic**（界面显示 Lune）· 包名 `com.lune.music` · 当前版本 `5.0.0`（`pubspec.yaml`：`5.1.0+1000000002`）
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
├─ .github/workflows/     GitHub Actions：推送 / 打 tag 自动构建 Release APK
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
git clone https://github.com/dklanglangai-sys/lune-music.git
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
- 当前 Release 包使用仓库内固定的签名文件 `android/app/lune-release.keystore`（由本地默认 debug keystore 复制而来，`android/app/build.gradle` 中 `signingConfigs.release` 指向它），本地与 GitHub Actions 打出的包证书一致（SHA-256 `B1:85:70:84:…:97:32`），可互相覆盖安装；正式发布请替换为自己的 release keystore。
- **版本号规则**：`pubspec.yaml` 的 `version: 5.0.0+1000000001` 中，`5.0.0` 是显示版本名，`1000000001` 是 Android `versionCode`。升级安装时系统只比较 `versionCode`，它必须比已安装版本更大，否则会提示「已安装更高版本」而无法覆盖安装。

### 测试与静态分析

```bash
flutter analyze     # 期望 0 error / 0 warning
flutter test        # 116 项单元与组件测试
```

---

## 五、权限与数据说明

- 存储 / 音频权限：Android 13+ 申请 `READ_MEDIA_AUDIO`；下载到公共目录时按系统要求申请 `MANAGE_EXTERNAL_STORAGE` 并给出设置引导。
- 通知权限：Android 13+ 首次播放时申请，用于 MediaSession 播放通知，可在设置中关闭。
- 本地数据：曲库、歌单、收藏、搜索历史、播放统计、设置均写入应用私有目录下的 SQLite 数据库 `lune.db`；旧版 `library.json / settings.json` 仅在首次启动时一次性迁移。
- 网络：仅在使用在线搜索、在线播放、分享、一起听、推荐时访问对应数据源或你配置的伴生服务；不收集、不上传本地曲库信息。

---

## 六、GitHub Actions 流水线：推送自动构建 APK

仓库已内置工作流 [`.github/workflows/build-apk.yml`](.github/workflows/build-apk.yml)：向 `master` 推送、提交 Pull Request、打 `v*` 标签或手动触发时，自动在 GitHub 的 Ubuntu 运行器上执行 `flutter analyze`、`flutter test`、`flutter build apk --release`，并把 APK 作为构建产物上传。

### 如何拿到 APK

1. **方式一（推荐，任意一次构建）**：打开仓库页面 →「**Actions**」→ 选择最新一次 `Build Android APK` 运行 → 页面底部「**Artifacts**」下载 `lune-music-apk`，解压后即 `lune-music-release.apk`。
2. **方式二（发版，自动创建 Release）**：推送一个版本标签，例如：
   ```bash
   git tag v5.0.0
   git push origin v5.0.0
   ```
   工作流会自动构建并把 `lune-music-release.apk` 附加到同名的 GitHub Release（仓库「Releases」页可直接下载）。
3. **方式三（手动触发）**：Actions → `Build Android APK` →「Run workflow」选择分支运行，无需改代码即可重新出包。

### 工作流做了什么

| 步骤 | 内容 |
| --- | --- |
| 环境 | `ubuntu-latest` + Temurin JDK 17 + `subosito/flutter-action` 安装 Flutter 3.27.4（stable，带缓存） |
| Android SDK | 接受许可并确保 `platforms;android-35`、`build-tools;34.0.0 / 35.0.0` 已安装（GitHub 运行器自带 Android SDK） |
| 校验 | `flutter pub get` → `flutter analyze --no-fatal-infos`（error / warning 才失败）→ `flutter test`（任一失败则不出包，保证产物可用） |
| 构建 | `flutter build apk --release` → 复制为 `dist/lune-music-release.apk` |
| 产物 | `actions/upload-artifact@v4` 上传 `lune-music-apk`；标签构建时由 `softprops/action-gh-release@v2` 附加到 Release |

### 注意事项

- 仓库需要启用 Actions（公开仓库免费；私有仓库消耗账户的 Actions 分钟数）。若在 Fork 的仓库里运行，请在自己的仓库页面开启 Actions。
- 首次运行需要下载 Flutter SDK 与 Gradle 依赖，约 5–10 分钟；之后有缓存会快很多。
- 工作流与本地共用仓库内固定的签名 `android/app/lune-release.keystore`（证书指纹会在构建日志的 `Verify APK signing certificate` 步骤打印，应为 `b1857084…78fd9732`），因此 CI 产物与本地 5.0.0 及之后的包签名一致，可以直接覆盖安装；若更换为正式签名，请把 keystore 放到 GitHub Secrets（如 `KEYSTORE_BASE64`、`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`），在工作流中解码生成 `key.properties` 并配置 `android/app/build.gradle` 的 `signingConfigs.release`，注意更换签名后旧版本需卸载一次才能安装。
- 构建出的版本号取自 `pubspec.yaml` 的 `version:`，发版前记得同时提高 `versionName` 与 `versionCode`（如 `5.1.0+1000000002`）。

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

### 5.1.0
- **外部音乐源加载超时与重试**：新增「设置 → 播放 → 等待加载秒数」（默认 30 秒，可 5–180 秒自定义，预设 10/15/20/30/45/60/90/120 + 自定义输入）与「加载超时自动重试」开关（默认开启，超时自动重试一次）。播放页加载时实时显示「正在加载音源… Xs / 最多等待 N 秒」或「加载超时，正在自动重试…」；失败后给出明确超时提示（含当前等待秒数与调整入口），可点击「重试一次」，也可再次点同一首歌重新加载恢复。
- **下载进度与下载管理**：下载任务支持实时进度条、下载速度、已下载 / 总大小与状态（等待中 / 解析音源 / 下载中 / 已暂停 / 已完成 / 失败 / 已取消）；最多同时下载 2 个任务，其余自动排队；支持暂停、继续、重试、取消与删除记录；下载管理页分「进行中 / 失败与已取消 / 已完成」三区，我的页「下载管理」直达该页。
- **均衡器开关实时同步**：我的页底部面板内切换均衡器开关后，开关样式、预设与曲线图即时刷新，无需退出重进（弹窗内容改为实时监听设置 / 播放器状态；播放器切换开关后立即通知 UI）。
- **「允许与其他音乐同时播放」真正生效**：设置 → 播放新增开关。开启时音频会话改用 `gainTransientMayDuck` 并忽略外部打断事件，可与其它音乐 App 同时出声；关闭时独占音频焦点（`gain`），其它应用发声时按原有冲突策略暂停 / 压低音量，并保留状态反馈。
- **数据源导入进度与完整导入**：移除单次 20 个文件 / 订阅地址的截断，JS 与订阅中全部数据源完整导入；导入时展示进度条、百分比、当前项、成功 / 失败计数与第 N/M 项；结束后弹出汇总（成功列表 + 失败原因），失败项可一键重试。

### 5.0.0
- 修复播放队列：顶部播放方式图标与四模式按钮（顺序播放 / 列表循环 / 单曲循环 / 随机播放）不同步；顶部圆钮改为动态图标并支持点击循环切换（顺序 → 列表循环 → 单曲循环 → 随机 → 顺序）。
- 修复「我的 → 最近播放」面板内展开 / 收起无反应的问题（改为独立面板组件，即时生效）；最近播放改为**按天记录**：同一首歌当天重复播放只保留一条并刷新时间，不同日期各自保留，面板内按「今天 / 昨天 / 日期」分组显示。
- 重新整理 README，新增 GitHub Actions 自动构建 APK 工作流（`.github/workflows/build-apk.yml`）。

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
