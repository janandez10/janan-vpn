import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../state/vpn_controller.dart';
import '../utils/format.dart';
import '../widgets/app_drawer.dart';
import '../widgets/selector_tile.dart';
import '../widgets/sheets.dart';
import '../widgets/speed_panel.dart';
import '../widgets/start_button.dart';
import 'info_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<VpnController>().checkRemote());
  }

  String _label(VpnStatus s) => switch (s) {
        VpnStatus.connected => 'Connected',
        VpnStatus.connecting => 'Connecting...',
        VpnStatus.disconnecting => 'Disconnecting...',
        VpnStatus.error => 'Error',
        VpnStatus.disconnected => 'Disconnected',
      };

  Color _color(VpnStatus s, ColorScheme cs) => switch (s) {
        VpnStatus.connected => cs.tertiary,
        VpnStatus.connecting || VpnStatus.disconnecting => Colors.amber,
        _ => cs.error,
      };

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final cs = Theme.of(context).colorScheme;
    final server = vpn.selected;
    final profile = vpn.profile;

    return Scaffold(
      key: _scaffold,
      drawer: const AppDrawer(),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Row(children: [
              IconButton(
                icon: const Icon(Icons.menu_rounded, size: 30),
                onPressed: () => _scaffold.currentState?.openDrawer(),
              ),
              Expanded(
                child: Column(children: [
                  Text('Janan VPN', style: TextStyle(color: cs.primary, fontSize: 28, fontWeight: FontWeight.w700)),
                  Text('SECURE • PRIVATE • FAST',
                      style: TextStyle(color: cs.primary.withAlpha(210), letterSpacing: 2, fontSize: 12)),
                ]),
              ),
              Stack(children: [
                IconButton(
                  icon: const Icon(Icons.notifications, size: 30),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NoticesScreen())),
                ),
                if (vpn.notices.isNotEmpty)
                  Positioned(right: 10, top: 10, child: CircleAvatar(radius: 5, backgroundColor: cs.error)),
              ]),
            ]),
          ),
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              SpeedPanel(
                down: vpn.downKbps,
                up: vpn.upKbps,
                downHistory: vpn.downHistory,
                upHistory: vpn.upHistory,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  Text('↓ ${fmtBytes(vpn.sessionDown)}', style: TextStyle(color: cs.primary, fontSize: 16)),
                  Text(server == null ? '' : protocolLabel(server.protocol),
                      style: TextStyle(color: cs.primary, fontSize: 20, fontWeight: FontWeight.w700)),
                  Text('↑ ${fmtBytes(vpn.sessionUp)}', style: TextStyle(color: cs.primary, fontSize: 16)),
                ]),
              ),
              Center(
                child: Text(
                  _label(vpn.status),
                  style: TextStyle(color: _color(vpn.status, cs), fontSize: 26, fontWeight: FontWeight.w800),
                ),
              ),
              if (vpn.message.isNotEmpty && vpn.status != VpnStatus.connected)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                  child: Text(vpn.message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                ),
                Padding(
                   padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                   child: Text(
                     'Config Version : ${vpn.configVersion}  |  Local IP : ${vpn.localIp}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12),
                ),
              ),
              SelectorTile(
                leading: Icon(Icons.my_location, color: cs.primary),
                title: server?.name ?? 'Select server',
                subtitle: server?.note ?? '',
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  color: cs.primary,
                  child: Text(server == null ? '' : protocolLabel(server.protocol),
                      style: TextStyle(color: cs.surface, fontWeight: FontWeight.w800)),
                ),
                onTap: () => showServerSheet(context),
              ),
              SelectorTile(
                leading: Text(profile?.flag ?? '🌐', style: const TextStyle(fontSize: 22)),
                title: profile?.name ?? 'Network',
                subtitle: profile?.note ?? '',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Custom', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
                  Switch(value: vpn.useProfile, onChanged: vpn.setUseProfile),
                ]),
                onTap: () => showProfileSheet(context),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    side: BorderSide(color: cs.primary, width: 1.6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  ),
                  onPressed: () => showImportSheet(context),
                  child: Text('Import .npvt / .nvps Config',
                      style: TextStyle(color: cs.primary, fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: StartButton(status: vpn.status, onTap: vpn.toggle),
          ),
        ]),
      ),
    );
  }
}
