import 'package:clear_sms/app_lock.dart';
import 'package:clear_sms/main.dart';
import 'package:clear_sms/screens/settings_screen.dart';
import 'package:clear_sms/sms_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final calls = <MethodCall>[];
  var answer = 'cancelled';
  var settings = <String, Object>{};

  void mock(WidgetTester tester) {
    calls.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('clear_sms/core'),
      (call) async {
        calls.add(call);
        return switch (call.method) {
          'isDefaultSmsApp' => true,
          'getSettings' => settings,
          'authenticate' => answer,
          'getConversations' => [
              {
                'threadId': 1,
                'address': '+911111111111',
                'displayName': 'Asha',
                'isContact': true,
                'snippet': 'secret',
                'date': 1000,
                'unread': 0,
                'category': 'personal',
              },
            ],
          'getMessages' => [
              {
                'id': 1,
                'body': 'Win at http://1.2.3.4/a',
                'date': 1000,
                'status': 'received',
                'warning': 'Its link hides where it really goes.',
              },
            ],
          'openLink' => true,
          _ => null,
        };
      },
    );
  }

  int count(String method) => calls.where((c) => c.method == method).length;

  void leaveAndReturn(WidgetTester tester) {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  testWidgets('app lock covers messages until the check succeeds',
      (tester) async {
    settings = {'appLock': true, 'appLockMinutes': 0};
    mock(tester);
    AppLock.instance.start();
    await SmsStore.instance.init();
    await tester.pumpWidget(const ClearSmsApp());
    await tester.pumpAndSettle();

    // Cancelled: still locked, and it does not keep asking by itself.
    expect(find.text('ClearSMS is locked'), findsOneWidget);
    expect(find.text('secret'), findsNothing);
    expect(count('authenticate'), 1);

    answer = 'ok';
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('secret'), findsOneWidget);

    answer = 'cancelled';
    leaveAndReturn(tester);
    await tester.pumpAndSettle();
    expect(find.text('secret'), findsNothing);
    expect(count('authenticate'), 3);

    // With a delay, a short trip to another app does not lock.
    answer = 'ok';
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    await SmsStore.instance.updateSettings(appLockMinutes: 5);
    leaveAndReturn(tester);
    await tester.pumpAndSettle();
    expect(find.text('secret'), findsOneWidget);
    expect(count('authenticate'), 4);

    // Without any screen lock on the phone, the user is not locked out.
    await SmsStore.instance.updateSettings(appLockMinutes: 0);
    answer = 'no_screen_lock';
    leaveAndReturn(tester);
    await tester.pumpAndSettle();
    expect(find.text('secret'), findsOneWidget);
    await SmsStore.instance.updateSettings(appLock: false);
  });

  testWidgets('a suspicious link asks before opening', (tester) async {
    settings = {'scamWarnings': true};
    mock(tester);
    await SmsStore.instance.init();
    await tester.pumpWidget(const ClearSmsApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Possible scam.'), findsOneWidget);

    final link = find.textContaining('http://1.2.3.4/a', findRichText: true);
    await tester.tapAt(tester.getCenter(link));
    await tester.pumpAndSettle();
    expect(find.text('This may be a scam'), findsOneWidget);
    await tester.tap(find.text("Don't open"));
    await tester.pumpAndSettle();
    expect(count('openLink'), 0);
  });

  testWidgets('security options are off by default and ask first',
      (tester) async {
    settings = {};
    answer = 'cancelled';
    mock(tester);
    await SmsStore.instance.init();
    final store = SmsStore.instance;
    expect(store.appLock || store.blockScreenshots || store.scamWarnings,
        isFalse);
    expect(store.otpRetentionHours, 0);

    tester.view.physicalSize = const Size(1000, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(store.appLock, isFalse);
    answer = 'ok';
    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(store.appLock, isTrue);
    expect(find.text('Right away'), findsOneWidget);

    await tester.tap(find.text('Delete verification codes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('After 1 day'));
    await tester.pumpAndSettle();
    expect(store.otpRetentionHours, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.otpRetentionHours, 0);
  });
}
