import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';
import 'package:http/http.dart' as http;

import '../models/source.dart';
import '../utils/formatters.dart';
import 'js_bootstrap.dart';

class SourceRuntimeException implements Exception {
  final String message;
  SourceRuntimeException(this.message);
  @override
  String toString() => message;
}

class MusicFreeMeta {
  final String platform;
  final String author;
  final String version;
  final String srcUrl;
  final String description;
  final String homepage;
  final List<String> searchTypes;
  final List<SourceUserVariable> userVariables;
  final List<String> methods;

  const MusicFreeMeta({
    required this.platform,
    required this.author,
    required this.version,
    this.srcUrl = '',
    this.description = '',
    this.homepage = '',
    this.searchTypes = const [],
    this.userVariables = const [],
    this.methods = const [],
  });
}

class LxInitResult {
  final List<LxSourceInfo> sources;
  final List<String> handlers;
  const LxInitResult({required this.sources, required this.handlers});
}

/// One isolated QuickJS runtime bound to a single data source. Host calls are
/// executed in Dart and resolved back into the JS event loop; tasks are polled
/// with a deadline so a misbehaving script can never hang the UI.
class JsSourceRuntime {
  JsSourceRuntime._(this.label, this._onLog);

  final String label;
  final void Function(String level, String message)? _onLog;
  JavascriptRuntime? _rt;
  bool _disposed = false;
  bool _pumping = false;
  final http.Client _client = http.Client();
  final Map<int, http.Client> _lxClients = {};
  final Set<Timer> _timers = {};
  final Map<int, Timer> _intervals = {};
  final Random _random = Random.secure();

  bool get isAlive => !_disposed && _rt != null;

  /// Third-party CommonJS modules that MusicFree plugins commonly `require()`.
  /// They are bundled as assets and injected lazily per runtime.
  static const Map<String, String> bundledLibs = {
    'cheerio': 'assets/js_libs/cheerio.min.js',
    'crypto-js': 'assets/js_libs/crypto-js.min.js',
    'he': 'assets/js_libs/he.min.js',
    'big-integer': 'assets/js_libs/big-integer.min.js',
    'dayjs': 'assets/js_libs/dayjs.min.js',
    'qs': 'assets/js_libs/qs.min.js',
  };
  static final Map<String, String> _libCache = {};

  static List<String> requiredLibsFor(String source) {
    final found = <String>{};
    final re = RegExp(r'''require\(\s*["']([^"']+)["']\s*\)''');
    for (final m in re.allMatches(source)) {
      final name = m.group(1) ?? '';
      if (bundledLibs.containsKey(name)) found.add(name);
    }
    return found.toList();
  }

  static Future<String> _loadLib(String name) async {
    final cached = _libCache[name];
    if (cached != null) return cached;
    final asset = bundledLibs[name];
    if (asset == null) throw SourceRuntimeException('未内置依赖 $name');
    final text = await rootBundle.loadString(asset);
    _libCache[name] = text;
    return text;
  }

  static Future<JsSourceRuntime> _create(
    String label,
    void Function(String, String)? onLog, {
    List<String> libs = const [],
  }) async {
    final runtime = JsSourceRuntime._(label, onLog);
    final contents = <String, String>{};
    for (final name in libs) {
      try {
        contents[name] = await _loadLib(name);
      } catch (e) {
        onLog?.call('warn', '内置依赖 $name 加载失败：$e');
      }
    }
    await runtime._boot(contents);
    return runtime;
  }

  static Future<JsSourceRuntime> forMusicFree(
    String label,
    String source, {
    Map<String, String> variables = const {},
    String filename = 'plugin.js',
    void Function(String, String)? onLog,
  }) async {
    final runtime = await _create(label, onLog, libs: requiredLibsFor(source));
    try {
      runtime._loadMusicFree(source, variables, filename);
      return runtime;
    } catch (e) {
      runtime.dispose();
      rethrow;
    }
  }

  MusicFreeMeta? _mfMeta;
  MusicFreeMeta get musicFreeMeta => _mfMeta ?? const MusicFreeMeta(platform: '', author: '', version: '0.0.0');

