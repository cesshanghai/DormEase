import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/config.dart';
import '../core/firebase_environment.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'png_download_stub.dart'
    if (dart.library.js_interop) 'png_download_web.dart';

/// Every room gets its own link, built automatically from its id and the
/// address the website is running at. The "/#" makes it work on any hosting
/// (the website reads the part after the "#" to open the right room page).
String roomPortalUrl(Room room) {
  final base = AppConfig.portalBaseUrlForMode(
    useEmulators: useFirebaseEmulators,
    useFunctionsEmulator: useFirebaseFunctionsEmulator,
    webOrigin: kIsWeb ? Uri.base.origin : '',
  );
  return '$base/#/portal/room/${room.id}';
}

Future<void> showRoomQrDialog(BuildContext context, Room room) =>
    showDialog<void>(
        context: context, builder: (_) => _RoomQrDialog(room: room));

class _RoomQrDialog extends StatelessWidget {
  final Room room;
  const _RoomQrDialog({required this.room});

  Future<void> _download(BuildContext context) async {
    final painter = QrPainter(
      data: roomPortalUrl(room),
      version: QrVersions.auto,
      gapless: true,
      eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square, color: Color(0xFF4A1226)),
      dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square, color: Color(0xFF4A1226)),
    );
    final data =
        await painter.toImageData(1024, format: ui.ImageByteFormat.png);
    if (data == null) return;
    final ok = await downloadPng(
        'room-${room.roomNumber}-qr.png', data.buffer.asUint8List());
    if (!ok && context.mounted) {
      toast(context, 'Downloading a PNG works in the web app. Use Print here.');
    }
  }

  Future<void> _print() async {
    final doc = pw.Document();
    doc.addPage(pw.Page(
      build: (_) => pw.Center(
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.Text('Room ${room.roomNumber}',
                style:
                    pw.TextStyle(fontSize: 32, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.Text('Scan to open the room page. No app needed.',
                style: const pw.TextStyle(fontSize: 14)),
            pw.SizedBox(height: 24),
            pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: roomPortalUrl(room),
                width: 300,
                height: 300),
          ],
        ),
      ),
    ));
    await Printing.layoutPdf(
        name: 'Room ${room.roomNumber} QR', onLayout: (_) => doc.save());
  }

  @override
  Widget build(BuildContext context) {
    final url = roomPortalUrl(room);
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  icon:
                      const Icon(Icons.close, size: 18, color: Colors.black38),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const Text('ROOM QR CODE',
                  style: TextStyle(
                      color: Color(0xFFF43F5E),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1)),
              const SizedBox(height: 6),
              Text(room.roomNumber,
                  style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E2A5A))),
              const SizedBox(height: 6),
              const Text(
                  'Visitors scan this to open the room page. No app needed.',
                  style: TextStyle(color: Colors.black54, fontSize: 12)),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFE5E5E5)),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: QrImageView(
                  data: url,
                  size: 200,
                  gapless: true,
                  eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square, color: kMaroonDark),
                  dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: kMaroonDark),
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(url,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black38, fontSize: 11)),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        foregroundColor: Colors.black87,
                        side: const BorderSide(color: Color(0xFFE5E5E5)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _download(context),
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('Download PNG'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: _print,
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text('Print'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
