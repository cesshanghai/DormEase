import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/bedspace.dart';
import '../core/room_bed_integrity.dart';
import '../core/services/db.dart';
import '../guest/guest_move_in_policy.dart';
import '../core/services/tenant_onboarding_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../guest/guest_application_validation.dart';
import 'admin_widgets.dart';
import 'guest_application_pdf.dart';
import 'guest_application_email_status.dart';

const _guestStatusLabels = <String, String>{
  'pending': 'Pending review',
  'approved_awaiting_confirmation': 'Awaiting confirmation',
  'confirmed_awaiting_move_in': 'Awaiting actual move-in',
  'move_in_confirmed': 'Move-in confirmed',
  'expired': 'Confirmation expired',
  'converted': 'Converted to tenant',
  'unknown': 'Needs review',
};

String _guestActionError(
  FirebaseFunctionsException error, {
  required String fallback,
}) {
  if (kDebugMode) {
    debugPrint('Guest application action failed (${error.code}).');
  }
  return switch (error.code) {
    'unauthenticated' => 'Please sign in again to continue.',
    'permission-denied' => 'Your Admin access could not be verified.',
    'unavailable' ||
    'deadline-exceeded' =>
      'The service is temporarily unavailable. Check your connection and retry.',
    // Do not surface opaque platform strings such as "internal [0]".
    'internal' || 'unknown' => (error.message != null &&
            error.message!.trim().isNotEmpty &&
            !error.message!.toLowerCase().contains('internal'))
        ? error.message!
        : fallback,
    _ => error.message ?? fallback,
  };
}

String _guestInvitationFailureMessage(String? reason) => switch (reason) {
      'resend_api_key_rejected' =>
        'Resend rejected its API key. Check the local Functions secret and restart the emulator.',
      'resend_sender_not_authorized' =>
        'Resend rejected the sender. Verify the sender address and its domain in Resend.',
      'resend_rejected_message' ||
      'provider_rejected_request' =>
        'Resend rejected the invitation. Check the applicant email, assignment details, and confirmation URL.',
      'resend_rate_limited' =>
        'Resend is rate-limiting requests. Wait briefly before retrying.',
      'provider_result_unconfirmed' =>
        'Resend did not confirm the result. Check provider activity before retrying.',
      'token_encryption_key_invalid' =>
        'The confirmation token key is invalid. Check its format in the local Functions secret configuration.',
      'confirmation_token_unavailable' =>
        'The confirmation link could not be recovered safely. Admin review is required.',
      'application_email_details_incomplete' ||
      'assignment_details_incomplete' ||
      'confirmation_url_invalid' =>
        'The application invitation details are incomplete or invalid. Admin review is required.',
      'application_not_eligible' =>
        'This application is no longer eligible for a confirmation email.',
      'provider_not_configured' =>
        'Email service configuration is missing. No email was sent.',
      _ =>
        'The invitation request failed. Check the Functions Emulator log for a safe diagnostic code.',
    };

List<GuestApplication> filterGuestApplications(
  List<GuestApplication> applications, {
  String query = '',
  String status = 'all',
}) {
  final normalized = query.trim().toLowerCase();
  return applications.where((application) {
    final matchesStatus = status == 'all' || application.status == status;
    final matchesQuery = normalized.isEmpty ||
        application.fullName.toLowerCase().contains(normalized) ||
        application.email.toLowerCase().contains(normalized) ||
        application.contactNumber.toLowerCase().contains(normalized);
    return matchesStatus && matchesQuery;
  }).toList(growable: false);
}

class GuestApplicationsPage extends StatefulWidget {
  const GuestApplicationsPage({super.key});

  @override
  State<GuestApplicationsPage> createState() => _GuestApplicationsPageState();
}

