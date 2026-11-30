import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models.dart';
import '../core/services/auth_service.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';

class StaffHome extends StatelessWidget {
  final AppUser user;
  const StaffHome({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final staffId = user.staffId;
    if (staffId == null || staffId.isEmpty) {
      return const Scaffold(
          body: Center(
              child: Text(
                  'Staff account is not linked. Contact the dorm administrator.')));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff Maintenance'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: AuthService.signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          const _StaffAnnouncements(),
          Expanded(
            child: StreamBuilder<List<Maintenance>>(
              stream: Db.assignedMaintenance(staffId),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                      child: Text(
                          'Could not load your assigned jobs. Check your connection or contact the administrator.'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final jobs = snapshot.data!
                    .where((job) => job.status != 'resolved')
                    .toList();
                if (jobs.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.task_alt, size: 48, color: Colors.black38),
                        SizedBox(height: 12),
                        Text('No active jobs assigned to you.',
                            textAlign: TextAlign.center),
                      ]),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: jobs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _JobCard(job: jobs[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StaffAnnouncements extends StatelessWidget {
  const _StaffAnnouncements();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Announcement>>(
        stream: Db.publicAnnouncements(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                  'Announcements could not load. Check your connection and try again.'),
            );
          }
          if (!snapshot.hasData) {
            return const SizedBox.shrink();
          }
          if (snapshot.data!.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No dorm announcements right now.'),
            );
          }
          final announcements = snapshot.data!.take(2).toList();
          return Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 180),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Dorm Announcements',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    itemCount: announcements.length,
                    itemBuilder: (context, index) {
                      final announcement = announcements[index];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(announcement.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(announcement.message,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class _JobCard extends StatefulWidget {
  final Maintenance job;
  const _JobCard({required this.job});

  @override
  State<_JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<_JobCard> {
  bool _busy = false;

  Maintenance get job => widget.job;

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _message(success);
    } catch (error) {
      if (mounted) {
        _message(_friendlyActionError(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyActionError(Object error) {
    if (error is FirebaseFunctionsException) {
      return switch (error.code) {
        'permission-denied' => 'You are not authorized to update this job.',
        'not-found' => 'This job is no longer available. Refresh your list.',
        'failed-precondition' =>
          'This job has changed and can no longer be updated in this state. Refresh your list.',
        'unavailable' ||
        'deadline-exceeded' =>
          'The service is temporarily unavailable. Check your connection and try again.',
        _ => 'Could not update this job. Check your connection and try again.',
      };
    }
    return 'Could not update this job. Check your connection and try again.';
  }

  void _message(String value, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(value),
      backgroundColor: error ? Colors.red.shade700 : null,
    ));
  }

  Future<void> _start() => _run(
        () => Db.startAssignedMaintenance(job.id),
        'Work marked In Progress.',
      );

  Future<void> _submit() async {
    final form = await showDialog<_CompletionForm>(
      context: context,
      builder: (_) => const _CompletionDialog(),
    );
    if (form == null) return;
    await _run(() async {
      final photoUrl = await CloudinaryService.uploadImage(
        form.bytes,
        folder: 'dormease/maintenance/completion',
        filename: form.filename,
      );
      await Db.submitMaintenanceCompletion(
        jobId: job.id,
        notes: form.notes,
        photoUrl: photoUrl,
      );
    }, 'Work submitted to Admin for verification.');
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.build_outlined),
        title: Text('${job.ticket} · Room ${job.roomNumber}'),
        subtitle: Text(
            '${job.category} · ${job.statusLabel}${job.priority == 'urgent' ? ' · Urgent' : ''}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(job.description),
          const SizedBox(height: 8),
          Text('Reported by ${job.tenantName}'),
          if (job.createdAt != null) Text('Submitted ${_date(job.createdAt!)}'),
          if (job.photoUrl != null && job.photoUrl!.isNotEmpty)
            TextButton.icon(
              onPressed: () =>
                  _showPhoto(job.photoUrl!, 'Original report photo'),
              icon: const Icon(Icons.image_outlined),
              label: const Text('View original report photo'),
            ),
          if (job.adminFeedback?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text('Admin feedback',
                style: Theme.of(context).textTheme.titleSmall),
            Text(job.adminFeedback!),
          ],
          if (job.status == 'pending_admin_verification') ...[
            const SizedBox(height: 8),
            Text('Completion notes',
                style: Theme.of(context).textTheme.titleSmall),
            Text(job.completionNotes ?? ''),
            if (job.completionPhotoUrl?.isNotEmpty == true)
              TextButton.icon(
                onPressed: () =>
                    _showPhoto(job.completionPhotoUrl!, 'Completion proof'),
                icon: const Icon(Icons.verified_outlined),
                label: const Text('View submitted proof'),
              ),
            const Text('Submitted to Admin for verification.'),
          ],
          if (job.status == 'assigned' || job.status == 'correction_requested')
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : _start,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start Work'),
              ),
            ),
          if (job.status == 'in_progress')
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_outlined),
                label: Text(_busy ? 'Submitting…' : 'Submit Completed Work'),
              ),
            ),
        ],
      ),
    );
  }

  void _showPhoto(String url, String title) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 520),
          child: Image.network(url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  const Text('Photo could not be loaded.')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'))
        ],
      ),
    );
  }

  String _date(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

class _CompletionForm {
  final String notes, filename;
  final Uint8List bytes;
  const _CompletionForm(this.notes, this.filename, this.bytes);
}

class _CompletionDialog extends StatefulWidget {
  const _CompletionDialog();

  @override
  State<_CompletionDialog> createState() => _CompletionDialogState();
}

class _CompletionDialogState extends State<_CompletionDialog> {
  final _notes = TextEditingController();
  Uint8List? _photo;
  String? _filename;
  bool _busy = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 82);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _photo = bytes;
      _filename = picked.name.isEmpty ? 'maintenance-proof.jpg' : picked.name;
    });
  }

  void _submit() {
    if (_notes.text.trim().isEmpty || _photo == null) return;
    setState(() => _busy = true);
    Navigator.pop(
        context, _CompletionForm(_notes.text.trim(), _filename!, _photo!));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Submit completed work'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _notes,
              onChanged: (_) => setState(() {}),
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Completion notes',
                hintText: 'Describe the repair completed',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickPhoto,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(_photo == null
                  ? 'Add required proof photo'
                  : 'Proof photo selected'),
            ),
            if (_photo != null) ...[
              const SizedBox(height: 8),
              Image.memory(_photo!, height: 120, fit: BoxFit.cover),
            ],
            if (_notes.text.trim().isEmpty || _photo == null)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Notes and one proof photo are required.',
                    style: TextStyle(fontSize: 12)),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: !_busy && _notes.text.trim().isNotEmpty && _photo != null
                ? _submit
                : null,
            child: const Text('Submit to Admin'),
          ),
        ],
      );
}
