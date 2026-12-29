package com.lune.music.server;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;

import com.fasterxml.jackson.databind.JsonNode;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
class ShareAndRoomApiTest {

    @Autowired
    private TestRestTemplate rest;

    @Autowired
    private JdbcTemplate jdbc;

    /**
     * HttpURLConnection cannot read a 401 response to a streamed POST body, so
     * use the JDK HttpClient based request factory for the API tests.
     */
    @BeforeEach
    void useJdkHttpClient() {
        rest.getRestTemplate().setRequestFactory(new JdkClientHttpRequestFactory());
    }

    private HttpHeaders jsonHeaders() {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        return headers;
    }

    private Map<String, Object> track(String id, String title, String artist) {
        return Map.of("id", id, "title", title, "artist", artist, "origin", "online", "platform", "小枸音乐");
    }

    private JsonNode post(String path, Object body, HttpStatus expected) {
        ResponseEntity<JsonNode> res = rest.postForEntity(path, new HttpEntity<>(body, jsonHeaders()), JsonNode.class);
        assertThat(res.getStatusCode()).as("POST %s", path).isEqualTo(expected);
        return res.getBody();
    }

    private HttpHeaders authHeaders(String token) {
        HttpHeaders headers = jsonHeaders();
        headers.setBearerAuth(token);
        return headers;
    }

    /** Registers a fresh account and returns its bearer token. */
    private String registerToken(String nickname) {
        String username = "u" + UUID.randomUUID().toString().replace("-", "").substring(0, 12);
        Map<String, Object> body = Map.of("username", username, "password", "secret123", "nickname", nickname);
        ResponseEntity<JsonNode> res = rest.postForEntity("/api/auth/register", new HttpEntity<>(body, jsonHeaders()), JsonNode.class);
        assertThat(res.getStatusCode()).isEqualTo(HttpStatus.CREATED);
        return res.getBody().path("token").asText();
    }

    private JsonNode createShare(String token, Object body) {
        ResponseEntity<JsonNode> res = rest.postForEntity("/api/shares", new HttpEntity<>(body, authHeaders(token)), JsonNode.class);
        assertThat(res.getStatusCode()).as("POST /api/shares").isEqualTo(HttpStatus.CREATED);
        return res.getBody();
    }

