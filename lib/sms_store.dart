import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';

/// Single source of truth for conversations + the platform channel.
class SmsStore extends ChangeNotifier {
  SmsStore._();
  static final SmsStore instance = SmsStore._();

  static const _channel = MethodChannel('clear_sms/core');
  static const pageSize = 60;

  List<Conversation> conversations = const [];
  Map<SmsCategory, int> _unread = const {};
  bool loading = true;

  /// The message store could not be read, usually a revoked permission.
  bool loadFailed = false;
  bool isDefaultSmsApp = false;

  /// Set when the app is opened for a specific thread or an `sms:` link.
  LaunchRequest? pendingLaunch;

  final _messageChanges = StreamController<int?>.broadcast();

  /// Thread ids whose messages changed; null means any thread may have.
  Stream<int?> get messageChanges => _messageChanges.stream;

  // Settings (mirrored from Android SharedPreferences).
  Set<SmsCategory> focusCategories = {
    SmsCategory.personal,
    SmsCategory.transaction,
    SmsCategory.otp,
  };
  bool autoDeletePromos = false;
  int promoRetentionDays = 14;
  String appVersion = '';

  int unreadIn(Iterable<SmsCategory> categories) =>
      categories.fold(0, (sum, c) => sum + (_unread[c] ?? 0));

  Future<void> init() async {
    _channel.setMethodCallHandler(_onPlatformCall);
    await Future.wait([loadSettings(), refreshDefaultStatus()]);
    // Only does something once ClearSMS is the default SMS app.
    await _channel.invokeMethod<void>('requestPermissions');
    await refresh();
    final launch = await _channel.invokeMethod<Map>('consumeLaunch');
    if (launch != null) {
      pendingLaunch = LaunchRequest.fromMap(launch);
      notifyListeners();
      _dropMissingThread();
    }
  }

  Future<void> _onPlatformCall(MethodCall call) async {
    switch (call.method) {
      case 'onMessagesChanged':
        _messageChanges
            .add(((call.arguments as Map?)?['threadId'] as num?)?.toInt());
        await refresh();
      case 'onLaunch':
        pendingLaunch = LaunchRequest.fromMap(call.arguments as Map);
        notifyListeners();
        await refresh();
        _dropMissingThread();
      case 'onDefaultSmsAppChanged':
      case 'onPermissionsChanged':
        await resync();
    }
  }

  /// If the thread no longer exists, don't open it at some later moment.
  void _dropMissingThread() {
    if (pendingLaunch?.threadId != null) pendingLaunch = null;
  }

  /// Re-reads everything another app or Android settings may have changed.
  Future<void> resync() async {
    await refreshDefaultStatus();
    await refresh();
  }

  Future<void> refreshDefaultStatus() async {
    bool now;
    try {
      now = await _channel.invokeMethod<bool>('isDefaultSmsApp') ?? false;
    } on PlatformException {
      now = false;
    }
    if (now == isDefaultSmsApp) return;
    isDefaultSmsApp = now;
    if (now) loading = true;
    notifyListeners();
  }

  Future<void> requestDefaultSmsApp() =>
      _channel.invokeMethod('requestDefaultSmsApp');

  Future<void> requestPermissions() =>
      _channel.invokeMethod('requestPermissions');

  /// Opens Android's default-apps settings (e.g. to switch back to Google
  /// Messages temporarily for RCS).
  Future<void> openDefaultAppsSettings() =>
      _channel.invokeMethod('openDefaultAppsSettings');

  Future<void>? _refreshing;
  bool _refreshAgain = false;

  /// Reloads the conversation list. Calls made while one is running share a
  /// single follow-up, so a burst of messages doesn't queue up reloads.
  Future<void> refresh() {
    final running = _refreshing;
    if (running != null) {
      _refreshAgain = true;
      return running;
    }
    return _refreshing = _refreshLoop();
  }

  Future<void> _refreshLoop() async {
    try {
      do {
        _refreshAgain = false;
        await _loadConversations();
      } while (_refreshAgain);
    } finally {
      _refreshing = null;
    }
  }

  Future<void> _loadConversations() async {
    if (!isDefaultSmsApp) {
      // Google Play: stop using SMS access when not the default app.
      _setConversations(const []);
      loadFailed = false;
    } else {
      try {
        final raw =
            await _channel.invokeMethod<List<dynamic>>('getConversations');
        // Android returns them newest first.
        _setConversations([
          for (final e in raw ?? const []) Conversation.fromMap(e as Map),
        ]);
        loadFailed = false;
      } on PlatformException {
        // Keep showing what we have; only an empty screen needs an error.
        loadFailed = conversations.isEmpty;
      }
    }
    loading = false;
    notifyListeners();
  }

