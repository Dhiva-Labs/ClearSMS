import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../main.dart';
import '../models.dart';
import '../sms_store.dart';

/// What to tell the user when a message could not be handed to Android.
String sendErrorText(PlatformException e) => e.code == 'NOT_DEFAULT'
    ? 'Make ClearSMS your default SMS app to send messages.'
    : 'Could not send. Check the number and your SIM.';

class ThreadScreen extends StatefulWidget {
  final Conversation conversation;
  const ThreadScreen({super.key, required this.conversation});

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  /// Newest first, matching the reversed list.
  List<Message> _messages = [];
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasOlder = false;
  bool _sending = false;
  final _retrying = <int>{};
  int _loadId = 0;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late final StreamSubscription<int?> _changes;
  late final AppLifecycleListener _lifecycle;

  SmsStore get _store => SmsStore.instance;
  int get _threadId => widget.conversation.threadId;

  @override
  void initState() {
    super.initState();
    _changes = _store.messageChanges.listen((threadId) {
      if (threadId != null && threadId != _threadId) return;
      _load();
      // In the background the message is still unread and its notification
      // must stay.
      if (threadId != null &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _store.markThreadRead(_threadId);
      }
    });
    _lifecycle = AppLifecycleListener(
      onResume: () => _store.markThreadRead(_threadId),
    );
    _scrollController.addListener(_onScroll);
    _store.openThread(this, _threadId);
    _load();
    _store.markThreadRead(_threadId);
  }

  @override
  void dispose() {
    _changes.cancel();
    _lifecycle.dispose();
    _store.closeThread(this);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Reloads what is on screen, keeping older pages already scrolled to.
  Future<void> _load() async {
    final id = ++_loadId;
    final limit = math.max(SmsStore.pageSize, _messages.length);
    try {
      final messages = await _store.getMessages(_threadId, limit: limit);
      if (!mounted || id != _loadId) return;
      setState(() {
        _messages = messages;
        _hasOlder = messages.length == limit;
        _loadingOlder = false;
        _loading = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onScroll() {
    // The list is reversed, so the far end holds the oldest messages.
    if (_scrollController.position.extentAfter < 800) _loadOlder();
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder || _messages.isEmpty) return;
    _loadingOlder = true;
    final id = _loadId;
    try {
      final older = await _store.getMessages(_threadId, before: _messages.last);
      if (!mounted || id != _loadId) return;
      setState(() {
        _messages = [..._messages, ...older];
        _hasOlder = older.length == SmsStore.pageSize;
        _loadingOlder = false;
      });
    } on PlatformException {
      _loadingOlder = false;
    }
  }

  void _showError(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _store.sendSms(widget.conversation.address, text);
      if (!mounted) return;
      _inputController.clear();
      await _load();
      if (mounted && _scrollController.hasClients) _scrollController.jumpTo(0);
    } on PlatformException catch (e) {
      _showError(sendErrorText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _retry(Message message) async {
    // A second tap before the list reloads would send the text twice.
    if (!_retrying.add(message.id)) return;
    try {
      await _store.resend(message.id);
      await _load();
    } on PlatformException catch (e) {
      _showError(sendErrorText(e));
    } finally {
      _retrying.remove(message.id);
    }
  }

  void _copy(String text, String confirmation) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(confirmation),
      duration: const Duration(seconds: 1),
    ));
  }

  Future<void> _showActions(Message message) async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy text'),
              onTap: () => Navigator.pop(
                  context, () => _copy(message.body, 'Message copied')),
            ),
            if (message.status == MessageStatus.failed)
              ListTile(
                leading: const Icon(Icons.refresh_rounded),
                title: const Text('Send again'),
                onTap: () => Navigator.pop(context, () => _retry(message)),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete message'),
              onTap: () => Navigator.pop(context, () => _delete(message)),
            ),
          ],
        ),
      ),
    );
    if (mounted) action?.call();
  }

  Future<void> _delete(Message message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('It will be deleted from this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      if (await _store.deleteMessage(message.id)) {
        if (mounted) await _load();
        return;
      }
    } on PlatformException {
      // Reported below.
    }
    _showError('Could not delete the message.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conversation;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            ConversationAvatar(conversation: c, radius: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  if (c.displayName != c.address)
                    Text(
                      c.address,
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    controller: _scrollController,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    itemCount: _messages.length + (_hasOlder ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == _messages.length) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final m = _messages[i];
                      final showHeader = i == _messages.length - 1
                          ? !_hasOlder
                          : !_sameDay(_messages[i + 1].date, m.date);
                      return Column(
                        key: ValueKey(m.id),
                        children: [
                          if (showHeader) _DayHeader(date: m.date),
                          _Bubble(
                            message: m,
                            onLongPress: () => _showActions(m),
                            onRetry: () => _retry(m),
                            onCopyCode: () => _copy(m.otp!, 'Code copied'),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          if (canReplyTo(c.address))
            _inputBar(scheme)
          else
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  "This sender can't receive replies",
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _inputBar(ColorScheme scheme) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Text message',
                  filled: true,
                  fillColor: scheme.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 48,
              height: 48,
              child: FilledButton(
                onPressed: _sending ? null : _send,
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
                child: _sending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded,
                        size: 22, semanticLabel: 'Send'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _DayHeader extends StatelessWidget {
  final DateTime date;
  const _DayHeader({required this.date});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        dayHeader(date),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Message message;
  final VoidCallback onLongPress;
  final VoidCallback onRetry;
  final VoidCallback onCopyCode;
  const _Bubble({
    required this.message,
    required this.onLongPress,
    required this.onRetry,
    required this.onCopyCode,
  });

  @override
  Widget build(BuildContext context) {
    final m = message;
    final scheme = Theme.of(context).colorScheme;
    final incoming = m.isIncoming;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(incoming ? 6 : 20),
      bottomRight: Radius.circular(incoming ? 20 : 6),
    );
    final time = bubbleTimestamp(m.date);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment:
            incoming ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
          Align(
            alignment: incoming ? Alignment.centerLeft : Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.78,
              ),
              child: Material(
                color: incoming ? scheme.surfaceContainerHigh : scheme.primary,
                borderRadius: radius,
                child: InkWell(
                  borderRadius: radius,
                  onLongPress: onLongPress,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          m.body,
                          style: TextStyle(
                            fontSize: 15.5,
                            height: 1.35,
                            color:
                                incoming ? scheme.onSurface : scheme.onPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          m.status == MessageStatus.sending
                              ? '$time · Sending…'
                              : time,
                          style: TextStyle(
                            fontSize: 11,
                            color: (incoming
                                    ? scheme.onSurfaceVariant
                                    : scheme.onPrimary)
                                .withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (m.status == MessageStatus.failed)
            TextButton.icon(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              icon: const Icon(Icons.error_outline_rounded, size: 16),
              label: const Text('Not sent. Tap to try again'),
            ),
          if (m.otp != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: ActionChip(
                avatar: const Icon(Icons.copy_rounded, size: 16),
                label: Text('Copy ${m.otp}'),
                onPressed: onCopyCode,
              ),
            ),
        ],
      ),
    );
  }
}
