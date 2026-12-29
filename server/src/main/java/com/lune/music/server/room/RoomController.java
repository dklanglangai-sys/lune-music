package com.lune.music.server.room;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.lune.music.server.room.RoomModels.AddTrackRequest;
import com.lune.music.server.room.RoomModels.CreateRoomRequest;
import com.lune.music.server.room.RoomModels.JoinRoomRequest;
import com.lune.music.server.room.RoomModels.MemberTokenRequest;
import com.lune.music.server.room.RoomModels.RoomJoinResponse;
import com.lune.music.server.room.RoomModels.RoomSessionResponse;
import com.lune.music.server.room.RoomModels.RoomStateResponse;
import com.lune.music.server.room.RoomModels.UpdateStateRequest;

import jakarta.validation.Valid;

@RestController
@RequestMapping("/api/rooms")
public class RoomController {

    private final RoomService roomService;

    public RoomController(RoomService roomService) {
        this.roomService = roomService;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public RoomSessionResponse create(@Valid @RequestBody CreateRoomRequest request) {
        return roomService.create(request);
    }

    @PostMapping("/{code}/join")
    public RoomJoinResponse join(@PathVariable("code") String code, @Valid @RequestBody JoinRoomRequest request) {
        return roomService.join(code, request);
    }

    @GetMapping("/{code}")
    public RoomStateResponse state(@PathVariable("code") String code,
                                   @RequestParam("memberToken") String memberToken) {
        return roomService.getState(code, memberToken);
    }

    /** Adds a track to the shared queue; open to every active room member. */
    @PostMapping("/{code}/queue")
    public RoomStateResponse addTrack(@PathVariable("code") String code,
                                      @Valid @RequestBody AddTrackRequest request) {
        return roomService.addTrack(code, request);
    }

    @PutMapping("/{code}/state")
    public RoomStateResponse updateState(@PathVariable("code") String code,
                                         @Valid @RequestBody UpdateStateRequest request) {
        return roomService.updateState(code, request);
    }

    @PostMapping("/{code}/leave")
    public ResponseEntity<Void> leave(@PathVariable("code") String code,
                                      @Valid @RequestBody MemberTokenRequest request) {
        roomService.leave(code, request.memberToken());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{code}/close")
    public ResponseEntity<Void> close(@PathVariable("code") String code,
                                      @Valid @RequestBody MemberTokenRequest request) {
        roomService.close(code, request.memberToken());
        return ResponseEntity.noContent().build();
    }
}
