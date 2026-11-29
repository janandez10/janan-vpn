import 'package:flutter/material.dart';
import '../state/vpn_controller.dart';

class StartButton extends StatelessWidget {
  const StartButton({super.key, required this.status, required this.onTap});

  final VpnStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final connected = status == VpnStatus.connected;
    final busy = status == VpnStatus.connecting || status == VpnStatus.disconnecting;
    final ring = connected ? cs.tertiary : busy ? Colors.amber : cs.primary.withAlpha(90);
    return GestureDetector(
      onTap: status == VpnStatus.disconnecting ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 160,
        height: 160,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: ring,
          boxShadow: [BoxShadow(color: ring.withAlpha(connected ? 150 : 60), blurRadius: 28)],
        ),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: Colors.black26, width: 6),
          ),
          child: busy
              ? CircularProgressIndicator(color: cs.primary)
              : Icon(Icons.power_settings_new, size: 46, color: connected ? cs.tertiary : Colors.black54),
        ),
      ),
    );
  }
}
