import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../core/services/db.dart';
import '../core/widgets.dart';
import 'admin_ui.dart';
import 'signature_pad.dart';

/// Opens the auto-generated Official Receipt for a PAID bill.
Future<void> showOfficialReceipt(
  BuildContext context, {
  required Bill bill,
  Tenant? tenant,
  required String issuedBy,
  String? signature,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ReceiptDialog(
        bill: bill, tenant: tenant, issuedBy: issuedBy, signature: signature),
  );
}

class _ReceiptData {
  final String number,
      date,
      receivedFrom,
      address,
      amount,
      forPayment,
      method,
      tenantName,
      issuedBy;
  final double total;
  final SignatureData? signature;
  _ReceiptData({
    required this.number,
    required this.date,
    required this.receivedFrom,
    required this.address,
    required this.amount,
    required this.forPayment,
    required this.method,
    required this.tenantName,
    required this.issuedBy,
    required this.total,
    required this.signature,
  });
}

class _ReceiptDialog extends StatefulWidget {
  final Bill bill;
  final Tenant? tenant;
  final String issuedBy;
  final String? signature;
  const _ReceiptDialog(
      {required this.bill,
      required this.tenant,
      required this.issuedBy,
      required this.signature});

  @override
  State<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends State<_ReceiptDialog> {
  int? _no;
  bool _noLoading = true;
  bool _noFailed = false;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _loadNumber();
  }

  Future<void> _loadNumber() async {
    try {
      final n = await Db.ensureReceiptNo(widget.bill);
      if (mounted) setState(() => _no = n);
    } catch (_) {
      if (mounted) _noFailed = true;
    } finally {
      if (mounted) setState(() => _noLoading = false);
    }
  }

  _ReceiptData get _data {
    final b = widget.bill;
    final total = b.amount + b.lateFee;
    final paid = b.paymentDate ?? b.dueDate;
    final period = DateTime.tryParse('${b.month}-01') ?? b.dueDate;
    final money2 = NumberFormat('#,##0.00');
    final addr = (b.address ?? '').trim().isNotEmpty
        ? b.address!.trim()
        : (widget.tenant?.addressLine ?? '');
    var forPayment = 'Rent of ${DateFormat('MMM yyyy').format(period)}';
    if (b.lateFee > 0) {
      forPayment += ' (incl. penalty ${money2.format(b.lateFee)})';
    }
    return _ReceiptData(
      number: _no == null
          ? (_noLoading ? '…' : '—')
          : _no.toString().padLeft(4, '0'),
      date: DateFormat('MMMM d, yyyy').format(paid),
      receivedFrom: b.tenantName,
      address: addr,
      amount: money2.format(total),
      forPayment: forPayment,
      method: b.paymentMethod ?? '',
      tenantName: b.tenantName,
      issuedBy: widget.issuedBy,
      total: total,
      signature: SignatureData.parse(widget.signature),
    );
  }

