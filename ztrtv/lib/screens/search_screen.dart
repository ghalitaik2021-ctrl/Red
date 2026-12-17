import 'dart:async';

import 'package:flutter/material.dart';

import '../catalog.dart';
import '../stalker.dart';
import '../widgets/cards.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';
import 'vod_screen.dart';

/// One search for channels, films and series.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  Timer? _wait;
  int _id = 0;
  bool _busy = false;
  String _q = '';
  String? _error;
  List<StbChannel> _channels = const [];
  List<VodItem> _films = const [];
  List<VodItem> _series = const [];

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _changed(String v) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 450), () => _run(v.trim()));
  }

  Future<void> _run(String q) async {
    final id = ++_id;
    if (q.length < 2) {
      setState(() {
        _q = '';
        _busy = false;
        _error = null;
        _channels = const [];
        _films = _series = const [];
      });
      return;
    }
    setState(() {
      _q = q;
      _busy = true;
      _error = null;
    });
    final words = q.toLowerCase().split(RegExp(r'\s+'));
    bool ok(String n) {
      final l = n.toLowerCase();
      return words.every(l.contains);
    }

    Object? failed;
    Future<void> part(Future<void> Function() f) async {
      try {
        await f();
      } catch (e) {
        failed = e;
      }
      if (mounted && id == _id) setState(() {});
    }

    await Future.wait([
      part(() async {
        final l = (await Catalog.channels()).where((c) => ok(c.name)).take(40);
        if (id == _id) _channels = l.toList();
      }),
      part(() async {
        final l = (await Catalog.all('vod')).where((c) => ok(c.name)).take(40);
        if (id == _id) _films = l.toList();
      }),
      part(() async {
        final l = (await Catalog.all('series')).where((c) => ok(c.name)).take(40);
        if (id == _id) _series = l.toList();
      }),
    ]);
    if (mounted && id == _id) {
      setState(() {
        _busy = false;
        _error = failed?.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final pw = wide ? 140.0 : 116.0;
    final none = _channels.isEmpty && _films.isEmpty && _series.isEmpty;
    return Scaffold(
      body: StbBackground(
        child: Column(children: [
          const StbTopBar(title: 'Recherche'),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: sidePad(context)),
            child: TextField(
              autofocus: true,
              onChanged: _changed,
              onSubmitted: (v) => _run(v.trim()),
              textInputAction: TextInputAction.search,
              style: const TextStyle(color: kText, fontSize: 16),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, color: kMuted),
                hintText: 'Chaîne, film ou série',
                hintStyle: TextStyle(color: kMuted),
              ),
            ),
          ),
          SizedBox(
            height: 22,
            child: _busy
                ? const Center(
                    child: LinearProgressIndicator(
                        color: kAccent,
                        backgroundColor: Colors.transparent,
                        minHeight: 2))
                : null,
          ),
          Expanded(
            child: none
                ? Center(
                    child: Text(
                        _q.isEmpty
                            ? 'Écrivez au moins 2 lettres.'
                            : _busy
                                ? 'Recherche en cours…'
                                : _error ?? 'Aucun résultat pour « $_q ».',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: kMuted)))
                : ListView(
                    key: ValueKey('$_q$_busy${_films.length}${_series.length}${_channels.length}'),
                    children: [
                      Shelf<StbChannel>(
                        title: 'Chaînes',
                        height: (wide ? 170 : 140) * 0.62 + 34,
                        load: () async => _channels,
                        item: (c, l, i) => ChannelCard(
                            channel: l[i],
                            width: wide ? 170 : 140,
                            onTap: () => playLive(context, l, i)),
                      ),
                      for (final (t, l) in [
                        ('Films', _films),
                        ('Séries', _series)
                      ])
                        Shelf<VodItem>(
                          title: t,
                          height: pw * 1.5 + 34,
                          load: () async => l,
                          item: (c, l, i) => PosterCard(
                              item: l[i],
                              width: pw,
                              onTap: () => openDetails(context, l[i])),
                        ),
                    ],
                  ),
          ),
        ]),
      ),
    );
  }
}
