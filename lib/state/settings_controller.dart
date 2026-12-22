import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsController extends ChangeNotifier {
  late SharedPreferences _p;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
  }

  bool getBool(String k, [bool d = false]) => _p.getBool(k) ?? d;
  String str(String k, [String d = '']) => _p.getString(k) ?? d;
  int integer(String k, [int d = 0]) => _p.getInt(k) ?? d;

  Future<void> setBool(String k, bool v) async {
    await _p.setBool(k, v);
    notifyListeners();
  }

  Future<void> setStr(String k, String v) async {
    await _p.setString(k, v);
    notifyListeners();
  }

  Future<void> setInt(String k, int v) async {
    await _p.setInt(k, v);
    notifyListeners();
  }

  Future<void> setList(String k, List<String> v) async {
    await _p.setStringList(k, v);
    notifyListeners();
  }

  bool get connectionRetry => getBool('retry');
  bool get forwardDns => getBool('forwardDns');
  bool get forwardUdp => getBool('forwardUdp');
  bool get compression => getBool('compression');
  bool get wakelock => getBool('wakelock', true);
  bool get killSwitch => getBool('killSwitch');
  bool get autoConnect => getBool('autoConnect');
  bool get blockIpv6 => getBool('blockIpv6', true);
  bool get fragment => getBool('fragment');
  bool get biometricLock => getBool('biometric');

  // DNS
  String get dnsPresetKey => str('dnsPreset', 'cloudflare');
  String get dnsProtocol => str('dnsProtocol', 'doh'); // doh | dot | plain
  bool get adBlockEnabled => getBool('adBlock');
  String get customDnsIp => str('customDnsIp');
  String get customDohUrl => str('customDohUrl');
  String get customDotHost => str('customDotHost');
  String get splitDnsDomains => str('splitDnsDomains');
  List<String> get splitDnsDomainList =>
      splitDnsDomains.split(RegExp(r'[,\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  int get mtu => integer('mtu', 1400);
  int get autoStopMinutes => integer('autoStop');
  String get themeKey => str('theme', 'neon');
  String get splitMode => str('splitMode', 'off');
  List<String> get splitApps => _p.getStringList('splitApps') ?? [];
  static const defaultConfigUrl = 'https://raw.githubusercontent.com/janandez10/janan-vpn/main/config/servers.json';
  /// Janan Nodes server: serves the repo config plus every enrolled VPN server.
  static const nodesConfigUrl = 'https://janan-nodes.onrender.com/config.json';
  /// Login server URL. Leave empty to run without login; config/servers.json `authUrl` overrides it.
  static const defaultAuthUrl = '';
  String get remoteConfigUrl => str('remoteUrl', defaultConfigUrl);
  bool get autoSelectServer => getBool('autoSelect', true);
  String get telegramUrl => str('telegramUrl', 'https://t.me/+NaYli0qr6ftmYzFk');
  String get selectedServerId => str('selected');
  int get lifetimeDown => integer('lifeDown');
  int get lifetimeUp => integer('lifeUp');
}
