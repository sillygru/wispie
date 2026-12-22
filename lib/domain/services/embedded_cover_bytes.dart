/// Recovery of the real image payload from an embedded-tag picture frame.
///
/// The signature scan lives in the native core; this keeps the value object the
/// rest of the app passes around.
library;

import 'dart:typed_data';

import '../../data/rust/wispie_core.dart';

/// How many leading bytes of a file [hasImageSignature] needs to judge it.
const int imageSignatureProbeLength = 16;

/// Whether [head] — the first [imageSignatureProbeLength] bytes of a file —
/// starts with the magic bytes of an image format a decoder will accept.
bool hasImageSignature(Uint8List head) {
  if (head.length < 4) return false;
  final reply = WispieCore.helper({
    'action': 'cover_sniff',
    'headOnly': true,
  }, bytes: head);
  return reply['present'] == true;
}
