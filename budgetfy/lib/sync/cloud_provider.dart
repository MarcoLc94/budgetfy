import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_api.dart';
import 'sync_store.dart';

/// Qué hacer al vincular si la nube y el teléfono ya tienen datos.
enum LinkChoice { useCloud, combine }

/// Estado de la sincronización, para mostrarlo en el perfil.
enum SyncState { idle, syncing, offline, error }

/// Guarda credenciales. En pruebas se reemplaza por memoria.
abstract class TokenVault {
  Future<String?> read();
  Future<void> write(String? token);
}

class SecureTokenVault implements TokenVault {
  static const _key = 'cloud_refresh_token';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? token) => token == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: token);
}

/// Inicia sesión con Google y devuelve el ID token.
Future<String> googleIdToken() async {
  final signIn = GoogleSignIn.instance;
  await _initGoogle();
  final account = await signIn.authenticate();
  final token = account.authentication.idToken;
  if (token == null) {
    throw const CloudException(401, 'Google no devolvió el token');
  }
  return token;
}

Future<void>? _googleInit;
Future<void> _initGoogle() => _googleInit ??= GoogleSignIn.instance.initialize(
  serverClientId: kGoogleServerClientId,
);

/// Cuenta opcional en la nube: respaldo y sincronización entre teléfonos.
/// Sin cuenta, nada de esto corre y la app funciona igual.
class CloudProvider extends ChangeNotifier with WidgetsBindingObserver {
  final TokenVault _vault;
  final Future<String> Function() _signIn;
  final CloudApi Function(Future<void> Function(String) onRotated, String?)
  _apiFactory;

  /// Se llama cuando llegaron cambios de la nube (para recargar pantallas).
  Future<void> Function()? onRemoteChanges;

  CloudProvider({
    TokenVault? vault,
    Future<String> Function()? signIn,
    CloudApi Function(Future<void> Function(String), String?)? apiFactory,
  }) : _vault = vault ?? SecureTokenVault(),
       _signIn = signIn ?? googleIdToken,
       _apiFactory =
           apiFactory ??
           ((onRotated, refresh) =>
               CloudApi(onRefreshRotated: onRotated, refreshToken: refresh));

  CloudApi? _api;
  CloudUser? _user;
  String _deviceId = '';
  SyncState _state = SyncState.idle;
  String? _error;
  DateTime? _lastSync;
  int _pending = 0;
  bool _loaded = false;
  bool _expired = false;
  Timer? _debounce;
  Timer? _periodic;
  StreamSubscription<String>? _events;
  Timer? _eventsRetry;
  bool _foreground = true;

  bool get loaded => _loaded;
  bool get linked => _user != null;
  CloudUser? get user => _user;
  SyncState get state => _state;
  String? get error => _error;
  DateTime? get lastSync => _lastSync;
  int get pending => _pending;

  /// La sesión venció (más de 30 días sin abrir, o se cerró en otro lado).
  bool get expired => _expired;

  static const _userKey = 'cloud_user';
  static const _deviceKey = 'cloud_device_id';
  static const _lastSyncKey = 'cloud_last_sync';

