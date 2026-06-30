// What the verdict service hands back to the client.
//
// Two success shapes:
//   { "ok": true,  "url": "...", "expires": <unix-ts> }   → open WebView
//   { "ok": false, "message": "organic" }                 → show the game
//
// Anything else (HTTP error, timeout, garbled body) becomes a [Verdict.fail].

class Verdict {
  final bool ok;
  final String? url;
  final String? note;
  final int? expiresAt;

  const Verdict._({
    required this.ok,
    this.url,
    this.note,
    this.expiresAt,
  });

  bool get hasUrl => url != null && url!.isNotEmpty;

  factory Verdict.ok(String url, {int? expiresAt}) =>
      Verdict._(ok: true, url: url, expiresAt: expiresAt);

  factory Verdict.deny(String? note) => Verdict._(ok: false, note: note);

  factory Verdict.fail(String reason) =>
      Verdict._(ok: false, note: 'fail:$reason');

  factory Verdict.fromMap(Map<String, dynamic> data) {
    final bool ok = data['ok'] == true;
    final String? url = data['url'] as String?;
    final String? message = data['message'] as String?;
    final int? expires = (data['expires'] is int)
        ? data['expires'] as int
        : (data['expires'] is String)
            ? int.tryParse(data['expires'] as String)
            : null;
    if (ok && url != null && url.isNotEmpty) {
      return Verdict.ok(url, expiresAt: expires);
    }
    return Verdict.deny(message);
  }
}
