import 'dart:io';
import 'package:flutter/services.dart';

class VpnChannel {
  static const MethodChannel _method = MethodChannel('com.example.jananvpn/vpn');
  static const EventChannel _events = EventChannel('com.example.jananvpn/events');

  Stream<Map<String, dynamic>> get events =>
      _events.receiveBroadcastStream().map((v) => Map<String, dynamic>.from(v as Map));

  Future<bool> prepare() async => (await _call<bool>('prepare')) ?? true;
  Future<bool> isOnline() async => (await _call<bool>('isOnline')) ?? true;
  Future<void> start(Map<String, dynamic> request) => _call<void>('start', request);
  Future<void> stop() => _call<void>('stop');
  Future<String> hwid() async => (await _call<String>('hwid')) ?? 'UNAVAILABLE';
  Future<bool> canInstallPackages() async => (await _call<bool>('canInstallPackages')) ?? true;
  Future<void> requestInstallPermission() => _call<void>('requestInstallPermission');
  Future<void> installApk(String path) => _call<void>('installApk', {'path': path});
  Future<String?> startShare(int port) => _call<String>('startShare', {'port': port});
  Future<void> stopShare() => _call<void>('stopShare');
  Future<void> openHotspotSettings() => _call<void>('openHotspotSettings');

  Future<List<Map<String, dynamic>>> installedApps() async {
    final r = await _call<List<dynamic>>('installedApps');
    return (r ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<int> ping(String host, int port) async {
    final sw = Stopwatch()..start();
    try {
      final s = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
      s.destroy();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }

  Future<T?> _call<T>(String name, [Map<String, dynamic>? args]) async {
    try {
      return await _method.invokeMethod<T>(name, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
