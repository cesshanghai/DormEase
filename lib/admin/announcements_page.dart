import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/services/cloudinary_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_widgets.dart';

const _kBorder = Color(0xFFE5E5E5);
const _kFieldFill = Color(0xFFF4F4F4);
const _kPinkBg = Color(0xFFFFE4EA);
const _kPink = Color(0xFFE11D48);
const _kRadio = Color(0xFF9F1D45);

/// Longer label for the delete preview, e.g. "Public · Everyone".
String _audienceDetail(String a) => switch (a) {
      'tenants' => 'Private · Tenants only',
      'guests' => 'Guests only · Room portal',
      'public' => 'Public · Everyone',
      _ => 'Audience not set · Hidden from non-Admins',
    };

String _audienceLabel(String a) => switch (a) {
      'tenants' => 'Private',
      'guests' => 'Guests only',
      'public' => 'Public',
      _ => 'Unspecified',
    };

class AnnouncementsPage extends StatefulWidget {
  const AnnouncementsPage({super.key});

  @override
  State<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends State<AnnouncementsPage> {
  final _searchController = TextEditingController();
  String _search = '';
  String _audienceFilter = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Announcement>>(
      stream: Db.allAnnouncements(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: const AppCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, color: kError, size: 28),
                    SizedBox(height: 10),
                    Text('Announcements unavailable',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    SizedBox(height: 5),
                    Text('We could not load announcements right now.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kTextSecondary)),
                  ],
                ),
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          );
        }
        final allAnnouncements = snap.data!;
        final query = _search.trim().toLowerCase();
        final list = allAnnouncements.where((announcement) {
          final audienceMatches = _audienceFilter == 'all' ||
              announcement.audience == _audienceFilter;
          final queryMatches = query.isEmpty ||
              announcement.title.toLowerCase().contains(query) ||
              announcement.message.toLowerCase().contains(query);
          return audienceMatches && queryMatches;
        }).toList();
        return ListView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 16 : 24,
          ),
          children: [
            PageHero(
              eyebrow: 'Resident Communications',
              title: 'Announcements',
              subtitle:
                  'Share updates with residents or room-portal visitors. Choose an audience for each post.',
              action: HeroButton(
                  label: 'Post',
                  icon: Icons.add,
                  onPressed: () => _add(context)),
            ),
            if (allAnnouncements.isNotEmpty ||
                _search.isNotEmpty ||
                _audienceFilter != 'all') ...[
              _toolbar(),
              const SizedBox(height: 16),
            ],
            if (allAnnouncements.isEmpty)
              _emptyState(
                icon: Icons.campaign_outlined,
                title: 'No announcements yet',
                message:
                    'Create an announcement to share an update with its selected audience.',
              )
            else if (list.isEmpty)
              _emptyState(
                icon: Icons.search_off_outlined,
                title: 'No matching announcements',
                message: 'Try another search or audience filter.',
                action: TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Clear filters'),
                ),
              ),
            for (final a in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _announcementCard(context, a),
              ),
          ],
        );
      },
    );
  }

  Widget _toolbar() => AppCard(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < 620;
          final search = TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _search = value),
            decoration: InputDecoration(
              hintText: 'Search announcements',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _search = '');
                      },
                      icon: const Icon(Icons.close),
                    ),
              isDense: true,
            ),
          );
          final audience = DropdownButtonFormField<String>(
            initialValue: _audienceFilter,
            decoration: const InputDecoration(
              labelText: 'Audience',
              prefixIcon: Icon(Icons.groups_outlined),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('All audiences')),
              DropdownMenuItem(value: 'public', child: Text('Public')),
              DropdownMenuItem(value: 'tenants', child: Text('Private')),
              DropdownMenuItem(value: 'guests', child: Text('Guests only')),
            ],
            onChanged: (value) =>
                setState(() => _audienceFilter = value ?? 'all'),
          );

          if (narrow) {
            return Column(
              children: [
                search,
                const SizedBox(height: 12),
                audience,
                if (_search.isNotEmpty || _audienceFilter != 'all') ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                      label: const Text('Clear filters'),
                    ),
                  ),
                ],
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: search),
              const SizedBox(width: 12),
              SizedBox(width: 230, child: audience),
              if (_search.isNotEmpty || _audienceFilter != 'all')
                TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                  label: const Text('Clear'),
                ),
            ],
          );
        }),
      );

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _search = '';
      _audienceFilter = 'all';
    });
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String message,
    Widget? action,
  }) =>
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        child: Column(
          children: [
            Icon(icon, size: 30, color: kTextSecondary),
            const SizedBox(height: 10),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary, height: 1.4)),
            if (action != null) ...[const SizedBox(height: 8), action],
          ],
        ),
      );

  Widget _announcementCard(BuildContext context, Announcement a) => AppCard(
        padding: const EdgeInsets.all(18),
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < 620;
          final actions = Wrap(
            spacing: 4,
            children: [
              ActionIcon(
                icon: Icons.edit_outlined,
                tooltip: 'Edit',
                onPressed: () => _edit(context, a),
              ),
              ActionIcon(
                icon: Icons.delete_outline,
                tooltip: 'Delete',
                color: kError,
                onPressed: () => _delete(context, a),
              ),
            ],
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(a.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                  Pill(_audienceLabel(a.audience), bg: _kPinkBg, fg: kMaroon),
                ],
              ),
              if (a.postedAt != null) ...[
                const SizedBox(height: 5),
                Text('Posted ${fmtDate(a.postedAt!)}',
                    style:
                        const TextStyle(fontSize: 12, color: kTextSecondary)),
              ],
              const SizedBox(height: 10),
              Text(a.message, style: const TextStyle(height: 1.45)),
              if (a.imageUrl != null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showImageDialog(context, a.title, a.imageUrl),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 176,
                        height: 100,
                        child: Image.network(
                          a.imageUrl!,
                          fit: BoxFit.cover,
                          loadingBuilder: (_, child, progress) =>
                              progress == null
                                  ? child
                                  : const ColoredBox(
                                      color: kBrandTint,
                                      child: Center(
                                        child: SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        ),
                                      ),
                                    ),
                          errorBuilder: (_, __, ___) => const ColoredBox(
                            color: kBrandTint,
                            child: Center(
                              child: Icon(Icons.broken_image_outlined,
                                  color: kTextSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );

          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                details,
                const Divider(height: 20),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: details),
              const SizedBox(width: 12),
              actions,
            ],
          );
        }),
      );

  Future<void> _delete(BuildContext context, Announcement a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteAnnouncementDialog(announcement: a),
    );
    if (ok != true) return;
    try {
      await Db.deleteAnnouncement(a.id);
      if (context.mounted) toast(context, 'Announcement deleted.');
    } catch (_) {
      if (context.mounted) {
        toast(context, 'Could not delete the announcement.');
      }
    }
  }

  Future<void> _add(BuildContext context) async {
    final posted = await showDialog<bool>(
        context: context, builder: (_) => const _PostAnnouncementDialog());
    if (posted == true && context.mounted) {
      toast(context, 'Announcement posted.');
    }
  }

  Future<void> _edit(BuildContext context, Announcement announcement) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PostAnnouncementDialog(announcement: announcement),
    );
    if (saved == true && context.mounted) {
      toast(context, 'Announcement updated.');
    }
  }
}

