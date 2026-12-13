import 'model.dart';
import 'performance.dart';
import 'timeline.dart';

/// A position snapshot. The same event can be visible, audible, and followed
/// independently. Volume and solo state never change the compiled timeline.
typedef PerformanceSnapshot = ({
  List<Occurrence> visible,
  List<Occurrence> audible,
  List<Occurrence> lyrics,
});

/// Synchronous, platform-independent score controls. The caller supplies
/// an absolute position from its clock and owns any UI notifications.
final class CantusController {
  final Score score;
  final Timeline timeline;
  final _hidden = <Voice>{};
  final _muted = <Voice>{};
  final _solo = <Voice>{};
  final _volumes = <Voice, double>{};
  Voice? _follow;

  CantusController(
    this.score, {
    PerformancePlan? plan,
    String? verse,
    bool reuseSharedEndings = true,
  }) : timeline = Timeline(
         score,
         plan: plan,
         verse: verse,
         reuseSharedEndings: reuseSharedEndings,
       );

  Set<Voice> get visibleVoices =>
      Set.unmodifiable(score.voices.where((v) => !_hidden.contains(v)));
  Set<Voice> get audibleVoices =>
      Set.unmodifiable(score.voices.where((v) => gain(v) > 0));

  /// Null follows every voice that has active lyrics.
  Voice? get followVoice => _follow;
  set followVoice(Voice? voice) {
    if (voice != null) _requireVoice(voice);
    _follow = voice;
  }

  void _requireVoice(Voice voice) {
    if (!score.lyricLines.containsKey(voice)) {
      throw ArgumentError.value(voice, 'voice', 'Unknown score voice');
    }
  }

  void _set(Set<Voice> set, Voice voice, bool enabled) {
    _requireVoice(voice);
    if (enabled) {
      set.add(voice);
    } else {
      set.remove(voice);
    }
  }

  void setVisible(Voice voice, bool visible) => _set(_hidden, voice, !visible);
  void setMuted(Voice voice, bool muted) => _set(_muted, voice, muted);
  void setSolo(Voice voice, bool solo) => _set(_solo, voice, solo);

  bool isMuted(Voice voice) => _muted.contains(voice);
  bool isSolo(Voice voice) => _solo.contains(voice);

  void setVolume(Voice voice, double volume) {
    _requireVoice(voice);
    if (!volume.isFinite || volume < 0 || volume > 1) {
      throw ArgumentError.value(volume, 'volume', 'Expected 0 to 1');
    }
    _volumes[voice] = volume;
  }

  double volume(Voice voice) {
    _requireVoice(voice);
    return _volumes[voice] ?? 1;
  }

  /// Several voices may be soloed together. Mute takes precedence.
  double gain(Voice voice) {
    final level = volume(voice);
    return isMuted(voice) || (_solo.isNotEmpty && !isSolo(voice)) ? 0 : level;
  }

  PerformanceSnapshot at(Duration position) {
    final active = timeline.activeAt(position);
    return (
      visible: [
        for (final e in active)
          if (!_hidden.contains(e.note.voice)) e,
      ],
      audible: [
        for (final e in active)
          if (e.note.pitch != null && gain(e.note.voice) > 0) e,
      ],
      lyrics: [
        for (final e in active)
          if (e.lyric.isNotEmpty &&
              (_follow == null || _follow == e.note.voice))
            e,
      ],
    );
  }
}
