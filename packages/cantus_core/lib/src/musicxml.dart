import 'package:xml/xml.dart';
import 'model.dart';

int _positive(String? raw) {
  final n = int.tryParse(raw?.trim() ?? '');
  if (n == null || n < 1) {
    throw FormatException('Expected positive integer: $raw');
  }
  return n;
}

String? _text(XmlElement e, String name) =>
    e.getElement(name)?.innerText.trim();

Pitch? _pitch(XmlElement e) {
  if (e.getElement('rest') != null) return null;
  final p = e.getElement('pitch');
  if (p == null) throw const FormatException('Expected pitch or rest');
  final step = _text(p, 'step') ?? '';
  final octave = int.tryParse(_text(p, 'octave') ?? '');
  final alter = double.tryParse(_text(p, 'alter') ?? '0');
  if (!RegExp(r'^[A-G]$').hasMatch(step) ||
      octave == null ||
      alter == null ||
      !alter.isFinite) {
    throw const FormatException('Invalid pitch');
  }
  return (step: step, octave: octave, alter: alter);
}

Map<String, Lyric> _lyrics(XmlElement e) {
  final result = <String, Lyric>{};
  for (final l in e.findElements('lyric')) {
    final number = l.getAttribute('number') ?? '1';
    final passes = l.getAttribute('time-only')?.split(',').map(_positive);
    result[number] = (
      text: l.findElements('text').map((t) => t.innerText).join(),
      extend: l.getElement('extend')?.getAttribute('type'),
      passes: passes == null ? null : Set<int>.unmodifiable(passes),
    );
  }
  return Map.unmodifiable(result);
}

final class _Bar {
  int? length;
  double? tempo;
  final notes = <ScoreNote>[];
  void setTempo(XmlElement sound, int cursor) {
    final raw = sound.getAttribute('tempo');
    if (raw == null) return;
    if (cursor != 0) throw UnsupportedError('Mid-measure tempo');
    final bpm = double.parse(raw);
    if (!bpm.isFinite || bpm <= 0 || tempo != null && tempo != bpm) {
      throw const FormatException('Invalid or conflicting tempo');
    }
    tempo = bpm;
  }
}

/// Reads the partwise, whole-score repeat subset described in the README.
/// All parts must agree on the actual length of each measure.
Score readMusicXml(String source, {double defaultTempo = 120}) {
  final root = XmlDocument.parse(source).rootElement;
  final parts = root.findElements('part').toList();
  if (root.name.local != 'score-partwise' || parts.isEmpty) {
    throw const FormatException('Expected score-partwise with parts');
  }
  if (defaultTempo <= 0 || !defaultTempo.isFinite) {
    throw ArgumentError.value(defaultTempo);
  }
  for (final tag in ['ending', 'grace', 'cue']) {
    if (root.findAllElements(tag).isNotEmpty) throw UnsupportedError(tag);
  }
  // An exact common timebase also handles triplets and changing divisions.
  var ppq = 1;
  for (final d in root.findAllElements('divisions')) {
    final n = _positive(d.innerText);
    ppq = ppq ~/ ppq.gcd(n) * n;
    if (ppq > 1000000) throw UnsupportedError('Excessive divisions');
  }
  final count = parts.first.findElements('measure').length;
  if (count == 0) throw const FormatException('Missing measures');
  final bars = List.generate(count, (_) => _Bar());
  final ids = <String>{}, partIds = <String>{};
  int? passes;
  for (final part in parts) {
    final name = part.getAttribute('id') ?? '';
    final measures = part.findElements('measure').toList();
    if (name.isEmpty || !partIds.add(name) || measures.length != count) {
      throw const FormatException('Invalid part ID or measure count');
    }
    int? unit;
    for (final (i, m) in measures.indexed) {
      final bar = bars[i];
      int cursor = 0, end = 0, ordinal = 0;
      int? chordStart;
      for (final e in m.childElements) {
        final tag = e.name.local;
        if (tag == 'attributes') {
          final div = _text(e, 'divisions');
          if (div != null) unit = ppq ~/ _positive(div);
        } else if (tag == 'direction' || tag == 'sound') {
          final sound = tag == 'sound' ? e : e.getElement('sound');
          if (sound != null) {
            if (sound.getAttribute('tempo') != null &&
                e.getElement('offset') != null) {
              throw UnsupportedError('Tempo offset');
            }
            bar.setTempo(sound, cursor);
          }
        } else if (tag == 'barline') {
          final r = e.getElement('repeat');
          if (r == null) continue;
          final forward = r.getAttribute('direction') == 'forward';
          if (forward) {
            if (i != 0 || cursor != 0) throw UnsupportedError('Partial repeat');
          } else {
            if (r.getAttribute('direction') != 'backward' ||
                i != count - 1 ||
                cursor == 0) {
              throw UnsupportedError('Expected whole-score repeat');
            }
            final times = _positive(r.getAttribute('times') ?? '2');
            if (times > 16 || passes != null && times != passes) {
              throw const FormatException(
                'Conflicting or excessive repeat count',
              );
            }
            passes = times;
          }
        } else if (tag == 'note' || tag == 'backup' || tag == 'forward') {
          if (unit == null) throw const FormatException('Missing divisions');
          final length = _positive(_text(e, 'duration')) * unit;
          if (tag != 'note') {
            cursor += tag == 'backup' ? -length : length;
            chordStart = null;
            if (cursor < 0) {
              throw const FormatException('Backup before measure');
            }
          } else {
            if (e.getElement('chord') == null) {
              chordStart = cursor;
              cursor += length;
            }
            if (chordStart == null) {
              throw const FormatException('Missing chord root');
            }
            final id = e.getAttribute('id') ?? '@$name/$i/$ordinal';
            ordinal++;
            if (!ids.add(id)) throw FormatException('Duplicate note ID: $id');
            bar.notes.add((
              id: id,
              voice: (
                part: name,
                staff: _text(e, 'staff') ?? '1',
                voice: _text(e, 'voice') ?? '1',
              ),
              start: chordStart,
              length: length,
              pitch: _pitch(e),
              lyrics: _lyrics(e),
            ));
            if (chordStart + length > end) end = chordStart + length;
          }
          if (cursor > end) end = cursor;
        }
      }
      if (end == 0 || bar.length != null && bar.length != end) {
        throw FormatException('Inconsistent measure length at $name/$i');
      }
      bar.length = end;
    }
  }
  var tempo = defaultTempo;
  final result = <Measure>[];
  for (final bar in bars) {
    tempo = bar.tempo ?? tempo;
    result.add(Measure(bar.length!, tempo, bar.notes));
  }
  return Score(ppq, passes ?? 1, result);
}
