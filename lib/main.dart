import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/agent_client.dart';
import 'core/alert_relay.dart';
import 'core/flyer_bridge.dart';
import 'core/net_sensor.dart';
import 'core/vault_box.dart';
import 'core/verdict_gateway.dart';
import 'shell/boot_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Firebase + App Check come up first because everything else may need
  // them. Both calls intentionally swallow failures — when Firebase isn't
  // configured (no google-services.json) the gray flow still runs.
  try {
    await Firebase.initializeApp();
    await FirebaseAppCheck.instance.activate(
      androidProvider: kDebugMode
          ? AndroidProvider.debug
          : AndroidProvider.playIntegrity,
    );
  } catch (_) {}

  // Cosmetic system-UI tweaks. Status-bar icons stay light because every
  // background image is dark/orange. Both portrait + landscape are allowed
  // on the loading screen so the user can see the right `loadvertical` /
  // `loadhorizontal` art for their device pose.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));

  // Bring up shared singletons before runApp() so the boot gate sees
  // ready instances.
  await roamAgent.warmUp();
  final VaultBox vault = VaultBox();
  await vault.hydrate();
  final NetSensor netSensor = NetSensor();
  final FlyerBridge flyer = FlyerBridge();
  final VerdictGateway gateway = VerdictGateway(vault);
  final AlertRelay alerts = AlertRelay(vault);

  runApp(EggRollApp(
    vault: vault,
    netSensor: netSensor,
    flyer: flyer,
    gateway: gateway,
    alerts: alerts,
  ));
}

class EggRollApp extends StatelessWidget {
  final VaultBox vault;
  final NetSensor netSensor;
  final FlyerBridge flyer;
  final VerdictGateway gateway;
  final AlertRelay alerts;

  const EggRollApp({
    super.key,
    required this.vault,
    required this.netSensor,
    required this.flyer,
    required this.gateway,
    required this.alerts,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Egg Roll',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFB347),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFFFF6E0),
        fontFamily: 'Roboto',
      ),
      home: BootGate(
        vault: vault,
        netSensor: netSensor,
        flyer: flyer,
        gateway: gateway,
        alerts: alerts,
      ),
    );
  }
}
