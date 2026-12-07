import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

import 'cloud.dart';
import 'models.dart';
import 'screens/dashboard_screen.dart';
import 'screens/playlists_screen.dart';
import 'storage.dart';
import 'widgets/common.dart';
import 'subscription.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const ZtApp());
}

class ZtApp extends StatelessWidget {
  const ZtApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZTIPTV',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00B4D8),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: kBg,
        appBarTheme: const AppBarTheme(backgroundColor: kBg),
      ),
      home: const StartScreen(),
    );
  }
}

/// Opens the last used playlist, or the playlist manager the first time.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final mac = await Cloud.deviceMac();
    final sub = await Subscription.check('ztiptv', mac);
    if (sub != null && sub.blocked) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ExpiredScreen(
          app: 'ztiptv',
          appName: 'ZTIPTV',
          mac: mac,
          accent: const Color(0xFF00B4D8),
          background: const Color(0xFF0B1220),
          next: () => const StartScreen(),
        ),
      ));
      return;
    }
    List<Playlist> list;
    try {
      list = await Cloud.devicePlaylists();
      await Storage.savePlaylists(list);
    } catch (_) {
      list = await Storage.playlists(); // offline: use the last known list
    }
    final id = await Storage.activeId();
    Playlist? active;
    for (final p in list) {
      if (p.id == id) active = p;
    }
    if (active == null && list.isNotEmpty) active = list.first;
    if (!mounted) return;
    final Widget next = active != null
        ? DashboardScreen(playlist: active)
        : const PlaylistsScreen();
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => next));
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: ZtLogo(size: 48)));
  }
}

class ZtLogo extends StatelessWidget {
  final double size;
  const ZtLogo({super.key, this.size = 28});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [Color(0xFF00B4D8), Color(0xFF7B2FF7)],
      ).createShader(r),
      child: Text(
        'ZTIPTV',
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          letterSpacing: 3,
          color: Colors.white,
        ),
      ),
    );
  }
}
