part of '../musicxml.dart';

final _daCapoText = RegExp(
  r'^(?:D\.?\s*C\.?|Da Capo)(?:\s+al Fine\.?)?$',
  caseSensitive: false,
);
final _fineText = RegExp(r'^Fine\.?$', caseSensitive: false);

// A left barline shares the preceding measure's right edge. Resolve the
// printed strokes independently of repeat/ending navigation and voice cursors.
void _readBarStyle(
  XmlElement e,
  List<_Bar> bars,
  int index,
  void Function(String) report,
) {
  final raw = _text(e, 'bar-style');
  if (raw == null || e.getElement('repeat') != null) return;
  final style = switch (raw) {
    'regular' => BarlineStyle.regular,
    'light-light' => BarlineStyle.lightLight,
    'light-heavy' => BarlineStyle.lightHeavy,
    _ => null,
  };
  final owner = switch (e.getAttribute('location') ?? 'right') {
    'right' => index,
    'left' => index - 1,
    _ => -1,
  };
  if (owner < 0 || style == null) {
    report('bar-style');
    return;
  }
  // A conflicting visual mark must not invalidate an otherwise playable score.
  final bar = bars[owner];
  bar.rightBarline ??= style;
  if (bar.rightBarline != style) report('conflicting-bar-style');
}

/// Merge navigation repeated on multiple parts before expanding it once.
final class _Barlines {
  bool forward = false;
  int? backward;
  bool? afterJump;
  int? endingStart;
  bool endingVisible = false;
  int? endingEnd;
  bool endingDiscontinued = false;
  Set<({String key, int tick, bool text, String? target})>? jumps;

  void jump(String key, int tick, {bool text = false, String? target}) =>
      (jumps ??= {}).add((key: key, tick: tick, text: text, target: target));

  /// Returns true when this part has reached a right boundary.
  bool read(XmlElement e, int cursor) {
    final location = e.getAttribute('location');
    final repeat = e.getElement('repeat');
    final ending = e.getElement('ending');
    if (repeat == null && ending == null) return false;
    if (location == 'middle') throw UnsupportedError('Mid-measure barline');
    if (repeat != null) {
      switch (repeat.getAttribute('direction')) {
        case 'forward':
          if (repeat.getAttribute('after-jump') != null) {
            throw UnsupportedError('after-jump requires a backward repeat');
          }
          if (cursor != 0 || location == 'right') {
            throw UnsupportedError('Mid-measure repeat start');
          }
          forward = true;
        case 'backward':
          if (cursor == 0 || location == 'left') {
            throw UnsupportedError('Mid-measure repeat end');
          }
          final times = _positive(repeat.getAttribute('times') ?? '2', max: 16);
          if (backward != null && backward != times) {
            throw const FormatException('Conflicting repeat counts');
          }
          backward = times;
          if (repeat.getAttribute('after-jump') case final value?) {
            if (!const {'yes', 'no'}.contains(value) ||
                afterJump != null && afterJump != (value == 'yes')) {
              throw UnsupportedError('Invalid or conflicting after-jump');
            }
            afterJump = value == 'yes';
          }
        default:
          throw const FormatException('Invalid repeat direction');
      }
    }
    if (ending == null) return cursor > 0;
    final number = int.tryParse(ending.getAttribute('number') ?? '');
    if (number != 1 && number != 2) throw UnsupportedError('Complex ending');
    switch (ending.getAttribute('type')) {
      case 'start':
        if (cursor != 0 ||
            location == 'right' ||
            endingStart != null && endingStart != number) {
          throw UnsupportedError('Conflicting ending start');
        }
        endingStart = number;
        endingVisible |= ending.getAttribute('print-object') != 'no';
      case 'stop' || 'discontinue':
        if (cursor == 0 ||
            location == 'left' ||
            endingEnd != null && endingEnd != number) {
          throw UnsupportedError('Conflicting ending end');
        }
        endingEnd = number;
        endingDiscontinued |= ending.getAttribute('type') == 'discontinue';
      default:
        throw UnsupportedError('Unknown ending');
    }
    return cursor > 0;
  }
}

