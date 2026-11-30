import 'package:web/web.dart' as web;

const _submissionIdKey = 'dormease.guestApplication.submissionId';

Future<String?> readSubmissionId() async =>
    web.window.sessionStorage.getItem(_submissionIdKey);

Future<void> writeSubmissionId(String value) async {
  web.window.sessionStorage.setItem(_submissionIdKey, value);
}

Future<void> clearSubmissionId() async {
  web.window.sessionStorage.removeItem(_submissionIdKey);
}
