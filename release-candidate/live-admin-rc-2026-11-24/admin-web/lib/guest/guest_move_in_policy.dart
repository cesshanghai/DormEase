class GuestMoveInPolicy {
  GuestMoveInPolicy._();

  static final firstDate = DateTime(2020);
  static final lastDate = DateTime(2040);

  static bool allows(DateTime date) =>
      !date.isBefore(firstDate) &&
      !date.isAfter(DateTime(2040, 1, 1, 23, 59, 59));
}
