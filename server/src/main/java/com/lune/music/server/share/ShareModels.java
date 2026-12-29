package com.lune.music.server.share;

import java.util.List;

import com.fasterxml.jackson.databind.JsonNode;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public final class ShareModels {

    private ShareModels() {
    }

    public record CreateShareRequest(
            @NotBlank @Size(max = 200) String title,
            @Size(max = 1000) String description,
            @Size(max = 80) String ownerName,
            @Size(max = 1024) String coverUrl,
            @Min(0) @Max(365) Integer expiresInDays,
            @NotEmpty @Size(max = 500) List<@NotNull JsonNode> tracks) {
    }

    public record ShareCreatedResponse(
            String code,
            String title,
            int trackCount,
            long createdAtMs,
            Long expiresAtMs,
            String url) {
    }

    public record ShareDetailResponse(
            String code,
            String title,
            String description,
            String ownerName,
            String coverUrl,
            int trackCount,
            int viewCount,
            long createdAtMs,
            Long expiresAtMs,
            String url,
            List<JsonNode> tracks) {
    }
}
