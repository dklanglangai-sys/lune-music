package com.lune.music.server.room;

import java.time.Duration;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.lune.music.server.common.ApiException;
import com.lune.music.server.room.RoomModels.AddTrackRequest;
import com.lune.music.server.room.RoomModels.CreateRoomRequest;
import com.lune.music.server.room.RoomModels.JoinRoomRequest;
import com.lune.music.server.room.RoomModels.MemberView;
import com.lune.music.server.room.RoomModels.OkResponse;
import com.lune.music.server.room.RoomModels.RoomJoinResponse;
import com.lune.music.server.room.RoomModels.RoomSessionResponse;
import com.lune.music.server.room.RoomModels.RoomStateResponse;
import com.lune.music.server.room.RoomModels.UpdateStateRequest;
import com.lune.music.server.util.CodeGenerator;

@Service
public class RoomService {

    private static final ZoneId ZONE = ZoneId.of("Asia/Shanghai");
    private static final int MAX_MEMBERS = 12;
    private static final int MAX_QUEUE = 300;

    private final RoomRepository repository;
    private final ObjectMapper objectMapper;

    public RoomService(RoomRepository repository, ObjectMapper objectMapper) {
        this.repository = repository;
        this.objectMapper = objectMapper;
    }

    @Transactional
    public RoomSessionResponse create(CreateRoomRequest request) {
        List<JsonNode> queue = validateQueue(request.queue(), true);
        int currentIndex = request.currentIndex() == null ? 0 : request.currentIndex();
        currentIndex = Math.min(currentIndex, queue.size() - 1);
        long positionMs = request.positionMs() == null ? 0L : request.positionMs();
        boolean isPlaying = Boolean.TRUE.equals(request.isPlaying());
        boolean allowGuestControl = request.allowGuestControl() == null || request.allowGuestControl();
        String nickname = request.nickname().trim();
        String hostToken = CodeGenerator.token();
        LocalDateTime now = LocalDateTime.now(ZONE);
        String code = uniqueCode();
        String queueJson = writeQueue(queue);
        long roomId = repository.insertRoom(
                code,
                trimToEmpty(request.name(), 100, nickname + " 的一起听"),
                nickname,
                hostToken,
                allowGuestControl,
                currentIndex,
                positionMs,
                isPlaying,
                queueJson,
                now);
        // The host uses a single token for both membership and host privileges.
        repository.insertMember(roomId, hostToken, nickname, true, now);
        RoomRepository.RoomRow room = repository.findByCode(code);
        return new RoomSessionResponse(code, hostToken, hostToken, toState(room, queue, now));
    }

    @Transactional
    public RoomJoinResponse join(String rawCode, JoinRoomRequest request) {
        String code = normalizeCode(rawCode);
        RoomRepository.RoomRow room = requireRoom(code);
        if (room.closed()) {
            throw ApiException.gone("room_closed", "房间已关闭");
        }
        List<RoomRepository.MemberRow> members = repository.findActiveMembers(room.id());
        if (members.size() >= MAX_MEMBERS) {
            throw ApiException.conflict("room_full", "房间人数已满（最多 " + MAX_MEMBERS + " 人）");
        }
        LocalDateTime now = LocalDateTime.now(ZONE);
        String memberToken = CodeGenerator.token();
        repository.insertMember(room.id(), memberToken, request.nickname().trim(), false, now);
        List<JsonNode> queue = readQueue(room.queueJson());
        RoomRepository.RoomRow fresh = repository.findByCode(code);
        return new RoomJoinResponse(code, memberToken, toState(fresh, queue, now));
    }

    @Transactional(readOnly = true)
    public RoomStateResponse getState(String rawCode, String memberToken) {
        if (memberToken == null || memberToken.isBlank()) {
            throw ApiException.badRequest("missing_token", "缺少 memberToken");
        }
        String code = normalizeCode(rawCode);
        RoomRepository.RoomRow room = requireRoom(code);
        requireActiveMember(room, memberToken.trim());
        LocalDateTime now = LocalDateTime.now(ZONE);
        return toState(room, readQueue(room.queueJson()), now);
    }

