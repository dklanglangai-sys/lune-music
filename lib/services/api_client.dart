import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/online.dart';

/// Error returned by the companion service or the transport layer. [message]
/// is always user-presentable Chinese text.
class ApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;
  const ApiException(this.code, this.message, {this.statusCode});

  bool get isNetwork => code == 'network_error' || code == 'timeout' || code == 'bad_response';
  bool get isUnreachable => isNetwork;
  bool get isAuth => statusCode == 401 || code == 'unauthorized' || code == 'session_expired';

  @override
  String toString() => message;
}

/// Thin HTTP client for the Lune companion service (Java + Spring Boot).
class LuneApi {
  LuneApi(String baseUrl, {http.Client? client, this.timeout = const Duration(seconds: 8), this.token})
      : baseUrl = normalizeServerUrl(baseUrl),
        _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  final Duration timeout;

  /// Optional bearer token for authenticated calls (uploading a share).
  final String? token;

  static String normalizeServerUrl(String raw) {
    var url = raw.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Map<String, String> get _headers {
    final t = token?.trim() ?? '';
    if (t.isEmpty) return _jsonHeaders;
    return {..._jsonHeaders, 'Authorization': 'Bearer $t'};
  }

  static const Map<String, String> _jsonHeaders = {'Content-Type': 'application/json; charset=utf-8', 'Accept': 'application/json'};

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    try {
      late http.Response res;
      switch (method) {
        case 'GET':
          res = await _client.get(uri, headers: _headers).timeout(timeout);
        case 'POST':
          res = await _client.post(uri, headers: _headers, body: body == null ? null : jsonEncode(body)).timeout(timeout);
        case 'PUT':
          res = await _client.put(uri, headers: _headers, body: jsonEncode(body ?? const {})).timeout(timeout);
        default:
          throw ArgumentError('Unsupported method $method');
      }
      final text = utf8.decode(res.bodyBytes);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        if (text.trim().isEmpty) return const <String, dynamic>{};
        final decoded = jsonDecode(text);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
        return <String, dynamic>{'data': decoded};
      }
      var code = 'http_${res.statusCode}';
      var message = '请求失败（${res.statusCode}）';
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map && decoded['error'] is Map) {
          final err = decoded['error'] as Map;
          code = err['code']?.toString() ?? code;
          message = err['message']?.toString() ?? message;
        }
      } catch (_) {
        // Non-JSON error body: keep the generic message.
      }
      throw ApiException(code, message, statusCode: res.statusCode);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('timeout', '连接服务器超时，请检查服务器地址和网络');
    } on SocketException {
      throw const ApiException('network_error', '无法连接服务器，请检查服务器地址和网络');
    } on http.ClientException {
      throw const ApiException('network_error', '无法连接服务器，请检查服务器地址和网络');
    } on HandshakeException {
      throw const ApiException('network_error', '无法建立安全连接，请检查服务器地址');
    } on FormatException {
      throw const ApiException('bad_response', '服务器返回的内容无法解析，请确认地址指向 Lune 服务');
    }
  }

  // ------------------------------------------------------------------ health

  Future<ServerInfo> health() async {
    final json = await _request('GET', '/api/health');
    return ServerInfo.fromJson(json);
  }

  // -------------------------------------------------------------------- auth

  Future<AuthSession> register({required String username, required String password, String nickname = ''}) async {
    final json = await _request('POST', '/api/auth/register', body: {
      'username': username,
      'password': password,
      if (nickname.trim().isNotEmpty) 'nickname': nickname.trim(),
    });
    return AuthSession.fromJson(json);
  }

  Future<AuthSession> login({required String username, required String password}) async {
    final json = await _request('POST', '/api/auth/login', body: {'username': username, 'password': password});
    return AuthSession.fromJson(json);
  }

  Future<AccountUser> me() async {
    final json = await _request('GET', '/api/auth/me');
    return AccountUser.fromJson(json);
  }

  Future<void> logout() async {
    await _request('POST', '/api/auth/logout');
  }

  // ------------------------------------------------------------------ shares

  Future<ShareCreated> createShare({
    required String title,
    String description = '',
    String ownerName = '',
    String coverUrl = '',
    int? expiresInDays,
    required List<Map<String, dynamic>> tracks,
  }) async {
    final json = await _request('POST', '/api/shares', body: {
      'title': title,
      'description': description,
      'ownerName': ownerName,
      'coverUrl': coverUrl,
      if (expiresInDays != null && expiresInDays > 0) 'expiresInDays': expiresInDays,
      'tracks': tracks,
    });
    return ShareCreated.fromJson(json);
  }

  Future<SharedPlaylist> getShare(String code) async {
    final cleaned = code.trim().toUpperCase();
    final json = await _request('GET', '/api/shares/$cleaned');
    return SharedPlaylist.fromJson(json);
  }

  // ------------------------------------------------------------------- rooms

  Future<RoomSession> createRoom({
    required String nickname,
    String name = '',
    bool allowGuestControl = true,
    required List<Map<String, dynamic>> queue,
    required int currentIndex,
    required int positionMs,
    required bool isPlaying,
  }) async {
    final json = await _request('POST', '/api/rooms', body: {
      'name': name,
      'nickname': nickname,
      'allowGuestControl': allowGuestControl,
      'queue': queue,
      'currentIndex': currentIndex,
      'positionMs': positionMs,
      'isPlaying': isPlaying,
    });
    return RoomSession.fromJson(json);
  }

  Future<RoomJoin> joinRoom(String code, {required String nickname}) async {
    final cleaned = code.trim().toUpperCase();
    final json = await _request('POST', '/api/rooms/$cleaned/join', body: {'nickname': nickname});
    return RoomJoin.fromJson(json);
  }

  Future<RoomState> getRoomState(String code, {required String memberToken}) async {
    final json = await _request('GET', '/api/rooms/${code.trim().toUpperCase()}', query: {'memberToken': memberToken});
    return RoomState.fromJson(json);
  }

  Future<RoomState> updateRoomState(
    String code, {
    required String memberToken,
    int? currentIndex,
    int? positionMs,
    bool? isPlaying,
    List<Map<String, dynamic>>? queue,
    bool? allowGuestControl,
  }) async {
    final json = await _request('PUT', '/api/rooms/${code.trim().toUpperCase()}/state', body: {
      'memberToken': memberToken,
      if (currentIndex != null) 'currentIndex': currentIndex,
      if (positionMs != null) 'positionMs': positionMs,
      if (isPlaying != null) 'isPlaying': isPlaying,
      if (queue != null) 'queue': queue,
      if (allowGuestControl != null) 'allowGuestControl': allowGuestControl,
    });
    return RoomState.fromJson(json);
  }

  /// Lets any room member append a track to the shared queue.
  Future<RoomState> addRoomTrack(String code, {required String memberToken, required Map<String, dynamic> track}) async {
    final json = await _request('POST', '/api/rooms/${code.trim().toUpperCase()}/queue', body: {
      'memberToken': memberToken,
      'track': track,
    });
    return RoomState.fromJson(json);
  }

  Future<void> leaveRoom(String code, {required String memberToken}) async {
    await _request('POST', '/api/rooms/${code.trim().toUpperCase()}/leave', body: {'memberToken': memberToken});
  }

  Future<void> closeRoom(String code, {required String memberToken}) async {
    await _request('POST', '/api/rooms/${code.trim().toUpperCase()}/close', body: {'memberToken': memberToken});
  }
}
