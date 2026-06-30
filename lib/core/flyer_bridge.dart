import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appsflyer_sdk/appsflyer_sdk.dart';
import 'package:flutter/foundation.dart';

import '../env/analytics_pack.dart';
import '../env/runtime_facade.dart';
import 'agent_client.dart';

/// Bridge over the AppsFlyer SDK.
///
/// The class keeps three independent buckets of data because the SDK fires
/// them on different callbacks at different times:
///   • `_installPayload` — `onInstallConversionData`, fires once per
///                         install with the attribution truth.
///   • `_deepLinkPayload` — `onDeepLinking`, fires when the user clicked
///                         an UDL before launch.
///   • `_resumePayload`  — `onAppOpenAttribution`, fires when the app is
///                         opened via a deferred deep link.
///
/// `composePayload()` merges all three, attribution wins, deep-link fills
/// in only the keys attribution didn't carry. Device-side fields (af_id,
/// bundle_id, os, store_id, locale, push_token, firebase_project_id) are
/// added last and always overwrite duplicates — those are facts about THIS
/// device and outrank anything the SDK invented.
class FlyerBridge {
  AppsflyerSdk? _sdk;

  Map<String, dynamic>? _installPayload;
  Map<String, dynamic>? _deepLinkPayload;
  Map<String, dynamic>? _resumePayload;

  final Completer<Map<String, dynamic>> _attributionGate = Completer();
  final Completer<void> _deepLinkGate = Completer();

  bool _booted = false;

  Future<void> awaken() async {
    if (_booted) return;
    _booted = true;

    final String devKey = RuntimeFacade.partnerKey;
    if (devKey.isEmpty) {
      // No key yet — skip SDK init, gate stays empty so callers can move on.
      if (!_attributionGate.isCompleted) _attributionGate.complete(<String, dynamic>{});
      if (!_deepLinkGate.isCompleted) _deepLinkGate.complete();
      return;
    }

    final AppsFlyerOptions options = AppsFlyerOptions(
      afDevKey: devKey,
      appId: RuntimeFacade.storeNumericId,
      showDebug: kDebugMode,
      timeToWaitForATTUserAuthorization: 10,
    );

    _sdk = AppsflyerSdk(options);

    _sdk!.onInstallConversionData((dynamic raw) async {
      final Map<String, dynamic> payload = _extractPayload(raw);
      if (payload['af_status'] == 'Organic') {
        await Future<void>.delayed(RuntimeFacade.gcdRetryDelay);
        final Map<String, dynamic>? gcd = await _retryViaGcd();
        _installPayload = gcd ?? payload;
      } else {
        _installPayload = payload;
      }
      if (!_attributionGate.isCompleted) {
        _attributionGate.complete(_installPayload!);
      }
    });

    _sdk!.onAppOpenAttribution((dynamic raw) {
      _resumePayload = _extractPayload(raw);
    });

    _sdk!.onDeepLinking((DeepLinkResult result) {
      try {
        final Map<String, dynamic>? click =
            result.deepLink?.clickEvent;
        if (click != null) _deepLinkPayload = Map<String, dynamic>.from(click);
      } catch (_) {}
      if (!_deepLinkGate.isCompleted) _deepLinkGate.complete();
    });

    try {
      await _sdk!.initSdk(
        registerConversionDataCallback: true,
        registerOnAppOpenAttributionCallback: true,
        registerOnDeepLinkingCallback: true,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('[flyer_bridge] initSdk failed: $e');
      if (!_attributionGate.isCompleted) {
        _attributionGate.complete(<String, dynamic>{});
      }
      if (!_deepLinkGate.isCompleted) _deepLinkGate.complete();
    }
  }

  Map<String, dynamic> _extractPayload(dynamic raw) {
    if (raw is Map) {
      final Map<String, dynamic> top = Map<String, dynamic>.from(raw);
      final dynamic inner = top['payload'];
      if (inner is Map) return Map<String, dynamic>.from(inner);
      return top;
    }
    return <String, dynamic>{};
  }

  Future<Map<String, dynamic>> awaitAttribution({Duration? customTimeout}) {
    return _attributionGate.future.timeout(
      customTimeout ?? RuntimeFacade.attributionTimeoutFirst,
      onTimeout: () => <String, dynamic>{},
    );
  }

  Future<void> awaitDeepLink() async {
    await _deepLinkGate.future.timeout(
      RuntimeFacade.deepLinkTimeout,
      onTimeout: () {},
    );
  }

  Future<String?> installId() async {
    if (_sdk == null) return null;
    try {
      return await _sdk!.getAppsFlyerUID();
    } catch (_) {
      return null;
    }
  }

  /// GCD (Get Conversion Data) retry. Used only when first callback fires
  /// `af_status == Organic` for what we suspect is a paid install.
  Future<Map<String, dynamic>?> _retryViaGcd() async {
    try {
      final String? uid = await installId();
      if (uid == null) return null;
      final String appKey = Platform.isIOS
          ? RuntimeFacade.storeNumericId
          : RuntimeFacade.bundleId;
      final String url = buildGcdUrl(appKey, uid);
      if (url.isEmpty) return null;
      final response = await roamAgent
          .get(
            Uri.parse(url),
            headers: <String, String>{
              'authorization': 'Bearer ${RuntimeFacade.partnerKey}',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final dynamic decoded = jsonDecode(response.body);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (e) {
      if (kDebugMode) debugPrint('[flyer_bridge] GCD retry failed: $e');
    }
    return null;
  }

  /// Builds the full POST body for the verdict service.
  ///
  /// Order matters:
  ///   1. attribution payload first (wins all keys it knows about);
  ///   2. deep link payload + resume payload via `putIfAbsent` so they only
  ///      fill in missing keys;
  ///   3. device-side keys appended last → they overwrite anything the SDK
  ///      may have given us with a wrong value (the device IS the truth
  ///      for af_id, bundle_id, os, store_id and locale).
  Future<Map<String, dynamic>> composePayload({
    required String locale,
    String? pushToken,
  }) async {
    final Map<String, dynamic> bag = <String, dynamic>{};

    if (_installPayload != null) bag.addAll(_installPayload!);
    _deepLinkPayload?.forEach((String k, dynamic v) => bag.putIfAbsent(k, () => v));
    _resumePayload?.forEach((String k, dynamic v) => bag.putIfAbsent(k, () => v));

    final String? uid = await installId();
    bag['af_id'] = uid ?? '';
    bag['bundle_id'] = RuntimeFacade.bundleId;
    bag['os'] = Platform.isAndroid ? 'Android' : 'iOS';
    bag['store_id'] = RuntimeFacade.storeId;
    bag['locale'] = locale;

    if (pushToken != null && pushToken.isNotEmpty) {
      bag['push_token'] = pushToken;
    }
    final String project = RuntimeFacade.fcmSenderId;
    if (project.isNotEmpty) {
      bag['firebase_project_id'] = project;
    }

    if (kDebugMode) {
      debugPrint('[flyer_bridge] composed payload: ${jsonEncode(bag)}');
    }
    return bag;
  }
}
