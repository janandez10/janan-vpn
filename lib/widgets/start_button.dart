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
    final ring = connected ? cs.tertiary : const Color(0xFFF4B6B6);
    final core = connected ? const Color(0xFF0D7A4B) : const Color(0xFF1E2BD6);
    return GestureDetector(
      onTap: status == VpnStatus.disconnecting ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 150,
        height: 150,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: cs.primary, width: 3),
          boxShadow: [BoxShadow(color: cs.primary.withAlpha(connected ? 130 : 60), blurRadius: 26)],
        ),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(shape: BoxShape.circle, color: ring),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: core),
            child: busy
                ? const CircularProgressIndicator(color: Colors.white)
                : Text(
                    connected ? 'STOP' : 'START',
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ),
    );
  }
}
