import 'dart:io' as io;
import 'package:atlas_core/atlas_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'strings.dart';

bool get canScanQr => io.Platform.isAndroid || io.Platform.isIOS;

/// Shows the pairing QR and waits for the other device. Pops with the merge report (or null).
Future<SyncReport?> showHostDialog(BuildContext context, FolderSync sync) =>
    showDialog<SyncReport>(context: context, barrierDismissible: false, builder: (_) => _HostDialog(sync: sync));

class _HostDialog extends StatefulWidget {
  const _HostDialog({required this.sync});
  final FolderSync sync;
  @override
  State<_HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<_HostDialog> {
  LanHost? host;
  String? error;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    try {
      final h = await LanHost.start(widget.sync);
      if (!mounted) {
        await h.stop();
        return;
      }
      setState(() => host = h);
      final rep = await h.result;
      if (mounted) Navigator.pop(context, rep);
    } catch (_) {
      if (mounted) setState(() => error = 'x');
    }
  }

  @override
  void dispose() {
    host?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final h = host;
    return AlertDialog(
      title: Text(s.t('lan_show')),
      content: SingleChildScrollView(
        child: error != null
            ? Text(s.t('lan_host_err'))
            : h == null
                ? const Center(child: CircularProgressIndicator())
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    if (h.invite.hosts.isEmpty)
                      Text(s.t('lan_no_network'))
                    else ...[
                      Text(s.t('lan_host_note')),
                      const SizedBox(height: 12),
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(8),
                        child: QrImageView(data: h.invite.encode(), size: 240, backgroundColor: Colors.white),
                      ),
                      const SizedBox(height: 12),
                      Text(s.t('lan_code_note'), style: Theme.of(context).textTheme.bodySmall),
                      SelectableText(h.invite.encode(), style: const TextStyle(fontSize: 12)),
                      TextButton.icon(
                        icon: const Icon(Icons.copy, size: 18),
                        label: Text(s.t('copy')),
                        onPressed: () => Clipboard.setData(ClipboardData(text: h.invite.encode())),
                      ),
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(),
                      Text(s.t('lan_waiting'), style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('cancel')))],
    );
  }
}

/// Opens the camera and returns the first valid invite it sees.
Future<LanInvite?> scanInvite(BuildContext context) =>
    Navigator.of(context).push<LanInvite>(MaterialPageRoute(builder: (_) => const _ScanPage()));

class _ScanPage extends StatefulWidget {
  const _ScanPage();
  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool done = false;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('lan_scan'))),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Text(s.t('lan_scan_note'))),
        Expanded(
          child: MobileScanner(
            onDetect: (capture) {
              if (done) return;
              for (final b in capture.barcodes) {
                final inv = LanInvite.parse(b.rawValue ?? '');
                if (inv != null) {
                  done = true;
                  Navigator.pop(context, inv);
                  return;
                }
              }
            },
            errorBuilder: (c, e, _) => Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(s.t('lan_cam_err')))),
          ),
        ),
      ]),
    );
  }
}

/// Manual fallback: paste the code shown under the QR.
Future<LanInvite?> askInvite(BuildContext context) async {
  final s = S.of(context);
  final ctl = TextEditingController();
  final raw = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
            title: Text(s.t('lan_manual')),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(s.t('lan_enter')),
              TextField(controller: ctl, autofocus: true, maxLines: 3),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text(s.t('cancel'))),
              FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: Text(s.t('save'))),
            ],
          ));
  if (raw == null) return null;
  final inv = LanInvite.parse(raw);
  if (inv == null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('lan_bad_code'))));
  }
  return inv;
}