  Future<void> _print() async {
    setState(() => _printing = true);
    try {
      final bytes = await _buildPdf(_data);
      await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'Official-Receipt-${_data.number}');
    } catch (_) {
      if (mounted) toast(context, 'Could not open the print dialog.');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 470,
            maxHeight: MediaQuery.of(context).size.height * 0.94),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Official Receipt',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('Auto-generated · ${d.tenantName}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black45)),
                      ],
                    ),
                  ),
                  IconButton(
                      icon: const Icon(Icons.close,
                          size: 20, color: Colors.black38),
                      onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 8),
                child: Column(
                  children: [
                    _paper(d),
                    if (_noFailed)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Receipt number not assigned. Publish the updated firestore.rules, then reopen this receipt.',
                          style: TextStyle(
                              fontSize: 11.5, color: Color(0xFFD97706)),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (widget.bill.proofUrl != null)
                      TextButton.icon(
                        onPressed: () => showImageDialog(
                            context,
                            'Uploaded proof · ${d.tenantName}',
                            widget.bill.proofUrl),
                        icon: const Icon(Icons.image_outlined, size: 16),
                        label: const Text('View uploaded payment proof'),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 22),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: Colors.black87,
                      side: const BorderSide(color: Color(0xFFD4D4D4)),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GradientButton(
                      label: 'Print Receipt',
                      icon: Icons.print_outlined,
                      busy: _printing,
                      onPressed: _printing ? null : _print),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ the paper
  Widget _paper(_ReceiptData d) {
    const small = TextStyle(fontSize: 12, color: Colors.black87, height: 1.35);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD9D9D9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ReceiptInfo.business,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6)),
          const SizedBox(height: 3),
          Text(ReceiptInfo.address, textAlign: TextAlign.center, style: small),
          Text(ReceiptInfo.proprietor,
              textAlign: TextAlign.center,
              style: small.copyWith(fontWeight: FontWeight.w700)),
          Text(ReceiptInfo.tin,
              textAlign: TextAlign.center, style: small.copyWith(fontSize: 11)),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('OFFICIAL RECEIPT',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              Text.rich(TextSpan(children: [
                const TextSpan(
                    text: 'No. ',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                TextSpan(
                    text: d.number,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFE11D48))),
              ])),
            ],
          ),
          const SizedBox(height: 14),
          _line('Date', d.date),
          _line('Received from', d.receivedFrom, bold: true),
          _line('Address', d.address),
          _line('the amount of Pesos', d.amount),
          _line('in partial/full payment of', d.forPayment),
          _line('', d.method),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text('₱',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            Expanded(
                child: _dotted(Text(d.amount,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800)))),
          ]),
          const SizedBox(height: 14),
          Container(height: 1, color: const Color(0xFFEDEDED)),
          const SizedBox(height: 10),
          for (final l in ReceiptInfo.printerLines)
            Text(l,
                style: const TextStyle(
                    fontSize: 9.5, color: Colors.black45, height: 1.35)),
          const SizedBox(height: 26),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                  child: _signature(
                      d.tenantName.toUpperCase(), 'Tenant Signature', null)),
              const SizedBox(width: 18),
              Expanded(
                  child: _signature(d.issuedBy.toUpperCase(),
                      'Authorized Signature', d.signature)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (label.isNotEmpty) ...[
            Text(label,
                style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
            const SizedBox(width: 10),
          ],
          Expanded(
              child: _dotted(Text(value.isEmpty ? ' ' : value,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: bold ? FontWeight.w600 : FontWeight.w500)))),
        ],
      ),
    );
  }

  Widget _dotted(Widget child) => CustomPaint(
        painter: _DotLinePainter(),
        child: Padding(padding: const EdgeInsets.only(bottom: 4), child: child),
      );

  Widget _signature(String name, String caption, SignatureData? sig) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
            height: 44,
            child: sig == null
                ? null
                : SignatureView(data: sig, height: 44, strokeDesign: 5)),
        Container(height: 1.2, color: Colors.black87),
        const SizedBox(height: 6),
        Text(name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style:
                const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
        Text(caption,
            style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
      ],
    );
  }
}

class _DotLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF9CA3AF)
      ..strokeWidth = 1;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, size.height - 0.5),
          Offset(x + 1.5, size.height - 0.5), paint);
      x += 3.5;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ===================================================================== PDF (Print Receipt)

Future<({pw.Font regular, pw.Font bold, pw.Font italic, bool unicode})>
    _loadFonts() async {
  try {
    return (
      regular: await PdfGoogleFonts.notoSansRegular(),
      bold: await PdfGoogleFonts.notoSansBold(),
      italic: await PdfGoogleFonts.notoSansItalic(),
      unicode: true,
    );
  } catch (_) {
    // Offline: built-in fonts have no peso sign, so print "PHP" instead.
    return (
      regular: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
      italic: pw.Font.helveticaOblique(),
      unicode: false
    );
  }
}

