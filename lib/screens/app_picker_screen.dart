import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/settings_controller.dart';
import '../state/vpn_controller.dart';

class AppPickerScreen extends StatefulWidget {
  const AppPickerScreen({super.key});

  @override
  State<AppPickerScreen> createState() => _AppPickerScreenState();
}

class _AppPickerScreenState extends State<AppPickerScreen> {
  List<Map<String, dynamic>> _apps = [];
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    context.read<VpnController>().channel.installedApps().then((v) {
      if (mounted) {
        setState(() {
          _apps = v;
          _loading = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsController>();
    final chosen = s.splitApps.toSet();
    final list = _apps
        .where((a) => '${a['label']}'.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          decoration: const InputDecoration(hintText: 'Search apps', border: InputBorder.none),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final pkg = '${list[i]['package']}';
                return CheckboxListTile(
                  title: Text('${list[i]['label']}'),
                  subtitle: Text(pkg, style: const TextStyle(fontSize: 11)),
                  value: chosen.contains(pkg),
                  onChanged: (v) {
                    if (v == true) {
                      chosen.add(pkg);
                    } else {
                      chosen.remove(pkg);
                    }
                    s.setList('splitApps', chosen.toList());
                  },
                );
              },
            ),
    );
  }
}
