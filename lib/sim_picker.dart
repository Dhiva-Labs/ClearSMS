import 'package:flutter/material.dart';

import 'models.dart';
import 'sms_store.dart';

/// Shows which SIM a text goes out on; tap to change it. Takes no space on
/// phones with a single SIM.
class SimPicker extends StatelessWidget {
  static const _makeDefault = -100;

  final List<Sim> sims;
  final int? selected;
  final ValueChanged<int> onChanged;
  const SimPicker({
    super.key,
    required this.sims,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (sims.length < 2) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final current = sims.where((s) => s.id == selected).firstOrNull;
    return Align(
      alignment: Alignment.centerLeft,
      child: PopupMenuButton<int>(
        tooltip: 'Choose SIM',
        initialValue: current?.id,
        onSelected: (id) {
          if (id != _makeDefault) return onChanged(id);
          SmsStore.instance.updateSettings(defaultSim: current!.id);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('New chats will use ${current.description}'),
          ));
        },
        itemBuilder: (_) => [
          for (final s in sims)
            PopupMenuItem(value: s.id, child: Text(s.description)),
          if (current != null &&
              SmsStore.instance.defaultSim != current.id) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
              value: _makeDefault,
              child: Text('Use SIM ${current.number} for new chats'),
            ),
          ],
        ],
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.sim_card_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  current == null
                      ? 'Choose SIM'
                      : 'Send with ${current.description}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: scheme.primary, fontWeight: FontWeight.w600),
                ),
              ),
              Icon(Icons.arrow_drop_down_rounded, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks which SIM to send with; null if the user backs out.
Future<int?> chooseSim(BuildContext context, List<Sim> sims) =>
    showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Send with', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final s in sims)
              ListTile(
                leading: const Icon(Icons.sim_card_outlined),
                title: Text(s.description),
                onTap: () => Navigator.pop(context, s.id),
              ),
          ],
        ),
      ),
    );
