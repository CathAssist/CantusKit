import 'dart:convert';

import 'package:cantus_core/cantus_core.dart';
import 'package:crypto/crypto.dart';

typedef Json = Map<String, dynamic>;

enum Level { info, review, block }

class Finding {
  final Level level;
  final String code, detail, part;
  final int? bar;

  Finding(this.level, this.code, this.detail, {this.part = '', this.bar});

  Json toJson() => {
    'level': level.name,
    'code': code,
    'detail': detail,
    'part': part,
    'bar': bar,
  };

  Finding.fromJson(Json j)
    : level = Level.values.byName(j['level']),
      code = j['code'],
      detail = j['detail'],
      part = j['part'],
      bar = j['bar'];
}

class Inspection {
  final Json facts;
  final List<Finding> issues;

  Inspection() : facts = {}, issues = [];

  Inspection.fromJson(Json j)
    : facts = j['facts'],
      issues = [for (final i in j['issues']) Finding.fromJson(i)];

  Json toJson() => {'facts': facts, 'issues': issues};

  void add(
    Level level,
    String code,
    String detail, {
    String part = '',
    int? bar,
  }) => issues.add(Finding(level, code, detail, part: part, bar: bar));

  String get status => issues.any((i) => i.level == Level.block)
      ? 'BLOCK'
      : issues.any((i) => i.level == Level.review)
      ? 'REVIEW'
      : 'CHECKED';
}

// Match written rhythm and pitch across repackaging, new IDs and divisions.
// Lyrics, titles and instrumentation can legitimately differ for one tune.
String _pattern(Score score) {
  final ppq = score.ticksPerQuarter;
  String unit(int ticks) {
    final d = ticks.gcd(ppq);
    return '${ticks ~/ d}/${ppq ~/ d}';
  }

  final voices = {for (final (i, v) in score.voices.indexed) v: i};
  final digest = StringBuffer();
  for (final bar in score.measures) {
    digest.writeln(unit(bar.length));
    for (final note in bar.notes) {
      digest.writeln(
        '${voices[note.voice]}:${unit(note.start)}:${unit(note.length)}:${bar.soundingMidi(note)}',
      );
    }
  }
  return sha256.convert(utf8.encode(digest.toString())).toString();
}

void _meter(Inspection result, Score score) {
  final bars = score.measures;
  final ppq = score.ticksPerQuarter;
  int? pickup, openingSize;
  for (final (i, bar) in bars.indexed) {
    if (bar.freeTime) continue;
    final sizes = {
      for (final meter in bar.staves.values.map((s) => s.time).nonNulls)
        (4 * ppq ~/ meter.beatType) * meter.beats,
    };
    if (sizes.length != 1) {
      result.add(Level.review, 'meter-unknown', '缺少拍号或各谱表小节长度不一致', bar: i + 1);
      continue;
    }
    final full = sizes.single;
    if (bar.length == full) continue;
    final detail = '实际 ${bar.length} ticks，整小节 $full ticks';
    if (i == 0 && bar.length < full && (bar.implicit || bar.number == '0')) {
      pickup = bar.length;
      openingSize = full;
      result.add(Level.info, 'pickup', detail, bar: 1);
    } else if (i == bars.length - 1 &&
        openingSize == full &&
        pickup != null &&
        pickup + bar.length == full) {
      result.add(Level.info, 'pickup-complement', detail, bar: i + 1);
    } else {
      result.add(
        Level.review,
        bar.length > full ? 'overfull' : 'short-bar',
        detail,
        bar: i + 1,
      );
    }
  }
  result.facts['pickupTicks'] = pickup ?? 0;
}

