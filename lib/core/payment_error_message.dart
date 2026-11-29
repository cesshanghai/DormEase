/// Converts callable payment errors into concise feedback for the Admin form.
/// Callable messages are authored by the backend and describe validation or
/// record conflicts more accurately than a code-only client assumption.
String manualPaymentErrorMessage(String code, String? message) {
  final detail = message?.trim();
  return switch (code) {
    'permission-denied' => 'You are not allowed to record payments.',
    'already-exists' => detail?.isNotEmpty == true
        ? detail!
        : 'This payment request conflicts with an existing payment. Check the transaction ID.',
    'failed-precondition' => detail?.isNotEmpty == true
        ? detail!
        : 'The bill changed or cannot accept this payment. Refresh and try again.',
    _ => 'Could not save the payment ($code).',
  };
}
