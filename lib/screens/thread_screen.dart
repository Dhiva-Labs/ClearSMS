import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../links.dart';
import '../main.dart';
import '../models.dart';
import '../sim_picker.dart';
import '../sms_store.dart';
import 'compose_screen.dart';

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
  List<Sim> _sims = const [];
  int? _sim;
  final _retrying = <int>{};

  /// Picked messages; not empty means selection mode.
  final _selected = <int>{};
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
    _store.addListener(_onStoreChanged);
    _store.openThread(this, _threadId);
    _load();
    _loadSims();
    _store.markThreadRead(_threadId);
  }

  Future<void> _loadSims() async {
    final (sims, selected) = await SmsStore.instance.getSims(_threadId);
    if (!mounted) return;
    setState(() {
      _sims = sims;
      _sim = selected;
    });
  }

  @override
  void dispose() {
    _changes.cancel();
    _store.removeListener(_onStoreChanged);
    _lifecycle.dispose();
    _store.closeThread(this);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Messages can't be shown once another app is the default: go back to the
  /// home screen, which offers to switch back.
  void _onStoreChanged() {
    if (_store.isDefaultSmsApp || !mounted) return;
    _store.removeListener(_onStoreChanged);
    Navigator.of(context).popUntil((route) => route.isFirst);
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
    if (_sims.length > 1 && _sim == null) {
      final chosen = await chooseSim(context, _sims);
      if (chosen == null || !mounted || _sending) return;
      setState(() => _sim = chosen);
    }
    setState(() => _sending = true);
    try {
      await _store.sendSms(widget.conversation.address, text, sim: _sim);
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(confirmation),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _showActions(Message message) async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () => Navigator.pop(
                  context,
                  () => _copy(message.body, 'Message copied'),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.text_fields_rounded),
                title: const Text('Select text'),
                onTap: () => Navigator.pop(context, () => _selectText(message)),
              ),
              ListTile(
                leading: const Icon(Icons.checklist_rounded),
                title: const Text('Select messages'),
                onTap: () => Navigator.pop(context, () => _toggle(message)),
              ),
              ListTile(
                leading: const Icon(Icons.forward_rounded),
                title: const Text('Forward'),
                onTap: () =>
                    Navigator.pop(context, () => _forward(message.body)),
              ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: const Text('Share'),
                onTap: () => Navigator.pop(
                  context,
                  () => _store.shareText(message.body),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Details'),
                onTap: () =>
                    Navigator.pop(context, () => _showDetails(message)),
              ),
              if (message.status == MessageStatus.failed && !message.isMms)
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: const Text('Send again'),
                  onTap: () => Navigator.pop(context, () => _retry(message)),
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Delete message'),
                onTap: () => Navigator.pop(context, () => _delete([message])),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) action?.call();
  }

  void _toggle(Message message) => setState(() {
    if (!_selected.remove(message.id)) _selected.add(message.id);
  });

  void _forward(String text) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => ComposeScreen(body: text)));

  Future<void> _openLink(String uri, {String? warning}) async {
    if (warning != null) {
      final open = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('This may be a scam'),
          content: Text('$warning\n\n$uri'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Open anyway'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text("Don't open"),
            ),
          ],
        ),
      );
      if (open != true) return;
    }
    if (!await _store.openLink(uri)) _showError('No app can open this.');
  }

  Future<void> _openMedia(Media media) async {
    if (!await _store.openMedia(media)) _showError('No app can open this.');
  }

  void _call() => _openLink('tel:${widget.conversation.address}');

  Future<void> _selectText(Message message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      content: SingleChildScrollView(child: SelectableText(message.body)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  Future<void> _showDetails(Message message) {
    final status = switch (message.status) {
      MessageStatus.received => 'Received',
      MessageStatus.sending => 'Sending',
      MessageStatus.sent => 'Sent',
      MessageStatus.failed => 'Not sent',
    };
    final from = message.isIncoming ? 'From' : 'To';
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Message details'),
        content: Text(
          'Type: ${message.isMms ? 'Saved RCS or picture message' : 'Text message (SMS)'}\n'
          '$from: ${widget.conversation.address}\n'
          '$status: ${fullTimestamp(message.date)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// Contact details, opened by tapping the name at the top.
  Future<void> _showContact() async {
    final c = widget.conversation;
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConversationAvatar(conversation: c, radius: 40),
              const SizedBox(height: 12),
              Text(
                c.displayName,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (c.displayName != c.address) Text(c.address),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: const Text('Call'),
                onTap: () => Navigator.pop(context, _call),
              ),
              ListTile(
                leading: Icon(
                  c.isContact
                      ? Icons.person_outline_rounded
                      : Icons.person_add_alt_rounded,
                ),
                title: Text(c.isContact ? 'View contact' : 'Add to contacts'),
                onTap: () => Navigator.pop(context, () async {
                  if (!await _store.openContact(c.address)) {
                    _showError('No contacts app found.');
                  }
                }),
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy number'),
                onTap: () => Navigator.pop(
                  context,
                  () => _copy(c.address, 'Number copied'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) action?.call();
  }

  Future<void> _delete(List<Message> messages) async {
    final one = messages.length == 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          one ? 'Delete message?' : 'Delete ${messages.length} messages?',
        ),
        content: Text(
          one
              ? 'It will be deleted from this phone.'
              : 'They will be deleted from this phone.',
        ),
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
    if (confirmed != true || !mounted) return;
    setState(_selected.clear);
    final failed = await _store.deleteMessages([
      for (final m in messages) m.id,
    ]);
    if (mounted) await _load();
    if (failed > 0) {
      _showError(
        one
            ? 'Could not delete the message.'
            : 'Could not delete $failed of ${messages.length} messages.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conversation;
    final scheme = Theme.of(context).colorScheme;
    // Oldest first, the order they are read in.
    final chosen = [
      for (final m in _messages.reversed)
        if (_selected.contains(m.id)) m,
    ];
    final selecting = chosen.isNotEmpty;

    final page = Scaffold(
      appBar: chosen.isNotEmpty
          ? _selectionBar(chosen)
          : AppBar(
              titleSpacing: 0,
              title: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: isDialable(c.address) ? _showContact : null,
                child: Row(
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
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (c.displayName != c.address)
                            Text(
                              c.address,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (isDialable(c.address))
                  IconButton(
                    icon: const Icon(Icons.call_outlined),
                    tooltip: 'Call',
                    onPressed: _call,
                  ),
                if (isDialable(c.address))
                  IconButton(
                    icon: const Icon(Icons.open_in_new_rounded),
                    tooltip: 'Open in Google Messages',
                    onPressed: () => switchToGoogleMessages(context, c.address),
                  ),
              ],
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
                            showSim: _sims.length > 1,
                            selected: _selected.contains(m.id),
                            onTap: selecting ? () => _toggle(m) : null,
                            onLongPress: () =>
                                selecting ? _toggle(m) : _showActions(m),
                            onOpenLink: selecting
                                ? null
                                : (uri) => _openLink(uri, warning: m.warning),
                            onOpenMedia: selecting ? null : _openMedia,
                            onRetry: () => _retry(m),
                            onCopyCode: () => _copy(m.otp!, 'Code copied'),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          if (canReplyTo(c.address))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SimPicker(
                sims: _sims,
                selected: _sim,
                onChanged: (id) => setState(() => _sim = id),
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
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selected.clear);
      },
      child: page,
    );
  }

  AppBar _selectionBar(List<Message> chosen) {
    final text = chosen.map((m) => m.body).join('\n');
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: 'Cancel selection',
        onPressed: () => setState(_selected.clear),
      ),
      title: Text('${chosen.length} selected'),
      actions: [
        IconButton(
          icon: const Icon(Icons.copy_rounded),
          tooltip: 'Copy',
          onPressed: () {
            _copy(text, 'Copied');
            setState(_selected.clear);
          },
        ),
        IconButton(
          icon: const Icon(Icons.forward_rounded),
          tooltip: 'Forward',
          onPressed: () {
            setState(_selected.clear);
            _forward(text);
          },
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline_rounded),
          tooltip: 'Delete',
          onPressed: () => _delete(chosen),
        ),
      ],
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
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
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
                    : const Icon(
                        Icons.send_rounded,
                        size: 22,
                        semanticLabel: 'Send',
                      ),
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
  final bool showSim;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback onLongPress;

  /// Null while links should not react to taps.
  final void Function(String uri)? onOpenLink;
  final void Function(Media media)? onOpenMedia;
  final VoidCallback onRetry;
  final VoidCallback onCopyCode;
  const _Bubble({
    required this.message,
    required this.showSim,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onOpenLink,
    required this.onOpenMedia,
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

    return Container(
      color: selected ? scheme.primary.withValues(alpha: 0.18) : null,
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: incoming
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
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
                  onTap: onTap,
                  onLongPress: onLongPress,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (m.body.isNotEmpty)
                          _LinkedText(
                            m.body,
                            onOpenLink: onOpenLink,
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.35,
                              color: incoming
                                  ? scheme.onSurface
                                  : scheme.onPrimary,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            time,
                            if (m.status == MessageStatus.sending) 'Sending…',
                            if (m.status == MessageStatus.sent) 'Sent',
                            if (showSim && m.sim != null) 'SIM ${m.sim}',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                (incoming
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
          if (m.warning != null) _ScamNotice(m.warning!),
          for (final media in m.media)
            _MediaView(
              key: ValueKey(media.id),
              media: media,
              onOpen: onOpenMedia == null ? null : () => onOpenMedia!(media),
              onLongPress: onLongPress,
            ),
          for (final (label, uri) in m.links)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: ActionChip(
                avatar: Icon(
                  uri.startsWith('tel:')
                      ? Icons.call_outlined
                      : Icons.open_in_new_rounded,
                  size: 16,
                ),
                label: Text(label),
                onPressed: onOpenLink == null ? null : () => onOpenLink!(uri),
              ),
            ),
          if (m.status == MessageStatus.failed && m.isMms)
            Text('Not sent', style: TextStyle(color: scheme.error)),
          if (m.status == MessageStatus.failed && !m.isMms)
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

class _ScamNotice extends StatelessWidget {
  final String reason;
  const _ScamNotice(this.reason);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.78,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.gpp_maybe_outlined,
              size: 20, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Possible scam. $reason',
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Message text whose links, email addresses and phone numbers can be tapped.
class _LinkedText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final void Function(String uri)? onOpenLink;
  const _LinkedText(this.text, {required this.style, required this.onOpenLink});

  @override
  State<_LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<_LinkedText> {
  final _taps = <TapGestureRecognizer>[];
  late List<TextPiece> _pieces = findLinks(widget.text);

  @override
  void didUpdateWidget(_LinkedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _pieces = findLinks(widget.text);
  }

  void _dropTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _dropTaps();
    super.dispose();
  }

  TextSpan _span(TextPiece piece) {
    final uri = piece.uri;
    if (uri == null) return TextSpan(text: piece.text);
    TapGestureRecognizer? tap;
    if (widget.onOpenLink != null) {
      tap = TapGestureRecognizer()..onTap = () => widget.onOpenLink?.call(uri);
      _taps.add(tap);
    }
    return TextSpan(
      text: piece.text,
      style: TextStyle(
        decoration: TextDecoration.underline,
        decorationColor: widget.style.color,
      ),
      recognizer: tap,
    );
  }

  @override
  Widget build(BuildContext context) {
    _dropTaps();
    return Text.rich(
      TextSpan(children: [for (final p in _pieces) _span(p)]),
      style: widget.style,
    );
  }
}

/// A picture in a chat, or a button for a video or sound.
class _MediaView extends StatefulWidget {
  final Media media;
  final VoidCallback? onOpen;
  final VoidCallback onLongPress;
  const _MediaView({
    super.key,
    required this.media,
    required this.onOpen,
    required this.onLongPress,
  });

  @override
  State<_MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends State<_MediaView> {
  late final Future<Uint8List?>? _bytes = widget.media.isImage
      ? SmsStore.instance.mediaBytes(widget.media.id)
      : null;

  Widget _button(IconData icon, String label) => ActionChip(
    avatar: Icon(icon, size: 16),
    label: Text(label),
    onPressed: widget.onOpen,
  );

  @override
  Widget build(BuildContext context) {
    if (_bytes == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: widget.media.isVideo
            ? _button(Icons.play_circle_outline_rounded, 'Play video')
            : _button(Icons.volume_up_outlined, 'Play audio'),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: GestureDetector(
        onTap: widget.onOpen,
        onLongPress: widget.onLongPress,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          // A fixed size, so that the chat does not jump as pictures load.
          child: Container(
            width: 240,
            height: 180,
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: FutureBuilder(
              future: _bytes,
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return snapshot.connectionState == ConnectionState.done
                      ? const Icon(Icons.broken_image_outlined)
                      : const SizedBox.shrink();
                }
                return Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  cacheWidth: 720,
                  semanticLabel: 'Picture',
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
