import 'notation.dart';

/// Written beat groups, shared by layout and the performance clock.
Iterable<({int tick, bool downbeat})> beatGrid(
  TimeSignature? meter,
  int ppq,
  int length, {
  bool pickup = false,
}) sync* {
  final groups = meter?.groups ?? const [1];
  final denominator = meter?.beatType ?? 4;
  // MusicXML imports guarantee this. For hand-built scores, truncating the
  // beat unit can shift every subsequent pulse and even add an extra beat.
  if (ppq * 4 % denominator != 0) {
    throw ArgumentError('Insufficient resolution for meter');
  }
  final unit = ppq * 4 ~/ denominator;
  // A pickup occupies the end of the nominal bar. A partial beat at its
  // start has no attack on the beat grid.
  var tick = 0;
  if (pickup && meter != null && length < unit * meter.beats) {
    tick = length - unit * meter.beats;
  }
  for (var i = 0; tick < length; i++) {
    if (i >= 4096) throw UnsupportedError('Too many beats in measure');
    if (tick >= 0) yield (tick: tick, downbeat: i == 0);
    tick += unit * groups[i % groups.length];
  }
}
