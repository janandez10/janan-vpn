import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/vpn_controller.dart';

/// Confirms, then downloads and installs, a new build. Shared by the drawer's UPDATE
/// button and the automatic "update available" prompt shown on launch.
Future<void> runUpdateFlow(BuildContext context, VpnController vpn) async {
  final version = vpn.updateVersion ?? 'a new version';
  final go = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Update available'),
      content: Text('Janan VPN $version is ready. Download and install it now?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Update')),
      ],
    ),
  );
  if (go != true || !context.mounted) return;

  unawaited(vpn.downloadAndInstallUpdate());
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => ChangeNotifierProvider.value(
      value: vpn,
      child: Consumer<VpnController>(
        builder: (c, v, _) {
          if (!v.downloadingUpdate) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (Navigator.of(dialogContext).canPop()) Navigator.of(dialogContext).pop();
              if (v.message.isNotEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(v.message)));
              }
            });
          }
          return AlertDialog(
            title: const Text('Downloading update'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              LinearProgressIndicator(value: v.updateProgress > 0 ? v.updateProgress : null),
              const SizedBox(height: 12),
              Text(v.updateProgress > 0 ? '${(v.updateProgress * 100).toStringAsFixed(0)}%' : 'Starting…'),
            ]),
          );
        },
      ),
    ),
  );
}
