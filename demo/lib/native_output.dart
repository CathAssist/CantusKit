import 'package:cantus_playback/cantus_playback.dart';

import 'preview_output.dart';

/// CantusPlayer opens and closes the native device for each playback span.
class LocalOutput implements PreviewOutput {
  @override
  AudioOutputFactory? get factory => null;

  @override
  Future<void> activate() async {}

  @override
  Future<void> suspend() async {}

  @override
  Future<void> close() async {}
}
