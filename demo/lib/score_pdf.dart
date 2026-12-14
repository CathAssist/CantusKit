import 'dart:typed_data';

import 'package:cantus_pdf/cantus_pdf.dart';

import 'studio.dart';

export 'package:cantus_pdf/cantus_pdf.dart' show scorePaper;

Future<Uint8List?> scorePdf(
  Studio studio, {
  required bool Function() cancelled,
}) => renderScorePdf(
  studio.control,
  textFont: (
    family: 'NotoSansSC-Subset',
    asset: 'assets/NotoSansSC-Subset.ttf',
  ),
  staff: studio.staff,
  title: studio.doc.name,
  showHarmonies: studio.harmonies,
  octaveShift: studio.octave,
  lyricMode: studio.lyrics,
  cancelled: cancelled,
);
