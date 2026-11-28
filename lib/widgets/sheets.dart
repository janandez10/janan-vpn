import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../state/vpn_controller.dart';

Future<void> _sheet(BuildContext context, WidgetBuilder builder) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: builder,
    );

Future<void> showServerSheet(BuildContext context) => _sheet(context, (_) => const _ServerList());
Future<void> showProfileSheet(BuildContext context) => _sheet(context, (_) => const _ProfileList());
Future<void> showImportSheet(BuildContext context) => _sheet(context, (_) => const _ImportOptions());

Future<List<String>?> showForm(BuildContext context, String title, List<String> labels) {
  final ctrls = labels.map((_) => TextEditingController()).toList();
  return showDialog<List<String>>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < labels.length; i++)
            TextField(controller: ctrls[i], decoration: InputDecoration(labelText: labels[i])),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(c, ctrls.map((e) => e.text.trim()).toList()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

class _ServerList extends StatelessWidget {
  const _ServerList();

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: vpn.pingAll,
                icon: const Icon(Icons.speed),
                label: const Text('Ping all'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  final nav = Navigator.of(context);
                  await vpn.autoSelect();
                  nav.pop();
                },
                icon: const Icon(Icons.bolt),
                label: const Text('Auto select'),
              ),
            ),
          ]),
        ),
        Expanded(
          child: ListView(children: [
            ListTile(
              leading: Icon(Icons.public, color: cs.primary, size: 28),
              title: const Text('Auto Select Server'),
              subtitle: const Text('Connect to the fastest server'),
              selected: vpn.autoSelectServer,
              trailing: vpn.autoSelectServer ? Icon(Icons.check_circle, color: cs.tertiary) : null,
              onTap: () {
                vpn.setAutoSelect(true);
                Navigator.pop(context);
              },
            ),
            const Divider(height: 1),
            for (final s in vpn.servers)
              ListTile(
                leading: Text(s.flag, style: const TextStyle(fontSize: 24)),
                title: Text(s.name),
                subtitle: Text('${protocolLabel(s.protocol)} • ${s.host}:${s.port}'),
                selected: !vpn.autoSelectServer && vpn.selected?.id == s.id,
                onTap: () {
                  vpn.select(s, manual: true);
                  Navigator.pop(context);
                },
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    s.pingMs < 0 ? '--' : '${s.pingMs} ms',
                    style: TextStyle(color: s.pingMs < 0 ? cs.error : cs.tertiary),
                  ),
                  IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => vpn.removeServer(s.id)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _ProfileList extends StatelessWidget {
  const _ProfileList();

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.add_circle_outline),
          title: const Text('Add network profile'),
          onTap: () async {
            final v = await showForm(context, 'Network profile', ['Name', 'Note', 'SNI override', 'Host header override']);
            if (v == null || v[0].isEmpty) return;
            await vpn.addProfile(NetworkProfile(
              id: DateTime.now().millisecondsSinceEpoch.toString(),
              name: v[0],
              note: v[1],
              sni: v[2],
              hostHeader: v[3],
            ));
          },
        ),
        Expanded(
          child: ListView(children: [
            for (final p in vpn.profiles)
              ListTile(
                leading: Text(p.flag, style: const TextStyle(fontSize: 24)),
                title: Text(p.name),
                subtitle: Text(p.note),
                selected: vpn.profile?.id == p.id,
                onTap: () {
                  vpn.selectProfile(p);
                  Navigator.pop(context);
                },
                trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => vpn.removeProfile(p.id)),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _ImportOptions extends StatelessWidget {
  const _ImportOptions();

  @override
  Widget build(BuildContext context) {
    final vpn = context.read<VpnController>();
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);

    Future<void> run(Future<int> Function() job) async {
      nav.pop();
      try {
        final n = await job();
        messenger.showSnackBar(SnackBar(content: Text(n > 0 ? 'Imported $n server(s)' : 'No valid servers found')));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('$e')));
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.folder_open),
          title: const Text('Import file (.npvt / .nvps / .txt / .json)'),
          onTap: () => run(() async {
            final r = await FilePicker.platform.pickFiles();
            final path = r?.files.single.path;
            if (path == null) return 0;
            return vpn.importFile(path);
          }),
        ),
        ListTile(
          leading: const Icon(Icons.content_paste),
          title: const Text('Paste link from clipboard'),
          onTap: () => run(() async {
            final data = await Clipboard.getData('text/plain');
            return vpn.importText(data?.text ?? '');
          }),
        ),
        ListTile(
          leading: const Icon(Icons.qr_code_scanner),
          title: const Text('Scan QR code'),
          onTap: () => run(() async {
            final code = await nav.push<String>(MaterialPageRoute(builder: (_) => const QrScanScreen()));
            if (code == null) return 0;
            return vpn.importText(code);
          }),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_download_outlined),
          title: const Text('Subscription URL'),
          onTap: () async {
            final v = await showForm(context, 'Subscription URL', ['URL']);
            if (v == null || v[0].isEmpty) return;
            await run(() => vpn.importSubscription(v[0]));
          },
        ),
      ]),
    );
  }
}

class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_done) return;
          final v = capture.barcodes.firstOrNull?.rawValue;
          if (v == null) return;
          _done = true;
          Navigator.pop(context, v);
        },
      ),
    );
  }
}