class _GuestApplicationsPageState extends State<GuestApplicationsPage> {
  bool _copying = false;
  String? _openingDetailsId;
  String _query = '';
  String _statusFilter = 'all';
  int _streamGeneration = 0;
  final _queryController = TextEditingController();
  final Map<String, String> _reportedStreamErrors = {};

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _queryController.clear();
    setState(() {
      _query = '';
      _statusFilter = 'all';
    });
  }

  void _retryStreams() => setState(() => _streamGeneration++);

  Widget _loadFailure(String title, String message, Object? error) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: AppCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, color: kError, size: 28),
                const SizedBox(height: 10),
                Text(title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  kDebugMode && error != null ? '$message\n$error' : message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kTextSecondary),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _retryStreams,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );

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
    if (_openingDetailsId != null) return;
    setState(() => _openingDetailsId = application.id);
    var currentApplication = application;
    var refreshing = application.status == 'approved_awaiting_confirmation';
    StateSetter? updateDialog;
    var dialogIsOpen = true;
    final dialogFuture = showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          updateDialog = setDialogState;
          return _ApplicationDetailsDialog(
            application: currentApplication,
            rooms: rooms,
            tenants: tenants,
            reservations: reservations,
            refreshing: refreshing,
          );
        },
      ),
    );

    if (refreshing) {
      unawaited(() async {
        try {
          await Db.refreshGuestApplicationExpiry(application.id);
          final refreshed = await Db.guestApplication(application.id);
          if (dialogIsOpen && refreshed != null) {
            currentApplication = refreshed;
            if (updateDialog != null) updateDialog!(() {});
          }
        } catch (error, stackTrace) {
          debugPrint('Could not refresh guest application details: $error');
          debugPrintStack(stackTrace: stackTrace);
          if (mounted) {
            toast(context,
                'The application details opened, but its confirmation status could not be refreshed.');
          }
        } finally {
          refreshing = false;
          if (dialogIsOpen && updateDialog != null) {
            updateDialog!(() {});
          }
        }
      }());
    }

    try {
      await dialogFuture;
    } finally {
      dialogIsOpen = false;
      if (mounted) setState(() => _openingDetailsId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<GuestApplication>>(
      key: ValueKey(_streamGeneration),
      stream: Db.guestApplications(),
      builder: (context, appSnap) {
        _reportStreamError(
            'Db.guestApplications()', appSnap.error, appSnap.stackTrace);
        if (appSnap.hasError) {
          return _loadFailure(
              'Applications unavailable',
              'Guest applications could not be loaded right now.',
              appSnap.error);
        }
        if (!appSnap.hasData) {
          return const _ApplicationsLoading();
        }
        return StreamBuilder<List<Room>>(
          stream: Db.rooms(),
          builder: (context, roomSnap) {
            _reportStreamError(
                'Db.rooms()', roomSnap.error, roomSnap.stackTrace);
            if (roomSnap.hasError) {
              return _loadFailure(
                  'Room options unavailable',
                  'Room assignment options could not be loaded.',
                  roomSnap.error);
            }
            if (!roomSnap.hasData) {
              return const _ApplicationsLoading();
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
                      final error = tenantSnap.hasError
                          ? tenantSnap.error
                          : reservationSnap.error;
                      return _loadFailure(
                          'Review data unavailable',
                          'Tenant and bedspace information could not be loaded.',
                          error);
                    }
                    if (!tenantSnap.hasData || !reservationSnap.hasData) {
                      return const _ApplicationsLoading();
                    }
                    final reservations = reservationSnap.data!;
                    final applications = appSnap.data!;
                    final visibleApplications = filterGuestApplications(
                      applications,
                      query: _query,
                      status: _statusFilter,
                    );
                    final pending =
                        applications.where((a) => a.status == 'pending').length;
                    final moveIn = applications
                        .where((a) =>
                            a.status == 'confirmed_awaiting_move_in' ||
                            a.status == 'move_in_confirmed')
                        .length;
                    final awaiting = applications
                        .where(
                            (a) => a.status == 'approved_awaiting_confirmation')
                        .length;
                    final expired =
                        applications.where((a) => a.status == 'expired').length;
                    final converted = applications
                        .where((a) => a.status == 'converted')
                        .length;

                    return ListView(
                      padding: EdgeInsets.all(
                          MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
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
                        LayoutBuilder(builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 1200
                              ? 5
                              : constraints.maxWidth >= 760
                                  ? 3
                                  : constraints.maxWidth >= 320
                                      ? 2
                                      : 1;
                          const gap = 12.0;
                          final width =
                              (constraints.maxWidth - gap * (columns - 1)) /
                                  columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              SizedBox(
                                width: width,
                                child: _CountCard(
                                    label: 'Pending review',
                                    count: pending,
                                    icon: Icons.rate_review_outlined,
                                    tone: kWarning),
                              ),
                              SizedBox(
                                width: width,
                                child: _CountCard(
                                    label: 'Awaiting move-in',
                                    count: moveIn,
                                    icon: Icons.meeting_room_outlined,
                                    tone: kInfo),
                              ),
                              SizedBox(
                                width: width,
                                child: _CountCard(
                                    label: 'Awaiting confirmation',
                                    count: awaiting,
                                    icon: Icons.hourglass_top_outlined,
                                    tone: kMaroon),
                              ),
                              SizedBox(
                                width: width,
                                child: _CountCard(
                                    label: 'Expired',
                                    count: expired,
                                    icon: Icons.event_busy_outlined,
                                    tone: kTextSecondary),
                              ),
                              SizedBox(
                                width: width,
                                child: _CountCard(
                                    label: 'Converted tenants',
                                    count: converted,
                                    icon: Icons.person_add_alt_1_outlined,
                                    tone: kSuccess),
                              ),
                            ],
                          );
                        }),
                        const SizedBox(height: 24),
                        _applicationFilters(),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Application directory',
                                      style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700)),
                                  SizedBox(height: 3),
                                  Text('Review applicant details and progress',
                                      style: TextStyle(
                                          color: kTextSecondary,
                                          fontSize: 12.5)),
                                ],
                              ),
                            ),
                            Text(
                              '${visibleApplications.length} ${visibleApplications.length == 1 ? 'match' : 'matches'}',
                              style: const TextStyle(
                                  color: kTextSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const _ApplicationsDirectoryHeader(),
                        if (applications.isEmpty)
                          const _EmptyApplications()
                        else if (visibleApplications.isEmpty)
                          _NoMatchingApplications(onClear: _clearFilters)
                        else
                          for (final application in visibleApplications)
                            _ApplicationCard(
                              application: application,
                              isOpening: _openingDetailsId == application.id,
                              onTap: _openingDetailsId != null
                                  ? null
                                  : () => _openDetails(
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

  Widget _applicationFilters() => LayoutBuilder(
        builder: (context, constraints) {
          final hasFilters = _query.trim().isNotEmpty || _statusFilter != 'all';
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SearchBox(
                hint: 'Search by applicant, email, or contact...',
                maxWidth: 448,
                controller: _queryController,
                onChanged: (value) => setState(() => _query = value),
              ),
              SizedBox(
                width: constraints.maxWidth < 560 ? constraints.maxWidth : 240,
                child: SelectBox(
                  value: _statusFilter,
                  onChanged: (value) =>
                      setState(() => _statusFilter = value ?? 'all'),
                  items: [
                    const DropdownMenuItem(
                        value: 'all', child: Text('All statuses')),
                    for (final entry in _guestStatusLabels.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                ),
              ),
              if (hasFilters)
                TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                  label: const Text('Clear filters'),
                ),
            ],
          );
        },
      );
}

class _CountCard extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;
  final Color tone;
  const _CountCard(
      {required this.label,
      required this.count,
      required this.icon,
      required this.tone});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(DmSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$count',
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(
                              fontSize: 24, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(label.toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 10.5,
                          letterSpacing: .45,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(DmRadius.control),
              ),
              child: Icon(icon, size: 18, color: tone),
            ),
          ],
        ),
      );
}

