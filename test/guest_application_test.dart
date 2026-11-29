import 'package:dormease/admin/guest_application_pdf.dart';
import 'package:dormease/core/models.dart';
import 'package:dormease/core/input_validation.dart';
import 'package:dormease/guest/guest_application_validation.dart';
import 'package:dormease/guest/guest_move_in_policy.dart';
import 'package:dormease/guest/guest_submission_id.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Guest application validation', () {
    test('validates separate applicant names and optional middle name', () {
      expect(GuestApplicationValidation.requiredName('', 'first name'), isNotNull);
      expect(GuestApplicationValidation.requiredName('  Alex  ', 'first name'), isNull);
      expect(GuestApplicationValidation.optionalName(''), isNull);
      expect(GuestApplicationValidation.optionalName('Jordan'), isNull);
      expect(GuestApplicationValidation.optionalName(List.filled(61, 'x').join()),
          isNotNull);
    });

    test('requires a supported gender and non-future date of birth', () {
      expect(GuestApplicationValidation.gender(null), isNotNull);
      expect(GuestApplicationValidation.gender('unknown'), isNotNull);
      expect(GuestApplicationValidation.gender('prefer_not_to_say'), isNull);
      expect(
        GuestApplicationValidation.dateOfBirth(DateTime(2000, 1, 1), today: DateTime(2026, 1, 1)),
        isNull,
      );
      expect(
        GuestApplicationValidation.dateOfBirth(DateTime(2026, 1, 2), today: DateTime(2026, 1, 1)),
        isNotNull,
      );
      expect(GuestApplicationValidation.dateOfBirth(null), isNotNull);
    });

    test('requires each cascading permanent address selection', () {
      expect(GuestApplicationValidation.requiredAddressPart(null, 'province'), isNotNull);
      expect(GuestApplicationValidation.requiredAddressPart(' ', 'city'), isNotNull);
      expect(GuestApplicationValidation.requiredAddressPart('Pangasinan', 'province'), isNull);
    });

    test('requires one complete emergency contact', () {
      expect(GuestApplicationValidation.emergencyName(''), isNotNull);
      expect(GuestApplicationValidation.emergencyRelationship(null), isNotNull);
      expect(GuestApplicationValidation.emergencyRelationship('Guardian'), isNull);
      expect(GuestApplicationValidation.requiredContactNumber('09171234567'), isNull);
    });

    test('requires a name and email', () {
      expect(GuestApplicationValidation.fullName('  '), isNotNull);
      expect(GuestApplicationValidation.email(''), isNotNull);
      expect(GuestApplicationValidation.email('not-an-email'), isNotNull);
    });

    test('accepts valid required values and optional blank contact details',
        () {
      expect(GuestApplicationValidation.fullName(' Alex Resident '), isNull);
      expect(GuestApplicationValidation.email('alex@example.com'), isNull);
      expect(GuestApplicationValidation.contactNumber(''), isNull);
      expect(GuestApplicationValidation.optionalText('', 'Address'), isNull);
    });

    test('rejects invalid phone values and overlong optional text', () {
      expect(GuestApplicationValidation.contactNumber('abc'), isNotNull);
      expect(
        GuestApplicationValidation.optionalText(
            List.filled(501, 'x').join(), 'Address'),
        isNotNull,
      );
    });

    test('requires valid PH mobile for guest follow-up and normalizes formats',
        () {
      expect(GuestApplicationValidation.requiredContactNumber(''), isNotNull);
      expect(GuestApplicationValidation.requiredContactNumber('0912345678'),
          isNotNull);
      expect(GuestApplicationValidation.requiredContactNumber('02420948092'),
          isNotNull);
      expect(GuestApplicationValidation.requiredContactNumber('0917 123 4567'),
          isNull);
      expect(InputValidation.normalizePhilippineMobile('0917 123 4567'),
          '+639171234567');
      expect(InputValidation.normalizePhilippineMobile('+639171234567'),
          '+639171234567');
    });

    test('rejects malformed email and incomplete emergency contact group', () {
      for (final email in [
        '.person@example.test',
        'x..y@example.test',
        'x@domain',
        'a@b..test'
      ]) {
        expect(GuestApplicationValidation.email(email), isNotNull,
            reason: email);
      }
      expect(
          GuestApplicationValidation.emergencyContact(
            name: 'Guardian',
            relationship: '',
            number: '09171234567',
          ),
          isNotNull);
      expect(
          GuestApplicationValidation.emergencyContact(
            name: '',
            relationship: '',
            number: '',
          ),
          isNull);
    });

    test('guest move-in picker follows Tenant date boundaries', () {
      expect(GuestMoveInPolicy.allows(DateTime(2020)), isTrue);
      expect(GuestMoveInPolicy.allows(DateTime(2030, 6, 1)), isTrue);
      expect(GuestMoveInPolicy.allows(DateTime(2019, 12, 31)), isFalse);
      expect(GuestMoveInPolicy.allows(DateTime(2040, 1, 1)), isTrue);
      expect(GuestMoveInPolicy.allows(DateTime(2040, 1, 2)), isFalse);
    });
  });

  group('Guest submission retry key', () {
    test('reuses an opaque key until confirmed, then creates a new key', () async {
      String? stored;
      GuestSubmissionIdSession createSession() => GuestSubmissionIdSession(
            read: () async => stored,
            write: (value) async => stored = value,
            clear: () async => stored = null,
          );

      final first = createSession();
      final id = await first.ready();
      expect(id, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(await first.ready(), id);
      await first.complete();
      expect(stored, isNull);
      expect(await createSession().ready(), isNot(id));
    });
  });

  test('builds a printable application PDF with application status', () async {
    final application = GuestApplication(
      id: 'application-test',
      fullName: 'Alex Resident',
      email: 'alex@example.com',
      status: 'pending',
      conversionState: 'not_started',
      contactNumber: '09123456789',
      address: 'Sample address',
      emergencyName: '',
      emergencyRelationship: '',
      emergencyNumber: '',
      submittedAt: DateTime(2026, 1, 15),
    );
    expect(guestApplicationStatusLabel(application), 'Pending Admin review');
    final bytes = await buildGuestApplicationPdf(application);

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