    @Transactional
    public RoomStateResponse updateState(String rawCode, UpdateStateRequest request) {
        String code = normalizeCode(rawCode);
        RoomRepository.RoomRow room = requireRoom(code);
        if (room.closed()) {
            throw ApiException.gone("room_closed", "房间已关闭");
        }
        RoomRepository.MemberRow actor = requireActiveMember(room, request.memberToken().trim());
        LocalDateTime now = LocalDateTime.now(ZONE);
        repository.touchMember(actor.id(), now);

        List<JsonNode> queue = readQueue(room.queueJson());
        if (actor.host()) {
            if (request.queue() != null) {
                queue = validateQueue(request.queue(), false);
            }
        } else {
            if (!room.allowGuestControl()) {
                throw ApiException.forbidden("guest_control_disabled", "房主已关闭成员控制播放");
            }
            if (request.queue() != null || request.allowGuestControl() != null) {
                throw ApiException.forbidden("guest_not_allowed", "成员只能控制播放进度，不能修改队列或房间设置");
            }
        }
        int currentIndex = request.currentIndex() == null ? room.currentIndex() : request.currentIndex();
        if (queue.isEmpty()) {
            throw ApiException.badRequest("invalid_queue", "播放队列不能为空");
        }
        currentIndex = Math.max(0, Math.min(currentIndex, queue.size() - 1));
        long positionMs = request.positionMs() == null ? room.positionMs() : request.positionMs();
        boolean isPlaying = request.isPlaying() == null ? room.isPlaying() : request.isPlaying();
        boolean allowGuestControl = actor.host() && request.allowGuestControl() != null
                ? request.allowGuestControl()
                : room.allowGuestControl();

        repository.updatePlaybackState(room.id(), currentIndex, positionMs, isPlaying, allowGuestControl, writeQueue(queue), now);
        RoomRepository.RoomRow fresh = repository.findByCode(code);
        RoomRepository.MemberRow refreshed = repository.findMemberByToken(actor.memberToken());
        if (refreshed != null) {
            repository.touchMember(refreshed.id(), now);
        }
        return toState(fresh, queue, now);
    }

    /**
     * Appends a track to the shared queue. Every active member may add songs
     * (independently of who controls playback); duplicates by track id are
     * ignored. The playback clock keeps running while the version is bumped.
     */
    @Transactional
    public RoomStateResponse addTrack(String rawCode, AddTrackRequest request) {
        String code = normalizeCode(rawCode);
        RoomRepository.RoomRow room = requireRoom(code);
        if (room.closed()) {
            throw ApiException.gone("room_closed", "房间已关闭");
        }
        RoomRepository.MemberRow actor = requireActiveMember(room, request.memberToken().trim());
        LocalDateTime now = LocalDateTime.now(ZONE);
        repository.touchMember(actor.id(), now);

        List<JsonNode> queue = new ArrayList<>(readQueue(room.queueJson()));
        JsonNode track = request.track();
        List<JsonNode> single = new ArrayList<>();
        single.add(track);
        validateQueue(single, false);
        String newId = track.path("id").asText("");
        boolean exists = false;
        for (JsonNode node : queue) {
            if (newId.equals(node.path("id").asText(""))) {
                exists = true;
                break;
            }
        }
        if (!exists) {
            if (queue.size() >= MAX_QUEUE) {
                throw ApiException.conflict("queue_full", "一起听队列已满（最多 " + MAX_QUEUE + " 首）");
            }
            queue.add(track);
        }
        long elapsed = Math.max(0L, Duration.between(room.stateUpdatedAt(), now).toMillis());
        long positionMs = room.positionMs();
        if (room.isPlaying() && elapsed > 0) {
            positionMs = Math.min(86_400_000L, positionMs + elapsed);
        }
        repository.updatePlaybackState(room.id(), room.currentIndex(), positionMs, room.isPlaying(),
                room.allowGuestControl(), writeQueue(queue), now);
        RoomRepository.RoomRow fresh = repository.findByCode(code);
        return toState(fresh, queue, now);
    }

    @Transactional
    public OkResponse leave(String rawCode, String memberToken) {
        String code = normalizeCode(rawCode);
        RoomRepository.RoomRow room = requireRoom(code);
        RoomRepository.MemberRow member = repository.findMemberByToken(memberToken.trim());
        if (member == null || member.roomId() != room.id()) {
            throw ApiException.notFound("member_not_found", "成员不存在");
        }
        LocalDateTime now = LocalDateTime.now(ZONE);
        if (member.leftAt() == null) {
            repository.markLeft(member.id(), now);
        }
        if (member.host()) {
            repository.closeRoom(room.id(), now);
        }
        return new OkResponse(true);
    }

