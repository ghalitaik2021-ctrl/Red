import 'package:flutter/material.dart';

import '../catalog.dart';
import '../device.dart';
import '../downloads.dart';
import '../source.dart';
import '../stalker.dart';
import '../widgets/cards.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';

Future<void> openDetails(BuildContext context, VodItem item) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DetailsScreen(item: item, stb: Session.stb!)));

/// "Films" and "Séries" tabs: one row of posters per category.
class VodTab extends StatefulWidget {
  /// 'vod' for films, 'series' for séries.
  final String module;
  final Widget header;
  const VodTab({super.key, required this.module, required this.header});

  @override
  State<VodTab> createState() => _VodTabState();
}

class _VodTabState extends State<VodTab> {
  List<Genre>? _cats;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await Catalog.categories(widget.module);
      if (mounted) setState(() => _cats = c);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _openCat(Genre g) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CategoryScreen(module: widget.module, category: g)));

  Future<void> _pick() async {
    final g = await showModalBottomSheet<Genre>(
      context: context,
      backgroundColor: kPanel,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
        child: ListView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
          itemCount: _cats!.length,
          itemBuilder: (_, i) => StbRow(
              text: _cats![i].title,
              autofocus: i == 0,
              onTap: () => Navigator.pop(c, _cats![i])),
        ),
      ),
    );
    if (g != null && mounted) _openCat(g);
  }

  @override
  Widget build(BuildContext context) {
    final cats = _cats;
    if (_error != null || cats == null || cats.isEmpty) {
      return Column(children: [
        widget.header,
        Expanded(
          child: _error != null
              ? StbMessage(
                  icon: Icons.wifi_off_rounded,
                  text: _error!,
                  action: 'Réessayer',
                  onAction: _load)
              : cats == null
                  ? const StbLoading(text: 'Chargement…')
                  : StbMessage(
                      icon: Icons.movie_filter_outlined,
                      text: widget.module == 'series'
                          ? 'Cette liste ne contient pas de séries.'
                          : 'Cette liste ne contient pas de films.'),
        ),
      ]);
    }
    final w = isWide(context) ? 150.0 : 122.0;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 10),
      itemCount: cats.length + 2,
      itemBuilder: (_, i) {
        if (i == 0) return widget.header;
        if (i == 1) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
                sidePad(context), 0, sidePad(context), 22),
            child: StbFocus(
              onTap: _pick,
              borderRadius: BorderRadius.circular(16),
              builder: (_, f) => Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: kPanel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: f ? kAccent : Colors.transparent, width: 2),
                ),
                child: Row(children: [
                  const Icon(Icons.grid_view_rounded, color: kAccent, size: 20),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Toutes les catégories',
                        style: TextStyle(
                            color: kText,
                            fontSize: 15,
                            fontWeight: FontWeight.w700)),
                  ),
                  Text('${cats.length}', style: const TextStyle(color: kMuted)),
                  const Icon(Icons.chevron_right_rounded, color: kMuted),
                ]),
              ),
            ),
          );
        }
        final g = cats[i - 2];
        return Shelf<VodItem>(
          key: ValueKey(g.id),
          title: g.title,
          height: w * 1.5 + 34,
          load: () => Catalog.firstPage(widget.module, g.id),
          onSeeAll: () => _openCat(g),
          item: (c, l, i) => PosterCard(
              item: l[i], width: w, onTap: () => openDetails(context, l[i])),
        );
      },
    );
  }
}