class _ApplicationCard extends StatelessWidget {
  final GuestApplication application;
  final VoidCallback? onTap;
  final bool isOpening;
  const _ApplicationCard({
    required this.application,
    required this.onTap,
    this.isOpening = false,
  });

  @override
  Widget build(BuildContext context) {
    final status = _guestStatusLabels[application.status] ?? 'Needs review';
    final tone = guestApplicationStatusTone(application.status);
    final submittedDate = application.submittedAt == null
        ? 'Date unavailable'
        : DateFormat('MMM d, yyyy').format(application.submittedAt!);
    final contactNumber = application.contactNumber.trim().isEmpty
        ? 'Not provided'
        : application.contactNumber.trim();

    return Padding(
      padding: const EdgeInsets.only(top: DmSpace.sm),
      child: AppCard(
        key: ValueKey('guest-application-${application.id}'),
        padding: const EdgeInsets.all(DmSpace.md),
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 1084;
            final identity = Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: kBrandTint,
                  foregroundColor: kMaroon,
                  child: Text(
                    initials(application.fullName),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: DmSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        application.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        application.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            );
            final statusValue = Align(
              alignment: Alignment.centerLeft,
              child: Pill(status, bg: tone.withValues(alpha: .09), fg: tone),
            );
            final contactValue = _ApplicationMeta(
              icon: Icons.call_outlined,
              text: contactNumber,
            );
            final submittedValue = _ApplicationMeta(
              icon: Icons.schedule_outlined,
              text: submittedDate,
            );
            final reviewButton = OutlinedButton.icon(
              onPressed: isOpening ? null : onTap,
              icon: isOpening
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.open_in_new_outlined, size: 14),
              label: Text(isOpening ? 'Opening' : 'Review'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                visualDensity: VisualDensity.compact,
                textStyle:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
            );

            if (wide) {
              return Row(
                children: [
                  Expanded(flex: 3, child: identity),
                  const SizedBox(width: DmSpace.md),
                  Expanded(flex: 2, child: statusValue),
                  const SizedBox(width: DmSpace.md),
                  Expanded(flex: 2, child: contactValue),
                  const SizedBox(width: DmSpace.md),
                  Expanded(flex: 2, child: submittedValue),
                  const SizedBox(width: DmSpace.sm),
                  SizedBox(
                    width: 88,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: reviewButton,
                    ),
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: identity),
                    const SizedBox(width: DmSpace.sm),
                    reviewButton,
                  ],
                ),
                const SizedBox(height: DmSpace.sm),
                Wrap(
                  spacing: DmSpace.lg,
                  runSpacing: DmSpace.sm,
                  children: [
                    _ApplicationLabeledField(
                        label: 'STATUS', child: statusValue),
                    _ApplicationLabeledField(
                        label: 'CONTACT NUMBER', child: contactValue),
                    _ApplicationLabeledField(
                        label: 'SUBMITTED', child: submittedValue),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ApplicationsDirectoryHeader extends StatelessWidget {
  const _ApplicationsDirectoryHeader();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 1108) return const SizedBox.shrink();
          const style = TextStyle(
            color: kTextSecondary,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: .7,
          );
          return Container(
            margin: const EdgeInsets.only(top: DmSpace.sm),
            padding: const EdgeInsets.symmetric(
                horizontal: DmSpace.md, vertical: DmSpace.sm),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: kBorder),
            ),
            child: const Row(
              children: [
                Expanded(flex: 3, child: Text('APPLICANT', style: style)),
                SizedBox(width: DmSpace.md),
                Expanded(flex: 2, child: Text('STATUS', style: style)),
                SizedBox(width: DmSpace.md),
                Expanded(flex: 2, child: Text('CONTACT NUMBER', style: style)),
                SizedBox(width: DmSpace.md),
                Expanded(flex: 2, child: Text('SUBMITTED', style: style)),
                SizedBox(width: DmSpace.sm),
                SizedBox(
                  width: 88,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('ACTIONS', style: style),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class _ApplicationLabeledField extends StatelessWidget {
  final String label;
  final Widget child;

  const _ApplicationLabeledField({required this.label, required this.child});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 190,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: kTextSecondary,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                letterSpacing: .55,
              ),
            ),
            const SizedBox(height: DmSpace.xs),
            child,
          ],
        ),
      );
}

class _ApplicationMeta extends StatelessWidget {
  final IconData icon;
  final String text;
  const _ApplicationMeta({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 15, color: kTextSecondary),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kTextSecondary, fontSize: 12),
            ),
          ),
        ],
      );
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

