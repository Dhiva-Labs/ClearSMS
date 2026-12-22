/// A piece of message text; [uri] is set when tapping it should open something.
class TextPiece {
  final String text;
  final String? uri;
  const TextPiece(this.text, [this.uri]);
}

final _link = RegExp(
  r'(?<email>\b[\w.+-]+@[\w-]+(?:\.[\w-]+)+)'
  r'|(?<url>\b(?:https?://|www\.)[^\s<>"]+'
  // "bit.ly/abc": without a scheme, only with a path.
  r'|\b(?:[a-z0-9-]+\.)+[a-z]{2,}/[^\s<>"]*)'
  r'|(?<phone>(?<![\w./+-])(?:(?:\+\d{1,3}[ -]?)?\d{5}[ -]?\d{5}'
  r'|1800[ -]?\d{3}[ -]?\d{3,4})(?![\w/-]|\.\d))',
  caseSensitive: false,
);
final _trailing = RegExp(r'''[.,;:!?'")\]]+$''');

/// Splits a message into plain text, web links, email addresses and phone
/// numbers.
List<TextPiece> findLinks(String body) {
  final pieces = <TextPiece>[];
  var end = 0;
  for (final m in _link.allMatches(body)) {
    var text = m[0]!;
    final String uri;
    if (m.namedGroup('email') != null) {
      uri = 'mailto:$text';
    } else if (m.namedGroup('phone') != null) {
      uri = 'tel:${text.replaceAll(RegExp(r'[ -]'), '')}';
    } else {
      // The full stop ending the sentence is not part of the address.
      text = text.replaceFirst(_trailing, '');
      uri = text.toLowerCase().startsWith('http') ? text : 'https://$text';
    }
    if (m.start > end) pieces.add(TextPiece(body.substring(end, m.start)));
    pieces.add(TextPiece(text, uri));
    end = m.start + text.length;
  }
  if (end < body.length) pieces.add(TextPiece(body.substring(end)));
  return pieces;
}
