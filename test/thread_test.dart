import 'package:clear_sms/links.dart';
import 'package:clear_sms/models.dart';
import 'package:clear_sms/screens/thread_screen.dart';
import 'package:clear_sms/screens/settings_screen.dart';
import 'package:clear_sms/sms_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, String?> links(String body) => {
        for (final p in findLinks(body))
          if (p.uri != null) p.text: p.uri,
      };

  test('links, emails and phone numbers are found', () {
    expect(links('Track at https://a.in/x?y=1. Thanks'),
        {'https://a.in/x?y=1': 'https://a.in/x?y=1'});
    expect(links('See bit.ly/Ab1, ok'), {'bit.ly/Ab1': 'https://bit.ly/Ab1'});
    expect(links('Mail me@x.co.in now'), {'me@x.co.in': 'mailto:me@x.co.in'});
    expect(links('Call +91 98765 43210 or 1800 123 4567'), {
      '+91 98765 43210': 'tel:+919876543210',
      '1800 123 4567': 'tel:18001234567',
    });
    expect(links('Rs.12,345.67 on 12-12-2026, ref 634512345678'), isEmpty);
    const body = 'a https://b.co/c, d me@e.fr.';
    expect(findLinks(body).map((p) => p.text).join(), body);
  });

  final calls = <MethodCall>[];
  int? selectedSim = 5;
  Map<String, Object>? extra;

  Future<void> open(WidgetTester tester) async {
    calls.clear();
    final messages = [
      ?extra,
      {'id': 2, 'body': 'second', 'date': 2000, 'status': 'sent', 'sim': 2},
      {'id': 1, 'body': 'first', 'date': 1000, 'status': 'received'},
    ];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('clear_sms/core'),
      (call) async {
        calls.add(call);
        switch (call.method) {
          case 'isDefaultSmsApp':
          case 'openContact':
          case 'openLink':
          case 'openMedia':
            return true;
          case 'getSims':
            return {
              'sims': [
                {'id': 5, 'number': 1, 'name': 'Airtel'},
                {'id': 9, 'number': 2, 'name': 'Jio'},
              ],
              'selected': selectedSim,
            };
          case 'getMessages':
            return messages;
          case 'deleteMessage':
            messages.removeWhere(
                (m) => m['id'] == (call.arguments as Map)['messageId']);
            return true;
        }
        return null;
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    await SmsStore.instance.init();
    await tester.pumpWidget(MaterialApp(
      home: ThreadScreen(
        conversation: Conversation(
          threadId: 7,
          address: '+919876543210',
          displayName: 'Asha',
          isContact: true,
          snippet: '',
          date: DateTime(2026),
          unread: 0,
          category: SmsCategory.personal,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('tapping the name shows contact actions', (tester) async {
    await open(tester);
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(find.text('Copy number'), findsOneWidget);
    await tester.tap(find.text('View contact'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'openContact');
    await tester.tap(find.byTooltip('Call'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'uri': 'tel:+919876543210'});
  });

  testWidgets('several messages can be copied and deleted', (tester) async {
    await open(tester);
    Future<void> pickBoth() async {
      await tester.longPress(find.text('second'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select messages'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('first'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
    }

    await pickBoth();
    await tester.tap(find.byTooltip('Copy'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    final copied = calls.lastWhere((c) => c.method == 'Clipboard.setData');
    expect((copied.arguments as Map)['text'], 'first\nsecond');

    await pickBoth();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'deleteMessage').length, 2);
    expect(find.text('first'), findsNothing);
  });

  testWidgets('the SIM is shown and can be changed', (tester) async {
    await open(tester);
    expect(find.textContaining('Sent · SIM 2'), findsOneWidget);
    expect(find.text('Send with SIM 1 · Airtel'), findsOneWidget);
    await tester.tap(find.byTooltip('Choose SIM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SIM 2 · Jio'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    final sent = calls.lastWhere((c) => c.method == 'sendSms');
    expect((sent.arguments as Map)['sim'], 9);
  });

  testWidgets('with no SIM decided, sending asks first', (tester) async {
    selectedSim = null;
    addTearDown(() => selectedSim = 5);
    await open(tester);
    expect(find.text('Choose SIM'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'sendSms'), isEmpty);
    await tester.tap(find.text('SIM 1 · Airtel'));
    await tester.pumpAndSettle();
    final sent = calls.lastWhere((c) => c.method == 'sendSms');
    expect((sent.arguments as Map)['sim'], 5);
  });

  testWidgets('the default SIM can be set from chat and Settings',
      (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Choose SIM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use SIM 1 for new chats'));
    await tester.pumpAndSettle();
    expect(calls.lastWhere((c) => c.method == 'updateSettings').arguments,
        {'defaultSim': 5});

    await tester.pumpWidget(
        const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('SIM for new chats'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SIM for new chats'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask me'));
    await tester.pumpAndSettle();
    expect(calls.lastWhere((c) => c.method == 'updateSettings').arguments,
        {'defaultSim': SmsStore.simAsk});
  });

  testWidgets('saved RCS cards show their buttons and cannot be resent',
      (tester) async {
    extra = {
      'id': -4,
      'body': 'Card title',
      'date': 3000,
      'status': 'failed',
      'media': [
        {'id': 8, 'type': 'video/mp4'},
      ],
      'links': [
        {'label': 'Shop', 'uri': 'https://a.in/s'},
      ],
    };
    addTearDown(() => extra = null);
    await open(tester);
    expect(find.text('Card title'), findsOneWidget);
    expect(find.text('Not sent'), findsOneWidget);
    expect(find.text('Not sent. Tap to try again'), findsNothing);
    await tester.tap(find.text('Shop'));
    await tester.pump();
    expect(calls.last.arguments, {'uri': 'https://a.in/s'});
    await tester.tap(find.text('Play video'));
    await tester.pump();
    expect(calls.last.arguments, {'id': 8, 'type': 'video/mp4'});
  });
}
