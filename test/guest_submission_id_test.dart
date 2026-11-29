import 'package:dormease/guest/guest_submission_id.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('submission ID is restored after a page-session restart', () async {
    String? stored;
    final first = GuestSubmissionIdSession(
      read: () async => stored,
      write: (value) async => stored = value,
      clear: () async => stored = null,
    );

    final original = await first.ready();
    expect(original, matches(RegExp(r'^[a-f0-9]{64}$')));

    final afterReload = GuestSubmissionIdSession(
      read: () async => stored,
      write: (value) async => stored = value,
      clear: () async => stored = null,
    );
    expect(await afterReload.ready(), original);
  });

  test('a confirmed submission clears the key for a future application',
      () async {
    String? stored;
    GuestSubmissionIdSession createSession() => GuestSubmissionIdSession(
          read: () async => stored,
          write: (value) async => stored = value,
          clear: () async => stored = null,
        );

    final first = createSession();
    final submittedId = await first.ready();
    await first.complete();
    expect(stored, isNull);

    final next = await createSession().ready();
    expect(next, isNot(submittedId));
  });

  test('invalid saved IDs are replaced and storage failure stays usable',
      () async {
    final invalid = GuestSubmissionIdSession(
      read: () async => 'not-a-valid-id',
      write: (_) async {},
      clear: () async {},
    );
    expect(await invalid.ready(), matches(RegExp(r'^[a-f0-9]{64}$')));

    final unavailable = GuestSubmissionIdSession(
      read: () async => throw StateError('storage unavailable'),
      write: (_) async => throw StateError('storage unavailable'),
      clear: () async => throw StateError('storage unavailable'),
    );
    final id = await unavailable.ready();
    expect(await unavailable.ready(), id);
    await expectLater(unavailable.complete(), completes);
  });
}
