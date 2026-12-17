import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../device.dart';
import '../stalker.dart';
import '../subscription.dart';
import '../updater.dart';
import '../widgets/stb.dart';
import 'downloads_screen.dart';
import 'live_screen.dart';
import 'replay_channels_screen.dart';
import 'settings_screen.dart';
import 'vod_screen.dart';

enum _Kind { exit, tv, replay, films, series, downloads, settings }

class _TileDef {
  final _Kind kind;
  final String label;
  final IconData icon;
  final List<Color> colors;
  const _TileDef(this.kind, this.label, this.icon, this.colors);
}

const _tiles = [
  _TileDef(_Kind.exit, 'QUITTER', Icons.power_settings_new, []),
  _TileDef(_Kind.tv, 'TV', Icons.live_tv_rounded,
      [Color(0xFF1B5E7A), Color(0xFF0B2A3A)]),
  _TileDef(_Kind.replay, 'REPLAY', Icons.history_rounded,
      [Color(0xFFC0392B), Color(0xFF4A0F0A)]),
  _TileDef(_Kind.films, 'VIDÉO CLUB', Icons.movie_creation_rounded,
      [Color(0xFFE8590C), Color(0xFF7A1F05)]),
  _TileDef(_Kind.series, 'SÉRIES', Icons.video_library_rounded,
      [Color(0xFF7B3FA0), Color(0xFF2E1240)]),
  _TileDef(_Kind.downloads, 'TÉLÉCHARGEMENTS', Icons.download_for_offline_rounded,
      [Color(0xFF2E8B57), Color(0xFF0E3322)]),
  _TileDef(_Kind.settings, 'PARAMÈTRES', Icons.settings_rounded,
      [Color(0xFF4F6D7A), Color(0xFF1C2B33)]),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tile = 1; // TV
  final Map<_Kind, int> _sub = {};
  final Map<_Kind, List<Genre>> _cats = {};
  String _mac = '';
  String? _loadedFor;

  Timer? _poll;

  @override
  void initState() {
    super.initState();
    Device.mac().then((m) {
      if (mounted) setState(() => _mac = m);
    });
    _loadCats();
    // No portal yet: wait for the admin / reseller to add one remotely.
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _checkRemote());
    // New version published? Offer it a few seconds after opening.
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) Updater.check(context);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  bool _checking = false;

  Future<void> _checkRemote() async {
    if (_checking || Session.portal != null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _checking = true;
    try {
      final list = await Device.allPortals();
      if (list.isNotEmpty && Session.portal == null) {
        await Session.open(list.first);
        if (!mounted) return;
        setState(() {});
        _loadCats();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${isM3u ? 'Liste ajoutée' : 'Portail ajouté'} à distance : ${list.first.name}')));
      }
    } finally {
      _checking = false;
    }
  }

  bool get _connected => Session.stb != null && Session.error == null;

  Future<void> _loadCats() async {
    final stb = Session.stb;
    if (!_connected || stb == null) return;
    final key = Session.portal?.url;
    if (_loadedFor == key) return;
    _loadedFor = key;
    _cats.clear();
    _sub.clear();
    Future<void> one(_Kind k, Future<List<Genre>> Function() f) async {
      try {
        final list = await f();
        if (mounted) setState(() => _cats[k] = list);
      } catch (_) {}
    }

    await Future.wait([
      one(_Kind.tv, stb.liveGenres),
      one(_Kind.films, () => stb.vodCategories('vod')),
      one(_Kind.series, () => stb.vodCategories('series')),
    ]);
  }

  /// Submenu entries for a tile: (id, title).
  List<(String, String)> _menu(_Kind k) {
    switch (k) {
      case _Kind.tv:
        return [
          ('__all__', 'TOUTES'),
          ('__fav__', 'FAVORIS'),
          for (final g in _cats[k] ?? const <Genre>[])
            (g.id, g.title.toUpperCase()),
        ];
      case _Kind.replay:
        return [
          ('__all__', 'TOUTES'),
          for (final g in _cats[_Kind.tv] ?? const <Genre>[])
            (g.id, g.title.toUpperCase()),
        ];
      case _Kind.films:
      case _Kind.series:
        return [
          for (final g in _cats[k] ?? const <Genre>[])
            (g.id, g.title.toUpperCase()),
        ];
      default:
        return const [];
    }
  }

  void _move(int d) {
    setState(() => _tile = (_tile + d).clamp(0, _tiles.length - 1));
  }

  void _moveSub(int d) {
    final k = _tiles[_tile].kind;
    final n = _menu(k).length;
    if (n == 0) return;
    setState(() => _sub[k] = ((_sub[k] ?? 0) + d).clamp(0, n - 1));
  }

  Future<void> _activate({int? subIndex}) async {
    final t = _tiles[_tile];
    if (t.kind == _Kind.exit) {
      SystemNavigator.pop();
      return;
    }
    if (t.kind == _Kind.downloads) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const DownloadsScreen()));
      if (mounted) setState(() {});
      return;
    }
    if (t.kind == _Kind.settings) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
      if (!mounted) return;
      setState(() {});
      _loadCats();
      return;
    }
    if (!_connected) {
      final msg = Session.portal == null
          ? (isM3u
              ? 'Aucune liste M3U. Ajoutez votre lien dans Paramètres.'
              : 'Aucun portail. Ajoutez le lien du portail dans Paramètres.')
          : 'Non connecté : ${Session.error}';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
      return;
    }
    final menu = _menu(t.kind);
    final i = subIndex ?? _sub[t.kind] ?? 0;
    final sel = menu.isEmpty ? null : menu[i.clamp(0, menu.length - 1)];
    final Widget screen = switch (t.kind) {
      _Kind.tv => LiveScreen(
          initialGenre: sel?.$1 ?? '__all__', initialTitle: sel?.$2),
      _Kind.replay =>
        ReplayChannelsScreen(initialGenre: sel?.$1 ?? '__all__'),
      _Kind.films => VodScreen(module: 'vod', initialCategory: sel?.$1),
      _ => VodScreen(module: 'series', initialCategory: sel?.$1),
    };
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() {});
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowLeft) {
      _move(-1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _move(1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _moveSub(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _moveSub(1);
    } else if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter) {
      _activate();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StbBackground(
        child: Focus(
          autofocus: true,
          onKeyEvent: _onKey,
          child: LayoutBuilder(builder: (context, c) {
            final scale = [c.maxWidth / 900, c.maxHeight / 490]
                .reduce((a, b) => a < b ? a : b)
                .clamp(0.4, 1.6);
            return Stack(
              children: [
                const Positioned(top: 14, right: 18, child: _DateStrip()),
                const Positioned(top: 18, left: 22, child: StbLogo(size: 22)),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 46,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _submenu(scale),
                      SizedBox(height: 14 * scale),
                      _carousel(scale),
                    ],
                  ),
                ),
                Positioned(
                    left: 0, right: 0, bottom: 0, child: _statusLine()),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _submenu(double scale) {
    final t = _tiles[_tile];
    final menu = _menu(t.kind);
    final w = 300 * scale;
    final rowH = 30 * scale;
    if (menu.isEmpty) {
      String? text;
      if (t.kind == _Kind.settings) text = 'MAC  $_mac';
      if (t.kind == _Kind.exit) text = 'Fermer l\'application';
      if (t.kind == _Kind.downloads) text = 'Regarder sans Internet';
      if ((t.kind == _Kind.films || t.kind == _Kind.series) && !_connected) {
        text = 'Non connecté';
      }
      return SizedBox(
        height: rowH * 5 + 40 * scale,
        child: text == null
            ? null
            : Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: w,
                  padding: EdgeInsets.all(10 * scale),
                  decoration: _boxDeco(),
                  child: Text(text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: kAccent,
                          fontSize: 14 * scale,
                          fontWeight: FontWeight.w700)),
                ),
              ),
      );
    }
    final sel = (_sub[t.kind] ?? 0).clamp(0, menu.length - 1);
    const visible = 5;
    final start = (sel - 2).clamp(0, (menu.length - visible).clamp(0, 1 << 30));
    final end = (start + visible).clamp(0, menu.length);
    return Container(
      width: w,
      decoration: _boxDeco(),
      padding: EdgeInsets.symmetric(horizontal: 6 * scale),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _arrow(Icons.keyboard_arrow_up, () => _moveSub(-1), scale),
          for (var i = start; i < end; i++)
            GestureDetector(
              onTap: () {
                setState(() => _sub[t.kind] = i);
                _activate(subIndex: i);
              },
              child: Container(
                height: rowH,
                margin: EdgeInsets.symmetric(vertical: 1.5 * scale),
                padding: EdgeInsets.symmetric(horizontal: 10 * scale),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: i == sel ? kAccent : kPanelLight.withOpacity(0.8),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(menu[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: i == sel ? kOnAccent : kText,
                        fontSize: 13.5 * scale,
                        fontWeight:
                            i == sel ? FontWeight.w800 : FontWeight.w500)),
              ),
            ),
          for (var i = end - start; i < visible; i++)
            SizedBox(height: rowH + 3 * scale),
          _arrow(Icons.keyboard_arrow_down, () => _moveSub(1), scale),
        ],
      ),
    );
  }

  BoxDecoration _boxDeco() => BoxDecoration(
        color: kPanel.withOpacity(0.92),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kLine, width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 14)],
      );

  Widget _arrow(IconData icon, VoidCallback onTap, double scale) =>
      GestureDetector(
        onTap: onTap,
        child: SizedBox(
          height: 20 * scale,
          width: double.infinity,
          child: Icon(icon, color: kAccent, size: 22 * scale),
        ),
      );

  Widget _carousel(double scale) {
    final small = Size(200 * scale, 140 * scale);
    final big = Size(240 * scale, 168 * scale);
    Widget slot(int i) {
      if (i < 0 || i >= _tiles.length) {
        return SizedBox(width: small.width, height: big.height + 30 * scale);
      }
      final center = i == _tile;
      final size = center ? big : small;
      return GestureDetector(
        onTap: () {
          if (center) {
            _activate();
          } else {
            setState(() => _tile = i);
          }
        },
        child: SizedBox(
          height: big.height + 30 * scale,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: size.width,
                height: size.height,
                padding: EdgeInsets.all(center ? 5 * scale : 0),
                decoration: BoxDecoration(
                  color: center ? kAccent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: center
                      ? [
                          BoxShadow(
                              color: kAccent.withOpacity(0.4),
                              blurRadius: 22)
                        ]
                      : const [],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: _TileArt(def: _tiles[i], scale: scale),
                ),
              ),
              SizedBox(height: 6 * scale),
              Text(_tiles[i].label,
                  style: TextStyle(
                      color: center ? kAccent : kText,
                      fontSize: (center ? 17 : 14) * scale,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1)),
            ],
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        IconButton(
          iconSize: 44 * scale,
          color: _tile > 0 ? kAccent : kLine,
          icon: const Icon(Icons.chevron_left),
          onPressed: () => _move(-1),
        ),
        slot(_tile - 1),
        SizedBox(width: 14 * scale),
        slot(_tile),
        SizedBox(width: 14 * scale),
        slot(_tile + 1),
        IconButton(
          iconSize: 44 * scale,
          color: _tile < _tiles.length - 1 ? kAccent : kLine,
          icon: const Icon(Icons.chevron_right),
          onPressed: () => _move(1),
        ),
      ],
    );
  }

  Widget _statusLine() {
    final p = Session.portal;
    final status = p == null
        ? (isM3u ? 'Aucune liste M3U' : 'Aucun portail')
        : _connected
            ? p.name
            : 'Erreur : ${Session.error}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      color: const Color(0x55000000),
      child: Row(
        children: [
          Icon(Icons.circle,
              size: 9,
              color: _connected ? const Color(0xFF3DDC84) : Colors.redAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kMuted, fontSize: 12)),
          ),
          if (Session.account != null)
            Text('Expire : ${Session.account}   ',
                style: const TextStyle(color: kMuted, fontSize: 12)),
          if (Subscription.current != null)
            Text('${Subscription.current!.label}   ',
                style: TextStyle(
                    color: Subscription.current!.status == 'trial'
                        ? kAccent
                        : const Color(0xFF3DDC84),
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          Text('MAC $_mac',
              style: const TextStyle(
                  color: kAccent, fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Artwork drawn for each home tile (no copied images).
class _TileArt extends StatelessWidget {
  final _TileDef def;
  final double scale;
  const _TileArt({required this.def, required this.scale});

  @override
  Widget build(BuildContext context) {
    if (def.kind == _Kind.exit) {
      // Test-card colour bars.
      const bars = [
        Color(0xFFC0C0C0), Color(0xFFC0C000), Color(0xFF00C0C0),
        Color(0xFF00C000), Color(0xFFC000C0), Color(0xFFC00000),
        Color(0xFF0000C0),
      ];
      return Stack(
        fit: StackFit.expand,
        children: [
          Row(children: [
            for (final c in bars) Expanded(child: ColoredBox(color: c)),
          ]),
          Center(
            child: Icon(def.icon,
                color: Colors.white.withOpacity(0.9), size: 54 * scale),
          ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: def.colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -20 * scale,
            bottom: -24 * scale,
            child: Icon(def.icon,
                color: Colors.white.withOpacity(0.10), size: 150 * scale),
          ),
          Center(
            child: Icon(def.icon, color: Colors.white, size: 64 * scale),
          ),
        ],
      ),
    );
  }
}

class _DateStrip extends StatelessWidget {
  const _DateStrip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 6, 14, 6),
      decoration: BoxDecoration(
        color: kBgTop.withOpacity(0.85),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(18),
          bottomRight: Radius.circular(6),
          topRight: Radius.circular(6),
          bottomLeft: Radius.circular(6),
        ),
        border: Border.all(color: kLine),
      ),
      child: const StbClock(),
    );
  }
}
