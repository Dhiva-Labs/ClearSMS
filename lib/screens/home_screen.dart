import 'package:flutter/material.dart';

import '../format.dart';
import '../main.dart';
import '../models.dart';
import '../sms_store.dart';
import 'compose_screen.dart';
import 'settings_screen.dart';
import 'thread_screen.dart';
import 'welcome_screen.dart';

const _kTabFocused = 'focused';
const _kTabAll = 'all';

/// Tabs in the order they are shown and swiped through.
const _tabs = <(String, String, IconData?)>[
  (_kTabFocused, 'Focused', Icons.bolt_rounded),
  ('personal', 'Personal', Icons.person_rounded),
  ('transaction', 'Transactions', Icons.account_balance_rounded),
  ('order', 'Orders', Icons.local_shipping_rounded),
  ('otp', 'OTP', Icons.key_rounded),
  ('promotion', 'Promos', Icons.campaign_rounded),
  (_kTabAll, 'All', null),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String _tab = _kTabFocused;
  String _query = '';
  final _searchController = TextEditingController();
  final _tabKeys = {for (final (id, _, _) in _tabs) id: GlobalKey()};

  /// Threads picked with a long press; not empty means selection mode.
  final _selected = <int>{};

  /// How far the list is moved sideways by a swipe between tabs.
  late final AnimationController _slide;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController.unbounded(vsync: this, value: 0);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Default-app status and the message store can change while we're in the
    // background (settings toggle, other apps); re-sync on return.
    if (state == AppLifecycleState.resumed) {
      SmsStore.instance.resync();
    }
  }

  Set<SmsCategory> _categoriesIn(SmsStore store, String tab) => switch (tab) {
    _kTabFocused => store.focusCategories,
    _kTabAll => SmsCategory.values.toSet(),
    _ => {categoryFromString(tab)},
  };

  void _showTab(String id) {
    setState(() {
      _tab = id;
      _selected.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _tabKeys[id]?.currentContext;
      if (chip == null) return;
      Scrollable.ensureVisible(
        chip,
        alignment: 0.5,
        duration: const Duration(milliseconds: 220),
      );
    });
  }

  /// The tab [step] places away, or null past either end.
  String? _neighbour(int step) {
    final i = _tabs.indexWhere((t) => t.$1 == _tab) + step;
    return i < 0 || i >= _tabs.length ? null : _tabs[i].$1;
  }

  void _onSwipe(DragUpdateDetails details) {
    final next = _slide.value + details.delta.dx;
    // Drag heavily when there is no tab on that side.
    final atEnd = _neighbour(next < 0 ? 1 : -1) == null;
    _slide.value = atEnd ? _slide.value + details.delta.dx / 4 : next;
  }

  void _onSwipeEnd(DragEndDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    final offset = _slide.value;
    final velocity = details.velocity.pixelsPerSecond.dx;
    final flung = velocity.abs() > 400;
    final far = flung ? velocity * offset > 0 : offset.abs() > width / 3;
    final target = far ? _neighbour(offset < 0 ? 1 : -1) : null;
    if (target != null) {
      _showTab(target);
      // The new list comes in from the side the old one was pulled from.
      _slide.value = offset < 0 ? offset + width : offset - width;
    }
    _settle();
  }

  void _settle() => _slide.animateTo(
    0,
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
  );

  Widget _sliding(Widget child, {Key? key}) => AnimatedBuilder(
    key: key,
    animation: _slide,
    builder: (_, child) =>
        Transform.translate(offset: Offset(_slide.value, 0), child: child),
    child: child,
  );

  void _toggle(int threadId) => setState(() {
    if (!_selected.remove(threadId)) _selected.add(threadId);
  });

  Future<void> _markSelectedRead() async {
    final ids = _selected.toList();
    setState(_selected.clear);
    await SmsStore.instance.markThreadsRead(ids);
  }

  Future<void> _deleteSelected(List<Conversation> chosen) async {
    final one = chosen.length == 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          one
              ? 'Delete conversation?'
              : 'Delete ${chosen.length} conversations?',
        ),
        content: Text(
          one
              ? 'All messages with ${chosen.single.displayName} will be deleted from this phone.'
              : 'All messages in these conversations will be deleted from this phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(_selected.clear);
    final failed = await SmsStore.instance.deleteThreads([
      for (final c in chosen) c.threadId,
    ]);
    if (failed > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not delete. ClearSMS must be the default SMS app to delete messages.',
          ),
        ),
      );
    }
  }

  Widget _appBar(List<Conversation> conversations, List<Conversation> chosen) {
    if (chosen.isEmpty) {
      return SliverAppBar.large(
        title: const Text(
          'Messages',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_tab == 'personal')
            IconButton(
              icon: const Icon(Icons.open_in_new_rounded),
              tooltip: 'Open Google Messages',
              onPressed: () => switchToGoogleMessages(context),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      );
    }
    return SliverAppBar.large(
      leading: IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: 'Cancel selection',
        onPressed: () => setState(_selected.clear),
      ),
      title: Text(
        '${chosen.length} selected',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.select_all_rounded),
          tooltip: 'Select all',
          onPressed: () => setState(
            () => _selected.addAll(conversations.map((c) => c.threadId)),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.mark_email_read_outlined),
          tooltip: 'Mark as read',
          onPressed: _markSelectedRead,
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline_rounded),
          tooltip: 'Delete',
          onPressed: () => _deleteSelected(chosen),
        ),
      ],
    );
  }

  List<Conversation> _visible(SmsStore store) {
    final categories = _categoriesIn(store, _tab);
    final q = _query.trim().toLowerCase();
    return [
      for (final c in store.conversations)
        if (categories.contains(c.category) &&
            (q.isEmpty ||
                c.displayName.toLowerCase().contains(q) ||
                c.address.toLowerCase().contains(q) ||
                c.snippet.toLowerCase().contains(q)))
          c,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SmsStore.instance,
      builder: (context, _) {
        final store = SmsStore.instance;
        if (!store.isDefaultSmsApp) {
          return store.loading
              ? const Scaffold(body: SizedBox.shrink())
              : const WelcomeScreen();
        }
        final conversations = _visible(store);
        final scheme = Theme.of(context).colorScheme;
        // Only what is on screen counts: a search or an incoming message can
        // move a picked chat out of this tab.
        final chosen = [
          for (final c in conversations)
            if (_selected.contains(c.threadId)) c,
        ];
        final selecting = chosen.isNotEmpty;

        final page = Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const ComposeScreen())),
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Compose'),
          ),
          body: RefreshIndicator(
            onRefresh: store.refresh,
            child: GestureDetector(
              onHorizontalDragUpdate: selecting ? null : _onSwipe,
              onHorizontalDragEnd: selecting ? null : _onSwipeEnd,
              onHorizontalDragCancel: selecting ? null : _settle,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  _appBar(conversations, chosen),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: 'Search conversations',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                ),
                          filled: true,
                          fillColor: scheme.surfaceContainerHigh,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(child: _tabChips(store)),
                  if (_tab == _kTabFocused)
                    SliverToBoxAdapter(child: _focusedInfoRow(store)),
                  if (_tab == 'promotion' && store.autoDeletePromos)
                    SliverToBoxAdapter(child: _promoInfoRow(store)),
                  if (store.loading)
                    const SliverFillRemaining(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (store.loadFailed)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _loadError(context, store),
                    )
                  else if (conversations.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _sliding(_emptyState(context)),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 96),
                      sliver: SliverList.builder(
                        itemCount: conversations.length,
                        itemBuilder: (context, i) {
                          final c = conversations[i];
                          return _sliding(
                            key: ValueKey(c.threadId),
                            _ConversationTile(
                              conversation: c,
                              selected: _selected.contains(c.threadId),
                              onTap: selecting
                                  ? () => _toggle(c.threadId)
                                  : () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            ThreadScreen(conversation: c),
                                      ),
                                    ),
                              onLongPress: () => _toggle(c.threadId),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(_selected.clear);
          },
          child: page,
        );
      },
    );
  }

  Widget _tabChips(SmsStore store) {
    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          spacing: 8,
          children: [
            for (final (id, label, icon) in _tabs)
              _tabChip(store, id, label, icon),
          ],
        ),
      ),
    );
  }

  Widget _tabChip(SmsStore store, String id, String label, IconData? icon) {
    final selected = _tab == id;
    final unread = store.unreadIn(_categoriesIn(store, id));
    return FilterChip(
      key: _tabKeys[id],
      selected: selected,
      showCheckmark: false,
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 18,
              color: selected
                  ? Theme.of(context).colorScheme.onSecondaryContainer
                  : null,
            ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (unread > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$unread',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide.none,
      ),
      onSelected: (_) => _showTab(id),
    );
  }

  /// Slim strip under the chips: what Focused currently shows + edit.
  Widget _focusedInfoRow(SmsStore store) {
    final scheme = Theme.of(context).colorScheme;
    final ordered = [
      SmsCategory.personal,
      SmsCategory.transaction,
      SmsCategory.order,
      SmsCategory.otp,
      SmsCategory.promotion,
    ].where(store.focusCategories.contains);
    final labels = ordered.map((c) => categoryStyle(c).label).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
      child: Row(
        children: [
          Icon(Icons.bolt_rounded, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              labels.isEmpty ? 'Nothing selected' : labels,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          TextButton(
            onPressed: () => showFocusEditSheet(context),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }

  /// Slim strip on the Promos tab: retention notice + shortcut to change it.
  Widget _promoInfoRow(SmsStore store) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
      child: Row(
        children: [
          Icon(
            Icons.auto_delete_outlined,
            size: 15,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Auto-deleted after ${retentionLabel(store.promoRetentionDays)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            child: const Text('Change'),
          ),
        ],
      ),
    );
  }

  Widget _loadError(BuildContext context, SmsStore store) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              "ClearSMS can't read your messages. Allow SMS access, or turn it "
              'on in Android settings under Apps > ClearSMS > Permissions.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                await store.requestPermissions();
                await store.refresh();
              },
              child: const Text('Allow access'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, text) = switch (_tab) {
      _kTabFocused => (Icons.bolt_rounded, 'No focused messages'),
      'personal' => (Icons.person_rounded, 'No personal messages'),
      'transaction' => (Icons.account_balance_rounded, 'No transactions'),
      'order' => (Icons.local_shipping_rounded, 'No orders or updates'),
      'otp' => (Icons.key_rounded, 'No verification codes'),
      'promotion' => (
        Icons.campaign_rounded,
        'No promotions — enjoy the quiet',
      ),
      _ => (Icons.forum_outlined, 'No messages yet'),
    };
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 72, color: scheme.outlineVariant),
          const SizedBox(height: 16),
          Text(
            _query.isNotEmpty ? 'No matches' : text,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

String retentionLabel(int days) => switch (days) {
  7 => '1 week',
  14 => '2 weeks',
  30 => '1 month',
  90 => '3 months',
  _ => '$days days',
};

/// Bottom sheet for choosing which categories the Focused tab shows.
Future<void> showFocusEditSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (context) => ListenableBuilder(
      listenable: SmsStore.instance,
      builder: (context, _) {
        final store = SmsStore.instance;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 4),
                child: Text(
                  'Focused tab shows',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              for (final cat in SmsCategory.values)
                CheckboxListTile(
                  value: store.focusCategories.contains(cat),
                  secondary: Icon(
                    categoryStyle(cat).icon,
                    color: categoryStyle(cat).color,
                  ),
                  title: Text(categoryStyle(cat).label),
                  onChanged: (checked) {
                    final next = {...store.focusCategories};
                    checked == true ? next.add(cat) : next.remove(cat);
                    store.updateSettings(focusCategories: next);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    ),
  );
}

class _ConversationTile extends StatelessWidget {
  final Conversation conversation;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  const _ConversationTile({
    required this.conversation,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final scheme = Theme.of(context).colorScheme;
    final hasUnread = c.unread > 0;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      selected: selected,
      selectedTileColor: scheme.secondaryContainer,
      selectedColor: scheme.onSecondaryContainer,
      leading: selected
          ? CircleAvatar(
              radius: 26,
              backgroundColor: scheme.primary,
              child: Icon(Icons.check_rounded, color: scheme.onPrimary),
            )
          : ConversationAvatar(conversation: c),
      title: Text(
        c.displayName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w500,
          fontSize: 16,
        ),
      ),
      subtitle: Text(
        c.snippet.replaceAll('\n', ' '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: hasUnread ? scheme.onSurface : scheme.onSurfaceVariant,
          fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            listTimestamp(c.date),
            style: TextStyle(
              fontSize: 12,
              color: hasUnread ? scheme.primary : scheme.onSurfaceVariant,
              fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
          const SizedBox(height: 4),
          if (hasUnread)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${c.unread}',
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else
            const SizedBox(height: 18),
        ],
      ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
