import 'package:dormease/admin/guest_applications_page.dart';
import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

GuestApplication _application({
  required String id,
  required String name,
  required String email,
  required String status,
  String phone = '',
}) =>
    GuestApplication(
      id: id,
      fullName: name,
      email: email,
      status: status,
      conversionState: 'not_started',
      contactNumber: phone,
      address: '',
      emergencyName: '',
      emergencyRelationship: '',
      emergencyNumber: '',
    );

void main() {
  final applications = [
    _application(
      id: 'pending-1',
      name: 'Alex Rivera',
      email: 'alex@example.com',
      status: 'pending',
      phone: '09171234567',
    ),
    _application(
      id: 'approved-1',
      name: 'Jamie Santos',
      email: 'jamie@example.com',
      status: 'approved_awaiting_confirmation',
    ),
  ];

  test('search matches applicant name, email, and contact number', () {
    expect(filterGuestApplications(applications, query: 'RIVERA').single.id,
        'pending-1');
    expect(
        filterGuestApplications(applications, query: 'JAMIE@EXAMPLE').single.id,
        'approved-1');
    expect(filterGuestApplications(applications, query: '0917123').single.id,
        'pending-1');
  });

  test('status selection filters to the requested existing status', () {
    expect(
      filterGuestApplications(applications,
              status: 'approved_awaiting_confirmation')
          .map((application) => application.id),
      ['approved-1'],
    );
    expect(filterGuestApplications(applications, status: 'unknown'), isEmpty);
    expect(filterGuestApplications(applications), hasLength(2));
  });
}
