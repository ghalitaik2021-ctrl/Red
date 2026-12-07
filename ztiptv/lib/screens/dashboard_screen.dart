import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../m3u_parser.dart';
import '../main.dart';
import '../models.dart';
import '../storage.dart';
import '../widgets/common.dart';
import '../xtream.dart';
import 'live_screen.dart';
import 'playlists_screen.dart';
import 'vod_screen.dart';

class DashboardScreen extends StatefulWidget {
  final Playlist playlist;
  const DashboardScreen({super.key, required this.playlist});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  PlaylistData? _data;
  Favorites? _fav;
  String? _error;
  bool _loading = true;
  DateTime _now = DateTime.now();
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _load();
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      PlaylistData? data;
      Object? xtreamError;
      final creds = Xtream.fromUrl(widget.playlist.url);
      if (creds != null) {
        // Same way as IBO Player / Smarters: use the Xtream API.
        try {
          data = await Xtream.load(creds);
        } catch (e) {
          xtreamError = e;
        }
      }
      if (data == null) {
        try {
          String? text =
              refresh ? null : await Storage.cached(widget.playlist.id);
          text ??= await Storage.download(widget.playlist);
          data = await compute(buildPlaylistData, text);
        } catch (e) {
          throw xtreamError ?? e;
        }
      }
      final result = data!;
      if (result.live.isEmpty &&
          result.movies.isEmpty &&
          result.series.isEmpty) {
        throw AppException('Aucune chaîne trouvée dans cette playlist.');
      }
      final fav = Favorites(
          widget.playlist.id, await Storage.favorites(widget.playlist.id));
      if (!mounted) return;
      setState(() {
        _data = result;
        _fav = fav;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _openPlaylists() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const PlaylistsScreen()));
  }

  void _push(Widget w) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    const days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    const months = [
      'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'
    ];
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _Backdrop(posters: _posters())),
          Positioned.fill(child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                child: Row(
                  children: [
                    const ZtLogo(),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(widget.playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60)),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${_two(_now.hour)}:${_two(_now.minute)}',
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.bold)),
                        Text(
                            '${days[_now.weekday - 1]} ${_now.day} ${months[_now.month - 1]}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white60)),
                      ],
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Actualiser',
                      onPressed: _loading ? null : () => _load(refresh: true),
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: 'Mon compte (MAC)',
                      onPressed: _openPlaylists,
                      icon: const Icon(Icons.account_circle),
                    ),
                  ],
                ),
              ),
              Expanded(child: _body()),
            ],
          ),
        )),
        ],
      ),
    );
  }

  List<String> _posters() {
    final d = _data;
    if (d == null) return const [];
    final seen = <String>{};
    final out = <String>[];
    for (final u in [
      ...d.movies.map((m) => m.logo),
      ...d.series.map((s) => s.logo),
    ]) {
      if (u != null && seen.add(u)) out.add(u);
      if (out.length >= 48) break;
    }
    return out;
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Chargement de la playlist...'),
          ],
        ),
      );
    }
    final data = _data;
    final fav = _fav;
    if (_error != null || data == null || fav == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 56),
              const SizedBox(height: 12),
              Text(_error ?? 'Erreur', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                children: [
                  FilledButton.icon(
                    autofocus: true,
                    onPressed: () => _load(refresh: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Réessayer'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openPlaylists,
                    icon: const Icon(Icons.playlist_play),
                    label: const Text('Changer de playlist'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final tiles = [
      _Tile(
        title: 'LIVE TV',
        subtitle: '${data.live.length} chaînes',
        icon: Icons.live_tv,
        colors: const [Color(0xFF00B4D8), Color(0xFF0077B6)],
        autofocus: true,
        onTap: () => _push(LiveScreen(data: data, fav: fav)),
      ),
      _Tile(
        title: 'FILMS',
        subtitle: '${data.movies.length} films',
        icon: Icons.movie,
        colors: const [Color(0xFFFF6B6B), Color(0xFFC9184A)],
        onTap: () => _push(VodScreen(data: data, fav: fav, series: false)),
      ),
      _Tile(
        title: 'SÉRIES',
        subtitle: '${data.series.length} séries',
        icon: Icons.video_library,
        colors: const [Color(0xFF9D4EDD), Color(0xFF5A189A)],
        onTap: () => _push(VodScreen(data: data, fav: fav, series: true)),
      ),
    ];

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 720;
      if (wide) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 20),
                Expanded(child: tiles[i]),
              ],
            ],
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          for (final t in tiles)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SizedBox(height: 150, child: t),
            ),
        ],
      );
    });
  }
}

class _Tile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;
  final bool autofocus;

  const _Tile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return TvCard(
      autofocus: autofocus,
      radius: 22,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -20,
              bottom: -20,
              child: Icon(icon,
                  size: 160, color: Colors.white.withValues(alpha: 0.15)),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(icon, size: 44, color: Colors.white),
                  const SizedBox(height: 10),
                  Text(title,
                      style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                          color: Colors.white)),
                  Text(subtitle,
                      style: const TextStyle(color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Cinema-style background: a tilted wall of the playlist's own posters,
/// or film and TV icons when the playlist has no posters.
class _Backdrop extends StatelessWidget {
  final List<String> posters;
  const _Backdrop({required this.posters});

  @override
  Widget build(BuildContext context) {
    final wall = posters.length >= 8 ? _posterWall() : _iconWall();
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: kBg),
        ClipRect(
          child: Transform.rotate(
            angle: -0.12,
            child: Transform.scale(scale: 1.35, child: wall),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xCC0B1220), Color(0xB30B1220), Color(0xF20B1220)],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.8, -1),
              radius: 1.4,
              colors: [Color(0x552A6FDB), Color(0x000B1220)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _posterWall() {
    final list = [...posters]..shuffle(math.Random(7));
    return LayoutBuilder(builder: (context, box) {
      final cols = math.max(4, (box.maxWidth / 110).ceil());
      return GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          childAspectRatio: 0.66,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: 120,
        itemBuilder: (_, i) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            list[i % list.length],
            fit: BoxFit.cover,
            cacheWidth: 200,
            errorBuilder: (_, __, ___) => Container(color: kPanel),
          ),
        ),
      );
    });
  }

  Widget _iconWall() {
    const icons = [
      Icons.movie,
      Icons.live_tv,
      Icons.sports_soccer,
      Icons.theaters,
      Icons.local_movies,
      Icons.tv,
      Icons.videocam,
      Icons.music_note,
    ];
    return LayoutBuilder(builder: (context, box) {
      final cols = math.max(5, (box.maxWidth / 90).ceil());
      return GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols),
        itemCount: 200,
        itemBuilder: (_, i) => Icon(
          icons[(i * 7 + i ~/ cols) % icons.length],
          size: 44,
          color: [
            const Color(0x3300B4D8),
            const Color(0x337B2FF7),
            const Color(0x33FF6B6B),
          ][i % 3],
        ),
      );
    });
  }
}
