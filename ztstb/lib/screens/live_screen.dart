import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../device.dart';
import '../stalker.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';

const _allId = '__all__';
const _favId = '__fav__';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  final Stalker _stb = Session.stb!;
  late final String _portal = Session.portal!.url;

  late final Player _pv = Player();
  late final VideoController _pvc = VideoController(_pv);

  bool _loading = true;
  String? _error;
  List<Genre> _genres = [];
  List<StbChannel>? _all; // null when the portal has no "all channels" call
  final Map<String, List<StbChannel>> _byGenre = {};
  Set<String> _favs = {};

  String _genre = _allId;
  bool _genreLoading = false;
  String _query = '';
  StbChannel? _previewing;
  int _previewId = 0;
  List<EpgEntry> _epg = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pv.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _favs = await Device.favorites(_portal);
      final genres = await _stb.liveGenres();
      final all = await _stb.allChannels();
      if (all != null) {
        all.sort((a, b) => a.number.compareTo(b.number));
        for (final c in all) {
          (_byGenre[c.genreId] ??= []).add(c);
        }
      }
      if (!mounted) return;
      setState(() {
        _genres = genres;
        _all = all;
        _loading = false;
      });
      if (all == null) await _selectGenre(_allId);
      final last = await Device.lastChannel(_portal);
      final list = _channels;
      final i = list.indexWhere((c) => c.id == last);
      if (i >= 0 && mounted && MediaQuery.of(context).size.width > 800) {
        _preview(list[i]);
      }
    } on StbException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _selectGenre(String id) async {
    setState(() {
      _genre = id;
      _query = '';
    });
    if (id == _favId || _all != null) return;
    final key = id == _allId ? '*' : id;
    if (_byGenre.containsKey(key)) return;
    setState(() => _genreLoading = true);
    try {
      final list = await _stb.channelsOfGenre(key);
      _byGenre[key] = list;
    } on StbException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
    if (mounted) setState(() => _genreLoading = false);
  }

  List<StbChannel> get _channels {
    List<StbChannel> base;
    if (_genre == _favId) {
      final pool = _all ?? _byGenre.values.expand((e) => e).toList();
      final seen = <String>{};
      base = [
        for (final c in pool)
          if (_favs.contains(c.id) && seen.add(c.id)) c
      ];
    } else if (_all != null) {
      base = _genre == _allId ? _all! : (_byGenre[_genre] ?? const []);
    } else {
      base = _byGenre[_genre == _allId ? '*' : _genre] ?? const [];
    }
    if (_query.isEmpty) return base;
    final q = _query.toLowerCase();
    return base.where((c) => c.name.toLowerCase().contains(q)).toList();
  }

  int _count(String id) {
    if (id == _favId) return _favs.length;
    if (_all == null) return _byGenre[id == _allId ? '*' : id]?.length ?? -1;
    if (id == _allId) return _all!.length;
    return _byGenre[id]?.length ?? 0;
  }

  Future<void> _preview(StbChannel c) async {
    final id = ++_previewId;
    setState(() {
      _previewing = c;
      _epg = const [];
    });
    Device.setLastChannel(_portal, c.id);
    try {
      final url = await _stb.link('itv', c.cmd);
      if (id != _previewId || !mounted) return;
      await _pv.open(Media(url, httpHeaders: Stalker.streamHeaders));
    } catch (_) {}
    final epg = await _stb.shortEpg(c.id);
    if (id == _previewId && mounted) setState(() => _epg = epg);
  }

  Future<void> _fullscreen(List<StbChannel> list, int index) async {
    _previewId++;
    await _pv.stop();
    Device.setLastChannel(_portal, list[index].id);
    if (!mounted) return;
    await playLive(context, list, index);
    if (!mounted) return;
    final p = _previewing;
    if (p != null && MediaQuery.of(context).size.width > 800) _preview(p);
  }

  Future<void> _toggleFav(StbChannel c) async {
    setState(() {
      if (!_favs.remove(c.id)) _favs.add(c.id);
    });
    await Device.setFavorites(_portal, _favs);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(_favs.contains(c.id)
              ? '${c.name} ajoutée aux favoris'
              : '${c.name} retirée des favoris')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            const StbTopBar(title: 'TV en direct'),
            Expanded(
              child: _loading
                  ? const StbLoading(text: 'Chargement des chaînes...')
                  : _error != null
                      ? StbMessage(
                          icon: Icons.error_outline,
                          text: _error!,
                          action: 'Réessayer',
                          onAction: _load)
                      : LayoutBuilder(
                          builder: (context, c) => c.maxWidth > 800
                              ? _wide()
                              : _narrow()),
            ),
          ],
        ),
      ),
    );
  }

  List<(String, String)> get _groups => [
        (_allId, 'Toutes les chaînes'),
        (_favId, '★  Favoris'),
        for (final g in _genres) (g.id, g.title),
      ];

  Widget _genreList() {
    final groups = _groups;
    return StbPanel(
      child: ListView.builder(
        itemCount: groups.length,
        itemBuilder: (context, i) {
          final (id, title) = groups[i];
          final n = _count(id);
          return StbRow(
            text: title,
            selected: id == _genre,
            autofocus: i == 0,
            trailing: n >= 0
                ? Text('$n',
                    style: const TextStyle(color: kMuted, fontSize: 12))
                : null,
            onTap: () => _selectGenre(id),
          );
        },
      ),
    );
  }

  Widget _search() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: TextField(
        key: ValueKey(_genre),
        style: const TextStyle(color: kText),
        decoration: const InputDecoration(
          isDense: true,
          prefixIcon: Icon(Icons.search, color: kMuted),
          hintText: 'Rechercher une chaîne',
          hintStyle: TextStyle(color: kMuted),
        ),
        onChanged: (v) => setState(() => _query = v.trim()),
      ),
    );
  }

  Widget _channelList({required bool wide}) {
    final list = _channels;
    Widget body;
    if (_genreLoading) {
      body = const StbLoading();
    } else if (list.isEmpty) {
      body = StbMessage(
          icon: _genre == _favId ? Icons.star_border : Icons.tv_off,
          text: _genre == _favId
              ? 'Aucun favori.\nAppui long sur une chaîne pour l\'ajouter.'
              : 'Aucune chaîne');
    } else {
      body = ListView.builder(
        itemCount: list.length,
        itemBuilder: (context, i) {
          final c = list[i];
          final playing = _previewing?.id == c.id;
          return StbRow(
            leading: c.number > 0 ? '${c.number}' : '${i + 1}',
            leadingWidget: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: NetImage(url: c.logo, width: 40, height: 28),
            ),
            text: c.name,
            selected: playing,
            trailing: _favs.contains(c.id)
                ? const Icon(Icons.star, color: kAccent, size: 18)
                : null,
            onTap: () {
              if (wide && !playing) {
                _preview(c);
              } else {
                _fullscreen(list, i);
              }
            },
            onLongPress: () => _toggleFav(c),
          );
        },
      );
    }
    return StbPanel(
      child: Column(children: [_search(), Expanded(child: body)]),
    );
  }

  Widget _wide() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 240, child: _genreList()),
          const SizedBox(width: 10),
          Expanded(flex: 5, child: _channelList(wide: true)),
          const SizedBox(width: 10),
          Expanded(flex: 6, child: _previewPanel()),
        ],
      ),
    );
  }

  Widget _previewPanel() {
    final c = _previewing;
    final list = _channels;
    return StbPanel(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                color: Colors.black,
                child: c == null
                    ? const Center(
                        child: Text('Choisissez une chaîne',
                            style: TextStyle(color: kMuted)))
                    : GestureDetector(
                        onTap: () {
                          final i = list.indexWhere((e) => e.id == c.id);
                          if (i >= 0) _fullscreen(list, i);
                        },
                        child: Video(
                            controller: _pvc, controls: NoVideoControls),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (c != null) ...[
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: NetImage(url: c.logo, width: 56, height: 40),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: kText,
                          fontSize: 18,
                          fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text('Programme',
                style: TextStyle(
                    color: kAccent, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Expanded(
              child: _epg.isEmpty
                  ? const Text('Pas de programme disponible',
                      style: TextStyle(color: kMuted))
                  : ListView(
                      children: [
                        for (var i = 0; i < _epg.length; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 100,
                                  child: Text(
                                      '${hhmm(_epg[i].start)}-${hhmm(_epg[i].end)}',
                                      style: TextStyle(
                                          color: i == 0 ? kAccent : kMuted,
                                          fontSize: 13)),
                                ),
                                Expanded(
                                  child: Text(_epg[i].title,
                                      style: TextStyle(
                                          color: i == 0 ? kText : kMuted,
                                          fontWeight: i == 0
                                              ? FontWeight.w700
                                              : FontWeight.w400)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            const Text('OK : plein écran   •   Appui long : favori',
                style: TextStyle(color: kMuted, fontSize: 12)),
          ] else
            const Spacer(),
        ],
      ),
    );
  }

  Widget _narrow() {
    final groups = _groups;
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            itemCount: groups.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final (id, title) = groups[i];
              final sel = id == _genre;
              return ChoiceChip(
                label: Text(title),
                selected: sel,
                showCheckmark: false,
                selectedColor: kAccent,
                backgroundColor: kPanelLight,
                side: const BorderSide(color: kLine),
                labelStyle: TextStyle(
                    color: sel ? kOnAccent : kText,
                    fontWeight: FontWeight.w600),
                onSelected: (_) => _selectGenre(id),
              );
            },
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: _channelList(wide: false),
          ),
        ),
      ],
    );
  }
}
