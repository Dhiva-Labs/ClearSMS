import 'package:clear_sms/models.dart';
import 'package:flutter_test/flutter_test.dart';

Conversation conversation({
  String name = 'Asha',
  bool isContact = true,
  SmsCategory category = SmsCategory.personal,
}) =>
    Conversation(
      threadId: 1,
      address: '+919876543210',
      displayName: name,
      isContact: isContact,
      snippet: '',
      date: DateTime(2026),
      unread: 0,
      category: category,
    );

void main() {
  test('only real numbers can be texted', () {
    expect(isDialable('+91 98765-43210'), isTrue);
    expect(isDialable('56161'), isTrue);
    expect(isDialable('Asha'), isFalse);
    expect(isDialable('VM-HDFCBK'), isFalse);
  });

  test('business senders cannot be replied to', () {
    expect(canReplyTo('+919876543210'), isTrue);
    expect(canReplyTo('VM-HDFCBK-S'), isFalse);
  });

  test('avatar uses a letter for people and an icon otherwise', () {
    expect(avatarInitial(conversation()), 'A');
    expect(avatarInitial(conversation(name: 'அருண்')), 'அ');
    expect(avatarInitial(conversation(name: '+919876543210')), isNull);
    expect(
      avatarInitial(conversation(
          name: 'VM-SHOPIT',
          isContact: false,
          category: SmsCategory.promotion)),
      isNull,
    );
  });

  test('message status is read from the platform map', () {
    final m = Message.fromMap({'id': 1, 'date': 0, 'status': 'failed'});
    expect(m.status, MessageStatus.failed);
    expect(m.isIncoming, isFalse);
  });

  test('a SIM without its own name is not named twice', () {
    expect(const Sim(5, 1, 'SIM1').description, 'SIM 1');
    expect(const Sim(5, 1, '').description, 'SIM 1');
    expect(const Sim(9, 2, 'Jio').description, 'SIM 2 · Jio');
  });
}
