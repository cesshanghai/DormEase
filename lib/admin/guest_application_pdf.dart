import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/models.dart';

String guestApplicationStatusLabel(GuestApplication application) =>
    switch (application.status) {
      'pending' => 'Pending Admin review',
      'approved_awaiting_confirmation' =>
        'Approved · awaiting applicant confirmation',
      'confirmed_awaiting_move_in' =>
        'Applicant confirmed · awaiting actual move-in',
      'expired' => 'Confirmation expired',
      'move_in_confirmed' => switch (application.conversionState) {
          'complete' => 'Move-in confirmed; tenant account setup complete',
          'failed' => 'Move-in confirmed; tenant account setup failed',
          'provisioning' =>
            'Move-in confirmed; tenant account setup in progress',
          _ => 'Move-in confirmed',
        },
      'converted' => 'Converted to active tenant',
      _ => 'Status needs review',
    };

Future<Uint8List> buildGuestApplicationPdf(GuestApplication application) async {
  final date = application.submittedAt == null
      ? 'Unavailable'
      : DateFormat('MMMM d, yyyy').format(application.submittedAt!);
  final doc = pw.Document();
  pw.Widget field(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 7),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 170,
              child: pw.Text(label,
                  style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold, fontSize: 10)),
            ),
            pw.Expanded(
              child: pw.Text(value.isEmpty ? 'Not provided' : value,
                  style: const pw.TextStyle(fontSize: 10)),
            ),
          ],
        ),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(42),
    build: (_) => [
      pw.Text('DORMEASE',
          style: pw.TextStyle(
              color: PdfColor.fromHex('#862846'),
              fontSize: 11,
              fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 8),
      pw.Text('Guest Application',
          style: pw.TextStyle(fontSize: 25, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 5),
      pw.Text('Submitted $date',
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.SizedBox(height: 12),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromHex('#FFF1F2'),
          borderRadius: pw.BorderRadius.circular(5),
        ),
        child: pw.Text(
            'Application status: ${guestApplicationStatusLabel(application)}',
            style: pw.TextStyle(
                color: PdfColor.fromHex('#862846'),
                fontSize: 10,
                fontWeight: pw.FontWeight.bold)),
      ),
      pw.SizedBox(height: 24),
      pw.Text('Applicant information',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.Divider(color: PdfColor.fromHex('#E5E5E5')),
      field('Full name', application.fullName),
      field('Email address', application.email),
      field('Contact number', application.contactNumber),
      field('Gender', application.gender),
      field('Date of birth', application.dateOfBirth),
      field('Address', application.address),
      field('Province', application.province),
      field('City / Municipality', application.city),
      field('Barangay', application.barangay),
      field('Street / Purok / House number', application.street),
      pw.SizedBox(height: 18),
      pw.Text('Room preference',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.Divider(color: PdfColor.fromHex('#E5E5E5')),
      field('Preferred room', application.preferredRoomNumber),
      field('Preferred bunk position', application.preferredPosition),
      if (application.assignedRoomNumber.isNotEmpty) ...[
        field('Admin-assigned bedspace',
            'Room ${application.assignedRoomNumber}, Bunk ${application.assignedBunkNumber ?? '—'} · ${application.assignedPosition}'),
        field(
            'Approval date',
            application.approvedAt == null
                ? ''
                : DateFormat('MMMM d, yyyy h:mm a')
                    .format(application.approvedAt!)),
        field(
            'Confirmation deadline',
            application.confirmationDeadlineAt == null
                ? ''
                : DateFormat('MMMM d, yyyy h:mm a')
                    .format(application.confirmationDeadlineAt!)),
        field(
            'Intended move-in date',
            application.confirmedMoveInDate.isNotEmpty
                ? application.confirmedMoveInDate
                : application.intendedMoveInDate),
        field(
            'Applicant confirmed at',
            application.applicantConfirmedAt == null
                ? ''
                : DateFormat('MMMM d, yyyy h:mm a')
                    .format(application.applicantConfirmedAt!)),
        if (application.actualMoveInConfirmedAt != null)
          field(
              'Actual move-in verified at',
              DateFormat('MMMM d, yyyy h:mm a')
                  .format(application.actualMoveInConfirmedAt!)),
      ],
      pw.SizedBox(height: 18),
      pw.Text('Emergency contact',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.Divider(color: PdfColor.fromHex('#E5E5E5')),
      field('Full name', application.emergencyName),
      field('Relationship', application.emergencyRelationship),
      field('Contact number', application.emergencyNumber),
      pw.SizedBox(height: 18),
      pw.Text('Rules & Regulations acceptance',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.Divider(color: PdfColor.fromHex('#E5E5E5')),
      field('Accepted', application.acceptedRules ? 'Yes' : 'No'),
      field('Rules version', application.acceptedRulesVersion),
      field(
          'Accepted at',
          application.acceptedRulesAt == null
              ? ''
              : DateFormat('MMMM d, yyyy h:mm a')
                  .format(application.acceptedRulesAt!)),
      pw.SizedBox(height: 34),
      pw.Row(children: [
        pw.Expanded(child: _signatureLine('Applicant signature')),
        pw.SizedBox(width: 36),
        pw.Expanded(child: _signatureLine('Admin move-in confirmation')),
      ]),
      pw.SizedBox(height: 22),
      _signatureLine('Actual move-in date (if completed)'),
      pw.SizedBox(height: 24),
      pw.Text(
        application.status == 'converted'
            ? 'Tenant activation was recorded after Admin confirmation of actual move-in. This document is not an official receipt or government-issued document.'
            : 'This document records the current application status only. Approval or applicant confirmation does not itself activate a Tenant or start billing. Actual move-in must be confirmed by Admin.',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
      ),
    ],
  ));
  return doc.save();
}

pw.Widget _signatureLine(String label) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(height: 1, color: PdfColors.grey600),
        pw.SizedBox(height: 5),
        pw.Text(label,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      ],
    );

Future<void> printGuestApplicationPdf(GuestApplication application) async {
  final bytes = await buildGuestApplicationPdf(application);
  final safeName =
      application.fullName.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  await Printing.layoutPdf(
    name: 'DormEase_guest_application_$safeName',
    onLayout: (_) async => bytes,
  );
}
