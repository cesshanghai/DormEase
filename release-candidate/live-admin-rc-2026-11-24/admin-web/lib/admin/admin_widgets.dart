import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// Maroon banner at the top of every admin page (same as the Laravel version).
class PageHero extends StatelessWidget {
  final String eyebrow, title, subtitle;
  final Widget? action;
  final IconData? eyebrowIcon;
  const PageHero(
      {super.key,
      required this.eyebrow,
      required this.title,
      required this.subtitle,
      this.action,
      this.eyebrowIcon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(32),
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [kMaroonDark, kMaroon]),
      ),
      child: LayoutBuilder(builder: (context, cons) {
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (eyebrowIcon != null) ...[
                Icon(eyebrowIcon, size: 14, color: const Color(0xB3FFFFFF)),
                const SizedBox(width: 6),
              ],
              Text(eyebrow.toUpperCase(),
                  style: TextStyle(
                      color:
                          Color(eyebrowIcon != null ? 0xB3FFFFFF : 0x99FFFFFF),
                      fontSize: eyebrowIcon != null ? 10 : 12,
                      letterSpacing: 0.8)),
            ]),
            const SizedBox(height: 8),
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(subtitle,
                  style: const TextStyle(
                      color: Color(0xB3FFFFFF), fontSize: 14, height: 1.4)),
            ),
          ],
        );
        if (action == null) {
          return SizedBox(width: double.infinity, child: text);
        }
        if (cons.maxWidth < 560) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, const SizedBox(height: 16), action!]);
        }
        return Row(children: [
          Expanded(child: text),
          const SizedBox(width: 16),
          action!
        ]);
      }),
    );
  }
}

/// White button used inside a PageHero.
class HeroButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  const HeroButton(
      {super.key,
      required this.label,
      required this.icon,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF7A2440),
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
    );
  }
}

/// Pink gradient button used on the Maintenance and Announcements banners.
class HeroGradientButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  const HeroGradientButton(
      {super.key,
      required this.label,
      required this.icon,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: const LinearGradient(
              colors: [Color(0xFFE8557A), Color(0xFFC23A5F)]),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A table inside a white card. Every DataRow must have one cell per column.
/// Header: grey band with small uppercase labels; rows are separated by thin lines.
class DataCard extends StatelessWidget {
  final List<String> columns;
  final List<DataRow> rows;
  final String empty;

  /// Search box / filters shown at the top of the card (like the Laravel "table card").
  final Widget? toolbar;

  /// Small grey text at the bottom, e.g. "Showing 3 of 3 registered rooms".
  final String? footer;
  const DataCard(
      {super.key,
      required this.columns,
      required this.rows,
      this.empty = 'Nothing here yet.',
      this.toolbar,
      this.footer});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E5E5)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (toolbar != null)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                    border:
                        Border(bottom: BorderSide(color: Color(0xFFF1F1F1)))),
                child: toolbar,
              ),
            if (rows.isEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                child: Center(
                    child: Text(empty,
                        style: const TextStyle(color: Colors.black38))),
              )
            else
              LayoutBuilder(
                builder: (context, cons) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: cons.maxWidth),
                    child: DataTable(
                      headingRowHeight: 44,
                      headingRowColor:
                          WidgetStateProperty.all(const Color(0xFFFAFAFA)),
                      dataRowMinHeight: 60,
                      dataRowMaxHeight: 76,
                      horizontalMargin: 20,
                      columnSpacing: 24,
                      dividerThickness: 1,
                      border: const TableBorder(
                          horizontalInside:
                              BorderSide(color: Color(0xFFF1F1F1))),
                      columns: [
                        for (final c in columns)
                          DataColumn(
                            label: Text(
                              c.toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF9CA3AF),
                                  letterSpacing: 0.6,
                                  fontWeight: FontWeight.w500),
                            ),
                          ),
                      ],
                      rows: rows,
                    ),
                  ),
                ),
              ),
            if (footer != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFF1F1F1)))),
                child: Text(footer!,
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF9CA3AF))),
              ),
          ],
        ),
      ),
    );
  }
}

/// Small stat card used on Rooms / Staff (Laravel "SummaryCard"): big value, caption, note, icon on the right.
class SummaryCard extends StatelessWidget {
  final IconData? icon;
  final String value, label, note;
  const SummaryCard(
      {super.key,
      required this.value,
      required this.label,
      required this.note,
      this.icon});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(label.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF9CA3AF),
                        letterSpacing: 0.6)),
                const SizedBox(height: 4),
                Text(note,
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ),
          ),
          if (icon != null)
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, size: 16, color: kMaroon),
            ),
        ],
      ),
    );
  }
}

/// Responsive row of cards: [perRow] columns on wide screens, 2 on medium, 1 on phones.
class CardGrid extends StatelessWidget {
  final List<Widget> children;
  final int wideColumns;
  const CardGrid({super.key, required this.children, this.wideColumns = 4});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      final cols =
          cons.maxWidth >= 768 ? wideColumns : (cons.maxWidth >= 480 ? 2 : 1);
      const gap = 16.0;
      final w = (cons.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final c in children) SizedBox(width: w, child: c)]);
    });
  }
}

/// Search box with a magnifier, like the Laravel tables.
class SearchBox extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  final double maxWidth;
  const SearchBox(
      {super.key,
      required this.hint,
      required this.onChanged,
      this.maxWidth = 360});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, minWidth: 200),
      child: TextField(
        onChanged: onChanged,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
          prefixIcon:
              const Icon(Icons.search, size: 18, color: Color(0xFF9CA3AF)),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD4D4D4))),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFD4D4D4))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: kMaroon, width: 2)),
        ),
      ),
    );
  }
}

