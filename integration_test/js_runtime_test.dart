import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:local_music/models/source.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/source_runtime.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/utils/formatters.dart';

/// Device-side tests for the QuickJS runtime, host HTTP bridge and both data
/// source protocols. Run with:
///   flutter test integration_test/js_runtime_test.dart -d <device-id>
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const mfPlugin = r'''
module.exports = {
  platform: "Bridge Test",
  author: "Lune",
  version: "1.2.3",
  supportedSearchType: ["music"],
  userVariables: [{ key: "token", name: "Token", hint: "test token" }],
  async search(query, page, type) {
    const vars = env.getUserVariables();
    const res = await fetch("https://example.com/");
    const html = await res.text();
    const ax = require("axios");
    const axRes = await ax.get("https://example.com/", { responseType: "text" });
    await new Promise((resolve) => setTimeout(resolve, 40));
    const u = new URL("https://example.com/search?x=1");
    u.searchParams.set("q", query);
    const b64 = Buffer.from("Lune", "utf8").toString("base64");
    return {
      isEnd: true,
      data: [{
        id: "t1",
        title: "status=" + res.status + "/" + axRes.status + " token=" + vars.token + " b64=" + b64 + " html=" + (html.length > 50) + " q=" + u.searchParams.get("q"),
        artist: "Bridge",
        album: "Runtime",
        duration: 42,
        artwork: "https://example.com/cover.jpg"
      }]
    };
  },
  async getMediaSource(item, quality) {
    return { url: "https://example.com/audio.mp3", headers: { "X-Lune": "yes", "User-Agent": "LuneTest/1.0" }, quality: quality, maxAge: 0 };
  },
  async getLyric(item) {
    return { rawLrc: "[00:00.00]Hello from JS", translation: "[00:00.00]来自 JS 的问候" };
  }
};
''';

  const lxScript = r'''
/**
 * @name Bridge LX
 * @description integration test source
 * @version 2.0.0
 * @author Lune
 */
const { EVENT_NAMES, request, on, send, utils } = globalThis.lx;

function httpGet(url) {
  return new Promise((resolve, reject) => {
    request(url, { method: "GET" }, (err, resp, body) => {
      if (err) return reject(new Error(String(err)));
      resolve({ resp, body });
    });
  });
}

on(EVENT_NAMES.request, async ({ source, action, info }) => {
  if (action === "musicUrl") {
    const { resp, body } = await httpGet("https://example.com/");
    const sign = utils.crypto.md5(String(resp.statusCode));
    const zipped = await utils.zlib.deflate(Buffer.from("lune-zlib", "utf8"));
    const unzipped = await utils.zlib.inflate(zipped);
    const text = utils.buffer.bufToString(unzipped, "utf8");
    return "https://cdn.example.com/" + sign + "/" + body.length + "/" + text;
  }
  if (action === "lyric") {
    return { lyric: "[00:00.00]lx lyric", tlyric: "[00:00.00]lx translation" };
  }
  throw new Error("unsupported " + action);
});

send(EVENT_NAMES.inited, {
  openDevTools: false,
  sources: {
    kw: { name: "KW Test", type: "music", actions: ["musicUrl"], qualitys: ["128k", "320k"] },
    local: { name: "Local Test", type: "music", actions: ["musicUrl", "lyric"], qualitys: [] }
  }
});
''';

  testWidgets('MusicFree plugin: import, fetch/axios bridge, variables, lyric, resolve', (tester) async {
    final temp = await Directory.systemTemp.createTemp('lune_it_mf_');
    final storage = StorageService(overrideRoot: temp);
    await storage.init();
    await storage.writeMap('sources.json', {'version': 1, 'seeded': true, 'entries': [], 'settings': {}});
    final controller = SourceController(storage);
    await controller.init();

    final outcome = await controller.importScriptText(mfPlugin, fileName: 'bridge.js');
    expect(outcome.success, isTrue, reason: outcome.message);
    final entry = outcome.imported.first;
    expect(entry.format, SourceFormat.musicfree);
    expect(entry.name, 'Bridge Test');
    expect(entry.version, '1.2.3');
    expect(entry.userVariables.single.key, 'token');
    expect(entry.canSearch, isTrue);
    expect(entry.canLyric, isTrue);

    await controller.updateVariables(entry.id, {'token': 'abc123'});
    final fresh = controller.byId(entry.id)!;
    final res = await controller.searchSource(fresh, 'hello');
    expect(res.error, isNull);
    expect(res.tracks.length, 1);
    final title = res.tracks.first.title;
    expect(title, contains('status=200/200'));
    expect(title, contains('token=abc123'));
    expect(title, contains('b64=THVuZQ=='));
    expect(title, contains('html=true'));
    expect(title, contains('q=hello'));

    final track = res.tracks.first;
    final resolved = await controller.resolveTrack(track);
    expect(resolved.audio.url, 'https://example.com/audio.mp3');
    expect(resolved.audio.headers['X-Lune'], 'yes');
    expect(resolved.audio.headers['User-Agent'], 'LuneTest/1.0');

    final lyric = await controller.fetchLyric(track);
    expect(lyric.lyric, contains('Hello from JS'));
    expect(lyric.translation, contains('来自 JS 的问候'));

    final testResult = await controller.testSource(fresh.id);
    expect(testResult.ok, isTrue, reason: testResult.message);

    // Disabling must stop search from returning data.
    await controller.toggleSource(fresh.id, false);
    final disabled = await controller.searchSource(controller.byId(fresh.id)!, 'hello');
    expect(disabled.error, isNotNull);

    controller.dispose();
    await temp.delete(recursive: true);
  });

  testWidgets('LXMUSIC: events, lx.request callback, crypto.md5, zlib round-trip', (tester) async {
    final temp = await Directory.systemTemp.createTemp('lune_it_lx_');
    final storage = StorageService(overrideRoot: temp);
    await storage.init();
    await storage.writeMap('sources.json', {'version': 1, 'seeded': true, 'entries': [], 'settings': {}});
    final controller = SourceController(storage);
    await controller.init();

    final outcome = await controller.importScriptText(lxScript, fileName: 'bridge_lx.js');
    expect(outcome.success, isTrue, reason: outcome.message);
    final entry = outcome.imported.first;
    expect(entry.format, SourceFormat.lx);
    expect(entry.name, 'Bridge LX');
    expect(entry.version, '2.0.0');
    expect(entry.lxSources.map((e) => e.key).toSet(), {'kw', 'local'});

    final runtime = await JsSourceRuntime.forLx('Bridge LX', lxScript, name: 'Bridge LX');
    final result = await runtime.invokeLx('request', {
      'source': 'kw',
      'action': 'musicUrl',
      'info': {
        'type': '320k',
        'musicInfo': {'songmid': 'x', 'name': 'Test'}
      }
    });
    expect(result, isA<String>());
    final url = result as String;
    expect(url, startsWith('https://cdn.example.com/${md5Hex('200')}/'));
    expect(url, endsWith('/lune-zlib'));
    final parts = url.split('/');
    expect(parts.length, greaterThan(5));
    expect(int.parse(parts[4]), greaterThan(100));

    final lyric = await runtime.invokeLx('request', {
      'source': 'local',
      'action': 'lyric',
      'info': {
        'musicInfo': {'id': 'x'}
      }
    });
    expect((lyric as Map)['lyric'], contains('lx lyric'));
    expect(lyric['tlyric'], contains('lx translation'));

    runtime.dispose();
    controller.dispose();
    await temp.delete(recursive: true);
  });

  testWidgets('Errors are reported instead of crashing the runtime', (tester) async {
    final temp = await Directory.systemTemp.createTemp('lune_it_err_');
    final storage = StorageService(overrideRoot: temp);
    await storage.init();
    await storage.writeMap('sources.json', {'version': 1, 'seeded': true, 'entries': [], 'settings': {}});
    final controller = SourceController(storage);
    await controller.init();

    final broken = await controller.importScriptText('module.exports = { platform: "Broken", async search( { ', fileName: 'broken.js');
    expect(broken.success, isFalse);
    expect(broken.errors.first, contains('加载失败'));

    const throwing = '''
module.exports = {
  platform: "Throwing",
  async search() { throw new Error("boom from plugin"); }
};
''';
    final imported = await controller.importScriptText(throwing, fileName: 'throwing.js');
    expect(imported.success, isTrue, reason: imported.message);
    final res = await controller.searchSource(imported.imported.first, 'x');
    expect(res.error, contains('boom from plugin'));
    expect(res.tracks, isEmpty);

    controller.dispose();
    await temp.delete(recursive: true);
  });
}