// ════════════════════════════════════════════════════════════════════
//  CREATE NEW ANNOUNCEMENT
// ════════════════════════════════════════════════════════════════════

class _PostAnnouncementDialog extends StatefulWidget {
  final Announcement? announcement;
  const _PostAnnouncementDialog({this.announcement});

  @override
  State<_PostAnnouncementDialog> createState() =>
      _PostAnnouncementDialogState();
}

class _PostAnnouncementDialogState extends State<_PostAnnouncementDialog> {
  static const _options = [
    (
      'public',
      Icons.public,
      'Public',
      'Shown to everyone: guests on the room portal and logged-in tenants.'
    ),
    (
      'tenants',
      Icons.lock_outline,
      'Private',
      'Shown only to logged-in tenants. Guests will not see it.'
    ),
    (
      'guests',
      Icons.person_outline,
      'Guests only',
      'Shown only to visitors who are not logged in (room portal).'
    ),
  ];

  final _title = TextEditingController();
  final _message = TextEditingController();
  String _audience = 'public';
  Uint8List? _imageBytes;
  String? _imageName;
  String? _imageUrl;
  bool _removeImage = false;
  String? _titleError, _messageError, _error;
  bool _busy = false;

  bool get _editing => widget.announcement != null;

  @override
  void initState() {
    super.initState();
    final a = widget.announcement;
    if (a != null) {
      _title.text = a.title;
      _message.text = a.message;
      _audience =
          _options.any((option) => option.$1 == a.audience) ? a.audience : '';
      _imageUrl = a.imageUrl;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    if (_busy) return;
    final title = _title.text.trim();
    final message = _message.text.trim();
    setState(() {
      _titleError = title.isEmpty
          ? 'Title is required.'
          : title.length > 120
              ? 'Title must be 120 characters or fewer.'
              : null;
      _messageError = message.isEmpty
          ? 'Message is required.'
          : message.length > 10000
              ? 'Message must be 10,000 characters or fewer.'
              : null;
      _error = null;
    });
    if (_titleError != null || _messageError != null) return;
    if (!_options.any((option) => option.$1 == _audience)) {
      setState(() => _error =
          'This announcement has no valid audience. Choose who can see it before saving.');
      return;
    }

    setState(() => _busy = true);
    try {
      var imageUrl = _removeImage ? null : _imageUrl;
      if (_imageBytes != null) {
        imageUrl = await CloudinaryService.uploadImage(
          _imageBytes!,
          folder: 'dormease/announcements',
          filename: _imageName ?? 'announcement.jpg',
        );
      }
      if (_editing) {
        await Db.updateAnnouncement(widget.announcement!.id, title, message,
            audience: _audience, imageUrl: imageUrl);
      } else {
        await Db.addAnnouncement(title, message,
            audience: _audience, imageUrl: imageUrl);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not ${_editing ? 'update' : 'post'} the announcement. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickImage() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (file == null || !mounted) return;
      final name = file.name.toLowerCase();
      if (!(name.endsWith('.jpg') ||
          name.endsWith('.jpeg') ||
          name.endsWith('.png') ||
          name.endsWith('.webp'))) {
        setState(() => _error = 'Choose a JPG, PNG, or WebP image.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        setState(() => _error = bytes.isEmpty
            ? 'The selected image is empty.'
            : 'Choose an image no larger than 5 MB.');
        return;
      }
      setState(() {
        _imageBytes = bytes;
        _imageName = file.name;
        _imageUrl = null;
        _removeImage = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the selected image.');
      }
    }
  }

  Widget _imagePreview() {
    final hasImage = _imageBytes != null || _imageUrl != null;
    if (!hasImage) {
      return const Text('No image attached.',
          style: TextStyle(color: Colors.black54));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: double.infinity,
            height: 170,
            child: _imageBytes != null
                ? Image.memory(_imageBytes!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _brokenImage())
                : Image.network(_imageUrl!,
                    fit: BoxFit.cover,
                    loadingBuilder: (_, child, progress) => progress == null
                        ? child
                        : const Center(child: CircularProgressIndicator()),
                    errorBuilder: (_, __, ___) => _brokenImage()),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _imageBytes = null;
                      _imageName = null;
                      _imageUrl = null;
                      _removeImage = true;
                    }),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remove image'),
          ),
        ),
      ],
    );
  }

  Widget _brokenImage() => const ColoredBox(
        color: Color(0xFFF4F4F4),
        child: Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.black45)),
      );

  InputDecoration _deco(String hint, String? error) {
    OutlineInputBorder b(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Colors.black38, fontSize: 14),
      errorText: error,
      filled: true,
      fillColor: _kFieldFill,
      contentPadding: const EdgeInsets.all(14),
      border: b(Colors.transparent, 0),
      enabledBorder: b(Colors.transparent, 0),
      focusedBorder: b(kMaroon, 1.4),
      errorBorder: b(Colors.red, 1),
      focusedErrorBorder: b(Colors.red, 1.4),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text.rich(TextSpan(
          text: text,
          style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: Color(0xFF1A1A1A)),
          children: const [
            TextSpan(text: ' *', style: TextStyle(color: _kPink))
          ],
        )),
      );

  Widget _optionCard((String, IconData, String, String) o) {
    final selected = _audience == o.$1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _audience = o.$1),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFFF5F7) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? const Color(0xFFE59AAE) : _kBorder,
                width: selected ? 1.3 : 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 16,
                height: 16,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: selected ? _kRadio : Colors.black38, width: 1.5),
                ),
                child: selected
                    ? Center(
                        child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                                color: _kRadio, shape: BoxShape.circle)))
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(o.$2, size: 15, color: Colors.black87),
                        const SizedBox(width: 6),
                        Text(o.$3,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 14)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(o.$4,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54, height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 22, 28, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: _kPinkBg,
                        borderRadius: BorderRadius.circular(20)),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.campaign_outlined, size: 13, color: _kPink),
                        SizedBox(width: 5),
                        Text('COMMUNITY NOTICE',
                            style: TextStyle(
                                color: _kPink,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4)),
                      ],
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: _busy ? null : () => Navigator.pop(context, false),
                    child: const Padding(
                        padding: EdgeInsets.all(4),
                        child:
                            Icon(Icons.close, size: 18, color: Colors.black45)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(_editing ? 'Edit Announcement' : 'Create New Announcement',
                  style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1A1A1A))),
              const SizedBox(height: 20),
              _label('Announcement Title'),
              TextField(
                controller: _title,
                textInputAction: TextInputAction.next,
                decoration: _deco(
                    'e.g., Scheduled Generator Testing & Elevator Maintenance',
                    _titleError),
              ),
              const SizedBox(height: 18),
              _label('Message Body'),
              TextField(
                controller: _message,
                minLines: 5,
                maxLines: 8,
                decoration: _deco(
                  'Provide clear details including dates, affected rooms or floors, and emergency instructions for boarders...',
                  _messageError,
                ),
              ),
              const SizedBox(height: 18),
              _label('Announcement Image (optional)'),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickImage,
                icon: const Icon(Icons.image_outlined),
                label: Text(_imageBytes == null
                    ? 'Choose image'
                    : 'Choose another image'),
              ),
              const SizedBox(height: 8),
              _imagePreview(),
              if (_busy) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
                const SizedBox(height: 4),
                Text(
                    _imageBytes == null
                        ? 'Saving announcement…'
                        : 'Uploading image and saving…',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
              const SizedBox(height: 18),
              _label('Who can see this?'),
              if (_audience.isEmpty) ...[
                const Text(
                  'This legacy announcement has no valid audience and is hidden from tenants and visitors. Select an audience to save it.',
                  style: TextStyle(color: Colors.deepOrange, fontSize: 12),
                ),
                const SizedBox(height: 10),
              ],
              for (final o in _options) _optionCard(o),
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(_error!,
                    style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed:
                        _busy ? null : () => Navigator.pop(context, false),
                    child: const Text('Cancel',
                        style: TextStyle(color: Colors.black54)),
                  ),
                  SizedBox(
                    height: 44,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _post,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.send_outlined, size: 16),
                      label:
                          Text(_editing ? 'Save Changes' : 'Post Announcement'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
//  DELETE ANNOUNCEMENT
// ════════════════════════════════════════════════════════════════════

class _DeleteAnnouncementDialog extends StatelessWidget {
  final Announcement announcement;
  const _DeleteAnnouncementDialog({required this.announcement});

  @override
  Widget build(BuildContext context) {
    final a = announcement;
    final when = a.postedAt == null
        ? null
        : DateFormat('MMMM d, y · h:mm a').format(a.postedAt!);

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                    color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                child: const Icon(Icons.error_outline,
                    color: Color(0xFFC00000), size: 28),
              ),
              const SizedBox(height: 16),
              const Text('Delete this announcement?',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAFAFA),
                  border: Border.all(color: _kBorder),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 14)),
                    if (when != null) ...[
                      const SizedBox(height: 2),
                      Text(when,
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.black45)),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                          color: const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(20)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.public,
                              size: 12, color: Color(0xFF0284C7)),
                          const SizedBox(width: 4),
                          Text(_audienceDetail(a.audience),
                              style: const TextStyle(
                                  fontSize: 11.5, color: Color(0xFF0284C7))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                  'It will be removed from both the guest room portal and every tenant dashboard right away. Anyone who has not read it yet will no longer see it. This cannot be undone.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Colors.black54, fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: const Color(0xFFF4F4F5),
                        foregroundColor: Colors.black87,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: const Color(0xFFC00000),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
