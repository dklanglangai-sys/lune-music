package com.lune.music.server.auth;

import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.HexFormat;
import java.util.Locale;
import java.util.regex.Pattern;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.lune.music.server.auth.AuthModels.AuthResponse;
import com.lune.music.server.auth.AuthModels.LoginRequest;
import com.lune.music.server.auth.AuthModels.RegisterRequest;
import com.lune.music.server.auth.AuthModels.UserView;
import com.lune.music.server.common.ApiException;
import com.lune.music.server.util.CodeGenerator;

/**
 * Local account directory for the companion service. Accounts exist only in
 * the self-hosted MySQL database; passwords are stored as salted PBKDF2 hashes.
 */
@Service
public class AuthService {

    private static final ZoneId ZONE = ZoneId.of("Asia/Shanghai");
    private static final Pattern USERNAME = Pattern.compile("^[a-zA-Z0-9_]{3,24}$");
    private static final int PBKDF2_ITERATIONS = 120_000;
    private static final int SESSION_DAYS = 30;
    private static final SecureRandom RANDOM = new SecureRandom();

    private final AuthRepository repository;

    public AuthService(AuthRepository repository) {
        this.repository = repository;
    }

    @Transactional
    public AuthResponse register(RegisterRequest request) {
        String username = normalizeUsername(request.username());
        if (!USERNAME.matcher(username).matches()) {
            throw ApiException.badRequest("invalid_username", "用户名需为 3-24 位字母、数字或下划线");
        }
        String password = request.password() == null ? "" : request.password();
        if (password.length() < 6 || password.length() > 64) {
            throw ApiException.badRequest("invalid_password", "密码长度需在 6-64 位之间");
        }
        if (repository.findByUsername(username) != null) {
            throw ApiException.conflict("username_taken", "这个用户名已被注册，换一个试试");
        }
        String nickname = request.nickname() == null ? "" : request.nickname().trim();
        if (nickname.isEmpty()) {
            nickname = request.username().trim();
        }
        if (nickname.length() > 24) {
            nickname = nickname.substring(0, 24);
        }
        LocalDateTime now = LocalDateTime.now(ZONE);
        long userId = repository.insertUser(username, nickname, hashPassword(password), now);
        return issueSession(new AuthRepository.UserRow(userId, username, nickname, "", now), now);
    }

    @Transactional
    public AuthResponse login(LoginRequest request) {
        String username = normalizeUsername(request.username());
        AuthRepository.UserRow user = repository.findByUsername(username);
        if (user == null || !verifyPassword(request.password(), user.passwordHash())) {
            throw ApiException.unauthorized("bad_credentials", "用户名或密码不正确");
        }
        return issueSession(user, LocalDateTime.now(ZONE));
    }

    /** Resolves the user from an {@code Authorization: Bearer <token>} header. */
    public AuthModels.UserView requireUser(String authorizationHeader) {
        AuthRepository.UserRow row = requireUserRow(authorizationHeader);
        return new AuthModels.UserView(row.id(), row.username(), row.nickname());
    }

    public AuthRepository.UserRow requireUserRow(String authorizationHeader) {
        String token = extractToken(authorizationHeader);
        if (token == null) {
            throw ApiException.unauthorized("unauthorized", "请先登录账号");
        }
        AuthRepository.UserRow row = repository.findUserByToken(token);
        if (row == null) {
            throw ApiException.unauthorized("session_expired", "登录已过期，请重新登录");
        }
        return row;
    }

    public UserView me(String authorizationHeader) {
        return requireUser(authorizationHeader);
    }

    public void logout(String authorizationHeader) {
        String token = extractToken(authorizationHeader);
        if (token != null) {
            repository.deleteSession(token);
        }
    }

    // ---------------------------------------------------------------- helpers

    private AuthResponse issueSession(AuthRepository.UserRow user, LocalDateTime now) {
        String token = CodeGenerator.token();
        repository.insertSession(token, user.id(), now, now.plusDays(SESSION_DAYS));
        return new AuthResponse(token, new AuthModels.UserView(user.id(), user.username(), user.nickname()));
    }

    private static String normalizeUsername(String raw) {
        return raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
    }

    private static String extractToken(String header) {
        if (header == null) {
            return null;
        }
        String value = header.trim();
        if (value.regionMatches(true, 0, "Bearer ", 0, 7)) {
            value = value.substring(7).trim();
        }
        return value.isEmpty() ? null : value;
    }

    static String hashPassword(String password) {
        byte[] salt = new byte[16];
        RANDOM.nextBytes(salt);
        byte[] hash = pbkdf2(password, salt, PBKDF2_ITERATIONS);
        return HexFormat.of().formatHex(salt) + ":" + HexFormat.of().formatHex(hash);
    }

    static boolean verifyPassword(String password, String stored) {
        if (password == null || stored == null) {
            return false;
        }
        String[] parts = stored.split(":");
        if (parts.length != 2) {
            return false;
        }
        try {
            byte[] salt = HexFormat.of().parseHex(parts[0]);
            byte[] expected = HexFormat.of().parseHex(parts[1]);
            byte[] actual = pbkdf2(password, salt, PBKDF2_ITERATIONS);
            return MessageDigest.isEqual(expected, actual);
        } catch (IllegalArgumentException e) {
            return false;
        }
    }

    private static byte[] pbkdf2(String password, byte[] salt, int iterations) {
        try {
            PBEKeySpec spec = new PBEKeySpec(password.toCharArray(), salt, iterations, 256);
            SecretKeyFactory factory = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");
            return factory.generateSecret(spec).getEncoded();
        } catch (Exception e) {
            throw new IllegalStateException("Password hashing is unavailable", e);
        }
    }
}
