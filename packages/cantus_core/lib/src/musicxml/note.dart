part of '../musicxml.dart';

/// Collect note metadata in source order before measures are sorted by onset.
final class _NoteIndex {
  final notation = <String, NoteNotation>{};
  final voices = <Voice>{};
  final Set<String> _reserved;

  _NoteIndex(XmlElement root)
    : _reserved = {
        ?root.getAttribute('id'),
        for (final e in root.descendantElements) ?e.getAttribute('id'),
      };

  ScoreNote read(
    XmlElement e, {
    required String part,
    required int start,
    required int length,
    required ScoreNote? chordRoot,
    required String fallbackId,
    required void Function(String) report,
  }) {
    final voice = (
      part: part,
      staff: _text(e, 'staff') ?? chordRoot?.voice.staff ?? '1',
      voice: _text(e, 'voice') ?? chordRoot?.voice.voice ?? '1',
    );
    if (voice.voice.isEmpty) throw const FormatException('Empty voice');
    voices.add(voice);
    var id = e.getAttribute('id');
    if (id == null) {
      while (!_reserved.add(fallbackId)) {
        fallbackId = '${fallbackId}_';
      }
      id = fallbackId;
      e.setAttribute('id', id);
    }
    if (id.isEmpty || notation.containsKey(id)) {
      throw FormatException('Empty or duplicate note ID: $id');
    }
    final lyrics = _lyrics(e, report);
    notation[id] = _notation(e, chordRoot?.id, lyrics.syllables, report);
    return (
      id: id,
      voice: voice,
      start: chordRoot?.start ?? start,
      length: length,
      pitch: _pitch(e),
      lyrics: lyrics.lines,
    );
  }
}

Pitch? _pitch(XmlElement e) {
  if (e.getElement('unpitched') != null) {
    throw UnsupportedError('Unpitched note');
  }
  final p = e.getElement('pitch');
  if (e.getElement('rest') != null && p == null) return null;
  if (p == null || e.getElement('rest') != null) {
    throw const FormatException('Expected pitch or rest');
  }
  final step = _text(p, 'step') ?? '';
  final octave = _integer(_text(p, 'octave'));
  if (!RegExp(r'^[A-G]$').hasMatch(step) || octave < 0 || octave > 9) {
    throw const FormatException('Invalid pitch');
  }
  return (
    step: step,
    octave: octave,
    alter: _decimal(_text(p, 'alter') ?? '0'),
  );
}

Set<int>? _passes(XmlElement e) {
  final raw = e.getAttribute('time-only');
  return raw == null
      ? null
      : Set<int>.unmodifiable(raw.split(',').map(_positive));
}

({Map<String, Lyric> lines, Map<String, List<LyricSyllable>> syllables})
_lyrics(XmlElement e, void Function(String) report) {
  if (e.getElement('lyric') == null) {
    return (lines: const {}, syllables: const {});
  }
  final lines = <String, Lyric>{};
  final syllables = <String, List<LyricSyllable>>{};
  final rows = e.findElements('lyric');
  Set<String>? reserved;
  var next = 1;
  for (final lyric in rows) {
    var number = lyric.getAttribute('number') ?? '1';
    if (number.trim().isEmpty) {
      throw const FormatException('Empty lyric number');
    }
    if (lines.containsKey(number)) {
      // Some exporters give every verse the same number. Keep their order,
      // without taking a label explicitly assigned to a later row.
      reserved ??= {for (final row in rows) row.getAttribute('number') ?? '1'};
      while (reserved.contains('$next')) {
        next++;
      }
      number = '${next++}';
      lyric.setAttribute('number', number);
      report('duplicate-lyric-number');
    }
    final parts = <LyricSyllable>[];
    final text = StringBuffer();
    String? syllabic, elision;
    for (final child in lyric.childElements) {
      switch (child.name.local) {
        case 'syllabic':
          syllabic = child.innerText.trim();
        case 'elision':
          elision = child.innerText;
          text.write(elision);
        case 'text':
          text.write(child.innerText);
          if (parts.isNotEmpty && elision == null) {
            final prev = parts.removeLast();
            parts.add((
              text: prev.text + child.innerText,
              syllabic: prev.syllabic,
              elision: prev.elision,
            ));
          } else {
            parts.add((
              text: child.innerText,
              syllabic: syllabic,
              elision: elision,
            ));
          }
          syllabic = elision = null;
      }
    }
    final extend = lyric.getElement('extend');
    final type = extend == null ? null : extend.getAttribute('type') ?? 'start';
    if (type != null && !const {'start', 'continue', 'stop'}.contains(type)) {
      throw FormatException('Invalid lyric extension: $type');
    }
    lines[number] = (
      text: text.toString(),
      extend: type,
      passes: _passes(lyric),
    );
    if (parts.isNotEmpty) syllables[number] = parts;
  }
  return (lines: Map<String, Lyric>.unmodifiable(lines), syllables: syllables);
}