class _NoMatchingApplications extends StatelessWidget {
  final VoidCallback onClear;
  const _NoMatchingApplications({required this.onClear});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
        child: Column(
          children: [
            const Icon(Icons.search_off_outlined, color: kMaroon, size: 30),
            const SizedBox(height: 10),
            const Text('No applications match these filters',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 4),
            const Text('Try another name or status, or clear the filters.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kTextSecondary, fontSize: 12.5)),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
              label: const Text('Clear filters'),
            ),
          ],
        ),
      );
}

class _ApplicationsLoading extends StatelessWidget {
  const _ApplicationsLoading();

  @override
  Widget build(BuildContext context) => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Loading application review data',
                style: TextStyle(color: kTextSecondary)),
          ],
        ),
      );
}

class _ApplicationDetailsDialog extends StatefulWidget {
  final GuestApplication application;
  final List<Room> rooms;
  final List<Tenant> tenants;
  final List<BedReservation> reservations;
  final bool refreshing;
  const _ApplicationDetailsDialog({
    required this.application,
    required this.rooms,
    required this.tenants,
    required this.reservations,
    this.refreshing = false,
  });

  @override
  State<_ApplicationDetailsDialog> createState() =>
      _ApplicationDetailsDialogState();
}

class _ApplicationDetailsDialogState extends State<_ApplicationDetailsDialog> {
  GuestApplication get application => widget.application;
  List<Room> get rooms => widget.rooms;
  List<Tenant> get tenants => widget.tenants;
  List<BedReservation> get reservations => widget.reservations;
  bool get refreshing => widget.refreshing;
  bool _actionBusy = false;
  bool _applicationApproved = false;
  String? _confirmationEmailStatus;
  String? _confirmationEmailFailureReason;
  bool _confirmationEmailTestOverrideUsed = false;

