import '../crypto/string_unmask.dart';

// Verdict-service endpoint for Egg Roll.
//
// The backend URL is stored as two masked byte arrays (host + path) so the
// domain never appears in plaintext under `strings` or `binwalk`. Both
// pieces are unmasked with the project-specific key stream from
// crypto/string_unmask.dart.
//
// Regenerating the bytes:
//   1. Open tool/mask_encoder.dart, set the plaintext strings.
//   2. Run `dart run tool/mask_encoder.dart` and paste the printed arrays
//      back into this file.

const List<int> _hostBytes = <int>[
  0x30, 0x7a, 0x60, 0x84, 0x39, 0xae, 0x20, 0x35,
  0x7f, 0x49, 0x3e, 0x79, 0x31, 0x4a, 0x71, 0xeb,
  0x70, 0xab, 0x6a, 0x97,
];

const List<int> _pathBytes = <int>[
  0x77, 0x6d, 0x7b, 0x9a, 0x2c, 0xfd, 0x68, 0x34,
  0x6a, 0x46, 0x29,
];

/// Returns the full URL the verdict client should POST attribution to.
/// Returns an empty string only if both byte arrays are intentionally cleared
/// (treated by the gateway as "endpoint not configured").
String resolveVerdictEndpoint() {
  if (_hostBytes.isEmpty) return '';
  return reveal(_hostBytes) + reveal(_pathBytes);
}
