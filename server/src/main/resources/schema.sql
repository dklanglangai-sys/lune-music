-- Registered accounts for the self-hosted companion service. Playlist sharing
-- requires a signed-in account; listen-together rooms only need a server URL.
CREATE TABLE IF NOT EXISTS app_user (
    id             BIGINT       NOT NULL AUTO_INCREMENT,
    username       VARCHAR(32)  NOT NULL COMMENT 'lower-case login name',
    nickname       VARCHAR(40)  NOT NULL DEFAULT '',
    password_hash  VARCHAR(160) NOT NULL COMMENT 'pbkdf2 salt:hash',
    created_at     DATETIME(3)  NOT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_user_username (username)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = 'Local service account';

CREATE TABLE IF NOT EXISTS user_session (
    token       VARCHAR(64) NOT NULL,
    user_id     BIGINT      NOT NULL,
    created_at  DATETIME(3) NOT NULL,
    expires_at  DATETIME(3) NOT NULL,
    PRIMARY KEY (token),
    KEY idx_session_user (user_id),
    CONSTRAINT fk_session_user FOREIGN KEY (user_id) REFERENCES app_user (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = 'Login sessions issued by /api/auth';

-- Lune Music companion service schema (MySQL 8.0+).
-- All statements are idempotent so the app can run them on every boot.

CREATE TABLE IF NOT EXISTS playlist_share (
    id            BIGINT       NOT NULL AUTO_INCREMENT,
    code          VARCHAR(16)  NOT NULL COMMENT 'short share code shown to users',
    title         VARCHAR(200) NOT NULL,
    description   VARCHAR(1000) NOT NULL DEFAULT '',
    owner_name    VARCHAR(80)  NOT NULL DEFAULT '',
    cover_url     VARCHAR(1024) NOT NULL DEFAULT '',
    track_count   INT          NOT NULL DEFAULT 0,
    view_count    INT          NOT NULL DEFAULT 0,
    created_at    DATETIME(3)  NOT NULL,
    expires_at    DATETIME(3)  NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_share_code (code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = 'Shared playlist snapshot';

CREATE TABLE IF NOT EXISTS playlist_share_track (
    id          BIGINT      NOT NULL AUTO_INCREMENT,
    share_id    BIGINT      NOT NULL,
    position    INT         NOT NULL,
    track_json  LONGTEXT    NOT NULL COMMENT 'Track payload as produced by the client',
    PRIMARY KEY (id),
    KEY idx_share_track (share_id, position),
    CONSTRAINT fk_share_track_share FOREIGN KEY (share_id) REFERENCES playlist_share (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = 'Tracks of a shared playlist';

CREATE TABLE IF NOT EXISTS listen_room (
    id                   BIGINT      NOT NULL AUTO_INCREMENT,
    code                 VARCHAR(16) NOT NULL COMMENT '6 character room code',
    name                 VARCHAR(100) NOT NULL DEFAULT '',
    host_name            VARCHAR(80)  NOT NULL DEFAULT '',
    host_token           VARCHAR(64)  NOT NULL,
    allow_guest_control  TINYINT(1)   NOT NULL DEFAULT 1,
    current_index        INT          NOT NULL DEFAULT 0,
    position_ms          BIGINT       NOT NULL DEFAULT 0,
    is_playing           TINYINT(1)   NOT NULL DEFAULT 0,
    queue_json           LONGTEXT     NOT NULL COMMENT 'JSON array of tracks',
    state_version        BIGINT       NOT NULL DEFAULT 1,
    state_updated_at     DATETIME(3)  NOT NULL,
    closed               TINYINT(1)   NOT NULL DEFAULT 0,
    created_at           DATETIME(3)  NOT NULL,
    updated_at           DATETIME(3)  NOT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_room_code (code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = 'Listen-together room state';

CREATE TABLE IF NOT EXISTS room_member (
    id            BIGINT      NOT NULL AUTO_INCREMENT,
    room_id       BIGINT      NOT NULL,
    member_token  VARCHAR(64) NOT NULL,
    nickname      VARCHAR(80) NOT NULL DEFAULT '',
    is_host       TINYINT(1)  NOT NULL DEFAULT 0,
    joined_at     DATETIME(3) NOT NULL,
    last_seen_at  DATETIME(3) NOT NULL,
    left_at       DATETIME(3) NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_member_token (member_token),
    KEY idx_member_room (room_id),
    CONSTRAINT fk_member_room FOREIGN KEY (room_id) REFERENCES listen_room (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = 'Members of a listen-together room';
