package com.lune.music.server.room;

import java.sql.PreparedStatement;
import java.sql.Statement;
import java.sql.Timestamp;
import java.time.LocalDateTime;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.jdbc.support.KeyHolder;
import org.springframework.stereotype.Repository;

@Repository
public class RoomRepository {

    private final JdbcTemplate jdbc;

    public RoomRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public record RoomRow(
            long id,
            String code,
            String name,
            String hostName,
            String hostToken,
            boolean allowGuestControl,
            int currentIndex,
            long positionMs,
            boolean isPlaying,
            String queueJson,
            long stateVersion,
            LocalDateTime stateUpdatedAt,
            boolean closed,
            LocalDateTime createdAt) {
    }

    public record MemberRow(
            long id,
            long roomId,
            String memberToken,
            String nickname,
            boolean host,
            LocalDateTime joinedAt,
            LocalDateTime lastSeenAt,
            LocalDateTime leftAt) {
    }

    public boolean codeExists(String code) {
        Integer count = jdbc.queryForObject("SELECT COUNT(*) FROM listen_room WHERE code = ?", Integer.class, code);
        return count != null && count > 0;
    }

    public long insertRoom(String code, String name, String hostName, String hostToken, boolean allowGuestControl,
                           int currentIndex, long positionMs, boolean isPlaying, String queueJson, LocalDateTime now) {
        KeyHolder keyHolder = new GeneratedKeyHolder();
        jdbc.update(con -> {
            PreparedStatement ps = con.prepareStatement(
                    "INSERT INTO listen_room (code, name, host_name, host_token, allow_guest_control, current_index, position_ms, "
                            + "is_playing, queue_json, state_version, state_updated_at, closed, created_at, updated_at) "
                            + "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, 0, ?, ?)",
                    Statement.RETURN_GENERATED_KEYS);
            ps.setString(1, code);
            ps.setString(2, name);
            ps.setString(3, hostName);
            ps.setString(4, hostToken);
            ps.setBoolean(5, allowGuestControl);
            ps.setInt(6, currentIndex);
            ps.setLong(7, positionMs);
            ps.setBoolean(8, isPlaying);
            ps.setString(9, queueJson);
            ps.setTimestamp(10, Timestamp.valueOf(now));
            ps.setTimestamp(11, Timestamp.valueOf(now));
            ps.setTimestamp(12, Timestamp.valueOf(now));
            return ps;
        }, keyHolder);
        Number key = keyHolder.getKey();
        if (key == null) {
            throw new IllegalStateException("Failed to obtain room id");
        }
        return key.longValue();
    }

    public void insertMember(long roomId, String memberToken, String nickname, boolean host, LocalDateTime now) {
        jdbc.update(
                "INSERT INTO room_member (room_id, member_token, nickname, is_host, joined_at, last_seen_at) VALUES (?, ?, ?, ?, ?, ?)",
                roomId, memberToken, nickname, host, Timestamp.valueOf(now), Timestamp.valueOf(now));
    }

    public RoomRow findByCode(String code) {
        List<RoomRow> rows = jdbc.query(
                "SELECT * FROM listen_room WHERE code = ?",
                (rs, i) -> mapRoom(rs.getString("code"), rs.getString("name"), rs.getString("host_name"),
                        rs.getString("host_token"), rs.getBoolean("allow_guest_control"), rs.getInt("current_index"),
                        rs.getLong("position_ms"), rs.getBoolean("is_playing"), rs.getString("queue_json"),
                        rs.getLong("state_version"), rs.getTimestamp("state_updated_at"), rs.getBoolean("closed"),
                        rs.getTimestamp("created_at"), rs.getLong("id")),
                code);
        return rows.isEmpty() ? null : rows.get(0);
    }

    private RoomRow mapRoom(String code, String name, String hostName, String hostToken, boolean allowGuestControl,
                            int currentIndex, long positionMs, boolean isPlaying, String queueJson, long stateVersion,
                            Timestamp stateUpdatedAt, boolean closed, Timestamp createdAt, long id) {
        return new RoomRow(
                id, code, name, hostName, hostToken, allowGuestControl, currentIndex, positionMs, isPlaying,
                queueJson, stateVersion, stateUpdatedAt.toLocalDateTime(), closed, createdAt.toLocalDateTime());
    }

    public MemberRow findMemberByToken(String memberToken) {
        List<MemberRow> rows = jdbc.query(
                "SELECT * FROM room_member WHERE member_token = ?",
                (rs, i) -> {
                    Timestamp left = rs.getTimestamp("left_at");
                    return new MemberRow(
                            rs.getLong("id"),
                            rs.getLong("room_id"),
                            rs.getString("member_token"),
                            rs.getString("nickname"),
                            rs.getBoolean("is_host"),
                            rs.getTimestamp("joined_at").toLocalDateTime(),
                            rs.getTimestamp("last_seen_at").toLocalDateTime(),
                            left == null ? null : left.toLocalDateTime());
                },
                memberToken);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public List<MemberRow> findActiveMembers(long roomId) {
        return jdbc.query(
                "SELECT * FROM room_member WHERE room_id = ? AND left_at IS NULL ORDER BY joined_at ASC, id ASC",
                (rs, i) -> new MemberRow(
                        rs.getLong("id"),
                        rs.getLong("room_id"),
                        rs.getString("member_token"),
                        rs.getString("nickname"),
                        rs.getBoolean("is_host"),
                        rs.getTimestamp("joined_at").toLocalDateTime(),
                        rs.getTimestamp("last_seen_at").toLocalDateTime(),
                        null),
                roomId);
    }

    public void touchMember(long memberId, LocalDateTime now) {
        jdbc.update("UPDATE room_member SET last_seen_at = ? WHERE id = ?", Timestamp.valueOf(now), memberId);
    }

    public void markLeft(long memberId, LocalDateTime now) {
        jdbc.update("UPDATE room_member SET left_at = ?, last_seen_at = ? WHERE id = ?",
                Timestamp.valueOf(now), Timestamp.valueOf(now), memberId);
    }

    public void closeRoom(long roomId, LocalDateTime now) {
        jdbc.update("UPDATE listen_room SET closed = 1, updated_at = ? WHERE id = ?", Timestamp.valueOf(now), roomId);
    }

    public void updatePlaybackState(long roomId, int currentIndex, long positionMs, boolean isPlaying,
                                    boolean allowGuestControl, String queueJson, LocalDateTime now) {
        jdbc.update(
                "UPDATE listen_room SET current_index = ?, position_ms = ?, is_playing = ?, allow_guest_control = ?, "
                        + "queue_json = ?, state_version = state_version + 1, state_updated_at = ?, updated_at = ? WHERE id = ?",
                currentIndex, positionMs, isPlaying, allowGuestControl, queueJson,
                Timestamp.valueOf(now), Timestamp.valueOf(now), roomId);
    }
}
