import 'package:flutter/material.dart';

import '../sms_store.dart';
import 'privacy_screen.dart';

/// Shown until ClearSMS is the default SMS app. Google Play requires this
/// step, with a clear explanation, before any SMS permission is requested.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 48, 24, 16),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(Icons.mark_chat_read_rounded,
                        size: 56, color: scheme.primary),
                  ),
                  const SizedBox(height: 20),
                  Text('Welcome to ClearSMS',
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 24),
                  const _Point(
                    icon: Icons.inbox_rounded,
                    title: 'A sorted inbox',
                    text: 'Personal messages, transactions, orders, codes and '
                        'promotions each get their own tab.',
                  ),
                  const _Point(
                    icon: Icons.lock_outline_rounded,
                    title: 'Your messages stay here',
                    text: 'ClearSMS reads your SMS and contact names to show and '
                        'sort messages. This happens on your phone. The app has '
                        'no internet access.',
                  ),
                  const _Point(
                    icon: Icons.info_outline_rounded,
                    title: 'Text messages only',
                    text: 'Picture messages (MMS) and RCS chats are not '
                        'supported while ClearSMS is your default app. You can '
                        'switch back at any time.',
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: SmsStore.instance.requestDefaultSmsApp,
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52)),
                    child: const Text('Set as default SMS app'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const PrivacyScreen()),
                    ),
                    child: const Text('Privacy policy'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _Point({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(text,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
