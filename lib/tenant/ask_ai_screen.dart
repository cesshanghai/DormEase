import 'dart:async';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import 'ask_ai_service.dart';

class _Msg {
  final String text;
  final bool mine;
  const _Msg(this.text, {required this.mine});
}

/// "Ask AI" tab: a small chat assistant for the resident.
class AskAiScreen extends StatefulWidget {
  final AppUser user;
  final Tenant? tenant;
  final List<Bill> bills;
  final bool billingDataUnavailable;

  /// Space under the input row. The Report button sticks up above the bottom bar, so the
  /// shell passes a bigger gap when the bar is showing and a small one while typing.
  final double bottomGap;
  const AskAiScreen(
      {super.key,
      required this.user,
      required this.tenant,
      required this.bills,
      this.billingDataUnavailable = false,
      this.bottomGap = 36});

  @override
  State<AskAiScreen> createState() => _AskAiScreenState();
}

class _AskAiScreenState extends State<AskAiScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _messages = [];
  final AskAiSession _session = AskAiSession();
  late Stream<List<Maintenance>> _maintenanceStream;
  late Stream<List<Announcement>> _announcementsStream;
  Stream<Room?>? _roomStream;
  List<Maintenance> _maintenance = const [];
  List<Announcement> _announcements = const [];
  Room? _room;
  bool _maintenanceLoading = true;
  bool _announcementsLoading = true;
  bool _roomLoading = false;
  bool _maintenanceUnavailable = false;
  bool _announcementsUnavailable = false;
  bool _roomUnavailable = false;
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _maintenanceStream = Db.tenantMaintenance(widget.user.uid);
    _announcementsStream = Db.announcements();
    _roomStream = _streamForTenant(widget.tenant);
    _roomLoading = _roomStream != null;
    _messages.add(_Msg(
        'Hi ${widget.user.firstName}! I\'m your DormEase assistant. Ask me about your rent, payment status, room, dorm rules, or maintenance.',
        mine: false));
  }

  Stream<Room?>? _streamForTenant(Tenant? tenant) {
    final id = tenant?.roomId?.trim();
    return id == null || id.isEmpty ? null : Db.room(id);
  }

  @override
  void didUpdateWidget(covariant AskAiScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      // A new authenticated account must not inherit another user's chat context.
      _session.reset();
      _maintenanceStream = Db.tenantMaintenance(widget.user.uid);
      _announcementsStream = Db.announcements();
      _messages
        ..clear()
        ..add(_Msg(
          'Hi ${widget.user.firstName}! I\'m your DormEase assistant. Ask me about your rent, payment status, room, dorm rules, or maintenance.',
          mine: false,
        ));
      _maintenance = const [];
      _announcements = const [];
      _maintenanceLoading = true;
      _announcementsLoading = true;
    }
    if (oldWidget.tenant?.roomId != widget.tenant?.roomId ||
        oldWidget.user.uid != widget.user.uid) {
      _roomStream = _streamForTenant(widget.tenant);
      _room = null;
      _roomUnavailable = false;
      _roomLoading = _roomStream != null;
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _typing) return;
    _input.clear();
    setState(() {
      _messages.add(_Msg(text, mine: true));
      _typing = true;
    });
    _toEnd();

    // Yield one frame for the sending indicator without adding artificial latency.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final reply = _session.answer(text,
        user: widget.user,
        tenant: widget.tenant,
        room: _room,
        bills: widget.bills,
        maintenance: _maintenance,
        announcements: _announcements,
        billingDataUnavailable: widget.billingDataUnavailable,
        roomDataUnavailable: _roomUnavailable,
        roomDataLoading: _roomLoading,
        maintenanceDataUnavailable: _maintenanceUnavailable,
        maintenanceDataLoading: _maintenanceLoading,
        announcementsDataUnavailable: _announcementsUnavailable,
        announcementsDataLoading: _announcementsLoading);
    setState(() {
      _messages.add(_Msg(reply, mine: false));
      _typing = false;
    });
    _toEnd();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.auto_awesome, color: kMaroon, size: 20),
            SizedBox(width: 8),
            Text('Ask AI', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
      body: _buildGroundedChat(),
    );
  }

  Widget _buildGroundedChat() => StreamBuilder<List<Maintenance>>(
        stream: _maintenanceStream,
        builder: (context, snapshot) {
          _maintenance = snapshot.data ?? const [];
          _maintenanceLoading =
              snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData;
          _maintenanceUnavailable = snapshot.hasError;
          return StreamBuilder<List<Announcement>>(
            stream: _announcementsStream,
            builder: (context, announcementSnapshot) {
              _announcements = announcementSnapshot.data ?? const [];
              _announcementsLoading =
                  announcementSnapshot.connectionState ==
                          ConnectionState.waiting &&
                      !announcementSnapshot.hasData;
              _announcementsUnavailable = announcementSnapshot.hasError;
              final roomStream = _roomStream;
              if (roomStream == null) {
                _room = null;
                _roomLoading = false;
                _roomUnavailable = false;
                return _chatColumn();
              }
              return StreamBuilder<Room?>(
                stream: roomStream,
                builder: (context, roomSnapshot) {
                  _room = roomSnapshot.data;
                  _roomLoading = roomSnapshot.connectionState ==
                          ConnectionState.waiting &&
                      !roomSnapshot.hasData;
                  _roomUnavailable = roomSnapshot.hasError;
                  return _chatColumn();
                },
              );
            },
          );
        },
      );

  Widget _chatColumn() => Column(
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final m in _messages) _Bubble(m),
                    if (_typing)
                      const _Bubble(_Msg('Typing...', mine: false),
                          faded: true),
                    if (_messages.length == 1) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in AskAiService.suggestions)
                            ActionChip(
                              label: Text(s,
                                  style: const TextStyle(fontSize: 12.5)),
                              backgroundColor: Colors.white,
                              side: const BorderSide(color: Color(0xFFE5E5E5)),
                              onPressed: () => _send(s),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 6, 12, widget.bottomGap),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: 'Type your question...',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide:
                                    const BorderSide(color: Color(0xFFD4D4D4))),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide:
                                    const BorderSide(color: Color(0xFFD4D4D4))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: kMaroon),
                        onPressed: _typing ? null : _send,
                        icon: const Icon(Icons.send_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}

class _Bubble extends StatelessWidget {
  final _Msg msg;
  final bool faded;
  const _Bubble(this.msg, {this.faded = false});

  @override
  Widget build(BuildContext context) {
    final mine = msg.mine;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: (MediaQuery.of(context).size.width * 0.78).clamp(220, 560),
        ),
        decoration: BoxDecoration(
          color: mine ? kMaroon : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4),
            bottomRight: Radius.circular(mine ? 4 : 16),
          ),
          border: mine ? null : Border.all(color: const Color(0xFFE5E5E5)),
        ),
        child: Text(
          msg.text,
          style: TextStyle(
            color:
                mine ? Colors.white : (faded ? Colors.black38 : Colors.black87),
            height: 1.35,
            fontSize: 14,
          ),
        ),
      ),
    );
  }
}
