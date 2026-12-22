import 'package:flutter/material.dart';

import '../app_lock.dart';
import '../main.dart';
import '../models.dart';
import '../sms_store.dart';
import 'home_screen.dart' show retentionLabel;
import 'privacy_screen.dart';

/// One rule for this screen: what can be changed sits on a card and shows its
/// control or its current value. Explanations are plain text beside the cards.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<Sim> _sims = const [];

  SmsStore get _store => SmsStore.instance;

  @override
  void initState() {
    super.initState();
    _loadSims();
  }

  Future<void> _loadSims() async {
    final (sims, _) = await _store.getSims();
    if (mounted) setState(() => _sims = sims);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => CustomScrollView(
          slivers: [
            const SliverAppBar.large(
              title: Text('Settings',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
              sliver: SliverList.list(children: [
                _defaultApp(),
                _focusedTab(),
                _security(),
                if (_sims.length > 1) _sending(),
                _promotions(),
                _notifications(),
                _rcs(),
                _about(),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _defaultApp() {
    final isDefault = _store.isDefaultSmsApp;
    return _Section(
      note: isDefault
          ? null
          : 'ClearSMS can only show and send texts while it is the default.',
      children: [
        _ValueRow(
          title: 'Default SMS app',
          value: isDefault ? 'ClearSMS' : 'Tap to set ClearSMS',
          opensApp: isDefault,
          onTap: isDefault
              ? _store.openDefaultAppsSettings
              : _store.requestDefaultSmsApp,
        ),
      ],
    );
  }

  Widget _focusedTab() => _Section(
        title: 'Focused tab',
        intro: 'Turn on what you want to see first when you open ClearSMS. '
            'Every message type also has its own tab.',
        children: [
          for (final cat in SmsCategory.values)
            _SwitchRow(
              category: categoryStyle(cat),
              title: categoryStyle(cat).label,
              subtitle: switch (cat) {
                SmsCategory.personal => 'People and saved contacts',
                SmsCategory.otp => 'Verification codes',
                SmsCategory.transaction => 'Banks, cards and wallets',
                SmsCategory.order => 'Orders, deliveries and service notices',
                SmsCategory.promotion => 'Offers and marketing',
              },
              value: _store.focusCategories.contains(cat),
              onChanged: (on) {
                final next = {..._store.focusCategories};
                on ? next.add(cat) : next.remove(cat);
                _store.updateSettings(focusCategories: next);
              },
            ),
        ],
      );

  static const _lockDelays = {
    0: 'Right away',
    1: 'After 1 minute',
    5: 'After 5 minutes',
  };
  static const _codeAges = {
    0: 'Never',
    24: 'After 1 day',
    72: 'After 3 days',
    168: 'After 1 week',
  };

  Widget _security() => _Section(
        title: 'Security',
        note: 'App lock covers the app, not notifications. Scam warnings are '
            'worked out on this phone and can miss some.',
        children: [
          _SwitchRow(
            title: 'App lock',
            subtitle: "Fingerprint, face or your phone's screen lock",
            value: _store.appLock,
            onChanged: _changeAppLock,
          ),
          if (_store.appLock)
            _ValueRow(
              title: 'Lock when you leave',
              value: _lockDelays[_store.appLockMinutes] ??
                  'After ${_store.appLockMinutes} minutes',
              onTap: () async {
                final chosen = await _pick(
                    'Lock when you leave', _lockDelays, _store.appLockMinutes);
                if (chosen != null) {
                  await _store.updateSettings(appLockMinutes: chosen);
                }
              },
            ),
          _SwitchRow(
            title: 'Block screenshots',
            subtitle: 'Also hides ClearSMS in recent apps',
            value: _store.blockScreenshots,
            onChanged: (on) => _store.updateSettings(blockScreenshots: on),
          ),
          _SwitchRow(
            title: 'Warn about possible scams',
            subtitle: 'Risky links and fake bank messages',
            value: _store.scamWarnings,
            onChanged: (on) => _store.updateSettings(scamWarnings: on),
          ),
          _ValueRow(
            title: 'Delete verification codes',
            value: _codeAges[_store.otpRetentionHours] ??
                'After ${_store.otpRetentionHours} hours',
            onTap: _changeCodeAge,
          ),
        ],
      );

  /// Both ways need the check: turning it off must not be a way around it.
  Future<void> _changeAppLock(bool on) async {
    final result = await AppLock.instance
        .confirm(on ? 'Turn on app lock' : 'Turn off app lock');
    if (result == 'ok' || (!on && result == 'no_screen_lock')) {
      await _store.updateSettings(appLock: on);
    } else if (result == 'no_screen_lock' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Set a screen lock in Android settings first.'),
      ));
    }
  }

  Future<void> _changeCodeAge() async {
    final old = _store.otpRetentionHours;
    final hours = await _pick('Delete verification codes', _codeAges, old);
    if (hours == null || hours == old || !mounted) return;
    if (hours > 0 && (old == 0 || hours < old)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete old codes?'),
          content: Text(
              'Messages with a verification code are deleted '
              '${_codeAges[hours]!.toLowerCase()}, starting now with the old '
              'ones. Messages from phone numbers and saved contacts are kept. '
              "This can't be undone."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    final deleted = await _store.updateSettings(otpRetentionHours: hours);
    if (deleted > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(deleted == 1
            ? '1 old message deleted'
            : '$deleted old messages deleted'),
      ));
    }
  }

  Widget _sending() {
    final options = {
      SmsStore.simPhoneDefault: "Phone's default",
      for (final s in _sims) s.id: s.description,
      SmsStore.simAsk: 'Ask me',
    };
    // The chosen SIM may have been taken out.
    final current = options.containsKey(_store.defaultSim)
        ? _store.defaultSim
        : SmsStore.simPhoneDefault;
    return _Section(
      title: 'Sending',
      note: 'Other chats keep the SIM you last used there. You can change it '
          'above the message box any time.',
      children: [
        _ValueRow(
          title: 'SIM for new chats',
          value: options[current]!,
          onTap: () async {
            final chosen = await _pick('SIM for new chats', options, current);
            if (chosen != null) await _store.updateSettings(defaultSim: chosen);
          },
        ),
      ],
    );
  }

  Widget _promotions() {
    final days = _store.promoRetentionDays;
    return _Section(
      title: 'Promotions',
      note: 'Messages from saved contacts are never deleted automatically.',
      children: [
        _SwitchRow(
          title: 'Delete old promotions',
          subtitle: _store.autoDeletePromos ? null : 'Off. Nothing is deleted.',
          value: _store.autoDeletePromos,
          onChanged: (on) => _changePromoRules(on, days),
        ),
        if (_store.autoDeletePromos)
          _ValueRow(
            title: 'Keep them for',
            value: retentionLabel(days),
            onTap: () async {
              final chosen = await _pick('Keep promotions for',
                  {for (final d in [7, 14, 30, 90]) d: retentionLabel(d)}, days);
              if (chosen != null) await _changePromoRules(true, chosen);
            },
          ),
      ],
    );
  }

  Widget _notifications() => _Section(
        title: 'Notifications',
        note: 'Promotions arrive silently. Verification codes come with a '
            'Copy button.',
        children: [
          _ValueRow(
            title: 'Sounds and alerts',
            value: 'Set for each message type',
            opensApp: true,
            onTap: _store.openNotificationSettings,
          ),
        ],
      );

  Widget _rcs() => _Section(
        title: 'RCS and picture messages',
        note: 'Android lets only Google Messages send and receive RCS. While '
            'ClearSMS is the default, people reach you by SMS instead. New '
            'picture messages (MMS) give you a notice, not the picture.',
        children: [
          _SwitchRow(
            title: 'Show saved RCS and picture messages',
            subtitle: 'The ones Google Messages saved on this phone, to read '
                'and delete',
            value: _store.showSavedMms,
            onChanged: (on) => _store.updateSettings(showSavedMms: on),
          ),
          _ValueRow(
            title: 'Use RCS',
            value: 'Open Google Messages',
            opensApp: true,
            onTap: () => switchToGoogleMessages(context),
          ),
        ],
      );

  Widget _about() => _Section(
        title: 'Privacy',
        note: 'Messages are sorted on this phone. No ads, no tracking, no '
            'internet access.\n\nClearSMS ${_store.appVersion}',
        children: [
          _ValueRow(
            title: 'Privacy policy',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PrivacyScreen()),
            ),
          ),
        ],
      );

  /// Lets the user pick one of [options]; null if they back out.
  Future<int?> _pick(String title, Map<int, String> options, int current) =>
      showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            child: RadioGroup<int>(
              groupValue: current,
              onChanged: (value) => Navigator.pop(context, value),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: Text(title,
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  for (final MapEntry(:key, :value) in options.entries)
                    RadioListTile(
                      value: key,
                      title: Text(value),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 16),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      );

  /// Turning auto-delete on, or keeping promotions for less time, deletes
  /// messages right away, so ask first.
  Future<void> _changePromoRules(bool enabled, int days) async {
    final store = SmsStore.instance;
    final deletesMore = enabled &&
        (!store.autoDeletePromos || days < store.promoRetentionDays);
    if (deletesMore) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete old promotions?'),
          content: Text(
              'Promotions older than ${retentionLabel(days)} will be deleted '
              "now, and from then on as they get that old. This can't be undone."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    final deleted = await store.updateSettings(
        autoDeletePromos: enabled, promoRetentionDays: days);
    if (deleted > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(deleted == 1
            ? '1 old message deleted'
            : '$deleted old messages deleted'),
      ));
    }
  }
}

/// A card of settings. [intro] and [note] are plain text outside the card.
class _Section extends StatelessWidget {
  final String? title;
  final String? intro;
  final String? note;
  final List<Widget> children;
  const _Section({this.title, this.intro, this.note, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final plain = TextStyle(
        fontSize: 13, height: 1.4, color: scheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Semantics(
                header: true,
                child: Text(title!,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ),
          if (intro != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(intro!, style: plain),
            ),
          Material(
            color: isDark ? const Color(0xFF1C1E26) : Colors.white,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 20,
                      endIndent: 20,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  child,
                ],
              ],
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text(note!, style: plain),
            ),
        ],
      ),
    );
  }
}

