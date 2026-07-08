// Encodes plaintext secrets into the masked byte arrays used in
// lib/env/*.dart. Run with `dart run tool/mask_encoder.dart`.
//
// Never use PowerShell loops on Windows — 32-bit overflow corrupts the
// values. Use Dart only.
//
// This tool re-implements the same masking routine that lives in
// lib/crypto/string_unmask.dart. Keep the two in sync: if the seed
// phrase or algorithm changes there, mirror the change here and re-run
// to regenerate every byte array under lib/env/.

import 'dart:typed_data';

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

final Uint8List _key = _buildKeyStream();

List<int> _mask(String plain) {
  final List<int> codeUnits = plain.codeUnits;
  final List<int> out = List<int>.filled(codeUnits.length, 0);
  for (int i = 0; i < codeUnits.length; i++) {
    out[i] = codeUnits[i] ^ _key[i % _key.length];
  }
  return out;
}

void _emit(String label, String plain) {
  final List<int> bytes = _mask(plain);
  final String formatted =
      bytes.map((int b) => '0x${b.toRadixString(16).padLeft(2, '0')}').join(', ');
  // ignore: avoid_print
  print('// $label = "$plain"');
  // ignore: avoid_print
  print('const <int>[$formatted],');
  // ignore: avoid_print
  print('');
}

void main() {
  _emit('configHost', 'https://eggrroll.com');
  _emit('configPath', '/config.php');

  _emit('gcdHost', 'https://gcdsdk.appsflyer.com');
  _emit('gcdPath', '/install_data/v4.0/');

  _emit('chromeRev', '149.0.7827.163');
  _emit('webkitRev', '537.36');

  // Real credentials — never commit a copy of this file with these
  // strings inlined. The build only ever sees the masked output.
  _emit('partnerKey', 'DK3gwepYXuZBiueBRZKA4M');
  _emit('fcmProject', '935205056515');
}
