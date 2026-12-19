import 'dart:collection';

import 'package:xml/xml.dart';

import 'model.dart';
import 'notation.dart';

part 'musicxml/attributes.dart';
part 'musicxml/directions.dart';
part 'musicxml/harmony.dart';
part 'musicxml/note.dart';
part 'musicxml/repeats.dart';

/// Read an uncompressed partwise score. See README for supported structures.
Score readMusicXml(String source, {double defaultTempo = 120}) =>
    _read(XmlDocument.parse(source).rootElement, defaultTempo);

/// Return XML with missing note IDs and duplicate lyric numbers resolved so
/// renderers can share [ScoreNote.id] and lyric lines with the timeline.
({Score score, String xml}) readMusicXmlDocument(
  String source, {
  double defaultTempo = 120,
}) {
  final doc = XmlDocument.parse(source);
  final score = _read(doc.rootElement, defaultTempo, retainXml: true);
  return (score: score, xml: doc.toXmlString());
}

String? _text(XmlElement e, String name) =>
    e.getElement(name)?.innerText.trim();

int _integer(String? raw) {
  final n = int.tryParse(raw?.trim() ?? '');
  if (n == null) throw FormatException('Expected integer: $raw');
  return n;
}

int _positive(String? raw, {int max = 0x7fffffff}) {
  final n = _integer(raw);
  if (n < 1 || n > max) throw FormatException('Invalid positive integer: $raw');
  return n;
}

double _decimal(String? raw, {double? min, double? max}) {
  final n = double.tryParse(raw?.trim() ?? '');
  if (n == null ||
      !n.isFinite ||
      min != null && n < min ||
      max != null && n > max) {
    throw FormatException('Invalid decimal: $raw');
  }
  return n;
}

int _resolution(XmlElement root) {
  var ppq = 1;
  void include(int n) {
    ppq = ppq ~/ ppq.gcd(n) * n;
    if (ppq > 1000000) throw UnsupportedError('Excessive timing resolution');
  }

  for (final d in root.findAllElements('divisions')) {
    include(_positive(d.innerText));
  }
  // Include the denominator even in a measure with only a sustained note.
  for (final d in root.findAllElements('beat-type')) {
    final denominator = _positive(d.innerText);
    include(denominator ~/ denominator.gcd(4));
  }
  return ppq;
}

final class _Bar {
  final String? number;
  final bool implicit;
  int? length;
  final notes = <ScoreNote>[];
  final staves = <Staff, StaffAttributes>{};
  final tempos = SplayTreeMap<int, double>();
  final clefChanges = <ClefChange>[];
  final words = <DirectionWords>[];
  final dynamics = <DynamicMark>[];
  final harmonies = <HarmonyMark>[];
  final navigation = _Barlines();
  BarlineStyle? rightBarline;

  _Bar(XmlElement m)
    : number = m.getAttribute('number'),
      implicit = m.getAttribute('implicit') == 'yes';

  Measure build(double inherited) {
    final size = length!;
    if (tempos.keys.any((t) => t < 0 || t > size) ||
        dynamics.any((d) => d.tick < 0 || d.tick > size)) {
      throw FormatException('Direction outside measure $number');
    }
    if (harmonies.any((h) => h.tick < 0 || h.tick >= size)) {
      throw FormatException('Harmony outside measure $number');
    }
    return Measure(
      size,
      tempos[0] ?? inherited,
      notes,
      number: number,
      rightBarline: rightBarline,
      hideEnding: navigation.endingStart != null && !navigation.endingVisible,
      endingDiscontinued: navigation.endingDiscontinued,
      repeatAfterJump: navigation.afterJump,
      implicit: implicit,
      staves: staves,
      clefChanges: clefChanges,
      words: words,
      dynamics: dynamics,
      harmonies: harmonies,
      tempoChanges: [
        for (final t in tempos.entries)
          if (t.key != 0 && t.key != size) (tick: t.key, bpm: t.value),
      ],
    );
  }
}

