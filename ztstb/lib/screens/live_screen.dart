import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../device.dart';
import '../video_quality.dart';
import '../source.dart';
import '../stalker.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';
import 'replay_screen.dart';

const _allId = '__all__';
const _favId = '__fav__';

class LiveScreen extends StatefulWidget {
  final String initialGenre;
  final String? initialTitle;
  const LiveScreen({super.key, this.initialGenre = _allId, this.initialTitle});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  final Source _stb = Session.stb!;
  late final String _portal = Session.portal!.url;

  late final Player _pv = Player();
  late final VideoController _pvc =
      VideoController(_pv, configuration: VideoQuality.controllerConfig);

  bool _loading = true;
  String? _error;
  List<Genre> _genres = [];
  List<StbChannel>? _all; // null when the portal has no "all channels" call
  final Map<String, List<StbChannel>> _byGenre = {};
  Set<String> _favs = {};

  late String _genre = widget.initialGenre;
  bool _genreLoading = false;
  String _query = '';
  bool _byName = false;
  StbChannel? _previewing;
  int _previewId = 0;
  List<EpgEntry> _epg = const [];

  int _sel = 0;
  int _perPage = 10;

  @override
  void initState() {
    super.initState();
    VideoQuality.apply(_pv);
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
      await _selectGenre(_genre);
      final last = await Device.lastChannel(_portal);
      final list = _channels;
      final i = list.indexWhere((c) => c.id == last);
      if (i >= 0 && mounted) {
        setState(() => _sel = i);
        if (_wideNow) _preview(list[i]);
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
      _sel = 0;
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
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      base = base.where((c) => c.name.toLowerCase().contains(q)).toList();
    }
    if (_byName) {
      base = [...base]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return base;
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
      await _pv.open(Media(url, httpHeaders: Session.streamHeaders));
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
    if (p != null && _wideNow) _preview(p);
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

  bool get _wideNow => MediaQuery.of(context).size.width > 800;

  String get _genreTitle {
    if (_genre == _allId) return 'TOUTES';
    if (_genre == _favId) return 'FAVORIS';
    for (final g in _genres) {
      if (g.id == _genre) return g.title.toUpperCase();
    }
    return widget.initialTitle ?? _genre;
  }

  void _moveSel(int d) {
    final n = _channels.length;
    if (n == 0) return;
    setState(() => _sel = (_sel + d).clamp(0, n - 1));
  }

  void _openSel() {
    final list = _channels;
    if (list.isEmpty) return;
    final i = _sel.clamp(0, list.length - 1);
    if (_wideNow && _previewing?.id != list[i].id) {
      _preview(list[i]);
    } else {
      _fullscreen(list, i);
    }
  }

  Future<void> _pickGenre() async {
    final items = <(String, String)>[
      (_allId, 'TOUTES'),
      (_favId, 'FAVORIS'),
      for (final g in _genres) (g.id, g.title.toUpperCase()),
    ];
    final id = await showDialog<String>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: kPanel,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: kLine)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360, maxHeight: 480),
          child: ListView.builder(
            padding: const EdgeInsets.all(8),
            shrinkWrap: true,
            itemCount: items.length,
            itemBuilder: (_, i) => StbRow(
              text: items[i].$2,
              selected: items[i].$1 == _genre,
              autofocus: items[i].$1 == _genre,
              onTap: () => Navigator.pop(c, items[i].$1),
            ),
          ),
        ),
      ),
    );
    if (id != null) _selectGenre(id);
  }

  Future<void> _find() async {
    final ctrl = TextEditingController(text: _query);
    final q = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Chercher une chaîne'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: kText),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, ''),
              child: const Text('Effacer')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kAccent, foregroundColor: kOnAccent),
              onPressed: () => Navigator.pop(c, ctrl.text),
              child: const Text('Chercher')),
        ],
      ),
    );
    if (q != null) {
      setState(() {
        _query = q.trim();
        _sel = 0;
      });
    }
  }

  Future<void> _replay(StbChannel c) async {
    _previewId++;
    await _pv.stop();
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ReplayScreen(channel: c)));
    if (mounted && _previewing != null && _wideNow) _preview(_previewing!);
  }

  void _replaySel() {
    final list = _channels;
    if (list.isEmpty) return;
    final c = list[_sel.clamp(0, list.length - 1)];
    if (c.hasArchive) {
      _replay(c);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Pas de Replay pour cette chaîne.')));
    }
  }

  void _sort() => setState(() {
        _byName = !_byName;
        _sel = 0;
      });

  void _favSel() {
    final list = _channels;
    if (list.isEmpty) return;
    _toggleFav(list[_sel.clamp(0, list.length - 1)]);
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp) {
      _moveSel(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _moveSel(1);
    } else if (k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.pageUp ||
        k == LogicalKeyboardKey.channelUp) {
      _moveSel(-_perPage);
    } else if (k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.pageDown ||
        k == LogicalKeyboardKey.channelDown) {
      _moveSel(_perPage);
    } else if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter) {
      _openSel();
    } else if (k == LogicalKeyboardKey.colorF0Red) {
      _openSel();
    } else if (k == LogicalKeyboardKey.colorF1Green) {
      _sort();
    } else if (k == LogicalKeyboardKey.colorF2Yellow) {
      _favSel();
    } else if (k == LogicalKeyboardKey.colorF3Blue) {
      _find();
    } else if (k == LogicalKeyboardKey.mediaRewind ||
        k == LogicalKeyboardKey.info) {
      _replaySel();
    } else if (k == LogicalKeyboardKey.contextMenu) {
      _pickGenre();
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
          child: _loading
              ? const StbLoading(text: 'Chargement des chaînes...')
              : _error != null
                  ? StbMessage(
                      icon: Icons.error_outline,
                      text: _error!,
                      action: 'Réessayer',
                      onAction: _load)
                  : _body(),
        ),
      ),
    );
  }

  Widget _body() {
    final wide = _wideNow;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sideLabel('RETOUR', Icons.chevron_left, () => Navigator.maybePop(context)),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                const SizedBox(height: 6),
                Expanded(
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 5, child: _list()),
                            const SizedBox(width: 14),
                            Expanded(flex: 5, child: _previewPanel()),
                          ],
                        )
                      : _list(),
                ),
                const SizedBox(height: 6),
                _footer(),
              ],
            ),
          ),
        ),
        _sideLabel('CATÉGORIES', Icons.chevron_right, _pickGenre),
      ],
    );
  }

  Widget _sideLabel(String text, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        color: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: kAccent, size: 22),
            const SizedBox(height: 6),
            for (final ch in text.split(''))
              Text(ch,
                  style: const TextStyle(
                      color: kMuted,
                      fontSize: 12,
                      height: 1.15,
                      fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Icon(icon, color: kAccent, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final crumbs = [
      'TV',
      _genreTitle,
      _byName ? 'PAR NOM' : 'PAR NUMÉRO',
      if (_query.isNotEmpty) '« ${_query.toUpperCase()} »',
    ];
    return Row(
      children: [
        Expanded(
          child: Text('${crumbs.join(' / ')} /',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: kText,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5)),
        ),
        const StbClock(showDate: false),
      ],
    );
  }

  Widget _list() {
    if (_genreLoading) return const StbLoading();
    final list = _channels;
    if (list.isEmpty) {
      return Center(
        child: Text(
            _genre == _favId
                ? 'Aucun favori.\nAppui long ou touche jaune pour ajouter.'
                : 'Aucune chaîne',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kMuted)),
      );
    }
    return LayoutBuilder(builder: (context, c) {
      const rowH = 36.0;
      const gap = 3.0;
      final per = ((c.maxHeight + gap) / (rowH + gap)).floor().clamp(3, 40);
      if (per != _perPage) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _perPage != per) setState(() => _perPage = per);
        });
      }
      final sel = list.isEmpty ? 0 : _sel.clamp(0, list.length - 1);
      final page = sel ~/ per;
      final start = page * per;
      return Column(
        children: [
          for (var r = 0; r < per; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: SizedBox(
                height: rowH,
                child: start + r < list.length
                    ? _row(list, start + r, start + r == sel)
                    : Container(
                        decoration: BoxDecoration(
                          color: kPanelLight.withOpacity(0.35),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
              ),
            ),
        ],
      );
    });
  }

  Widget _row(List<StbChannel> list, int i, bool selected) {
    final c = list[i];
    final playing = _previewing?.id == c.id;
    return GestureDetector(
      onTap: () {
        if (_sel == i) {
          _openSel();
        } else {
          setState(() => _sel = i);
          if (_wideNow) _preview(c);
        }
      },
      onLongPress: () => _toggleFav(c),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? kAccent : kPanelLight.withOpacity(0.85),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? const Color(0x33000000) : kPanel,
                borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(3)),
              ),
              child: Text(c.number > 0 ? '${c.number}' : '${i + 1}',
                  style: TextStyle(
                      color: selected ? kOnAccent : kMuted,
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
            ),
            if (playing)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(Icons.play_arrow,
                    size: 18, color: selected ? kOnAccent : kAccent),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: selected ? kOnAccent : kText,
                      fontSize: 14.5,
                      fontWeight:
                          selected ? FontWeight.w800 : FontWeight.w500)),
            ),
            if (_favs.contains(c.id))
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(Icons.star,
                    size: 16, color: selected ? kOnAccent : kAccent),
              ),
            if (c.hasArchive)
              GestureDetector(
                onTap: () => _replay(c),
                child: Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    border: Border.all(
                        color: selected ? kOnAccent : kAccent, width: 1.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.history,
                          size: 14, color: selected ? kOnAccent : kAccent),
                      const SizedBox(width: 3),
                      Text('Replay',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: selected ? kOnAccent : kAccent)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _previewPanel() {
    final c = _previewing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: kAccent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              child: c == null
                  ? const Center(
                      child: Text('Choisissez une chaîne',
                          style: TextStyle(color: kMuted)))
                  : GestureDetector(
                      onTap: _openSel,
                      child: Video(controller: _pvc, controls: NoVideoControls),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (c != null)
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: kPanel.withOpacity(0.85),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: kLine),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: NetImage(url: c.logo, width: 52, height: 36),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: kText,
                                fontSize: 16,
                                fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  if (c.hasArchive) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: kAccent,
                            side: const BorderSide(color: kAccent)),
                        onPressed: () => _replay(c),
                        icon: const Icon(Icons.history, size: 18),
                        label: Text('Replay (${c.archiveDays} jours)'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(
                    child: _epg.isEmpty
                        ? const Text('Pas de programme disponible',
                            style: TextStyle(color: kMuted))
                        : ListView(
                            children: [
                              for (var i = 0; i < _epg.length; i++)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  child: Text(
                                    '${hhmm(_epg[i].start)}  ${_epg[i].title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: i == 0 ? kAccent : kMuted,
                                        fontWeight: i == 0
                                            ? FontWeight.w700
                                            : FontWeight.w400),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _footer() {
    final n = _channels.length;
    final pages = n == 0 ? 1 : ((n - 1) ~/ _perPage) + 1;
    final page = n == 0 ? 1 : (_sel.clamp(0, n - 1) ~/ _perPage) + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text('Page $page sur $pages.  $n chaînes',
                style: const TextStyle(color: kMuted, fontSize: 12)),
            const Spacer(),
            GestureDetector(
              onTap: () => _moveSel(-_perPage),
              child: const Icon(Icons.keyboard_arrow_up, color: kAccent),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => _moveSel(_perPage),
              child: const Icon(Icons.keyboard_arrow_down, color: kAccent),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            _key(const Color(0xFFE53935), 'Voir', _openSel),
            _key(const Color(0xFF43A047), _byName ? 'N° ordre' : 'Trier', _sort),
            _key(const Color(0xFFFDD835), 'Favoris', _favSel),
            _key(const Color(0xFF1E88E5), 'Chercher', _find),
          ],
        ),
      ],
    );
  }

  Widget _key(Color color, String label, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 30,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: kPanelLight,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: kLine),
          ),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
