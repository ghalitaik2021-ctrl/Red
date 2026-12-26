import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../device.dart';
import '../video_quality.dart';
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
  late final VideoController _controller =
      VideoController(_player, configuration: VideoQuality.controllerConfig);
  int _videoHeight = 0;
  StreamSubscription<int?>? _heightSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<bool>? _bufferingSub;
  Timer? _hide;
  Timer? _retryTimer;
  Timer? _watchdog;
  DateTime? _bufferingSince;
  int _retries = 0;
  bool _reconnecting = false;
  Duration _resumeAt = Duration.zero;
  Duration _lastPos = Duration.zero;
  DateTime _lastMove = DateTime.now();
  late int _i = widget.index;
  int _openId = 0;
  List<String> _urls = const [];
  int _u = 0;
  String? _error;
  bool _loading = true;
  bool _bar = true;
  List<EpgEntry> _epg = const [];
  final _root = FocusNode();

  /// Live: channel list shown over the picture (OK button).
  bool _list = false;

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
      // mpv also reports small non-fatal problems (a subtitle track, a
      // codec it skips...). Only react if the video is really not moving.
      final pos = _player.state.position;
      Future.delayed(const Duration(seconds: 8), () {
        if (!mounted || _reconnecting) return;
        // Still loading: the watchdog decides if it is really stuck.
        if (_player.state.buffering) return;
        final moved = _player.state.position != pos;
        if (moved && _player.state.position > Duration.zero) return;
        if (_player.state.position > Duration.zero && _player.state.playing) {
          return;
        }
        if (_u + 1 < _urls.length) {
          _u++;
          _player.open(Media(_urls[_u], httpHeaders: Session.streamHeaders));
          return;
        }
        _reconnect();
      });
    });
    // A live stream that "ends" means the connection dropped.
    _completedSub = _player.stream.completed.listen((done) {
      if (!done || !mounted || _loading) return;
      if (widget.live) {
        _reconnect();
      } else {
        final d = _player.state.duration;
        final p = _player.state.position;
        if (d > Duration.zero &&
            p > Duration.zero &&
            d - p > const Duration(seconds: 60)) {
          _reconnect();
        }
      }
    });
    VideoQuality.apply(_player, live: widget.live);
    _heightSub = _player.stream.height.listen((h) {
      if (mounted && h != null && h != _videoHeight) {
        setState(() => _videoHeight = h);
      }
    });
    _bufferingSub = _player.stream.buffering.listen((b) {
      _bufferingSince = b ? (_bufferingSince ?? DateTime.now()) : null;
    });
    // Frozen picture: the position has not moved for a long time while it
    // should be playing. Films get more time (big files load slower).
    _watchdog = Timer.periodic(const Duration(seconds: 4), (_) {
      final pos = _player.state.position;
      final now = DateTime.now();
      if (pos != _lastPos || !_player.state.playing || _loading) {
        _lastPos = pos;
        _lastMove = now;
      } else if (!_reconnecting &&
          now.difference(_lastMove) >
              Duration(seconds: widget.live ? 20 : 60)) {
        _lastMove = now;
        _reconnect();
      }
      if (!widget.live && pos > Duration.zero) _resumeAt = pos;
    });
    _open();
  }

  /// Connection lost or weak: try again by itself, forever, with a pause
  /// that grows a little (2 s, 4 s, 6 s… up to 10 s).
  void _reconnect() {
    if (!mounted || _retryTimer?.isActive == true) return;
    if (!widget.live && _player.state.position > Duration.zero) {
      _resumeAt = _player.state.position;
    }
    _retries++;
    final wait = Duration(seconds: (_retries * 2).clamp(2, 10));
    setState(() {
      _reconnecting = true;
      _error = null;
    });
    _retryTimer = Timer(wait, () {
      if (mounted) _open(reconnect: true);
    });
  }

  Future<void> _open({bool reconnect = false}) async {
    final id = ++_openId;
    _retryTimer?.cancel();
    _bufferingSince = null;
    _lastMove = DateTime.now();
    if (!reconnect) {
      _retries = 0;
      _resumeAt = Duration.zero;
    }
    setState(() {
      _error = null;
      _loading = true;
      if (!reconnect) {
        _reconnecting = false;
        _epg = const [];
      }
    });
    if (!reconnect) _flash();
    final cid = _item.channelId;
    if (widget.live && !reconnect && cid != null && Session.portal != null) {
      Device.addRecentChannel(Session.portal!.url, cid);
    }
    try {
      final urls = await _item.resolve();
      if (id != _openId || !mounted) return;
      _urls = urls;
      _u = 0;
      await _player.open(Media(urls.first, httpHeaders: Session.streamHeaders));
      if (id != _openId || !mounted) return;
      setState(() => _loading = false);
      if (!widget.live && _resumeAt > Duration.zero) {
        final at = _resumeAt;
        try {
          await _player.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(const Duration(seconds: 20));
          if (id == _openId) await _player.seek(at);
        } catch (_) {}
      }
      // Playing again: hide the "reconnecting" message once the picture moves.
      Future.delayed(const Duration(seconds: 6), () {
        if (mounted && id == _openId && _bufferingSince == null) {
          setState(() {
            _reconnecting = false;
            _retries = 0;
          });
        }
      });
    } catch (e) {
      if (id != _openId || !mounted) return;
      setState(() => _loading = false);
      final msg = e.toString();
      // Real refusal from the portal (MAC, account): show it, don't loop.
      if (msg.contains('MAC') || msg.contains('bloqué')) {
        setState(() {
          _reconnecting = false;
          _error = msg;
        });
      } else {
        _reconnect();
      }
      return;
    }
    if (reconnect) return;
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
      if (!mounted) return;
      if (!widget.live && !_player.state.playing) return; // paused: keep it
      setState(() => _bar = false);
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

  int _repeat = 0;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      if (e is KeyUpEvent) _repeat = 0;
      return KeyEventResult.ignored;
    }
    final repeat = e is KeyRepeatEvent;
    final k = e.logicalKey;
    // The list moves with the arrows and OK by itself.
    if (_list) return KeyEventResult.ignored;
    if (widget.live) {
      if (repeat) return KeyEventResult.handled;
      if (k == LogicalKeyboardKey.channelUp || k == LogicalKeyboardKey.arrowUp) {
        _zap(-1);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.channelDown ||
          k == LogicalKeyboardKey.arrowDown) {
        _zap(1);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter) {
        _openList();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowLeft ||
          k == LogicalKeyboardKey.arrowRight) {
        _flash();
        return KeyEventResult.handled;
      }
    } else {
      // Films / series / replay: remote control like a DVD player.
      _repeat = repeat ? _repeat + 1 : 0;
      final step = _repeat > 20 ? 120 : _repeat > 8 ? 60 : _repeat > 2 ? 30 : 10;
      if (k == LogicalKeyboardKey.arrowRight ||
          k == LogicalKeyboardKey.mediaFastForward ||
          k == LogicalKeyboardKey.mediaSkipForward ||
          k == LogicalKeyboardKey.mediaTrackNext) {
        _seek(step);
        _flash();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowLeft ||
          k == LogicalKeyboardKey.mediaRewind ||
          k == LogicalKeyboardKey.mediaSkipBackward ||
          k == LogicalKeyboardKey.mediaTrackPrevious) {
        _seek(-step);
        _flash();
        return KeyEventResult.handled;
      }
      if (repeat) return KeyEventResult.handled;
      if (k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter ||
          k == LogicalKeyboardKey.space ||
          k == LogicalKeyboardKey.mediaPlayPause) {
        _togglePlay();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.mediaPlay) {
        _player.play();
        _flash();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.mediaPause || k == LogicalKeyboardKey.mediaStop) {
        _player.pause();
        _flash();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
        _flash();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.channelUp || k == LogicalKeyboardKey.pageUp) {
        _zap(1); // next episode
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.channelDown ||
          k == LogicalKeyboardKey.pageDown) {
        _zap(-1);
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.contextMenu || k == LogicalKeyboardKey.info) {
      _tracks();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  double _speed = 1.0;
  static const _speeds = [1.0, 1.25, 1.5, 2.0, 0.5, 0.75];

  void _togglePlay() {
    _player.playOrPause();
    _flash();
  }

  void _nextSpeed() {
    final i = _speeds.indexOf(_speed);
    _speed = _speeds[(i + 1) % _speeds.length];
    _player.setRate(_speed);
    _flash();
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  double? _dragging;

  /// Play / pause, rewind, fast-forward, timeline and speed (films, series).
  Widget _vodBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black, Colors.transparent],
        ),
      ),
      child: StreamBuilder<Duration>(
        stream: _player.stream.position,
        builder: (context, _) {
          final pos = _player.state.position;
          final dur = _player.state.duration;
          final max = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
          final value =
              (_dragging ?? pos.inMilliseconds.toDouble()).clamp(0.0, max);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(_fmt(Duration(milliseconds: value.round())),
                      style: const TextStyle(color: kText, fontSize: 13)),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: kAccent,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: kAccent,
                        overlayColor: kAccent.withOpacity(0.2),
                        trackHeight: 4,
                      ),
                      child: Slider(
                        value: value,
                        max: max,
                        onChangeStart: (v) {
                          _hide?.cancel();
                          setState(() => _dragging = v);
                        },
                        onChanged: (v) => setState(() => _dragging = v),
                        onChangeEnd: (v) {
                          _player.seek(Duration(milliseconds: v.round()));
                          setState(() => _dragging = null);
                          _flash();
                        },
                      ),
                    ),
                  ),
                  Text(_fmt(dur),
                      style: const TextStyle(color: kMuted, fontSize: 13)),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _ctl(Icons.replay_30, () {
                    _seek(-30);
                    _flash();
                  }),
                  _ctl(Icons.replay_10, () {
                    _seek(-10);
                    _flash();
                  }),
                  StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    builder: (context, _) => _ctl(
                      _player.state.playing
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_fill,
                      _togglePlay,
                      size: 58,
                      color: kAccent,
                    ),
                  ),
                  _ctl(Icons.forward_10, () {
                    _seek(10);
                    _flash();
                  }),
                  _ctl(Icons.forward_30, () {
                    _seek(30);
                    _flash();
                  }),
                  const SizedBox(width: 18),
                  TextButton(
                    onPressed: _nextSpeed,
                    style: TextButton.styleFrom(
                      foregroundColor: kText,
                      side: const BorderSide(color: Colors.white38),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                    ),
                    child: Text(
                        'Vitesse ${_speed == _speed.roundToDouble() ? _speed.toStringAsFixed(0) : _speed.toString()}x',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const Text(
                'Télécommande : OK = pause/lecture · ◀ ▶ = reculer/avancer (maintenir pour aller plus vite)',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _ctl(IconData icon, VoidCallback onTap,
          {double size = 38, Color color = kText}) =>
      IconButton(
        iconSize: size,
        color: color,
        focusColor: kAccent.withOpacity(0.3),
        icon: Icon(icon),
        onPressed: onTap,
      );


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
    _retryTimer?.cancel();
    _watchdog?.cancel();
    _errorSub?.cancel();
    _completedSub?.cancel();
    _bufferingSub?.cancel();
    _heightSub?.cancel();
    _root.dispose();
    _player.dispose();
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_list,
      onPopInvokedWithResult: (did, _) {
        if (!did) _closeList();
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _root,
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
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_bar) {
                          _hide?.cancel();
                          setState(() => _bar = false);
                        } else {
                          _flash();
                        }
                      },
                      onDoubleTapDown: (d) {
                        final w = MediaQuery.of(context).size.width;
                        _seek(d.localPosition.dx < w / 2 ? -10 : 10);
                        _flash();
                      },
                      onDoubleTap: () {},
                      child: Video(
                          controller: _controller,
                          controls: NoVideoControls),
                    ),
            ),
            if (_loading && !_reconnecting)
              const Positioned.fill(child: StbLoading()),
            if (_reconnecting)
              Positioned(
                top: 70,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: kAccent),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: kAccent),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Connexion faible… reconnexion automatique ($_retries)',
                          style: const TextStyle(color: kText, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_error != null) Positioned.fill(child: _errorView()),
            // Top bar
            AnimatedPositioned(
              duration: const Duration(milliseconds: 220),
              top: _bar ? 0 : -80,
              left: 0,
              right: 0,
              child: _topBar(),
            ),
            if (!widget.live)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                bottom: _bar ? 0 : -190,
                left: 0,
                right: 0,
                child: _vodBar(),
              ),
            if (widget.live)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                bottom: _bar ? 0 : -170,
                left: 0,
                right: 0,
                child: _infoBar(),
              ),
            if (widget.live && _list)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeList,
                  child: Container(color: Colors.black38),
                ),
              ),
            if (widget.live && _list)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: _ChannelPanel(
                  items: widget.items,
                  current: _i,
                  onPick: (i) {
                    _closeList();
                    if (i != _i) {
                      _i = i;
                      _open();
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    ),
    );
  }

  void _openList() {
    _hide?.cancel();
    setState(() {
      _list = true;
      _bar = false;
    });
  }

  void _closeList() {
    if (!_list) return;
    setState(() => _list = false);
    _root.requestFocus();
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
              tooltip: 'Liste des chaînes',
              icon: const Icon(Icons.format_list_bulleted_rounded),
              onPressed: _openList,
            ),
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

  Widget _qualityBadge() {
    final h = _videoHeight;
    final label = h >= 2000
        ? '4K'
        : h >= 1000
            ? 'FHD $h' 'p'
            : h >= 700
                ? 'HD $h' 'p'
                : 'SD $h' 'p';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: h >= 700 ? kAccent : kMuted),
      ),
      child: Text(label,
          style: TextStyle(
              color: h >= 700 ? kAccent : kMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800)),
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
                Row(
                  children: [
                    Flexible(
                      child: Text(_item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kText,
                              fontSize: 19,
                              fontWeight: FontWeight.w800)),
                    ),
                    if (_videoHeight > 0) ...[
                      const SizedBox(width: 10),
                      _qualityBadge(),
                    ],
                  ],
                ),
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

