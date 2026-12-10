import 'package:flutter/material.dart';

import '../device.dart';
import '../downloads.dart';
import '../source.dart';
import '../stalker.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';

class VodScreen extends StatefulWidget {
  /// 'vod' for films, 'series' for séries.
  final String module;
  final String? initialCategory;
  const VodScreen({super.key, required this.module, this.initialCategory});

  @override
  State<VodScreen> createState() => _VodScreenState();
}

class _VodScreenState extends State<VodScreen> {
  final Source _stb = Session.stb!;
  bool _loading = true;
  String? _error;
  List<Genre> _cats = [];
  String? _cat;

  final List<VodItem> _items = [];
  int _page = 0;
  int _total = 0;
  bool _pageLoading = false;
  int _loadId = 0;
  String _search = '';
  final _scroll = ScrollController();

  String get _title => widget.module == 'series' ? 'Séries' : 'Films';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
        _more();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cats = await _stb.vodCategories(widget.module);
      if (!mounted) return;
      setState(() {
        _cats = cats;
        _loading = false;
      });
      if (cats.isNotEmpty) {
        final want = widget.initialCategory;
        _select(cats.any((c) => c.id == want) ? want! : cats.first.id);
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

  void _select(String id, {String search = ''}) {
    _loadId++;
    setState(() {
      _cat = id;
      _search = search;
      _items.clear();
      _page = 0;
      _total = 1;
      _pageLoading = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _more();
  }

  Future<void> _more() async {
    final cat = _cat;
    if (cat == null || _pageLoading || _items.length >= _total) return;
    final id = _loadId;
    setState(() => _pageLoading = true);
    try {
      final p = await _stb.vodPage(widget.module, cat, _page + 1,
          search: _search);
      if (id != _loadId || !mounted) return;
      setState(() {
        _page++;
        _items.addAll(p.items);
        _total = p.items.isEmpty ? _items.length : p.total;
        _pageLoading = false;
      });
    } on StbException catch (e) {
      if (id != _loadId || !mounted) return;
      setState(() {
        _pageLoading = false;
        _total = _items.length;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _open(VodItem item) {
    showDialog(
      context: context,
      builder: (_) => _DetailsDialog(item: item, stb: _stb),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            StbTopBar(title: _title),
            Expanded(
              child: _loading
                  ? const StbLoading(text: 'Chargement...')
                  : _error != null
                      ? StbMessage(
                          icon: Icons.error_outline,
                          text: _error!,
                          action: 'Réessayer',
                          onAction: _load)
                      : _cats.isEmpty
                          ? StbMessage(
                              icon: Icons.movie_filter_outlined,
                              text: 'Aucun contenu dans $_title')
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

  Widget _catList() {
    return StbPanel(
      child: ListView.builder(
        itemCount: _cats.length,
        itemBuilder: (context, i) => StbRow(
          text: _cats[i].title,
          selected: _cats[i].id == _cat,
          autofocus: i == 0,
          onTap: () => _select(_cats[i].id),
        ),
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
      child: TextField(
        style: const TextStyle(color: kText),
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          isDense: true,
          prefixIcon: Icon(Icons.search, color: kMuted),
          hintText: 'Rechercher puis Entrée',
          hintStyle: TextStyle(color: kMuted),
        ),
        onSubmitted: (v) {
          final cat = _cat;
          if (cat != null) _select(cat, search: v.trim());
        },
      ),
    );
  }

  Widget _grid() {
    if (_items.isEmpty && _pageLoading) return const StbLoading();
    if (_items.isEmpty) {
      return const StbMessage(icon: Icons.inbox_outlined, text: 'Aucun titre');
    }
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.all(6),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        childAspectRatio: 0.58,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: _items.length + (_pageLoading ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _items.length) {
          return const Center(
              child: CircularProgressIndicator(color: kAccent));
        }
        final it = _items[i];
        return StbFocus(
          onTap: () => _open(it),
          builder: (context, f) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: f ? kAccent : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        NetImage(
                            url: it.poster,
                            width: 150,
                            height: 220,
                            fit: BoxFit.cover,
                            fallback: Icons.movie_outlined),
                        if (it.rating.isNotEmpty && it.rating != '0')
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text('★ ${it.rating}',
                                  style: const TextStyle(
                                      color: kAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(it.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: f ? kOnAccent : kText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _wide() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 250, child: _catList()),
          const SizedBox(width: 10),
          Expanded(
            child: StbPanel(
              child: Column(
                children: [_searchField(), Expanded(child: _grid())],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _narrow() {
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            itemCount: _cats.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final sel = _cats[i].id == _cat;
              return ChoiceChip(
                label: Text(_cats[i].title),
                selected: sel,
                showCheckmark: false,
                selectedColor: kAccent,
                backgroundColor: kPanelLight,
                side: const BorderSide(color: kLine),
                labelStyle: TextStyle(
                    color: sel ? kOnAccent : kText,
                    fontWeight: FontWeight.w600),
                onSelected: (_) => _select(_cats[i].id),
              );
            },
          ),
        ),
        _searchField(),
        Expanded(child: _grid()),
      ],
    );
  }
}

class _DetailsDialog extends StatefulWidget {
  final VodItem item;
  final Source stb;
  const _DetailsDialog({required this.item, required this.stb});

  @override
  State<_DetailsDialog> createState() => _DetailsDialogState();
}

class _DetailsDialogState extends State<_DetailsDialog> {
  List<Season>? _seasons;
  int _season = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.item.isSeries) _loadSeasons();
  }

  Future<void> _loadSeasons() async {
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
    Navigator.of(context).pushReplacement(MaterialPageRoute(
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
    final size = MediaQuery.of(context).size;
    final wide = size.width > 700;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(it.name,
            style: const TextStyle(
                color: kText, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(spacing: 14, children: [
          if (it.year.isNotEmpty)
            Text(it.year, style: const TextStyle(color: kMuted)),
          if (it.rating.isNotEmpty && it.rating != '0')
            Text('★ ${it.rating}', style: const TextStyle(color: kAccent)),
        ]),
        const SizedBox(height: 12),
        if (it.description.isNotEmpty)
          Text(it.description,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kText, height: 1.35)),
        const SizedBox(height: 16),
        if (!it.isSeries)
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                autofocus: true,
                style: FilledButton.styleFrom(
                    backgroundColor: kAccent,
                    foregroundColor: kOnAccent,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 26, vertical: 14)),
                onPressed: _playMovie,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Regarder',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: kAccent,
                    side: const BorderSide(color: kAccent),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 14)),
                onPressed: () => _download(
                    id: 'vod:${it.id}', title: it.name, cmd: it.cmd),
                icon: Icon(Downloads.instance.has('vod:${it.id}')
                    ? Icons.download_done
                    : Icons.download),
                label: Text(Downloads.instance.has('vod:${it.id}')
                    ? 'Téléchargé'
                    : 'Télécharger'),
              ),
            ],
          )
        else
          _seasonsView(),
      ],
    );

    return Dialog(
      backgroundColor: kPanel,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: kLine)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 820, maxHeight: size.height * 0.9),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: NetImage(
                          url: it.poster,
                          width: 200,
                          height: 290,
                          fit: BoxFit.cover,
                          fallback: Icons.movie_outlined),
                    ),
                    const SizedBox(width: 20),
                    Expanded(child: info),
                  ],
                )
              : info,
        ),
      ),
    );
  }

  Widget _seasonsView() {
    if (_error != null) {
      return Text(_error!, style: const TextStyle(color: Colors.redAccent));
    }
    final seasons = _seasons;
    if (seasons == null) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: CircularProgressIndicator(color: kAccent),
      );
    }
    if (seasons.isEmpty) {
      return const Text('Aucun épisode', style: TextStyle(color: kMuted));
    }
    final s = seasons[_season.clamp(0, seasons.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < seasons.length; i++)
              ChoiceChip(
                label: Text(seasons[i].name),
                selected: i == _season,
                showCheckmark: false,
                selectedColor: kAccent,
                backgroundColor: kPanelLight,
                side: const BorderSide(color: kLine),
                labelStyle: TextStyle(
                    color: i == _season ? kOnAccent : kText,
                    fontWeight: FontWeight.w600),
                onSelected: (_) => setState(() => _season = i),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (s.episodes.isEmpty)
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PlayerScreen(items: [
                PlayItem(
                    title: '${widget.item.name} - ${s.name}',
                    resolve: () => widget.stb.links('vod', s.cmd)),
              ]),
            )),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Regarder'),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < s.episodes.length; i++)
                StbFocus(
                  autofocus: i == 0,
                  onTap: () => _playEpisode(s, i),
                  onLongPress: () => _download(
                      id: 'ep:${widget.item.id}:${s.id}:${s.episodes[i]}',
                      title:
                          '${widget.item.name} - ${s.name} - Épisode ${s.episodes[i]}',
                      cmd: s.cmd,
                      episode: s.episodes[i]),
                  builder: (context, f) => Container(
                    width: 64,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: f ? kAccent : kPanelLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: f ? kAccent : kLine),
                    ),
                    child: Text('É${s.episodes[i]}',
                        style: TextStyle(
                            color: f ? kOnAccent : kText,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  foregroundColor: kAccent,
                  side: const BorderSide(color: kAccent)),
              onPressed: s.episodes.isEmpty ? null : () => _downloadSeason(s),
              icon: const Icon(Icons.download),
              label: const Text('Télécharger la saison'),
            ),
            const Text('Appui long sur un épisode pour le télécharger seul',
                style: TextStyle(color: kMuted, fontSize: 12)),
          ],
        ),
      ],
    );
  }
}
