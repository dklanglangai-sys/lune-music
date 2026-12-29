package com.lune.music.server.share;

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
public class ShareRepository {

    private final JdbcTemplate jdbc;

    public ShareRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public record ShareRow(
            long id,
            String code,
            String title,
            String description,
            String ownerName,
            String coverUrl,
            int trackCount,
            int viewCount,
            LocalDateTime createdAt,
            LocalDateTime expiresAt) {
    }

    public boolean codeExists(String code) {
        Integer count = jdbc.queryForObject("SELECT COUNT(*) FROM playlist_share WHERE code = ?", Integer.class, code);
        return count != null && count > 0;
    }

    public long insertShare(String code, String title, String description, String ownerName, String coverUrl,
                            int trackCount, LocalDateTime createdAt, LocalDateTime expiresAt) {
        KeyHolder keyHolder = new GeneratedKeyHolder();
        jdbc.update(con -> {
            PreparedStatement ps = con.prepareStatement(
                    "INSERT INTO playlist_share (code, title, description, owner_name, cover_url, track_count, view_count, created_at, expires_at) "
                            + "VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?)",
                    Statement.RETURN_GENERATED_KEYS);
            ps.setString(1, code);
            ps.setString(2, title);
            ps.setString(3, description);
            ps.setString(4, ownerName);
            ps.setString(5, coverUrl);
            ps.setInt(6, trackCount);
            ps.setTimestamp(7, Timestamp.valueOf(createdAt));
            if (expiresAt == null) {
                ps.setNull(8, java.sql.Types.TIMESTAMP);
            } else {
                ps.setTimestamp(8, Timestamp.valueOf(expiresAt));
            }
            return ps;
        }, keyHolder);
        Number key = keyHolder.getKey();
        if (key == null) {
            throw new IllegalStateException("Failed to obtain share id");
        }
        return key.longValue();
    }

    public void insertTracks(long shareId, List<String> trackJsonList) {
        jdbc.batchUpdate(
                "INSERT INTO playlist_share_track (share_id, position, track_json) VALUES (?, ?, ?)",
                new org.springframework.jdbc.core.BatchPreparedStatementSetter() {
                    @Override
                    public void setValues(PreparedStatement ps, int i) throws java.sql.SQLException {
                        ps.setLong(1, shareId);
                        ps.setInt(2, i);
                        ps.setString(3, trackJsonList.get(i));
                    }

                    @Override
                    public int getBatchSize() {
                        return trackJsonList.size();
                    }
                });
    }

    public ShareRow findByCode(String code) {
        List<ShareRow> rows = jdbc.query(
                "SELECT id, code, title, description, owner_name, cover_url, track_count, view_count, created_at, expires_at "
                        + "FROM playlist_share WHERE code = ?",
                (rs, i) -> {
                    Timestamp created = rs.getTimestamp("created_at");
                    Timestamp expires = rs.getTimestamp("expires_at");
                    return new ShareRow(
                            rs.getLong("id"),
                            rs.getString("code"),
                            rs.getString("title"),
                            rs.getString("description"),
                            rs.getString("owner_name"),
                            rs.getString("cover_url"),
                            rs.getInt("track_count"),
                            rs.getInt("view_count"),
                            created == null ? null : created.toLocalDateTime(),
                            expires == null ? null : expires.toLocalDateTime());
                },
                code);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public void incrementViews(long shareId) {
        jdbc.update("UPDATE playlist_share SET view_count = view_count + 1 WHERE id = ?", shareId);
    }

    public List<String> findTracks(long shareId) {
        return jdbc.queryForList(
                "SELECT track_json FROM playlist_share_track WHERE share_id = ? ORDER BY position ASC",
                String.class, shareId);
    }
}
