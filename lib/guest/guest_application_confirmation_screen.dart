import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/firebase_emulators.dart';
import '../core/services/db.dart';

/// Minimal bearer-link confirmation screen. The callable returns no applicant PII.
class GuestApplicationConfirmationScreen extends StatefulWidget {
  final String applicationId;
  final String token;
  final Future<Map<String, Object?>> Function({
    required String applicationId,
    required String token,
  })? loadConfirmation;

  const GuestApplicationConfirmationScreen({
    super.key,
    required this.applicationId,
    required this.token,
    this.loadConfirmation,
  });

  @override
  State<GuestApplicationConfirmationScreen> createState() =>
      _GuestApplicationConfirmationScreenState();
}

class _GuestApplicationConfirmationScreenState
    extends State<GuestApplicationConfirmationScreen> {
  late Future<Map<String, Object?>> _status;
  Map<String, Object?>? _lastLoadedData;
  bool _busy = false;
  bool _moveInDateSelected = false;
  String? _selectedMoveInDate;
  String? _error;

  @override
  void initState() {
    super.initState();
    _status = _load();
  }

  Future<Map<String, Object?>> _load() async {
    final loader =
        widget.loadConfirmation ?? Db.getGuestApplicationConfirmation;
    final data = await loader(
      applicationId: widget.applicationId,
      token: widget.token,
    );
    if (_selectedMoveInDate == null) {
      final suggested = data['intendedMoveInDate'];
      final earliest = data['earliestMoveInDate'];
      _selectedMoveInDate = suggested is String
          ? suggested
          : earliest is String
              ? earliest
              : null;
    }
    _lastLoadedData = data;
    return data;
  }

  DateTime? _date(Object? value) =>
      value is num ? DateTime.fromMillisecondsSinceEpoch(value.toInt()) : null;

  String _loadErrorMessage(Object error) {
    if (error is FirebaseFunctionsException) {
      if (kDebugMode) {
        debugPrint('Applicant confirmation lookup failed (${error.code}).');
      }
      return switch (error.code) {
        'permission-denied' || 'not-found' =>
          'This confirmation link is invalid or no longer available.',
        'deadline-exceeded' =>
          'The confirmation deadline has passed. Contact DormEase for help.',
        'unavailable' =>
          'The confirmation service is temporarily unavailable. Check your connection and retry.',
        _ =>
          'We could not load this confirmation. Check your connection and retry.',
      };
    }
    if (kDebugMode) {
      debugPrint('Applicant confirmation lookup failed: $error');
    }
    return 'We could not load this confirmation. Check your connection and retry.';
  }

  String _confirmationErrorMessage(FirebaseFunctionsException error) {
    if (kDebugMode) {
      debugPrint('Applicant confirmation failed (${error.code}).');
    }
    return switch (error.code) {
      'permission-denied' || 'not-found' =>
        'This confirmation link is invalid or no longer available.',
      'deadline-exceeded' =>
        'The confirmation deadline has passed. Contact DormEase for help.',
      'invalid-argument' || 'failed-precondition' =>
        error.message ?? 'This application could not be confirmed. Contact DormEase for help.',
      'unauthenticated' =>
        'This confirmation link could not be verified. Open the original email link again.',
      'internal' || 'unknown' =>
        'We could not confirm this application. Check your connection and retry.',
      'unavailable' =>
        'The confirmation service is temporarily unavailable. Check your connection and retry.',
      _ => error.message ??
          'We could not confirm this application. Check your connection and retry.',
    };
  }

  DateTime? _dateOnly(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return null;
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null ||
        '${parsed.year.toString().padLeft(4, '0')}-'
                '${parsed.month.toString().padLeft(2, '0')}-'
                '${parsed.day.toString().padLeft(2, '0')}' !=
            value) {
      return null;
    }
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  Future<void> _chooseMoveInDate(Map<String, Object?> data) async {
    final firstDate = _dateOnly(data['earliestMoveInDate']);
    final lastDate = _dateOnly(data['latestMoveInDate']);
    if (firstDate == null || lastDate == null || firstDate.isAfter(lastDate)) {
      setState(() => _error =
          'The available move-in date window could not be verified. Please reload this page.');
      return;
    }
    final current = _dateOnly(_selectedMoveInDate);
    final initialDate = current != null &&
            !current.isBefore(firstDate) &&
            !current.isAfter(lastDate)
        ? current
        : firstDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedMoveInDate = '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
        _moveInDateSelected = true;
        _error = null;
      });
    }
  }

  Future<void> _confirm() async {
    final intendedMoveInDate = _selectedMoveInDate;
    if (!_moveInDateSelected || intendedMoveInDate == null) {
      setState(() => _error = 'Choose your intended move-in date first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Db.confirmGuestApplication(
        applicationId: widget.applicationId,
        token: widget.token,
        intendedMoveInDate: intendedMoveInDate,
      );
      if (!mounted) return;
      // Confirmation succeeded — show success state immediately using cached data.
      // Do NOT re-fetch: the token is still technically valid, but a network
      // failure during refresh must never turn a successful confirmation into an
      // error message. We build the confirmed map locally from the last loaded data.
      final previous = _lastLoadedData ?? {};
      setState(() {
        _status = Future.value({
          ...previous,
          'status': 'confirmed_awaiting_move_in',
          'intendedMoveInDate': intendedMoveInDate,
        });
      });
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        setState(() => _error = _confirmationErrorMessage(error));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'We could not confirm this application. Check your connection and retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Application confirmation')),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: FutureBuilder<Map<String, Object?>>(
              future: _status,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _message(
                      _loadErrorMessage(snapshot.error!),
                      retry: true);
                }
                if (!snapshot.hasData) {
                  return Card(
                    margin: const EdgeInsets.all(20),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Verifying your application…',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 16),
                          const LinearProgressIndicator(),
                          const SizedBox(height: 12),
                          const Text(
                            'Please wait while we validate your confirmation link.',
                            style: TextStyle(color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final data = snapshot.data!;
                final status = data['status'];
                final deadline = _date(data['confirmationDeadlineMillis']);
                final expiredAt = _date(data['expiredAtMillis']);
                final confirmed = status == 'confirmed_awaiting_move_in';
                final expired = status == 'expired';
                final earliest = _dateOnly(data['earliestMoveInDate']);
                final latest = _dateOnly(data['latestMoveInDate']);
                final selectedDate = _dateOnly(_selectedMoveInDate);
                final remaining = deadline?.difference(DateTime.now());
                return Card(
                  margin: const EdgeInsets.all(20),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              confirmed
                                  ? 'Approval confirmed'
                                  : expired
                                      ? 'Confirmation period ended'
                                      : 'Your application was approved',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          Text('Room ${data['roomNumber'] ?? 'unavailable'}'),
                          Text(
                              'Bunk ${data['bunkNumber'] ?? '—'} · ${data['position'] ?? '—'}'),
                          if (selectedDate != null && !expired) ...[
                            const SizedBox(height: 10),
                            Text(
                                'Selected intended move-in: ${DateFormat.yMMMd().format(selectedDate)}'),
                          ],
                          if (deadline != null) ...[
                            const SizedBox(height: 12),
                            Text(
                                'Confirm by ${DateFormat('MMM d, yyyy · h:mm a').format(deadline.toLocal())}'),
                            if (!confirmed &&
                                !expired &&
                                remaining != null &&
                                !remaining.isNegative)
                              Text(
                                  'About ${remaining.inDays} days and ${remaining.inHours.remainder(24)} hours remaining'),
                          ],
                          if (expiredAt != null)
                            Text(
                                'Expired ${DateFormat('MMM d, yyyy · h:mm a').format(expiredAt.toLocal())}'),
                          const SizedBox(height: 16),
                          Text(confirmed
                              ? 'You confirmed approval for this room and intended move-in date. Your reservation is awaiting move-in. Tenant access and billing begin only after DormEase confirms your actual move-in.'
                              : expired
                                  ? 'This confirmation link has expired. Please contact DormEase for help.'
                                  : 'Choose your intended move-in date within the available window, then confirm the assigned bedspace. Confirmation does not activate a tenant account, grant tenant access, or start billing.'),
                          if (!confirmed && !expired && deadline != null)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'If you do not confirm before the deadline, the application expires and the claimed bedspace may be released.',
                                style: TextStyle(
                                    color: Colors.black54, fontSize: 12),
                              ),
                            ),
                          if (status == 'approved_awaiting_confirmation') ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed:
                                  _busy ? null : () => _chooseMoveInDate(data),
                              icon: const Icon(Icons.calendar_month_outlined),
                              label: Text(
                                  _moveInDateSelected && selectedDate != null
                                      ? 'Change move-in date'
                                      : 'Choose move-in date'),
                            ),
                            if (earliest != null && latest != null)
                              Text(
                                'Choose ${DateFormat.yMMMd().format(earliest)} through ${DateFormat.yMMMd().format(latest)}.',
                                style: const TextStyle(
                                    color: Colors.black54, fontSize: 12),
                              ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!,
                                style: const TextStyle(color: Colors.red)),
                          ],
                          if (status == 'approved_awaiting_confirmation') ...[
                            const SizedBox(height: 20),
                            SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: _busy || !_moveInDateSelected
                                      ? null
                                      : _confirm,
                                  child: _busy
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Text(
                                          'Confirm approval and selected date',
                                          textAlign: TextAlign.center,
                                        ),
                                )),
                          ],
                        ]),
                  ),
                );
              },
            ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _message(String message, {bool retry = false}) => Card(
        margin: const EdgeInsets.all(20),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              if (kDebugMode) ...[
                const SizedBox(height: 8),
                Text(
                  'Debug endpoint: ${firebaseFunctionsEndpointForDiagnostics()}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              if (retry) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => setState(() => _status = _load()),
                  child: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      );
}
