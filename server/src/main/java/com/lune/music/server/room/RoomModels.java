package com.lune.music.server.room;

import java.util.List;

import com.fasterxml.jackson.databind.JsonNode;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public final class RoomModels {

    private RoomModels() {
    }

    public record CreateRoomRequest(
            @Size(max = 100) String name,
            @NotBlank @Size(max = 80) String nickname,
            Boolean allowGuestControl,
            @NotEmpty @Size(max = 500) List<@NotNull JsonNode> queue,
            @Min(0) Integer currentIndex,
            @Min(0) @Max(86_400_000L) Long positionMs,
            Boolean isPlaying) {
    }

    public record JoinRoomRequest(
            @NotBlank @Size(max = 80) String nickname) {
    }

    public record UpdateStateRequest(
            @NotBlank String memberToken,
            @Min(0) Integer currentIndex,
            @Min(0) @Max(86_400_000L) Long positionMs,
            Boolean isPlaying,
            @Size(max = 500) List<@NotNull JsonNode> queue,
            Boolean allowGuestControl) {
    }

    public record MemberTokenRequest(@NotBlank String memberToken) {
    }

    /** Any active member (host or guest) may append a track to the room queue. */
    public record AddTrackRequest(@NotBlank String memberToken, @NotNull JsonNode track) {
    }

    public record MemberView(String nickname, boolean isHost, long joinedAtMs) {
    }

    public record RoomStateResponse(
            String code,
            String name,
            String hostName,
            boolean allowGuestControl,
            boolean closed,
            int currentIndex,
            long positionMs,
            boolean isPlaying,
            List<JsonNode> queue,
            long stateVersion,
            long stateUpdatedAtMs,
            long serverNowMs,
            List<MemberView> members) {
    }

    public record RoomSessionResponse(
            String code,
            String memberToken,
            String hostToken,
            RoomStateResponse room) {
    }

    public record RoomJoinResponse(
            String code,
            String memberToken,
            RoomStateResponse room) {
    }

    public record OkResponse(boolean ok) {
    }
}
