# Lune 伴生服务（lune-music-server）

Java 17 + Spring Boot 3.3 + MySQL 8 实现的可选自建后端，为 Lune 音乐提供 **歌单分享** 与 **一起听** 两项在线能力。  
不启动它、客户端不配置地址时，Lune 的本地播放、曲库、歌单、数据源全部照常可用。

## 快速开始

环境要求：JDK 17、Maven 3.6+、MySQL 8.0（本机默认 `root/root`）。

```bash
cd server
# 1) 运行测试（使用独立数据库 lune_music_test，自动建库建表）
mvn test

# 2) 打包
mvn -DskipTests package

# 3) 启动（默认 8080 端口，数据库 lune_music 会自动创建）
java -jar target/lune-music-server-1.2.0.jar
# 或者：mvn spring-boot:run
```

可选环境变量：

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `SERVER_PORT` | `8080` | 服务端口 |
| `DB_URL` | `jdbc:mysql://localhost:3306/lune_music?...` | JDBC 连接串，默认 `createDatabaseIfNotExist=true` |
| `DB_USERNAME` | `root` | 数据库账号 |
| `DB_PASSWORD` | `root` | 数据库密码 |

冒烟验证：

```bash
curl http://127.0.0.1:8080/api/health
# {"status":"ok","service":"lune-music-server","version":"1.2.0","database":"up","serverTimeMs":...}
```

### 让手机连上本机服务

- **真机 / 同一 Wi-Fi**：手机与电脑同一局域网，在 Lune「设置 → 服务器地址」填 `http://<电脑局域网IP>:8080`。
- **Android 模拟器**：标准模拟器用 `http://10.0.2.2:8080`；也可以执行  
  `adb reverse tcp:8080 tcp:8080` 后填 `http://127.0.0.1:8080`（本次设备验证即采用此方式）。
- 客户端已允许局域网明文 HTTP（`usesCleartextTraffic`），公网部署建议在前面加 HTTPS 反向代理。

## 接口说明

统一前缀 `/api`，请求与响应均为 JSON（UTF-8）。错误统一为：

```json
{ "error": { "code": "share_expired", "message": "这个分享已过期" } }
```

### 健康检查

`GET /api/health` → `{status, service, version, database, serverTimeMs}`（会实际查询数据库 `SELECT 1`）。

### 歌单分享（无需登录）

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `POST` | `/api/shares` | 匿名上传歌单快照，返回 8 位分享码与 `/s/{code}` 链接 |
| `GET` | `/api/shares/{code}` | 按分享码读取歌单（不区分大小写），累加浏览次数 |
| `GET` | `/s/{code}` | 浏览器可打开的歌单展示页（列出歌单信息与歌曲） |

> App 在未配置服务器时会生成自包含离线链接 `lune://share/<压缩快照>`，完全不依赖本服务；服务端 `/api/auth/*` 注册登录接口为后续保存个人数据预留，目前分享与一起听均不需要登录。

创建请求：

```json
{
  "title": "周末公路旅行",
  "description": "给路上的风一点节奏",
  "ownerName": "Lune 听众",
  "coverUrl": "",
  "expiresInDays": 7,
  "tracks": [
    { "id": "t1", "title": "青花瓷", "artist": "周杰伦", "origin": "online", "platform": "小枸音乐", "extra": {} }
  ]
}
```

- `expiresInDays` 省略或 `0` 表示永久有效；范围 1–365 天；过期读取返回 `410 share_expired`。
- `tracks` 为 1–500 个 JSON 对象，至少包含非空的 `id` 与 `title`（客户端还会去掉本地路径、歌词等私有字段；本地歌曲带 `extra.sharedLocal = true` 标记）。
- 返回 `201`：`{code, title, trackCount, createdAtMs, expiresAtMs?}`。
- 读取返回：`{code, title, description, ownerName, coverUrl, trackCount, viewCount, createdAtMs, expiresAtMs?, tracks:[...]}`；不存在返回 `404 share_not_found`。