  void _setConversations(List<Conversation> list) {
    conversations = list;
    final unread = <SmsCategory, int>{};
    for (final c in list) {
      unread[c.category] = (unread[c.category] ?? 0) + c.unread;
    }
    _unread = unread;
  }

  Conversation? conversationFor(int threadId) {
    for (final c in conversations) {
      if (c.threadId == threadId) return c;
    }
    return null;
  }

  /// One page of messages, newest first. Pass [before] to get older ones.
  Future<List<Message>> getMessages(
    int threadId, {
    Message? before,
    int limit = pageSize,
  }) async {
    final raw = await _channel.invokeMethod<List<dynamic>>('getMessages', {
      'threadId': threadId,
      'beforeDate': before?.date.millisecondsSinceEpoch,
      'beforeId': before?.id,
      'limit': limit,
    });
    return [for (final e in raw ?? const []) Message.fromMap(e as Map)];
  }

  Future<List<Recipient>> searchContacts(String query) async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('searchContacts', {'query': query});
      return [
        for (final e in (raw ?? const []).cast<Map>())
          Recipient(e['name'] as String, e['address'] as String),
      ];
    } on PlatformException {
      return const [];
    }
  }

  Future<int> sendSms(String address, String body) async {
    final threadId = await _channel
        .invokeMethod<int>('sendSms', {'address': address, 'body': body});
    await refresh();
    return threadId ?? -1;
  }

  Future<bool> resend(int messageId) async =>
      await _channel
          .invokeMethod<bool>('resendMessage', {'messageId': messageId}) ??
      false;

  Future<bool> deleteMessage(int messageId) async {
    final ok = await _channel
            .invokeMethod<bool>('deleteMessage', {'messageId': messageId}) ??
        false;
    if (ok) await refresh();
    return ok;
  }

  Object? _openThreadOwner;

  /// Tells Android which thread is on screen, so it doesn't also notify.
  Future<void> openThread(Object owner, int threadId) {
    _openThreadOwner = owner;
    return _channel.invokeMethod('setOpenThread', {'threadId': threadId});
  }

  /// Ignored if another screen has opened a thread since: a closing screen is
  /// disposed only after its replacement is already showing.
  Future<void> closeThread(Object owner) async {
    if (!identical(_openThreadOwner, owner)) return;
    _openThreadOwner = null;
    await _channel.invokeMethod<void>('setOpenThread', {'threadId': null});
  }

  Future<void> markThreadRead(int threadId) async {
    await _channel.invokeMethod<void>('markThreadRead', {'threadId': threadId});
    if ((conversationFor(threadId)?.unread ?? 0) > 0) await refresh();
  }

  Future<void> loadSettings() async {
    try {
      final raw = await _channel.invokeMethod<Map>('getSettings');
      if (raw == null) return;
      autoDeletePromos = raw['autoDeletePromos'] as bool? ?? false;
      promoRetentionDays = (raw['promoRetentionDays'] as num?)?.toInt() ?? 14;
      appVersion = raw['appVersion'] as String? ?? '';
      final focus = raw['focusCategories'] as List?;
      if (focus != null) {
        focusCategories =
            focus.map((e) => categoryFromString(e as String)).toSet();
      }
    } on PlatformException {
      // Keep defaults.
    }
    notifyListeners();
  }

  /// Persists changed settings; returns how many old promos were deleted as
  /// a result (retention shortened / auto-delete enabled).
  Future<int> updateSettings({
    bool? autoDeletePromos,
    int? promoRetentionDays,
    Set<SmsCategory>? focusCategories,
  }) async {
    if (autoDeletePromos != null) this.autoDeletePromos = autoDeletePromos;
    if (promoRetentionDays != null) this.promoRetentionDays = promoRetentionDays;
    if (focusCategories != null) this.focusCategories = focusCategories;
    notifyListeners();
    int deleted = 0;
    try {
      deleted = await _channel.invokeMethod<int>('updateSettings', {
            'autoDeletePromos': ?autoDeletePromos,
            'promoRetentionDays': ?promoRetentionDays,
            'focusCategories':
                ?focusCategories?.map(categoryToString).toList(),
          }) ??
          0;
    } on PlatformException {
      // Settings stay applied locally; platform will re-sync next launch.
    }
    if (deleted > 0) await refresh();
    return deleted;
  }

  Future<bool> deleteThread(int threadId) async {
    final ok =
        await _channel.invokeMethod<bool>('deleteThread', {'threadId': threadId}) ??
            false;
    await refresh();
    return ok;
  }
}
