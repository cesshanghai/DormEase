class GuestMoveInPolicy {
  GuestMoveInPolicy._();

  static DateTime get manilaToday {
    final manilaNow = DateTime.now().toUtc().add(const Duration(hours: 8));
    return DateTime(manilaNow.year, manilaNow.month, manilaNow.day);
  }

  static DateTime get latestScheduledMoveInDate =>
      manilaToday.add(const Duration(days: 7));

  static String dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static final firstDate = DateTime(2020);
  static final lastDate = DateTime(2040);

  static bool allows(DateTime date) =>
      !date.isBefore(firstDate) &&
      !date.isAfter(DateTime(2040, 1, 1, 23, 59, 59));
}
