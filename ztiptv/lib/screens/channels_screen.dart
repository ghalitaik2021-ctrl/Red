import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../m3u_parser.dart';
import '../models.dart';
import '../storage.dart';
import 'player_screen.dart';

const _allKey = 'Toutes les chaînes';
const _favKey = 'Favoris';

class ChannelsScreen extends StatefulWidget {
  final Playlist playlist;
  const ChannelsScreen({super.key, required this.playlist});

  @override
  State<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends State<ChannelsScreen> {
  List<Channel> _channels = [];
  List<String> _groups = [];
  Map<String, int> _counts = {};
  Set<String> _fav = {};
  String? _error;
  bool _loading = true;

  /// Selected group on wide screens (TV / tablet).
  String _wideGroup = _allKey;

  /// Selected group on phones; null shows the group list.
  String? _phoneGroup;

  String _query = '';
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      String? text = refresh ? null : await Storage.cached(widget.playlist.id);
      text ??= await Storage.download(widget.playlist);
      final channels = await compute(parseM3u, text);
      if (channels.isEmpty) {
        throw AppException('Aucune chaîne trouvée dans cette playlist.');
      }
      final counts = <String, int>{};
      for (final c in channels) {
        counts[c.group] = (counts[c.group] ?? 0) + 1;
      }
      final fav = await Storage.favorites(widget.playlist.id);
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _counts = counts;
        _groups = counts.keys.toList();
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

  void _toggleFav(Channel c) {
    setState(() {
      if (!_fav.remove(c.url)) _fav.add(c.url);
    });
    Storage.setFavorites(widget.playlist.id, _fav);
  }

  List<Channel> _filtered(String group) {
    Iterable<Channel> base;
    if (group == _allKey) {
      base = _channels;
    } else if (group == _favKey) {
      base = _channels.where((c) => _fav.contains(c.url));
    } else {
      base = _channels.where((c) => c.group == group);
    }
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) base = base.where((c) => c.name.toLowerCase().contains(q));
    return base.toList();
  }

  void _play(List<Channel> list, int index) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(channels: list, index: index),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 720;
      return PopScope(
        canPop: wide || _phoneGroup == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _phoneGroup = null);
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(!wide && _phoneGroup != null
                ? _phoneGroup!
                : widget.playlist.name),
            actions: [
              IconButton(
                tooltip: 'Actualiser la playlist',
                onPressed: _loading ? null : () => _load(refresh: true),
                icon: const Icon(Icons.refresh),
              ),
            ],
            bottom: _channels.isEmpty
                ? null
                : PreferredSize(
                    preferredSize: const Size.fromHeight(60),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: TextField(
                        controller: _search,
                        decoration: InputDecoration(
                          hintText: 'Rechercher une chaîne',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _query = '');
                                  },
                                ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                  ),
          ),
          body: _body(wide),
        ),
      );
    });
  }

  Widget _body(bool wide) {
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
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 56),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                autofocus: true,
                onPressed: () => _load(refresh: true),
                icon: const Icon(Icons.refresh),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      );
    }

    final groupKeys = [_allKey, _favKey, ..._groups];

    if (wide) {
      return Row(
        children: [
          SizedBox(
            width: 280,
            child: ListView.builder(
              itemCount: groupKeys.length,
              itemBuilder: (_, i) {
                final g = groupKeys[i];
                return ListTile(
                  autofocus: i == 0,
                  selected: g == _wideGroup,
                  leading: Icon(_groupIcon(g)),
                  title: Text(g, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text('${_groupCount(g)}'),
                  onTap: () => setState(() => _wideGroup = g),
                );
              },
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: _channelList(_filtered(_wideGroup), showGroup: true)),
        ],
      );
    }

    // Phone: searching looks across every channel.
    if (_query.trim().isNotEmpty && _phoneGroup == null) {
      return _channelList(_filtered(_allKey), showGroup: true);
    }
    if (_phoneGroup != null) {
      return _channelList(_filtered(_phoneGroup!),
          showGroup: _phoneGroup == _allKey || _phoneGroup == _favKey);
    }
    return ListView.separated(
      itemCount: groupKeys.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final g = groupKeys[i];
        return ListTile(
          autofocus: i == 0,
          leading: Icon(_groupIcon(g)),
          title: Text(g),
          trailing: Text('${_groupCount(g)}'),
          onTap: () => setState(() => _phoneGroup = g),
        );
      },
    );
  }

  IconData _groupIcon(String g) {
    if (g == _allKey) return Icons.apps;
    if (g == _favKey) return Icons.star;
    return Icons.folder_outlined;
  }

  int _groupCount(String g) {
    if (g == _allKey) return _channels.length;
    if (g == _favKey) return _fav.length;
    return _counts[g] ?? 0;
  }

  Widget _channelList(List<Channel> list, {required bool showGroup}) {
    if (list.isEmpty) {
      return const Center(child: Text('Aucune chaîne'));
    }
    return ListView.builder(
      itemCount: list.length,
      itemBuilder: (_, i) {
        final c = list[i];
        final fav = _fav.contains(c.url);
        return ListTile(
          leading: _Logo(url: c.logo),
          title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: showGroup
              ? Text(c.group, maxLines: 1, overflow: TextOverflow.ellipsis)
              : null,
          onTap: () => _play(list, i),
          trailing: IconButton(
            tooltip: fav ? 'Retirer des favoris' : 'Ajouter aux favoris',
            icon: Icon(fav ? Icons.star : Icons.star_border,
                color: fav ? Colors.amber : null),
            onPressed: () => _toggleFav(c),
          ),
        );
      },
    );
  }
}

class _Logo extends StatelessWidget {
  final String? url;
  const _Logo({this.url});

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.tv, size: 32);
    final u = url;
    return SizedBox(
      width: 56,
      height: 40,
      child: u == null
          ? fallback
          : Image.network(
              u,
              fit: BoxFit.contain,
              cacheWidth: 112,
              errorBuilder: (_, __, ___) => fallback,
            ),
    );
  }
}
