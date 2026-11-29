import '../core/input_validation.dart';

class GuestApplicationValidation {
  static String? requiredName(String value, String label) {
    final name = value.trim();
    if (name.isEmpty) return 'Enter your $label.';
    if (name.length > 60) return '$label must be 60 characters or fewer.';
    return null;
  }

  static String? optionalName(String value) => value.trim().length > 60
      ? 'Middle name must be 60 characters or fewer.'
      : null;

  static String? gender(String? value) =>
      const {'female', 'male', 'prefer_not_to_say'}.contains(value)
          ? null
          : 'Select your gender.';

  static String? dateOfBirth(DateTime? value, {DateTime? today}) {
    if (value == null) return 'Select your date of birth.';
    final now = today ?? DateTime.now();
    if (DateTime(value.year, value.month, value.day)
        .isAfter(DateTime(now.year, now.month, now.day))) {
      return 'Date of birth cannot be in the future.';
    }
    return null;
  }

  static String? requiredAddressPart(String? value, String label) =>
      value == null || value.trim().isEmpty ? 'Select a $label.' : null;

  static String? emergencyName(String value) {
    if (value.trim().isEmpty) return 'Enter the emergency contact name.';
    return optionalText(value, 'Emergency contact name', max: 120);
  }

  static String? emergencyRelationship(String? value) =>
      value == null || value.trim().isEmpty
          ? 'Choose the emergency contact relationship.'
          : null;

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
