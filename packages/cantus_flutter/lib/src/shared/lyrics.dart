import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';

import 'layout.dart';

/// How written lyrics are assigned to a group of staves.
enum JianpuLyricMode {
  /// Share matching verses and onsets, or follow an explicitly selected voice.
  automatic,

  /// Follow one visible singing voice, even if the other voices differ.
  shared,

  /// Keep each voice's lyrics below its own notes.
  perVoice,
}

Voice? sharedLyricSource(
  Score score,
  List<Voice> visible,
  JianpuLyricMode mode,
  Voice? requested,
) {
  if (mode == JianpuLyricMode.perVoice) return null;
  final singing = visible.where((v) => score.lyricLines[v]!.isNotEmpty).toSet();
  if (singing.isEmpty) return null;
  if (singing.contains(requested)) return requested;
  if (mode == JianpuLyricMode.shared || singing.length == 1) {
    return singing.first;
  }

  // A common text is insufficient for a choir with staggered entries.
  // Compare the actual syllables, their verse numbers and written anchors.
  // Keep a consistent decision across all systems and zoom levels.
  for (final bar in score.measures) {
    late final graces = GraceOrder();
    final reference =
        <
          (int, int?, String),
          ({Lyric lyric, Set<int>? passes, Set<Voice> seen})
        >{};
    for (final n in bar.notes) {
      if (!singing.contains(n.voice)) continue;
      if (n.lyrics.isEmpty && n.length != 0) continue;
      final notation = score.notation[n.id];
      // Untexted graces also advance the column of the next syllable.
      final grace = notation?.grace == null ? null : graces.add(n, notation!);
      for (final row in n.lyrics.entries) {
        final key = (n.start, grace, row.key);
        final word = row.value;
        final passes = notation?.passes;
        final first = reference.putIfAbsent(
          key,
          () => (lyric: word, passes: passes, seen: <Voice>{}),
        );
        if (!first.seen.add(n.voice) ||
            word.text != first.lyric.text ||
            word.extend != first.lyric.extend ||
            !setEquals(word.passes, first.lyric.passes) ||
            !setEquals(passes, first.passes)) {
          return null;
        }
      }
    }
    if (reference.values.any((entry) => entry.seen.length != singing.length)) {
      return null;
    }
  }
  return singing.first;
}

/// A shared source is displayed only below the last visible staff.
Voice? rowLyricSource(Voice voice, Voice last, Voice? shared) {
  if (shared == null) return voice;
  return voice == last ? shared : null;
}
