part of '../musicxml.dart';

/// Merge navigation repeated on multiple parts before expanding it once.
final class _Barlines {
  bool forward = false;
  int? backward;
  int? endingStart;
  int? endingEnd;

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
      case 'stop' || 'discontinue':
        if (cursor == 0 ||
            location == 'left' ||
            endingEnd != null && endingEnd != number) {
          throw UnsupportedError('Conflicting ending end');
        }
        endingEnd = number;
      default:
        throw UnsupportedError('Unknown ending');
    }
    return cursor > 0;
  }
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
