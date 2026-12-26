import 'package:flutter/material.dart';

import '../catalog.dart';
import '../device.dart';
import '../stalker.dart';
import '../widgets/cards.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';
import 'replay_screen.dart';

const allChannelsId = '__all__';
const favoritesId = '__fav__';
const recentId = '__recent__';

/// Called after the player closes, so the "Récentes" list is up to date.
final channelsWatched = ValueNotifier<int>(0);

Future<void> openChannel(
    BuildContext context, List<StbChannel> list, int i) async {
  Device.setLastChannel(Session.portal!.url, list[i].id);
  await playLive(context, list, i);
  channelsWatched.value++;
}

/// "Direct" tab: categories and their channels.
class LiveTab extends StatefulWidget {
  final Widget header;
  const LiveTab({super.key, required this.header});

  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> {
  bool _loading = true;
  String? _error;
  List<Genre> _genres = const [];
  List<StbChannel> _all = const [];
  Set<String> _favs = {};
  List<String> _recent = const [];
  String _genre = allChannelsId;

  @override
  void initState() {
    super.initState();
    channelsWatched.addListener(_reloadRecent);
    _load();
  }

  @override
  void dispose() {
    channelsWatched.removeListener(_reloadRecent);
    super.dispose();
  }

  Future<void> _reloadRecent() async {
    final r = await Device.recentChannels(Session.portal!.url);
    if (mounted) setState(() => _recent = r);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Future.wait<Object>([
        Catalog.liveGenres(),
        Catalog.channels(),
        Device.favorites(Session.portal!.url),
        Device.recentChannels(Session.portal!.url),
      ]);
      if (!mounted) return;
      setState(() {
        _genres = r[0] as List<Genre>;
        _all = r[1] as List<StbChannel>;
        _favs = r[2] as Set<String>;
        _recent = r[3] as List<String>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  List<StbChannel> get _channels => switch (_genre) {
        allChannelsId => _all,
        favoritesId => _all.where((c) => _favs.contains(c.id)).toList(),
        recentId => [
            for (final id in _recent) ..._all.where((c) => c.id == id)
          ],
        _ => _all.where((c) => c.genreId == _genre).toList(),
      };

  Future<void> _toggleFav(StbChannel c) async {
    // Read again: the home page or another screen may have changed them.
    final favs = await Device.favorites(Session.portal!.url);
    final added = !favs.remove(c.id);
    if (added) favs.add(c.id);
    await Device.setFavorites(Session.portal!.url, favs);
    if (!mounted) return;
    setState(() => _favs = favs);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(added
              ? '${c.name} ajoutée aux favoris'
              : '${c.name} retirée des favoris')));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _error != null) {
      return Column(children: [
        widget.header,
        Expanded(
            child: _loading
                ? const StbLoading(text: 'Chargement des chaînes…')
                : StbMessage(
                    icon: Icons.wifi_off_rounded,
                    text: _error!,
                    action: 'Réessayer',
                    onAction: _load)),
      ]);
    }
    final cats = [
      if (_recent.isNotEmpty) const Genre(recentId, 'Récentes'),
      const Genre(allChannelsId, 'Toutes'),
      const Genre(favoritesId, 'Favoris'),
      ..._genres,
    ];
    final wide = isWide(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.header,
        if (!wide) ...[
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: cats.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => Pill(
                  text: cats[i].title,
                  selected: cats[i].id == _genre,
                  onTap: () => setState(() => _genre = cats[i].id)),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(child: _list(false)),
        ] else
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 270,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(28, 0, 8, 20),
                    itemCount: cats.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: StbRow(
                          text: cats[i].title,
                          selected: cats[i].id == _genre,
                          onTap: () => setState(() => _genre = cats[i].id)),
                    ),
                  ),
                ),
                Expanded(child: _list(true)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _list(bool wide) {
    final list = _channels;
    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
              _genre == favoritesId
                  ? 'Aucun favori pour le moment.\nAppuyez longtemps sur une chaîne pour l\'ajouter.'
                  : 'Aucune chaîne dans cette catégorie.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kMuted, height: 1.5)),
        ),
      );
    }
    return ListView.separated(
      key: PageStorageKey('live:$_genre'),
      padding: EdgeInsets.fromLTRB(wide ? 12 : 18, 0, wide ? 28 : 18, 24),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _tile(list, i),
    );
  }

  Widget _tile(List<StbChannel> list, int i) {
    final c = list[i];
    return Row(
      key: ValueKey(c.id),
      children: [
        Expanded(
          child: StbFocus(
            borderRadius: BorderRadius.circular(18),
            onTap: () => openChannel(context, list, i),
            onLongPress: () => _toggleFav(c),
            builder: (_, f) => Container(
              height: 78,
              padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
              decoration: BoxDecoration(
                color: f ? kPanelLight : kPanel,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: f ? kAccent : Colors.transparent, width: 2),
              ),
              child: Row(children: [
                Container(
                  width: 74,
                  height: 54,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                      color: kPanelLight,
                      borderRadius: BorderRadius.circular(12)),
                  child: ChannelLogo(channel: c, width: 60, height: 40),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kText,
                              fontSize: 15,
                              fontWeight: FontWeight.w700)),
                      NowPlaying(channelId: c.id),
                    ],
                  ),
                ),
                if (_favs.contains(c.id)) ...[
                  const SizedBox(width: 10),
                  const Icon(Icons.favorite_rounded, size: 18, color: kAccent),
                ],
              ]),
            ),
          ),
        ),
        if (c.hasArchive) ...[
          const SizedBox(width: 8),
          RoundButton(
            icon: Icons.history_rounded,
            tooltip: 'Replay',
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ReplayScreen(channel: c))),
          ),
        ],
      ],
    );
  }
}