  /// Muestra una cuenta vinculada sin red ni BD (pruebas de pantalla).
  @visibleForTesting
  void debugShowLinked(CloudUser user, {DateTime? lastSync, int pending = 0}) {
    _user = user;
    _lastSync = lastSync;
    _pending = pending;
    _loaded = true;
    notifyListeners();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _deviceId = prefs.getString(_deviceKey) ?? '';
    if (_deviceId.isEmpty) {
      final r = Random.secure();
      _deviceId = List.generate(
        16,
        (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await prefs.setString(_deviceKey, _deviceId);
    }
    final raw = prefs.getString(_userKey);
    final last = prefs.getString(_lastSyncKey);
    _lastSync = last == null ? null : DateTime.tryParse(last);
    final refresh = raw == null ? null : await _safeRead();
    if (raw != null && refresh != null) {
      _user = CloudUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      _api = _apiFactory(_vault.write, refresh);
    }
    _loaded = true;
    notifyListeners();
    if (linked) _start();
  }

  Future<String?> _safeRead() async {
    try {
      return await _vault.read();
    } catch (e) {
      debugPrint('cloud: no se pudo leer la sesión: $e');
      return null;
    }
  }

  // ─── Vincular ─────────────────────────────────────────────────────────────

  /// Inicia sesión con Google. Si la nube y el teléfono ya tienen datos,
  /// [choose] decide si usar los de la nube o combinarlos. Devuelve false si
  /// el usuario canceló.
  Future<bool> link({
    required Future<LinkChoice?> Function() choose,
  }) async {
    final idToken = await _signIn();
    final api = _apiFactory(_vault.write, null);
    final user = await api.loginGoogle(idToken);

    final probe = await api.pull(const {}, limit: 1);
    final cloudHasData = (probe['changes'] as List? ?? const []).isNotEmpty;
    final phoneHasData = await SyncStore.hasUserData();

    LinkChoice choice;
    if (!cloudHasData) {
      choice = LinkChoice.combine;
    } else if (!phoneHasData) {
      choice = LinkChoice.useCloud;
    } else {
      final c = await choose();
      if (c == null) {
        await _safeLogout(api);
        await _vault.write(null);
        return false;
      }
      choice = c;
    }

    await SyncStore.reset();
    if (choice == LinkChoice.useCloud) {
      await SyncStore.wipeSyncedData();
      await SyncStore.setEnabled(true);
    } else {
      await SyncStore.setEnabled(true);
      await SyncStore.enqueueAll();
    }
    _api = api;
    _user = user;
    _expired = false;
    await _saveUser();
    notifyListeners();
    await syncNow();
    if (choice == LinkChoice.useCloud) await onRemoteChanges?.call();
    _start(syncFirst: false);
    return true;
  }

  Future<void> _saveUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (_user == null) {
      await prefs.remove(_userKey);
    } else {
      await prefs.setString(_userKey, jsonEncode(_user!.toJson()));
    }
  }

  /// Elige el @usuario (para que te inviten a despensas compartidas).
  /// Devuelve el mensaje de error del servidor, o null si quedó.
  Future<String?> setUsername(String username) async {
    final api = _api;
    if (api == null) return null;
    try {
      final u = await api.setUsername(username);
      _user = _user!.withUsername(u);
      await _saveUser();
      notifyListeners();
      return null;
    } on CloudException catch (e) {
      return e.offline ? null : e.message;
    }
  }

  /// Cierra sesión en este teléfono. Los datos locales se quedan.
  Future<void> logout() async {
    final api = _api;
    _stop();
    await _settle();
    if (api != null) await _safeLogout(api);
    await _clearSession();
  }

  /// Borra la cuenta y todo lo guardado en la nube. Este teléfono conserva
  /// sus datos.
  Future<void> deleteAccount() async {
    final api = _api;
    if (api == null) return;
    _stop();
    await _settle();
    try {
      await api.deleteAccount();
    } catch (_) {
      _start();
      rethrow;
    }
    await _clearSession();
  }

  Future<void> _safeLogout(CloudApi api) async {
    try {
      await api.logout();
    } catch (_) {}
    try {
      await _initGoogle();
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }

  Future<void> _clearSession() async {
    _api = null;
    _user = null;
    _state = SyncState.idle;
    _error = null;
    _pending = 0;
    await _vault.write(null);
    await _saveUser();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastSyncKey);
    _lastSync = null;
    await SyncStore.reset();
    notifyListeners();
  }

  // ─── Sincronizar ──────────────────────────────────────────────────────────

  Future<void>? _running;
  bool _again = false;

  /// Sube lo pendiente y baja lo nuevo. Si ya está corriendo, se repite al
  /// terminar.
  Future<void> syncNow() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      try {
        do {
          _again = false;
          await _syncOnce();
        } while (_again && linked);
      } finally {
        _running = null;
      }
    }();
  }

  Future<void> _syncOnce() async {
    final api = _api, user = _user;
    if (api == null || user == null) return;
    _state = SyncState.syncing;
    notifyListeners();
    var changed = false;
    try {
      // Subir.
      while (true) {
        final batch = await SyncStore.outbox();
        if (batch.isEmpty) break;
        await api.push(_deviceId, [
          for (final c in batch) c.toJson(user.personalSpaceId),
        ]);
        await SyncStore.acknowledge(batch);
        if (batch.length < 500) break;
      }
      // Bajar.
      var cursors = await SyncStore.cursors();
      while (true) {
        final j = await api.pull(cursors);
        final changes = [
          for (final c in (j['changes'] as List? ?? const []))
            SyncChange.fromJson(Map<String, dynamic>.from(c as Map)),
        ];
        final mine =
            changes.where((c) => c.spaceId == user.personalSpaceId).toList();
        if (mine.isNotEmpty && await SyncStore.apply(mine)) changed = true;
        cursors = {
          ...cursors,
          for (final e in (j['cursors'] as Map? ?? const {}).entries)
            e.key as String: (e.value as num).toInt(),
        };
        await SyncStore.saveCursors(cursors);
        if (j['has_more'] != true) break;
      }
      _state = SyncState.idle;
      _error = null;
      _lastSync = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSyncKey, _lastSync!.toIso8601String());
    } on CloudException catch (e) {
      if (e.expired) {
        _expired = true;
        _stop();
        await _clearSession();
        return;
      }
      _state = e.offline ? SyncState.offline : SyncState.error;
      _error = e.message;
      debugPrint('cloud: sync falló: $e');
    } catch (e) {
      _state = SyncState.error;
      _error = '$e';
      debugPrint('cloud: sync falló: $e');
    }
    _pending = await SyncStore.pendingCount();
    notifyListeners();
    if (changed) {
      _ignoreLocalUntil = DateTime.now().add(const Duration(seconds: 2));
      await onRemoteChanges?.call();
    }
  }

  DateTime _ignoreLocalUntil = DateTime(0);

  /// Algo cambió en local: sincronizar en unos segundos (agrupa ráfagas).
  void localChanged() {
    if (!linked) return;
    // Las recargas que provoca la propia sincronización no cuentan.
    if (DateTime.now().isBefore(_ignoreLocalUntil)) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () async {
      // Las pantallas avisan también al solo recargar: subir únicamente si
      // los triggers anotaron algo.
      if (await SyncStore.pendingCount() > 0) await syncNow();
    });
  }

  void _start({bool syncFirst = true}) {
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addObserver(this);
    _periodic?.cancel();
    _periodic = Timer.periodic(const Duration(minutes: 5), (_) {
      if (_foreground) syncNow();
    });
    _listenEvents();
    if (syncFirst) syncNow();
  }

  void _stop() {
    _debounce?.cancel();
    _periodic?.cancel();
    _periodic = null;
    _eventsRetry?.cancel();
    _events?.cancel();
    _events = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  void _listenEvents() {
    _events?.cancel();
    _eventsRetry?.cancel();
    final api = _api;
    if (api == null || !_foreground) return;
    void retry() {
      _events = null;
      if (!linked || !_foreground) return;
      _eventsRetry = Timer(const Duration(seconds: 30), _listenEvents);
    }

    _events = api.events().listen(
      (space) {
        if (space == _user?.personalSpaceId) syncNow();
      },
      onError: (_) => retry(),
      onDone: retry,
      cancelOnError: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!linked) return;
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _listenEvents();
      syncNow();
    } else if (state == AppLifecycleState.paused) {
      _foreground = false;
      _events?.cancel();
      _events = null;
      _eventsRetry?.cancel();
      // Lo pendiente se intenta subir antes de quedar en segundo plano.
      syncNow();
    }
  }

  /// Espera a que termine la sincronización en curso (si hay).
  Future<void> _settle() async {
    _again = false;
    try {
      await _running;
    } catch (_) {}
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}
