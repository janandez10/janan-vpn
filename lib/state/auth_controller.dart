import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../services/vpn_channel.dart';
import 'settings_controller.dart';

/// Username/password login against a server you run.
///
/// The server URL comes from `authUrl` in config/servers.json (or [SettingsController.defaultAuthUrl]).
/// While no URL is set the login screen is skipped and the app works as before.
///
/// Request  (POST, JSON):  {"action":"login","username":"..","password":"..","app":"janan-vpn"}
///                         {"action":"check","username":"..","token":".."}   (silent re-check on app start)
/// Response (JSON):        {"ok":true,"expiry":"2026-12-31","token":"..","message":".."}
///                         or {"ok":true,"days":29}   or {"ok":false,"message":"Wrong password"}
class AuthController extends ChangeNotifier {
  AuthController(this.settings);

  final SettingsController settings;
  final VpnChannel _channel = VpnChannel();
  bool busy = false;
  String error = '';
  String? _deviceId;

  /// A stable per-device code (same one shown under the app's HWID screen), sent with every
  /// login/check so the server can enforce "one device at a time" (see janan-auth's /login).
  Future<String> _device() async {
    if (_deviceId != null) return _deviceId!;
    try {
      final raw = await _channel.hwid();
      _deviceId = sha256.convert(utf8.encode(raw)).toString().substring(0, 16).toUpperCase();
    } catch (_) {
      _deviceId = 'UNKNOWN';
    }
    return _deviceId!;
  }

  String get url => settings.str('authUrl', SettingsController.defaultAuthUrl).trim();
  bool get required => url.startsWith('http');
  String get username => settings.str('authUser');
  String get _token => settings.str('authToken');
  bool get loggedIn => settings.getBool('authOk') && username.isNotEmpty;

  DateTime? get expiry {
    final s = settings.str('authExpiry');
    return s.isEmpty ? null : DateTime.tryParse(s);
  }

  bool get expired {
    final e = expiry;
    return e != null && DateTime.now().isAfter(e);
  }

  /// Whole days left (rounded up), null when the account has no expiry.
  int? get daysLeft {
    final e = expiry;
    if (e == null) return null;
    final d = e.difference(DateTime.now());
    if (d.isNegative) return 0;
    return (d.inMinutes / 1440).ceil();
  }

  /// null = the VPN may connect, otherwise the reason it may not.
  String? get blockReason {
    if (!required) return null;
    if (!loggedIn) return 'Please log in first';
    if (expired) return 'Your account has expired. Contact the admin to renew.';
    return null;
  }

  Future<bool> login(String user, String pass) async {
    error = '';
    if (user.trim().isEmpty || pass.isEmpty) {
      error = 'Enter your username and password';
      notifyListeners();
      return false;
    }
    busy = true;
    notifyListeners();
    try {
      final j = await _post(
          {'action': 'login', 'username': user.trim(), 'password': pass, 'app': 'janan-vpn', 'deviceId': await _device()});
      if (!_ok(j)) {
        error = '${j['message'] ?? 'Wrong username or password'}';
        return false;
      }
      await _save(user.trim(), j);
      return true;
    } on _AuthError catch (e) {
      error = e.message;
      return false;
    } catch (_) {
      error = 'Cannot reach the login server. Check your internet and try again (the server may be waking up).';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Silent check on app start. Network trouble keeps the saved session (works offline);
  /// only an explicit "not ok" from the server signs the user out.
  Future<void> revalidate() async {
    if (!required || !loggedIn) return;
    try {
      final j = await _post({'action': 'check', 'username': username, 'token': _token, 'app': 'janan-vpn', 'deviceId': await _device()});
      if (_ok(j)) {
        await _save(username, j);
      } else {
        await logout('${j['message'] ?? 'Your session ended. Please log in again.'}');
      }
    } catch (_) {}
  }

  Future<void> logout([String reason = '']) async {
    await settings.setBool('authOk', false);
    await settings.setStr('authToken', '');
    error = reason;
    notifyListeners();
  }

  bool _ok(Map<String, dynamic> j) => j['ok'] == true || j['success'] == true;

  Future<void> _save(String user, Map<String, dynamic> j) async {
    await settings.setStr('authUser', user);
    final t = j['token'];
    if (t != null) await settings.setStr('authToken', '$t');
    final e = _parseExpiry(j);
    await settings.setStr('authExpiry', e?.toIso8601String() ?? '');
    await settings.setBool('authOk', true);
  }

  DateTime? _parseExpiry(Map<String, dynamic> j) {
    final days = j['days'];
    if (days is num) return DateTime.now().add(Duration(days: days.toInt()));
    final raw = j['expiry'] ?? j['expires'] ?? j['expiry_date'];
    if (raw == null) return null;
    final s = '$raw'.trim();
    final d = DateTime.tryParse(s);
    if (d == null) return null;
    // a bare date means "valid through the end of that day"
    return s.length <= 10 ? d.add(const Duration(days: 1)).subtract(const Duration(seconds: 1)) : d;
  }

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    final r = await http
        .post(Uri.parse(url), headers: {'content-type': 'application/json'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 55)); // the free server can take ~50s to wake up
    Map<String, dynamic> j = {};
    try {
      j = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    } catch (_) {}
    if (r.statusCode >= 500) throw _AuthError('The login server is having trouble (${r.statusCode}). Try again later.');
    if (r.statusCode != 200 && j.isEmpty) throw _AuthError('Login failed (${r.statusCode})');
    return j;
  }
}

class _AuthError implements Exception {
  _AuthError(this.message);
  final String message;
}