Grace? _grace(XmlElement? g) {
  if (g == null) return null;
  if (g.getAttribute('make-time') != null) {
    throw UnsupportedError('Grace make-time changes the measure duration');
  }
  double? percent(String key) {
    final value = g.getAttribute(key);
    if (value == null) return null;
    final n = _decimal(value, min: 0, max: 100);
    if (n == 100) throw UnsupportedError('Grace consumes an entire note');
    return n;
  }

  return (
    slash: g.getAttribute('slash') == 'yes',
    stealPrevious: percent('steal-time-previous'),
    stealFollowing: percent('steal-time-following'),
  );
}

NoteNotation _notation(
  XmlElement e,
  String? chordRootId,
  Map<String, List<LyricSyllable>> syllables,
  void Function(String) report,
) {
  final modification = e.getElement('time-modification');
  final dynamics = e.getAttribute('dynamics');
  for (final attribute in ['attack', 'release']) {
    if (e.getAttribute(attribute) != null) {
      throw UnsupportedError('Note $attribute');
    }
  }
  final tied = <NotationLine>[],
      slurs = <NotationLine>[],
      tuplets = <NotationLine>[];
  final marks = <NoteMark>[];
  int? jianpuOctave;
  var seenJianpuOctave = false;
  final lines = {'tied': tied, 'slur': slurs, 'tuplet': tuplets};
  for (final group in e.findElements('notations')) {
    for (final n in group.childElements) {
      final tag = n.name.local;
      const prefix = 'cantuskit:jianpu-octave=';
      if (tag == 'other-notation' && n.innerText.trim().startsWith(prefix)) {
        final raw = n.innerText.trim().substring(prefix.length);
        final value = int.tryParse(raw);
        if (seenJianpuOctave ||
            n.getAttribute('type') != 'single' ||
            e.getElement('pitch') == null ||
            value == null ||
            raw != value.toString() ||
            value < -9 ||
            value > 9) {
          report('jianpu-octave');
          jianpuOctave = null;
        } else {
          jianpuOctave = value;
        }
        seenJianpuOctave = true;
        continue;
      }
      if (tag == 'fermata' || tag == 'ornaments' || tag == 'articulations') {
        if (group.getAttribute('print-object') != 'no') {
          _readMarks(n, marks, report);
        }
        continue;
      }
      final list = lines[tag];
      if (list == null) {
        report(tag);
        continue;
      }
      final type = n.getAttribute('type');
      if (type == null) throw FormatException('Missing $tag type');
      list.add((
        type: type,
        number: _positive(n.getAttribute('number') ?? '1'),
      ));
    }
  }
  final ties = <Tie>[];
  for (final tie in e.findElements('tie')) {
    final type = tie.getAttribute('type');
    if (type != 'start' && type != 'stop') {
      throw const FormatException('Invalid tie');
    }
    ties.add((type: type!, passes: _passes(tie)));
  }
  final grace = _grace(e.getElement('grace'));
  var type = _text(e, 'type');
  if (grace != null &&
      type != null &&
      !const {
        'whole',
        'half',
        'quarter',
        'eighth',
        '16th',
        '32nd',
        '64th',
        '128th',
        '256th',
      }.contains(type)) {
    report('grace-type');
    type = 'eighth';
  }
  return NoteNotation(
    grace: grace,
    type: type,
    dots: e.findElements('dot').length,
    jianpuOctave: jianpuOctave,
    accidental: _text(e, 'accidental'),
    stem: _text(e, 'stem'),
    chordRootId: chordRootId,
    instrumentIds: [
      for (final item in e.findElements('instrument'))
        item.getAttribute('id') ??
            (throw const FormatException('Missing instrument ID')),
    ],
    dynamics: dynamics == null ? null : _decimal(dynamics, min: 0),
    passes: _passes(e),
    beams: [
      for (final b in e.findElements('beam'))
        (
          number: _positive(b.getAttribute('number') ?? '1'),
          value: b.innerText.trim(),
        ),
    ],
    timeModification: modification == null
        ? null
        : (
            actual: _positive(_text(modification, 'actual-notes')),
            normal: _positive(_text(modification, 'normal-notes')),
            normalType: _text(modification, 'normal-type'),
            normalDots: modification.findElements('normal-dot').length,
          ),
    ties: ties,
    tied: tied,
    slurs: slurs,
    tuplets: tuplets,
    marks: marks,
    syllables: syllables,
  );
}

