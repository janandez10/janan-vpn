import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../state/settings_controller.dart';
import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

class ThemeScreen extends StatelessWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Theme Settings')),
      body: RadioGroup<String>(
        groupValue: s.themeKey,
        onChanged: (v) => s.setStr('theme', v ?? 'neon'),
        child: ListView(children: [
          for (final k in AppTheme.keys)
            RadioListTile<String>(value: k, title: Text(AppTheme.labels[k]!)),
        ]),
      ),
    );
  }
}

class NoticesScreen extends StatelessWidget {
  const NoticesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: vpn.notices.isEmpty
          ? const Center(child: Text('No notifications'))
          : ListView(children: [
              for (final n in vpn.notices) ListTile(title: Text(n['title'] ?? ''), subtitle: Text(n['body'] ?? '')),
            ]),
    );
  }
}

class LogsScreen extends StatelessWidget {
  const LogsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final logs = vpn.logs.reversed.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Connection Logs'), actions: [
        IconButton(
          icon: const Icon(Icons.copy),
          onPressed: () => Clipboard.setData(ClipboardData(text: vpn.logs.join('\n'))),
        ),
        IconButton(icon: const Icon(Icons.delete_outline), onPressed: vpn.clearLogs),
      ]),
      body: logs.isEmpty
          ? const Center(child: Text('No logs yet'))
          : ListView.builder(
              itemCount: logs.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Text(logs[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsController>();
    final vpn = context.watch<VpnController>();
    return Scaffold(
      appBar: AppBar(title: const Text('About Info')),
      body: ListView(children: [
        Padding(padding: const EdgeInsets.all(20), child: Center(child: Image.asset('assets/images/logo.png', height: 140))),
        const ListTile(title: Text('App version'), trailing: Text('1.0.64')),
        ListTile(title: const Text('Config version'), trailing: Text(vpn.configVersion)),
        ListTile(title: const Text('Total downloaded'), trailing: Text(fmtBytes(s.lifetimeDown))),
        ListTile(title: const Text('Total uploaded'), trailing: Text(fmtBytes(s.lifetimeUp))),
      ]),
    );
  }
}

class HwidScreen extends StatelessWidget {
  const HwidScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vpn = context.read<VpnController>();
    return Scaffold(
      appBar: AppBar(title: const Text('HWID')),
      body: Center(
        child: FutureBuilder<String>(
          future: vpn.channel.hwid(),
          builder: (_, snap) {
            if (!snap.hasData) return const CircularProgressIndicator();
            final id = sha256.convert(utf8.encode(snap.data!)).toString().substring(0, 16).toUpperCase();
            return Column(mainAxisSize: MainAxisSize.min, children: [
              SelectableText(id, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 2)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: id)),
                icon: const Icon(Icons.copy),
                label: const Text('Copy'),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