Future<Uint8List> _buildPdf(_ReceiptData d) async {
  final f = await _loadFonts();
  final peso = f.unicode ? '₱' : 'PHP';
  final doc = pw.Document(title: 'Official Receipt ${d.number}');

  pw.Widget dotted(String value, {bool bold = false, double size = 11}) =>
      pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 2),
        decoration: const pw.BoxDecoration(
            border: pw.Border(
                bottom:
                    pw.BorderSide(width: 0.7, style: pw.BorderStyle.dotted))),
        child: pw.Text(value.isEmpty ? ' ' : value,
            style: pw.TextStyle(
                fontSize: size,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  pw.Widget line(String label, String value, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 11),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          if (label.isNotEmpty)
            pw.Padding(
                padding: const pw.EdgeInsets.only(right: 8),
                child:
                    pw.Text(label, style: const pw.TextStyle(fontSize: 10.5))),
          pw.Expanded(child: dotted(value, bold: bold)),
        ]),
      );

  pw.Widget sigDrawing(SignatureData sig) {
    const boxH = 40.0;
    const boxW = boxH * SignatureData.w / SignatureData.h;
    return pw.Center(
      child: pw.CustomPaint(
        size: const PdfPoint(boxW, boxH),
        painter: (PdfGraphics g, PdfPoint size) {
          final k = size.y / SignatureData.h;
          g
            ..setStrokeColor(PdfColors.black)
            ..setLineWidth(1.1)
            ..setLineCap(PdfLineCap.round)
            ..setLineJoin(PdfLineJoin.round);
          for (final s in sig.strokes) {
            if (s.length < 2) continue;
            g.moveTo(s.first.dx * k, size.y - s.first.dy * k);
            for (final p in s.skip(1)) {
              g.lineTo(p.dx * k, size.y - p.dy * k);
            }
            g.strokePath();
          }
        },
      ),
    );
  }

  pw.Widget signature(String name, String caption, SignatureData? sig) =>
      pw.Column(children: [
        pw.SizedBox(height: 40, child: sig == null ? null : sigDrawing(sig)),
        pw.Container(height: 1, color: PdfColors.black),
        pw.SizedBox(height: 4),
        pw.Text(name,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
        pw.Text(caption,
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
      ]);

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(28),
      theme: pw.ThemeData.withFont(
          base: f.regular, bold: f.bold, italic: f.italic),
      build: (_) => pw.Container(
        padding: const pw.EdgeInsets.all(18),
        decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey500, width: 0.8)),
        child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(ReceiptInfo.business,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 3),
              pw.Text(ReceiptInfo.address,
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.Text(ReceiptInfo.proprietor,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
              pw.Text(ReceiptInfo.tin,
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 9)),
              pw.SizedBox(height: 16),
              pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('OFFICIAL RECEIPT',
                        style: pw.TextStyle(
                            fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    pw.Row(children: [
                      pw.Text('No. ', style: const pw.TextStyle(fontSize: 11)),
                      pw.Text(d.number,
                          style: pw.TextStyle(
                              fontSize: 14,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColors.red600)),
                    ]),
                  ]),
              pw.SizedBox(height: 14),
              line('Date', d.date),
              line('Received from', d.receivedFrom, bold: true),
              line('Address', d.address),
              line('the amount of Pesos', d.amount),
              line('in partial/full payment of', d.forPayment),
              line('', d.method),
              pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 8),
                    child: pw.Text(peso,
                        style: pw.TextStyle(
                            fontSize: 13, fontWeight: pw.FontWeight.bold))),
                pw.Expanded(child: dotted(d.amount, bold: true, size: 14)),
              ]),
              pw.SizedBox(height: 14),
              pw.Container(height: 0.6, color: PdfColors.grey300),
              pw.SizedBox(height: 8),
              for (final l in ReceiptInfo.printerLines)
                pw.Text(l,
                    style: const pw.TextStyle(
                        fontSize: 7.5, color: PdfColors.grey600)),
              pw.Spacer(),
              pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                pw.Expanded(
                    child: signature(
                        d.tenantName.toUpperCase(), 'Tenant Signature', null)),
                pw.SizedBox(width: 18),
                pw.Expanded(
                    child: signature(d.issuedBy.toUpperCase(),
                        'Authorized Signature', d.signature)),
              ]),
            ]),
      ),
    ),
  );
  return doc.save();
}
