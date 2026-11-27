import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/vpn_controller.dart';

class HotspotScreen extends StatefulWidget {
  const HotspotScreen({super.key});

  @override
  State<HotspotScreen> createState() => _HotspotScreenState();
}

class _HotspotScreenState extends State<HotspotScreen> {
  String? _proxy;

  @override
  Widget build(BuildContext context) {
    final vpn = context.read<VpnController>();
    final cs = Theme.of(context).colorScheme;

    Widget step(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(t, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        );

    Widget action(String t, VoidCallback f) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: cs.primary),
            onPressed: f,
            child: Text(t, style: TextStyle(color: cs.surface, fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Hotspot Share')),
      body: ListView(children: [
        step('STEP 1: TURN ON WI-FI HOTSPOT'),
        action('WI-FI HOTSPOT', vpn.channel.openHotspotSettings),
        step('STEP 2: START SHARING'),
        action(_proxy == null ? 'START VPNSHARE' : 'STOP VPNSHARE', () async {
          if (_proxy == null) {
            final r = await vpn.channel.startShare(8282);
            setState(() => _proxy = r);
          } else {
            await vpn.channel.stopShare();
            setState(() => _proxy = null);
          }
        }),
        step('STEP 3:'),
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            const Text('1. Connect the other device to your Wi-Fi hotspot', style: TextStyle(fontSize: 17)),
            const SizedBox(height: 10),
            const Text('2. Modify the Wi-Fi network and add the following proxy:', style: TextStyle(fontSize: 17)),
            const SizedBox(height: 14),
            Text(_proxy ?? 'NOT YET RUNNING',
                style: TextStyle(color: cs.primary, fontSize: 22, fontWeight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }
}
