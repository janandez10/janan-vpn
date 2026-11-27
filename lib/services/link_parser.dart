import 'dart:convert';
import '../models/models.dart';

class LinkParser {
  static ServerConfig? parse(String raw) {
    final link = raw.trim();
    try {
      if (link.startsWith('vless://')) return _uri(link, Protocol.vless);
      if (link.startsWith('trojan://')) return _uri(link, Protocol.trojan);
      if (link.startsWith('hysteria2://') || link.startsWith('hy2://')) return _uri(link, Protocol.hysteria2);
      if (link.startsWith('vmess://')) return _vmess(link);
      if (link.startsWith('ss://')) return _ss(link);
    } catch (_) {}
    return null;
  }

  static List<ServerConfig> parseMany(String text) {
    final body = text.trim();
    var out = _lines(body);
    if (out.isEmpty) {
      try {
        out = _lines(utf8.decode(_b64(body)));
      } catch (_) {}
    }
    return out;
  }

  static List<ServerConfig> _lines(String t) =>
      t.split(RegExp(r'[\r\n]+')).map(parse).whereType<ServerConfig>().toList();

  static List<int> _b64(String s) {
    var v = s.trim().replaceAll('-', '+').replaceAll('_', '/');
    while (v.length % 4 != 0) {
      v += '=';
    }
    return base64.decode(v);
  }

  static ServerConfig _uri(String link, Protocol p) {
    final u = Uri.parse(link.replaceFirst('hy2://', 'hysteria2://'));
    final params = <String, dynamic>{...u.queryParameters};
    final user = Uri.decodeComponent(u.userInfo);
    if (p == Protocol.vless) {
      params['id'] = user;
    } else {
      params['password'] = user;
    }
    final port = u.hasPort ? u.port : 443;
    final name = u.fragment.isEmpty ? u.host : Uri.decodeComponent(u.fragment);
    return ServerConfig(
      id: ServerConfig.makeId(p, u.host, port, params),
      name: name,
      host: u.host,
      port: port,
      protocol: p,
      params: params,
    );
  }

  static ServerConfig _vmess(String link) {
    final j = jsonDecode(utf8.decode(_b64(link.substring(8)))) as Map<String, dynamic>;
    final host = '${j['add']}';
    final port = int.parse('${j['port']}');
    final params = <String, dynamic>{
      'id': j['id'],
      'aid': int.tryParse('${j['aid']}') ?? 0,
      'scy': j['scy'] ?? 'auto',
      'type': j['net'] ?? 'tcp',
      'security': j['tls'] == 'tls' ? 'tls' : 'none',
      'sni': j['sni'] ?? '',
      'path': j['path'] ?? '/',
      'host': j['host'] ?? '',
    };
    return ServerConfig(
      id: ServerConfig.makeId(Protocol.vmess, host, port, params),
      name: '${j['ps'] ?? host}',
      host: host,
      port: port,
      protocol: Protocol.vmess,
      params: params,
    );
  }

  static ServerConfig _ss(String link) {
    var body = link.substring(5);
    var name = '';
    final hash = body.indexOf('#');
    if (hash >= 0) {
      name = Uri.decodeComponent(body.substring(hash + 1));
      body = body.substring(0, hash);
    }
    final q = body.indexOf('?');
    if (q >= 0) body = body.substring(0, q);
    String creds;
    String hostPort;
    if (body.contains('@')) {
      final at = body.lastIndexOf('@');
      final c = body.substring(0, at);
      hostPort = body.substring(at + 1);
      creds = c.contains(':') ? Uri.decodeComponent(c) : utf8.decode(_b64(c));
    } else {
      final d = utf8.decode(_b64(body));
      final at = d.lastIndexOf('@');
      creds = d.substring(0, at);
      hostPort = d.substring(at + 1);
    }
    final colon = creds.indexOf(':');
    final hp = hostPort.lastIndexOf(':');
    final host = hostPort.substring(0, hp);
    final port = int.parse(hostPort.substring(hp + 1));
    final params = <String, dynamic>{
      'method': creds.substring(0, colon),
      'password': creds.substring(colon + 1),
    };
    return ServerConfig(
      id: ServerConfig.makeId(Protocol.shadowsocks, host, port, params),
      name: name.isEmpty ? host : name,
      host: host,
      port: port,
      protocol: Protocol.shadowsocks,
      params: params,
    );
  }
}
