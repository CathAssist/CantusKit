part of '../musicxml.dart';

Map<String, ScorePart> _parts(XmlElement root) {
  final result = <String, ScorePart>{};
  final list = root.getElement('part-list');
  if (list == null) return result;
  for (final part in list.findElements('score-part')) {
    final id = part.getAttribute('id') ?? '';
    if (id.isEmpty || result.containsKey(id)) {
      throw FormatException('Empty or duplicate score-part ID: $id');
    }
    final names = <String, String>{};
    final midi = <String, XmlElement>{};
    for (final item in part.findElements('score-instrument')) {
      final key = item.getAttribute('id') ?? '';
      if (key.isEmpty || names.containsKey(key)) {
        throw FormatException('Invalid instrument in $id');
      }
      names[key] = _text(item, 'instrument-name') ?? key;
    }
    for (final item in part.findElements('midi-instrument')) {
      final key = item.getAttribute('id') ?? '';
      if (key.isEmpty || midi.containsKey(key)) {
        throw FormatException('Invalid MIDI instrument in $id');
      }
      midi[key] = item;
    }
    final instruments = <String, Instrument>{};
    for (final key in {...names.keys, ...midi.keys}) {
      final item = midi[key];
      String? value(String tag) => item == null ? null : _text(item, tag);
      int? midiNumber(String tag, int max) {
        final raw = value(tag);
        return raw == null ? null : _positive(raw, max: max);
      }

      final volume = value('volume'), pan = value('pan');
      instruments[key] = Instrument(
        key,
        names[key] ?? key,
        channel: midiNumber('midi-channel', 16),
        program: midiNumber('midi-program', 128),
        bank: midiNumber('midi-bank', 16384),
        volume: volume == null ? null : _decimal(volume, min: 0, max: 100),
        pan: pan == null ? null : _decimal(pan, min: -180, max: 180),
      );
    }
    result[id] = ScorePart(
      id,
      _text(part, 'part-name') ?? id,
      abbreviation: _text(part, 'part-abbreviation'),
      instruments: instruments,
    );
  }
  return result;
}

TimeSignature? _time(XmlElement e) {
  if (e.getElement('senza-misura') != null) {
    if (e.childElements.length != 1) throw UnsupportedError('Mixed meter');
    return null;
  }
  if (e.findElements('beats').length > 1 ||
      e.getElement('interchangeable') != null) {
    throw UnsupportedError('Mixed meter');
  }
  final groups = (_text(e, 'beats') ?? '')
      .split('+')
      .map((s) => _positive(s, max: 4096))
      .toList();
  final beats = groups.reduce((a, b) => a + b);
  if (beats > 4096) throw UnsupportedError('Excessive meter');
  return TimeSignature(
    beats,
    _positive(_text(e, 'beat-type')),
    groups: groups.length > 1 ? groups : null,
  );
}

final class _PartAttributes {
  int? unit;
  final staves = <String, StaffAttributes>{'1': const StaffAttributes()};

  _PartAttributes(XmlElement part) {
    // Know every staff before applying unnumbered attributes to all of them.
    for (final e in part.findAllElements('staves')) {
      final count = _positive(e.innerText, max: 128);
      for (int s = 1; s <= count; s++) {
        staves['$s'] = const StaffAttributes();
      }
    }
    for (final s in part.findAllElements('staff')) {
      staves[_positive(s.innerText, max: 128).toString()] =
          const StaffAttributes();
    }
  }

  void read(
    XmlElement e,
    int ppq,
    int cursor,
    void Function(String) report,
    void Function(String, Clef) changeClef,
  ) {
    for (final a in e.childElements) {
      final tag = a.name.local;
      if (tag == 'measure-style') {
        if (a.getElement('measure-repeat') != null ||
            a.getElement('beat-repeat') != null) {
          throw UnsupportedError('Measure or beat repeat');
        }
        report(tag);
        continue;
      }
      if (!const {
        'divisions',
        'key',
        'time',
        'clef',
        'transpose',
        'staves',
      }.contains(tag)) {
        if (tag != 'part-symbol') report(tag);
        continue;
      }
      if (tag == 'divisions') {
        unit = ppq ~/ _positive(a.innerText);
        continue;
      }
      if (cursor != 0 && tag != 'clef') {
        throw UnsupportedError('Mid-measure $tag change');
      }
      if (tag == 'staves') continue;
      final target = a.getAttribute('number') ?? (tag == 'clef' ? '1' : null);
      if (target != null && !staves.containsKey(target)) {
        throw FormatException('Undeclared staff $target');
      }
      for (final staff in target == null ? staves.keys : [target]) {
        final old = staves[staff]!;
        var key = old.key,
            time = old.time,
            freeTime = old.freeTime,
            clef = old.clef,
            transpose = old.transpose;
        switch (tag) {
          case 'key':
            if (a.getElement('fifths') == null) {
              throw UnsupportedError('Nontraditional key');
            }
            key = (
              fifths: _integer(_text(a, 'fifths')),
              mode: _text(a, 'mode'),
            );
          case 'time':
            time = _time(a);
            freeTime = time == null;
            if (freeTime && (_text(a, 'senza-misura') ?? '').isNotEmpty) {
              report('senza-misura-symbol');
            }
          case 'clef':
            final sign = _text(a, 'sign'), line = _text(a, 'line');
            if (sign == null) throw const FormatException('Missing clef sign');
            clef = (
              sign: sign,
              line: line == null ? null : _positive(line),
              octaveChange: _integer(_text(a, 'clef-octave-change') ?? '0'),
            );
            if (cursor != 0) {
              changeClef(staff, clef);
              continue;
            }
          case 'transpose':
            if (a.getElement('double') != null) {
              throw UnsupportedError('Octave doubling');
            }
            final diatonic = _text(a, 'diatonic');
            transpose = (
              diatonic: diatonic == null ? null : _integer(diatonic),
              chromatic: _decimal(_text(a, 'chromatic')),
              octaveChange: _integer(_text(a, 'octave-change') ?? '0'),
            );
        }
        staves[staff] = StaffAttributes(
          key: key,
          time: time,
          freeTime: freeTime,
          clef: clef,
          transpose: transpose,
        );
      }
    }
  }
}
