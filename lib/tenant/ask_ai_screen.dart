import 'package:flutter/material.dart';

import '../core/models.dart';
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

  /// Space under the input row. The QR button sticks up above the bottom bar, so the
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
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _messages.add(_Msg(
        'Hi ${widget.user.firstName}! I\'m your DormEase assistant. Ask me about your rent, your room, or how to report a problem.',
        mine: false));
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

    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    final reply = AskAiService.answer(text,
        user: widget.user,
        tenant: widget.tenant,
        bills: widget.bills,
        billingDataUnavailable: widget.billingDataUnavailable);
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
      body: Column(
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
      ),
    );
  }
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
