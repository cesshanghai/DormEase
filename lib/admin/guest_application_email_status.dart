import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';

/// Compact invitation delivery status for the Guest Application details dialog.
class GuestApplicationEmailStatus extends StatelessWidget {
  const GuestApplicationEmailStatus({
    super.key,
    required this.status,
    required this.email,
    required this.busy,
    required this.onRetry,
    required this.onResend,
    this.sentAt,
    this.failureMessage,
    this.testOverrideUsed = false,
  });

  final String status;
  final String email;
  final bool busy;
  final DateTime? sentAt;
  final String? failureMessage;
  final bool testOverrideUsed;
  final VoidCallback onRetry;
  final VoidCallback onResend;

  @override
  Widget build(BuildContext context) {
    final sent = status == 'sent';
    final unavailable = status == 'not_configured';
    final failed = status == 'failed';
    final blocked = status == 'blocked';
    final disabled = status == 'disabled';
    final retryable = failed || unavailable || blocked || disabled;
    final tone = sent
        ? kSuccess
        : unavailable || blocked || disabled
            ? kWarning
            : failed
                ? kError
                : kInfo;
    final message = switch (status) {
      'sent' when testOverrideUsed =>
        'TEST email request accepted by the provider for the configured local test inbox. The applicant was not emailed.',
      'sent' =>
        'Invitation request accepted by the email provider for $email. Inbox delivery is not confirmed.',
      'failed' => failureMessage ??
          'The invitation email request failed. You can retry it.',
      'not_configured' =>
        'Email service configuration is missing. No email was sent. Retry after it is corrected.',
      'disabled' =>
        'Local email delivery is disabled. No email was sent. Enable it before retrying.',
      'blocked' =>
        'Blocked by the local test recipient allowlist. Add this exact address before retrying.',
      'pending' || 'sending' => 'Invitation email is being processed.',
      'expired' =>
        'The confirmation deadline has expired. No email can be sent.',
      _ => 'Email delivery status is unavailable.',
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: .055),
        border: Border.all(color: tone.withValues(alpha: .22)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(sent ? Icons.mark_email_read_outlined : Icons.mail_outline,
                size: 19, color: tone),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message,
                      style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 13,
                          height: 1.4,
                          fontWeight: FontWeight.w600)),
                  if (sent && sentAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                          'Accepted by provider ${DateFormat('MMM d, yyyy · h:mm a').format(sentAt!)}',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ]),
          if (retryable || sent) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: busy ? null : (sent ? onResend : onRetry),
                icon: busy
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.mark_email_unread_outlined, size: 17),
                label: const Text('Resend Approval Email'),
              ),
            ),
          ] else if (status == 'pending' || status == 'sending') ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 2),
          ],
        ],
      ),
    );
  }
}
