import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';

/// Compact invitation status and secondary manual-link fallback for the
/// Guest Application details dialog.
class GuestApplicationEmailStatus extends StatelessWidget {
  const GuestApplicationEmailStatus({
    super.key,
    required this.status,
    required this.email,
    required this.busy,
    required this.onCopyLink,
    required this.onRetry,
    required this.onResend,
    this.sentAt,
  });

  final String status;
  final String email;
  final bool busy;
  final DateTime? sentAt;
  final VoidCallback onCopyLink;
  final VoidCallback onRetry;
  final VoidCallback onResend;

  @override
  Widget build(BuildContext context) {
    final sent = status == 'sent';
    final unavailable = status == 'not_configured';
    final failed = status == 'failed';
    final tone = sent
        ? kSuccess
        : unavailable
            ? kWarning
            : failed
                ? kError
                : kInfo;
    final message = switch (status) {
      'sent' => 'Confirmation invitation sent to $email',
      'failed' => 'Invitation email could not be delivered.',
      'not_configured' => 'Email service is not configured. No email was sent.',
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
                  if (sentAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                          'Sent ${DateFormat('MMM d, yyyy · h:mm a').format(sentAt!)}',
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ]),
          if (failed || sent) ...[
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
                label: Text(
                    sent ? 'Resend invitation' : 'Retry sending invitation'),
              ),
            ),
          ] else if (status == 'pending' || status == 'sending') ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const Divider(height: 20),
          const Text('Fallback option',
              style: TextStyle(
                  color: kTextSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          const Text('Copying a link does not send an email.',
              style: TextStyle(color: kTextSecondary, fontSize: 11.5)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : onCopyLink,
              icon: const Icon(Icons.link, size: 17),
              label: const Text('Copy confirmation link manually'),
            ),
          ),
        ],
      ),
    );
  }
}
