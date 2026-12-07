import 'package:flutter/material.dart';

import '../models.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

class _Item {
  final String key;
  final String title;
  final String? logo;
  final String group;
  final Channel? movie;
  final SeriesShow? show;

  _Item({
    required this.key,
    required this.title,
    required this.group,
    this.logo,
    this.movie,
    this.show,
  });
}

class VodScreen extends StatefulWidget {
  final PlaylistData data;
  final Favorites fav;
  final bool series;

  const VodScreen(
      {super.key, required this.data, required this.fav, required this.series});

  @override
  State<VodScreen> createState() => _VodScreenState();
}

class _VodScreenState extends State<VodScreen> {
  late final List<_Item> _items;
  late final List<String> _groupNames;
  final Map<String, int> _counts = {};
  String _group = kAll;
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (widget.series) {
      _items = [
        for (final s in widget.data.series)
          _Item(
              key: 'series:${s.name}',
              title: s.name,
              group: s.group,
              logo: s.logo,
              show: s),
      ];
      _groupNames = widget.data.seriesGroups;
    } else {
      _items = [
        for (final m in widget.data.movies)
          _Item(
              key: m.url,
              title: m.name,
              group: m.group,
              logo: m.logo,
              movie: m),
      ];
      _groupNames = widget.data.movieGroups;
    }
    for (final it in _items) {
      _counts[it.group] = (_counts[it.group] ?? 0) + 1;
    }
  }

  List<String> get _groups => [kAll, kFav, ..._groupNames];

  int _count(String g) {
    if (g == kAll) return _items.length;
    if (g == kFav) return _items.where((i) => widget.fav.has(i.key)).length;
    return _counts[g] ?? 0;
  }

  List<_Item> get _list {
    Iterable<_Item> base = _items;
    if (_group == kFav) {
      base = base.where((i) => widget.fav.has(i.key));
    } else if (_group != kAll) {
      base = base.where((i) => i.group == _group);
    }
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) base = base.where((i) => i.title.toLowerCase().contains(q));
    return base.toList();
  }

  void _open(_Item it) {
    final Widget page;
    final movie = it.movie;
    final show = it.show;
    if (movie != null) {
      page = PlayerScreen(channels: [movie], index: 0);
    } else if (show != null) {
      page = EpisodesScreen(show: show);
    } else {
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _toggleFav(_Item it) {
    widget.fav.toggle(it.key);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(widget.fav.has(it.key)
          ? 'Ajouté aux favoris'
          : 'Retiré des favoris'),
      duration: const Duration(seconds: 1),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.series ? 'SÉRIES' : 'FILMS';
    return ListenableBuilder(
      listenable: widget.fav,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 720;
        final grid = _grid(wide);
        if (wide) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: Row(
              children: [
                Container(
                  width: 260,
                  color: kPanel,
                  child: GroupList(
                    groups: _groups,
                    selected: _group,
                    count: _count,
                    autofocusFirst: true,
                    onSelect: (g) => setState(() => _group = g),
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: SearchBox(
                          hint: 'Rechercher',
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      Expanded(child: grid),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => pickGroup(
                          context,
                          groups: _groups,
                          selected: _group,
                          count: _count,
                          onSelect: (g) => setState(() => _group = g),
                        ),
                        icon: const Icon(Icons.category),
                        label: Text(_group,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: SearchBox(
                  hint: widget.series
                      ? 'Rechercher une série'
                      : 'Rechercher un film',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(child: grid),
            ],
          ),
        );
      }),
    );
  }

  Widget _grid(bool wide) {
    final list = _list;
    if (list.isEmpty) {
      return Center(
        child: Text(_group == kFav
            ? 'Appui long sur une affiche pour l\'ajouter aux favoris'
            : 'Aucun contenu', textAlign: TextAlign.center),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: wide ? 170 : 130,
        childAspectRatio: 0.62,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final it = list[i];
        final fav = widget.fav.has(it.key);
        return TvCard(
          onTap: () => _open(it),
          onLongPress: () => _toggleFav(it),
          child: Container(
            color: kPanel,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetLogo(
                  url: it.logo,
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                  fallbackIcon: widget.series ? Icons.video_library : Icons.movie,
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 20, 6, 6),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black87],
                      ),
                    ),
                    child: Text(it.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ),
                if (fav)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(Icons.star, color: Colors.amber, size: 20),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class EpisodesScreen extends StatefulWidget {
  final SeriesShow show;
  const EpisodesScreen({super.key, required this.show});

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  bool _loading = false;
  String? _error;

  SeriesShow get show => widget.show;

  @override
  void initState() {
    super.initState();
    if (show.episodes.isEmpty && show.loader != null) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final eps = await show.loader!();
      show.episodes
        ..clear()
        ..addAll(eps);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(show.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  color: kPanel,
                  child: NetLogo(
                    url: show.logo,
                    width: 120,
                    height: 180,
                    fit: BoxFit.cover,
                    fallbackIcon: Icons.video_library,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(show.name,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(show.group,
                        style: const TextStyle(color: Colors.white60)),
                    const SizedBox(height: 8),
                    if (!_loading) Text('${show.episodes.length} épisodes'),
                    const SizedBox(height: 16),
                    if (show.episodes.isNotEmpty)
                      FilledButton.icon(
                        autofocus: true,
                        onPressed: () => _play(context, 0),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Regarder'),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Column(
              children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Réessayer'),
                ),
              ],
            ),
          for (var i = 0; i < show.episodes.length; i++)
            Card(
              color: kPanel,
              child: ListTile(
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(show.episodes[i].episode ?? show.episodes[i].name,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: show.episodes[i].episode != null &&
                        show.episodes[i].name != show.name
                    ? Text(show.episodes[i].name,
                        maxLines: 1, overflow: TextOverflow.ellipsis)
                    : null,
                trailing: const Icon(Icons.play_circle_outline),
                onTap: () => _play(context, i),
              ),
            ),
        ],
      ),
    );
  }

  void _play(BuildContext context, int i) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PlayerScreen(channels: show.episodes, index: i)));
  }
}
