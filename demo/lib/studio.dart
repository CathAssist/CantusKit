import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/foundation.dart';

import 'playback.dart';
import 'score.dart';
import 'synth.dart';

/// Host UI state. Display and live mix edits never replace the timeline.
class Studio extends ChangeNotifier {
  Studio(this.doc) {
    player = Playback(route.build(doc.score), sound);
  }

  final Document doc;
  final sound = Sound();
  RouteSpec route = const RouteSpec();
  late Playback player;
  CantusController get control => player.control;
  bool staff = false, harmonies = true, focus = false;
  bool followPlayback = true;
  int octave = 0, anchor = 0;
  double scale = 1;
  JianpuLyricMode lyrics = JianpuLyricMode.automatic;
  bool _disposed = false;

  void edit(VoidCallback update) {
    update();
    notifyListeners();
  }

  void mix(VoidCallback update) {
    update();
    player.syncMix();
    notifyListeners();
  }

  void step(int direction) {
    final visits = control.timeline.visits;
    final visit = control.timeline.visitAt(player.position.value);
    final index = visit == null ? visits.length : visits.indexOf(visit);
    seek(
      index + direction >= visits.length
          ? player.duration
          : visits[(index + direction).clamp(0, visits.length - 1)].start,
    );
  }

  void seek(Duration at) {
    player.seek(at);
    edit(() => anchor++);
  }

  void changeRoute(RouteSpec next) {
    final updated = next.build(doc.score, previous: control);
    route = next;
    anchor++;
    player.dispose();
    player = Playback(updated, sound)..prepare();
    notifyListeners();
  }

  void configureSound() {
    if (player.error == null) {
      player.configure();
    } else {
      // A corrected transposition can bring the score back in range.
      final previous = player;
      player = Playback(previous.control, sound)
        ..position.value = previous.position.value
        ..prepare();
      previous.dispose();
    }
    notifyListeners();
  }

  Future<Uint8List?> exportWave() {
    // Take a snapshot. Edits while the async export runs belong to the next mix.
    final snapshot = route.build(doc.score, previous: control);
    return waveBytes(sound.renderer(snapshot), () => _disposed);
  }

  @override
  void dispose() {
    _disposed = true;
    player.dispose();
    super.dispose();
  }
}