Score _read(XmlElement root, double defaultTempo, {bool retainXml = false}) {
  final parts = root.findElements('part').toList();
  if (root.name.local != 'score-partwise' || parts.isEmpty) {
    throw const FormatException('Expected score-partwise with parts');
  }
  if (defaultTempo <= 0 || !defaultTempo.isFinite) {
    throw ArgumentError.value(defaultTempo);
  }
  final ppq = _resolution(root);
  final bars = parts.first.findElements('measure').map(_Bar.new).toList();
  if (bars.isEmpty) throw const FormatException('Missing measures');
  final info = _parts(root);
  final writtenParts = <String, ScorePart>{};
  final notes = _NoteIndex(root);
  final diagnostics = <ScoreDiagnostic>{};
  for (final (partIndex, part) in parts.indexed) {
    final name = part.getAttribute('id') ?? '';
    final measures = part.findElements('measure').toList();
    if (name.isEmpty ||
        writtenParts.containsKey(name) ||
        measures.length != bars.length) {
      throw FormatException('Invalid part ID or measure count: $name');
    }
    writtenParts[name] = info[name] ?? ScorePart(name, name);
    final attributes = _PartAttributes(part);
    for (final (i, m) in measures.indexed) {
      final bar = bars[i];
      void report(String feature) =>
          diagnostics.add((part: name, measure: i, feature: feature));
      try {
        int cursor = 0, end = 0, ordinal = 0;
        int divisionsStart = 0;
        bool closed = false;
        ScoreNote? chordRoot;
        final clefs = <ClefChange>[];
        for (final e in m.childElements) {
          final tag = e.name.local;
          switch (tag) {
            case 'attributes':
              final previousUnit = attributes.unit;
              attributes.read(e, ppq, cursor, report, (staff, clef) {
                clefs.add((
                  tick: cursor,
                  staff: (part: name, staff: staff),
                  clef: clef,
                ));
              });
              if (attributes.unit != previousUnit) divisionsStart = cursor;
            case 'direction' || 'sound':
              _direction(e, bar, name, cursor, attributes.unit, report);
            case 'barline':
              _readBarStyle(e, bars, i, report);
              if (bar.navigation.read(e, cursor)) closed = true;
            case 'note' || 'backup' || 'forward':
              if (closed) {
                throw UnsupportedError('Music after repeat or ending barline');
              }
              if (e.getElement('cue') != null) {
                throw UnsupportedError('Cue note');
              }
              final grace = e.getElement('grace') != null;
              if (grace &&
                  (tag != 'note' ||
                      e.getElement('duration') != null ||
                      e.getElement('rest') != null)) {
                throw const FormatException('Invalid grace note');
              }
              final unit = attributes.unit;
              if (unit == null) {
                throw const FormatException('Missing divisions');
              }
              final length = grace ? 0 : _positive(_text(e, 'duration')) * unit;
              if (tag != 'note') {
                cursor += tag == 'backup' ? -length : length;
                chordRoot = null;
                if (cursor < 0) {
                  throw const FormatException('Backup before measure');
                }
                if (cursor < divisionsStart) {
                  throw UnsupportedError('Backup crosses a divisions change');
                }
              } else {
                final chord = e.getElement('chord') != null;
                if (chord &&
                    (chordRoot == null ||
                        chordRoot.pitch == null ||
                        grace != (chordRoot.length == 0) ||
                        length > chordRoot.length ||
                        e.getElement('rest') != null)) {
                  throw const FormatException('Invalid chord root or duration');
                }
                final note = notes.read(
                  e,
                  part: name,
                  start: cursor,
                  length: length,
                  chordRoot: chord ? chordRoot : null,
                  fallbackId: 'ck_p${partIndex}_m${i}_n$ordinal',
                  report: report,
                );
                ordinal++;
                if (!attributes.staves.containsKey(note.voice.staff)) {
                  throw const FormatException('Invalid staff');
                }
                bar.notes.add(note);
                if (!chord) {
                  chordRoot = note;
                  cursor += length;
                }
              }
              if (cursor > end) end = cursor;
            case 'harmony':
              _harmony(e, bar, name, cursor, attributes.unit, report);
            case 'figured-bass' || 'listening':
              report(tag);
          }
        }
        if (end == 0 || bar.length != null && bar.length != end) {
          throw const FormatException('Inconsistent measure length');
        }
        // Score-only imports no longer need this subtree. Let the GC reclaim
        // it while later parts and their notation are still being built.
        if (!retainXml) m.children.clear();
        bar.length = end;
        for (final staff in attributes.staves.entries) {
          bar.staves[(part: name, staff: staff.key)] = staff.value;
        }
        // Multiple voices can return the cursor to an earlier tick. Only
        // the last change in score order carries into the next measure.
        if (clefs.isNotEmpty) {
          final latest = <String, int>{};
          for (final c in clefs) {
            final key = c.staff.staff;
            if (c.tick >= (latest[key] ?? 0)) {
              attributes.staves[key] = attributes.staves[key]!.withClef(c.clef);
              latest[key] = c.tick;
            }
          }
          bar.clefChanges.addAll(clefs);
        }
      } on FormatException catch (error) {
        throw FormatException('$name/$i: ${error.message}');
      } on UnsupportedError catch (error) {
        throw UnsupportedError('$name/$i: ${error.message}');
      }
    }
  }

  final repeats = _repeats(bars);
  final (fine, route) = _navigation(bars, repeats);
  final whole =
      repeats.length == 1 &&
      repeats.single.start == 0 &&
      repeats.single.end == bars.length &&
      repeats.single.firstEnding == null;
  var tempo = defaultTempo;
  double? beforeFirstEnding;
  final result = <Measure>[];
  for (final (i, bar) in bars.indexed) {
    // A misplaced visual label must not make a playable score unreadable.
    bar.words.removeWhere((w) {
      if (w.tick >= 0 && w.tick <= bar.length!) return false;
      diagnostics.add((part: w.part, measure: i, feature: 'words-offset'));
      return true;
    });
    // Both endings follow the shared passage. A tempo change inside the
    // skipped first ending must not carry into the second one.
    if (bar.navigation.endingStart == 1) {
      beforeFirstEnding = tempo;
    } else if (bar.navigation.endingStart == 2) {
      tempo = beforeFirstEnding!;
      beforeFirstEnding = null;
    }
    result.add(bar.build(tempo));
    if (bar.tempos.isNotEmpty) tempo = bar.tempos.values.last;
  }
  final work = root.getElement('work');
  final fields = [
    for (final identification in root.findElements('identification'))
      for (final misc in identification.findElements('miscellaneous'))
        ...misc.findElements('miscellaneous-field'),
  ];
  String? writtenField(String name) {
    final matches = fields.where((field) => field.getAttribute('name') == name);
    return matches.length == 1 ? matches.single.innerText.trim() : null;
  }

  final lyricPart = writtenField('cantuskit:jianpu-lyrics-after-part');
  final sharedPart = writtenField('cantuskit:jianpu-shared-lyrics-part');
  return Score(
    ppq,
    whole ? repeats.single.times : 1,
    result,
    title:
        (work == null ? null : _text(work, 'work-title')) ??
        _text(root, 'movement-title'),
    creators: [
      for (final info in root.findElements('identification'))
        for (final c in info.findElements('creator'))
          (name: c.innerText.trim(), type: c.getAttribute('type')),
    ],
    parts: writtenParts,
    voiceOrder: notes.voices,
    notation: notes.notation,
    jianpuLyricsAfterPart: writtenParts.containsKey(lyricPart)
        ? lyricPart
        : null,
    jianpuSharedLyricPart: writtenParts.containsKey(sharedPart)
        ? sharedPart
        : null,
    jianpuHideInitialTempo:
        bars.first.tempos[0] == null &&
        writtenField('cantuskit:jianpu-source-unmarked-tempo') == 'yes',
    repeats: repeats,
    daCapoFine: fine,
    jumpRoute: route,
    diagnostics: diagnostics,
  );
}
