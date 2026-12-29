package com.lune.music.server.share;

import org.springframework.http.MediaType;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.ResponseBody;

import com.fasterxml.jackson.databind.JsonNode;
import com.lune.music.server.common.ApiException;
import com.lune.music.server.share.ShareModels.ShareDetailResponse;

/**
 * Browser landing page for share links ({@code /s/{code}}). Opening the link
 * in a browser shows the playlist information and song list; the app parses
 * the same link and imports the playlist directly.
 */
@Controller
public class SharePageController {

    private final ShareService shareService;

    public SharePageController(ShareService shareService) {
        this.shareService = shareService;
    }

    @GetMapping(value = "/s/{code}", produces = MediaType.TEXT_HTML_VALUE + ";charset=UTF-8")
    @ResponseBody
    public String page(@PathVariable("code") String code) {
        try {
            ShareDetailResponse share = shareService.get(code);
            StringBuilder sb = new StringBuilder();
            sb.append("<!doctype html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">")
                    .append("<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">")
                    .append("<title>").append(escape(share.title())).append(" · Lune 歌单分享</title>")
                    .append("<style>")
                    .append("body{margin:0;font-family:-apple-system,BlinkMacSystemFont,'PingFang SC','Microsoft YaHei',sans-serif;background:#f5f5f7;color:#1d1d1f;padding:28px 16px;}")
                    .append(".card{max-width:640px;margin:0 auto;background:#fff;border-radius:24px;padding:26px;box-shadow:0 12px 40px rgba(0,0,0,.08);}")
                    .append(".tag{display:inline-block;font-size:12px;font-weight:700;color:#ff5f5a;background:#ffeceb;padding:4px 10px;border-radius:999px;}")
                    .append("h1{margin:14px 0 6px;font-size:26px;letter-spacing:-.4px;}")
                    .append(".desc{color:#6e6e73;font-size:14px;line-height:1.6;margin:0 0 14px;}")
                    .append(".meta{color:#86868b;font-size:12.5px;margin-bottom:18px;}")
                    .append("ol{list-style:none;margin:0;padding:0;}")
                    .append("li{display:flex;gap:12px;align-items:center;padding:10px 0;border-bottom:1px solid #f0f0f2;}")
                    .append(".idx{width:26px;color:#b0b0b5;font-size:12px;font-weight:700;text-align:right;}")
                    .append(".t{font-weight:600;font-size:14.5px;}.a{color:#86868b;font-size:12px;margin-top:2px;}")
                    .append(".hint{margin-top:20px;color:#86868b;font-size:12.5px;line-height:1.6;}")
                    .append("code{background:#f5f5f7;border-radius:8px;padding:2px 6px;font-size:12px;}")
                    .append("</style></head><body><div class=\"card\">")
                    .append("<span class=\"tag\">Lune 歌单分享</span>")
                    .append("<h1>").append(escape(share.title())).append("</h1>");
            if (share.description() != null && !share.description().isBlank()) {
                sb.append("<p class=\"desc\">").append(escape(share.description())).append("</p>");
            }
            sb.append("<div class=\"meta\">分享者 ").append(escape(share.ownerName().isBlank() ? "Lune 听众" : share.ownerName()))
                    .append(" · 共 ").append(share.trackCount()).append(" 首歌曲</div><ol>");
            int index = 0;
            for (JsonNode track : share.tracks()) {
                index++;
                String title = track.path("title").asText("未知歌曲");
                String artist = track.path("artist").asText("未知歌手");
                sb.append("<li><span class=\"idx\">").append(String.format("%02d", index)).append("</span><div><div class=\"t\">")
                        .append(escape(title)).append("</div><div class=\"a\">").append(escape(artist)).append("</div></div></li>");
            }
            sb.append("</ol><p class=\"hint\">打开 Lune 音乐 App，在「我的 → 歌单分享」中粘贴本页链接，即可解析歌单列表并保存为自己的歌单。<br>链接：<code>")
                    .append(escape(share.url())).append("</code></p></div></body></html>");
            return sb.toString();
        } catch (ApiException e) {
            return "<!doctype html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\"><title>分享不可用</title></head>"
                    + "<body style=\"font-family:sans-serif;padding:40px;text-align:center;color:#1d1d1f\"><h2>"
                    + escape(e.getMessage()) + "</h2></body></html>";
        }
    }

    private static String escape(String raw) {
        if (raw == null) {
            return "";
        }
        return raw.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&#39;");
    }
}