  static Future<JsSourceRuntime> forLx(
    String label,
    String source, {
    required String name,
    String description = '',
    String version = '',
    String author = '',
    String homepage = '',
    void Function(String, String)? onLog,
  }) async {
    final runtime = await _create(label, onLog);
    try {
      await runtime._loadLx(source, name: name, description: description, version: version, author: author, homepage: homepage);
      return runtime;
    } catch (e) {
      runtime.dispose();
      rethrow;
    }
  }

  Future<void> _boot(Map<String, String> libSources) async {
    _rt = getJavascriptRuntime(xhr: false);
    final rt = _rt!;
    rt.onMessage('LuneQueue', (_) {
      // Never evaluate JS re-entrantly from inside a JS -> Dart callback.
      scheduleMicrotask(_pumpHostQueue);
    });
    rt.onMessage('LuneSync', (dynamic args) => _handleSync(args));
    rt.onMessage('LuneLog', (dynamic args) {
      if (args is Map) {
        _onLog?.call(args['level']?.toString() ?? 'log', args['message']?.toString() ?? '');
      }
    });
    rt.onMessage('LuneTimer', (dynamic args) {
      if (args is! Map) return;
      final id = (args['id'] as num?)?.toInt() ?? 0;
      final ms = (args['ms'] as num?)?.toInt() ?? 0;
      late Timer timer;
      timer = Timer(Duration(milliseconds: ms.clamp(0, 120000)), () {
        _timers.remove(timer);
        _fireTimer(id, false);
      });
      _timers.add(timer);
    });
    rt.onMessage('LuneInterval', (dynamic args) {
      if (args is! Map) return;
      final id = (args['id'] as num?)?.toInt() ?? 0;
      final ms = (args['ms'] as num?)?.toInt() ?? 100;
      _intervals[id]?.cancel();
      _intervals[id] = Timer.periodic(Duration(milliseconds: ms.clamp(20, 600000)), (_) {
        _fireTimer(id, true);
      });
    });
    _eval(kJsPrelude);
    for (final entry in libSources.entries) {
      _injectLibrary(entry.key, entry.value);
    }
  }

  void _injectLibrary(String name, String code) {
    final rt = _rt!;
    JsEvalResult result;
    if (name == 'cheerio') {
      // Pre-bundled as an IIFE that assigns `var __cheerioBundle = ...`.
      result = rt.evaluate('$code\n;globalThis.__luneLibs[${jsonEncode(name)}] = __cheerioBundle;', sourceUrl: '$name.min.js');
    } else {
      // UMD libraries detect CommonJS through `module` / `exports`.
      final wrapped = '(function(){ var module = { exports: {} }; var exports = module.exports;'
          ' (function(module, exports, global, window, self){ $code \n})(module, exports, globalThis, globalThis, globalThis);'
          ' return module.exports; })()';
      result = rt.evaluate('globalThis.__luneLibs[${jsonEncode(name)}] = $wrapped;', sourceUrl: '$name.min.js');
    }
    if (result.isError) {
      _onLog?.call('warn', '内置依赖 $name 注入失败：${_cleanError(result.stringResult)}');
    }
  }

  void _fireTimer(int id, bool repeat) {
    if (_disposed || _rt == null) return;
    try {
      _rt!.evaluate('__luneFireTimer($id, ${repeat ? 'true' : 'false'})');
    } catch (_) {}
  }

  void _loadMusicFree(String source, Map<String, String> variables, String filename) {
    _eval(kMusicFreeLoader);
    // Wrap the plugin body in a CommonJS factory. The body is embedded as code
    // (not a JSON string) so syntax errors point at real lines and huge bundles
    // do not need double escaping.
    final wrapped = '(function(module, exports, require, env, __filename, __dirname){\n$source\n})';
    final factoryResult = _rt!.evaluate('globalThis.__luneFactory = $wrapped;', sourceUrl: filename);
    if (factoryResult.isError) {
      throw SourceRuntimeException(_cleanError(factoryResult.stringResult));
    }
    final varsJson = jsonEncode(variables);
    final res = _rt!.evaluate('__luneMFInit(${jsonEncode(varsJson)}, ${jsonEncode(filename)})');
    if (res.isError) {
      throw SourceRuntimeException(_cleanError(res.stringResult));
    }
    try {
      final decoded = jsonDecode(res.stringResult);
      if (decoded is Map) _mfMeta = _metaFromMap(decoded);
    } catch (_) {
      _mfMeta = null;
    }
  }

