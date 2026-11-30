import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'theme.dart';

final _peso = NumberFormat.currency(symbol: '₱', decimalDigits: 2);
String money(num v) => _peso.format(v);
String fmtDate(DateTime d) => DateFormat('MMM dd, yyyy').format(d);
String fmtMonth(DateTime d) => DateFormat('MMMM yyyy').format(d);

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
  return parts.map((w) => w[0].toUpperCase()).join();
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String yes = 'Confirm',
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(90, 40),
            backgroundColor: danger ? Colors.red : kMaroon,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return ok ?? false;
}

Future<void> infoDialog(BuildContext context, String title, String message) {
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
    ),
  );
}

/// Shows an image from Cloudinary in a dialog.
Future<void> showImageDialog(BuildContext context, String title, String? url) {
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: url == null || url.isEmpty
            ? const Text('No image.')
            : SingleChildScrollView(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (c, child, p) => p == null
                      ? child
                      : const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
                  errorBuilder: (c, e, s) => const Text('Could not load the image.'),
                ),
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
    ),
  );
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE5E5E5)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const Pill(this.text, {super.key, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

extension BillStateUi on BillState {
  String get label => switch (this) {
        BillState.paid => 'Paid',
        BillState.awaiting => 'Awaiting verification',
        BillState.overdue => 'Overdue',
        BillState.overduePartiallyPaid => 'Overdue · Partially paid',
        BillState.partiallyPaid => 'Partially paid',
        BillState.gracePeriod => 'Grace period',
        BillState.due => 'Due',
      };
  Color get bg => switch (this) {
        BillState.paid => const Color(0xFFE8F8F0),
        BillState.awaiting => const Color(0xFFE0F2FE),
        BillState.overdue => const Color(0xFFFFE4E6),
        BillState.overduePartiallyPaid => const Color(0xFFFFE4E6),
        BillState.partiallyPaid => const Color(0xFFE0F2FE),
        BillState.gracePeriod => const Color(0xFFFEF3C7),
        BillState.due => const Color(0xFFFEF3C7),
      };
  Color get fg => switch (this) {
        BillState.paid => const Color(0xFF059669),
        BillState.awaiting => const Color(0xFF0284C7),
        BillState.overdue => const Color(0xFFE11D48),
        BillState.overduePartiallyPaid => const Color(0xFFE11D48),
        BillState.partiallyPaid => const Color(0xFF0284C7),
        BillState.gracePeriod => const Color(0xFFD97706),
        BillState.due => const Color(0xFFD97706),
      };
}

class StatePill extends StatelessWidget {
  final BillState state;
  const StatePill(this.state, {super.key});
  @override
  Widget build(BuildContext context) => Pill(state.label, bg: state.bg, fg: state.fg);
}

class InitialsAvatar extends StatelessWidget {
  final String name;
  final double size;
  const InitialsAvatar(this.name, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFFECDD3)),
      ),
      child: Text(
        initials(name),
        style: TextStyle(color: const Color(0xFFF43F5E), fontWeight: FontWeight.w700, fontSize: size * 0.32),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kMaroonDark)),
      );
}

class NoticeBox extends StatelessWidget {
  final IconData icon;
  final Color bg, fg;
  final String title, body;
  const NoticeBox({
    super.key,
    required this.icon,
    required this.bg,
    required this.fg,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(body, style: TextStyle(color: fg, fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
