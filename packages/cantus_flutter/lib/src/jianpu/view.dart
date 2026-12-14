part of 'jianpu.dart';

/// Vertically scrolling, responsive numbered score. Pass [scale] from the
/// host, and optionally update it from [onScaleChanged] for pinch-to-zoom.
/// Supply the original timeline and a playback clock together to highlight
/// active notes without rebuilding the static systems.
class JianpuView extends ScoreViewport<JianpuHit, JianpuSystem> {
  const JianpuView({
    super.key,
    required super.score,
    super.voices,
    this.lyricMode = JianpuLyricMode.automatic,
    this.lyricVoice,
    this.style = const JianpuStyle(),
    super.scale,
    super.onScaleChanged,
    super.onTap,
    super.onMeasureTap,
    super.timeline,
    super.position,
    super.followPlayback,
    super.padding,
    super.scrollController,
    super.showHeader,
  });

  final JianpuLyricMode lyricMode;

  /// Optional reference for shared lyrics. Automatic mode follows this
  /// voice when visible and singing, otherwise it compares the written rows.
  final Voice? lyricVoice;
  final JianpuStyle style;

  @override
  Object get layoutOptions => (lyricMode, lyricVoice, style);

  @override
  List<JianpuSystem> buildSystems(double width, Set<Voice>? voices) =>
      JianpuLayout(
        score,
        width: width,
        scale: scale,
        voices: voices,
        lyricMode: lyricMode,
        lyricVoice: lyricVoice,
        style: style,
      ).systems;

  @override
  ScoreHeader header(double width) {
    final voice = score.voices.firstWhere(
      (v) => voices == null || voices!.contains(v),
    );
    final staff = score.measures.first.staffFor(voice);
    return ScoreHeader(
      score,
      style,
      width,
      keyName: _Key(staff.key?.fifths ?? 0).name,
      meter: staff.time,
    );
  }

  @override
  CustomPainter painter(JianpuSystem system) =>
      JianpuSystemPainter._cached(system);

  @override
  CustomPainter highlight(
    JianpuSystem system,
    Timeline timeline,
    ValueListenable<Duration> position,
  ) => _PlayingPainter(system, timeline, position);
}