const _rowPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 4);

/// Something that is on or off.
class _SwitchRow extends StatelessWidget {
  final CategoryStyle? category;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({
    this.category,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = category;
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      contentPadding: _rowPadding,
      // Grey when off, so the state shows on both ends of the row.
      secondary: c == null
          ? null
          : CircleAvatar(
              radius: 20,
              backgroundColor: value
                  ? c.color.withValues(alpha: 0.16)
                  : scheme.onSurface.withValues(alpha: 0.06),
              child: Icon(c.icon,
                  size: 20,
                  color: value ? c.color : scheme.onSurfaceVariant),
            ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// Something that opens: a choice, whose current [value] is shown, another
/// screen, or with [opensApp] another app.
class _ValueRow extends StatelessWidget {
  final String title;
  final String? value;
  final bool opensApp;
  final VoidCallback onTap;
  const _ValueRow({
    required this.title,
    this.value,
    this.opensApp = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: _rowPadding,
      title: Text(title),
      subtitle: value == null
          ? null
          : Text(value!,
              style: TextStyle(
                  color: scheme.primary, fontWeight: FontWeight.w600)),
      trailing: Icon(
        opensApp ? Icons.open_in_new_rounded : Icons.chevron_right_rounded,
        size: opensApp ? 20 : 24,
        color: scheme.primary,
      ),
      onTap: onTap,
    );
  }
}
