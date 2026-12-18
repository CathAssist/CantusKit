part of '../musicxml.dart';

double _metronome(XmlElement mark) {
  const quarters = <String, double>{
    'breve': 8,
    'whole': 4,
    'half': 2,
    'quarter': 1,
    'eighth': 0.5,
    '16th': 0.25,
    '32nd': 0.125,
    '64th': 0.0625,
  };
  final beat = quarters[_text(mark, 'beat-unit')];
  final bpm = double.tryParse(_text(mark, 'per-minute') ?? '');
  if (beat == null ||
      bpm == null ||
      mark.findElements('beat-unit').length != 1) {
    throw UnsupportedError('Complex metronome marking without sound tempo');
  }
  var scale = beat;
  var dot = beat;
  for (final _ in mark.findElements('beat-unit-dot')) {
    dot /= 2;
    scale += dot;
  }
  return bpm * scale;
}

int _offsetTick(int cursor, int? unit, XmlElement? offset) {
  if (offset == null) return cursor;
  if (unit == null) {
    throw const FormatException('Missing divisions for offset');
  }
  final value = _integer(offset.innerText);
  if (value < -0x7fffffff || value > 0x7fffffff) {
    throw const FormatException('Excessive offset');
  }
  return cursor + value * unit;
}

void _direction(
  XmlElement e,
  _Bar bar,
  String part,
  int cursor,
  int? unit,
  void Function(String) report,
) {
  final direct = e.name.local == 'sound';
  final sound = direct ? e : e.getElement('sound');
  if (sound != null) {
    if (sound.getElement('dacapo') != null ||
        sound.getElement('fine') != null) {
      throw UnsupportedError('Expected D.C. and Fine as sound attributes');
    }
    for (final name in ['forward-repeat', 'time-only', 'swing']) {
      if (sound.getAttribute(name) != null || sound.getElement(name) != null) {
        throw UnsupportedError('Sound $name');
      }
    }
    for (final name in ['midi-instrument', 'instrument-change', 'play']) {
      if (sound.getElement(name) != null) report(name);
    }
  }
  String? symbol;
  XmlElement? metronome;
  final outer = direct ? null : e.getElement('offset');
  // A nested sound offset overrides a direction offset. Direction offsets
  // are visual only unless sound="yes" is explicit.
  final offset =
      sound?.getElement('offset') ??
      (outer?.getAttribute('sound') == 'yes' ? outer : null);
  late final tick = _offsetTick(cursor, unit, offset);
  if (sound != null) {
    for (final key in ['segno', 'coda', 'dalsegno', 'tocoda']) {
      if (sound.getElement(key) != null) {
        throw UnsupportedError('Expected sound attribute $key');
      }
      if (sound.getAttribute(key) case final target?) {
        bar.navigation.jump(key, tick, target: target.trim());
      }
    }
  }
  for (final group in e.findElements('direction-type')) {
    // MusicXML permits several formatted runs in a single words direction.
    // Only a complete phrase may qualify for the legacy D.C./Fine convention.
    final runs = group.findElements('words');
    if (runs.isNotEmpty && e.getAttribute('print-object') != 'no') {
      final text = runs
          .where((w) => w.getAttribute('print-object') != 'no')
          .map((w) => w.innerText)
          .join()
          .trim()
          .replaceAll(RegExp(r'[\r\n]+'), ' ');
      if (text.isNotEmpty) {
        final printed = _offsetTick(cursor, unit, outer);
        final isFine = _fineText.hasMatch(text);
        final dc = _daCapoText.hasMatch(text);
        if (isFine || dc) {
          bar.navigation.jump(isFine ? 'fine' : 'dacapo', printed, text: true);
        }
        // Fine without a return is just an ordinary printed label.
        if (!dc) {
          bar.words.add((
            tick: printed,
            part: part,
            staff: _text(e, 'staff'),
            voice: _text(e, 'voice'),
            text: text,
          ));
        }
      }
    }
    for (final d in group.childElements) {
      switch (d.name.local) {
        case 'metronome':
          metronome = d;
        case 'dynamics':
          symbol = d.childElements
              .map(
                (s) => s.name.local == 'other-dynamics'
                    ? s.innerText.trim()
                    : s.name.local,
              )
              .join(' ');
        case 'segno' || 'coda':
          // Paired sound destinations are drawn once across all parts.
          if (sound?.getAttribute(d.name.local) == null) report(d.name.local);
        case 'words' || 'rehearsal':
          break;
        default:
          report(d.name.local);
      }
    }
  }
  final tempo = sound?.getAttribute('tempo');
  final dynamics = sound?.getAttribute('dynamics');
  final dc = sound?.getAttribute('dacapo');
  final fine = sound?.getAttribute('fine');
  if (tempo == null &&
      metronome == null &&
      dynamics == null &&
      dc == null &&
      fine == null &&
      symbol == null) {
    return;
  }

  if (dc != null && dc != 'yes' || fine != null && fine != 'yes') {
    throw UnsupportedError('Expected dacapo or fine with value yes');
  }
  if (dc != null) bar.navigation.jump('dacapo', tick);
  if (fine != null) bar.navigation.jump('fine', tick);
  if (tempo != null || metronome != null) {
    final bpm = tempo != null ? _decimal(tempo) : _metronome(metronome!);
    final existing = bar.tempos[tick];
    if (!bpm.isFinite || bpm <= 0 || existing != null && existing != bpm) {
      throw FormatException('Invalid or conflicting tempo at tick $tick');
    }
    bar.tempos[tick] = bpm;
  }
  if (dynamics != null || symbol != null) {
    bar.dynamics.add((
      tick: tick,
      part: part,
      staff: _text(e, 'staff'),
      voice: _text(e, 'voice'),
      percent: dynamics == null ? null : _decimal(dynamics, min: 0),
      symbol: symbol,
    ));
  }
}
