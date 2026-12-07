import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../device.dart';
import '../stalker.dart';
import '../widgets/stb.dart';

class PlayItem {
  final String title;
  final String? subtitle;
  final String? logo;
  final int? number;
  final String? channelId; // live only, for the EPG
  final Future<List<String>> Function() resolve;

  const PlayItem({
    required this.title,
    required this.resolve,
    this.subtitle,
    this.logo,
    this.number,
    this.channelId,
  });
}

class PlayerScreen extends StatefulWidget {
  final List<PlayItem> items;
  final int index;
  final bool live;

  const PlayerScreen(
      {super.key, required this.items, this.index = 0, this.live = false});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);
  StreamSubscription<String>? _errorSub;
  Timer? _hide;
  late int _i = widget.index;
  int _openId = 0;
  List<String> _urls = const [];
  int _u = 0;
  String? _error;
  bool _loading = true;
  bool _bar = true;
  List<EpgEntry> _epg = const [];

  PlayItem get _item => widget.items[_i];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _errorSub = _player.stream.error.listen((e) {
      if (!mounted) return;
      if (_u + 1 < _urls.length) {
        _u++;
        _player.open(Media(_urls[_u], httpHeaders: Stalker.streamHeaders));
        return;
      }
      setState(() {
        _error = e;
        _loading = false;
      });
    });
    _open();
  }

  Future<void> _open() async {
    final id = ++_openId;
    setState(() {
      _error = null;
      _loading = true;
      _epg = const [];
    });
    _flash();
    try {
      final urls = await _item.resolve();
      if (id != _openId || !mounted) return;
      _urls = urls;
      _u = 0;
      await _player.open(Media(urls.first, httpHeaders: Stalker.streamHeaders));
      if (id != _openId || !mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (id != _openId || !mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
    final ch = _item.channelId;
    final stb = Session.stb;
    if (widget.live && ch != null && stb != null) {
      final epg = await stb.shortEpg(ch);
      if (id == _openId && mounted) setState(() => _epg = epg);
    }
  }

  void _flash() {
    setState(() => _bar = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _bar = false);
    });
  }

  void _zap(int d) {
    final n = widget.items.length;
    if (n < 2) return;
    _i = (_i + d) % n;
    if (_i < 0) _i += n;
    _open();
  }

  void _seek(int seconds) {
    final pos = _player.state.position + Duration(seconds: seconds);
    _player.seek(pos < Duration.zero ? Duration.zero : pos);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.channelUp ||
        (widget.live && k == LogicalKeyboardKey.arrowUp)) {
      _zap(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.channelDown ||
        (widget.live && k == LogicalKeyboardKey.arrowDown)) {
      _zap(1);
      return KeyEventResult.handled;
    }
    if (!widget.live && k == LogicalKeyboardKey.arrowRight) {
      _seek(10);
      _flash();
      return KeyEventResult.handled;
    }
    if (!widget.live && k == LogicalKeyboardKey.arrowLeft) {
      _seek(-10);
      _flash();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.mediaPlayPause) {
      if (!widget.live) _player.playOrPause();
      _flash();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.contextMenu || k == LogicalKeyboardKey.info) {
      _tracks();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _trackLabel(String id, String? title, String? lang) {
    if (id == 'auto') return 'Automatique';
    if (id == 'no') return 'Désactivé';
    final parts = [
      if (title != null && title.isNotEmpty) title,
      if (lang != null && lang.isNotEmpty) lang.toUpperCase(),
    ];
    return parts.isEmpty ? 'Piste $id' : parts.join(' · ');
  }

  Future<void> _tracks() async {
    final t = _player.state.tracks;
    final cur = _player.state.track;
    await showModalBottomSheet(
      context: context,
      backgroundColor: kPanel,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(12),
          children: [
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Langue audio',
                  style: TextStyle(
                      color: kAccent, fontWeight: FontWeight.w700)),
            ),
            for (final a in t.audio.where((a) => a.id != 'no'))
              StbRow(
                text: _trackLabel(a.id, a.title, a.language),
                selected: a == cur.audio,
                onTap: () {
                  _player.setAudioTrack(a);
                  Navigator.pop(c);
                },
              ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Sous-titres',
                  style: TextStyle(
                      color: kAccent, fontWeight: FontWeight.w700)),
            ),
            for (final s in t.subtitle)
              StbRow(
                text: _trackLabel(s.id, s.title, s.language),
                selected: s == cur.subtitle,
                onTap: () {
                  _player.setSubtitleTrack(s);
                  Navigator.pop(c);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _hide?.cancel();
    _errorSub?.cancel();
    _player.dispose();
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          children: [
            Positioned.fill(
              child: widget.live
                  ? GestureDetector(
                      onTap: _flash,
                      onVerticalDragEnd: (d) {
                        final v = d.primaryVelocity ?? 0;
                        if (v < -200) _zap(1);
                        if (v > 200) _zap(-1);
                      },
                      child: Video(
                          controller: _controller,
                          controls: NoVideoControls),
                    )
                  : Video(controller: _controller),
            ),
            if (_loading)
              const Positioned.fill(child: StbLoading()),
            if (_error != null) Positioned.fill(child: _errorView()),
            // Top bar
            AnimatedPositioned(
              duration: const Duration(milliseconds: 220),
              top: _bar || !widget.live ? 0 : -80,
              left: 0,
              right: 0,
              child: _topBar(),
            ),
            if (widget.live)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                bottom: _bar ? 0 : -170,
                left: 0,
                right: 0,
                child: _infoBar(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 12, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          IconButton(
            color: kText,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: Text(
              widget.live ? '' : _item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: kText, fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            color: kText,
            tooltip: 'Audio et sous-titres',
            icon: const Icon(Icons.subtitles_outlined),
            onPressed: _tracks,
          ),
          if (widget.live && widget.items.length > 1) ...[
            IconButton(
              color: kText,
              icon: const Icon(Icons.keyboard_arrow_up),
              onPressed: () => _zap(-1),
            ),
            IconButton(
              color: kText,
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: () => _zap(1),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoBar() {
    final now = _epg.isNotEmpty ? _epg.first : null;
    final next = _epg.length > 1 ? _epg[1] : null;
    double progress = 0;
    if (now != null) {
      final total = now.end.difference(now.start).inSeconds;
      final done = DateTime.now().difference(now.start).inSeconds;
      if (total > 0) progress = (done / total).clamp(0.0, 1.0);
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kBgTop.withOpacity(0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kLine),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: kAccent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${_item.number ?? _i + 1}',
              style: const TextStyle(
                  color: kOnAccent, fontSize: 22, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: NetImage(url: _item.logo, width: 84, height: 64),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: kText,
                        fontSize: 19,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  now == null
                      ? 'Pas de programme disponible'
                      : '${hhmm(now.start)} - ${hhmm(now.end)}   ${now.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kAccent, fontSize: 14),
                ),
                if (now != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      color: kAccent,
                      backgroundColor: kPanelLight,
                    ),
                  ),
                ],
                if (next != null) ...[
                  const SizedBox(height: 6),
                  Text('Ensuite  ${hhmm(next.start)}   ${next.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kMuted, fontSize: 13)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          const StbClock(showDate: false),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Container(
      color: Colors.black87,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.signal_wifi_bad, size: 56, color: kMuted),
          const SizedBox(height: 12),
          const Text('Lecture impossible',
              style: TextStyle(color: kText, fontSize: 18)),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(_error ?? '',
                textAlign: TextAlign.center,
                maxLines: 3,
                style: const TextStyle(color: kMuted, fontSize: 13)),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            autofocus: true,
            style: FilledButton.styleFrom(
                backgroundColor: kAccent, foregroundColor: kOnAccent),
            onPressed: _open,
            icon: const Icon(Icons.refresh),
            label: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }
}

/// Opens the player for live channels.
Future<void> playLive(BuildContext context, List<StbChannel> channels, int index) {
  final stb = Session.stb!;
  final items = [
    for (final c in channels)
      PlayItem(
        title: c.name,
        number: c.number == 0 ? null : c.number,
        logo: c.logo,
        channelId: c.id,
        resolve: () => stb.links('itv', c.cmd),
      ),
  ];
  return Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(items: items, index: index, live: true)));
}
