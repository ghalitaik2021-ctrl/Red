import 'package:flutter/material.dart';

import '../device.dart';
import '../widgets/stb.dart';
import 'live_screen.dart';
import 'settings_screen.dart';
import 'vod_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _mac = '';

  @override
  void initState() {
    super.initState();
    Device.mac().then((m) {
      if (mounted) setState(() => _mac = m);
    });
  }

  Future<void> _open(Widget screen, {bool needsPortal = true}) async {
    if (needsPortal && (Session.stb == null || Session.error != null)) {
      final msg = Session.portal == null
          ? 'Aucun portail. Ajoutez le lien du portail dans Paramètres.'
          : 'Portail non connecté : ${Session.error}';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(msg),
          action: SnackBarAction(
              label: 'Paramètres',
              textColor: kAccent,
              onPressed: () => _open(const SettingsScreen(),
                  needsPortal: false)),
        ));
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _Tile(
          icon: Icons.live_tv_rounded,
          label: 'TV en direct',
          autofocus: true,
          onTap: () => _open(const LiveScreen())),
      _Tile(
          icon: Icons.movie_creation_outlined,
          label: 'Films',
          onTap: () => _open(const VodScreen(module: 'vod'))),
      _Tile(
          icon: Icons.video_library_outlined,
          label: 'Séries',
          onTap: () => _open(const VodScreen(module: 'series'))),
      _Tile(
          icon: Icons.settings_outlined,
          label: 'Paramètres',
          onTap: () => _open(const SettingsScreen(), needsPortal: false)),
    ];

    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            const StbTopBar(back: false),
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final wide = c.maxWidth > 700;
                if (wide) {
                  final size = ((c.maxWidth - 120) / 4).clamp(120.0, 230.0);
                  return Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final t in tiles)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: SizedBox(
                                width: size, height: size * 1.05, child: t),
                          ),
                      ],
                    ),
                  );
                }
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      children: tiles,
                    ),
                  ),
                );
              }),
            ),
            _StatusBar(mac: _mac),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool autofocus;

  const _Tile(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.autofocus = false});

  @override
  Widget build(BuildContext context) {
    return StbFocus(
      autofocus: autofocus,
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      builder: (context, f) => AnimatedScale(
        scale: f ? 1.07 : 1,
        duration: const Duration(milliseconds: 150),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: f
                  ? const [Color(0xFFFFC452), Color(0xFFF29A00)]
                  : const [kPanelLight, kPanel],
            ),
            border: Border.all(color: f ? kAccent : kLine, width: 2),
            boxShadow: f
                ? [
                    BoxShadow(
                        color: kAccent.withOpacity(0.35),
                        blurRadius: 24,
                        spreadRadius: 1)
                  ]
                : const [],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 64, color: f ? kOnAccent : kAccent),
              const SizedBox(height: 14),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: f ? kOnAccent : kText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  final String mac;
  const _StatusBar({required this.mac});

  @override
  Widget build(BuildContext context) {
    final p = Session.portal;
    final ok = p != null && Session.error == null && Session.stb != null;
    final status = p == null
        ? 'Aucun portail'
        : ok
            ? p.name
            : 'Erreur : ${Session.error}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0x66000000),
        border: Border(top: BorderSide(color: kLine)),
      ),
      child: Wrap(
        spacing: 22,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _kv('MAC', mac),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle,
                  size: 10,
                  color: ok ? const Color(0xFF3DDC84) : Colors.redAccent),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kText, fontSize: 13)),
              ),
            ],
          ),
          if (Session.account != null) _kv('Expire', Session.account!),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '$k  ', style: const TextStyle(color: kMuted)),
          TextSpan(
              text: v,
              style: const TextStyle(
                  color: kAccent,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace')),
        ]),
        style: const TextStyle(fontSize: 13),
      );
}
