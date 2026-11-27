import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/settings_controller.dart';
import '../widgets/sheets.dart';
import 'app_picker_screen.dart';

class AppSettingsScreen extends StatelessWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsController>();
    final cs = Theme.of(context).colorScheme;

    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(t, style: TextStyle(color: cs.tertiary, fontSize: 20, fontWeight: FontWeight.w700)),
        );

    Widget toggle(String title, String sub, String key, bool value) => SwitchListTile(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          subtitle: Text(sub),
          value: value,
          onChanged: (v) => s.setBool(key, v),
        );

    Widget textTile(String title, String key, String value, String hint) => ListTile(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          subtitle: Text(value.isEmpty ? hint : value),
          onTap: () async {
            final v = await showForm(context, title, ['Value']);
            if (v != null) await s.setStr(key, v[0]);
          },
        );

    return Scaffold(
      appBar: AppBar(title: Text('App Settings', style: TextStyle(color: cs.tertiary, fontWeight: FontWeight.w700))),
      body: ListView(children: [
        section('Connection'),
        toggle('Connection Retry', 'Try to reconnect after connection is lost.', 'retry', s.connectionRetry),
        toggle('Forward DNS', 'Redirect DNS requests to the remote server.', 'forwardDns', s.forwardDns),
        toggle('Forward UDP', 'Enable UDP redirection for remote servers.', 'forwardUdp', s.forwardUdp),
        toggle('Auto Connect', 'Connect automatically when the app opens.', 'autoConnect', s.autoConnect),
        toggle('Kill Switch', 'Block all traffic if the tunnel drops.', 'killSwitch', s.killSwitch),
        section('Advanced Tools'),
        toggle('Data Compression', 'Compress and speed up data transfer.', 'compression', s.compression),
        toggle('CPU Wakelock', 'Keep CPU active for background stability.', 'wakelock', s.wakelock),
        toggle('TLS Fragment', 'Split the TLS handshake into small pieces.', 'fragment', s.fragment),
        toggle('Block IPv6', 'Prevent IPv6 leaks outside the tunnel.', 'blockIpv6', s.blockIpv6),
        toggle('DNS over HTTPS', 'Encrypt DNS lookups through the tunnel.', 'doh', s.dohEnabled),
        textTile('DoH server URL', 'dohUrl', s.dohUrl, ''),
        ListTile(
          title: Text('MTU: ${s.mtu}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          subtitle: Slider(
            min: 1280,
            max: 1500,
            divisions: 22,
            value: s.mtu.toDouble(),
            onChanged: (v) => s.setInt('mtu', v.round()),
          ),
        ),
        ListTile(
          title: const Text('Auto disconnect', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          trailing: DropdownButton<int>(
            value: s.autoStopMinutes,
            items: const [0, 15, 30, 60, 120, 240]
                .map((m) => DropdownMenuItem(value: m, child: Text(m == 0 ? 'Off' : '$m min')))
                .toList(),
            onChanged: (v) => s.setInt('autoStop', v ?? 0),
          ),
        ),
        section('Security'),
        toggle('Biometric Lock', 'Ask for fingerprint or face before opening the app.', 'biometric', s.biometricLock),
        if (Platform.isAndroid) ...[
          section('Split Tunneling'),
          ListTile(
            title: const Text('Mode', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
            trailing: DropdownButton<String>(
              value: s.splitMode,
              items: const [
                DropdownMenuItem(value: 'off', child: Text('Off')),
                DropdownMenuItem(value: 'exclude', child: Text('Bypass selected apps')),
                DropdownMenuItem(value: 'include', child: Text('Only selected apps')),
              ],
              onChanged: (v) => s.setStr('splitMode', v ?? 'off'),
            ),
          ),
          ListTile(
            title: Text('Choose apps (${s.splitApps.length})',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AppPickerScreen())),
          ),
        ],
        section('Remote'),
        textTile('Remote config URL', 'remoteUrl', s.remoteConfigUrl, 'Not set'),
        textTile('Telegram link', 'telegramUrl', s.telegramUrl, 'Not set'),
        const SizedBox(height: 30),
      ]),
    );
  }
}
