import 'dart:convert';
import 'package:crypto/crypto.dart';

enum Protocol { vless, vmess, trojan, shadowsocks, hysteria2 }

String protocolLabel(Protocol p) => switch (p) {
      Protocol.vless => 'VLESS',
      Protocol.vmess => 'VMESS',
      Protocol.trojan => 'TROJAN',
      Protocol.shadowsocks => 'SS',
      Protocol.hysteria2 => 'HY2',
    };

class ServerConfig {
  ServerConfig({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.protocol,
    Map<String, dynamic>? params,
    this.note = '',
    this.flag = '🌐',
    this.pingMs = -1,
  }) : params = params ?? {};

  final String id;
  String name;
  final String host;
  final int port;
  final Protocol protocol;
  final Map<String, dynamic> params;
  String note;
  String flag;
  int pingMs;

  static String makeId(Protocol p, String host, int port, Map<String, dynamic> params) =>
      sha1.convert(utf8.encode('${p.name}|$host|$port|${jsonEncode(params)}')).toString().substring(0, 12);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'protocol': protocol.name,
        'params': params,
        'note': note,
        'flag': flag,
      };

  factory ServerConfig.fromJson(Map<String, dynamic> j) => ServerConfig(
        id: j['id'] as String,
        name: j['name'] as String,
        host: j['host'] as String,
        port: j['port'] as int,
        protocol: Protocol.values.byName(j['protocol'] as String),
        params: Map<String, dynamic>.from(j['params'] as Map? ?? {}),
        note: j['note'] as String? ?? '',
        flag: j['flag'] as String? ?? '🌐',
      );

  Map<String, dynamic> toOutbound() {
    final o = <String, dynamic>{'tag': 'proxy', 'server': host, 'server_port': port};
    switch (protocol) {
      case Protocol.vless:
        o['type'] = 'vless';
        o['uuid'] = params['id'];
        if ('${params['flow'] ?? ''}'.isNotEmpty) o['flow'] = params['flow'];
      case Protocol.vmess:
        o['type'] = 'vmess';
        o['uuid'] = params['id'];
        o['security'] = params['scy'] ?? 'auto';
        o['alter_id'] = params['aid'] ?? 0;
      case Protocol.trojan:
        o['type'] = 'trojan';
        o['password'] = params['password'];
      case Protocol.shadowsocks:
        o['type'] = 'shadowsocks';
        o['method'] = params['method'];
        o['password'] = params['password'];
        return o;
      case Protocol.hysteria2:
        o['type'] = 'hysteria2';
        o['password'] = params['password'];
    }
    final tls = _tls();
    if (tls != null) o['tls'] = tls;
    final transport = _transport();
    if (transport != null) o['transport'] = transport;
    return o;
  }

  Map<String, dynamic>? _tls() {
    final security = '${params['security'] ?? ''}';
    final forced = protocol == Protocol.trojan || protocol == Protocol.hysteria2;
    if (security != 'tls' && security != 'reality' && !forced) return null;
    final sni = '${params['sni'] ?? ''}';
    final t = <String, dynamic>{
      'enabled': true,
      'server_name': sni.isEmpty ? host : sni,
      'insecure': '${params['allowInsecure'] ?? params['insecure'] ?? '0'}' == '1',
    };
    final fp = '${params['fp'] ?? ''}';
    if (fp.isNotEmpty) t['utls'] = {'enabled': true, 'fingerprint': fp};
    if (security == 'reality') {
      t['reality'] = {
        'enabled': true,
        'public_key': params['pbk'] ?? '',
        'short_id': params['sid'] ?? '',
      };
    }
    return t;
  }

  Map<String, dynamic>? _transport() {
    final type = '${params['type'] ?? 'tcp'}';
    final hostHeader = '${params['host'] ?? ''}';
    if (type == 'ws') {
      return {
        'type': 'ws',
        'path': '${params['path'] ?? '/'}',
        if (hostHeader.isNotEmpty) 'headers': {'Host': hostHeader},
      };
    }
    if (type == 'grpc') return {'type': 'grpc', 'service_name': '${params['serviceName'] ?? ''}'};
    return null;
  }
}

class NetworkProfile {
  NetworkProfile({
    required this.id,
    required this.name,
    this.note = '',
    this.flag = '🌐',
    this.sni = '',
    this.hostHeader = '',
  });

  final String id;
  String name;
  String note;
  String flag;
  String sni;
  String hostHeader;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'note': note,
        'flag': flag,
        'sni': sni,
        'hostHeader': hostHeader,
      };

  factory NetworkProfile.fromJson(Map<String, dynamic> j) => NetworkProfile(
        id: j['id'] as String,
        name: j['name'] as String,
        note: j['note'] as String? ?? '',
        flag: j['flag'] as String? ?? '🌐',
        sni: j['sni'] as String? ?? '',
        hostHeader: j['hostHeader'] as String? ?? '',
      );
}

/// Networks listed in the app by default. SNI / host header are empty until you fill them in
/// (here or through config/servers.json), so these use the server's own settings for now.
List<NetworkProfile> defaultProfiles() => [
      NetworkProfile(id: 'ug-airtel', name: 'UG Airtel Activated', note: 'Working GCP Tunnel', flag: '🇺🇬'),
      NetworkProfile(id: 'auto-random', name: 'Auto select servers', note: 'Random', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-v2ray', name: 'Airtel || V2RAY', note: 'v2ray no Lag', flag: '🇺🇬'),
      NetworkProfile(id: 'ug-lyca-free', name: 'Uganda Lyca mobile Free Unlimited', flag: '🇺🇬'),
      NetworkProfile(id: 'ug-lyca-2025', name: 'Uganda Lycamobile 2025', flag: '🇺🇬'),
      NetworkProfile(id: 'ug-airtel-300mb', name: 'Uganda | Airtel 300MB DAILY', flag: '🇺🇬'),
      NetworkProfile(id: 'udp-mega-all', name: 'UDP MEGA ALL COUNTRY FREE', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-sim-v2ray', name: 'AIRTEL ACTIVATED SIMCARDS V2RAY', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-sim-v2ray-2', name: 'AIRTEL ACTIVATED SIMCARDS V2RAY 2', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-sim-udp', name: 'AIRTEL ACTIVATED SIMCARDS UDP', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-lfh-unlimited', name: 'AIRTEL LEARN FROM HOME UNLIMITED', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-tiktok', name: 'AIRTEL TIKTOK BUNDLE (UNLIMITED)', flag: '🇺🇬'),
      NetworkProfile(id: 'airtel-lfh-v2ray', name: 'AIRTEL LFH V2RAY (REDUCES)', flag: '🇺🇬'),
      NetworkProfile(id: 'mtn-yotv', name: 'MTN YOTV BUNDLES', note: 'Buy YOTV from My MTN app', flag: '🇺🇬'),
    ];
