import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('legacy Firestore value parsing', () {
    test('optional strings ignore malformed legacy value types', () {
      expect(firestoreString(null), '');
      expect(firestoreString(42), '');
      expect(firestoreString(42, fallback: 'unknown'), 'unknown');
      expect(firestoreOptionalString('Room 2'), 'Room 2');
      expect(firestoreOptionalString(2), isNull);
    });

    test('missing and unknown room statuses fail closed', () {
      expect(firestoreRoomStatus('available'), 'available');
      expect(firestoreRoomStatus('maintenance'), 'maintenance');
      expect(firestoreRoomStatus(null), 'unknown');
      expect(firestoreRoomStatus('unexpected'), 'unknown');
      expect(firestoreRoomStatus(3), 'unknown');
    });

    test('invalid legacy room capacities do not become one-bed rooms', () {
      expect(firestoreRoomCapacity(3), 3);
      expect(firestoreRoomCapacity('4'), 4);
      expect(firestoreRoomCapacity(null), 0);
      expect(firestoreRoomCapacity('invalid'), 0);
      expect(firestoreRoomCapacity(3.5), 0);
    });

    test('missing and unknown staff statuses are not treated as active', () {
      expect(firestoreStaffStatus('active'), 'active');
      expect(firestoreStaffStatus('inactive'), 'inactive');
      expect(firestoreStaffStatus(null), 'unknown');
      expect(firestoreStaffStatus('enabled'), 'unknown');
    });

    test('missing and unsupported tenant statuses are not treated as active',
        () {
      expect(firestoreTenantStatus('active'), 'active');
      expect(firestoreTenantStatus('pending'), 'pending');
      expect(firestoreTenantStatus('temporary_away'), 'temporary_away');
      expect(firestoreTenantStatus('inactive'), 'inactive');
      expect(firestoreTenantStatus('moved_out'), 'moved_out');
      expect(firestoreTenantStatus(null), 'unknown');
      expect(firestoreTenantStatus(1), 'unknown');
      expect(firestoreTenantStatus('checked_in'), 'unknown');
    });

    test('missing and unsupported guest statuses cannot appear pending', () {
      expect(firestoreGuestApplicationStatus('pending'), 'pending');
      expect(firestoreGuestApplicationStatus('move_in_confirmed'),
          'move_in_confirmed');
      expect(firestoreGuestApplicationStatus('converted'), 'converted');
      expect(firestoreGuestApplicationStatus(null), 'unknown');
      expect(firestoreGuestApplicationStatus('approved'), 'unknown');
    });

    test('missing and unsupported maintenance statuses fail closed', () {
      expect(firestoreMaintenanceStatus('pending'), 'pending');
      expect(firestoreMaintenanceStatus('correction_requested'),
          'correction_requested');
      expect(firestoreMaintenanceStatus('resolved'), 'resolved');
      expect(firestoreMaintenanceStatus(null), 'unknown');
      expect(firestoreMaintenanceStatus('closed'), 'unknown');
    });

    test('bill status parser preserves valid payment lifecycle states', () {
      expect(firestoreBillStatus('pending'), 'pending');
      expect(firestoreBillStatus('partially_paid'), 'partially_paid');
      expect(firestoreBillStatus('paid'), 'paid');
      expect(firestoreBillStatus(null, missing: true), 'pending');
      expect(firestoreBillStatus(null), 'unknown');
      expect(firestoreBillStatus('resolved'), 'unknown');
    });

    test('missing and unsupported account roles fail closed', () {
      expect(firestoreRole('admin'), 'admin');
      expect(firestoreRole('tenant'), 'tenant');
      expect(firestoreRole('staff'), 'staff');
      expect(firestoreRole(null), 'unknown');
      expect(firestoreRole(1), 'unknown');
      expect(firestoreRole('owner'), 'unknown');
    });

    test('numeric fields accept numbers and numeric strings safely', () {
      expect(firestoreNumber(12), 12);
      expect(firestoreNumber(' 12.50 '), 12.5);
      expect(firestoreNumber('not-a-number'), 0);
      expect(firestoreNumber(double.infinity), 0);
      expect(firestoreOptionalNumber('12.50'), 12.5);
      expect(firestoreOptionalNumber('unknown'), isNull);
    });

    test('legacy payment allocations stored as numeric strings are preserved',
        () {
      expect(
        firestorePaidAmount(
          ' 1250.50 ',
          billTotal: 5000,
          status: 'partially_paid',
        ),
        1250.5,
      );
      expect(
        firestorePaidAmount(
          '50',
          billTotal: 100,
          status: 'partially_paid',
        ),
        50,
      );
      expect(
        firestorePaidAmount(null, billTotal: '5000', status: 'paid'),
        5000,
      );
      expect(
        firestorePaidAmount('invalid', billTotal: 5000, status: 'pending'),
        0,
      );
    });

    test('proof retry is idempotent only for the same submitted proof', () {
      final existing = <String, dynamic>{
        'hasProof': true,
        'proofUrl':
            'https://res.cloudinary.com/dormease/image/upload/proof.jpg',
        'proofAmount': 750.0,
      };
      expect(
        matchesPendingPaymentProof(
          existing,
          imageUrl: existing['proofUrl'] as String,
          amount: 750,
        ),
        isTrue,
      );
      expect(
        matchesPendingPaymentProof(
          existing,
          imageUrl: existing['proofUrl'] as String,
          amount: 700,
        ),
        isFalse,
      );
      expect(
        matchesPendingPaymentProof(
          existing,
          imageUrl:
              'https://res.cloudinary.com/dormease/image/upload/other.jpg',
          amount: 750,
        ),
        isFalse,
      );
    });

    test('integer fields accept legacy integer strings and fall back safely',
        () {
      expect(firestoreInteger(3.9), 3);
      expect(firestoreInteger('4'), 4);
      expect(firestoreInteger('unknown', fallback: 1), 1);
      expect(firestoreOptionalInteger('5'), 5);
      expect(firestoreOptionalInteger('5.5'), isNull);
    });
  });
}
