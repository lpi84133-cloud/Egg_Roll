import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../env/runtime_facade.dart';

/// Wraps `connectivity_plus` + a lightweight DNS probe.
///
/// The interface lists below intentionally include `vpn`, `bluetooth` and
/// `other` — without that, VPN handoffs would briefly emit
/// `[ConnectivityResult.none]` and the gray flow would falsely report the
/// device as offline.
class NetSensor {
  static const Set<ConnectivityResult> _liveInterfaces = <ConnectivityResult>{
    ConnectivityResult.wifi,
    ConnectivityResult.mobile,
    ConnectivityResult.ethernet,
    ConnectivityResult.vpn,
    ConnectivityResult.bluetooth,
    ConnectivityResult.other,
  };

  final Connectivity _plugin = Connectivity();

  /// True only if the device has both a non-`none` interface AND a working
  /// DNS resolver. DNS probe uses 7s timeout (see gray_part_pitfalls.md
  /// — anything lower trips false negatives behind VPN).
  Future<bool> hasLiveLink() async {
    final List<ConnectivityResult> results =
        await _plugin.checkConnectivity();
    final bool anyLive = results.any(_liveInterfaces.contains);
    if (!anyLive) return false;

    try {
      final List<InternetAddress> answer = await InternetAddress.lookup(
        'cloudflare.com',
      ).timeout(RuntimeFacade.dnsProbeTimeout);
      if (answer.isEmpty) return false;
      return answer.first.rawAddress.isNotEmpty;
    } on SocketException {
      return false;
    } on Exception {
      return false;
    }
  }

  /// Raw interface stream — consumers should debounce before reacting.
  Stream<List<ConnectivityResult>> get changes =>
      _plugin.onConnectivityChanged;
}
