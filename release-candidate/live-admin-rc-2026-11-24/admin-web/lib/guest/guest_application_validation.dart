import '../core/input_validation.dart';

class GuestApplicationValidation {
  static String? fullName(String value) {
    final name = value.trim();
    if (name.length < 2) return 'Enter your full name.';
    if (name.length > 120) return 'Full name must be 120 characters or fewer.';
    return null;
  }

  static String? email(String value) {
    final email = value.trim();
    if (email.isEmpty) return 'Enter your email address.';
    return InputValidation.emailError(email);
  }

  static String? contactNumber(String value) {
    return InputValidation.contactError(value);
  }

  static String? requiredContactNumber(String value) =>
      InputValidation.contactError(value, required: true);

  static String? emergencyContact({
    required String name,
    required String relationship,
    required String number,
  }) {
    if (name.trim().isEmpty &&
        relationship.trim().isEmpty &&
        number.trim().isEmpty) {
      return null;
    }
    if (name.trim().isEmpty) return 'Enter the emergency contact name.';
    if (relationship.trim().isEmpty) {
      return 'Choose the emergency contact relationship.';
    }
    return InputValidation.contactError(number, required: true);
  }

  static String? optionalText(String value, String label, {int max = 500}) {
    if (value.trim().length > max) {
      return '$label must be $max characters or fewer.';
    }
    return null;
  }
}
