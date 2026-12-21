import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../screens/app_settings_screen.dart';
import '../screens/hotspot_screen.dart';
import '../screens/info_screens.dart';
import '../screens/ip_hunter_screen.dart';
import '../state/auth_controller.dart';
import '../state/settings_controller.dart';
import '../state/vpn_controller.dart';
import 'sheets.dart';

class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vpn = context.read<VpnController>();
    final settings = context.read<SettingsController>();
    final auth = context.read<AuthController>();
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    void go(Widget w) => nav.push(MaterialPageRoute(builder: (_) => w));

    Widget item(IconData icon, String title, VoidCallback f) => ListTile(
          leading: Icon(icon, color: cs.primary),
          title: Text(title, style: TextStyle(color: cs.primary, fontSize: 18, fontWeight: FontWeight.w600)),
          onTap: () {
            nav.pop();
            f();
          },
        );

    return Drawer(
      backgroundColor: cs.surface,
      child: ListView(padding: EdgeInsets.zero, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 56, 20, 20),
          color: Colors.black26,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Janan VPN', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Secure • Private • Fast', style: TextStyle(color: cs.onSurface.withAlpha(170), fontSize: 16)),
          ]),
        ),
        item(Icons.file_download_outlined, 'Import Config', () => showImportSheet(nav.context)),
        item(Icons.download, 'UPDATE', () async {
          await vpn.checkRemote();
          final url = vpn.updateUrl;
          if (url == null) {
            messenger.showSnackBar(const SnackBar(content: Text('You are up to date')));
            return;
          }
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        }),
        item(Icons.send, 'TELEGRAM', () => launchUrl(Uri.parse(settings.telegramUrl), mode: LaunchMode.externalApplication)),
        if (Platform.isAndroid) item(Icons.share, 'Hotspot Share', () => go(const HotspotScreen())),
        item(Icons.build, 'App Settings', () => go(const AppSettingsScreen())),
        item(Icons.my_location, 'IP HUNTER', () => go(const IpHunterScreen())),
        item(Icons.palette, 'Theme Settings', () => go(const ThemeScreen())),
        item(Icons.receipt_long, 'Connection Logs', () => go(const LogsScreen())),
        item(Icons.info_outline, 'About Info', () => go(const AboutScreen())),
        item(Icons.fingerprint, 'HWID', () => go(const HwidScreen())),
        if (auth.required && auth.loggedIn)
          item(Icons.logout, 'LOGOUT', () async {
            await vpn.stop();
            await auth.logout();
          }),
        item(Icons.close, 'EXIT', () async {
          await vpn.stop();
          SystemNavigator.pop();
        }),
      ]),
    );
  }
}
