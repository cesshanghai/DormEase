import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';

/// Shared building blocks for the redesigned admin pages (Payments, ...).

const kPinkBg = Color(0xFFFFF1F2);
const kLineColor = Color(0xFFE5E5E5);
const kButtonGradient = LinearGradient(colors: [Color(0xFFB5395B), kMaroon]);
const kHintStyle = TextStyle(color: Color(0xFF9CA3AF), fontSize: 14);

InputDecoration fieldDecoration(
    {String? hint, bool enabled = true, Widget? suffix}) {
  OutlineInputBorder b(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: c));
  return InputDecoration(
    hintText: hint,
    hintStyle: kHintStyle,
    isDense: true,
    suffixIcon: suffix,
    filled: true,
    fillColor: enabled ? Colors.white : const Color(0xFFF1F1F1),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    border: b(const Color(0xFFD4D4D4)),
    enabledBorder: b(const Color(0xFFD4D4D4)),
    disabledBorder: b(const Color(0xFFE5E5E5)),
    focusedBorder: b(kMaroon),
  );
}

class LabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  final String? helper;
  const LabeledField(this.label, this.child, {super.key, this.helper});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.black87)),
        const SizedBox(height: 6),
        child,
        if (helper != null) ...[
          const SizedBox(height: 4),
          Text(helper!,
              style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
        ],
      ],
    );
  }
}

/// A read-only box that looks like an input and opens a date picker.
class DateField extends StatelessWidget {
  final String? text; // null -> shows [placeholder]
  final String placeholder;
  final VoidCallback? onTap;
  final bool monthOnly;
  const DateField(
      {super.key,
      required this.text,
      this.placeholder = 'mm/dd/yyyy',
      required this.onTap,
      this.monthOnly = false});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: InputDecorator(
        decoration: fieldDecoration(
            enabled: onTap != null,
            suffix: const Icon(Icons.calendar_today_outlined,
                size: 17, color: Colors.black54)),
        child: Text(text ?? placeholder,
            style: text == null
                ? kHintStyle
                : const TextStyle(fontSize: 14, color: Colors.black87)),
      ),
    );
  }
}

String fmtSlashDate(DateTime d) => DateFormat('MM/dd/yyyy').format(d);

class GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final double height;
  const GradientButton(
      {super.key,
      required this.label,
      required this.onPressed,
      this.busy = false,
      this.icon,
      this.height = 48});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.7 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          height: height,
          decoration: BoxDecoration(
              gradient: kButtonGradient,
              borderRadius: BorderRadius.circular(12)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (icon != null) ...[
                          Icon(icon, size: 18, color: Colors.white),
                          const SizedBox(width: 8)
                        ],
                        Text(label,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5)),
                      ]),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class FilterDropdown extends StatelessWidget {
  final String value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;
  const FilterDropdown(
      {super.key,
      required this.value,
      required this.items,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD4D4D4)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          items: items,
          onChanged: onChanged,
          style: const TextStyle(fontSize: 14, color: Colors.black87),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}

/// « Previous  1 2 3  Next »
class PagerBar extends StatelessWidget {
  final int page, pages;
  final ValueChanged<int> onPage;
  const PagerBar(
      {super.key,
      required this.page,
      required this.pages,
      required this.onPage});

  @override
  Widget build(BuildContext context) {
    Widget nav(String label, VoidCallback? onTap) => TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
              foregroundColor: Colors.black54, minimumSize: const Size(0, 36)),
          child: Text(label, style: const TextStyle(fontSize: 12.5)),
        );
    final from = max(0, page - 2);
    final to = min(pages, from + 5);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      nav('« Previous', page > 0 ? () => onPage(page - 1) : null),
      for (var i = from; i < to; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => onPage(i),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: i == page ? kMaroon : Colors.transparent,
                  borderRadius: BorderRadius.circular(8)),
              child: Text('${i + 1}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: i == page ? Colors.white : Colors.black54)),
            ),
          ),
        ),
      nav('Next »', page < pages - 1 ? () => onPage(page + 1) : null),
    ]);
  }
}

/// Dashed rounded rectangle (upload drop zone).
class DashedBox extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  const DashedBox({super.key, required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: CustomPaint(
        painter: DashedBorderPainter(),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: child),
      ),
    );
  }
}

class DashedBorderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(10)));
    final paint = Paint()
      ..color = const Color(0xFFD4D4D4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, min(d + 5, m.length)), paint);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Light-green success banner shown at the top of a page ("Request deleted.").
class FlashBanner extends StatelessWidget {
  final String message;
  final VoidCallback? onClose;
  const FlashBanner(this.message, {super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD1FAE5)),
      ),
      child: Row(children: [
        Expanded(
            child: Text(message,
                style:
                    const TextStyle(color: Color(0xFF047857), fontSize: 13.5))),
        if (onClose != null)
          InkWell(
              onTap: onClose,
              child:
                  const Icon(Icons.close, size: 16, color: Color(0xFF047857))),
      ]),
    );
  }
}
