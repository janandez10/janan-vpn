import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';
import '../services/link_parser.dart';
import '../services/vpn_channel.dart';
import '../utils/dns_presets.dart';
import 'settings_controller.dart';

enum VpnStatus { disconnected, connecting, connected, disconnecting, error }

class VpnController extends ChangeNotifier {
  VpnController(this.settings);

  final SettingsController settings;
  final VpnChannel channel = VpnChannel();
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _autoStop;

  /// Returns a reason when connecting is not allowed (not logged in / expired), else null.
  String? Function() connectGuard = () => null;

  VpnStatus status = VpnStatus.disconnected;
  List<ServerConfig> servers = [];
  List<NetworkProfile> profiles = [];
  ServerConfig? selected;
  NetworkProfile? profile;
  bool useProfile = true;
  double downKbps = 0;
  double upKbps = 0;
  int sessionDown = 0;
  int sessionUp = 0;
  String message = '';
  String localIp = '-';
  String configVersion = '1.0.63';
  String? updateUrl;
  String? updateVersion;
  int? updateCode;
  int _currentBuild = 0;
  bool downloadingUpdate = false;
  double updateProgress = 0;

  /// True once checkRemote() has found a release newer than the build actually installed.
  bool get updateAvailable => updateUrl != null && updateCode != null && updateCode! > _currentBuild;
  List<Map<String, String>> notices = [];
  final List<double> downHistory = List<double>.filled(60, 0, growable: true);
  final List<double> upHistory = List<double>.filled(60, 0, growable: true);
  final List<String> logs = [];

  Future<void> init() async {
    servers = _decode(settings.str('servers'), ServerConfig.fromJson);
    if (servers.isEmpty) servers = [_defaultServer()];
    profiles = _decode(settings.str('profiles'), NetworkProfile.fromJson);
    if (profiles.isEmpty) profiles = defaultProfiles();
    selected = servers.firstWhere((s) => s.id == settings.selectedServerId, orElse: () => servers.first);
    profile = profiles.firstWhere((p) => p.id == settings.str('profile'), orElse: () => profiles.first);
    useProfile = settings.getBool('useProfile', true);
    configVersion = settings.str('configVersion', '1.0.63');
    final rawNotices = settings.str('notices');
    if (rawNotices.isNotEmpty) {
      notices = (jsonDecode(rawNotices) as List).map((e) => Map<String, String>.from(e as Map)).toList();
    }
    _sub = channel.events.listen(_onEvent, onError: (_) {});
    localIp = await _lookupIp();
    try {
      _currentBuild = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    } catch (_) {}
    if (settings.autoConnect) unawaited(start());
  }

  ServerConfig _defaultServer() => ServerConfig(
        id: 'default',
        name: 'UDP GLOBAL SERVER',
        host: 'your.server.com',
        port: 443,
        protocol: Protocol.vless,
        note: 'Stable | Fast | Universal',
        flag: '🌍',
        params: {
          'id': '00000000-0000-0000-0000-000000000000',
          'security': 'tls',
          'type': 'ws',
          'path': '/',
        },
      );

