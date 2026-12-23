import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/track_positions.dart';

/// Changes when newly read track numbers may alter a song-date order. Watch it
/// wherever such an order is worked out.
final trackPositionsProvider = Provider<int>((ref) {
  final revision = TrackPositions.instance.revision;
  revision.addListener(ref.invalidateSelf);
  ref.onDispose(() => revision.removeListener(ref.invalidateSelf));
  return revision.value;
});