    @Test
    void healthReportsDatabaseUp() {
        ResponseEntity<JsonNode> res = rest.getForEntity("/api/health", JsonNode.class);
        assertThat(res.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(res.getBody().path("status").asText()).isEqualTo("ok");
        assertThat(res.getBody().path("database").asText()).isEqualTo("up");
        assertThat(res.getBody().path("service").asText()).isEqualTo("lune-music-server");
    }

    // ------------------------------------------------------------------- auth

    @Test
    void registerLoginMeAndLogoutFlow() {
        String username = "fan" + UUID.randomUUID().toString().replace("-", "").substring(0, 10);
        Map<String, Object> reg = Map.of("username", username, "password", "secret123", "nickname", "小月");
        ResponseEntity<JsonNode> registered = rest.postForEntity("/api/auth/register", new HttpEntity<>(reg, jsonHeaders()), JsonNode.class);
        assertThat(registered.getStatusCode()).isEqualTo(HttpStatus.CREATED);
        String token = registered.getBody().path("token").asText();
        assertThat(token).hasSizeGreaterThan(20);
        assertThat(registered.getBody().path("user").path("username").asText()).isEqualTo(username);
        assertThat(registered.getBody().path("user").path("nickname").asText()).isEqualTo("小月");

        // Duplicate usernames are rejected with a stable code.
        ResponseEntity<JsonNode> duplicate = rest.postForEntity("/api/auth/register", new HttpEntity<>(reg, jsonHeaders()), JsonNode.class);
        assertThat(duplicate.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(duplicate.getBody().path("error").path("code").asText()).isEqualTo("username_taken");

        // /me requires a valid bearer token.
        ResponseEntity<JsonNode> me = rest.exchange("/api/auth/me", HttpMethod.GET, new HttpEntity<>(authHeaders(token)), JsonNode.class);
        assertThat(me.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(me.getBody().path("nickname").asText()).isEqualTo("小月");
        ResponseEntity<JsonNode> anon = rest.getForEntity("/api/auth/me", JsonNode.class);
        assertThat(anon.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(anon.getBody().path("error").path("code").asText()).isEqualTo("unauthorized");

        // Wrong password is rejected, correct password logs in with a new token.
        Map<String, Object> wrong = Map.of("username", username, "password", "wrongpass");
        ResponseEntity<JsonNode> badLogin = rest.postForEntity("/api/auth/login", new HttpEntity<>(wrong, jsonHeaders()), JsonNode.class);
        assertThat(badLogin.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(badLogin.getBody().path("error").path("code").asText()).isEqualTo("bad_credentials");

        Map<String, Object> login = Map.of("username", username.toUpperCase(), "password", "secret123");
        ResponseEntity<JsonNode> loggedIn = rest.postForEntity("/api/auth/login", new HttpEntity<>(login, jsonHeaders()), JsonNode.class);
        assertThat(loggedIn.getStatusCode()).isEqualTo(HttpStatus.OK);
        String second = loggedIn.getBody().path("token").asText();
        assertThat(second).isNotEqualTo(token);

        // Logout invalidates the token.
        ResponseEntity<Void> out = rest.exchange("/api/auth/logout", HttpMethod.POST, new HttpEntity<>(authHeaders(second)), Void.class);
        assertThat(out.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
        ResponseEntity<JsonNode> afterLogout = rest.exchange("/api/auth/me", HttpMethod.GET, new HttpEntity<>(authHeaders(second)), JsonNode.class);
        assertThat(afterLogout.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(afterLogout.getBody().path("error").path("code").asText()).isEqualTo("session_expired");
    }

    @Test
    void registerValidatesUsernameAndPassword() {
        ResponseEntity<JsonNode> shortName = rest.postForEntity("/api/auth/register",
                new HttpEntity<>(Map.of("username", "ab", "password", "secret123"), jsonHeaders()), JsonNode.class);
        assertThat(shortName.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);

        ResponseEntity<JsonNode> shortPass = rest.postForEntity("/api/auth/register",
                new HttpEntity<>(Map.of("username", "valid_name", "password", "123"), jsonHeaders()), JsonNode.class);
        assertThat(shortPass.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
    }

    // ------------------------------------------------------------------ shares

    @Test
    void shareIsAnonymousAndReturnsShareLink() {
        Map<String, Object> body = Map.of(
                "title", "夜晚漫游",
                "description", "给夜色一点柔软的节奏。",
                "ownerName", "小月",
                "expiresInDays", 7,
                "tracks", List.of(track("t1", "青花瓷", "周杰伦"), track("t2", "晴天", "周杰伦")));

        // No Authorization header: sharing works anonymously, without login.
        JsonNode created = post("/api/shares", body, HttpStatus.CREATED);
        String code = created.path("code").asText();
        assertThat(code).hasSize(8);
        assertThat(created.path("trackCount").asInt()).isEqualTo(2);
        assertThat(created.path("expiresAtMs").asLong()).isGreaterThan(System.currentTimeMillis());
        String link = created.path("url").asText();
        assertThat(link).endsWith("/s/" + code);
        assertThat(link).startsWith("http");

        ResponseEntity<JsonNode> first = rest.getForEntity("/api/shares/" + code, JsonNode.class);
        assertThat(first.getStatusCode()).isEqualTo(HttpStatus.OK);
        JsonNode detail = first.getBody();
        assertThat(detail.path("title").asText()).isEqualTo("夜晚漫游");
        assertThat(detail.path("ownerName").asText()).isEqualTo("小月");
        assertThat(detail.path("url").asText()).endsWith("/s/" + code);
        assertThat(detail.path("tracks")).hasSize(2);
        assertThat(detail.path("tracks").get(0).path("title").asText()).isEqualTo("青花瓷");
        assertThat(detail.path("tracks").get(1).path("id").asText()).isEqualTo("t2");
        assertThat(detail.path("viewCount").asInt()).isEqualTo(1);

        // Lower-case codes are accepted and views accumulate.
        ResponseEntity<JsonNode> second = rest.getForEntity("/api/shares/" + code.toLowerCase(), JsonNode.class);
        assertThat(second.getBody().path("viewCount").asInt()).isEqualTo(2);

        // The browser landing page renders the playlist and song list.
        ResponseEntity<String> page = rest.getForEntity("/s/" + code, String.class);
        assertThat(page.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(page.getBody()).contains("夜晚漫游").contains("青花瓷").contains("周杰伦");
    }

    @Test
    void shareWithoutExpiryHasNoExpiresAtAndStoresCover() {
        Map<String, Object> body = Map.of(
                "title", "收藏",
                "coverUrl", "https://example.com/cover.jpg",
                "tracks", List.of(track("t1", "Midnight Drive", "Lune")));
        JsonNode created = post("/api/shares", body, HttpStatus.CREATED);
        assertThat(created.has("expiresAtMs")).isFalse();
        JsonNode detail = rest.getForObject("/api/shares/" + created.path("code").asText(), JsonNode.class);
        assertThat(detail.path("coverUrl").asText()).isEqualTo("https://example.com/cover.jpg");
        assertThat(detail.path("description").asText()).isEmpty();
        // Anonymous shares get a generic owner label.
        assertThat(detail.path("ownerName").asText()).isEqualTo("Lune 听众");
    }

    @Test
    void shareValidationRejectsEmptyOrInvalidTracks() {
        String token = registerToken("校验");
        Map<String, Object> emptyBody = Map.of("title", "空歌单", "tracks", List.of());
        ResponseEntity<JsonNode> empty = rest.postForEntity("/api/shares", new HttpEntity<>(emptyBody, authHeaders(token)), JsonNode.class);
        assertThat(empty.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(empty.getBody().path("error").path("code").asText()).isEqualTo("validation_error");

        Map<String, Object> badTrack = Map.of("title", "坏歌单", "tracks", List.of(Map.of("id", "x")));
        ResponseEntity<JsonNode> invalid = rest.postForEntity("/api/shares", new HttpEntity<>(badTrack, authHeaders(token)), JsonNode.class);
        assertThat(invalid.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(invalid.getBody().path("error").path("code").asText()).isEqualTo("invalid_track");
    }

    @Test
    void expiredAndUnknownShareReturn410And404() {
        String token = registerToken("过期测试");
        Map<String, Object> body = Map.of("title", "过期分享", "tracks", List.of(track("t1", "A", "B")));
        JsonNode created = createShare(token, body);
        String code = created.path("code").asText();
        jdbc.update("UPDATE playlist_share SET expires_at = DATE_SUB(NOW(3), INTERVAL 1 DAY) WHERE code = ?", code);

        ResponseEntity<JsonNode> expired = rest.getForEntity("/api/shares/" + code, JsonNode.class);
        assertThat(expired.getStatusCode()).isEqualTo(HttpStatus.GONE);
        assertThat(expired.getBody().path("error").path("code").asText()).isEqualTo("share_expired");

        ResponseEntity<JsonNode> missing = rest.getForEntity("/api/shares/ZZZZZZZZ", JsonNode.class);
        assertThat(missing.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(missing.getBody().path("error").path("code").asText()).isEqualTo("share_not_found");
    }

    @Test
    void roomLifecycleSyncsPlaybackAndEnforcesPermissions() {
        Map<String, Object> createBody = Map.of(
                "name", "周五夜聊",
                "nickname", "房主",
                "allowGuestControl", true,
                "queue", List.of(track("a", "第一首", "歌手"), track("b", "第二首", "歌手")),
                "currentIndex", 0,
                "positionMs", 1500,
                "isPlaying", true);
        JsonNode created = post("/api/rooms", createBody, HttpStatus.CREATED);
        String code = created.path("code").asText();
        String hostToken = created.path("hostToken").asText();
        String hostMember = created.path("memberToken").asText();
        assertThat(code).hasSize(6);
        assertThat(created.path("room").path("members")).hasSize(1);
        assertThat(created.path("room").path("stateVersion").asLong()).isEqualTo(1);

        // Second member joins.
        ResponseEntity<JsonNode> joinedRes = rest.postForEntity(
                "/api/rooms/" + code + "/join",
                new HttpEntity<>(Map.of("nickname", "朋友"), jsonHeaders()),
                JsonNode.class);
        assertThat(joinedRes.getStatusCode()).isEqualTo(HttpStatus.OK);
        String guestMember = joinedRes.getBody().path("memberToken").asText();
        assertThat(joinedRes.getBody().path("room").path("members")).hasSize(2);
        assertThat(joinedRes.getBody().path("room").path("hostName").asText()).isEqualTo("房主");

        // State is readable by both members, not by strangers.
        ResponseEntity<JsonNode> guestState = rest.getForEntity(
                "/api/rooms/" + code + "?memberToken=" + guestMember, JsonNode.class);
        assertThat(guestState.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(guestState.getBody().path("queue")).hasSize(2);
        assertThat(guestState.getBody().path("serverNowMs").asLong()).isGreaterThan(0);
        ResponseEntity<JsonNode> stranger = rest.getForEntity(
                "/api/rooms/" + code + "?memberToken=nope", JsonNode.class);
        assertThat(stranger.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(stranger.getBody().path("error").path("code").asText()).isEqualTo("not_a_member");

        // Guest may control playback while guest control is on.
        ResponseEntity<JsonNode> guestUpdate = rest.exchange(
                "/api/rooms/" + code + "/state",
                HttpMethod.PUT,
                new HttpEntity<>(Map.of("memberToken", guestMember, "currentIndex", 1, "positionMs", 4200, "isPlaying", false), jsonHeaders()),
                JsonNode.class);
        assertThat(guestUpdate.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(guestUpdate.getBody().path("currentIndex").asInt()).isEqualTo(1);
        assertThat(guestUpdate.getBody().path("positionMs").asLong()).isEqualTo(4200);
        assertThat(guestUpdate.getBody().path("isPlaying").asBoolean()).isFalse();
        assertThat(guestUpdate.getBody().path("stateVersion").asLong()).isEqualTo(2);

        // Guest may not change queue or room settings.
        ResponseEntity<JsonNode> guestQueue = rest.exchange(
                "/api/rooms/" + code + "/state",
                HttpMethod.PUT,
                new HttpEntity<>(Map.of("memberToken", guestMember, "queue", List.of(track("c", "越权", "X"))), jsonHeaders()),
                JsonNode.class);
        assertThat(guestQueue.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(guestQueue.getBody().path("error").path("code").asText()).isEqualTo("guest_not_allowed");

        // Host turns off guest control -> guest updates are rejected.
        ResponseEntity<JsonNode> hostUpdate = rest.exchange(
                "/api/rooms/" + code + "/state",
                HttpMethod.PUT,
                new HttpEntity<>(Map.of(
                        "memberToken", hostToken,
                        "currentIndex", 0,
                        "positionMs", 0,
                        "isPlaying", true,
                        "allowGuestControl", false,
                        "queue", List.of(track("a", "第一首", "歌手"), track("b", "第二首", "歌手"), track("c", "第三首", "歌手"))), jsonHeaders()),
                JsonNode.class);
        assertThat(hostUpdate.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(hostUpdate.getBody().path("allowGuestControl").asBoolean()).isFalse();
        assertThat(hostUpdate.getBody().path("queue")).hasSize(3);
        assertThat(hostUpdate.getBody().path("stateVersion").asLong()).isEqualTo(3);

        ResponseEntity<JsonNode> blocked = rest.exchange(
                "/api/rooms/" + code + "/state",
                HttpMethod.PUT,
                new HttpEntity<>(Map.of("memberToken", guestMember, "isPlaying", false), jsonHeaders()),
                JsonNode.class);
        assertThat(blocked.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(blocked.getBody().path("error").path("code").asText()).isEqualTo("guest_control_disabled");

        // Guest cannot close the room.
        ResponseEntity<JsonNode> guestClose = rest.postForEntity(
                "/api/rooms/" + code + "/close",
                new HttpEntity<>(Map.of("memberToken", guestMember), jsonHeaders()),
                JsonNode.class);
        assertThat(guestClose.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(guestClose.getBody().path("error").path("code").asText()).isEqualTo("not_host");

        // Guest leaves -> only host remains.
        ResponseEntity<Void> leave = rest.postForEntity(
                "/api/rooms/" + code + "/leave",
                new HttpEntity<>(Map.of("memberToken", guestMember), jsonHeaders()),
                Void.class);
        assertThat(leave.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
        JsonNode afterLeave = rest.getForObject("/api/rooms/" + code + "?memberToken=" + hostToken, JsonNode.class);
        assertThat(afterLeave.path("members")).hasSize(1);
        assertThat(afterLeave.path("members").get(0).path("isHost").asBoolean()).isTrue();

        // Host leaving closes the room: the left host token is no longer a
        // member and new joins are rejected because the room is closed.
        rest.postForEntity("/api/rooms/" + code + "/leave", new HttpEntity<>(Map.of("memberToken", hostMember), jsonHeaders()), Void.class);
        ResponseEntity<JsonNode> leftHostState = rest.getForEntity("/api/rooms/" + code + "?memberToken=" + hostToken, JsonNode.class);
        assertThat(leftHostState.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(jdbc.queryForObject("SELECT closed FROM listen_room WHERE code = ?", Boolean.class, code)).isTrue();
        ResponseEntity<JsonNode> joinClosed = rest.postForEntity(
                "/api/rooms/" + code + "/join",
                new HttpEntity<>(Map.of("nickname", "迟到的人"), jsonHeaders()),
                JsonNode.class);
        assertThat(joinClosed.getStatusCode()).isEqualTo(HttpStatus.GONE);
        assertThat(joinClosed.getBody().path("error").path("code").asText()).isEqualTo("room_closed");
    }

    @Test
    void everyMemberCanAddTracksToSharedQueueEvenWithoutPlaybackControl() {
        Map<String, Object> createBody = Map.of(
                "name", "加歌测试",
                "nickname", "房主",
                "allowGuestControl", true,
                "queue", List.of(track("a", "第一首", "歌手")),
                "currentIndex", 0,
                "positionMs", 1000,
                "isPlaying", true);
        JsonNode created = post("/api/rooms", createBody, HttpStatus.CREATED);
        String code = created.path("code").asText();
        String hostToken = created.path("memberToken").asText();
        ResponseEntity<JsonNode> joinedRes = rest.postForEntity(
                "/api/rooms/" + code + "/join",
                new HttpEntity<>(Map.of("nickname", "朋友"), jsonHeaders()),
                JsonNode.class);
        String guestToken = joinedRes.getBody().path("memberToken").asText();

        // Host revokes playback control: guests still may add songs.
        rest.exchange("/api/rooms/" + code + "/state", HttpMethod.PUT,
                new HttpEntity<>(Map.of("memberToken", hostToken, "allowGuestControl", false), jsonHeaders()),
                JsonNode.class);

        ResponseEntity<JsonNode> added = rest.postForEntity(
                "/api/rooms/" + code + "/queue",
                new HttpEntity<>(Map.of("memberToken", guestToken, "track", track("b", "朋友点的歌", "歌手")), jsonHeaders()),
                JsonNode.class);
        assertThat(added.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(added.getBody().path("queue")).hasSize(2);
        assertThat(added.getBody().path("queue").get(1).path("title").asText()).isEqualTo("朋友点的歌");
        assertThat(added.getBody().path("allowGuestControl").asBoolean()).isFalse();
        long versionAfterAdd = added.getBody().path("stateVersion").asLong();
        // The playback clock keeps advancing while the queue changes.
        assertThat(added.getBody().path("positionMs").asLong()).isGreaterThanOrEqualTo(1000);

        // Adding the same track id twice does not duplicate it.
        ResponseEntity<JsonNode> duplicate = rest.postForEntity(
                "/api/rooms/" + code + "/queue",
                new HttpEntity<>(Map.of("memberToken", hostToken, "track", track("b", "朋友点的歌", "歌手")), jsonHeaders()),
                JsonNode.class);
        assertThat(duplicate.getBody().path("queue")).hasSize(2);
        assertThat(duplicate.getBody().path("stateVersion").asLong()).isEqualTo(versionAfterAdd + 1);

        // Both members observe the updated queue.
        ResponseEntity<JsonNode> hostState = rest.getForEntity("/api/rooms/" + code + "?memberToken=" + hostToken, JsonNode.class);
        assertThat(hostState.getBody().path("queue")).hasSize(2);

        // Non-members cannot add tracks.
        ResponseEntity<JsonNode> stranger = rest.postForEntity(
                "/api/rooms/" + code + "/queue",
                new HttpEntity<>(Map.of("memberToken", "nope", "track", track("c", "陌生人", "X")), jsonHeaders()),
                JsonNode.class);
        assertThat(stranger.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);
    }

    @Test
    void roomErrorsForUnknownRoomAndInvalidPayload() {
        ResponseEntity<JsonNode> unknown = rest.getForEntity("/api/rooms/ABC123?memberToken=x", JsonNode.class);
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(unknown.getBody().path("error").path("code").asText()).isEqualTo("room_not_found");

        JsonNode emptyQueue = post("/api/rooms", Map.of("nickname", "房主", "queue", List.of()), HttpStatus.BAD_REQUEST);
        assertThat(emptyQueue.path("error").path("code").asText()).isEqualTo("validation_error");
    }
}
