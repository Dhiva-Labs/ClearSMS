// Draws the Google Play graphics from the app's real screens with made-up
// messages. Run it with tool/store_graphics.sh.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clear_sms/main.dart';
import 'package:clear_sms/screens/settings_screen.dart';
import 'package:clear_sms/screens/thread_screen.dart';
import 'package:clear_sms/sms_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _brand = Color(0xFF3D5AFE);

final _now = DateTime.now();
int _ago(int minutes) =>
    _now.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch;

Map<String, Object> _chat(int id, String name, String category, String text,
        int minutes,
        {int unread = 0, bool contact = false}) =>
    {
      'threadId': id,
      'address': contact ? '+91 55555 0123$id' : name,
      'displayName': name,
      'isContact': contact,
      'snippet': text,
      'date': _ago(minutes),
      'unread': unread,
      'category': category,
    };

final _chats = [
  _chat(1, 'Asha', 'personal', 'Lunch on Saturday? The new place is open', 4,
      unread: 2, contact: true),
  _chat(2, 'VM-MYBANK-S', 'transaction',
      'Rs 1,250.00 debited from A/c XX4821 at City Books', 12,
      unread: 1),
  _chat(3, 'AD-GROCER-S', 'order',
      'Order #48213 is out for delivery. Arriving by 6 pm', 38,
      unread: 1),
  _chat(4, 'JD-SIGNIN-S', 'otp', '482 913 is your code to sign in', 51),
  _chat(5, 'Ravi', 'personal', 'Reached home. Thanks for the lift!', 95,
      contact: true),
  _chat(6, 'JM-MYWALT-S', 'transaction',
      'Rs 300.00 credited to your wallet. Balance: Rs 860.00', 170),
  _chat(7, 'TX-RAILWY-S', 'order',
      'Booking confirmed. Coach B2, seat 34. Departs 21:40', 260),
  _chat(8, 'Mum', 'personal', 'Call me when you are free', 320,
      contact: true),
  _chat(9, 'VK-MYCARD-S', 'transaction',
      'Statement for card ending 7730: total due Rs 4,120.00', 1500),
];

const _sims = [
  {'id': 1, 'number': 1, 'name': 'Personal'},
  {'id': 2, 'number': 2, 'name': 'Work'},
];

Map<String, Object> _message(int id, String text, String status, int minutes,
        {int sim = 1}) =>
    {
      'id': id,
      'body': text,
      'date': _ago(minutes),
      'status': status,
      'sim': sim,
    };

/// Newest first, as Android returns them.
final _threads = <int, List<Map<String, Object>>>{
  1: [
    _message(6, 'The new place is open', 'received', 4),
    _message(5, 'Lunch on Saturday?', 'received', 5),
    _message(4, 'Got them, thank you!', 'sent', 64),
    _message(3, 'Left your books with the front desk', 'received', 70),
    _message(2, 'Running ten minutes late, sorry', 'sent', 128, sim: 2),
    _message(1, 'Are you on the way?', 'received', 131),
  ],
  4: [
    {
      ..._message(2, '482 913 is your code to sign in. It expires in 10 minutes.',
          'received', 51),
      'otp': '482913',
    },
    {
      ..._message(1, '775 120 is your code to sign in. It expires in 10 minutes.',
          'received', 1490),
      'otp': '775120',
    },
  ],
  10: [
    {
      ..._message(
          1,
          'Dear customer, your bank account will be blocked today. '
              'Update KYC now: http://kyc-update.example/verify',
          'received',
          9),
      'warning': 'It is about a bank account but came from an ordinary number.',
    },
  ],
};

