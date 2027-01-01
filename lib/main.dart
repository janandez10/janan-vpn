import 'dart:async';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'state/auth_controller.dart';
import 'state/settings_controller.dart';
import 'state/vpn_controller.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsController();
  await settings.load();
  final auth = AuthController(settings);
  final vpn = VpnController(settings);
  vpn.connectGuard = () => auth.blockReason;
  await vpn.init();
  auth.revalidate();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: vpn),
    ],
    child: const JananApp(),
  ));
}

class JananApp extends StatefulWidget {
  const JananApp({super.key});

  @override
  State<JananApp> createState() => _JananAppState();
}

class _JananAppState extends State<JananApp> with WidgetsBindingObserver {
  Timer? _revalidateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Catches a "kicked" session (signed in elsewhere) while the app stays open, not just at
    // next launch: re-check periodically and whenever the app comes back to the foreground.
    _revalidateTimer = Timer.periodic(const Duration(minutes: 5), (_) => _revalidate());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _revalidate();
  }

  void _revalidate() {
    if (!mounted) return;
    context.read<AuthController>().revalidate();
  }

  @override
  void dispose() {
    _revalidateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return MaterialApp(
      title: 'Janan VPN',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(settings.themeKey),
      home: const LockGate(child: AuthGate(child: HomeScreen())),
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

/// Shows the login screen until the user is signed in (only when a login server is configured).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    // authUrl (which auth.required depends on) lives in SettingsController and is only known
    // once checkRemote() fetches it, so this must rebuild on settings changes too, not just
    // on AuthController ones, or a freshly installed app never routes to the login screen.
    context.watch<SettingsController>();
    if (auth.required && !auth.loggedIn) return const LoginScreen();
    return child;
  }
}
