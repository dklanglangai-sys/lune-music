package com.lune.music.server.auth;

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
public class AuthRepository {

    private final JdbcTemplate jdbc;

    public AuthRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public record UserRow(long id, String username, String nickname, String passwordHash, LocalDateTime createdAt) {
    }

    public UserRow findByUsername(String username) {
        List<UserRow> rows = jdbc.query(
                "SELECT id, username, nickname, password_hash, created_at FROM app_user WHERE username = ?",
                (rs, i) -> {
                    Timestamp created = rs.getTimestamp("created_at");
                    return new UserRow(
                            rs.getLong("id"),
                            rs.getString("username"),
                            rs.getString("nickname"),
                            rs.getString("password_hash"),
                            created == null ? null : created.toLocalDateTime());
                },
                username);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public long insertUser(String username, String nickname, String passwordHash, LocalDateTime now) {
        KeyHolder keyHolder = new GeneratedKeyHolder();
        jdbc.update(con -> {
            PreparedStatement ps = con.prepareStatement(
                    "INSERT INTO app_user (username, nickname, password_hash, created_at) VALUES (?, ?, ?, ?)",
                    Statement.RETURN_GENERATED_KEYS);
            ps.setString(1, username);
            ps.setString(2, nickname);
            ps.setString(3, passwordHash);
            ps.setTimestamp(4, Timestamp.valueOf(now));
            return ps;
        }, keyHolder);
        Number key = keyHolder.getKey();
        if (key == null) {
            throw new IllegalStateException("Failed to obtain user id");
        }
        return key.longValue();
    }

    public void insertSession(String token, long userId, LocalDateTime now, LocalDateTime expiresAt) {
        jdbc.update(
                "INSERT INTO user_session (token, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)",
                token, userId, Timestamp.valueOf(now), Timestamp.valueOf(expiresAt));
    }

    public UserRow findUserByToken(String token) {
        List<UserRow> rows = jdbc.query(
                "SELECT u.id, u.username, u.nickname, u.password_hash, u.created_at "
                        + "FROM user_session s JOIN app_user u ON u.id = s.user_id "
                        + "WHERE s.token = ? AND s.expires_at > NOW(3)",
                (rs, i) -> {
                    Timestamp created = rs.getTimestamp("created_at");
                    return new UserRow(
                            rs.getLong("id"),
                            rs.getString("username"),
                            rs.getString("nickname"),
                            rs.getString("password_hash"),
                            created == null ? null : created.toLocalDateTime());
                },
                token);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public void deleteSession(String token) {
        jdbc.update("DELETE FROM user_session WHERE token = ?", token);
    }

    public String findPasswordHash(String username) {
        List<String> rows = jdbc.queryForList(
                "SELECT password_hash FROM app_user WHERE username = ?", String.class, username);
        return rows.isEmpty() ? null : rows.get(0);
    }
}
