package com.lune.music.server.share;

import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.lune.music.server.common.ApiException;
import com.lune.music.server.share.ShareModels.CreateShareRequest;
import com.lune.music.server.share.ShareModels.ShareCreatedResponse;
import com.lune.music.server.share.ShareModels.ShareDetailResponse;
import com.lune.music.server.util.CodeGenerator;

@Service
public class ShareService {

    private static final ZoneId ZONE = ZoneId.of("Asia/Shanghai");

    private final ShareRepository repository;
    private final ObjectMapper objectMapper;

    public ShareService(ShareRepository repository, ObjectMapper objectMapper) {
        this.repository = repository;
        this.objectMapper = objectMapper;
    }

    @Transactional
    public ShareCreatedResponse create(CreateShareRequest request, String baseUrl) {
        List<String> trackJson = new ArrayList<>(request.tracks().size());
        for (JsonNode track : request.tracks()) {
            validateTrack(track);
            try {
                trackJson.add(objectMapper.writeValueAsString(track));
            } catch (JsonProcessingException e) {
                throw ApiException.badRequest("invalid_track", "歌曲数据无法序列化");
            }
        }
        LocalDateTime now = LocalDateTime.now(ZONE);
        Integer days = request.expiresInDays();
        LocalDateTime expiresAt = (days == null || days <= 0) ? null : now.plusDays(days);
        String code = uniqueCode();
        // Sharing is anonymous: the display name is whatever the client sent,
        // falling back to a generic listener label.
        String ownerName = trimToEmpty(request.ownerName(), 80);
        if (ownerName.isEmpty()) {
            ownerName = "Lune 听众";
        }
        long id = repository.insertShare(
                code,
                request.title().trim(),
                trimToEmpty(request.description(), 1000),
                ownerName,
                trimToEmpty(request.coverUrl(), 1024),
                trackJson.size(),
                now,
                expiresAt);
        repository.insertTracks(id, trackJson);
        return new ShareCreatedResponse(code, request.title().trim(), trackJson.size(), toMillis(now), toMillis(expiresAt), linkFor(baseUrl, code));
    }

    @Transactional
    public ShareDetailResponse get(String rawCode) {
        return get(rawCode, "");
    }

    @Transactional
    public ShareDetailResponse get(String rawCode, String baseUrl) {
        String code = rawCode == null ? "" : rawCode.trim().toUpperCase();
        ShareRepository.ShareRow row = repository.findByCode(code);
        if (row == null) {
            throw ApiException.notFound("share_not_found", "分享不存在或已被删除");
        }
        if (row.expiresAt() != null && row.expiresAt().isBefore(LocalDateTime.now(ZONE))) {
            throw ApiException.gone("share_expired", "这个分享已过期");
        }
        repository.incrementViews(row.id());
        List<JsonNode> tracks = new ArrayList<>();
        for (String json : repository.findTracks(row.id())) {
            try {
                tracks.add(objectMapper.readTree(json));
            } catch (JsonProcessingException e) {
                throw new IllegalStateException("Corrupted share track payload", e);
            }
        }
        return new ShareDetailResponse(
                row.code(),
                row.title(),
                row.description(),
                row.ownerName(),
                row.coverUrl(),
                row.trackCount(),
                row.viewCount() + 1,
                toMillis(row.createdAt()),
                toMillis(row.expiresAt()),
                linkFor(baseUrl, row.code()),
                tracks);
    }

    public static String linkFor(String baseUrl, String code) {
        String base = baseUrl == null ? "" : baseUrl.trim();
        while (base.endsWith("/")) {
            base = base.substring(0, base.length() - 1);
        }
        if (base.isEmpty()) {
            return "/s/" + code;
        }
        return base + "/s/" + code;
    }

    private void validateTrack(JsonNode track) {
        if (track == null || !track.isObject()) {
            throw ApiException.badRequest("invalid_track", "每首歌曲都必须是一个 JSON 对象");
        }
        String id = track.path("id").asText("");
        String title = track.path("title").asText("");
        if (id.isBlank() || title.isBlank()) {
            throw ApiException.badRequest("invalid_track", "歌曲缺少 id 或 title");
        }
        if (track.path("title").asText("").length() > 300) {
            throw ApiException.badRequest("invalid_track", "歌曲标题过长");
        }
    }

    private String uniqueCode() {
        for (int attempt = 0; attempt < 12; attempt++) {
            String code = CodeGenerator.shareCode();
            if (!repository.codeExists(code)) {
                return code;
            }
        }
        throw new IllegalStateException("Unable to allocate a unique share code");
    }

    private static String trimToEmpty(String value, int maxLength) {
        if (value == null) {
            return "";
        }
        String trimmed = value.trim();
        return trimmed.length() > maxLength ? trimmed.substring(0, maxLength) : trimmed;
    }

    private static Long toMillis(LocalDateTime time) {
        return time == null ? null : time.atZone(ZONE).toInstant().toEpochMilli();
    }
}
