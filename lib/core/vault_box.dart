import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../env/runtime_facade.dart';
import '../state/launch_mode.dart';

/// Persistent state for the gray flow.
///
/// Splits the data between two backends on purpose:
///   • `SharedPreferences` for non-sensitive flags (mode, snooze timers,
///     boolean opt-ins).
///   • `FlutterSecureStorage` for anything URL-shaped (verdict landing URL,
///     pending push URL) — the AndroidKeyStore-backed store keeps those out
///     of plain `prefs.xml` on rooted devices.
class VaultBox {
  // SharedPrefs keys — intentionally different from the template so two
  // co-existing apps from the same developer don't share scan signatures.
  static const String _kLaunchMode = 'launch_mode_v2';
  static const String _kPortalExpiry = 'portal_expiry';
  static const String _kAlertSnoozeUntil = 'alert_snooze_until';
  static const String _kAlertOptedIn = 'alert_opted_in';
  static const String _kAlertOsBlocked = 'alert_os_blocked';

  // Secure keys.
  static const String _kSavedPortalUrl = 'last_portal';
  static const String _kPendingPushUrl = 'pending_push';

  late SharedPreferences _prefs;
  final FlutterSecureStorage _safe = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<void> hydrate() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // ─── launch mode ────────────────────────────────────────────────────
  LaunchMode readLaunchMode() =>
      LaunchMode.parse(_prefs.getString(_kLaunchMode));

  Future<void> writeLaunchMode(LaunchMode mode) async {
    await _prefs.setString(_kLaunchMode, mode.persistKey());
  }

  // ─── portal URL ─────────────────────────────────────────────────────
  Future<String?> readPortalUrl() async {
    try {
      return await _safe.read(key: _kSavedPortalUrl);
    } catch (_) {
      return null;
    }
  }

  Future<void> writePortalUrl(String url) async {
    try {
      await _safe.write(key: _kSavedPortalUrl, value: url);
    } catch (_) {}
  }

  // ─── portal expiry ──────────────────────────────────────────────────
  int? readPortalExpiry() => _prefs.getInt(_kPortalExpiry);

  Future<void> writePortalExpiry(int unixTs) async {
    await _prefs.setInt(_kPortalExpiry, unixTs);
  }

  bool isPortalExpired() {
    final int? expires = readPortalExpiry();
    if (expires == null) return true;
    final int now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= expires;
  }

  // ─── push permission UX state ──────────────────────────────────────
  bool readAlertOptedIn() => _prefs.getBool(_kAlertOptedIn) ?? false;

  Future<void> writeAlertOptedIn(bool granted) async {
    await _prefs.setBool(_kAlertOptedIn, granted);
  }

  bool readAlertOsBlocked() => _prefs.getBool(_kAlertOsBlocked) ?? false;

  Future<void> writeAlertOsBlocked() async {
    await _prefs.setBool(_kAlertOsBlocked, true);
  }

  int? readAlertSnoozeUntil() => _prefs.getInt(_kAlertSnoozeUntil);

  Future<void> writeAlertSnoozeUntil(int unixTs) async {
    await _prefs.setInt(_kAlertSnoozeUntil, unixTs);
  }

  /// Bumps the snooze marker by the configured window (3 days).
  Future<void> snoozeAlertPromo() async {
    final int now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final int next = now + RuntimeFacade.alertSnoozeWindow.inSeconds;
    await writeAlertSnoozeUntil(next);
  }

  /// Decides whether the AlertPromo screen should appear before the portal.
  ///
  /// Order of checks matters — if the user already approved or the OS
  /// permanently denied the request, we never show the promo again.
  bool shouldShowAlertPromo() {
    if (readAlertOptedIn()) return false;
    if (readAlertOsBlocked()) return false;
    final int? next = readAlertSnoozeUntil();
    if (next == null) return true;
    final int now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= next;
  }

  // ─── pending push URL (cold-start carryover) ───────────────────────
  Future<String?> peekPushUrl() async {
    try {
      return await _safe.read(key: _kPendingPushUrl);
    } catch (_) {
      return null;
    }
  }

  Future<void> stashPushUrl(String? url) async {
    try {
      if (url == null || url.isEmpty) {
        await _safe.delete(key: _kPendingPushUrl);
      } else {
        await _safe.write(key: _kPendingPushUrl, value: url);
      }
    } catch (_) {}
  }

  Future<String?> drainPushUrl() async {
    final String? url = await peekPushUrl();
    if (url != null) {
      try {
        await _safe.delete(key: _kPendingPushUrl);
      } catch (_) {}
    }
    return url;
  }
}
