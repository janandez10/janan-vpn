import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';
import 'screens/home_screen.dart';
import 'state/settings_controller.dart';
import 'state/vpn_controller.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsController();
  await settings.load();
  final vpn = VpnController(settings);
  await vpn.init();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: vpn),
    ],
    child: const JananApp(),
  ));
}

class JananApp extends StatelessWidget {
  const JananApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return MaterialApp(
      title: 'Janan VPN',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(settings.themeKey),
      home: const LockGate(child: HomeScreen()),
    );
  }
}

class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _unlock();
  }

  Future<void> _unlock() async {
    if (!context.read<SettingsController>().biometricLock) {
      setState(() => _open = true);
      return;
    }
    try {
      final ok = await LocalAuthentication().authenticate(localizedReason: 'Unlock Janan VPN');
      if (mounted) setState(() => _open = ok);
    } catch (_) {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_open) return widget.child;
    return Scaffold(
      body: Center(child: FilledButton(onPressed: _unlock, child: const Text('Unlock'))),
    );
  }
}