  Future<void> _runAction(Future<void> Function() action) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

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
        ({
          String tenantId,
          String email,
          bool alreadyConverted,
          String status,
        })>(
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
        final lifecycleNote = result.status == 'pending'
            ? 'Tenant account provisioned as Pending until their scheduled move-in date (early activation is available in Tenants).'
            : 'Move-in confirmed and tenant account provisioned.';
        toast(
            context,
            status == 'complete'
                ? '$lifecycleNote Onboarding is already complete.'
                : '$lifecycleNote Password setup email request submitted; delivery is not confirmed.');
      }
    } catch (_) {
      if (context.mounted) {
        toast(context,
            'Tenant account was provisioned, but the password setup email request failed. Retry it from this application.');
      }
    }
  }

  Future<void> _approve(BuildContext context) async {
    final selection = await showDialog<
        ({String roomId, String bedspaceId, String intendedMoveInDate})>(
      context: context,
      builder: (_) => _ApproveApplicationDialog(
          application: application,
          rooms: rooms,
          tenants: tenants,
          reservations: reservations),
    );
    if (selection == null || !context.mounted) return;
    try {
      final result = await Db.approveGuestApplication(
        applicationId: application.id,
        roomId: selection.roomId,
        bedspaceId: selection.bedspaceId,
        intendedMoveInDate: selection.intendedMoveInDate,
      );
      if (!context.mounted) return;
      final emailStatus = result['confirmationEmailStatus'];
      setState(() {
        _applicationApproved = true;
        _confirmationEmailStatus =
            emailStatus is String ? emailStatus : 'failed';
        _confirmationEmailFailureReason = null;
        _confirmationEmailTestOverrideUsed = result['testOverrideUsed'] == true;
      });
      toast(
          context,
          switch (_confirmationEmailStatus) {
            'sent' when _confirmationEmailTestOverrideUsed =>
              'TEST invitation accepted by the provider for the configured local test inbox. The applicant was not emailed.',
            'sent' =>
              'Application approved. Invitation request accepted by the email provider for ${application.email}; inbox delivery is not confirmed.',
            'not_configured' =>
              'Application approved, but the invitation email service is not configured. No email was sent.',
            'disabled' =>
              'Application approved. Local email delivery is disabled; no email was sent.',
            'blocked' =>
              'Application approved. Email was blocked because the applicant is not in the local test recipient allowlist.',
            _ =>
              'Application approved, but the invitation email could not be sent. Retry sending the invitation.',
          });
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        toast(
            context,
            _guestActionError(error,
                fallback:
                    'Approval could not be completed. Refresh and retry.'));
      }
    } catch (_) {
      if (context.mounted) {
        toast(context, 'Approval failed. Refresh availability and try again.');
      }
    }
  }

  Future<void> _retryConfirmationEmail(BuildContext context,
      {bool resend = false}) async {
    try {
      final result = await Db.retryGuestApplicationConfirmationEmail(
          application.id,
          resend: resend);
      final status = result['status'] as String? ?? 'failed';
      if (!mounted) return;
      if (result['resendUnavailable'] == true) {
        toast(context,
            'The resend could not be submitted from this environment. The previous provider status is unchanged.');
        return;
      }
      setState(() {
        _confirmationEmailStatus = status;
        _confirmationEmailFailureReason = result['failureReason'] as String?;
        _confirmationEmailTestOverrideUsed = result['testOverrideUsed'] == true;
      });
      toast(
          context,
          switch (status) {
            'sent' when _confirmationEmailTestOverrideUsed =>
              'TEST invitation accepted by the provider for the configured local test inbox. The applicant was not emailed.',
            'sent' =>
              'Invitation request accepted by the email provider for ${application.email}; inbox delivery is not confirmed.',
            'pending' ||
            'sending' =>
              'Confirmation email is already being processed.',
            'not_configured' =>
              'Email service is not configured. No email was sent.',
            'disabled' =>
              'Local email delivery is disabled. No email was sent.',
            'blocked' =>
              'Email was blocked because the applicant is not in the local test recipient allowlist.',
            'expired' =>
              'The confirmation deadline has expired; no email was sent.',
            'failed' =>
              _guestInvitationFailureMessage(_confirmationEmailFailureReason),
            _ => 'The invitation email request failed. You can retry it.',
          });
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        toast(
            context,
            _guestActionError(error,
                fallback: 'Could not retry the confirmation email.'));
      }
    } catch (_) {
      if (context.mounted) {
        toast(context, 'Could not retry the confirmation email.');
      }
    }
  }

  Widget _detail(String label, String value) => LayoutBuilder(
        builder: (context, constraints) {
          final labelWidget = Text(label,
              style: const TextStyle(
                  fontSize: 12.5,
                  color: kTextSecondary,
                  fontWeight: FontWeight.w600));
          final valueWidget = Text(value.isEmpty ? 'Not provided' : value,
              style: const TextStyle(
                  fontSize: 13, color: kTextPrimary, height: 1.4));
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: constraints.maxWidth < 520
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      labelWidget,
                      const SizedBox(height: 3),
                      valueWidget,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 170, child: labelWidget),
                      Expanded(child: valueWidget),
                    ],
                  ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final status = _applicationApproved
        ? 'approved_awaiting_confirmation'
        : application.status;
    final confirmationEmailStatus =
        _confirmationEmailStatus ?? application.confirmationEmailStatus;
    final awaitingConfirmation = status == 'approved_awaiting_confirmation';
    final canConvert = status == 'confirmed_awaiting_move_in' ||
        (application.status == 'move_in_confirmed' &&
            application.conversionState == 'failed');
    final statusTone = guestApplicationStatusTone(status);
    return AlertDialog(
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: kBrandTint,
                foregroundColor: kMaroon,
                child: Text(initials(application.fullName)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(application.fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(application.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: kTextSecondary)),
                  ],
                ),
              ),
            ],
          ),
          if (refreshing) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const SizedBox(height: 6),
            const Text('Refreshing confirmation status…',
                style: TextStyle(fontSize: 11, color: kTextSecondary)),
          ],
        ],
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Pill(_guestApplicationStatusText(status),
                  bg: statusTone.withValues(alpha: .09), fg: statusTone),
            ),
            if (awaitingConfirmation) ...[
              const SizedBox(height: 10),
              GuestApplicationEmailStatus(
                status: confirmationEmailStatus,
                email: application.email,
                sentAt: application.confirmationEmailSentAt,
                failureMessage: _guestInvitationFailureMessage(
                    _confirmationEmailFailureReason),
                testOverrideUsed: _confirmationEmailTestOverrideUsed,
                busy: _actionBusy,
                onRetry: () =>
                    _runAction(() => _retryConfirmationEmail(context)),
                onResend: () => _runAction(
                    () => _retryConfirmationEmail(context, resend: true)),
              ),
            ],
            const SizedBox(height: 16),
            const Text('APPLICANT INFORMATION',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10.5,
                    letterSpacing: .55,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            _detail(
                'Submitted',
                application.submittedAt == null
                    ? 'Unavailable'
                    : DateFormat('MMM d, yyyy · h:mm a')
                        .format(application.submittedAt!)),
            _detail('Email', application.email),
            _detail('Contact number', application.contactNumber),
            _detail('Gender', application.gender),
            _detail('Date of birth', application.dateOfBirth),
            _detail('Address', application.address),
            _detail('Province', application.province),
            _detail('City / Municipality', application.city),
            _detail('Barangay', application.barangay),
            _detail('Street / Purok / House number', application.street),
            const Divider(height: 24),
            const Text('ROOM PREFERENCE',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10.5,
                    letterSpacing: .55,
                    fontWeight: FontWeight.w700)),
            _detail('Preferred room', application.preferredRoomNumber),
            _detail('Preferred bunk position', application.preferredPosition),
            if (application.assignedRoomNumber.isNotEmpty) ...[
              const Divider(height: 24),
              const Text('ADMIN ASSIGNMENT',
                  style: TextStyle(
                      color: kTextSecondary,
                      fontSize: 10.5,
                      letterSpacing: .55,
                      fontWeight: FontWeight.w700)),
              _detail('Assigned bedspace',
                  'Room ${application.assignedRoomNumber}, Bunk ${application.assignedBunkNumber ?? '—'} · ${application.assignedPosition}'),
              _detail(
                  'Approved at',
                  application.approvedAt == null
                      ? 'Unavailable'
                      : DateFormat('MMM d, yyyy · h:mm a')
                          .format(application.approvedAt!)),
              _detail(
                  'Confirm by',
                  application.confirmationDeadlineAt == null
                      ? 'Unavailable'
                      : DateFormat('MMM d, yyyy · h:mm a')
                          .format(application.confirmationDeadlineAt!)),
              _detail(
                  'Intended move-in',
                  application.confirmedMoveInDate.isNotEmpty
                      ? application.confirmedMoveInDate
                      : application.intendedMoveInDate),
              _detail(
                  'Applicant confirmed',
                  application.applicantConfirmedAt == null
                      ? 'No'
                      : DateFormat('MMM d, yyyy · h:mm a')
                          .format(application.applicantConfirmedAt!)),
            ],
            const Divider(height: 24),
            const Text('EMERGENCY CONTACT',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10.5,
                    letterSpacing: .55,
                    fontWeight: FontWeight.w700)),
            _detail('Name', application.emergencyName),
            _detail('Relationship', application.emergencyRelationship),
            _detail('Contact number', application.emergencyNumber),
            const Divider(height: 24),
            const Text('RULES & REGULATIONS',
                style: TextStyle(
                    color: kTextSecondary,
                    fontSize: 10.5,
                    letterSpacing: .55,
                    fontWeight: FontWeight.w700)),
            _detail('Accepted', application.acceptedRules ? 'Yes' : 'No'),
            _detail('Version', application.acceptedRulesVersion),
            _detail(
                'Accepted at',
                application.acceptedRulesAt == null
                    ? 'Unavailable'
                    : DateFormat('MMM d, yyyy · h:mm a')
                        .format(application.acceptedRulesAt!)),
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
            onPressed: _actionBusy
                ? null
                : () => _runAction(() => _confirmMoveIn(context)),
            style: FilledButton.styleFrom(backgroundColor: kMaroon),
            icon: _actionBusy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.meeting_room_outlined),
            label: Text(_actionBusy ? 'Working…' : 'Confirm actual move-in'),
          ),
        if (application.status == 'pending' && !_applicationApproved)
          FilledButton.icon(
            onPressed:
                _actionBusy ? null : () => _runAction(() => _approve(context)),
            style: FilledButton.styleFrom(backgroundColor: kMaroon),
            icon: _actionBusy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.check_circle_outline),
            label: Text(
                _actionBusy ? 'Processing…' : 'Approve and assign bedspace'),
          ),
        if (application.status == 'converted' &&
            application.convertedTenantId != null &&
            application.onboardingStatus != 'complete')
          TextButton.icon(
            onPressed: _actionBusy
                ? null
                : () => _runAction(() async {
                      try {
                        final status =
                            await TenantOnboardingService.initiateEmail(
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
                    }),
            icon: const Icon(Icons.mark_email_unread_outlined),
            label: Text(switch (application.onboardingStatus) {
              'email_failed' => 'Retry password setup email',
              'email_sent' => 'Resend password setup email',
              _ => 'Send password setup email',
            }),
          ),
      ],
      actionsAlignment: MainAxisAlignment.end,
      actionsOverflowAlignment: OverflowBarAlignment.end,
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: 6,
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

class _ApproveApplicationDialog extends StatefulWidget {
  final GuestApplication application;
  final List<Room> rooms;
  final List<Tenant> tenants;
  final List<BedReservation> reservations;
  const _ApproveApplicationDialog(
      {required this.application,
      required this.rooms,
      required this.tenants,
      required this.reservations});

  @override
  State<_ApproveApplicationDialog> createState() =>
      _ApproveApplicationDialogState();
}

class _ApproveApplicationDialogState extends State<_ApproveApplicationDialog> {
  String? _roomId;
  String? _bedspaceId;
  String? _autoSelectedForRoomId;
  late DateTime _intendedMoveInDate;

  @override
  void initState() {
    super.initState();
    _intendedMoveInDate = GuestMoveInPolicy.manilaToday;
    final preferredId = widget.application.preferredRoomId.trim();
    if (preferredId.isNotEmpty &&
        widget.rooms
            .any((r) => r.id == preferredId && r.status == 'available')) {
      _roomId = preferredId;
    }
  }

  Room? get _room {
    for (final room in widget.rooms) {
      if (room.id == _roomId) return room;
    }
    return null;
  }

  String _roomLabel(Room room) {
    final number = room.roomNumber.trim();
    return number.toLowerCase().startsWith('room') ? number : 'Room $number';
  }

  String _positionLabel(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'upper') return 'Upper';
    if (lower == 'lower') return 'Lower';
    return raw.trim();
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    final prefRoom = widget.application.preferredRoomNumber.trim();
    final prefPos = _positionLabel(widget.application.preferredPosition);
    final hasPreference = prefRoom.isNotEmpty || prefPos.isNotEmpty;

    return AlertDialog(
      scrollable: true,
      title: const Text('Approve application'),
      content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                'Approval claims one bedspace and starts a seven-day applicant confirmation window. The applicant can choose their move-in date within that window. Approval does not activate a tenant or start billing.'),
            if (hasPreference) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: kBrandTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kMaroon.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.bookmark_added_outlined,
                        size: 18, color: kMaroon),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'APPLICANT PREFERENCE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: kMaroonDark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (prefRoom.isNotEmpty)
                                prefRoom.toLowerCase().startsWith('room')
                                    ? prefRoom
                                    : 'Room $prefRoom',
                              if (prefPos.isNotEmpty) prefPos,
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: kTextPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    'Suggested move-in: ${DateFormat('MMM d, yyyy').format(_intendedMoveInDate)}')),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: _intendedMoveInDate,
                      firstDate: GuestMoveInPolicy.manilaToday,
                      lastDate: GuestMoveInPolicy.latestScheduledMoveInDate,
                    );
                    if (date != null && mounted) {
                      setState(() => _intendedMoveInDate = date);
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label:
                      const Text('Set suggested date (today through 7 days)'),
                )),
            DropdownButtonFormField<String>(
              initialValue: _roomId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Assign room'),
              items: [
                for (final item
                    in widget.rooms.where((item) => item.status == 'available'))
                  DropdownMenuItem(
                      value: item.id,
                      child: Text(
                        item.id == widget.application.preferredRoomId
                            ? '${_roomLabel(item)} (Preferred)'
                            : _roomLabel(item),
                        overflow: TextOverflow.ellipsis,
                      ))
              ],
              onChanged: (value) => setState(() {
                _roomId = value;
                _bedspaceId = null;
                _autoSelectedForRoomId = null;
              }),
            ),
            if (room != null)
              StreamBuilder<List<Bedspace>>(
                stream: Db.roomBedspaces(room.id),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Text('Could not load bedspace inventory.');
                  }
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final inventory = snapshot.data!;
                  final occupancy = calculateRoomBedspaceOccupancy(
                      room: room,
                      tenants: widget.tenants,
                      reservations: widget.reservations,
                      inventory: inventory);
                  final available = occupancy.inventoryInitialized &&
                          occupancy.needsReview == 0
                      ? occupancy.bedspaces
                          .where((space) =>
                              space.status == BedspaceStatus.available)
                          .toList()
                      : <Bedspace>[];
                  final preferredPosLower =
                      widget.application.preferredPosition.trim().toLowerCase();
                  if (_bedspaceId == null &&
                      _autoSelectedForRoomId != room.id &&
                      available.isNotEmpty) {
                    final matching = available
                        .where(
                            (space) => space.position.name == preferredPosLower)
                        .firstOrNull;
                    final target = matching ?? available.first;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _roomId != room.id) return;
                      if (_bedspaceId == null &&
                          _autoSelectedForRoomId != room.id) {
                        setState(() {
                          _bedspaceId = target.id;
                          _autoSelectedForRoomId = room.id;
                        });
                      }
                    });
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('bedspace-${room.id}-$_bedspaceId'),
                      initialValue:
                          available.any((space) => space.id == _bedspaceId)
                              ? _bedspaceId
                              : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: 'Specific bunk and position',
                          helperText: occupancy.inventoryInitialized
                              ? 'Preselected from applicant preference when available.'
                              : 'Bedspace inventory is not initialized or needs review.'),
                      items: [
                        for (final space in available)
                          DropdownMenuItem(
                              value: space.id,
                              child: Text(
                                space.position.name == preferredPosLower
                                    ? 'Bunk ${space.bunkNumber} · ${space.position.name} (Preferred)'
                                    : 'Bunk ${space.bunkNumber} · ${space.position.name}',
                                overflow: TextOverflow.ellipsis,
                              ))
                      ],
                      onChanged: (value) => setState(() => _bedspaceId = value),
                    ),
                  );
                },
              ),
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: room != null && _bedspaceId != null
                ? () => Navigator.pop(context, (
                      roomId: room.id,
                      bedspaceId: _bedspaceId!,
                      intendedMoveInDate:
                          GuestMoveInPolicy.dateOnly(_intendedMoveInDate)
                    ))
                : null,
            child: const Text('Approve and claim')),
      ],
    );
  }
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
    _roomId = widget.application.assignedRoomId.isEmpty
        ? null
        : widget.application.assignedRoomId;
    _bedNumber = widget.application.assignedBedNumber.isEmpty
        ? null
        : widget.application.assignedBedNumber;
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
      (widget.application.assignedBedNumber.isNotEmpty
          ? _bedNumber == widget.application.assignedBedNumber
          : _freeBeds.contains(_bedNumber)) &&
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
          'You are confirming that ${widget.application.fullName} has actually moved into Room ${_room!.roomNumber}, Bed $_bedNumber. '
          'If their move-in date is today or in the past, their tenant account will be activated immediately. '
          'If the move-in date is in the future, their account will be created as Pending and activated automatically on that date — or you can activate it early from the Tenants page.',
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
              'unauthenticated' => 'Please sign in again to continue.',
              'permission-denied' => 'Your Admin access could not be verified.',
              'internal' ||
              'unknown' =>
                'Tenant account setup failed. The application can be retried.',
              _ => e.message ??
                  'Tenant account setup failed. The application can be retried.',
            });
        if (kDebugMode) {
          debugPrint('Guest application conversion failed (${e.code}).');
        }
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
      scrollable: true,
      title: const Text('Confirm actual move-in'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                  'This Admin action immediately provisions and activates ${widget.application.fullName} as a tenant. The application’s scheduled move-in date is informational and does not activate the account automatically.',
                  style: const TextStyle(color: Colors.black54)),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              readOnly: widget.application.assignedBedNumber.isNotEmpty,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                  labelText: 'Tenant sign-in email',
                  helperText:
                      'This Admin action immediately provisions and activates the tenant. A password setup email request follows; delivery is not guaranteed. Use the actual move-in date.'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: availableRooms.any((room) => room.id == _roomId)
                  ? _roomId
                  : null,
              decoration: const InputDecoration(labelText: 'Room'),
              items: [
                for (final room in availableRooms.where((room) =>
                    widget.application.assignedRoomId.isEmpty ||
                    room.id == widget.application.assignedRoomId))
                  DropdownMenuItem(
                    value: room.id,
                    child: Text('${room.roomNumber} (${room.capacity} beds)'),
                  ),
              ],
              onChanged: _busy || widget.application.assignedRoomId.isNotEmpty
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
                for (final bed
                    in (widget.application.assignedBedNumber.isNotEmpty
                        ? [widget.application.assignedBedNumber]
                        : beds))
                  DropdownMenuItem(value: bed, child: Text('Bed $bed')),
              ],
              onChanged:
                  _busy || widget.application.assignedBedNumber.isNotEmpty
                      ? null
                      : (value) => setState(() => _bedNumber = value),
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

Color guestApplicationStatusTone(String status) => switch (status) {
      'converted' => kSuccess,
      'pending' => kWarning,
      'approved_awaiting_confirmation' => kMaroon,
      'confirmed_awaiting_move_in' || 'move_in_confirmed' => kInfo,
      'expired' => kTextSecondary,
      _ => kError,
    };

String _guestApplicationStatusText(String status) => switch (status) {
      'pending' => 'Pending',
      'approved_awaiting_confirmation' => 'Awaiting confirmation',
      'confirmed_awaiting_move_in' => 'Move-in confirmed',
      'move_in_confirmed' => 'Move-in confirmed',
      'converted' => 'Converted to tenant',
      'expired' => 'Expired',
      'rejected' => 'Rejected',
      'cancelled' => 'Cancelled',
      _ => status,
    };
