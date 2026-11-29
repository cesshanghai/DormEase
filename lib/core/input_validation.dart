/// Input formats shared by tenant, guest, and Staff forms.
class InputValidation {
  InputValidation._();

  /// Parses a positive PHP amount with at most two decimal places. Validating
  /// the decimal text avoids rejecting ordinary values due to binary floating
  /// point artifacts (for example, 1.15 * 100).
  static double? positiveMoneyAmount(String value) {
    final input = value.trim();
    if (!RegExp(r'^(?:\d+(?:\.\d{1,2})?|\.\d{1,2})$').hasMatch(input)) {
      return null;
    }
    final amount = double.tryParse(input);
    return amount != null && amount.isFinite && amount > 0 ? amount : null;
  }

  static String? emailError(String value) {
    final email = value.trim();
    final parts = email.split('@');
    final local = parts.isNotEmpty ? parts.first : '';
    final domain = parts.length == 2 ? parts.last : '';
    if (email.length > 254 ||
        parts.length != 2 ||
        local.isEmpty ||
        domain.isEmpty ||
        local.startsWith('.') ||
        local.endsWith('.') ||
        local.contains('..') ||
        domain.contains('..') ||
        !RegExp(r"^[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?(?:\.[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?)+$",
                caseSensitive: false)
            .hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  /// Accepts common PH mobile forms and returns canonical +639XXXXXXXXX.
  static String? normalizePhilippineMobile(String value) {
    final input = value.trim();
    if (input.isEmpty || !RegExp(r'^\+?[0-9\s()-]+$').hasMatch(input)) {
      return null;
    }
    final compact = input.replaceAll(RegExp(r'[\s()-]'), '');
    if (RegExp(r'^09\d{9}$').hasMatch(compact)) {
      return '+63${compact.substring(1)}';
    }
    if (RegExp(r'^9\d{9}$').hasMatch(compact)) return '+63$compact';
    if (RegExp(r'^639\d{9}$').hasMatch(compact)) return '+$compact';
    if (RegExp(r'^\+639\d{9}$').hasMatch(compact)) return compact;
    return null;
  }

  static String? contactError(String value, {bool required = false}) {
    if (value.trim().isEmpty) {
      return required ? 'Enter a valid Philippine mobile number.' : null;
    }
    return normalizePhilippineMobile(value) == null
        ? 'Enter a valid Philippine mobile number (09XXXXXXXXX).'
        : null;
  }
}
