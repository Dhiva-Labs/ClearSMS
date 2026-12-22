import 'package:clear_sms/main.dart';
import 'package:clear_sms/sms_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('messages are not read before ClearSMS is the default app',
      (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('clear_sms/core'),
      (call) async {
        calls.add(call.method);
        return call.method == 'isDefaultSmsApp' ? false : null;
      },
    );

    await SmsStore.instance.init();
    await tester.pumpWidget(const ClearSmsApp());
    await tester.pumpAndSettle();

    expect(find.text('Welcome to ClearSMS'), findsOneWidget);
    expect(calls, isNot(contains('getConversations')));

    await tester.tap(find.text('Set as default SMS app'));
    expect(calls, contains('requestDefaultSmsApp'));
  });
}
