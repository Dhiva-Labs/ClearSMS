import 'package:flutter/material.dart';

import 'app_lock.dart';
import 'models.dart';
import 'screens/compose_screen.dart';
import 'screens/home_screen.dart';
import 'screens/thread_screen.dart';
import 'sms_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppLock.instance.start();
  SmsStore.instance.init();
  runApp(const ClearSmsApp());
}

final navigatorKey = GlobalKey<NavigatorState>();

class ClearSmsApp extends StatefulWidget {
  const ClearSmsApp({super.key});

  @override
  State<ClearSmsApp> createState() => _ClearSmsAppState();
}

class _ClearSmsAppState extends State<ClearSmsApp> {
  @override
  void initState() {
    super.initState();
    SmsStore.instance.addListener(_handleLaunch);
    AppLock.instance.addListener(_handleLaunch);
  }

  @override
  void dispose() {
    SmsStore.instance.removeListener(_handleLaunch);
    AppLock.instance.removeListener(_handleLaunch);
    super.dispose();
  }

  // Notification taps and sms: links land here.
  void _handleLaunch() {
    final store = SmsStore.instance;
    final launch = store.pendingLaunch;
    // A chat opened under the lock would be marked as read unseen.
    if (AppLock.instance.locked) return;
    if (launch == null || !store.isDefaultSmsApp) return;
    final Widget screen;
    final threadId = launch.threadId;
    if (threadId != null) {
      final conversation = store.conversationFor(threadId);
      if (conversation == null) return;
      screen = ThreadScreen(conversation: conversation);
    } else {
      screen = ComposeScreen(address: launch.address, body: launch.body);
    }
    store.pendingLaunch = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigatorKey.currentState
        ?..popUntil((r) => r.isFirst)
        ..push(MaterialPageRoute(builder: (_) => screen));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static final _light = _theme(Brightness.light);
  static final _dark = _theme(Brightness.dark);

  static ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3D5AFE),
      brightness: brightness,
    );
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          isDark ? const Color(0xFF0E0F13) : const Color(0xFFF6F6FA),
      appBarTheme: AppBarTheme(
        backgroundColor:
            isDark ? const Color(0xFF0E0F13) : const Color(0xFFF6F6FA),
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClearSMS',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: _light,
      darkTheme: _dark,
      builder: (_, child) => LockGate(child: child!),
      home: const HomeScreen(),
    );
  }
}

/// Switches to Google Messages for RCS, on the chat with [address] if given.
Future<void> switchToGoogleMessages(BuildContext context,
    [String? address]) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await SmsStore.instance.openGoogleMessages(address)) return;
  messenger.showSnackBar(
    const SnackBar(content: Text('Google Messages is not installed.')),
  );
}

/// Shared visual language for the message categories.
class CategoryStyle {
  final String label;
  final IconData icon;
  final Color color;
  const CategoryStyle(this.label, this.icon, this.color);
}

CategoryStyle categoryStyle(SmsCategory c) => switch (c) {
      SmsCategory.personal =>
        const CategoryStyle('Personal', Icons.person_rounded, Color(0xFF3D5AFE)),
      SmsCategory.otp =>
        const CategoryStyle('OTP', Icons.key_rounded, Color(0xFF00A67E)),
      SmsCategory.transaction => const CategoryStyle(
          'Transactions', Icons.account_balance_rounded, Color(0xFFB45309)),
      SmsCategory.order => const CategoryStyle(
          'Orders & updates', Icons.local_shipping_rounded, Color(0xFF0277BD)),
      SmsCategory.promotion => const CategoryStyle(
          'Promotions', Icons.campaign_rounded, Color(0xFF9333EA)),
    };

class ConversationAvatar extends StatelessWidget {
  final Conversation conversation;
  final double radius;
  const ConversationAvatar(
      {super.key, required this.conversation, this.radius = 26});

  @override
  Widget build(BuildContext context) {
    final style = categoryStyle(conversation.category);
    final initial = avatarInitial(conversation);
    final plain = CircleAvatar(
      radius: radius,
      backgroundColor: style.color.withValues(alpha: 0.14),
      child: initial != null
          ? Text(
              initial,
              style: TextStyle(
                fontSize: radius * 0.8,
                fontWeight: FontWeight.w600,
                color: style.color,
              ),
            )
          : Icon(style.icon, color: style.color, size: radius * 0.95),
    );
    if (!conversation.isContact) return plain;
    return FutureBuilder(
      future: SmsStore.instance.contactPhoto(conversation.address),
      builder: (context, photo) => photo.data == null
          ? plain
          : CircleAvatar(
              radius: radius, foregroundImage: MemoryImage(photo.data!)),
    );
  }
}