  Future<void> _loadLx(
    String source, {
    required String name,
    required String description,
    required String version,
    required String author,
    required String homepage,
  }) async {
    _eval(kLxLoader);
    final info = {
      'name': name,
      'description': description,
      'version': version,
      'author': author,
      'homepage': homepage,
      'rawScript': '',
    };
    _eval('__luneLXInit(${jsonEncode(jsonEncode(info))})');
    final result = _rt!.evaluate(source, sourceUrl: '$name.js');
    if (result.isError) {
      throw SourceRuntimeException(_cleanError(result.stringResult));
    }
    // Some LX scripts send `inited` from an async IIFE or after a microtask.
    // Pump the QuickJS job queue for a short window before declaring failure.
    Map? state;
    final sw = Stopwatch()..start();
    while (sw.elapsed < const Duration(milliseconds: 2500) && !_disposed) {
      _rt!.executePendingJob();
      final raw = _evalJson('__luneLXState()');
      if (raw is Map && raw['inited'] != null) {
        state = raw;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    if (state == null) {
      throw SourceRuntimeException('脚本执行完成，但没有发送 inited 事件，无法确认初始化成功');
    }
    final inited = Map<String, dynamic>.from(state['inited'] as Map);
    final sourcesMap = inited['sources'];
    if (sourcesMap is! Map || sourcesMap.isEmpty) {
      throw SourceRuntimeException('inited 事件缺少 sources 字段');
    }
    final sources = <LxSourceInfo>[];
    sourcesMap.forEach((key, value) {
      if (value is Map) {
        sources.add(LxSourceInfo.fromJson({
          ...Map<String, dynamic>.from(value),
          'key': key.toString(),
        }));
      }
    });
    _lxInited = inited;
    _lxSources = sources;
  }

  Map<String, dynamic>? _lxInited;
  List<LxSourceInfo>? _lxSources;

  MusicFreeMeta _metaFromMap(Map map) {
    final m = Map<String, dynamic>.from(map);
    return MusicFreeMeta(
      platform: m['platform']?.toString() ?? '',
      author: m['author']?.toString() ?? '',
      version: m['version']?.toString() ?? '0.0.0',
      srcUrl: m['srcUrl']?.toString() ?? '',
      description: m['description']?.toString() ?? '',
      homepage: m['homepage']?.toString() ?? '',
      searchTypes: (m['supportedSearchType'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      userVariables: (m['userVariables'] as List?)
              ?.whereType<Map>()
              .map((e) => SourceUserVariable.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      methods: (m['methods'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    );
  }

  LxInitResult get lxInitResult => LxInitResult(
        sources: _lxSources ?? const [],
        handlers: const ['request'],
      );

  Map<String, dynamic>? get lxInited => _lxInited;

  void setVariables(Map<String, String> variables) {
    if (_disposed || _rt == null) return;
    final varsJson = jsonEncode(variables);
    _rt!.evaluate('__luneMFSetVars(${jsonEncode(varsJson)})');
  }

  // -------------------------------------------------------------- public API

  Future<dynamic> invokeMusicFree(String method, List<dynamic> args, {Duration timeout = const Duration(seconds: 30)}) async {
    _ensureAlive();
    final argsJson = jsonEncode(args);
    final start = _rt!.evaluate('__luneMFInvoke(${jsonEncode(method)}, ${jsonEncode(argsJson)})');
    if (start.isError) throw SourceRuntimeException(_cleanError(start.stringResult));
    final taskId = int.tryParse(start.stringResult.trim());
    if (taskId == null) throw SourceRuntimeException('无法启动插件方法 $method');
    return _pollTask(taskId, timeout);
  }

  Future<dynamic> invokeLx(String event, Map<String, dynamic> payload, {Duration timeout = const Duration(seconds: 30)}) async {
    _ensureAlive();
    final payloadJson = jsonEncode(payload);
    final start = _rt!.evaluate('__luneLXInvoke(${jsonEncode(event)}, ${jsonEncode(payloadJson)})');
    if (start.isError) throw SourceRuntimeException(_cleanError(start.stringResult));
    final taskId = int.tryParse(start.stringResult.trim());
    if (taskId == null) throw SourceRuntimeException('无法启动事件 $event');
    return _pollTask(taskId, timeout);
  }

  Future<dynamic> _pollTask(int taskId, Duration timeout) async {
    final sw = Stopwatch()..start();
    while (!_disposed) {
      final rt = _rt;
      if (rt == null) throw SourceRuntimeException('运行时已关闭');
      rt.executePendingJob();
      final poll = rt.evaluate('__lunePoll($taskId)');
      if (poll.isError) throw SourceRuntimeException(_cleanError(poll.stringResult));
      Map<String, dynamic> state;
      try {
        state = Map<String, dynamic>.from(jsonDecode(poll.stringResult) as Map);
      } catch (_) {
        throw SourceRuntimeException('脚本返回了无法解析的结果');
      }
      final status = state['status']?.toString();
      if (status == 'done') {
        final value = state['value'];
        if (value is String) {
          if (value == 'null') return null;
          try {
            return jsonDecode(value);
          } catch (_) {
            return value;
          }
        }
        return value;
      }
      if (status == 'error') {
        throw SourceRuntimeException(_cleanError(state['error']?.toString() ?? '脚本执行失败'));
      }
      if (status == 'missing') {
        throw SourceRuntimeException('脚本任务已丢失');
      }
      if (sw.elapsed > timeout) {
        throw SourceRuntimeException('脚本执行超时（${timeout.inSeconds} 秒）');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    throw SourceRuntimeException('运行时已关闭');
  }

  void _ensureAlive() {
    if (_disposed || _rt == null) throw SourceRuntimeException('运行时已关闭');
  }

  dynamic _eval(String code) {
    final rt = _rt;
    if (rt == null) throw SourceRuntimeException('运行时尚未初始化');
    final res = rt.evaluate(code);
    if (res.isError) throw SourceRuntimeException(_cleanError(res.stringResult));
    return res.stringResult;
  }

  dynamic _evalJson(String code) {
    final raw = _eval(code);
    if (raw == null) return null;
    final s = raw.toString();
    if (s.isEmpty || s == 'undefined' || s == 'null') return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return s;
    }
  }

  String _cleanError(String raw) {
    var s = raw.trim();
    if (s.startsWith('JSError: ')) s = s.substring('JSError: '.length);
    return s;
  }

  // ------------------------------------------------------------ host bridge

  Future<void> _pumpHostQueue() async {
    if (_pumping || _disposed || _rt == null) return;
    _pumping = true;
    try {
      final rt = _rt!;
      final take = rt.evaluate('__luneTakeQueue()');
      if (take.isError) return;
      final decoded = jsonDecode(take.stringResult);
      if (decoded is! List || decoded.isEmpty) return;
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final id = (item['id'] as num?)?.toInt();
        final method = item['method']?.toString() ?? '';
        final payload = item['payload'] is Map ? Map<String, dynamic>.from(item['payload'] as Map) : <String, dynamic>{};
        if (id == null) continue;
        unawaited(_dispatchHostCall(id, method, payload));
      }
    } catch (e) {
      debugPrint('host queue pump error: $e');
    } finally {
      _pumping = false;
    }
  }

  Future<void> _dispatchHostCall(int id, String method, Map<String, dynamic> payload) async {
    try {
      if (method == 'http') {
        final result = await _handleHttp(payload);
        _resolveHost(id, true, jsonEncode(result));
      } else if (method == 'lxRequest') {
        await _handleLxRequest(payload);
      } else if (method == 'lxCancel') {
        final reqId = (payload['id'] as num?)?.toInt();
        if (reqId != null) {
          _lxClients.remove(reqId)?.close();
        }
      } else {
        _resolveHost(id, false, '未知宿主调用: $method');
      }
    } catch (e) {
      if (method == 'lxRequest') {
        final reqId = (payload['id'] as num?)?.toInt();
        if (reqId != null) {
          _lxCallback(reqId, _friendlyNetError(e), null, null);
        }
      } else {
        _resolveHost(id, false, _friendlyNetError(e));
      }
    }
  }

  void _resolveHost(int id, bool ok, String dataJson) {
    if (_disposed || _rt == null) return;
    try {
      final rt = _rt!;
      rt.evaluate('__luneResolve($id, ${ok ? 'true' : 'false'}, ${jsonEncode(dataJson)})');
      rt.executePendingJob();
    } catch (e) {
      debugPrint('resolve host error: $e');
    }
  }

  String _friendlyNetError(Object e) {
    if (e is TimeoutException) return '请求超时，请检查网络或稍后重试';
    if (e is SocketException) return '网络连接失败：${e.message}';
    if (e is HandshakeException) return 'TLS 握手失败：${e.message}';
    if (e is HttpException) return 'HTTP 错误：${e.message}';
    if (e is SourceRuntimeException) return e.message;
    final s = e.toString();
    if (s.startsWith('Exception: ')) return s.substring('Exception: '.length);
    return s;
  }

  Future<Map<String, dynamic>> _handleHttp(Map<String, dynamic> payload) async {
    final url = payload['url']?.toString() ?? '';
    final method = (payload['method']?.toString() ?? 'GET').toUpperCase();
    final headers = <String, String>{};
    if (payload['headers'] is Map) {
      (payload['headers'] as Map).forEach((k, v) => headers[k.toString()] = v.toString());
    }
    final body = payload['body']?.toString();
    final timeoutMs = ((payload['timeout'] as num?)?.toInt() ?? 30000).clamp(1000, 60000);
    final responseType = payload['responseType']?.toString() ?? 'text';
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw SourceRuntimeException('仅允许 http / https 请求：$url');
    }
    final req = http.Request(method, uri);
    req.followRedirects = true;
    req.maxRedirects = 5;
    headers.forEach((k, v) {
      final lower = k.toLowerCase();
      // Let Dart's HTTP client negotiate and transparently decode gzip.
      // Forwarding "br" would make servers return Brotli, which dart:io
      // cannot decompress.
      if (lower == 'content-length' || lower == 'accept-encoding') return;
      req.headers[k] = v;
    });
    if (body != null && method != 'GET' && method != 'HEAD') {
      req.body = body;
    } else if (body != null && method == 'GET') {
      // Some scripts still send a body with GET; keep it for compatibility.
      req.body = body;
    }
    final streamed = await _client.send(req).timeout(Duration(milliseconds: timeoutMs));
    final bytes = await streamed.stream.toBytes().timeout(Duration(milliseconds: timeoutMs));
    if (bytes.length > 12 * 1024 * 1024) {
      throw SourceRuntimeException('响应内容超过 12MB 限制');
    }
    final respHeaders = <String, String>{};
    streamed.headers.forEach((k, v) => respHeaders[k.toLowerCase()] = v);
    final isBase64 = responseType == 'base64';
    final text = isBase64 ? base64Encode(bytes) : utf8.decode(bytes, allowMalformed: true);
    return {
      'status': streamed.statusCode,
      'statusText': streamed.reasonPhrase ?? '',
      'headers': respHeaders,
      'body': text,
      'isBase64': isBase64,
      'url': streamed.request?.url.toString() ?? url,
    };
  }

  Future<void> _handleLxRequest(Map<String, dynamic> payload) async {
    final id = (payload['id'] as num?)?.toInt() ?? 0;
    final url = payload['url']?.toString() ?? '';
    final options = payload['options'] is Map ? Map<String, dynamic>.from(payload['options'] as Map) : <String, dynamic>{};
    final method = (options['method']?.toString() ?? 'GET').toUpperCase();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      _lxCallback(id, '仅允许 http / https 请求：$url', null, null);
      return;
    }
    final timeoutMs = ((options['timeout'] as num?)?.toInt() ?? 30000).clamp(1000, 60000);
    final client = http.Client();
    _lxClients[id] = client;
    try {
      http.BaseRequest req;
      final form = options['form'];
      final formData = options['formData'];
      if (formData is Map) {
        final mp = http.MultipartRequest(method, uri);
        formData.forEach((k, v) {
          if (v is List) {
            for (final item in v) {
              mp.files.add(http.MultipartFile.fromBytes(k.toString(), utf8.encode(item.toString())));
            }
          } else if (v is Map && v['file'] != null) {
            // Best-effort support for {file, filename} shapes.
            mp.files.add(http.MultipartFile.fromBytes(k.toString(), utf8.encode(v['file'].toString()), filename: v['filename']?.toString()));
          } else {
            mp.fields[k.toString()] = v.toString();
          }
        });
        req = mp;
      } else if (form is Map) {
        final r = http.Request(method, uri);
        r.headers['Content-Type'] = 'application/x-www-form-urlencoded';
        final encoded = form.entries.map((e) => '${Uri.encodeQueryComponent(e.key.toString())}=${Uri.encodeQueryComponent(e.value.toString())}').join('&');
        r.body = encoded;
        req = r;
      } else {
        final r = http.Request(method, uri);
        final body = options['body'];
        if (body != null) {
          if (body is Map) {
            r.headers['Content-Type'] ??= 'application/json';
            r.body = jsonEncode(body);
          } else {
            r.body = body.toString();
          }
        }
        req = r;
      }
      req.followRedirects = true;
      req.maxRedirects = 5;
      final headers = options['headers'];
      if (headers is Map) {
        headers.forEach((k, v) {
          final lower = k.toString().toLowerCase();
          if (lower == 'content-length' || lower == 'accept-encoding') return;
          req.headers[k.toString()] = v.toString();
        });
      }
      final streamed = await client.send(req).timeout(Duration(milliseconds: timeoutMs));
      final bytes = await streamed.stream.toBytes().timeout(Duration(milliseconds: timeoutMs));
      final bodyText = utf8.decode(bytes, allowMalformed: true);
      final respHeaders = <String, String>{};
      streamed.headers.forEach((k, v) => respHeaders[k] = v);
      final resp = {
        'statusCode': streamed.statusCode,
        'statusMessage': streamed.reasonPhrase ?? '',
        'headers': respHeaders,
        'url': streamed.request?.url.toString() ?? url,
        'body': bodyText,
      };
      if (_lxClients[id] == client) {
        _lxCallback(id, null, resp, bodyText);
      }
    } finally {
      if (_lxClients[id] == client) {
        _lxClients.remove(id);
      }
      client.close();
    }
  }

  void _lxCallback(int id, String? err, Map<String, dynamic>? resp, String? body) {
    if (_disposed || _rt == null) return;
    try {
      final errJson = err == null ? 'null' : jsonEncode(err);
      final respJson = resp == null ? 'null' : jsonEncode(resp);
      final bodyJson = body == null ? 'null' : jsonEncode(body);
      _rt!.evaluate('__luneLXCallback($id, ${jsonEncode(errJson)}, ${jsonEncode(respJson)}, ${jsonEncode(bodyJson)})');
      _rt!.executePendingJob();
    } catch (e) {
      debugPrint('lx callback error: $e');
    }
  }

  String _handleSync(dynamic raw) {
    try {
      final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final method = map['method']?.toString() ?? '';
      final payload = map['payload'];
      switch (method) {
        case 'md5':
          return md5Hex(payload?.toString() ?? '');
        case 'randomBytes':
          final size = ((payload as num?)?.toInt() ?? 16).clamp(1, 1024);
          final bytes = List<int>.generate(size, (_) => _random.nextInt(256));
          return base64Encode(bytes);
        case 'zlibInflate':
          return _zlib(payload?.toString() ?? '', inflate: true);
        case 'zlibDeflate':
          return _zlib(payload?.toString() ?? '', inflate: false);
        case 'aesEncrypt':
          return 'ERR:当前版本暂未内置 AES 加密';
        default:
          return 'ERR:未知同步调用 $method';
      }
    } catch (e) {
      return 'ERR:${_friendlyNetError(e)}';
    }
  }

  String _zlib(String b64, {required bool inflate}) {
    try {
      final bytes = base64Decode(b64);
      if (inflate) {
        try {
          return base64Encode(ZLibCodec().decode(bytes));
        } catch (_) {
          try {
            return base64Encode(GZipCodec().decode(bytes));
          } catch (_) {
            return base64Encode(ZLibDecoder(raw: true).convert(bytes));
          }
        }
      }
      return base64Encode(ZLibCodec().encode(bytes));
    } catch (e) {
      return 'ERR:zlib 处理失败：$e';
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    for (final t in _intervals.values) {
      t.cancel();
    }
    _intervals.clear();
    for (final c in _lxClients.values) {
      c.close();
    }
    _lxClients.clear();
    _client.close();
    try {
      _rt?.dispose();
    } catch (_) {}
    _rt = null;
  }
}
