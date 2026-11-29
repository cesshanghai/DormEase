import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/models.dart';
import 'report_issue_screen.dart';
import 'tenant_utils.dart';

/// Scan the QR code on the room door, then report an issue for that room.
/// The code holds `<site>/#/portal/room/<roomId>` (made in the admin's Rooms page).
/// Older codes without the "#" (`<site>/portal/room/<roomId>`) still work.
class QrReportScreen extends StatefulWidget {
  final Tenant tenant;
  const QrReportScreen({super.key, required this.tenant});

  @override
  State<QrReportScreen> createState() => _QrReportScreenState();
}

class _QrReportScreenState extends State<QrReportScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  String? _message;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The room id in a room QR code, or null if this isn't a room code.
  /// Works for `https://site/#/portal/room/<id>` and `https://site/portal/room/<id>`
  /// (also with "/info" or a "?query" after the id).
  String? _roomIdFrom(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;

    // Reads the text as it is, so it does not matter whether the address has a "#".
    final match = RegExp(r'/portal/room/([A-Za-z0-9_-]+)').firstMatch(text);
    if (match != null) return match.group(1);

    // Fallback for any other ".../room/<id>" address.
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    final segs = uri.pathSegments;
    final i = segs.indexOf('room');
    if (i == -1 || i + 1 >= segs.length) return null;
    return segs[i + 1];
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final raw =
        capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if (raw == null) return;

    final id = _roomIdFrom(raw);
    if (id == null) {
      setState(() => _message = 'That is not a DormEase room QR code.');
      return;
    }
    if (id != widget.tenant.roomId) {
      setState(() => _message =
          'That QR code is for another room. Scan the one for ${roomLabel(widget.tenant.roomNumber)}.');
      return;
    }

    _handled = true;
    Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) => ReportIssueScreen(tenant: widget.tenant)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan room QR'),
        actions: [
          IconButton(
            tooltip: 'Flashlight',
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Could not open the camera. Allow camera access for DormEase in your phone settings, or use "Report without scanning".',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
          ),
          Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final frameSize =
                    (constraints.biggest.shortestSide * .68).clamp(0.0, 260.0);
                return Container(
                  width: frameSize,
                  height: frameSize,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2.5),
                    borderRadius: BorderRadius.circular(18),
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 28,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .58),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _message ??
                            'Point the camera at the QR code on your room door.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: _message == null
                                ? Colors.white
                                : const Color(0xFFFFB3C6),
                            fontSize: 14,
                            height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: () => Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    ReportIssueScreen(tenant: widget.tenant))),
                        child: const Text('Report without scanning'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
