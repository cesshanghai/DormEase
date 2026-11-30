import 'package:dormease/core/models.dart';
import 'package:dormease/tenant/ask_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const user = AppUser(
    uid: 'tenant-1',
    username: 'tenant@example.com',
    fullName: 'QA Tenant',
    role: 'tenant',
    mustChangePassword: false,
  );
  const tenant = Tenant(
    id: 'tenant-1',
    fullName: 'QA Tenant',
    username: 'tenant@example.com',
    status: 'active',
    roomId: 'room-5',
    roomNumber: '5',
    bedNumber: 'B',
  );
  const room = Room(
    id: 'room-5',
    roomNumber: '5',
    status: 'available',
    capacity: 6,
    monthlyRate: 1500,
    description: 'Ladies Residence',
  );

  Bill bill({
    String id = 'bill-1',
    String status = 'pending',
    double rentPaid = 0,
    double lateFee = 0,
    double lateFeePaid = 0,
    DateTime? dueDate,
    DateTime? paymentDate,
    String month = 'December 2026',
  }) => Bill(
        id: id,
        tenantId: user.uid,
        tenantName: user.fullName,
        roomNumber: '5',
        month: month,
        status: status,
        amount: 1500,
        lateFee: lateFee,
        rentPaid: rentPaid,
        lateFeePaid: lateFeePaid,
        dueDate: dueDate ?? DateTime(2027, 1, 1),
        hasProof: false,
        paymentDate: paymentDate,
      );

  test('answers identity and assigned room from the authenticated profile', () {
    expect(
      AskAiService.answer('WHAT IS MY NAME?', user: user, tenant: tenant, bills: const []),
      contains('QA Tenant'),
    );
    final roomAnswer = AskAiService.answer(
      'What room and bed am I assigned to?',
      user: user,
      tenant: tenant,
      room: room,
      bills: const [],
    );
    expect(roomAnswer, contains('Room 5'));
    expect(roomAnswer, contains('Bed B'));
    expect(roomAnswer, contains('₱1,500.00'));
    expect(roomAnswer, contains('capacity: 6'));

    expect(
      AskAiService.answer('What is my tenant status?',
          user: user, tenant: tenant, bills: const []),
      contains('active'),
    );
  });

  test('answers multiple questions in one message', () {
    final answer = AskAiService.answer(
      'What is my name and what room am I assigned to?',
      user: user,
      tenant: tenant,
      room: room,
      bills: const [],
    );
    expect(answer, contains('QA Tenant'));
    expect(answer, contains('Room 5'));
  });

  test('understands Filipino available-bill wording and reads current bill data', () {
    final answer = AskAiService.answer(
      'Meron na ba akong avail na bill?',
      user: user,
      tenant: tenant,
      bills: [bill()],
    );
    expect(answer, contains('May 1'));
    expect(answer, contains('December 2026'));
    expect(answer, contains('₱1,500.00'));
  });

  test('answers due date, rent, outstanding amount, and late fee from bills', () {
    final current = bill(
      lateFee: 100,
      dueDate: DateTime(2027, 1, 2),
    );
    expect(
      AskAiService.answer('Kelan due ng rent?', user: user, bills: [current]),
      contains('Jan 02, 2027'),
    );
    expect(
      AskAiService.answer('How much is my rent per month?',
          user: user, tenant: tenant, room: room, bills: [current]),
      contains('₱1,500.00'),
    );
    expect(
      AskAiService.answer('Magkano balance ko?', user: user, bills: [current]),
      contains('₱1,600.00'),
    );
    expect(
      AskAiService.answer('May late fee ba ako?', user: user, bills: [current]),
      contains('₱100.00'),
    );
  });

  test('assesses payer history transparently from paid bill dates', () {
    final paidOnTime = bill(
      status: 'paid',
      rentPaid: 1500,
      dueDate: DateTime(2026, 12, 1),
      paymentDate: DateTime(2026, 11, 30),
    );
    final answer = AskAiService.answer(
      'Good payer ba ako?',
      user: user,
      bills: [paidOnTime],
    );
    expect(answer, contains('1 fully paid bill record'));
    expect(answer, contains('on time'));
    expect(answer, contains('Criteria:'));
  });

  test('explains payment history and does not guess when billing is unavailable', () {
    final guidance = AskAiService.answer(
      'Where can I see my payment history?',
      user: user,
      bills: const [],
    );
    expect(guidance, contains('History > Payments'));

    final unavailable = AskAiService.answer(
      'How much do I owe?',
      user: user,
      bills: const [],
      billingDataUnavailable: true,
    );
    expect(unavailable, contains('billing information is unavailable'));
    expect(unavailable, isNot(contains('no confirmed outstanding')));
  });

  test('answers own maintenance status and latest tenant announcement', () {
    final maintenance = Maintenance.fromData('abcde123', {
      'tenantId': user.uid,
      'tenantName': user.fullName,
      'roomNumber': '5',
      'category': 'Plumbing',
      'description': 'Leaking sink',
      'status': 'in_progress',
      'createdAt': DateTime(2026, 11, 28),
      'adminFeedback': 'A technician is assigned.',
    });
    final announcement = Announcement(
      id: 'notice-1',
      title: 'Water interruption',
      message: 'Water service will pause on Friday morning.',
      audience: 'tenants',
      postedAt: DateTime(2026, 11, 30),
    );
    final reportAnswer = AskAiService.answer(
      'What is the status of my report?',
      user: user,
      bills: const [],
      maintenance: [maintenance],
    );
    expect(reportAnswer, contains('in progress'));
    expect(reportAnswer, contains('technician is assigned'));

    final noticeAnswer = AskAiService.answer(
      'May announcement ba?',
      user: user,
      bills: const [],
      announcements: [announcement],
    );
    expect(noticeAnswer, contains('Water interruption'));
    expect(noticeAnswer, contains('Friday morning'));
  });

  test('keeps requested language and billing context for a follow-up', () {
    final session = AskAiSession();
    final languageConfirmation = session.answer(
      'English nga, ayoko Tagalog.',
      user: user,
      bills: const [],
    );
    expect(languageConfirmation, contains('English'));
    session.answer('May bill na ba ako?', user: user, bills: [bill()]);
    final followUp = session.answer('Kelan due?', user: user, bills: [bill()]);
    expect(followUp, contains('nearest unpaid bill'));
    expect(followUp, contains('due'));

    final amountFollowUp = AskAiSession();
    amountFollowUp.answer('May bill na ba ako?', user: user, bills: [bill()]);
    expect(
      amountFollowUp.answer('Magkano?', user: user, bills: [bill()]),
      contains('₱1,500.00'),
    );
  });

  test('does not answer from another tenant profile or expose other records', () {
    final mismatchedTenant = const Tenant(
      id: 'different-tenant',
      fullName: 'Private Person',
      username: 'private@example.com',
      status: 'active',
    );
    final mismatchAnswer = AskAiService.answer(
      'What is my name?',
      user: user,
      tenant: mismatchedTenant,
      bills: const [],
    );
    expect(mismatchAnswer, contains('signed-in Tenant account'));

    final privacyAnswer = AskAiService.answer(
      'Can I see another tenant payment?',
      user: user,
      bills: const [],
    );
    expect(privacyAnswer, contains('cannot look up another resident'));
  });

  test('does not return room details for a room that is not assigned', () {
    final answer = AskAiService.answer(
      'What is my room?',
      user: user,
      tenant: tenant,
      room: const Room(
        id: 'different-room',
        roomNumber: '99',
        status: 'available',
        capacity: 1,
        monthlyRate: 9999,
      ),
      bills: const [],
    );
    expect(answer, contains('Room 5'));
    expect(answer, isNot(contains('Room 99')));
    expect(answer, isNot(contains('₱9,999.00')));
  });
}
