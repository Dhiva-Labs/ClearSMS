import 'package:clear_sms/main.dart';
import 'package:clear_sms/sms_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> _chat(int id, String name, String category) => {
      'threadId': id,
      'address': name,
      'displayName': name,
      'isContact': false,
      'snippet': 'hello',
      'date': 1000,
      'unread': 1,
      'category': category,
    };

void main() {
  final calls = <MethodCall>[];

  Future<void> start(WidgetTester tester) async {
    calls.clear();
    final chats = [
      _chat(1, '+911111111111', 'personal'),
      _chat(2, '+912222222222', 'personal'),
      _chat(3, 'AD-BIGBKT-S', 'order'),
      _chat(4, 'AD-HDFCBK-S', 'transaction'),
    ];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('clear_sms/core'),
      (call) async {
        calls.add(call);
        switch (call.method) {
          case 'isDefaultSmsApp':
          case 'openGoogleMessages':
            return true;
          case 'getConversations':
            return chats;
          case 'deleteThread':
            chats.removeWhere(
                (c) => c['threadId'] == (call.arguments as Map)['threadId']);
            return true;
        }
        return null;
      },
    );
    await SmsStore.instance.init();
    await tester.pumpWidget(const ClearSmsApp());
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, double dx) async {
    await tester.fling(find.byType(ListTile).first, Offset(dx, 0), 1200);
    await tester.pumpAndSettle();
  }

  testWidgets('swiping moves between tabs and stops at the first',
      (tester) async {
    await start(tester);
    expect(find.text('AD-BIGBKT-S'), findsOneWidget);
    await swipe(tester, 300); // Already on the first tab.
    expect(find.text('AD-BIGBKT-S'), findsOneWidget);
    await swipe(tester, -300);
    expect(find.text('+911111111111'), findsOneWidget);
    expect(find.text('AD-HDFCBK-S'), findsNothing);
    await swipe(tester, -300);
    expect(find.text('AD-HDFCBK-S'), findsOneWidget);
    expect(find.text('AD-BIGBKT-S'), findsNothing);
    await swipe(tester, -300);
    expect(find.text('AD-BIGBKT-S'), findsOneWidget);
    expect(find.text('AD-HDFCBK-S'), findsNothing);
  });

  testWidgets('several chats can be selected and deleted', (tester) async {
    await start(tester);
    await tester.longPress(find.text('+911111111111'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AD-BIGBKT-S'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsWidgets);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'deleteThread'), isEmpty);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      calls
          .where((c) => c.method == 'deleteThread')
          .map((c) => (c.arguments as Map)['threadId']),
      [1, 3],
    );
    expect(find.text('+912222222222'), findsOneWidget);
    expect(find.text('Messages'), findsWidgets);
  });

  testWidgets('back leaves selection without deleting', (tester) async {
    await start(tester);
    await tester.longPress(find.text('+911111111111'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('+911111111111'), findsOneWidget);
  });

  testWidgets('the Personal tab and its chats open Google Messages',
      (tester) async {
    await start(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Personal'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open Google Messages'));
    await tester.pump();
    expect(calls.last.method, 'openGoogleMessages');
    expect(calls.last.arguments, {'address': null});

    await tester.tap(find.text('+911111111111'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Open in Google Messages'));
    await tester.pump();
    expect(calls.last.arguments, {'address': '+911111111111'});
  });

  testWidgets('saved RCS messages are off until turned on in Settings',
      (tester) async {
    await start(tester);
    expect(SmsStore.instance.showSavedMms, isFalse);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final option = find.text('Show saved RCS and picture messages');
    await tester.scrollUntilVisible(option, 200,
        scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    calls.clear();
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(calls.first.arguments, {'showSavedMms': true});
    expect(calls.last.method, 'getConversations');
  });
}
