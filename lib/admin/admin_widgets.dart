import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// Branded banner at the top of every admin page.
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
    return LayoutBuilder(builder: (context, outerConstraints) {
      final compact = outerConstraints.maxWidth < 600;
      return Container(
        padding: EdgeInsets.all(compact ? DmSpace.lg : DmSpace.xxl),
        margin: EdgeInsets.only(bottom: compact ? DmSpace.lg : DmSpace.xl),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DmRadius.card),
          gradient: const LinearGradient(
            colors: [kMaroonDark, kBrandRedLight],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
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
                        color: Color(
                            eyebrowIcon != null ? 0xB3FFFFFF : 0x99FFFFFF),
                        fontSize: eyebrowIcon != null ? 10 : 12,
                        letterSpacing: 0.8)),
              ]),
              const SizedBox(height: 8),
              Text(title,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontSize: compact ? 22 : 26,
                        fontWeight: FontWeight.w700,
                      )),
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
    });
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
          color: kMaroon,
          borderRadius: BorderRadius.circular(DmRadius.control),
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
  final bool alignLastColumnRight;
  const DataCard(
      {super.key,
      required this.columns,
      required this.rows,
      this.empty = 'Nothing here yet.',
      this.toolbar,
      this.footer,
      this.alignLastColumnRight = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(DmRadius.card),
        border: Border.all(color: kBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DmRadius.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (toolbar != null)
              Container(
                padding: const EdgeInsets.all(DmSpace.lg),
                decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: kBorder))),
                child: toolbar,
              ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                    vertical: DmSpace.xxl, horizontal: DmSpace.xl),
                child: Column(
                  children: [
                    const Icon(Icons.inbox_outlined,
                        size: 28, color: kTextSecondary),
                    const SizedBox(height: DmSpace.sm),
                    Text(empty,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 13)),
                  ],
                ),
              )
            else
              LayoutBuilder(
                builder: (context, cons) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: cons.maxWidth),
                    child: DataTable(
                      headingRowHeight: 46,
                      headingRowColor:
                          WidgetStateProperty.all(const Color(0xFFF9FAFB)),
                      dataRowMinHeight: 62,
                      dataRowMaxHeight: 80,
                      horizontalMargin: 20,
                      columnSpacing: 28,
                      dividerThickness: 1,
                      border: const TableBorder(
                          horizontalInside:
                              BorderSide(color: Color(0xFFF1F1F1))),
                      columns: [
                        for (var i = 0; i < columns.length; i++)
                          DataColumn(
                            label: alignLastColumnRight &&
                                    i == columns.length - 1
                                ? Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Text(
                                        columns[i].toUpperCase(),
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: kTextSecondary,
                                            letterSpacing: 0.7,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  )
                                : Text(
                                    columns[i].toUpperCase(),
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: kTextSecondary,
                                        letterSpacing: 0.7,
                                        fontWeight: FontWeight.w600),
                                  ),
                          ),
                      ],
                      rows: rows,
                      dataRowColor: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.hovered)) {
                          return const Color(0xFFFCF7F9);
                        }
                        return null;
                      }),
                    ),
                  ),
                ),
              ),
            if (footer != null)
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: DmSpace.lg, vertical: DmSpace.md),
                decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFF1F1F1)))),
                child: Text(footer!,
                    style:
                        const TextStyle(fontSize: 12, color: kTextSecondary)),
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
  final Color iconColor;
  final Color iconBackgroundColor;
  const SummaryCard(
      {super.key,
      required this.value,
      required this.label,
      required this.note,
      this.icon,
      this.iconColor = kMaroon,
      this.iconBackgroundColor = const Color(0xFFFFF1F2)});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(DmSpace.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontSize: 24, fontWeight: FontWeight.w700)),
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
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  color: iconBackgroundColor,
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 18, color: iconColor),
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
  final TextEditingController? controller;
  const SearchBox(
      {super.key,
      required this.hint,
      required this.onChanged,
      this.maxWidth = 360,
      this.controller});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, minWidth: 200),
      child: TextField(
        controller: controller,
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
  final List<Bill> allBills; // all bills for multi-month trend
  final DateTime? period;
  final VoidCallback? onPreviousPeriod;
  final VoidCallback? onNextPeriod;
  final VoidCallback? onFullReport;
  const CollectionsCard({
    super.key,
    required this.bills,
    this.allBills = const [],
    this.period,
    this.onPreviousPeriod,
    this.onNextPeriod,
    this.onFullReport,
  });

  @override
  Widget build(BuildContext context) {
    final payableBills = bills.where((bill) => !bill.isCancelled).toList();
    final target = payableBills.fold(0.0, (t, b) => t + b.amount + b.lateFee);
    final paid = payableBills.fold(0.0, (t, b) => t + b.amountPaid);
    double outstandingFor(bool Function(Bill) include) => payableBills
        .where(include)
        .fold(0.0, (total, bill) => total + bill.outstandingBalance);
    final awaiting = outstandingFor((b) => b.state == BillState.awaiting);
    final upcoming = outstandingFor((b) => b.state == BillState.upcoming);
    final due = outstandingFor((b) =>
        b.state == BillState.due ||
        b.state == BillState.gracePeriod ||
        b.state == BillState.partiallyPaid);
    final overdue = outstandingFor((b) =>
        b.state == BillState.overdue ||
        b.state == BillState.overduePartiallyPaid);
    final needsReviewBills =
        payableBills.where((b) => b.state == BillState.needsReview).toList();
    final needsReview = needsReviewBills.fold<double>(
        0, (total, bill) => total + bill.outstandingBalance);

    int pct(double v) => target <= 0 ? 0 : (v / target * 100).round();

    Widget legend(Color c, String label, double v) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$label (${pct(v)}%)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: kTextSecondary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    pesoShort(v),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: kTextPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

    // Honest status: only "settled" when everything is paid; red when something is overdue.
    final selectedPeriod = period ?? DateTime.now();
    final periodLabel = DateFormat('MMMM yyyy').format(selectedPeriod);
    final (String statusText, Color statusColor) = target <= 0
        ? ('No bills for $periodLabel', Colors.black45)
        : needsReviewBills.isNotEmpty
            ? ('Billing records need review', const Color(0xFF4B5563))
            : overdue > 0
                ? ('${pct(overdue)}% overdue', const Color(0xFFE11D48))
                : paid >= target
                    ? ('Settled', const Color(0xFF059669))
                    : (
                        '${pct(paid)}% collected · On track',
                        const Color(0xFF059669)
                      );

    final segments = <(double, Color)>[
      (paid, const Color(0xFF10B981)),
      (awaiting, const Color(0xFF38BDF8)),
      (upcoming, const Color(0xFF8B5CF6)),
      (due, const Color(0xFFFBBF24)),
      (overdue, const Color(0xFFF43F5E)),
      (needsReview, const Color(0xFF6B7280)),
    ];

    final legends = <Widget>[
      legend(const Color(0xFF10B981), 'Paid', paid),
      legend(const Color(0xFF38BDF8), 'Awaiting verification', awaiting),
      legend(const Color(0xFF8B5CF6), 'Upcoming', upcoming),
      legend(const Color(0xFFFBBF24), 'Due', due),
      legend(const Color(0xFFF43F5E), 'Overdue', overdue),
      legend(const Color(0xFF6B7280), 'Needs review', needsReview),
    ];

    final sourceForTrend =
        (allBills.isNotEmpty ? allBills : bills).where((b) => !b.isCancelled);
    final trendPoints = List.generate(3, (i) {
      final monthDate =
          DateTime(selectedPeriod.year, selectedPeriod.month - (2 - i), 1);
      final monthBills = sourceForTrend.where((b) =>
          b.dueDate.year == monthDate.year &&
          b.dueDate.month == monthDate.month);
      final billed =
          monthBills.fold<double>(0, (s, b) => s + b.amount + b.lateFee);
      final collected = monthBills.fold<double>(0, (s, b) => s + b.amountPaid);
      return _TrendPoint(
        label: DateFormat('MMM').format(monthDate),
        billed: billed,
        collected: collected,
      );
    });

    Widget statusBadge() => Container(
          padding: const EdgeInsets.symmetric(
              horizontal: DmSpace.sm, vertical: DmSpace.xs),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(DmRadius.pill),
          ),
          child: Text(
            statusText,
            style: TextStyle(
              color: statusColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        );

    Widget thisMonthSection() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'BILLING PERIOD',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                      color: kTextSecondary,
                    ),
                  ),
                ),
                if (onPreviousPeriod != null || onNextPeriod != null) ...[
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: onPreviousPeriod,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    periodLabel,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: kTextPrimary),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: onNextPeriod,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, cons) {
              final stackDonut = cons.maxWidth < 430;
              final donut = SizedBox(
                width: 128,
                height: 128,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(128, 128),
                      painter: _CollectionsDonutPainter(
                        segments: segments,
                        total: target,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${pct(paid)}%',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: kTextPrimary,
                          ),
                        ),
                        const Text(
                          'Collected',
                          style: TextStyle(
                            fontSize: 11,
                            color: kTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );

              final legendGrid = LayoutBuilder(
                builder: (context, gridCons) {
                  final cols = gridCons.maxWidth >= 260 ? 2 : 1;
                  const gap = 14.0;
                  final w = (gridCons.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 14,
                    children: [
                      for (final l in legends) SizedBox(width: w, child: l),
                    ],
                  );
                },
              );

              if (stackDonut) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(child: donut),
                    const SizedBox(height: 18),
                    legendGrid,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  donut,
                  const SizedBox(width: 24),
                  Expanded(child: legendGrid),
                ],
              );
            }),
          ],
        );

    Widget trendSection() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'COLLECTION TREND',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                    color: kTextSecondary,
                  ),
                ),
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TrendLegendItem(
                      color: Color(0xFFCBD5E1),
                      label: 'Billed',
                    ),
                    SizedBox(width: 12),
                    _TrendLegendItem(
                      color: kMaroon,
                      label: 'Collected',
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 148,
              width: double.infinity,
              child: CustomPaint(
                painter: _CollectionTrendPainter(points: trendPoints),
              ),
            ),
          ],
        );

    return AppCard(
      padding: const EdgeInsets.all(DmSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(builder: (context, constraints) {
            final heading = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PAYMENT OVERVIEW',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: kTextSecondary,
                          letterSpacing: 1,
                        )),
                const SizedBox(height: 4),
                Text('Monthly rental collections',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text('Tracking bills for $periodLabel',
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 13)),
                const SizedBox(height: 6),
                Text('Total billable target: ${pesoShort(target)}',
                    style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500)),
              ],
            );
            final rightCol = Column(
              crossAxisAlignment: constraints.maxWidth < 560
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                if (onFullReport != null)
                  TextButton.icon(
                    onPressed: onFullReport,
                    icon: const Icon(Icons.arrow_forward, size: 15),
                    label: const Text('Full report'),
                  ),
                const SizedBox(height: 4),
                statusBadge(),
              ],
            );
            if (constraints.maxWidth < 560) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [heading, const SizedBox(height: 10), rightCol],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: heading),
                const SizedBox(width: 12),
                rightCol,
              ],
            );
          }),
          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFF1F1F1)),
          const SizedBox(height: 18),
          LayoutBuilder(builder: (context, cons) {
            if (cons.maxWidth < 820) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  thisMonthSection(),
                  const SizedBox(height: 24),
                  const Divider(height: 1, color: Color(0xFFF1F1F1)),
                  const SizedBox(height: 18),
                  trendSection(),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: thisMonthSection()),
                const SizedBox(width: 28),
                Expanded(flex: 5, child: trendSection()),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _CollectionsDonutPainter extends CustomPainter {
  final List<(double, Color)> segments;
  final double total;
  const _CollectionsDonutPainter({required this.segments, required this.total});

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 14.0;
    final rect = Offset.zero & size;
    final drawRect = rect.deflate(strokeWidth / 2);

    final trackPaint = Paint()
      ..color = const Color(0xFFF1F5F9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(drawRect, 0, math.pi * 2, false, trackPaint);

    if (total <= 0) return;

    var startAngle = -math.pi / 2;
    for (final (value, color) in segments) {
      if (value <= 0) continue;
      final sweep = (value / total).clamp(0.0, 1.0) * math.pi * 2;
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(drawRect, startAngle, sweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _CollectionsDonutPainter oldDelegate) =>
      oldDelegate.total != total || oldDelegate.segments != segments;
}

class _TrendPoint {
  final String label;
  final double billed;
  final double collected;
  const _TrendPoint({
    required this.label,
    required this.billed,
    required this.collected,
  });
}

class _TrendLegendItem extends StatelessWidget {
  final Color color;
  final String label;
  const _TrendLegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 2.5,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: kTextSecondary),
        ),
      ],
    );
  }
}

