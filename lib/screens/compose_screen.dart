import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../sim_picker.dart';
import '../sms_store.dart';
import 'thread_screen.dart';

class ComposeScreen extends StatefulWidget {
  final String address;
  final String body;
  const ComposeScreen({super.key, this.address = '', this.body = ''});

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final _toController = TextEditingController(text: widget.address);
  late final _bodyController = TextEditingController(text: widget.body);
  final _bodyFocus = FocusNode();
  List<Recipient> _suggestions = const [];

  /// The picked suggestion. Editing the "To" field clears it.
  Recipient? _picked;
  Timer? _debounce;
  bool _sending = false;
  List<Sim> _sims = const [];
  int? _sim;

  /// Whether the user chose [_sim], so that picking a contact keeps it.
  bool _simChosen = false;

  @override
  void initState() {
    super.initState();
    _loadSims();
  }

  Future<void> _loadSims() async {
    // Someone already written to: keep using that chat's SIM.
    final to = _key(_picked?.address ?? widget.address);
    int? threadId;
    if (to.isNotEmpty) {
      for (final c in SmsStore.instance.conversations) {
        if (canReplyTo(c.address) && _key(c.address) == to) {
          threadId = c.threadId;
          break;
        }
      }
    }
    final (sims, selected) = await SmsStore.instance.getSims(threadId);
    if (!mounted) return;
    setState(() {
      _sims = sims;
      if (!_simChosen) _sim = selected;
    });
  }

  void _setSim(int id) => setState(() {
        _sim = id;
        _simChosen = true;
      });

  @override
  void dispose() {
    _debounce?.cancel();
    _toController.dispose();
    _bodyController.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _onToChanged(String _) {
    _picked = null;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _search);
  }

  Future<void> _search() async {
    final text = _toController.text;
    final q = text.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    final contacts = await SmsStore.instance.searchContacts(q);
    // Typed on, picked someone or left while the search ran.
    if (!mounted || _picked != null || _toController.text != text) return;
    final known = {for (final r in contacts) _key(r.address)};
    final recent = SmsStore.instance.conversations
        .where((c) =>
            canReplyTo(c.address) &&
            (c.displayName.toLowerCase().contains(q) ||
                c.address.contains(q)) &&
            !known.contains(_key(c.address)))
        .take(5)
        .map((c) => Recipient(c.displayName, c.address));
    setState(() => _suggestions = [...contacts, ...recent]);
  }

  /// Same number with or without the country code.
  static String _key(String address) {
    final digits = address.replaceAll(RegExp(r'\D'), '');
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  void _pick(Recipient r) {
    _debounce?.cancel();
    setState(() {
      _picked = r;
      _toController.text = r.name;
      _suggestions = const [];
    });
    _loadSims();
    _bodyFocus.requestFocus();
  }

  void _showError(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send() async {
    final to = _picked?.address ?? _toController.text.trim();
    final body = _bodyController.text.trim();
    if (to.isEmpty || body.isEmpty || _sending) return;
    if (!isDialable(to)) {
      _showError('Pick a contact or enter a phone number.');
      return;
    }
    if (_sims.length > 1 && _sim == null) {
      final chosen = await chooseSim(context, _sims);
      if (chosen == null || !mounted || _sending) return;
      _setSim(chosen);
    }
    setState(() => _sending = true);
    try {
      final threadId = await SmsStore.instance.sendSms(to, body, sim: _sim);
      if (!mounted) return;
      final conversation = SmsStore.instance.conversationFor(threadId);
      final navigator = Navigator.of(context);
      if (conversation == null) {
        navigator.pop();
      } else {
        navigator.pushReplacement(MaterialPageRoute(
          builder: (_) => ThreadScreen(conversation: conversation),
        ));
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _sending = false);
      _showError(sendErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('New message')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _toController,
              onChanged: _onToChanged,
              autofocus: widget.address.isEmpty,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _bodyFocus.requestFocus(),
              decoration: InputDecoration(
                labelText: 'To',
                hintText: 'Name or phone number',
                prefixIcon: const Icon(Icons.person_outline_rounded),
                filled: true,
                fillColor: scheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _suggestions.length,
              itemBuilder: (context, i) {
                final r = _suggestions[i];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.primary.withValues(alpha: 0.12),
                    child: Icon(Icons.person_rounded, color: scheme.primary),
                  ),
                  title: Text(r.name),
                  subtitle: r.name == r.address ? null : Text(r.address),
                  onTap: () => _pick(r),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SimPicker(sims: _sims, selected: _sim, onChanged: _setSim),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _bodyController,
                      focusNode: _bodyFocus,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Text message',
                        filled: true,
                        fillColor: scheme.surfaceContainerHigh,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(26),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: FilledButton(
                      onPressed: _sending ? null : _send,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: _sending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send_rounded,
                              size: 22, semanticLabel: 'Send'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
