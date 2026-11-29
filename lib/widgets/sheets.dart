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

Future<void> _picker(BuildContext context, Widget child) => showDialog(
      context: context,
      builder: (c) {
        final cs = Theme.of(c).colorScheme;
        return Dialog(
          backgroundColor: cs.surface,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 60),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: cs.primary, width: 2),
          ),
          child: Padding(padding: const EdgeInsets.all(12), child: child),
        );
      },
    );

Future<void> showServerSheet(BuildContext context) => _picker(context, const _ServerPicker());
Future<void> showProfileSheet(BuildContext context) => _picker(context, const _ProfilePicker());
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

class _PickCard extends StatelessWidget {
  const _PickCard({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.badge,
    this.onLongPress,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: selected ? cs.primary.withAlpha(35) : Colors.transparent,
            border: Border.all(color: selected ? cs.primary : cs.primary.withAlpha(110), width: 1.4),
          ),
          child: Row(children: [
            SizedBox(width: 40, child: Center(child: leading)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                if (subtitle.isNotEmpty)
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ]),
            ),
            if (badge != null)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(6)),
                child: Text(badge!, style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.w800)),
              ),
            const SizedBox(width: 8),
            Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: selected ? cs.tertiary : cs.onSurface.withAlpha(150)),
          ]),
        ),
      ),
    );
  }
}

class _ServerPicker extends StatelessWidget {
  const _ServerPicker();

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final cs = Theme.of(context).colorScheme;
    void close() => Navigator.pop(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        const Expanded(child: Text('Select Server', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        IconButton(tooltip: 'Ping all', icon: const Icon(Icons.speed), onPressed: vpn.pingAll),
      ]),
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          _PickCard(
            leading: Icon(Icons.public, color: cs.primary, size: 30),
            title: 'Auto Select Server',
            subtitle: 'Fastest server',
            badge: 'Auto',
            selected: vpn.autoSelectServer,
            onTap: () {
              vpn.setAutoSelect(true);
              close();
            },
          ),
          for (final s in vpn.servers)
            _PickCard(
              leading: Text(s.flag, style: const TextStyle(fontSize: 24)),
              title: s.name,
              subtitle: [if (s.pingMs >= 0) '${s.pingMs} ms', if (s.note.isNotEmpty) s.note].join(' • '),
              badge: protocolLabel(s.protocol),
              selected: !vpn.autoSelectServer && vpn.selected?.id == s.id,
              onTap: () {
                vpn.select(s, manual: true);
                close();
              },
              onLongPress: () => vpn.removeServer(s.id),
            ),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text('Long-press a server to remove it', style: TextStyle(fontSize: 11)),
      ),
    ]);
  }
}

class _ProfilePicker extends StatefulWidget {
  const _ProfilePicker();

  @override
  State<_ProfilePicker> createState() => _ProfilePickerState();
}

class _ProfilePickerState extends State<_ProfilePicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final cs = Theme.of(context).colorScheme;
    final list = vpn.profiles.where((p) => p.name.toLowerCase().contains(query.toLowerCase())).toList();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(
        onChanged: (v) => setState(() => query = v),
        decoration: InputDecoration(
          hintText: 'Search network name',
          suffixIcon: Icon(Icons.search, color: cs.primary),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      ),
      const SizedBox(height: 10),
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          for (final p in list)
            _PickCard(
              leading: Text(p.flag, style: const TextStyle(fontSize: 24)),
              title: p.name,
              subtitle: p.note,
              selected: vpn.profile?.id == p.id,
              onTap: () {
                vpn.selectProfile(p);
                Navigator.pop(context);
              },
              onLongPress: () => vpn.removeProfile(p.id),
            ),
        ]),
      ),
      TextButton.icon(
        icon: const Icon(Icons.add_circle_outline),
        label: const Text('Add network profile'),
        onPressed: () async {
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
    ]);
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