class _CollectionTrendPainter extends CustomPainter {
  final List<_TrendPoint> points;
  const _CollectionTrendPainter({required this.points});

  String _fmtAxis(double v) {
    if (v <= 0) return '0';
    if (v >= 1000) {
      final k = v / 1000;
      return k % 1 == 0 ? '${k.toInt()}k' : '${k.toStringAsFixed(1)}k';
    }
    return v.round().toString();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const leftPad = 42.0;
    const rightPad = 14.0;
    const topPad = 10.0;
    const bottomPad = 24.0;

    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);

    var maxVal = 0.0;
    for (final p in points) {
      maxVal = math.max(maxVal, math.max(p.billed, p.collected));
    }
    if (maxVal <= 0) {
      maxVal = 4000;
    } else {
      // Round up cleanly so top gridline gives breathing room.
      final step = maxVal <= 2000 ? 500.0 : 1000.0;
      maxVal = (maxVal / step).ceil() * step;
    }

    final gridPaint = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..strokeWidth = 1;

    const gridSteps = 4;
    for (var i = 0; i <= gridSteps; i++) {
      final ratio = i / gridSteps;
      final y = topPad + chartH - ratio * chartH;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + chartW, y),
        gridPaint,
      );

      final val = maxVal * ratio;
      final tp = TextPainter(
        text: TextSpan(
          text: _fmtAxis(val),
          style: const TextStyle(fontSize: 10, color: kTextSecondary),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 8, y - tp.height / 2));
    }

    Offset pointOffset(int index, double value) {
      final x = points.length == 1
          ? leftPad + chartW / 2
          : leftPad + (index / (points.length - 1)) * chartW;
      final y = topPad + chartH - (value / maxVal).clamp(0.0, 1.0) * chartH;
      return Offset(x, y);
    }

    for (var i = 0; i < points.length; i++) {
      final x = pointOffset(i, 0).dx;
      final tp = TextPainter(
        text: TextSpan(
          text: points[i].label,
          style: const TextStyle(fontSize: 11, color: kTextSecondary),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, topPad + chartH + 6));
    }

    void drawSeries(
      List<Offset> coords,
      Color color, {
      double strokeWidth = 2.0,
      bool drawDots = false,
    }) {
      if (coords.isEmpty) return;
      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final path = Path()..moveTo(coords.first.dx, coords.first.dy);
      for (var i = 1; i < coords.length; i++) {
        path.lineTo(coords[i].dx, coords[i].dy);
      }
      canvas.drawPath(path, linePaint);

      if (drawDots) {
        final dotPaint = Paint()..color = color;
        for (final pt in coords) {
          canvas.drawCircle(pt, 3.5, dotPaint);
        }
      }
    }

    final billedCoords = [
      for (var i = 0; i < points.length; i++) pointOffset(i, points[i].billed),
    ];
    final collectedCoords = [
      for (var i = 0; i < points.length; i++)
        pointOffset(i, points[i].collected),
    ];

    drawSeries(billedCoords, const Color(0xFFCBD5E1), strokeWidth: 1.8);
    drawSeries(collectedCoords, kMaroon, strokeWidth: 2.5, drawDots: true);
  }

  @override
  bool shouldRepaint(covariant _CollectionTrendPainter oldDelegate) =>
      oldDelegate.points != points;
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
