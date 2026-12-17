import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

import 'config.dart';
import 'device.dart';
import 'screens/home_screen.dart';
import 'subscription.dart';
import 'video_quality.dart';
import 'widgets/stb.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const StbApp());
}

class StbApp extends StatelessWidget {
  const StbApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
        title: appTitle,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Manrope',
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent,
            brightness: Brightness.dark,
            primary: kAccent,
            onPrimary: kOnAccent,
            surface: kPanel,
          ),
          scaffoldBackgroundColor: kBgTop,
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: kPanelLight,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: kLine),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: kLine),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: kAccent, width: 2),
            ),
          ),
        ),
        home: const SplashScreen(),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _status = 'Chargement...';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final mac = await Device.mac();
    await VideoQuality.load();
    await Device.key();
    final sub = await Subscription.check(subscriptionAppId, mac);
    if (sub != null && sub.blocked) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ExpiredScreen(
          app: subscriptionAppId,
          appName: appTitle,
          mac: mac,
          accent: kAccent,
          background: kBgTop,
          next: () => const SplashScreen(),
        ),
      ));
      return;
    }
    setState(() => _status = isM3u ? 'Recherche de la liste...' : 'Recherche du portail...');
    final portals = await Device.allPortals();
    if (portals.isNotEmpty) {
      final active = await Device.activeUrl();
      final p = portals.firstWhere((e) => e.url == active,
          orElse: () => portals.first);
      if (mounted) setState(() => _status = isM3u ? 'Chargement de la liste...' : 'Connexion au portail...');
      await Session.open(p);
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StbBackground(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const StbLogo(size: 44),
              const SizedBox(height: 28),
              const SizedBox(
                width: 160,
                child: LinearProgressIndicator(
                    color: kAccent, backgroundColor: kPanelLight),
              ),
              const SizedBox(height: 14),
              Text(_status, style: const TextStyle(color: kMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
