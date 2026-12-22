import 'package:flutter/material.dart';

/// In-app copy of docs/privacy-policy.md. Keep the two in step.
const _sections = [
  (
    'Summary',
    'ClearSMS works entirely on your phone. It has no internet '
        'permission, so it cannot send your messages, contacts or any other '
        'data to Dhiva Labs or anyone else. There are no ads, analytics or '
        'accounts.',
  ),
  (
    'What the app uses',
    'SMS: to show, receive, send, sort and delete your text messages, '
        'and to warn you about possible scams if you turn that on.\n\n'
        'Contacts: to show names and pictures instead of numbers and to let '
        'you pick who to write to.\n\n'
        'Phone: to list the SIMs in your phone, so you can choose which one '
        'sends a text. ClearSMS does not make calls or read your call '
        'history.\n\n'
        'Notifications: to alert you to new messages.\n\n'
        'App lock (optional): Android checks your fingerprint, face or '
        'screen lock and only tells ClearSMS whether it matched.\n\n'
        'SMS access is used only while ClearSMS is your default SMS app.',
  ),
  (
    'Sharing',
    'Dhiva Labs collects nothing and shares nothing. Information leaves '
        'the app only when you choose: a text you send goes through your '
        'mobile operator, like any SMS, and a link, picture, contact or '
        'shared message opens in the app you pick for it.',
  ),
  (
    'Where data is stored',
    'Messages stay in the standard Android message store on your phone, '
        'which other apps you have given SMS access can also read. ClearSMS '
        'stores only your settings itself, in its private storage, and they '
        'are not included in backups.',
  ),
  (
    'Deleting data',
    'You can delete messages and conversations in the app. Old '
        'promotions and verification codes are deleted automatically only '
        'if you turn that on in Settings. Uninstalling ClearSMS removes its '
        'settings; your messages remain on the phone.',
  ),
  (
    'Children',
    'ClearSMS is a general-purpose messaging app and is not directed at '
        'children. It collects no data from anyone.',
  ),
  (
    'Changes',
    'If this policy changes, the new version is published at the same '
        'address with a new date.',
  ),
  (
    'Contact',
    'Dhiva Labs, dhivalabs.com. Questions and requests: '
        'github.com/Dhiva-Labs/ClearSMS/issues',
  ),
];

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy policy')),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            for (final (title, body) in _sections) ...[
              Text(title, style: text.titleMedium),
              const SizedBox(height: 6),
              Text(body, style: text.bodyMedium),
              const SizedBox(height: 20),
            ],
          ],
        ),
      ),
    );
  }
}
