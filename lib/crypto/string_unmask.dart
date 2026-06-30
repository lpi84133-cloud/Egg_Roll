import 'dart:typed_data';

// String unmasking for Egg Roll.
//
// All sensitive strings (API endpoint host/path, partner SDK key, FCM project
// number) live in this binary as XOR-masked byte arrays. The mask is derived
// from a project-unique seed phrase ("ovumroll") so two builds in this dev
// account share neither the same key stream nor any plaintext literals.
//
// Algorithm (intentionally different from the template pattern):
//   1. Fold the seed phrase into a 32-bit accumulator with shift+rotate.
//   2. Drive an xorshift32 RNG with that accumulator.
//   3. Emit a 20-byte key stream (longer than the typical 16 to avoid
//      easy period detection in static analysis).
//   4. `reveal()` XORs each input byte with `keyStream[i % 20]`.
//
// To rotate the seed: change `_seedPhrase`, then regenerate every byte array
// in lib/env/*.dart via `dart run tool/mask_encoder.dart`.

const String _seedPhrase = 'ovumroll';

Uint8List _buildKeyStream() {
  if (_seedPhrase.isEmpty) return Uint8List(20);

  int acc = 0x9E3779B1;
  for (final int unit in _seedPhrase.codeUnits) {
    acc = ((acc << 5) | (acc >> 27)) & 0xFFFFFFFF;
    acc = (acc ^ unit) & 0xFFFFFFFF;
    acc = (acc + 0x6D2B79F5) & 0xFFFFFFFF;
  }
  if (acc == 0) acc = 0x1A2B3C4D;

  final Uint8List stream = Uint8List(20);
  int state = acc;
  for (int i = 0; i < stream.length; i++) {
    state ^= (state << 13) & 0xFFFFFFFF;
    state ^= (state >> 17) & 0xFFFFFFFF;
    state ^= (state << 5) & 0xFFFFFFFF;
    state &= 0xFFFFFFFF;
    stream[i] = state & 0xFF;
  }
  return stream;
}

final Uint8List _keyStream = _buildKeyStream();

/// Reveal a masked byte payload back to its original UTF-8 string.
String reveal(List<int> bytes) {
  if (bytes.isEmpty) return '';
  final Uint8List out = Uint8List(bytes.length);
  for (int i = 0; i < bytes.length; i++) {
    out[i] = bytes[i] ^ _keyStream[i % _keyStream.length];
  }
  return String.fromCharCodes(out);
}

/// Mask a plaintext string into the byte array form used in env/*.dart.
/// Kept here so `tool/mask_encoder.dart` can call the same routine
/// (single source of truth for the seed/algorithm pair).
List<int> mask(String plain) {
  final List<int> codeUnits = plain.codeUnits;
  final List<int> out = List<int>.filled(codeUnits.length, 0);
  for (int i = 0; i < codeUnits.length; i++) {
    out[i] = codeUnits[i] ^ _keyStream[i % _keyStream.length];
  }
  return out;
}
