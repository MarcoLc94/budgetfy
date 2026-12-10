import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Servidor de Mi presupuesto (Railway).
const kApiBase = 'https://api-production-5b3516ba.up.railway.app';

/// Web client ID de Google: el servidor verifica que el ID token sea para
/// este cliente.
const kGoogleServerClientId =
    '298857517233-aj18t29sdb1tcjr30c63c06irgjkd2j8.apps.googleusercontent.com';

class CloudUser {
  final String id;
  final String email;
  final String name;
  final String username;
  final String personalSpaceId;

  const CloudUser({
    required this.id,
    required this.email,
    required this.name,
    required this.username,
    required this.personalSpaceId,
  });

  factory CloudUser.fromJson(Map<String, dynamic> j) => CloudUser(
    id: j['id'] as String,
    email: (j['email'] as String?) ?? '',
    name: (j['name'] as String?) ?? '',
    username: (j['username'] as String?) ?? '',
    personalSpaceId: j['personal_space_id'] as String,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'name': name,
    'username': username,
    'personal_space_id': personalSpaceId,
  };

  CloudUser withUsername(String u) => CloudUser(
    id: id,
    email: email,
    name: name,
    username: u,
    personalSpaceId: personalSpaceId,
  );
}

/// Error del servidor con su mensaje (en español) o de red.
class CloudException implements Exception {
  final int status;
  final String message;
  const CloudException(this.status, this.message);

  /// Sin respuesta del servidor (sin señal, servidor caído).
  bool get offline => status == 0;

  /// La sesión ya no es válida: hay que volver a vincular.
  bool get expired => status == 401;

  @override
  String toString() => 'CloudException($status): $message';
}

/// Llamadas al backend. Guarda el access token en memoria y renueva la
/// sesión con el refresh token cuando vence.
class CloudApi {
  final http.Client _http;
  final String base;
  String? _access;
  DateTime? _accessExp;
  String? refreshToken;

  /// Se llama cada vez que rota el refresh token (para guardarlo).
  final Future<void> Function(String refresh) onRefreshRotated;

  CloudApi({
    required this.onRefreshRotated,
    http.Client? client,
    this.base = kApiBase,
    this.refreshToken,
  }) : _http = client ?? http.Client();

  static const _timeout = Duration(seconds: 25);

  /// Login con el ID token de Google. Devuelve el usuario.
  Future<CloudUser> loginGoogle(String idToken) async {
    final j = await _call(
      'POST',
      '/v1/auth/google',
      body: {'id_token': idToken},
      auth: false,
    );
    await _takeSession(j);
    return CloudUser.fromJson(j['user'] as Map<String, dynamic>);
  }

  Future<CloudUser> me() async =>
      CloudUser.fromJson(await _call('GET', '/v1/me'));

  Future<String> setUsername(String username) async {
    final j = await _call(
      'PUT',
      '/v1/me/username',
      body: {'username': username},
    );
    return j['username'] as String;
  }

  Future<void> deleteAccount() => _call('DELETE', '/v1/me');

  Future<void> logout() async {
    final r = refreshToken;
    if (r == null) return;
    await _call(
      'POST',
      '/v1/auth/logout',
      body: {'refresh_token': r},
      auth: false,
    );
  }

  Future<List<Map<String, dynamic>>> push(
    String deviceId,
    List<Map<String, dynamic>> changes,
  ) async {
    final j = await _call(
      'POST',
      '/v1/sync/push',
      body: {'device_id': deviceId, 'changes': changes},
    );
    return [
      for (final r in (j['results'] as List? ?? const []))
        Map<String, dynamic>.from(r as Map),
    ];
  }

  Future<Map<String, dynamic>> pull(
    Map<String, int> cursors, {
    int limit = 500,
  }) => _call(
    'POST',
    '/v1/sync/pull',
    body: {'cursors': cursors, 'limit': limit},
  );

  /// Avisos en tiempo real: emite el space_id de cada cambio. Termina
  /// cuando se corta la conexión.
  Stream<String> events() async* {
    final token = await _accessToken();
    final req = http.Request('GET', Uri.parse('$base/v1/events'))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'text/event-stream';
    final res = await _http.send(req);
    if (res.statusCode != 200) {
      throw CloudException(res.statusCode, 'events');
    }
    await for (final line
        in res.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      try {
        final j = jsonDecode(line.substring(5).trim()) as Map;
        final space = j['space_id'];
        if (space is String) yield space;
      } catch (_) {}
    }
  }

  // ─── Interno ──────────────────────────────────────────────────────────────

  Future<void> _takeSession(Map<String, dynamic> j) async {
    _access = j['access_token'] as String;
    _accessExp = DateTime.tryParse(j['access_expires_at'] as String? ?? '');
    refreshToken = j['refresh_token'] as String;
    await onRefreshRotated(refreshToken!);
  }

  Future<String> _accessToken() async {
    final exp = _accessExp;
    if (_access != null &&
        exp != null &&
        DateTime.now().toUtc().isBefore(
          exp.subtract(const Duration(seconds: 30)),
        )) {
      return _access!;
    }
    await _refresh();
    return _access!;
  }

  Future<void>? _refreshing;

  /// Una sola renovación a la vez (el refresh token rota en cada uso).
  Future<void> _refresh() => _refreshing ??= () async {
    try {
      final r = refreshToken;
      if (r == null) throw const CloudException(401, 'sin sesión');
      final j = await _call(
        'POST',
        '/v1/auth/refresh',
        body: {'refresh_token': r},
        auth: false,
      );
      await _takeSession(j);
    } finally {
      _refreshing = null;
    }
  }();

  Future<Map<String, dynamic>> _call(
    String method,
    String path, {
    Object? body,
    bool auth = true,
    bool retried = false,
  }) async {
    final headers = {'Content-Type': 'application/json'};
    if (auth) headers['Authorization'] = 'Bearer ${await _accessToken()}';
    final req =
        http.Request(method, Uri.parse('$base$path'))..headers.addAll(headers);
    if (body != null) req.body = jsonEncode(body);
    http.Response res;
    try {
      res = await http.Response.fromStream(
        await _http.send(req).timeout(_timeout),
      ).timeout(_timeout);
    } on CloudException {
      rethrow;
    } catch (e) {
      throw CloudException(0, '$e');
    }
    if (res.statusCode == 401 && auth && !retried) {
      _access = null;
      await _refresh();
      return _call(method, path, body: body, auth: auth, retried: true);
    }
    final text = utf8.decode(res.bodyBytes);
    Map<String, dynamic> j = const {};
    if (text.isNotEmpty) {
      try {
        final d = jsonDecode(text);
        if (d is Map) j = Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    if (res.statusCode >= 400) {
      throw CloudException(
        res.statusCode,
        (j['error'] as String?) ?? 'HTTP ${res.statusCode}',
      );
    }
    return j;
  }
}