void _timeline(Inspection result, Score score, List<String> verses) {
  final t = Timeline(
    score,
    plan: verses.isEmpty ? null : PerformancePlan.verses(score, verses),
  );
  final f = result.facts;
  f['route'] = [for (final v in t.visits) v.measure + 1];
  f['durationUs'] = t.duration.inMicroseconds;
  f['attacks'] = t.soundingNotes.length;
  f['events'] = t.events.length;
  final beats = t.beats.iterator;
  var count = 0;
  while (beats.moveNext()) {
    if (count++ == 0) f['firstBeatUs'] = beats.current.start.inMicroseconds;
  }
  f['beats'] = count;
  if (t.duration <= Duration.zero ||
      t.visits.isEmpty ||
      t.soundingNotes.isEmpty) {
    result.add(Level.block, 'no-sound', '演奏路线为空、无有效时长或无发声音符');
  }
  var cursor = Duration.zero;
  for (final v in t.visits) {
    if (v.start != cursor || v.end <= v.start || t.visitAt(v.start) != v) {
      result.add(
        Level.block,
        'visit-time',
        '小节访问边界异常，第 ${v.pass} 遍',
        bar: v.measure + 1,
      );
      break;
    }
    cursor = v.end;
  }
  if (cursor != t.duration || t.visitAt(t.duration) != null) {
    result.add(Level.block, 'timeline-end', '总时长与访问边界不符');
  }
  final sung = <(Voice, String)>{};
  var lyricEvents = 0;
  for (final e in t.events) {
    if (e.start < Duration.zero || e.end <= e.start || e.end > t.duration) {
      result.add(
        Level.block,
        'event-time',
        e.note.id,
        bar: e.measure + 1,
        part: e.note.voice.part,
      );
      break;
    }
    if (e.lyric.trim().isEmpty) continue;
    lyricEvents++;
    final line = t.lyricLineOf(e);
    if (line == null || e.lyricSourceId == null) {
      result.add(
        Level.review,
        'lyric-source',
        e.note.id,
        bar: e.measure + 1,
        part: e.note.voice.part,
      );
    } else {
      sung.add((e.note.voice, line));
    }
  }
  f['lyricEvents'] = lyricEvents;
  for (final entry in score.lyricLines.entries) {
    final v = entry.key;
    for (final line in entry.value) {
      if (!sung.contains((v, line))) {
        result.add(
          Level.review,
          'line-unused',
          '谱表 ${v.staff} 声部 ${v.voice} 歌词行 $line 未在本路线唱出',
          part: v.part,
        );
      }
    }
  }
  if (t.soundingNotes.any(
    (n) => !n.midi.isFinite || n.midi < 0 || n.midi > 127,
  )) {
    result.add(Level.review, 'midi-range', '发声音高超出 MIDI 范围');
  }
}

// Legacy MXL-BATCH sheets use slash-separated lines of the first singing voice.
String _words(Measure bar, Voice? lead, Iterable<String> order) {
  if (lead == null) return '';
  final words = <String, StringBuffer>{};
  for (final n in bar.notes.where((n) => n.voice == lead)) {
    for (final entry in n.lyrics.entries) {
      (words[entry.key] ??= StringBuffer()).write(entry.value.text);
    }
  }
  return order.map((line) => words[line]?.toString() ?? '').join('/');
}

Inspection inspect(List<int> bytes, {List<String> verses = const []}) {
  final r = Inspection();
  var stage = 'parse';
  try {
    final score = readMusicXmlBytes(bytes);
    final bars = score.measures;
    final lines = score.lyricLines.values.expand((s) => s).toSet().toList()
      ..sort();
    final lead = score.voices
        .where((v) => score.lyricLines[v]!.isNotEmpty)
        .firstOrNull;
    final order = score.lyricLines[lead] ?? <String>{};
    r.facts.addAll({
      'lead': lead == null ? '' : '${lead.part}/${lead.staff}/${lead.voice}',
      'lineOrder': order.toList(),
      'words': [for (final bar in bars) _words(bar, lead, order)],
      'chords': [
        for (final bar in bars)
          [
            for (final h in bar.harmonies) [h.part, h.staff, h.tick, h.text],
          ],
      ],
      'title': score.title ?? '',
      'measures': bars.length,
      'voices': score.voices.length,
      'ppq': score.ticksPerQuarter,
      'lengths': [for (final b in bars) b.length],
      'notes': bars.expand((m) => m.notes).length,
      'harmonies': bars.expand((m) => m.harmonies).length,
      'midBarHarmonies': bars
          .expand((m) => m.harmonies)
          .where((h) => h.tick != 0)
          .length,
      'lines': lines,
      'verses': verses,
      'diagnostics': score.diagnostics.length,
      'pattern': _pattern(score),
    });
    for (final d in score.diagnostics) {
      r.add(
        Level.review,
        'core.${d.feature}',
        '核对原谱与导入结果',
        part: d.part,
        bar: d.measure + 1,
      );
    }
    if (lines.isEmpty) r.add(Level.info, 'no-lyrics', '未读取到歌词行');
    _meter(r, score);
    stage = 'timeline';
    _timeline(r, score, verses);
  } catch (e) {
    final code = e is UnsupportedError ? '$stage-unsupported' : '$stage-error';
    final message = e.toString();
    r.add(
      Level.block,
      code,
      message.length <= 800 ? message : message.substring(0, 800),
    );
  }
  return r;
}
