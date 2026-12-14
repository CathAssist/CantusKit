# cantus_pdf

Add this optional Flutter package to a host that already uses CantusKit.
It depends on `cantus_core`, `cantus_flutter` and `pdf`. It does not open a
print dialog, write to storage, access the network or change playback.

```dart
import 'package:cantus_pdf/cantus_pdf.dart';

final bytes = await renderScorePdf(controller, staff: true);
```

The default notation is numbered. The export snapshots visible voices,
uses the controller's follow voice and prints the written score once.
Pass `showHarmonies`, `octaveShift` and `lyricMode` to match the view.
An optional `cancelled` callback can stop the export and return null.
The [acceptance app](../../tool/acceptance/lib/main.dart) demonstrates sharing.

## Fonts

Android 8+ and iOS use the local system font for Chinese. The native
plugin returns glyph outlines in 1000 units per em. Android approximates
the contours with line segments and iOS preserves Core Text curves.
Outlined characters can't be selected or copied. The package contains
only ASCII and music font subsets. For characters without outlines,
including color emoji, Flutter renders a small fallback image. Availability
depends on the device. Other platforms use this fallback for all characters
outside the supplied TrueType font.

The [demo](../../demo/lib/score_pdf.dart) passes `textFont` with a registered
Flutter family and its TrueType asset path for searchable Chinese in desktop
and Web PDFs. That font is bundled only by the demo. The font generation
script and font licenses are documented in the [demo guide](../../demo/README.md).
