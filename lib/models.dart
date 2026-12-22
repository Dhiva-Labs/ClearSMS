enum SmsCategory { personal, otp, transaction, order, promotion }

SmsCategory categoryFromString(String? s) => switch (s) {
      'otp' => SmsCategory.otp,
      'transaction' => SmsCategory.transaction,
      'order' => SmsCategory.order,
      'promotion' => SmsCategory.promotion,
      _ => SmsCategory.personal,
    };

String categoryToString(SmsCategory c) => switch (c) {
      SmsCategory.otp => 'otp',
      SmsCategory.transaction => 'transaction',
      SmsCategory.order => 'order',
      SmsCategory.promotion => 'promotion',
      SmsCategory.personal => 'personal',
    };

class Conversation {
  final int threadId;
  final String address;
  final String displayName;
  final bool isContact;
  final String snippet;
  final DateTime date;
  final int unread;
  final SmsCategory category;

  Conversation({
    required this.threadId,
    required this.address,
    required this.displayName,
    required this.isContact,
    required this.snippet,
    required this.date,
    required this.unread,
    required this.category,
  });

  factory Conversation.fromMap(Map<dynamic, dynamic> m) => Conversation(
        threadId: (m['threadId'] as num).toInt(),
        address: m['address'] as String? ?? '',
        displayName: m['displayName'] as String? ?? '',
        isContact: m['isContact'] as bool? ?? false,
        snippet: m['snippet'] as String? ?? '',
        date: DateTime.fromMillisecondsSinceEpoch((m['date'] as num?)?.toInt() ?? 0),
        unread: (m['unread'] as num?)?.toInt() ?? 0,
        category: categoryFromString(m['category'] as String?),
      );
}

enum MessageStatus { received, sending, sent, failed }

class Message {
  final int id;
  final String address;
  final String body;
  final DateTime date;
  final MessageStatus status;
  final String? otp;

  /// 1 or 2; null if unknown or no longer in the phone.
  final int? sim;
  final List<Media> media;

  /// Why this may be a scam; null if it looks fine or warnings are off.
  final String? warning;

  /// Buttons of an RCS business message: label and address.
  final List<(String, String)> links;

  Message({
    required this.id,
    required this.address,
    required this.body,
    required this.date,
    required this.status,
    this.otp,
    this.sim,
    this.media = const [],
    this.warning,
    this.links = const [],
  });

  /// A picture or RCS message saved on the phone. These can't be sent again.
  bool get isMms => id < 0;

  bool get isIncoming => status == MessageStatus.received;

  factory Message.fromMap(Map<dynamic, dynamic> m) => Message(
        id: (m['id'] as num).toInt(),
        address: m['address'] as String? ?? '',
        body: m['body'] as String? ?? '',
        date: DateTime.fromMillisecondsSinceEpoch((m['date'] as num?)?.toInt() ?? 0),
        status: switch (m['status']) {
          'sending' => MessageStatus.sending,
          'sent' => MessageStatus.sent,
          'failed' => MessageStatus.failed,
          _ => MessageStatus.received,
        },
        otp: m['otp'] as String?,
        warning: m['warning'] as String?,
        sim: (m['sim'] as num?)?.toInt(),
        media: [
          for (final e in (m['media'] as List? ?? const []).cast<Map>())
            Media((e['id'] as num).toInt(), e['type'] as String),
        ],
        links: [
          for (final e in (m['links'] as List? ?? const []).cast<Map>())
            (e['label'] as String, e['uri'] as String),
        ],
      );
}

/// A picture, video or sound in a message.
class Media {
  final int id;
  final String type;
  const Media(this.id, this.type);

  bool get isImage => type.startsWith('image/');
  bool get isVideo => type.startsWith('video/');
}

/// A SIM in the phone.
class Sim {
  final int id;
  final int number;
  final String name;
  const Sim(this.id, this.number, this.name);

  String get description {
    // Unnamed SIMs are often called just "SIM1".
    final unnamed =
        name.isEmpty || name.replaceAll(' ', '').toUpperCase() == 'SIM$number';
    return unnamed ? 'SIM $number' : 'SIM $number · $name';
  }
}

/// Someone to write to: a phone contact or an existing conversation.
class Recipient {
  final String name;
  final String address;
  const Recipient(this.name, this.address);
}

/// Why Android opened the app: a notification tap ([threadId]) or an `sms:`
/// link from another app ([address] and [body]).
class LaunchRequest {
  final int? threadId;
  final String address;
  final String body;
  const LaunchRequest({this.threadId, this.address = '', this.body = ''});

  factory LaunchRequest.fromMap(Map<dynamic, dynamic> m) => LaunchRequest(
        threadId: (m['threadId'] as num?)?.toInt(),
        address: m['address'] as String? ?? '',
        body: m['body'] as String? ?? '',
      );
}

final _dialable = RegExp(r'^\+?\d{3,15}$');
final _punctuation = RegExp(r'[\s().-]');
final _letter = RegExp(r'[A-Za-z]');

/// Whether [address] is a number a text can be sent to.
bool isDialable(String address) =>
    _dialable.hasMatch(address.replaceAll(_punctuation, ''));

/// Business sender IDs such as "VM-HDFCBK" cannot receive replies.
bool canReplyTo(String address) => !address.contains(_letter);

/// Letter for a person's avatar, or null when an icon fits better.
String? avatarInitial(Conversation c) {
  final isPerson = c.isContact || c.category == SmsCategory.personal;
  if (!isPerson || c.displayName.isEmpty) return null;
  final first = String.fromCharCode(c.displayName.runes.first);
  // Numbers get an icon; names in any script keep their first letter.
  return RegExp(r'\p{L}', unicode: true).hasMatch(first)
      ? first.toUpperCase()
      : null;
}
