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
    SmsCategory.order,
    SmsCategory.otp,
  };
  bool autoDeletePromos = false;
  int promoRetentionDays = 14;

  /// True once the saved settings have been read.
  bool settingsLoaded = false;

  // Security options, all off until the user turns them on.
  bool appLock = false;

  /// Minutes the app may be left before it locks; 0 locks right away.
  int appLockMinutes = 0;
  bool blockScreenshots = false;
  bool scamWarnings = false;

  /// Verification codes older than this are deleted; 0 keeps them.
  int otpRetentionHours = 0;

  /// Opt-in: show picture messages and RCS chats saved by other apps.
  bool showSavedMms = false;

  /// SIM for new chats: a SIM id, [simPhoneDefault] or [simAsk].
  int defaultSim = simPhoneDefault;
  static const simPhoneDefault = -1;
  static const simAsk = -2;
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
        // No thread: contacts may have changed.
        if ((call.arguments as Map?)?['threadId'] == null) _photos.clear();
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

  /// Fingerprint, face or screen lock: "ok", "cancelled" or "no_screen_lock".
  Future<String> authenticate(String title) async {
    try {
      return await _channel
              .invokeMethod<String>('authenticate', {'title': title}) ??
          'cancelled';
    } on PlatformException {
      return 'cancelled';
    }
  }

  /// Android's own screen for this app's notification types.
  Future<void> openNotificationSettings() =>
      _channel.invokeMethod('openNotificationSettings');

  final _photos = <String, Future<Uint8List?>>{};

  /// Small picture of the saved contact with this number, if it has one.
  Future<Uint8List?> contactPhoto(String address) =>
      _photos[address] ??= _loadPhoto(address);

  Future<Uint8List?> _loadPhoto(String address) async {
    try {
      return await _channel
          .invokeMethod<Uint8List>('contactPhoto', {'address': address});
    } on PlatformException {
      return null;
    }
  }

  Future<Uint8List?> mediaBytes(int id) async {
    try {
      return await _channel.invokeMethod<Uint8List>('mediaBytes', {'id': id});
    } on PlatformException {
      return null;
    }
  }

  /// Opens a picture or video in another app.
  Future<bool> openMedia(Media media) =>
      _open('openMedia', {'id': media.id, 'type': media.type});

  /// Shows the contact, or offers to save the number.
  Future<bool> openContact(String address) =>
      _open('openContact', {'address': address});

  /// Opens a web link, an email address or the dialler ("tel:").
  Future<bool> openLink(String uri) => _open('openLink', {'uri': uri});

  Future<bool> shareText(String text) => _open('shareText', {'text': text});

  Future<bool> _open(String method, Map<String, Object> arguments) async {
    try {
      return await _channel.invokeMethod<bool>(method, arguments) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens Google Messages, the only app with RCS, on the chat with [address]
  /// if given. False if it is not installed.
  Future<bool> openGoogleMessages([String? address]) async =>
      await _channel.invokeMethod<bool>(
          'openGoogleMessages', {'address': address}) ??
      false;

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

  /// The phone's SIMs and the one a text would go out on: in a chat, the one
  /// last used there. None selected means the user has to choose.
  Future<(List<Sim>, int?)> getSims([int? threadId]) async {
    try {
      final raw =
          await _channel.invokeMethod<Map>('getSims', {'threadId': threadId});
      return (
        [
          for (final s in (raw?['sims'] as List? ?? const []).cast<Map>())
            Sim(s['id'] as int, s['number'] as int, s['name'] as String),
        ],
        raw?['selected'] as int?,
      );
    } on PlatformException {
      return (const <Sim>[], null);
    }
  }

  Future<int> sendSms(String address, String body, {int? sim}) async {
    final threadId = await _channel
        .invokeMethod<int>('sendSms', {'address': address, 'body': body, 'sim': sim});
    await refresh();
    return threadId ?? -1;
  }

  Future<bool> resend(int messageId) async =>
      await _channel
          .invokeMethod<bool>('resendMessage', {'messageId': messageId}) ??
      false;

  /// Returns how many could not be deleted.
  Future<int> deleteMessages(Iterable<int> messageIds) async {
    var failed = 0;
    for (final id in messageIds) {
      try {
        final ok = await _channel
            .invokeMethod<bool>('deleteMessage', {'messageId': id});
        if (ok != true) failed++;
      } on PlatformException {
        failed++;
      }
    }
    await refresh();
    return failed;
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
      appLock = raw['appLock'] as bool? ?? false;
      appLockMinutes = (raw['appLockMinutes'] as num?)?.toInt() ?? 0;
      blockScreenshots = raw['blockScreenshots'] as bool? ?? false;
      scamWarnings = raw['scamWarnings'] as bool? ?? false;
      otpRetentionHours = (raw['otpRetentionHours'] as num?)?.toInt() ?? 0;
      settingsLoaded = true;
      showSavedMms = raw['showSavedMms'] as bool? ?? false;
      defaultSim = (raw['defaultSim'] as num?)?.toInt() ?? simPhoneDefault;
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

  /// Persists changed settings; returns how many old messages were deleted as
  /// a result (retention shortened / auto-delete enabled).
  Future<int> updateSettings({
    bool? autoDeletePromos,
    int? promoRetentionDays,
    Set<SmsCategory>? focusCategories,
    int? defaultSim,
    bool? showSavedMms,
    bool? appLock,
    int? appLockMinutes,
    bool? blockScreenshots,
    bool? scamWarnings,
    int? otpRetentionHours,
  }) async {
    if (autoDeletePromos != null) this.autoDeletePromos = autoDeletePromos;
    if (promoRetentionDays != null) this.promoRetentionDays = promoRetentionDays;
    if (showSavedMms != null) this.showSavedMms = showSavedMms;
    if (appLock != null) this.appLock = appLock;
    if (appLockMinutes != null) this.appLockMinutes = appLockMinutes;
    if (blockScreenshots != null) this.blockScreenshots = blockScreenshots;
    if (scamWarnings != null) this.scamWarnings = scamWarnings;
    if (otpRetentionHours != null) this.otpRetentionHours = otpRetentionHours;
    if (defaultSim != null) this.defaultSim = defaultSim;
    if (focusCategories != null) this.focusCategories = focusCategories;
    notifyListeners();
    int deleted = 0;
    try {
      deleted = await _channel.invokeMethod<int>('updateSettings', {
            'autoDeletePromos': ?autoDeletePromos,
            'promoRetentionDays': ?promoRetentionDays,
            'defaultSim': ?defaultSim,
            'appLock': ?appLock,
            'appLockMinutes': ?appLockMinutes,
            'blockScreenshots': ?blockScreenshots,
            'scamWarnings': ?scamWarnings,
            'otpRetentionHours': ?otpRetentionHours,
            'showSavedMms': ?showSavedMms,
            'focusCategories':
                ?focusCategories?.map(categoryToString).toList(),
          }) ??
          0;
    } on PlatformException {
      // Settings stay applied locally; platform will re-sync next launch.
    }
    if (deleted > 0 || showSavedMms != null) await refresh();
    return deleted;
  }

  /// Deletes whole chats; returns how many could not be deleted.
  Future<int> deleteThreads(Iterable<int> threadIds) async {
    var failed = 0;
    for (final id in threadIds) {
      try {
        final ok = await _channel
            .invokeMethod<bool>('deleteThread', {'threadId': id});
        if (ok != true) failed++;
      } on PlatformException {
        failed++;
      }
    }
    await refresh();
    return failed;
  }

  Future<void> markThreadsRead(Iterable<int> threadIds) async {
    for (final id in threadIds) {
      await _channel.invokeMethod<void>('markThreadRead', {'threadId': id});
    }
    await refresh();
  }
}
