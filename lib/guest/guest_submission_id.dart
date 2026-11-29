import 'dart:math';

import 'submission_id_storage_stub.dart'
    if (dart.library.js_interop) 'submission_id_storage_web.dart' as storage;

typedef SubmissionIdReader = Future<String?> Function();
typedef SubmissionIdWriter = Future<void> Function(String value);
typedef SubmissionIdClearer = Future<void> Function();

/// Keeps one retry identifier for a browser tab, including across page reloads.
/// Only the opaque identifier is persisted; applicant information stays in the
/// form and is never written to browser storage.
class GuestSubmissionIdSession {
  GuestSubmissionIdSession({
    SubmissionIdReader? read,
    SubmissionIdWriter? write,
    SubmissionIdClearer? clear,
  })  : _read = read ?? storage.readSubmissionId,
        _write = write ?? storage.writeSubmissionId,
        _clear = clear ?? storage.clearSubmissionId;

  final SubmissionIdReader _read;
  final SubmissionIdWriter _write;
  final SubmissionIdClearer _clear;

  String? _id;
  Future<String>? _ready;

  Future<String> ready() => _ready ??= _restoreOrCreate();

  Future<String> _restoreOrCreate() async {
    try {
      final stored = await _read();
      if (stored != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(stored)) {
        return _id = stored;
      }
    } catch (_) {
      // Storage can be disabled by browser privacy settings. In-memory retry
      // protection still applies for the lifetime of this page.
    }

    final random = Random.secure();
    _id = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    try {
      await _write(_id!);
    } catch (_) {
      // The callable remains usable even when browser storage is unavailable.
    }
    return _id!;
  }

  /// Clears the retry key only after the server confirms the submission.
  Future<void> complete() async {
    try {
      await _clear();
    } catch (_) {
      // Do not turn a successful server submission into a reported failure.
    }
    _id = null;
    _ready = null;
  }
}