/// Compact dropdown (Laravel <select>).
class SelectBox extends StatelessWidget {
  final String value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;
  const SelectBox(
      {super.key,
      required this.value,
      required this.items,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFD4D4D4))),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          items: items,
          onChanged: onChanged,
          style: const TextStyle(fontSize: 14, color: Colors.black87),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final IconData icon;
  final String value, label, note;
  final VoidCallback? onTap;
  const StatCard(
      {super.key,
      required this.icon,
      required this.value,
      required this.label,
      required this.note,
      this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 250,
      child: AppCard(
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: kMaroon),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w700)),
                  Text(label.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black45,
                          letterSpacing: 0.5)),
                  Text(note,
                      style:
                          const TextStyle(fontSize: 11, color: Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "₱3,000" (no decimals when the amount is whole) for dashboard numbers.
String pesoShort(num v) =>
    NumberFormat.currency(symbol: '₱', decimalDigits: v % 1 == 0 ? 0 : 2)
        .format(v);

/// Monthly Rental Collections: Paid / Awaiting verification / Due / Overdue.
class CollectionsCard extends StatelessWidget {
  final List<Bill> bills; // bills due this month
  final VoidCallback? onFullReport;
  const CollectionsCard({super.key, required this.bills, this.onFullReport});

  @override
  Widget build(BuildContext context) {
    final target = bills.fold(0.0, (t, b) => t + b.amount + b.lateFee);
    final paid = bills.fold(0.0, (t, b) => t + b.amountPaid);
    double outstandingFor(bool Function(Bill) include) => bills
        .where(include)
        .fold(0.0, (total, bill) => total + bill.outstandingBalance);
    final awaiting = outstandingFor((b) => b.state == BillState.awaiting);
    final due = outstandingFor((b) => b.state == BillState.due ||
        b.state == BillState.gracePeriod || b.state == BillState.partiallyPaid);
    final overdue = outstandingFor((b) =>
        b.state == BillState.overdue || b.state == BillState.overduePartiallyPaid);

    int flex(double v) => target <= 0 ? 0 : (v / target * 1000).round();
    int pct(double v) => target <= 0 ? 0 : (v / target * 100).round();
    Widget seg(double v, Color c) => flex(v) == 0
        ? const SizedBox.shrink()
        : Expanded(flex: flex(v), child: Container(height: 10, color: c));
    Widget legend(Color c, String label, double v) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Flexible(
                  child: Text('$label (${pct(v)}%)',
                      style: const TextStyle(
                          fontSize: 11, color: Colors.black54))),
            ]),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Text(pesoShort(v),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ),
          ],
        );

    // Honest status: only "settled" when everything is paid; red when something is overdue.
    final (String statusText, Color statusColor) = target <= 0
        ? ('No bills this month', Colors.black45)
        : overdue > 0
            ? ('${pct(overdue)}% overdue', const Color(0xFFE11D48))
            : paid >= target
                ? ('Settled', const Color(0xFF059669))
                : (
                    '${pct(paid)}% collected · On track',
                    const Color(0xFF059669)
                  );

    final legends = <Widget>[
      legend(const Color(0xFF10B981), 'Paid', paid),
      legend(const Color(0xFF38BDF8), 'Awaiting verification', awaiting),
      legend(const Color(0xFFFBBF24), 'Due', due),
      legend(const Color(0xFFF43F5E), 'Overdue', overdue),
    ];

    return AppCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('PAYMENT OVERVIEW',
                        style: TextStyle(
                            fontSize: 10,
                            color: Colors.black45,
                            letterSpacing: 0.5)),
                    SizedBox(height: 4),
                    Text('Monthly Rental Collections',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('Tracking for current billing cycle',
                        style: TextStyle(color: Colors.black54, fontSize: 13)),
                  ],
                ),
              ),
              if (onFullReport != null)
                TextButton(
                  onPressed: onFullReport,
                  child: const Text('Full Report →'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                  child: Text('Total Billable Target: ${pesoShort(target)}',
                      style: const TextStyle(
                          color: Colors.black54, fontSize: 13))),
              Text(statusText,
                  style: TextStyle(
                      color: statusColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: 10,
              color: const Color(0xFFF1F1F1),
              child: Row(children: [
                seg(paid, const Color(0xFF10B981)),
                seg(awaiting, const Color(0xFF38BDF8)),
                seg(due, const Color(0xFFFBBF24)),
                seg(overdue, const Color(0xFFF43F5E)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, cons) {
            final cols = cons.maxWidth >= 560 ? 4 : 2;
            const gap = 12.0;
            final w = (cons.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: 12,
              children: [for (final l in legends) SizedBox(width: w, child: l)],
            );
          }),
        ],
      ),
    );
  }
}

/// Small icon button with a tooltip, used in table action columns.
class ActionIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  const ActionIcon(
      {super.key,
      required this.icon,
      required this.tooltip,
      required this.onPressed,
      this.color});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(icon, size: 20, color: color ?? Colors.black54),
    );
  }
}

/// Avatar + name + small second line, used as the first cell of a row.
class PersonCell extends StatelessWidget {
  final String name;
  final String sub;
  const PersonCell({super.key, required this.name, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InitialsAvatar(name),
        const SizedBox(width: 12),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(sub,
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
      ],
    );
  }
}
