import 'dart:async';

import 'package:flutter/material.dart';

import '../catalog.dart';
import '../device.dart';
import '../stalker.dart';
import '../subscription.dart';
import '../updater.dart';
import '../widgets/cards.dart';
import '../widgets/stb.dart';
import 'downloads_screen.dart';
import 'live_screen.dart';
import 'replay_channels_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'vod_screen.dart';

const _tabs = [
  (Icons.home_rounded, 'Accueil'),
  (Icons.live_tv_rounded, 'Direct'),
  (Icons.movie_rounded, 'Films'),
  (Icons.video_library_rounded, 'Séries'),
  (Icons.more_horiz_rounded, 'Plus'),
];

/// Main page: bottom bar on phones, side rail on TV and tablets.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  final _opened = {0};
  Timer? _poll;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    // No playlist yet: wait for the reseller to add one remotely.
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _checkRemote());
    // New version published? Offer it a few seconds after opening.
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) Updater.check(context);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _checkRemote() async {
    if (_checking || Session.portal != null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _checking = true;
    try {
      final list = await Device.allPortals();
      if (list.isNotEmpty && Session.portal == null) {
        await Session.open(list.first);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Liste ajoutée à distance : ${list.first.name}')));
      }
    } finally {
      _checking = false;
    }
  }

  void _go(int i) => setState(() {
        _tab = i;
        _opened.add(i);
      });

  Widget _page(int i) {
    final header = _Header(title: i > 0
            ? _tabs[i].$2
            : Session.portal == null
                ? 'Bienvenue'
                : 'Pour vous');
    if (i == 4) return _MoreTab(header: header);
    if (Session.portal == null) return _Welcome(header: header);
    if (Session.error != null) {
      return Column(children: [
        header,
        Expanded(
          child: StbMessage(
              icon: Icons.wifi_off_rounded,
              text: Session.error!,
              action: 'Réessayer',
              onAction: () => Session.open(Session.portal!)),
        ),
      ]);
    }
    return switch (i) {
      0 => _ForYou(header: header, go: _go),
      1 => LiveTab(header: header),
      2 => VodTab(module: 'vod', header: header),
      _ => VodTab(module: 'series', header: header),
    };
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final pages = ValueListenableBuilder<int>(
      valueListenable: Session.revision,
      builder: (_, rev, __) => IndexedStack(
        index: _tab,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            ExcludeFocus(
              excluding: i != _tab,
              child: _opened.contains(i)
                  ? KeyedSubtree(key: ValueKey('$i:$rev'), child: _page(i))
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did) _go(0);
      },
      child: Scaffold(
        body: StbBackground(
          child: wide
              ? Row(children: [
                  _rail(),
                  Expanded(child: FocusTraversalGroup(child: pages)),
                ])
              : Column(children: [Expanded(child: pages), _bar()]),
        ),
      ),
    );
  }

  Widget _bar() => Container(
        margin: const EdgeInsets.fromLTRB(14, 6, 14, 12),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
            color: kPanelLight, borderRadius: BorderRadius.circular(30)),
        child: Row(children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: Semantics(
                selected: i == _tab,
                button: true,
                child: StbFocus(
                  onTap: () => _go(i),
                  borderRadius: BorderRadius.circular(24),
                  builder: (_, f) => AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 52,
                    decoration: BoxDecoration(
                      color: i == _tab ? kLine : Colors.transparent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(_tabs[i].$1,
                            size: 22, color: i == _tab ? kAccent : kMuted),
                        const SizedBox(height: 3),
                        Text(_tabs[i].$2,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: i == _tab ? kText : kMuted)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _rail() => Container(
        width: 96,
        color: const Color(0xFF101217),
        child: FocusTraversalGroup(
          child: LayoutBuilder(
            builder: (_, c) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const StbLogo(size: 17),
                    const SizedBox(height: 18),
                    for (var i = 0; i < _tabs.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        child: StbFocus(
                          autofocus: i == 0,
                          onTap: () => _go(i),
                          borderRadius: BorderRadius.circular(18),
                          builder: (_, f) => Container(
                            width: 76,
                            height: 62,
                            decoration: BoxDecoration(
                              color: f
                                  ? kAccent
                                  : i == _tab
                                      ? kPanelLight
                                      : Colors.transparent,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(_tabs[i].$1,
                                    color: f
                                        ? kOnAccent
                                        : i == _tab
                                            ? kAccent
                                            : kMuted),
                                const SizedBox(height: 4),
                                Text(_tabs[i].$2,
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: f
                                            ? kOnAccent
                                            : i == _tab
                                                ? kText
                                                : kMuted)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

/// Large title of a tab, with the search button.
class _Header extends StatelessWidget {
  final String title;
  const _Header({required this.title});

  @override
  Widget build(BuildContext context) {
    final pad = sidePad(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 18, pad, 16),
      child: Row(children: [
        Expanded(
          child: Text(title,
              style: const TextStyle(
                  color: kText,
                  fontSize: 31,
                  letterSpacing: -1,
                  fontWeight: FontWeight.w800)),
        ),
        if (Session.portal != null && Session.error == null)
          RoundButton(
            icon: Icons.search_rounded,
            tooltip: 'Rechercher',
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const SearchScreen())),
          ),
      ]),
    );
  }
}

/// "Pour vous": featured titles, channels, films and series.
class _ForYou extends StatefulWidget {
  final Widget header;
  final void Function(int tab) go;
  const _ForYou({required this.header, required this.go});

  @override
  State<_ForYou> createState() => _ForYouState();
}

class _ForYouState extends State<_ForYou> {
  List<VodItem>? _featured;
  List<(String, Genre)> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Future<List<Genre>> cats(String m) async {
      try {
        return (await Catalog.categories(m))
            .where((g) => !Catalog.isAdult(g.title))
            .take(5)
            .toList();
      } catch (_) {
        return const [];
      }
    }

    final r = await Future.wait([cats('vod'), cats('series')]);
    var featured = const <VodItem>[];
    for (final (m, list) in [('vod', r[0]), ('series', r[1])]) {
      for (final g in list) {
        if (featured.isNotEmpty) break;
        try {
          featured = (await Catalog.firstPage(m, g.id))
              .where((e) => (e.poster ?? '').startsWith('http'))
              .take(8)
              .toList();
        } catch (_) {}
      }
    }
    if (!mounted) return;
    setState(() {
      _featured = featured;
      // Films and series rows, one after the other.
      _rows = [
        for (var i = 0; i < 5; i++) ...[
          if (i < r[0].length) ('vod', r[0][i]),
          if (i < r[1].length) ('series', r[1][i]),
        ],
      ];
    });
  }

  /// Favourites first, then the last channel watched, then the list order.
  Future<List<StbChannel>> _channels() async {
    final all = await Catalog.channels();
    final url = Session.portal!.url;
    final favs = await Device.favorites(url);
    final last = await Device.lastChannel(url);
    final recent = await Device.recentChannels(url);
    final adult = {
      for (final g in await Catalog.liveGenres())
        if (Catalog.isAdult(g.title)) g.id
    };
    final ok = all.where((c) => !adult.contains(c.genreId)).toList();
    final seen = <String>{};
    final byId = {for (final c in ok) c.id: c};
    return [
      for (final id in recent)
        if (byId[id] != null && seen.add(id)) byId[id]!,
      for (final c in ok)
        if (c.id == last && seen.add(c.id)) c,
      for (final c in ok)
        if (favs.contains(c.id) && seen.add(c.id)) c,
      for (final c in ok.take(40))
        if (seen.add(c.id)) c,
    ].take(24).toList();
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final cw = wide ? 176.0 : 148.0;
    final pw = wide ? 150.0 : 122.0;
    final featured = _featured;
    return ListView(
      padding: const EdgeInsets.only(bottom: 10),
      children: [
        widget.header,
        if (featured == null)
          const SizedBox(height: 260, child: StbLoading())
        else if (featured.isNotEmpty)
          _Featured(items: featured),
        ValueListenableBuilder<int>(
          valueListenable: channelsWatched,
          builder: (_, n, __) => Shelf<StbChannel>(
            key: ValueKey('live$n'),
            title: 'Chaînes en direct',
            height: cw * 0.62 + 34,
            load: _channels,
            onSeeAll: () => widget.go(1),
            item: (c, l, i) => ChannelCard(
                channel: l[i],
                width: cw,
                onTap: () => openChannel(context, l, i)),
          ),
        ),
        for (final (m, g) in _rows)
          Shelf<VodItem>(
            key: ValueKey('$m:${g.id}'),
            title: g.title,
            height: pw * 1.5 + 34,
            load: () => Catalog.firstPage(m, g.id),
            onSeeAll: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CategoryScreen(module: m, category: g))),
            item: (c, l, i) => PosterCard(
                item: l[i], width: pw, onTap: () => openDetails(context, l[i])),
          ),
      ],
    );
  }
}

class _Featured extends StatelessWidget {
  final List<VodItem> items;
  const _Featured({required this.items});

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final size = MediaQuery.sizeOf(context);
    final pad = sidePad(context);
    final w = wide
        ? (size.height * 0.36).clamp(170.0, 280.0)
        : (size.width * 0.74).clamp(220.0, 340.0);
    final h = wide ? w * 1.5 : w * 1.32;
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: SizedBox(
        height: h,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: wide ? null : _Snap(w + 14),
          padding: EdgeInsets.symmetric(horizontal: pad),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) {
            final it = items[i];
            return StbFocus(
              onTap: () => openDetails(context, it),
              borderRadius: BorderRadius.circular(26),
              builder: (_, f) => FocusFrame(
                focused: f,
                radius: 26,
                child: Stack(children: [
                  PosterImage(item: it, width: w, height: h),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.5, 1],
                            colors: [Color(0x00000000), Color(0xE6000000)]),
                      ),
                    ),
                  ),
                  if (hasRating(it))
                    Positioned(top: 14, left: 14, child: RatingPill(it.rating)),
                  Positioned(
                    left: 18,
                    right: 18,
                    bottom: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: kText,
                                height: 1.12,
                                fontSize: wide ? 17 : 22,
                                letterSpacing: -0.4,
                                fontWeight: FontWeight.w800)),
                        if (it.year.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(it.year,
                              style: const TextStyle(
                                  color: Color(0xFFD5D8E0), fontSize: 13)),
                        ],
                      ],
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Stops the featured row on a whole poster.
class _Snap extends ScrollPhysics {
  final double extent;
  const _Snap(this.extent, {super.parent});

  @override
  _Snap applyTo(ScrollPhysics? ancestor) =>
      _Snap(extent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics p, double v) {
    if ((v <= 0 && p.pixels <= p.minScrollExtent) ||
        (v >= 0 && p.pixels >= p.maxScrollExtent)) {
      return super.createBallisticSimulation(p, v);
    }
    var page = p.pixels / extent;
    if (v > 200) page += 0.5;
    if (v < -200) page -= 0.5;
    final target = (page.roundToDouble() * extent)
        .clamp(p.minScrollExtent, p.maxScrollExtent);
    if ((target - p.pixels).abs() < toleranceFor(p).distance) return null;
    return ScrollSpringSimulation(spring, p.pixels, target, v,
        tolerance: toleranceFor(p));
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// First launch: no playlist yet.
class _Welcome extends StatefulWidget {
  final Widget header;
  const _Welcome({required this.header});

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  String _mac = '';

  @override
  void initState() {
    super.initState();
    Device.mac().then((m) {
      if (mounted) setState(() => _mac = m);
    });
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        widget.header,
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(children: [
                  const Text('Ajoutez votre liste M3U',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: kText,
                          fontSize: 24,
                          letterSpacing: -0.5,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  const Text(
                      'Collez votre lien ici, ou donnez cette adresse MAC à votre revendeur. La liste apparaîtra toute seule.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kMuted, height: 1.5)),
                  const SizedBox(height: 22),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    decoration: BoxDecoration(
                        color: kPanelLight,
                        borderRadius: BorderRadius.circular(20)),
                    child: SelectableText(_mac,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: kAccent,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: kAccent,
                          foregroundColor: kOnAccent,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18))),
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => const SettingsScreen())),
                      child: const Text('Ajouter une liste',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]);
}

/// "Plus": account, replay, downloads and settings.
class _MoreTab extends StatefulWidget {
  final Widget header;
  const _MoreTab({required this.header});

  @override
  State<_MoreTab> createState() => _MoreTabState();
}

class _MoreTabState extends State<_MoreTab> {
  String _mac = '';

  @override
  void initState() {
    super.initState();
    Device.mac().then((m) {
      if (mounted) setState(() => _mac = m);
    });
  }

  void _push(Widget w) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => w))
      .then((_) => mounted ? setState(() {}) : null);

  @override
  Widget build(BuildContext context) {
    final connected = Session.portal != null && Session.error == null;
    final sub = Subscription.current;
    final pad = sidePad(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        widget.header,
        Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                      color: kPanel, borderRadius: BorderRadius.circular(22)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Adresse MAC',
                          style: TextStyle(color: kMuted, fontSize: 13)),
                      const SizedBox(height: 4),
                      SelectableText(_mac,
                          style: const TextStyle(
                              color: kAccent,
                              fontSize: 22,
                              letterSpacing: 1,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 14),
                      if (sub != null) _line('ZTR TV', sub.label),
                      _line('Liste', Session.portal?.name ?? 'Aucune'),
                      if (Session.account != null)
                        _line('Fin de la liste', Session.account!),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _entry(Icons.playlist_add_rounded, 'Mes listes et réglages',
                    () => _push(const SettingsScreen())),
                _entry(Icons.download_rounded, 'Téléchargements',
                    () => _push(const DownloadsScreen())),
                if (connected)
                  _entry(Icons.history_rounded, 'Replay',
                      () => _push(const ReplayChannelsScreen())),
              ]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _line(String a, String b) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          Text(a, style: const TextStyle(color: kMuted)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(b,
                maxLines: 1,
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: kText, fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  Widget _entry(IconData icon, String text, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: StbFocus(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          builder: (_, f) => Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: f ? kPanelLight : kPanel,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: f ? kAccent : Colors.transparent, width: 2),
            ),
            child: Row(children: [
              Icon(icon, color: kAccent),
              const SizedBox(width: 16),
              Expanded(
                child: Text(text,
                    style: const TextStyle(
                        color: kText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700)),
              ),
              const Icon(Icons.chevron_right_rounded, color: kMuted),
            ]),
          ),
        ),
      );
}