  List<T> _decode<T>(String raw, T Function(Map<String, dynamic>) f) {
    if (raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => f(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  void _onEvent(Map<String, dynamic> e) {
    final s = e['state'] as String?;
    if (s != null) {
      final next = switch (s) {
        'connected' => VpnStatus.connected,
        'connecting' => VpnStatus.connecting,
        'disconnecting' => VpnStatus.disconnecting,
        'error' => VpnStatus.error,
        _ => VpnStatus.disconnected,
      };
      if (next == VpnStatus.connected && status != VpnStatus.connected) _armAutoStop();
      if (next == VpnStatus.disconnected && status != VpnStatus.disconnected) _onStopped();
      status = next;
    }
    final m = e['message'] as String?;
    if (m != null && m.isNotEmpty) {
      message = m;
      _log(m);
    }
    final ip = e['ip'] as String?;
    if (ip != null) localIp = ip;
    if (e['down'] != null) {
      downKbps = (e['down'] as num) / 1024;
      upKbps = ((e['up'] ?? 0) as num) / 1024;
      sessionDown = (e['totalDown'] as num?)?.toInt() ?? sessionDown;
      sessionUp = (e['totalUp'] as num?)?.toInt() ?? sessionUp;
      _push(downHistory, downKbps);
      _push(upHistory, upKbps);
    }
    notifyListeners();
  }

  void _push(List<double> list, double v) {
    list.add(v);
    if (list.length > 60) list.removeAt(0);
  }

  void _log(String m) {
    final t = DateTime.now().toIso8601String().substring(11, 19);
    logs.add('[$t] $m');
    if (logs.length > 300) logs.removeAt(0);
  }

  void clearLogs() {
    logs.clear();
    notifyListeners();
  }

  void _armAutoStop() {
    _autoStop?.cancel();
    final minutes = settings.autoStopMinutes;
    if (minutes > 0) _autoStop = Timer(Duration(minutes: minutes), stop);
  }

  Future<void> _onStopped() async {
    _autoStop?.cancel();
    await settings.setInt('lifeDown', settings.lifetimeDown + sessionDown);
    await settings.setInt('lifeUp', settings.lifetimeUp + sessionUp);
    downKbps = 0;
    upKbps = 0;
    localIp = await _lookupIp();
    notifyListeners();
  }

  Future<String> _lookupIp() async {
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        if (i.name.startsWith('lo') || i.addresses.isEmpty) continue;
        return i.addresses.first.address;
      }
    } catch (_) {}
    return '-';
  }

  Map<String, dynamic> _outbound(ServerConfig s) {
    final o = s.toOutbound();
    final p = useProfile ? profile : null;
    if (p == null) return o;
    if (p.sni.isNotEmpty) {
      final t = Map<String, dynamic>.from((o['tls'] as Map?) ?? {'enabled': true});
      t['server_name'] = p.sni;
      o['tls'] = t;
    }
    if (p.hostHeader.isNotEmpty && o['transport'] is Map) {
      final t = Map<String, dynamic>.from(o['transport'] as Map);
      t['headers'] = {'Host': p.hostHeader};
      o['transport'] = t;
    }
    return o;
  }

  Map<String, dynamic> _dns() {
    final preset = dnsPresetFor(settings.dnsPresetKey);
    final custom = preset.key == 'custom';
    return {
      'protocol': settings.dnsProtocol,
      'ip': custom ? settings.customDnsIp : preset.ip,
      'dohUrl': custom ? settings.customDohUrl : preset.dohUrl,
      'dotHost': custom ? settings.customDotHost : preset.dotHost,
      'forward': settings.forwardDns,
      'adBlock': settings.adBlockEnabled,
      'adBlockDomains': settings.adBlockEnabled ? adBlockDomains : <String>[],
      'splitDomains': settings.splitDnsDomainList,
    };
  }

  Map<String, dynamic> _request(ServerConfig s) => {
        'title': s.name,
        'serverHost': s.host,
        'outbound': _outbound(s),
        'mtu': settings.mtu,
        'dns': _dns(),
        'forwardUdp': settings.forwardUdp,
        'compression': settings.compression,
        'wakelock': settings.wakelock,
        'retry': settings.connectionRetry,
        'killSwitch': settings.killSwitch,
        'blockIpv6': settings.blockIpv6,
        'fragment': settings.fragment,
        'splitMode': settings.splitMode,
        'splitApps': settings.splitApps,
      };

  bool get autoSelectServer => settings.autoSelectServer;

  Future<void> setAutoSelect(bool v) async {
    await settings.setBool('autoSelect', v);
    notifyListeners();
  }

  Future<void> start() async {
    final blocked = connectGuard();
    if (blocked != null) {
      status = VpnStatus.disconnected;
      message = blocked;
      notifyListeners();
      return;
    }
    if (!await channel.isOnline()) {
      status = VpnStatus.disconnected;
      message = 'Turn on Wi-Fi or mobile data to connect';
      notifyListeners();
      return;
    }
    if (autoSelectServer && servers.length > 1) {
      message = 'Finding the fastest server...';
      notifyListeners();
      await autoSelect();
    }
    final s = selected;
    if (s == null) {
      message = 'No server selected';
      notifyListeners();
      return;
    }
    sessionDown = 0;
    sessionUp = 0;
    status = VpnStatus.connecting;
    notifyListeners();
    try {
      if (!await channel.prepare()) {
        status = VpnStatus.disconnected;
        message = 'VPN permission denied';
        notifyListeners();
        return;
      }
      await channel.start(_request(s));
    } catch (e) {
      status = VpnStatus.error;
      message = '$e';
      notifyListeners();
    }
  }

  Future<void> stop() async {
    status = VpnStatus.disconnecting;
    notifyListeners();
    await channel.stop();
    if (status == VpnStatus.disconnecting) {
      status = VpnStatus.disconnected;
      notifyListeners();
    }
  }

  Future<void> toggle() async {
    if (status == VpnStatus.connected || status == VpnStatus.connecting) {
      await stop();
    } else {
      await start();
    }
  }

  Future<void> select(ServerConfig s, {bool manual = false}) async {
    if (manual) await settings.setBool('autoSelect', false);
    selected = s;
    await settings.setStr('selected', s.id);
    notifyListeners();
    if (status == VpnStatus.connected) {
      await stop();
      await Future.delayed(const Duration(milliseconds: 600));
      await start();
    }
  }

  Future<void> setUseProfile(bool v) async {
    useProfile = v;
    await settings.setBool('useProfile', v);
    notifyListeners();
  }

  Future<void> selectProfile(NetworkProfile p) async {
    profile = p;
    await settings.setStr('profile', p.id);
    notifyListeners();
  }

  Future<void> addProfile(NetworkProfile p) async {
    profiles.add(p);
    await _persistProfiles();
    notifyListeners();
  }

  Future<void> removeProfile(String id) async {
    if (profiles.length <= 1) return;
    profiles.removeWhere((p) => p.id == id);
    if (profile?.id == id) profile = profiles.first;
    await _persistProfiles();
    notifyListeners();
  }

  Future<void> _persistProfiles() => settings.setStr('profiles', jsonEncode(profiles.map((e) => e.toJson()).toList()));
  Future<void> _persistServers() => settings.setStr('servers', jsonEncode(servers.map((e) => e.toJson()).toList()));

  Future<void> removeServer(String id) async {
    if (servers.length <= 1) return;
    servers.removeWhere((s) => s.id == id);
    if (selected?.id == id) selected = servers.first;
    await _persistServers();
    notifyListeners();
  }

  Future<int> importText(String text) async {
    final found = LinkParser.parseMany(text);
    var added = 0;
    for (final s in found) {
      if (servers.any((e) => e.id == s.id)) continue;
      servers.add(s);
      added++;
    }
    if (added > 0) {
      servers.removeWhere((s) => s.id == 'default');
      selected ??= servers.first;
      if (selected?.id == 'default') selected = servers.first;
      await _persistServers();
      notifyListeners();
    }
    return added;
  }

  Future<int> importSubscription(String url) async {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('Subscription returned ${r.statusCode}');
    return importText(r.body);
  }

  Future<int> importFile(String path) async {
    final bytes = await File(path).readAsBytes();
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      throw const FormatException('This file is locked or binary and cannot be read');
    }
    final n = await importText(text);
    if (n == 0) throw const FormatException('No readable server links found in this file');
    return n;
  }