/// Channel list over the live picture. Opens on the current channel.
class _ChannelPanel extends StatefulWidget {
  final List<PlayItem> items;
  final int current;
  final void Function(int index) onPick;
  const _ChannelPanel(
      {required this.items, required this.current, required this.onPick});

  @override
  State<_ChannelPanel> createState() => _ChannelPanelState();
}

class _ChannelPanelState extends State<_ChannelPanel> {
  static const _row = 66.0;
  late final _scroll = ScrollController(
      initialScrollOffset: ((widget.current - 3) * _row).clamp(0.0, 1e9));

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.sizeOf(context).width * 0.42).clamp(280.0, 420.0);
    return Container(
      width: w,
      color: kBgTop.withOpacity(0.96),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(children: [
                const Expanded(
                  child: Text('Chaînes',
                      style: TextStyle(
                          color: kText,
                          fontSize: 20,
                          fontWeight: FontWeight.w800)),
                ),
                Text('${widget.items.length}',
                    style: const TextStyle(color: kMuted)),
              ]),
            ),
            Expanded(
              child: FocusTraversalGroup(
                child: ListView.builder(
                  controller: _scroll,
                  itemExtent: _row,
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                  itemCount: widget.items.length,
                  itemBuilder: (_, i) {
                    final it = widget.items[i];
                    final cur = i == widget.current;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: StbFocus(
                        autofocus: cur,
                        onTap: () => widget.onPick(i),
                        borderRadius: BorderRadius.circular(14),
                        builder: (_, f) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: f
                                ? kAccent
                                : cur
                                    ? kPanelLight
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(children: [
                            SizedBox(
                              width: 34,
                              child: Text('${it.number ?? i + 1}',
                                  style: TextStyle(
                                      color: f ? kOnAccent : kMuted,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                            ),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                color: kPanelLight,
                                child: NetImage(
                                    url: it.logo, width: 56, height: 40),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(it.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: f ? kOnAccent : kText,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700)),
                            ),
                            if (cur)
                              Icon(Icons.play_arrow_rounded,
                                  color: f ? kOnAccent : kAccent),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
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
