import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../env/runtime_facade.dart';
import '../state/verdict.dart';
import 'agent_client.dart';
import 'vault_box.dart';

/// Talks to the verdict service (config endpoint) and persists the winning
/// URL into the local vault.
///
/// Behavioural contract:
///   • POST attribution → JSON → parse {ok, url, expires, message}.
///   • On `ok && url` → store url + expiry in vault, return Verdict.ok.
///   • On `ok=false`   → return Verdict.deny (caller locks LaunchMode.native).
///   • On HTTP error, timeout, parse error → Verdict.fail (caller falls
///     back to the cached URL if there is one, otherwise OfflineView).
class VerdictGateway {
  final VaultBox _vault;

  VerdictGateway(this._vault);

  Future<Verdict> obtain(Map<String, dynamic> payload) async {
    final String endpoint = RuntimeFacade.verdictEndpoint;
    if (endpoint.isEmpty) {
      return Verdict.fail('no-endpoint');
    }

    try {
      final response = await roamAgent
          .post(
            Uri.parse(endpoint),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(RuntimeFacade.verdictTimeout);

      if (response.statusCode != 200) {
        return Verdict.fail('http-${response.statusCode}');
      }

      Map<String, dynamic> decoded;
      try {
        final dynamic raw = jsonDecode(response.body);
        if (raw is! Map) return Verdict.fail('bad-shape');
        decoded = Map<String, dynamic>.from(raw);
      } catch (_) {
        return Verdict.fail('bad-json');
      }

      final Verdict verdict = Verdict.fromMap(decoded);
      if (verdict.ok && verdict.hasUrl) {
        await _vault.writePortalUrl(verdict.url!);
        if (verdict.expiresAt != null) {
          await _vault.writePortalExpiry(verdict.expiresAt!);
        }
      }
      return verdict;
    } catch (e) {
      if (kDebugMode) debugPrint('[verdict_gateway] error: $e');
      return Verdict.fail(e.toString());
    }
  }

  /// Last good URL handed back by the service. May be expired; caller
  /// decides whether stale is preferable to nothing (it usually is).
  Future<String?> cachedUrl() => _vault.readPortalUrl();
}
