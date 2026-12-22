import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sms_store.dart';

/// Keeps the app covered until the user confirms with fingerprint, face or
/// screen lock. Does nothing unless turned on in Settings.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock._();
  static final instance = AppLock._();

  bool locked = false;
  bool _started = false;
  bool _checking = false;
  DateTime? _leftAt;

  SmsStore get _store => SmsStore.instance;

  /// Call before runApp: the back button must reach this first.
  void start() {
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_onSettings);
  }

  void _onSettings() {
    // Lock once, when the saved settings are first known.
    if (_started || !_store.settingsLoaded) return;
    _started = true;
    if (!_store.appLock) return;
    locked = true;
    notifyListeners();
    unlock();
  }

  Future<void> unlock() async {
    if (!locked) return;
    final result = await confirm('Unlock ClearSMS');
    // With no screen lock left on the phone, nothing could ever unlock it.
    if (result == 'ok' || result == 'no_screen_lock') {
      locked = false;
      notifyListeners();
    }
  }

  /// Asks for fingerprint, face or screen lock: "ok", "cancelled" or
  /// "no_screen_lock".
  Future<String> confirm(String title) async {
    if (_checking) return 'cancelled';
    _checking = true;
    try {
      return await _store.authenticate(title);
    } finally {
      _checking = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The check itself can cover the app: that is not leaving it.
    if (!_store.appLock || _checking) return;
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _leftAt ??= DateTime.now();
      if (_store.appLockMinutes == 0) _lock();
    } else if (state == AppLifecycleState.resumed && _leftAt != null) {
      final away = DateTime.now().difference(_leftAt!);
      _leftAt = null;
      // Negative: the clock was changed meanwhile.
      if (away.isNegative || away.inMinutes >= _store.appLockMinutes) _lock();
      unlock();
    }
  }

  void _lock() {
    if (locked) return;
    locked = true;
    notifyListeners();
  }

  @override
  Future<bool> didPopRoute() async {
    if (!locked) return false;
    await SystemNavigator.pop();
    return true;
  }
}

/// Covers the whole app while it is locked, keeping what was open underneath.
class LockGate extends StatelessWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppLock.instance,
        builder: (context, _) {
          final locked = AppLock.instance.locked;
          return Stack(
            fit: StackFit.expand,
            children: [
              Offstage(
                offstage: locked,
                child: ExcludeFocus(
                  excluding: locked,
                  child: TickerMode(enabled: !locked, child: child),
                ),
              ),
              if (locked) const _LockScreen(),
            ],
          );
        },
      );
}

class _LockScreen extends StatelessWidget {
  const _LockScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_rounded,
                size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('ClearSMS is locked', style: theme.textTheme.titleLarge),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: AppLock.instance.unlock,
              child: const Text('Unlock'),
            ),
          ],
        ),
      ),
    );
  }
}
