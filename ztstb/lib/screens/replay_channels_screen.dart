import 'package:flutter/material.dart';

import '../device.dart';
import '../source.dart';
import '../stalker.dart';
import '../widgets/stb.dart';
import 'replay_screen.dart';

const _allId = '__all__';

/// Replay entry point: bouquets on the left, channels that have Replay on the
/// right. Choosing a channel opens its days and programmes.
/// Works with a finger and with a TV remote (arrows + OK).
class ReplayChannelsScreen extends StatefulWidget {
  final String initialGenre;
  const ReplayChannelsScreen({super.key, this.initialGenre = _allId});

  @override
  State<ReplayChannelsScreen> createState() => _ReplayChannelsScreenState();
}

class _ReplayChannelsScreenState extends State<ReplayChannelsScreen> {
  final Source _stb = Session.stb!;

  bool _loading = true;
  String? _error;
  List<Genre> _genres = [];
  bool _hasAll = false; // portal gave every channel in one call
  final Map<String, List<StbChannel>> _byGenre = {};
  late String _genre = widget.initialGenre;
  bool _genreLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final genres = List<Genre>.of(await _stb.liveGenres());
      final all = await _stb.allChannels();
      _byGenre.clear();
      if (all != null) {
        _hasAll = true;
        final withReplay = all.where((c) => c.hasArchive).toList()
          ..sort((a, b) => a.number.compareTo(b.number));
        _byGenre[_allId] = withReplay;
        for (final c in withReplay) {
          (_byGenre[c.genreId] ??= []).add(c);
        }
        // Only keep the bouquets that really have Replay channels.
        genres.removeWhere((g) => (_byGenre[g.id] ?? const []).isEmpty);
      }
      if (!mounted) return;
      setState(() {
        _genres = genres;
        _loading = false;
      });
      if (_genre != _allId && !genres.any((g) => g.id == _genre)) {
        _genre = _allId;
      }
      await _select(_genre);
    } on StbException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _select(String id) async {
    setState(() => _genre = id);
    if (_hasAll || _byGenre.containsKey(id)) return;
    setState(() => _genreLoading = true);
    try {
      final list = await _stb.channelsOfGenre(id == _allId ? '*' : id);
      _byGenre[id] = list.where((c) => c.hasArchive).toList();
    } on StbException catch (e) {
      _byGenre[id] = const [];
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
    if (mounted) setState(() => _genreLoading = false);
  }

  void _open(StbChannel c) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ReplayScreen(channel: c)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            const StbTopBar(title: 'Replay'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _loading
                    ? const StbLoading(text: 'Chargement des chaînes Replay…')
                    : _error != null
                        ? StbMessage(
                            icon: Icons.error_outline,
                            text: _error!,
                            action: 'Réessayer',
                            onAction: _load)
                        : _body(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final wide = MediaQuery.of(context).size.width > 700;
    final entries = <(String, String)>[
      (_allId, 'TOUTES'),
      for (final g in _genres) (g.id, g.title.toUpperCase()),
    ];
    final bouquets = StbPanel(
      child: ListView.builder(
        scrollDirection: wide ? Axis.vertical : Axis.horizontal,
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final (id, title) = entries[i];
          final n = _byGenre[id]?.length;
          return SizedBox(
            width: wide ? null : 170,
            child: StbRow(
              text: n == null ? title : '$title  ($n)',
              selected: id == _genre,
              autofocus: id == _genre,
              onTap: () => _select(id),
            ),
          );
        },
      ),
    );
    final list = _byGenre[_genre];
    final channels = StbPanel(
      child: _genreLoading || list == null
          ? const StbLoading(text: 'Chargement…')
          : list.isEmpty
              ? const StbMessage(
                  icon: Icons.history_toggle_off,
                  text: 'Aucune chaîne avec Replay dans ce bouquet.')
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final c = list[i];
                    return StbRow(
                      leading: c.number > 0 ? '${c.number}' : null,
                      leadingWidget: (c.logo ?? '').isEmpty
                          ? null
                          : Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: NetImage(url: c.logo, width: 34, height: 26),
                            ),
                      text: c.name,
                      trailing: Text('${c.archiveDays} j',
                          style: const TextStyle(
                              color: kAccent,
                              fontSize: 13,
                              fontWeight: FontWeight.w700)),
                      onTap: () => _open(c),
                    );
                  },
                ),
    );
    return wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 260, child: bouquets),
              const SizedBox(width: 10),
              Expanded(child: channels),
            ],
          )
        : Column(
            children: [
              SizedBox(height: 60, child: bouquets),
              const SizedBox(height: 8),
              Expanded(child: channels),
            ],
          );
  }
}
