import 'package:cantus_flutter/cantus_flutter.dart';

/// Compact spelling for comparing screen notation with transcribed PDF bars.
String jianpuToken(JianpuHit hit) {
  final s = hit.symbol!;
  final octave = (s.octave > 0 ? '^' : ',') * s.octave.abs();
  return '${s.accidental}$octave${s.digit}${'.' * s.dots}${'_' * s.lines}';
}
