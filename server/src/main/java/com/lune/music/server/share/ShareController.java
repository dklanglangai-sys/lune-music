package com.lune.music.server.share;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;

import com.lune.music.server.share.ShareModels.CreateShareRequest;
import com.lune.music.server.share.ShareModels.ShareCreatedResponse;
import com.lune.music.server.share.ShareModels.ShareDetailResponse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;

@RestController
@RequestMapping("/api/shares")
public class ShareController {

    private final ShareService shareService;

    public ShareController(ShareService shareService) {
        this.shareService = shareService;
    }

    /**
     * Uploading a playlist snapshot is anonymous: no account or login is
     * required. The returned link points at the human readable /s/{code} page.
     */
    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public ShareCreatedResponse create(@Valid @RequestBody CreateShareRequest request,
                                       HttpServletRequest httpRequest) {
        return shareService.create(request, baseUrl(httpRequest));
    }

    /** Reading a share by link/code stays public so friends can open it. */
    @GetMapping("/{code}")
    public ShareDetailResponse get(@PathVariable("code") String code, HttpServletRequest httpRequest) {
        return shareService.get(code, baseUrl(httpRequest));
    }

    static String baseUrl(HttpServletRequest request) {
        try {
            return ServletUriComponentsBuilder.fromRequestUri(request)
                    .replacePath(null)
                    .replaceQuery(null)
                    .fragment(null)
                    .build()
                    .toUriString();
        } catch (Exception e) {
            return request.getScheme() + "://" + request.getServerName() + ":" + request.getServerPort();
        }
    }
}