### 一起听

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| `POST` | `/api/rooms` | 用当前队列创建房间（房主），返回 6 位房间号与 `memberToken` |
| `POST` | `/api/rooms/{code}/join` | 以昵称加入房间，返回新的 `memberToken` 与完整房间状态 |
| `GET` | `/api/rooms/{code}?memberToken=` | 读取房间状态（成员才可读），包含 `serverNowMs` 用于换算播放进度 |
| `PUT` | `/api/rooms/{code}/state` | 更新播放状态（当前索引、进度、是否播放；房主还可更新队列与成员控制开关） |
| `POST` | `/api/rooms/{code}/queue` | **任意成员加歌**：追加一首歌曲到共享队列（按 id 去重，版本 +1，播放时钟延续） |
| `POST` | `/api/rooms/{code}/leave` | 离开房间；房主离开会关闭房间 |
| `POST` | `/api/rooms/{code}/close` | 房主关闭房间 |

房间状态 `room` 字段：`code, name, hostName, allowGuestControl, closed, currentIndex, positionMs, isPlaying, queue, stateVersion, stateUpdatedAtMs, serverNowMs, members[{nickname,isHost,joinedAtMs}]`。

权限与规则：

- **房主**（创建者，`memberToken == hostToken`）可修改队列、播放状态与 `allowGuestControl`；每次修改 `stateVersion + 1`。
- **成员**在 `allowGuestControl = true` 时可控制播放（`currentIndex / positionMs / isPlaying`），但不能通过 `/state` 修改队列或房间设置（`403 guest_not_allowed`）；开关关闭后成员写入返回 `403 guest_control_disabled`。**无论控制开关如何，所有成员均可通过 `POST /queue` 往房间队列加歌。**
- 非成员读取/写入返回 `403 not_a_member`；房间不存在 `404 room_not_found`；已关闭房间加入或写入返回 `410 room_closed`。
- 每个房间最多 12 名成员（`409 room_full`）；队列 1–500 首，`positionMs` 限制在 0–24 小时。
- 同步模型：房主切歌 / 暂停 / 拖动进度时立即 `PUT` 并在每 2 秒心跳中重发状态（心跳先比对 `stateVersion`，采纳成员加歌或控制变更后再发布）；成员每 1.2 秒 `GET` 一次，按 `positionMs + (serverNowMs - stateUpdatedAtMs)` 计算目标进度，偏差超过 1.8 秒自动 `seek` 校正。

## 数据库（MySQL 8.0）

建表脚本：`src/main/resources/schema.sql`（全部 `CREATE TABLE IF NOT EXISTS`，启动时自动执行）。

| 表 | 作用 | 关键字段 |
| --- | --- | --- |
| `playlist_share` | 分享歌单元信息 | `code` 唯一、`title`、`owner_name`、`track_count`、`view_count`、`expires_at` |
| `playlist_share_track` | 分享的歌单歌曲（有序） | `share_id` 外键级联删除、`position`、`track_json` |
| `listen_room` | 一起听房间与当前播放状态 | `code` 唯一、`host_token`、`allow_guest_control`、`current_index`、`position_ms`、`is_playing`、`queue_json`、`state_version`、`closed` |
| `room_member` | 房间成员 | `member_token` 唯一、`room_id`、`nickname`、`is_host`、`joined_at`、`last_seen_at`、`left_at` |

时间使用 `DATETIME(3)`，服务端统一按 `Asia/Shanghai` 转成毫秒时间戳返回。

## 代码结构

```
server/
├── pom.xml
├── src/main/java/com/lune/music/server/
│   ├── LuneServerApplication.java
│   ├── common/        ApiException、GlobalExceptionHandler（统一错误信封）
│   ├── config/        WebConfig（CORS）
│   ├── health/        HealthController
│   ├── share/         ShareController / ShareService / ShareRepository / ShareModels
│   ├── room/          RoomController / RoomService / RoomRepository / RoomModels
│   └── util/          CodeGenerator（分享码 / 房间号 / 成员令牌）
├── src/main/resources/ application.yml、schema.sql
└── src/test/          ShareAndRoomApiTest（7 个集成测试，真实 MySQL）
```

## 测试覆盖（`mvn test`，7 个用例全部通过）

- 健康检查（数据库 `up`）；
- 分享创建 / 读取 / 大小写不敏感 / 浏览次数累加 / 封面与永久有效；
- 参数校验（空歌单、缺少 `id/title` 的歌曲）；
- 过期分享 `410` 与不存在 `404`；
- 一起听完整生命周期：创建、加入、成员读取、陌生人被拒、成员控制播放、成员越权改队列被拒、房主关闭成员控制、成员写入被拒、成员不能关闭房间、成员离开、房主离开关闭房间、新加入被拒；
- 不存在房间与空队列等错误分支。
