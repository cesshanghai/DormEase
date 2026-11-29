import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'theme.dart';

/// Shared Material outline icons used for the same concepts in every portal.
abstract final class DormEaseIcons {
  static const dashboard = Icons.dashboard_outlined;
  static const home = Icons.home_outlined;
  static const rooms = Icons.apartment_outlined;
  static const tenants = Icons.people_outline;
  static const staff = Icons.verified_user_outlined;
  static const payments = Icons.account_balance_wallet_outlined;
  static const billing = Icons.event_repeat_outlined;
  static const maintenance = Icons.build_outlined;
  static const announcements = Icons.campaign_outlined;
  static const notifications = Icons.notifications_none;
  static const settings = Icons.settings_outlined;
  static const profile = Icons.person_outline;
  static const assistant = Icons.auto_awesome_outlined;
  static const history = Icons.history;
  static const qrReport = Icons.qr_code_scanner;
  static const search = Icons.search;
  static const filters = Icons.filter_list;
  static const edit = Icons.edit_outlined;
  static const delete = Icons.delete_outline;
  static const cancel = Icons.cancel_outlined;
  static const confirm = Icons.check_circle_outline;
  static const warning = Icons.warning_amber_outlined;
  static const error = Icons.error_outline;
  static const empty = Icons.inbox_outlined;
}

final _peso = NumberFormat.currency(symbol: '₱', decimalDigits: 2);
String money(num v) => _peso.format(v);
DateTime _manilaCalendarValue(DateTime value) {
  final manila = value.toUtc().add(const Duration(hours: 8));
  return DateTime(manila.year, manila.month, manila.day);
}

String fmtDate(DateTime d) =>
    DateFormat('MMM dd, yyyy').format(_manilaCalendarValue(d));
String fmtMonth(DateTime d) =>
    DateFormat('MMMM yyyy').format(_manilaCalendarValue(d));

String initials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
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
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel')),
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
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))
      ],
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
                      : const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator())),
                  errorBuilder: (c, e, s) =>
                      const Text('Could not load the image.'),
                ),
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('Close'))
      ],
    ),
  );
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const AppCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(DmSpace.lg),
      this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kSurface,
      borderRadius: BorderRadius.circular(DmRadius.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(DmRadius.card),
        onTap: onTap,
        mouseCursor:
            onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        hoverColor: kBrandTint,
        focusColor: kBrandTint,
        splashColor: kMaroon.withValues(alpha: .10),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DmRadius.card),
            border: Border.all(color: kBorder),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Compact DormEase architectural mark used on the splash and Admin hero.
class DormEaseMark extends StatelessWidget {
  final Color color;
  final double size;

  const DormEaseMark({super.key, required this.color, this.size = 48});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _DormEaseMarkPainter(color)),
      );
}

class _DormEaseMarkPainter extends CustomPainter {
  final Color color;
  const _DormEaseMarkPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 48;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8 * unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final building = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * .18, size.height * .12, size.width * .64,
          size.height * .80),
      Radius.circular(3.5 * unit),
    );
    canvas.drawRRect(building, stroke);
    canvas.drawLine(Offset(size.width * .12, size.height * .92),
        Offset(size.width * .88, size.height * .92), stroke);
    for (final x in [.34, .66]) {
      for (final y in [.32, .51]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(size.width * x, size.height * y),
              width: 4.2 * unit,
              height: 4.2 * unit,
            ),
            Radius.circular(unit),
          ),
          fill,
        );
      }
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * .44, size.height * .65, size.width * .12,
            size.height * .27),
        Radius.circular(2 * unit),
      ),
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _DormEaseMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

class Pill extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const Pill(this.text, {super.key, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: DmSpace.md, vertical: DmSpace.xs),
      decoration: BoxDecoration(
          color: bg, borderRadius: BorderRadius.circular(DmRadius.pill)),
      child: Text(
        text,
        softWrap: true,
        textAlign: TextAlign.center,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

extension BillStateUi on BillState {
  String get label => switch (this) {
        BillState.cancelled => 'Cancelled',
        BillState.needsReview => 'Needs review',
        BillState.upcoming => 'Upcoming',
        BillState.paid => 'Paid',
        BillState.awaiting => 'Awaiting verification',
        BillState.overdue => 'Overdue',
        BillState.overduePartiallyPaid => 'Overdue · Partially paid',
        BillState.partiallyPaid => 'Partially paid',
        BillState.gracePeriod => 'Grace period',
        BillState.due => 'Due',
      };
  Color get bg => switch (this) {
        BillState.cancelled => const Color(0xFFE5E7EB),
        BillState.needsReview => const Color(0xFFE5E7EB),
        BillState.upcoming => kBrandTint,
        BillState.paid => kSuccessSurface,
        BillState.awaiting => kInfoSurface,
        BillState.overdue => kErrorSurface,
        BillState.overduePartiallyPaid => kErrorSurface,
        BillState.partiallyPaid => const Color(0xFFE0F2FE),
        BillState.gracePeriod => kWarningSurface,
        BillState.due => kWarningSurface,
      };
  Color get fg => switch (this) {
        BillState.cancelled => const Color(0xFF4B5563),
        BillState.needsReview => const Color(0xFF4B5563),
        BillState.upcoming => kMaroon,
        BillState.paid => kSuccess,
        BillState.awaiting => kInfo,
        BillState.overdue => kError,
        BillState.overduePartiallyPaid => kError,
        BillState.partiallyPaid => const Color(0xFF0284C7),
        BillState.gracePeriod => kWarning,
        BillState.due => kWarning,
      };
}

class StatePill extends StatelessWidget {
  final BillState state;
  const StatePill(this.state, {super.key});
  @override
  Widget build(BuildContext context) =>
      Pill(state.label, bg: state.bg, fg: state.fg);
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
        style: TextStyle(
            color: const Color(0xFFF43F5E),
            fontWeight: FontWeight.w700,
            fontSize: size * 0.32),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: DmSpace.xl, bottom: DmSpace.sm),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: kMaroonDark, fontWeight: FontWeight.w700)),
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
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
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
