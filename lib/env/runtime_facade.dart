import 'analytics_pack.dart';
import 'endpoint_pack.dart';
import 'legal_pack.dart';

// Facade over every env file. Anything outside lib/env/ that needs a
// constant goes through this class so we never sprinkle URL/key literals
// across the code base.

abstract final class RuntimeFacade {
  // ─── app identity ─────────────────────────────────────────────
  static const String bundleId = 'com.eggroll.eggrollgame';
  static const String storeId = 'com.eggroll.eggrollgame';
  static const String displayName = 'Egg Roll';

  // iOS App Store numeric ID — empty for Android-only builds.
  static const String storeNumericId = '';

  // ─── attribution / push secrets ───────────────────────────────
  static String get partnerKey => resolvePartnerKey();
  static String get fcmSenderId => resolveFcmProjectNumber();

  // ─── verdict service ──────────────────────────────────────────
  static String get verdictEndpoint => resolveVerdictEndpoint();

  // ─── legal links shown in the game menu ───────────────────────
  static const String siteUrl = kSiteUrl;
  static const String privacyUrl = kPrivacyUrl;
  static const String supportUrl = kSupportUrl;

  // ─── timing knobs ─────────────────────────────────────────────

  /// How long Push-promo stays hidden after a "Skip" tap (3 days).
  static const Duration alertSnoozeWindow = Duration(days: 3);

  /// Delay before GCD retry when AppsFlyer returns Organic on first launch.
  static const Duration gcdRetryDelay = Duration(seconds: 5);

  /// Hard timeout for the attribution wait on first launch.
  static const Duration attributionTimeoutFirst = Duration(seconds: 30);

  /// Shorter timeout for returning users — keeps total cold-start under 10s.
  static const Duration attributionTimeoutReturn = Duration(seconds: 10);

  /// Deep-link wait window.
  static const Duration deepLinkTimeout = Duration(seconds: 5);

  /// Verdict service POST timeout.
  static const Duration verdictTimeout = Duration(seconds: 15);

  /// DNS probe timeout — 7s, raised from the usual 3s so that VPN tunnels
  /// don't trip a false negative.
  static const Duration dnsProbeTimeout = Duration(seconds: 7);

  /// Connectivity-drop debounce inside the portal stage. 700ms is below the
  /// threshold of human perception but absorbs every observed VPN-hop blip.
  static const Duration offlineDebounce = Duration(milliseconds: 700);
}
