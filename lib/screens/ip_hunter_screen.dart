import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class IpHunterScreen extends StatefulWidget {
  const IpHunterScreen({super.key});

  @override
  State<IpHunterScreen> createState() => _IpHunterScreenState();
}

class _IpHunterScreenState extends State<IpHunterScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await http.get(Uri.parse('https://ipwho.is/')).timeout(const Duration(seconds: 10));
      _data = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  String _g(String a, [String? b]) {
    dynamic v = _data?[a];
    if (b != null) {
      v = v is Map ? v[b] : null;
    }
    return v == null ? '-' : '$v';
  }

  @override
  Widget build(BuildContext context) {
    final rows = <MapEntry<String, String>>[
      MapEntry('Public IP', _g('ip')),
      MapEntry('Country', '${_g('flag', 'emoji')} ${_g('country')}'),
      MapEntry('Region', _g('region')),
      MapEntry('City', _g('city')),
      MapEntry('ISP', _g('connection', 'isp')),
      MapEntry('Organization', _g('connection', 'org')),
      MapEntry('ASN', _g('connection', 'asn')),
      MapEntry('Timezone', _g('timezone', 'id')),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('IP HUNTER'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : ListView(children: [
                  for (final r in rows)
                    ListTile(title: Text(r.key), trailing: Text(r.value, style: const TextStyle(fontSize: 16))),
                ]),
    );
  }
}
