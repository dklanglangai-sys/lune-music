package com.lune.music.server.auth;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public final class AuthModels {

    private AuthModels() {
    }

    public record RegisterRequest(
            @NotBlank @Size(min = 3, max = 24) String username,
            @NotBlank @Size(min = 6, max = 64) String password,
            @Size(max = 24) String nickname) {
    }

    public record LoginRequest(
            @NotBlank @Size(max = 64) String username,
            @NotBlank @Size(max = 64) String password) {
    }

    public record UserView(long id, String username, String nickname) {
    }

    public record AuthResponse(String token, UserView user) {
    }
}