    @Transactional
    public OkResponse close(String rawCode, String memberToken) {
        String code = normalizeCode(rawCode);
        RoomRepository.RoomRow room = requireRoom(code);
        RoomRepository.MemberRow member = repository.findMemberByToken(memberToken.trim());
        if (member == null || member.roomId() != room.id()) {
            throw ApiException.forbidden("not_a_member", "你不是这个房间的成员");
        }
        if (!member.host()) {
            throw ApiException.forbidden("not_host", "只有房主可以关闭房间");
        }
        repository.closeRoom(room.id(), LocalDateTime.now(ZONE));
        return new OkResponse(true);
    }

    // ---------------------------------------------------------------- helpers

    private RoomRepository.RoomRow requireRoom(String code) {
        RoomRepository.RoomRow room = repository.findByCode(code);
        if (room == null) {
            throw ApiException.notFound("room_not_found", "房间不存在或房间号有误");
        }
        return room;
    }

    private RoomRepository.MemberRow requireActiveMember(RoomRepository.RoomRow room, String memberToken) {
        RoomRepository.MemberRow member = repository.findMemberByToken(memberToken);
        if (member == null || member.roomId() != room.id() || member.leftAt() != null) {
            throw ApiException.forbidden("not_a_member", "你不是这个房间的成员，请重新加入");
        }
        return member;
    }

    private RoomStateResponse toState(RoomRepository.RoomRow room, List<JsonNode> queue, LocalDateTime now) {
        List<MemberView> members = new ArrayList<>();
        for (RoomRepository.MemberRow m : repository.findActiveMembers(room.id())) {
            members.add(new MemberView(m.nickname(), m.host(), toMillis(m.joinedAt())));
        }
        return new RoomStateResponse(
                room.code(),
                room.name(),
                room.hostName(),
                room.allowGuestControl(),
                room.closed(),
                room.currentIndex(),
                room.positionMs(),
                room.isPlaying(),
                queue,
                room.stateVersion(),
                toMillis(room.stateUpdatedAt()),
                toMillis(now),
                members);
    }

    private List<JsonNode> validateQueue(List<JsonNode> queue, boolean allowEmpty) {
        if (queue == null || queue.isEmpty()) {
            if (allowEmpty) {
                throw ApiException.badRequest("invalid_queue", "播放队列不能为空");
            }
            throw ApiException.badRequest("invalid_queue", "播放队列不能为空");
        }
        for (JsonNode node : queue) {
            if (node == null || !node.isObject()) {
                throw ApiException.badRequest("invalid_track", "队列中的歌曲必须是 JSON 对象");
            }
            if (node.path("id").asText("").isBlank() || node.path("title").asText("").isBlank()) {
                throw ApiException.badRequest("invalid_track", "歌曲缺少 id 或 title");
            }
        }
        return new ArrayList<>(queue);
    }

    private String writeQueue(List<JsonNode> queue) {
        try {
            return objectMapper.writeValueAsString(queue);
        } catch (JsonProcessingException e) {
            throw ApiException.badRequest("invalid_queue", "播放队列无法序列化");
        }
    }

    private List<JsonNode> readQueue(String json) {
        try {
            return objectMapper.readValue(json, new TypeReference<List<JsonNode>>() {
            });
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("Corrupted room queue payload", e);
        }
    }

    private String uniqueCode() {
        for (int attempt = 0; attempt < 16; attempt++) {
            String code = CodeGenerator.roomCode();
            if (!repository.codeExists(code)) {
                return code;
            }
        }
        throw new IllegalStateException("Unable to allocate a unique room code");
    }

    private static String normalizeCode(String raw) {
        return raw == null ? "" : raw.trim().toUpperCase();
    }

    private static String trimToEmpty(String value, int maxLength, String fallback) {
        if (value == null || value.trim().isEmpty()) {
            return fallback;
        }
        String trimmed = value.trim();
        return trimmed.length() > maxLength ? trimmed.substring(0, maxLength) : trimmed;
    }

    private static long toMillis(LocalDateTime time) {
        return time == null ? 0L : time.atZone(ZONE).toInstant().toEpochMilli();
    }
}
