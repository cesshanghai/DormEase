/// Resolves the month a bill belongs to, preferring its explicit cycle data.
/// Older calendar bills may have a due date different from the selected
/// billing month, so their legacy `month` field takes precedence over dueDate.
DateTime billingPeriodMonth({
  String? periodStart,
  String? legacyMonth,
  required DateTime dueDate,
}) {
  final start = DateTime.tryParse(periodStart ?? '');
  if (start != null) return DateTime(start.year, start.month);

  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(legacyMonth ?? '');
  if (match != null) {
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    if (year != null && month != null && month >= 1 && month <= 12) {
      return DateTime(year, month);
    }
  }

  return DateTime(dueDate.year, dueDate.month);
}
