part of 'model.dart';

Map<int, double> _columns(
  Measure bar,
  int ppq,
  double width,
  double minGap,
  Set<Voice>? voices,
  bool includeHarmonies,
) {
  final ticks = <int>{0, bar.length};
  if (includeHarmonies) {
    for (final h in bar.harmoniesFor(voices)) {
      ticks.add(h.tick);
    }
  }
  final meters = <TimeSignature?>{};
  for (final note in bar.notes) {
    if (voices != null && !voices.contains(note.voice)) continue;
    ticks.add(note.start);
    meters.add(bar.staffFor(note.voice).time);
  }
  if (meters.isEmpty) {
    for (final staff in bar.staves.entries) {
      if (voices == null ||
          voices.any(
            (v) => v.part == staff.key.part && v.staff == staff.key.staff,
          )) {
        meters.add(staff.value.time);
      }
    }
  }
  if (meters.length > 1) meters.remove(null);
  if (meters.isEmpty) meters.add(null);
  for (final meter in meters) {
    final groups = meter?.groups ?? const [1];
    final unit = ppq * 4 ~/ (meter?.beatType ?? 4);
    if (unit < 1) throw ArgumentError('Insufficient resolution for meter');
    for (int i = 0, t = 0; t < bar.length; i++) {
      if (i >= 4096) throw UnsupportedError('Too many beats in measure');
      ticks.add(t);
      t += unit * groups[i % groups.length];
    }
  }
  final sorted = ticks.toList()..sort();
  final extra = width - minGap * (sorted.length - 1);
  if (!width.isFinite ||
      width <= 0 ||
      !minGap.isFinite ||
      minGap < 0 ||
      extra < 0) {
    throw ArgumentError('Invalid or insufficient space for measure');
  }
  return {
    for (final (i, t) in sorted.indexed) t: i * minGap + extra * t / bar.length,
  };
}
