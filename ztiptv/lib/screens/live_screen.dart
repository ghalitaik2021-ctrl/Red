import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models.dart';
import '../storage.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

class LiveScreen extends StatefulWidget {
  final PlaylistData data;
  final Favorites fav;
  const LiveScreen({super.key, required this.data, required this.fav});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  late final Player _player = Player();
  late final VideoController _vc = VideoController(_player);
  late final Map<String, int> _counts = {
    for (final g in widget.data.liveGroups) g: 0,
  };

  String _group = kAll;
  String _query = '';
  Channel? _selected;

  @override
  void initState() {
    super.initState();
    for (final c in widget.data.live) {
      _counts[c.group] = (_counts[c.group] ?? 0) + 1;
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  List<String> get _groups => [kAll, kFav, ...widget.data.liveGroups];

  int _count(String g) {
    if (g == kAll) return widget.data.live.length;
    if (g == kFav) {
      return widget.data.live.where((c) => widget.fav.has(c.url)).length;
    }
    return _counts[g] ?? 0;
  }

  List<Channel> get _list {
    Iterable<Channel> base = widget.data.live;
    if (_group == kFav) {
      base = base.where((c) => widget.fav.has(c.url));
    } else if (_group != kAll) {
      base = base.where((c) => c.group == _group);
    }
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) base = base.where((c) => c.name.toLowerCase().contains(q));
    return base.toList();
  }

  void _preview(Channel c) {
    setState(() => _selected = c);
    _player.open(Media(c.url, httpHeaders: {'User-Agent': userAgent}));
  }

  Future<void> _fullscreen(List<Channel> list, int index) async {
    await _player.stop();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PlayerScreen(channels: list, index: index)));
    final s = _selected;
    if (mounted && s != null) {
      _player.open(Media(s.url, httpHeaders: {'User-Agent': userAgent}));
    }
  }

  void _tap(List<Channel> list, int i) {
    if (_selected?.url == list[i].url) {
      _fullscreen(list, i);
    } else {
      _preview(list[i]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.fav,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) =>
            box.maxWidth >= 720 ? _wide(context) : _phone(context),
      ),
    );
  }

  Widget _previewBox({required bool wide}) {
    final s = _selected;
    return Container(
      color: Colors.black,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: s == null
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.live_tv, size: 48, color: Colors.white24),
                    SizedBox(height: 8),
                    Text('Choisissez une chaîne',
                        style: TextStyle(color: Colors.white54)),
                  ],
                ),
              )
            : GestureDetector(
                onTap: () {
                  final list = _list;
                  final i = list.indexWhere((c) => c.url == s.url);
                  _fullscreen(i < 0 ? [s] : list, i < 0 ? 0 : i);
                },
                child: Video(controller: _vc, controls: NoVideoControls),
              ),
      ),
    );
  }

  Widget _channelList({required bool autofocus}) {
    final list = _list;
    if (list.isEmpty) {
      return Center(
        child: Text(_group == kFav
            ? 'Appuyez sur ☆ pour ajouter des favoris'
            : 'Aucune chaîne'),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: list.length,
      itemBuilder: (_, i) {
        final c = list[i];
        final sel = _selected?.url == c.url;
        final fav = widget.fav.has(c.url);
        return ListTile(
          autofocus: autofocus && i == 0,
          selected: sel,
          selectedTileColor: scheme.primary.withValues(alpha: 0.2),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 36,
                child: Text('${i + 1}',
                    style: const TextStyle(color: Colors.white54)),
              ),
              NetLogo(url: c.logo, width: 48, height: 36),
            ],
          ),
          title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => _tap(list, i),
          trailing: IconButton(
            icon: Icon(fav ? Icons.star : Icons.star_border,
                color: fav ? Colors.amber : Colors.white38),
            onPressed: () => widget.fav.toggle(c.url),
          ),
        );
      },
    );
  }

  Widget _wide(BuildContext context) {
    final s = _selected;
    return Scaffold(
      appBar: AppBar(title: const Text('LIVE TV')),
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
          SizedBox(
            width: 380,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: SearchBox(
                    hint: 'Rechercher',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                Expanded(child: _channelList(autofocus: false)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _previewBox(wide: true),
                  ),
                  const SizedBox(height: 16),
                  if (s != null) ...[
                    Row(
                      children: [
                        NetLogo(url: s.logo, width: 64, height: 48),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(s.name,
                              style: const TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(s.group,
                        style: const TextStyle(color: Colors.white60)),
                    const SizedBox(height: 12),
                    const Text(
                      'Appuyez à nouveau sur la chaîne pour le plein écran',
                      style: TextStyle(color: Colors.white38),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _phone(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('LIVE TV')),
      body: Column(
        children: [
          if (_selected != null) _previewBox(wide: false),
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
              hint: 'Rechercher une chaîne',
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(child: _channelList(autofocus: true)),
        ],
      ),
    );
  }
}