/// Every title of one category.
class CategoryScreen extends StatefulWidget {
  final String module;
  final Genre category;
  const CategoryScreen(
      {super.key, required this.module, required this.category});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  final _scroll = ScrollController();
  final List<VodItem> _items = [];
  int _page = 0;
  int _total = 1;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 700) _more();
    });
    _more();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _more() async {
    if (_busy || _items.length >= _total) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await Session.stb!
          .vodPage(widget.module, widget.category.id, _page + 1);
      if (!mounted) return;
      setState(() {
        _page++;
        _items.addAll(p.items);
        _total = p.items.isEmpty ? _items.length : p.total;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = sidePad(context);
    return Scaffold(
      body: StbBackground(
        child: Column(children: [
          StbTopBar(title: widget.category.title, actions: [
            if (_items.isNotEmpty)
              Text('$_total titres', style: const TextStyle(color: kMuted)),
          ]),
          Expanded(
            child: _items.isEmpty
                ? _busy
                    ? const StbLoading()
                    : _error != null
                        ? StbMessage(
                            icon: Icons.wifi_off_rounded,
                            text: _error!,
                            action: 'Réessayer',
                            onAction: _more)
                        : const StbMessage(
                            icon: Icons.inbox_outlined,
                            text: 'Aucun titre dans cette catégorie.')
                : LayoutBuilder(builder: (context, c) {
                    final inner = c.maxWidth - pad * 2;
                    final n = (inner / (isWide(context) ? 165 : 125))
                        .floor()
                        .clamp(2, 12);
                    final w = (inner - 12 * (n - 1)) / n;
                    return GridView.builder(
                      controller: _scroll,
                      padding: EdgeInsets.fromLTRB(pad, 6, pad, 24),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: n,
                          mainAxisExtent: w * 1.5 + 36,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 12),
                      itemCount: _items.length,
                      itemBuilder: (_, i) => PosterCard(
                          item: _items[i],
                          width: w,
                          onTap: () => openDetails(context, _items[i])),
                    );
                  }),
          ),
        ]),
      ),
    );
  }
}

