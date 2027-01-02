import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../state/auth_controller.dart';
import '../state/vpn_controller.dart';
import '../utils/format.dart';
import '../widgets/app_drawer.dart';
import '../widgets/selector_tile.dart';
import '../widgets/sheets.dart';
import '../widgets/speed_panel.dart';
import '../widgets/start_button.dart';
import '../widgets/update_flow.dart';
import 'info_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scaffold = GlobalKey<ScaffoldState>();

  bool _offeredUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final vpn = context.read<VpnController>();
      await vpn.checkRemote();
      if (!mounted || _offeredUpdate || !vpn.updateAvailable) return;
      _offeredUpdate = true; // ask at most once per time the screen is built
      await runUpdateFlow(context, vpn);
    });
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
    final auth = context.watch<AuthController>();
    final cs = Theme.of(context).colorScheme;
    final server = vpn.selected;
    final profile = vpn.profile;

    Widget roundButton(IconData icon, VoidCallback onTap) => Material(
          color: cs.surface,
          shape: const CircleBorder(),
          child: IconButton(icon: Icon(icon, color: cs.primary), onPressed: onTap),
        );

    return Scaffold(
      key: _scaffold,
      drawer: const AppDrawer(),
      body: SafeArea(
        // Everything below is laid out at its natural size, then scaled down
        // uniformly (never scrolled) so the whole screen always fits in one
        // page, on any device height.
        child: LayoutBuilder(builder: (context, constraints) {
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: constraints.maxWidth,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(children: [
                    roundButton(Icons.sort_rounded, () => _scaffold.currentState?.openDrawer()),
                    Expanded(
                      child: Column(children: [
                        Text('JANAN VPN',
                            style: TextStyle(
                                color: cs.primary, fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 1)),
                        const Text('SECURE • PRIVATE • FAST',
                            style: TextStyle(letterSpacing: 2, fontSize: 11, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                    Badge(
                      isLabelVisible: vpn.notices.isNotEmpty,
                      smallSize: 9,
                      child: PopupMenuButton<String>(
                        icon: Icon(Icons.more_vert, color: cs.primary),
                        style: IconButton.styleFrom(backgroundColor: cs.surface),
                        onSelected: (v) {
                          if (v == 'notices') {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => const NoticesScreen()));
                          } else if (v == 'refresh') {
                            vpn.checkRemote();
                          } else if (v == 'ping') {
                            vpn.pingAll();
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'notices', child: Text('Notifications')),
                          PopupMenuItem(value: 'refresh', child: Text('Refresh servers')),
                          PopupMenuItem(value: 'ping', child: Text('Ping all servers')),
                        ],
                      ),
                    ),
                  ]),
                ),
                SpeedPanel(
                  down: vpn.downKbps,
                  up: vpn.upKbps,
                  downHistory: vpn.downHistory,
                  upHistory: vpn.upHistory,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    Row(children: [
                      Icon(Icons.cloud_download, color: cs.tertiary, size: 20),
                      const SizedBox(width: 6),
                      Text(fmtBytes(vpn.sessionDown), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    ]),
                    Text(server == null ? '' : protocolLabel(server.protocol),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    Row(children: [
                      Text(fmtBytes(vpn.sessionUp), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      Icon(Icons.cloud_upload, color: cs.tertiary, size: 20),
                    ]),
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
                    padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
                    child: Text(vpn.message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Text('Config Version : ${vpn.configVersion}   |   Local IP: ${vpn.localIp}',
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                ),
                if (auth.required && auth.loggedIn)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Text(
                      auth.daysLeft == null
                          ? 'Logged in as ${auth.username}'
                          : '${auth.username}   |   Expiry: ${auth.daysLeft} ${auth.daysLeft == 1 ? 'Day' : 'Days'}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: auth.expired ? cs.error : null),
                    ),
                  ),
                SelectorTile(
                  leading: Icon(Icons.location_on_outlined, color: cs.primary, size: 22),
                  title: vpn.autoSelectServer ? 'Auto Select Server' : (server?.name ?? 'Select server'),
                  subtitle: vpn.autoSelectServer ? 'Fastest server' : (server?.note ?? ''),
                  trailing: const Icon(Icons.arrow_drop_down),
                  onTap: () => showServerSheet(context),
                ),
                SelectorTile(
                  leading: Text(profile?.flag ?? '🌐', style: const TextStyle(fontSize: 20)),
                  title: profile?.name ?? 'Network',
                  subtitle: profile?.note ?? '',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Custom'),
                    Switch(value: vpn.useProfile, onChanged: vpn.setUseProfile),
                  ]),
                  onTap: () => showProfileSheet(context),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: StartButton(status: vpn.status, onTap: vpn.toggle),
                ),
              ]),
            ),
          );
        }),
      ),
    );
  }
}
