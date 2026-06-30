import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'agent_client.dart';
import 'vault_box.dart';

// Background isolate: keep work minimal — no UI access here.
@pragma('vm:entry-point')
Future<void> _backgroundRouter(RemoteMessage message) async {
  // OS shows the system notification automatically. Cold-start taps land
  // in getInitialMessage() so we don't need to persist anything here.
}

const String kAlertChannelId = 'eggroll_alerts';
const String kAlertChannelLabel = 'Egg Roll Alerts';
const String kAlertIconRes = '@drawable/ic_notification';

/// Push notification dispatcher.
///
/// Three distinct entry points, each handled differently:
///   • Cold-start tap        → SAVE URL to vault. Boot gate consumes it.
///   • Warm background tap   → fire `onAlertUrl` callback. NEVER persist
///                              (per TZ, push URL is single-use; next launch
///                              must use the regular verdict URL).
///   • Foreground push       → show our own local notification (Android
///                              auto-suppresses while the app is on top)
///                              → onDidReceiveNotificationResponse → callback.
class AlertRelay {
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final VaultBox _vault;
  FirebaseMessaging? _fcm;
  String? _token;
  bool _booted = false;

  /// In-memory cold-start URL.
  ///
  /// We deliberately keep this as a plain field instead of relying purely
  /// on the secure storage round-trip. Reason: when the user taps a push
  /// from a fully-killed app, `getInitialMessage()` fires during
  /// `awaken()`. Persisting via `flutter_secure_storage` is async; if the
  /// BootGate read the storage before that write committed we'd miss the
  /// URL. Keeping a synchronous in-memory copy plus the persisted backup
  /// makes the read race-free.
  String? _coldStartUrl;

  AlertRelay(this._vault);

  /// Live FCM token. May be null if Firebase isn't configured yet; that's
  /// OK — the verdict service treats `push_token` as optional.
  String? get token => _token;

  /// Returns and clears the cold-start URL captured during `awaken()`.
  /// Must be called AFTER `awaken()` has resolved.
  String? takeColdStartUrl() {
    final String? url = _coldStartUrl;
    _coldStartUrl = null;
    if (url != null) {
      // Clear the persisted backup too so the URL is genuinely one-shot.
      unawaited(_vault.stashPushUrl(null));
    }
    return url;
  }

  /// Fires when a push URL arrives while the app is alive. ContentScreen
  /// hooks into this to live-load the URL without a restart.
  void Function(String url)? onAlertUrl;

  /// Fires when FCM rotates the token. BootGate hooks into this so the
  /// backend stays in sync with the device.
  void Function(String token)? onTokenRotation;

  Future<void> awaken() async {
    if (_booted) return;

    // Restore any cold-start URL that a previous launch stashed but
    // never managed to consume (e.g. app killed before BootGate could
    // read it). The fresh getInitialMessage() result below overwrites
    // this if Firebase has something newer.
    try {
      final String? carried = await _vault.peekPushUrl();
      if (carried != null && carried.isNotEmpty) _coldStartUrl = carried;
    } catch (_) {}

    try {
      await Firebase.initializeApp();
      _fcm = FirebaseMessaging.instance;

      FirebaseMessaging.onBackgroundMessage(_backgroundRouter);

      await _wireLocalChannel();

      _token = await _fcm!.getToken();

      _fcm!.onTokenRefresh.listen((String refreshed) {
        _token = refreshed;
        onTokenRotation?.call(refreshed);
      });

      FirebaseMessaging.onMessage.listen(_onForeground);
      FirebaseMessaging.onMessageOpenedApp.listen(_onWarmTap);

      // CRITICAL: cold-start push tap. The OS delivers the original
      // RemoteMessage that launched the activity. We MUST await this
      // call before BootGate runs `takeColdStartUrl()` — otherwise the
      // gateway logic finishes first and the URL is never seen.
      final RemoteMessage? cold = await _fcm!.getInitialMessage();
      if (cold != null) _onColdTap(cold);

      _booted = true;
    } catch (e) {
      if (kDebugMode) debugPrint('[alert_relay] init skipped: $e');
    }
  }

  Future<void> _wireLocalChannel() async {
    const AndroidInitializationSettings android =
        AndroidInitializationSettings(kAlertIconRes);
    const DarwinInitializationSettings ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _local.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.payload == null) return;
        try {
          final dynamic raw = jsonDecode(response.payload!);
          if (raw is Map) {
            final dynamic url = raw['url'];
            if (url is String && url.isNotEmpty) {
              onAlertUrl?.call(url);
            }
          }
        } catch (_) {}
      },
    );

    if (Platform.isAndroid) {
      final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
          _local.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          kAlertChannelId,
          kAlertChannelLabel,
          description: 'Egg Roll partner & content alerts',
          importance: Importance.high,
        ),
      );
    }
  }

  /// Ask the OS for permission. On Android 13+ this shows the system
  /// dialog; older Androids grant it implicitly.
  ///
  /// ⚠️ If the system reports `denied`, persist that flag so the AlertPromo
  /// never shows again — Android won't let us re-prompt anyway.
  Future<bool> requestUserOptIn() async {
    if (_fcm == null) return false;
    final NotificationSettings settings = await _fcm!.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    final AuthorizationStatus status = settings.authorizationStatus;
    final bool granted = status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;
    await _vault.writeAlertOptedIn(granted);
    if (status == AuthorizationStatus.denied) {
      await _vault.writeAlertOsBlocked();
    }
    return granted;
  }

  void _onForeground(RemoteMessage message) async {
    final RemoteNotification? notification = message.notification;
    if (notification == null) return;
    if (!Platform.isAndroid) return; // iOS shows its own banner.

    final String? bigUrl = message.notification?.android?.imageUrl;
    AndroidNotificationDetails? details;
    if (bigUrl != null && bigUrl.isNotEmpty) {
      final Uint8List? image = await _downloadBytes(bigUrl);
      if (image != null) {
        details = AndroidNotificationDetails(
          kAlertChannelId,
          kAlertChannelLabel,
          importance: Importance.high,
          priority: Priority.high,
          icon: kAlertIconRes,
          styleInformation: BigPictureStyleInformation(
            ByteArrayAndroidBitmap(image),
            largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
          ),
        );
      }
    }
    details ??= const AndroidNotificationDetails(
      kAlertChannelId,
      kAlertChannelLabel,
      importance: Importance.high,
      priority: Priority.high,
      icon: kAlertIconRes,
    );

    final String? payload =
        message.data.isNotEmpty ? jsonEncode(message.data) : null;
    await _local.show(
      notification.hashCode,
      notification.title,
      notification.body,
      NotificationDetails(android: details),
      payload: payload,
    );
  }

  void _onColdTap(RemoteMessage message) {
    final dynamic url = message.data['url'];
    if (url is String && url.isNotEmpty) {
      // Synchronous in-memory copy — BootGate sees it as soon as
      // awaken() resolves. Persisting to secure storage runs in the
      // background as a backup for the (rare) case where the user kills
      // the app before BootGate consumes the URL.
      _coldStartUrl = url;
      unawaited(_vault.stashPushUrl(url));
    }
  }

  void _onWarmTap(RemoteMessage message) {
    final dynamic url = message.data['url'];
    if (url is String && url.isNotEmpty) {
      onAlertUrl?.call(url);
    }
  }

  Future<Uint8List?> _downloadBytes(String url) async {
    try {
      final response = await roamAgent
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) return response.bodyBytes;
    } catch (_) {}
    return null;
  }
}