/// Full page of a film or a series.
class DetailsScreen extends StatefulWidget {
  final VodItem item;
  final Source stb;
  const DetailsScreen({super.key, required this.item, required this.stb});

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  List<Season>? _seasons;
  int _season = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.item.isSeries) _loadSeasons();
  }

  Future<void> _loadSeasons() async {
    if (_error != null) setState(() => _error = null);
    try {
      final s = await widget.stb.seasons(widget.item);
      if (mounted) setState(() => _seasons = s);
    } on StbException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _download(
      {required String id,
      required String title,
      required String cmd,
      int? episode,
      bool quiet = false}) async {
    final added = await Downloads.instance.add(
        id: id,
        title: title,
        poster: widget.item.poster,
        cmd: cmd,
        episode: episode);
    if (!mounted) return;
    setState(() {});
    if (quiet) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(added
            ? 'Téléchargement lancé : $title\nRetrouvez-le dans « Téléchargements ».'
            : 'Déjà dans vos téléchargements.'),
      ));
  }

  Future<void> _downloadSeason(Season s) async {
    final it = widget.item;
    var n = 0;
    for (final ep in s.episodes) {
      final id = 'ep:${it.id}:${s.id}:$ep';
      if (Downloads.instance.has(id)) continue;
      await _download(
          id: id,
          title: '${it.name} - ${s.name} - Épisode $ep',
          cmd: s.cmd,
          episode: ep,
          quiet: true);
      n++;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(n == 0
              ? 'Cette saison est déjà dans vos téléchargements.'
              : '$n épisode(s) ajoutés aux téléchargements.')));
  }

  void _playMovie() {
    final it = widget.item;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(items: [
        PlayItem(
          title: it.name,
          resolve: () => widget.stb.links('vod', it.cmd),
        ),
      ]),
    ));
  }

  void _playEpisode(Season s, int index) {
    final it = widget.item;
    final items = [
      for (final ep in s.episodes)
        PlayItem(
          title: '${it.name} - ${s.name} - Épisode $ep',
          resolve: () => widget.stb.links('vod', s.cmd, episode: ep),
        ),
    ];
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PlayerScreen(items: items, index: index)));
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final wide = isWide(context);
    final size = MediaQuery.sizeOf(context);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(it.name,
            style: TextStyle(
                color: kText,
                height: 1.1,
                fontSize: wide ? 34 : 27,
                letterSpacing: -0.8,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Row(children: [
          if (hasRating(it)) ...[RatingPill(it.rating), const SizedBox(width: 10)],
          Text(
              [if (it.year.isNotEmpty) it.year, it.isSeries ? 'Série' : 'Film']
                  .join('  ·  '),
              style: const TextStyle(color: kMuted)),
        ]),
        if (it.description.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(it.description,
              style: const TextStyle(
                  color: Color(0xFFD5D8E0), fontSize: 14.5, height: 1.5)),
        ],
        const SizedBox(height: 22),
        if (it.isSeries) _seasonsView() else _movieButtons(),
      ],
    );
    final pw = wide ? (size.height * 0.5).clamp(190.0, 300.0) : size.width;
    return Scaffold(
      backgroundColor: kBgTop,
      body: Stack(children: [
        if (wide)
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(100, 32, 40, 32),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: PosterImage(item: it, width: pw, height: pw * 1.5),
                  ),
                  const SizedBox(width: 36),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: info),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ListView(
            padding: EdgeInsets.zero,
            children: [
              Stack(children: [
                PosterImage(item: it, width: pw, height: pw * 1.15),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.45, 1],
                          colors: [kBgTop.withOpacity(0), kBgTop]),
                    ),
                  ),
                ),
              ]),
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
                  child: info),
            ],
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: RoundButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Retour',
                onTap: () => Navigator.maybePop(context)),
          ),
        ),
      ]),
    );
  }

  Widget _action(IconData icon, String text, VoidCallback onTap,
          {bool main = false}) =>
      StbFocus(
        autofocus: main && isWide(context),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        builder: (_, f) => Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            color: main ? kAccent : kPanelLight,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: f ? kText : Colors.transparent, width: 2),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: main ? kOnAccent : kText),
            const SizedBox(width: 8),
            Text(text,
                style: TextStyle(
                    color: main ? kOnAccent : kText,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800)),
          ]),
        ),
      );

  Widget _movieButtons() {
    final it = widget.item;
    final has = Downloads.instance.has('vod:${it.id}');
    return Wrap(spacing: 12, runSpacing: 12, children: [
      _action(Icons.play_arrow_rounded, 'Regarder', _playMovie, main: true),
      _action(
          has ? Icons.download_done_rounded : Icons.download_rounded,
          has ? 'Téléchargé' : 'Télécharger',
          () => _download(id: 'vod:${it.id}', title: it.name, cmd: it.cmd)),
    ]);
  }

  Widget _seasonsView() {
    if (_error != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        const SizedBox(height: 12),
        _action(Icons.refresh_rounded, 'Réessayer', _loadSeasons),
      ]);
    }
    final seasons = _seasons;
    if (seasons == null) {
      return const Padding(
          padding: EdgeInsets.all(12),
          child: CircularProgressIndicator(color: kAccent));
    }
    if (seasons.isEmpty) {
      return const Text('Aucun épisode disponible.',
          style: TextStyle(color: kMuted));
    }
    final s = seasons[_season.clamp(0, seasons.length - 1)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 12, runSpacing: 12, children: [
        _action(Icons.play_arrow_rounded, 'Regarder',
            () => _playEpisode(s, 0),
            main: true),
        _action(Icons.download_rounded, 'La saison', () => _downloadSeason(s)),
      ]),
      const SizedBox(height: 22),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < seasons.length; i++)
          Pill(
              text: seasons[i].name,
              selected: i == _season,
              onTap: () => setState(() => _season = i)),
      ]),
      const SizedBox(height: 14),
      for (var i = 0; i < s.episodes.length; i++) _episode(s, i),
    ]);
  }

  Widget _episode(Season s, int i) {
    final ep = s.episodes[i];
    final id = 'ep:${widget.item.id}:${s.id}:$ep';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(
          child: StbFocus(
            onTap: () => _playEpisode(s, i),
            borderRadius: BorderRadius.circular(16),
            builder: (_, f) => Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: f ? kPanelLight : kPanel,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: f ? kAccent : Colors.transparent, width: 2),
              ),
              child: Row(children: [
                const Icon(Icons.play_circle_fill_rounded, color: kAccent),
                const SizedBox(width: 12),
                Text('Épisode $ep',
                    style: const TextStyle(
                        color: kText,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        RoundButton(
          icon: Downloads.instance.has(id)
              ? Icons.download_done_rounded
              : Icons.download_rounded,
          tooltip: 'Télécharger',
          onTap: () => _download(
              id: id,
              title: '${widget.item.name} - ${s.name} - Épisode $ep',
              cmd: s.cmd,
              episode: ep),
        ),
      ]),
    );
  }
}