  Future<void> pingAll() async {
    await Future.wait(servers.map((s) async {
      s.pingMs = await channel.ping(s.host, s.port);
    }));
    servers.sort((a, b) {
      if (a.pingMs < 0 && b.pingMs < 0) return 0;
      if (a.pingMs < 0) return 1;
      if (b.pingMs < 0) return -1;
      return a.pingMs.compareTo(b.pingMs);
    });
    notifyListeners();
  }

  Future<void> autoSelect() async {
    await pingAll();
    final best = servers.where((s) => s.pingMs > 0).firstOrNull;
    if (best != null) await select(best);
  }

  Future<void> checkRemote() async {
    final custom = settings.str('remoteUrl');
    // Normally: the Janan Nodes server (repo config + enrolled servers), then the repo config on GitHub as a fallback.
    final urls = custom.isNotEmpty ? [custom] : [SettingsController.nodesConfigUrl, SettingsController.defaultConfigUrl];
    for (final url in urls) {
      if (await _loadRemote(url, urls.length > 1 && url == urls.first ? 35 : 12)) return;
    }
  }

  Future<bool> _loadRemote(String url, int timeoutSeconds) async {
    if (url.isEmpty) return false;
    try {
      final r = await http.get(Uri.parse(url)).timeout(Duration(seconds: timeoutSeconds));
      if (r.statusCode != 200) return false;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final au = j['authUrl'];
      if (au is String && au != settings.str('authUrl')) await settings.setStr('authUrl', au);
      final v = j['configVersion'] as String?;
      if (v != null && v != configVersion) {
        configVersion = v;
        await settings.setStr('configVersion', v);
        final links = ((j['servers'] as List?) ?? []).cast<String>();
        await importText(links.join('\n'));
        final remote = ((j['profiles'] as List?) ?? [])
            .map((e) => NetworkProfile.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        for (final p in remote) {
          profiles.removeWhere((old) => old.id == p.id);
          profiles.add(p);
        }
        if (remote.isNotEmpty) await _persistProfiles();
      }
      notices = ((j['notices'] as List?) ?? [])
          .map((e) => {'title': '${(e as Map)['title']}', 'body': '${e['body']}'})
          .toList();
      await settings.setStr('notices', jsonEncode(notices));
      final u = j['update'] as Map<String, dynamic>?;
      updateVersion = u?['version'] as String?;
      updateUrl = u?['url'] as String?;
      final code = u?['code'];
      updateCode = code is num ? code.toInt() : null;
      notifyListeners();
      return true;
    } catch (e) {
      _log('Remote config failed ($url): $e');
      return false;
    }
  }

  /// Downloads the APK from [updateUrl] into the app's own cache dir and hands it to the
  /// system installer. Android always requires one tap of "Install" from the person — an app
  /// cannot silently replace itself — so this gets as close to "automatic" as that allows:
  /// no browser, no manual GitHub visit, just a download and a single confirmation.
  Future<void> downloadAndInstallUpdate() async {
    final url = updateUrl;
    if (url == null || downloadingUpdate) return;
    downloadingUpdate = true;
    updateProgress = 0;
    notifyListeners();
    if (!await channel.canInstallPackages()) {
      downloadingUpdate = false;
      message = 'Allow "Install unknown apps" for Janan VPN, then try Update again.';
      notifyListeners();
      await channel.requestInstallPermission();
      return;
    }
    try {
      final req = http.Request('GET', Uri.parse(url));
      final resp = await req.send().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) throw Exception('Download failed (${resp.statusCode})');
      final total = resp.contentLength ?? 0;
      var received = 0;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/janan-update.apk');
      final sink = file.openWrite();
      await resp.stream.map((chunk) {
        received += chunk.length;
        if (total > 0) {
          updateProgress = received / total;
          notifyListeners();
        }
        return chunk;
      }).pipe(sink);
      await sink.close();
      downloadingUpdate = false;
      notifyListeners();
      await channel.installApk(file.path);
    } catch (e) {
      downloadingUpdate = false;
      message = 'Update failed: $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _autoStop?.cancel();
    super.dispose();
  }
}
