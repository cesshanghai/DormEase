import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/room_bed_integrity.dart';
import '../core/services/db.dart';
import '../guest/guest_move_in_policy.dart';
import '../core/services/tenant_onboarding_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../guest/guest_application_validation.dart';
import 'admin_widgets.dart';
import 'guest_application_pdf.dart';

class GuestApplicationsPage extends StatefulWidget {
  const GuestApplicationsPage({super.key});

  @override
  State<GuestApplicationsPage> createState() => _GuestApplicationsPageState();
}

class _GuestApplicationsPageState extends State<GuestApplicationsPage> {
  bool _copying = false;
  final Map<String, String> _reportedStreamErrors = {};

  void _reportStreamError(
      String streamName, Object? error, StackTrace? stackTrace) {
    if (!kDebugMode || error == null) return;
    final details = '$error\n$stackTrace';
    if (_reportedStreamErrors[streamName] == details) return;
    _reportedStreamErrors[streamName] = details;
    debugPrint('$streamName STREAM ERROR: $error');
    if (stackTrace != null) debugPrintStack(stackTrace: stackTrace);
  }

  Future<void> _copyApplicationLink() async {
    setState(() => _copying = true);
    final link = '${Uri.base.origin}/#/portal/apply';
    try {
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) toast(context, 'Guest application link copied.');
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Future<void> _openDetails(
    GuestApplication application,
    List<Room> rooms,
    List<Tenant> tenants,
    List<BedReservation> reservations,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ApplicationDetailsDialog(
        application: application,
        rooms: rooms,
        tenants: tenants,
        reservations: reservations,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<GuestApplication>>(
      stream: Db.guestApplications(),
      builder: (context, appSnap) {
        _reportStreamError(
            'Db.guestApplications()', appSnap.error, appSnap.stackTrace);
        if (appSnap.hasError) {
          return Center(
              child: Text(kDebugMode
                  ? 'Could not load guest applications (Db.guestApplications()): ${appSnap.error}'
                  : 'Could not load guest applications.'));
        }
        if (!appSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return StreamBuilder<List<Room>>(
          stream: Db.rooms(),
          builder: (context, roomSnap) {
            _reportStreamError(
                'Db.rooms()', roomSnap.error, roomSnap.stackTrace);
            if (roomSnap.hasError) {
              return Center(
                  child: Text(kDebugMode
                      ? 'Could not load room options (Db.rooms()): ${roomSnap.error}'
                      : 'Could not load room options.'));
            }
            if (!roomSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return StreamBuilder<List<Tenant>>(
              stream: Db.tenants(),
              builder: (context, tenantSnap) {
                _reportStreamError(
                    'Db.tenants()', tenantSnap.error, tenantSnap.stackTrace);
                return StreamBuilder<List<BedReservation>>(
                  stream: Db.bedReservations(),
                  builder: (context, reservationSnap) {
                    _reportStreamError('Db.bedReservations()',
                        reservationSnap.error, reservationSnap.stackTrace);
                    if (tenantSnap.hasError || reservationSnap.hasError) {
                      final streamName = tenantSnap.hasError
                          ? 'Db.tenants()'
                          : 'Db.bedReservations()';
                      final error = tenantSnap.hasError
                          ? tenantSnap.error
                          : reservationSnap.error;
                      return Center(
                          child: Text(kDebugMode
                              ? 'Could not load tenants ($streamName): $error'
                              : 'Could not load tenants.'));
                    }
                    if (!tenantSnap.hasData || !reservationSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final reservations = reservationSnap.data!;
                    final applications = appSnap.data!;
                    final pending =
                        applications.where((a) => a.status == 'pending').length;
                    final moveIn = applications
                        .where((a) => a.status == 'move_in_confirmed')
                        .length;
                    final converted = applications
                        .where((a) => a.status == 'converted')
                        .length;

                    return ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        PageHero(
                          eyebrow: 'Prospective residents',
                          eyebrowIcon: Icons.assignment_ind_outlined,
                          title: 'Guest applications',
                          subtitle:
                              'Review applications and create a tenant account only after confirming actual move-in.',
                          action: HeroButton(
                            label:
                                _copying ? 'Copying…' : 'Copy application link',
                            icon: Icons.link_outlined,
                            onPressed: _copying ? () {} : _copyApplicationLink,
                          ),
                        ),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _CountCard(label: 'Pending review', count: pending),
                            _CountCard(
                                label: 'Move-in confirmed', count: moveIn),
                            _CountCard(
                                label: 'Converted tenants', count: converted),
                          ],
                        ),
                        const SizedBox(height: 20),
                        if (applications.isEmpty)
                          const _EmptyApplications()
                        else
                          for (final application in applications)
                            _ApplicationCard(
                              application: application,
                              onTap: () => _openDetails(
                                application,
                                roomSnap.data!,
                                tenantSnap.data!,
                                reservations,
                              ),
                            ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _CountCard extends StatelessWidget {
  final String label;
  final int count;
  const _CountCard({required this.label, required this.count});

  @override
  Widget build(BuildContext context) => Container(
        width: 190,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFE5E5E5)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$count',
              style:
                  const TextStyle(fontSize: 23, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      );
}

class _ApplicationCard extends StatelessWidget {
  final GuestApplication application;
  final VoidCallback onTap;
  const _ApplicationCard({required this.application, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final submitted = application.submittedAt == null
        ? 'Submission date unavailable'
        : 'Submitted ${DateFormat('MMM d, yyyy · h:mm a').format(application.submittedAt!)}';
    final status = application.status == 'converted'
        ? 'Converted to tenant'
        : application.status == 'move_in_confirmed'
            ? 'Move-in confirmed'
            : application.status == 'pending'
                ? 'Pending review'
                : 'Status needs review';
    final color = application.status == 'converted'
        ? const Color(0xFF19734B)
        : application.status == 'pending'
            ? const Color(0xFF9A5700)
            : application.status == 'move_in_confirmed'
                ? kMaroon
                : Colors.blueGrey;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE5E5E5)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFFFF1F2),
          foregroundColor: kMaroon,
          child: Text(initials(application.fullName)),
        ),
        title: Text(application.fullName,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${application.email}\n$submitted',
              style: const TextStyle(height: 1.5)),
        ),
        isThreeLine: true,
        trailing: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18)),
              child: Text(status,
                  style: TextStyle(
                      fontSize: 11, color: color, fontWeight: FontWeight.w600)),
            ),
            const Icon(Icons.chevron_right, color: Colors.black45),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

class _EmptyApplications extends StatelessWidget {
  const _EmptyApplications();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFE5E5E5)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Column(children: [
          Icon(Icons.assignment_outlined, size: 34, color: Colors.black38),
          SizedBox(height: 12),
          Text('No guest applications yet',
              style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 4),
          Text('Share the application link with prospective residents.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54)),
        ]),
      );
}

class _ApplicationDetailsDialog extends StatelessWidget {
  final GuestApplication application;
  final List<Room> rooms;
  final List<Tenant> tenants;
  final List<BedReservation> reservations;
  const _ApplicationDetailsDialog({
    required this.application,
    required this.rooms,
    required this.tenants,
    required this.reservations,
  });

  Future<void> _print(BuildContext context) async {
    try {
      await printGuestApplicationPdf(application);
    } catch (_) {
      if (context.mounted) {
        toast(context, 'Could not prepare the application PDF.');
      }
    }
  }

  Future<void> _confirmMoveIn(BuildContext context) async {
    final result = await showDialog<
        ({String tenantId, String email, bool alreadyConverted})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MoveInDialog(
        application: application,
        rooms: rooms,
        tenants: tenants,
        reservations: reservations,
      ),
    );
    if (result == null || !context.mounted) return;
    if (result.alreadyConverted) {
      toast(context, 'This application is already linked to a tenant account.');
      return;
    }
    try {
      final status =
          await TenantOnboardingService.initiateEmail(result.tenantId);
      if (context.mounted) {
        toast(
            context,
            status == 'complete'
                ? 'Move-in confirmed and tenant account provisioned. Onboarding is already complete.'
                : 'Move-in confirmed and tenant account provisioned. Password setup email request submitted; delivery is not confirmed.');
      }
    } catch (_) {
      if (context.mounted) {
        toast(context,
            'Move-in was confirmed and the tenant account was provisioned, but the password setup email request failed. Retry it from this application.');
      }
    }
  }

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 170,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 13,
                    color: Colors.black54,
                    fontWeight: FontWeight.w500)),
          ),
          Expanded(
              child: Text(value.isEmpty ? 'Not provided' : value,
                  style: const TextStyle(fontSize: 13))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final canConvert = application.status == 'pending' ||
        (application.status == 'move_in_confirmed' &&
            application.conversionState == 'failed');
    return AlertDialog(
      title: const Text('Guest application'),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(application.fullName,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(guestApplicationStatusLabel(application),
                style: const TextStyle(
                    color: kMaroon, fontWeight: FontWeight.w600)),
            const SizedBox(height: 18),
            _detail(
                'Submitted',
                application.submittedAt == null
                    ? 'Unavailable'
                    : DateFormat('MMM d, yyyy · h:mm a')
                        .format(application.submittedAt!)),
            _detail('Email', application.email),
            _detail('Contact number', application.contactNumber),
            _detail('Address', application.address),
            const Divider(height: 24),
            const Text('Emergency contact',
                style: TextStyle(fontWeight: FontWeight.w600)),
            _detail('Name', application.emergencyName),
            _detail('Relationship', application.emergencyRelationship),
            _detail('Contact number', application.emergencyNumber),
            if (application.status == 'converted') ...[
              const Divider(height: 24),
              _detail('Tenant account', application.convertedTenantId ?? ''),
              _detail('Password setup',
                  _guestOnboardingLabel(application.onboardingStatus)),
              _detail(
                  'Actual move-in',
                  application.moveInDate == null
                      ? 'Unavailable'
                      : DateFormat('MMM d, yyyy')
                          .format(application.moveInDate!)),
            ],
            if (application.conversionState == 'failed') ...[
              const SizedBox(height: 12),
              const Text(
                'Tenant provisioning did not finish. The application remains available for a safe retry.',
                style: TextStyle(color: Color(0xFFB42318)),
              ),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => _print(context),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Print / Save PDF'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (canConvert)
          FilledButton.icon(
            onPressed: () => _confirmMoveIn(context),
            style: FilledButton.styleFrom(backgroundColor: kMaroon),
            icon: const Icon(Icons.meeting_room_outlined),
            label: const Text('Confirm actual move-in'),
          ),
        if (application.status == 'converted' &&
            application.convertedTenantId != null &&
            application.onboardingStatus != 'complete')
          TextButton.icon(
            onPressed: () async {
              try {
                final status = await TenantOnboardingService.initiateEmail(
                    application.convertedTenantId!);
                if (context.mounted) {
                  toast(
                      context,
                      status == 'complete'
                          ? 'Tenant onboarding is already complete.'
                          : 'Password setup email request submitted; delivery is not confirmed.');
                  Navigator.pop(context);
                }
              } catch (_) {
                if (context.mounted) {
                  toast(context,
                      'Could not submit the password setup email request. Retry later.');
                }
              }
            },
            icon: const Icon(Icons.mark_email_unread_outlined),
            label: Text(switch (application.onboardingStatus) {
              'email_failed' => 'Retry password setup email',
              'email_sent' => 'Resend password setup email',
              _ => 'Send password setup email',
            }),
          ),
      ],
    );
  }
}

class _MoveInDialog extends StatefulWidget {
  final GuestApplication application;
  final List<Room> rooms;
  final List<Tenant> tenants;
  final List<BedReservation> reservations;
  const _MoveInDialog({
    required this.application,
    required this.rooms,
    required this.tenants,
    required this.reservations,
  });

  @override
  State<_MoveInDialog> createState() => _MoveInDialogState();
}

class _MoveInDialogState extends State<_MoveInDialog> {
  final _email = TextEditingController();
  String? _roomId, _bedNumber;
  DateTime? _moveInDate;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email.text = widget.application.email;
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Room? get _room {
    for (final room in widget.rooms) {
      if (room.id == _roomId) return room;
    }
    return null;
  }

  List<String> get _freeBeds {
    final room = _room;
    if (room == null) return [];
    return availableBedLabels(
      room: room,
      tenants: widget.tenants,
      reservations: widget.reservations,
    );
  }

  bool get _ready =>
      GuestApplicationValidation.email(_email.text) == null &&
      _room != null &&
      _freeBeds.contains(_bedNumber) &&
      _moveInDate != null;

  Future<void> _submit() async {
    final emailError = GuestApplicationValidation.email(_email.text);
    if (emailError != null) return setState(() => _error = emailError);
    if (!_ready) {
      return setState(() =>
          _error = 'Choose an available room, bed, and actual move-in date.');
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm actual move-in?'),
        content: Text(
          'You are confirming that ${widget.application.fullName} has actually moved into Room ${_room!.roomNumber}, Bed $_bedNumber. This creates and activates their tenant account.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Go back')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kMaroon),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm move-in')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await Db.convertGuestApplication(
        applicationId: widget.application.id,
        roomId: _roomId!,
        bedNumber: _bedNumber!,
        email: _email.text,
        moveInDate: _moveInDate!,
      );
      if (!mounted) return;
      Navigator.pop(context, result);
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(() => _error = switch (e.code) {
              'already-exists' =>
                e.message ?? 'The account or bed is already in use.',
              'aborted' =>
                e.message ?? 'This application is already being processed.',
              'failed-precondition' =>
                e.message ?? 'The selected room is unavailable.',
              _ => e.message ??
                  'Tenant account setup failed. The application can be retried.',
            });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Tenant account setup failed. The application remains available for retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final availableRooms =
        widget.rooms.where((room) => room.status == 'available').toList();
    final beds = _freeBeds;
    return AlertDialog(
      title: const Text('Confirm actual move-in'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                  'This action provisions and activates ${widget.application.fullName} as a tenant.',
                  style: const TextStyle(color: Colors.black54)),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                  labelText: 'Tenant sign-in email',
                  helperText:
                      'A secure password setup email will be sent after move-in is confirmed.'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: availableRooms.any((room) => room.id == _roomId)
                  ? _roomId
                  : null,
              decoration: const InputDecoration(labelText: 'Room'),
              items: [
                for (final room in availableRooms)
                  DropdownMenuItem(
                    value: room.id,
                    child: Text('${room.roomNumber} (${room.capacity} beds)'),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                        _roomId = value;
                        _bedNumber = null;
                      }),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: beds.contains(_bedNumber) ? _bedNumber : null,
              decoration: const InputDecoration(labelText: 'Available bed'),
              items: [
                for (final bed in beds)
                  DropdownMenuItem(value: bed, child: Text('Bed $bed')),
              ],
              onChanged:
                  _busy ? null : (value) => setState(() => _bedNumber = value),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final now = DateTime.now();
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _moveInDate ?? now,
                        firstDate: GuestMoveInPolicy.firstDate,
                        lastDate: GuestMoveInPolicy.lastDate,
                      );
                      if (date != null) setState(() => _moveInDate = date);
                    },
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(_moveInDate == null
                  ? 'Select actual move-in date'
                  : DateFormat('MMM d, yyyy').format(_moveInDate!)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_error!,
                      style: const TextStyle(color: Color(0xFFB42318)))),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy || !_ready ? null : _submit,
          style: FilledButton.styleFrom(backgroundColor: kMaroon),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Text('Review confirmation'),
        ),
      ],
    );
  }
}

String _guestOnboardingLabel(String status) => switch (status) {
      'pending' => 'Setup email not initiated',
      'email_requested' => 'Setup email request pending',
      'email_sent' => 'Setup email request submitted; delivery unconfirmed',
      'email_failed' => 'Setup email request failed — retry available',
      'complete' => 'Onboarding complete',
      _ => 'Onboarding status unavailable',
    };
