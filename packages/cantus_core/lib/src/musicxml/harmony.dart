part of '../musicxml.dart';

// Common lead-sheet spellings when the exporter supplies no printed suffix.
const _suffixes = {
  'major': '',
  'minor': 'm',
  'augmented': 'aug',
  'diminished': 'dim',
  'dominant': '7',
  'major-seventh': 'maj7',
  'minor-seventh': 'm7',
  'diminished-seventh': 'dim7',
  'augmented-seventh': 'aug7',
  'half-diminished': 'm7♭5',
  'major-minor': 'm(maj7)',
  'major-sixth': '6',
  'minor-sixth': 'm6',
  'dominant-ninth': '9',
  'major-ninth': 'maj9',
  'minor-ninth': 'm9',
  'dominant-11th': '11',
  'major-11th': 'maj11',
  'minor-11th': 'm11',
  'dominant-13th': '13',
  'major-13th': 'maj13',
  'minor-13th': 'm13',
  'suspended-second': 'sus2',
  'suspended-fourth': 'sus4',
  'power': '5',
};

String? _chordPitch(XmlElement element) {
  final name = element.name.local;
  final step = element.getElement('$name-step');
  final letter = step?.innerText.trim() ?? '';
  if (step == null || letter.length != 1 || !'ABCDEFG'.contains(letter)) {
    return null;
  }
  final alter = element.getElement('$name-alter');
  final value = alter == null ? 0 : _decimal(alter.innerText);
  if (value != value.round() || value.abs() > 2) return null;
  final sign = alter?.getAttribute('print-object') == 'no'
      ? ''
      : const ['♭♭', '♭', '', '♯', '♯♯'][value.toInt() + 2];
  return (step.getAttribute('text') ?? letter) + sign;
}

String? _chordText(XmlElement e) {
  final kind = e.findElements('kind').singleOrNull;
  if (kind == null ||
      e
          .findElements('degree')
          .any((d) => d.getAttribute('print-object') != 'no') ||
      e.getElement('function') != null ||
      e.getElement('numeral') != null) {
    return null;
  }
  final name = kind.innerText.trim();
  final custom = kind.getAttribute('text')?.trim();
  final suffix = custom == null || custom.isEmpty ? _suffixes[name] : custom;
  if (name == 'none') return suffix ?? 'N.C.';
  final root = e.findElements('root').singleOrNull;
  if (root == null || suffix == null) return null;
  final pitch = _chordPitch(root);
  if (pitch == null || pitch.isEmpty) return null;
  final bass = e.getElement('bass');
  if (bass == null) {
    if ((_text(e, 'inversion') ?? '0') != '0') return null;
    return '$pitch$suffix';
  }
  final lowest = _chordPitch(bass);
  if (lowest == null || lowest.isEmpty) return null;
  return '$pitch$suffix/$lowest';
}

void _harmony(
  XmlElement e,
  _Bar bar,
  String part,
  int cursor,
  int? unit,
  void Function(String) report,
) {
  if (e.getAttribute('print-object') == 'no') return;
  final text = _chordText(e);
  if (text == null) {
    report('harmony');
    return;
  }
  // A harmony offset is a visual position. It never advances the cursor.
  bar.harmonies.add((
    tick: _offsetTick(cursor, unit, e.getElement('offset')),
    part: part,
    staff: _text(e, 'staff'),
    text: text,
  ));
}
