import 'package:cantus_core/cantus_core.dart';

import 'layout.dart';

enum LinkKind { tie, slur, tuplet, extension }

typedef Anchor = ({ScoreNote note, int index});

/// Connect the written endpoints before breaking systems. A continuation
/// belongs to the same source note even if it falls on another screen.
class WrittenLink {
  WrittenLink(this.kind, this.start, this.end, {this.line, this.count});
  final LinkKind kind;
  final Anchor start, end;
  final String? line, count;
  Voice get voice => start.note.voice;
  int get from => start.index;
  int get to => end.index;
}

class WrittenLinks {
  final _links = <WrittenLink>[];
  final _open = <(Voice, LinkKind, Object), Anchor>{};
  final _extending = <(Voice, String), Anchor>{};
  final _ends = <(String, String), Anchor>{};
  final _last = <Voice, Anchor>{};

  /// Spacing may use the span shared by every verse, up to the first
  /// extension endpoint. Leave the endpoint itself for the printed line.
  Anchor? sharedExtensionEnd(ScoreNote note) {
    Anchor? end;
    for (final line in note.lyrics.entries) {
      if (line.value.text.isEmpty) continue;
      final to = _ends[(note.id, line.key)];
      if (to == null) return null;
      if (end == null || to.index < end.index) end = to;
    }
    return end;
  }

  void read(ScoreNote note, NoteNotation? details, int index) {
    final voice = note.voice;
    final at = (note: note, index: index);
    void pair(LinkKind kind, Object number, String type, {String? count}) {
      final key = (voice, kind, number);
      if (type == 'stop') {
        final start = _open.remove(key);
        if (start != null && start.index < index) {
          _links.add(WrittenLink(kind, start, at, count: count));
        }
      } else if (type == 'start') {
        _open[key] = at;
      }
    }

    if (details != null) {
      for (final s in details.slurs) {
        pair(LinkKind.slur, s.number, s.type);
      }
      for (final tie
          in details.tied.isEmpty
              ? details.ties.map((t) => t.type)
              : details.tied.map((t) => t.type)) {
        if (note.pitch != null) pair(LinkKind.tie, note.pitch!, tie);
      }
      for (final t in details.tuplets) {
        pair(
          LinkKind.tuplet,
          t.number,
          t.type,
          count: details.timeModification?.actual.toString(),
        );
      }
      if (details.chordRootId != null ||
          details.grace != null && note.lyrics.isEmpty) {
        return;
      }
    }
    final last = _last[voice];
    if (last != null) {
      for (final key in _extending.keys.where((k) => k.$1 == voice).toList()) {
        final lyric = note.lyrics[key.$2];
        if (note.pitch == null ||
            lyric?.extend == 'stop' ||
            (lyric?.text.isNotEmpty ?? false)) {
          final start = _extending.remove(key)!;
          final end = lyric?.extend == 'stop' && lyric!.text.isEmpty
              ? at
              : last;
          if (end.index > start.index) {
            _ends[(start.note.id, key.$2)] = end;
            _links.add(
              WrittenLink(LinkKind.extension, start, end, line: key.$2),
            );
          }
        }
      }
    }
    for (final entry in note.lyrics.entries) {
      if (entry.value.extend == 'start') _extending[(voice, entry.key)] = at;
    }
    _last[voice] = at;
  }

  /// Pair before wrapping, then pass just the links intersecting each system
  /// to its painter. A long link also appears in any intervening systems.
  Iterable<(List<BarPiece<C>>, List<WrittenLink>)> systems<
    C extends ScoreColumn
  >(List<BarPiece<C>> pieces, List<int> next) sync* {
    for (final entry in _extending.entries) {
      final end = _last[entry.key.$1]!;
      if (end.index > entry.value.index) {
        _links.add(
          WrittenLink(LinkKind.extension, entry.value, end, line: entry.key.$2),
        );
      }
    }
    _links.sort((a, b) => a.from.compareTo(b.from));
    final active = <WrittenLink>[];
    var cursor = 0;
    for (int i = 0; i < pieces.length; i = next[i]) {
      final group = pieces.sublist(i, next[i]);
      final from = group.first.columns.first.index;
      final to = group.last.columns.last.index;
      active.removeWhere((link) => link.to < from);
      while (cursor < _links.length && _links[cursor].from <= to) {
        active.add(_links[cursor++]);
      }
      yield (group, List<WrittenLink>.unmodifiable(active));
    }
  }
}