void _readMarks(
  XmlElement element,
  List<NoteMark> marks,
  void Function(String) report,
) {
  if (element.name.local == 'articulations') {
    for (final child in element.childElements) {
      final kind = switch (child.name.local) {
        'staccato' => NoteMarkKind.staccato,
        'accent' => NoteMarkKind.accent,
        'tenuto' => NoteMarkKind.tenuto,
        'breath-mark'
            when const {'', 'comma'}.contains(child.innerText.trim()) =>
          NoteMarkKind.breathMark,
        _ => null,
      };
      if (kind == null) {
        report('articulations');
      } else {
        marks.add((
          kind: kind,
          below: child.getAttribute('placement') == 'below',
        ));
      }
    }
    return;
  }
  if (element.name.local == 'fermata') {
    final kind = switch (element.innerText.trim()) {
      '' || 'normal' => NoteMarkKind.fermata,
      'angled' => NoteMarkKind.shortFermata,
      'square' => NoteMarkKind.longFermata,
      'double-angled' => NoteMarkKind.veryShortFermata,
      'double-square' => NoteMarkKind.veryLongFermata,
      _ => null,
    };
    if (kind == null) {
      report('fermata');
    } else {
      marks.add((
        kind: kind,
        below: element.getAttribute('type') == 'inverted',
      ));
    }
    return;
  }

  // Preserve known siblings even if the group also contains a wavy line,
  // double tremolo or an accidental that cannot yet be engraved.
  var unsupported = false;
  for (final child in element.childElements) {
    final kind = switch (child.name.local) {
      'tremolo' when (child.getAttribute('type') ?? 'single') == 'single' =>
        switch (child.innerText.trim()) {
          '1' => NoteMarkKind.tremolo1,
          '2' => NoteMarkKind.tremolo2,
          '3' => NoteMarkKind.tremolo3,
          _ => null,
        },
      'trill-mark' => NoteMarkKind.trill,
      'turn' => NoteMarkKind.turn,
      'inverted-turn' => NoteMarkKind.invertedTurn,
      'mordent' => NoteMarkKind.mordent,
      'inverted-mordent' => NoteMarkKind.invertedMordent,
      _ => null,
    };
    if (kind == null ||
        child.getAttribute('long') == 'yes' ||
        child.getAttribute('slash') == 'yes' ||
        child.getAttribute('approach') != null ||
        child.getAttribute('departure') != null) {
      unsupported = true;
      continue;
    }
    marks.add((kind: kind, below: child.getAttribute('placement') == 'below'));
  }
  if (unsupported) report('ornaments');
}