void main() {
  Future<void> loadFonts() async {
    final dir = '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    for (final (family, files) in [
      ('Roboto', ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold']),
      ('MaterialIcons', ['MaterialIcons-Regular']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        final file = [File('$dir/$f.ttf'), File('$dir/$f.otf')]
            .firstWhere((f) => f.existsSync());
        loader.addFont(
            file.readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
  }

  Future<void> save(WidgetTester tester, GlobalKey key, String path,
      double pixelRatio) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void shot(
    String name,
    String caption, {
    Brightness brightness = Brightness.light,
    String? tab,
    int? thread,
    bool settings = false,
  }) {
    testWidgets(name, (tester) async {
      await tester.runAsync(loadFonts);
      // Tests draw shadows as solid outlines unless told otherwise.
      debugDisableShadows = false;
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 2.5;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('clear_sms/core'),
        (call) async => switch (call.method) {
          'isDefaultSmsApp' => true,
          'getConversations' => [
              ..._chats,
              if (thread == 10)
                _chat(10, '+91 55555 09876', 'personal', '', 9),
            ],
          'getMessages' => _threads[(call.arguments as Map)['threadId']],
          'getSims' => {'sims': _sims, 'selected': 1},
          'getSettings' => {
              'appVersion': '1.0.0',
              if (settings) ...{
                'appLock': true,
                'blockScreenshots': true,
                'scamWarnings': true,
                'otpRetentionHours': 72,
              },
            },
          _ => null,
        },
      );
      await SmsStore.instance.init();

      final key = GlobalKey();
      const screen = Size(392, 648);
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ColoredBox(
            color: _brand,
            child: Column(
              children: [
                SizedBox(
                  height: 120,
                  child: Center(
                    child: Text(
                      caption,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Roboto',
                        color: Colors.white,
                        fontSize: 27,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  child: SizedBox.fromSize(
                    size: screen,
                    child: MediaQuery(
                      data: MediaQueryData(
                        size: screen,
                        devicePixelRatio: 2.5,
                        platformBrightness: brightness,
                      ),
                      child: const ClearSmsApp(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      if (tab != null) {
        await tester.tap(find.widgetWithText(FilterChip, tab));
        await tester.pumpAndSettle();
      }
      if (thread != null || settings) {
        navigatorKey.currentState!.push(MaterialPageRoute(
          builder: (_) => settings
              ? const SettingsScreen()
              : ThreadScreen(
                  conversation: SmsStore.instance.conversationFor(thread!)!),
        ));
        await tester.pumpAndSettle();
      }
      if (settings) {
        await tester.scrollUntilVisible(find.text('Security'), 100,
            scrollable: find.byType(Scrollable).last);
        Scrollable.ensureVisible(tester.element(find.text('Security')),
            alignment: 0.02);
        await tester.pumpAndSettle();
      }
      await save(tester, key, 'store/screenshots/$name.png', 2.5);
      debugDisableShadows = true;
    });
  }

  shot('1-inbox', 'Your texts, sorted');
  shot('2-transactions', 'Money messages in one place', tab: 'Transactions');
  shot('3-codes', 'Copy codes with one tap', thread: 4);
  shot('4-sim', 'Choose the SIM for each text', thread: 1);
  shot('5-scam', 'Optional warnings\nabout possible scams', thread: 10);
  shot('6-security', 'Security you control', settings: true);
  shot('7-dark', 'Light and dark themes', brightness: Brightness.dark);

  testWidgets('feature graphic', (tester) async {
    await tester.runAsync(loadFonts);
    tester.view.physicalSize = const Size(1024, 500);
    tester.view.devicePixelRatio = 1;
    late final ui.Image logo;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(
          File('store/icon-512.png').readAsBytesSync());
      logo = (await codec.getNextFrame()).image;
    });
    final key = GlobalKey();
    const white = TextStyle(fontFamily: 'Roboto', color: Colors.white);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: _brand,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              RawImage(image: logo, width: 380, height: 380),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ClearSMS',
                      style: white.copyWith(
                          fontSize: 92, fontWeight: FontWeight.w700)),
                  Text('Your texts, sorted on your phone',
                      style: white.copyWith(fontSize: 30)),
                ],
              ),
              const SizedBox(width: 50),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await save(tester, key, 'store/feature-graphic.png', 1);
  });
}