/// Sound controls are authoritative. A matching printed word can appear at
/// the last attack rather than at its release, and on a different staff.
(int?, JumpRoute?) _navigation(List<_Bar> bars, List<RepeatRange> repeats) {
  final targets = <String, String>{};
  final markers = <String, int>{};
  var hasSound = false;
  for (final (i, bar) in bars.indexed) {
    final jumps = bar.navigation.jumps;
    if (jumps == null) continue;
    for (final j in jumps) {
      final opening = j.key == 'segno' || j.key == 'coda';
      if (!j.text && j.tick != (opening ? 0 : bar.length)) {
        throw UnsupportedError('Misplaced ${j.key} in measure $i');
      }
      if (j.target case final target?) {
        if (target.isEmpty ||
            targets.putIfAbsent(j.key, () => target) != target) {
          throw UnsupportedError('Ambiguous ${j.key} target');
        }
      }
      if (j.tick < 0 || j.tick > bar.length!) {
        throw FormatException('Direction outside measure $i');
      }
      if (!j.text) hasSound = true;
      if (markers.putIfAbsent(j.key, () => i) != i) {
        throw UnsupportedError('Multiple ${j.key} measures');
      }
    }
  }
  final dc = markers['dacapo'], fine = markers['fine'];
  if (dc == null && !hasSound) return (null, null);
  if (fine != null) {
    bars[fine].words.removeWhere((w) => _fineText.hasMatch(w.text));
  }
  final ds = markers['dalsegno'], segno = markers['segno'];
  final to = markers['tocoda'], coda = markers['coda'];
  final jump = dc ?? ds, until = fine ?? to;
  if (jump == null ||
      until == null ||
      dc != null && ds != null ||
      fine != null && to != null ||
      targets['segno'] != targets['dalsegno'] ||
      targets['coda'] != targets['tocoda'] ||
      (segno ?? 0) > until ||
      until >= jump ||
      (coda ?? bars.length) != jump + 1) {
    throw UnsupportedError('Expected one matched D.C./D.S. al Fine or al Coda');
  }
  if (repeats.any((r) => r.end > jump)) {
    throw UnsupportedError('Repeat overlaps jump or Coda');
  }
  if (dc != null && fine != null && repeats.isEmpty) return (fine, null);
  return (null, (segno: segno, jump: jump, until: until, coda: coda));
}

List<RepeatRange> _repeats(List<_Bar> bars) {
  final result = <RepeatRange>[];
  int? start, first;
  int next = 0;
  for (var i = 0; i < bars.length; i++) {
    final mark = bars[i].navigation;
    if (mark.forward) {
      if (start != null || first != null) {
        throw UnsupportedError('Nested repeat at measure $i');
      }
      start = i;
    }
    if (mark.endingStart != null) {
      if (mark.endingStart != 1 || first != null || i <= (start ?? next)) {
        throw UnsupportedError('Unpaired ending at measure $i');
      }
      first = i;
    }
    if (mark.endingEnd != null &&
        (mark.endingEnd != 1 || first == null || mark.backward == null)) {
      throw UnsupportedError('Unpaired ending at measure $i');
    }
    final times = mark.backward;
    if (times == null) continue;
    final end = i + 1;
    int? secondEnd;
    if (first != null) {
      if (times != 2 ||
          mark.endingEnd != 1 ||
          end == bars.length ||
          bars[end].navigation.endingStart != 2) {
        throw UnsupportedError(
          'Expected paired first and second endings at measure $i',
        );
      }
      for (i = end; i < bars.length; i++) {
        final second = bars[i].navigation;
        if (second.forward ||
            second.backward != null ||
            (i != end && second.endingStart != null) ||
            second.endingEnd == 1) {
          throw UnsupportedError('Nested second ending at measure $i');
        }
        if (second.endingEnd == 2) {
          secondEnd = i + 1;
          break;
        }
      }
      if (secondEnd == null) throw UnsupportedError('Unclosed second ending');
    }
    result.add((
      start: start ?? next,
      end: end,
      times: times,
      firstEnding: first,
      secondEndingEnd: secondEnd,
    ));
    start = first = null;
    next = secondEnd ?? end;
  }
  if (start != null || first != null) {
    throw UnsupportedError('Unclosed repeat or ending');
  }
  return result;
}
