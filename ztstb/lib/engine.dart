import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;

import 'config.dart';
import 'video_quality.dart';

/// Audio or subtitle track.
class EngineTrack {
  final String id;
  final String label;
  final bool selected;
  const EngineTrack(this.id, this.label, this.selected);
}

/// What the player screen needs from a video engine.
abstract class VideoEngine {
  Duration get position;
  Duration get duration;
  bool get playing;
  bool get buffering;

  Stream<String> get onError;
  Stream<bool> get onCompleted;
  Stream<int?> get onHeight;
  Stream<bool> get onBuffering;
  Stream<Duration> get onDuration;
  Stream<Duration> get onPosition;
  Stream<bool> get onPlaying;

  Future<void> open(String url, Map<String, String> headers);
  Future<void> play();
  Future<void> pause();
  Future<void> playOrPause();
  Future<void> seek(Duration d);
  Future<void> setRate(double r);

  Future<(List<EngineTrack>, List<EngineTrack>)> tracks();
  Future<void> selectAudio(EngineTrack t);
  Future<void> selectSubtitle(EngineTrack? t);

  Widget view();
  Future<void> dispose();

  Future<void> stop();

  /// Smart ZTR M3U on Android: ExoPlayer (like most IPTV apps), with mpv
  /// taking over by itself when no picture comes out. Smart ZTR (portal),
  /// "Image améliorée" and the other modes keep mpv.
  static VideoEngine create({required bool live}) {
    if (!isM3u || !Platform.isAndroid) return MpvEngine(live: live);
    if (VideoQuality.decoder == 'texture') {
      return ExoEngine(live: live);
    }
    if (VideoQuality.decoder == 'auto' && !VideoQuality.enhanced) {
      return AutoEngine(live: live);
    }
    return MpvEngine(live: live);
  }
}

String _trackLabel(String id, String? title, String? lang) {
  final parts = [
    if (title != null && title.isNotEmpty) title,
    if (lang != null && lang.isNotEmpty && lang != 'und') lang.toUpperCase(),
  ];
  return parts.isEmpty ? 'Piste $id' : parts.join(' · ');
}

// ---------------------------------------------------------------------------
// mpv (media_kit): the engine used until now.
// ---------------------------------------------------------------------------
class MpvEngine extends VideoEngine {
  final bool live;
  late final mk.Player _p = mk.Player();
  late final mkv.VideoController _c =
      mkv.VideoController(_p,
          configuration: software
              ? const mkv.VideoControllerConfiguration(vo: 'gpu', hwdec: 'no')
              : VideoQuality.controllerConfig);

  /// Decode without the TV's video chip (when it gives no picture).
  final bool software;

  MpvEngine({required this.live, this.software = false}) {
    VideoQuality.apply(_p, live: live);
  }

  @override
  Duration get position => _p.state.position;
  @override
  Duration get duration => _p.state.duration;
  @override
  bool get playing => _p.state.playing;
  @override
  bool get buffering => _p.state.buffering;
  @override
  Stream<String> get onError => _p.stream.error;
  @override
  Stream<bool> get onCompleted => _p.stream.completed;
  @override
  Stream<int?> get onHeight => _p.stream.height;
  @override
  Stream<bool> get onBuffering => _p.stream.buffering;
  @override
  Stream<Duration> get onDuration => _p.stream.duration;
  @override
  Stream<Duration> get onPosition => _p.stream.position;
  @override
  Stream<bool> get onPlaying => _p.stream.playing;

  @override
  Future<void> open(String url, Map<String, String> headers) =>
      _p.open(mk.Media(url, httpHeaders: headers));
  @override
  Future<void> play() => _p.play();
  @override
  Future<void> pause() => _p.pause();
  @override
  Future<void> stop() => _p.stop();
  @override
  Future<void> playOrPause() => _p.playOrPause();
  @override
  Future<void> seek(Duration d) => _p.seek(d);
  @override
  Future<void> setRate(double r) => _p.setRate(r);

  @override
  Future<(List<EngineTrack>, List<EngineTrack>)> tracks() async {
    final t = _p.state.tracks;
    final cur = _p.state.track;
    return (
      [
        for (final a in t.audio.where((a) => a.id != 'no' && a.id != 'auto'))
          EngineTrack(a.id, _trackLabel(a.id, a.title, a.language),
              a == cur.audio),
      ],
      [
        for (final s in t.subtitle.where((s) => s.id != 'auto'))
          EngineTrack(
              s.id,
              s.id == 'no'
                  ? 'Désactivés'
                  : _trackLabel(s.id, s.title, s.language),
              s == cur.subtitle),
      ],
    );
  }

  @override
  Future<void> selectAudio(EngineTrack t) async {
    final a = _p.state.tracks.audio.where((e) => e.id == t.id);
    if (a.isNotEmpty) await _p.setAudioTrack(a.first);
  }

  @override
  Future<void> selectSubtitle(EngineTrack? t) async {
    if (t == null) return _p.setSubtitleTrack(mk.SubtitleTrack.no());
    final s = _p.state.tracks.subtitle.where((e) => e.id == t.id);
    if (s.isNotEmpty) await _p.setSubtitleTrack(s.first);
  }

  @override
  Widget view() =>
      mkv.Video(controller: _c, controls: mkv.NoVideoControls);

  @override
  Future<void> dispose() => _p.dispose();
}

// ---------------------------------------------------------------------------
// ExoPlayer (Android's own player, native side in ZtExo.kt).
// ---------------------------------------------------------------------------
class ExoEngine extends VideoEngine {
  static const _ch = MethodChannel('zt/exo');
  final bool live;

  /// Picture drawn straight on the screen by the TV (SurfaceView) instead of
  /// going through a Flutter texture.
  final bool surface;
  int? _id;
  int? _texture;
  late final Future<void> _ready = _create();
  StreamSubscription? _events;
  bool _disposed = false;

  Duration _pos = Duration.zero, _dur = Duration.zero;
  bool _playing = false, _buffering = false, _ended = false;
  int _w = 0, _h = 0;
  bool _firstFrame = false;

  final _error = StreamController<String>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _height = StreamController<int?>.broadcast();
  final _bufferingC = StreamController<bool>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _playingC = StreamController<bool>.broadcast();

  /// Subtitle text shown over the picture.
  final cues = ValueNotifier<String>('');

  /// Size of the picture, to keep its shape.
  final size = ValueNotifier<Size>(Size.zero);

  /// True once a picture came out (or sound, when there is no picture track).
  bool get started => _firstFrame;

  /// A picture was really drawn.
  bool hasFrame = false;

  ExoEngine({required this.live, this.surface = false});

  Future<void> _create() async {
    final r = await _ch.invokeMapMethod<String, dynamic>(
        'create', {'live': live, 'surface': surface});
    _id = r!['id'] as int;
    _texture = r['texture'] as int?;
    if (_disposed) {
      await _ch.invokeMethod('dispose', {'id': _id});
      return;
    }
    _events = EventChannel('zt/exo/$_id')
        .receiveBroadcastStream()
        .listen(_onEvent, onError: (_) {});
  }

  void _onEvent(dynamic e) {
    if (e is! Map) return;
    final err = e['error'];
    if (err != null) {
      _error.add(err.toString());
      return;
    }
    if (e.containsKey('cues')) {
      cues.value = (e['cues'] ?? '').toString();
      return;
    }
    final pos = Duration(milliseconds: (e['pos'] as num?)?.toInt() ?? 0);
    final dur = Duration(milliseconds: (e['dur'] as num?)?.toInt() ?? 0);
    final playing = e['playing'] == true;
    final buffering = e['buffering'] == true;
    final ended = e['ended'] == true;
    final w = (e['w'] as num?)?.toInt() ?? 0;
    final h = (e['h'] as num?)?.toInt() ?? 0;
    hasFrame = e['frame'] == true;
    if (e['frame'] == true ||
        (e['video'] != true && playing && pos > Duration.zero)) {
      _firstFrame = true;
    }
    if (pos != _pos) _position.add(_pos = pos);
    if (dur != _dur) _duration.add(_dur = dur);
    if (playing != _playing) _playingC.add(_playing = playing);
    if (buffering != _buffering) _bufferingC.add(_buffering = buffering);
    if (ended != _ended) _completed.add(_ended = ended);
    if (w != _w || h != _h) {
      _w = w;
      _h = h;
      _height.add(h);
      size.value = Size(w.toDouble(), h.toDouble());
    }
  }

  Future<void> _call(String m, [Map<String, dynamic>? a]) async {
    await _ready;
    if (_disposed || _id == null) return;
    try {
      await _ch.invokeMethod(m, {'id': _id, ...?a});
    } catch (_) {}
  }

  @override
  Duration get position => _pos;
  @override
  Duration get duration => _dur;
  @override
  bool get playing => _playing;
  @override
  bool get buffering => _buffering;
  @override
  Stream<String> get onError => _error.stream;
  @override
  Stream<bool> get onCompleted => _completed.stream;
  @override
  Stream<int?> get onHeight => _height.stream;
  @override
  Stream<bool> get onBuffering => _bufferingC.stream;
  @override
  Stream<Duration> get onDuration => _duration.stream;
  @override
  Stream<Duration> get onPosition => _position.stream;
  @override
  Stream<bool> get onPlaying => _playingC.stream;

  @override
  Future<void> open(String url, Map<String, String> headers) {
    _firstFrame = false;
    _ended = false;
    cues.value = '';
    return _call('open', {'url': url, 'headers': headers, 'live': live});
  }

  @override
  Future<void> play() => _call('play');
  @override
  Future<void> pause() => _call('pause');
  @override
  Future<void> stop() => _call('stop');
  @override
  Future<void> playOrPause() => _playing ? pause() : play();
  @override
  Future<void> seek(Duration d) => _call('seek', {'ms': d.inMilliseconds});
  @override
  Future<void> setRate(double r) => _call('rate', {'rate': r});

  @override
  Future<(List<EngineTrack>, List<EngineTrack>)> tracks() async {
    await _ready;
    final r = await _ch.invokeListMethod<dynamic>('tracks', {'id': _id});
    final audio = <EngineTrack>[], subs = <EngineTrack>[];
    var anySub = false;
    for (final t in r ?? const []) {
      final m = t as Map;
      final tr = EngineTrack('${m['g']}:${m['i']}',
          _trackLabel('${m['n']}', m['label'] as String?, m['lang'] as String?),
          m['selected'] == true);
      if (m['type'] == 'audio') {
        audio.add(tr);
      } else {
        subs.add(tr);
        anySub |= tr.selected;
      }
    }
    if (subs.isNotEmpty) {
      subs.insert(0, EngineTrack('off', 'Désactivés', !anySub));
    }
    return (audio, subs);
  }

  Future<void> _select(String type, EngineTrack t) {
    final p = t.id.split(':');
    return _call('select', {
      'type': type,
      'g': int.parse(p[0]),
      'i': int.parse(p[1]),
    });
  }

  @override
  Future<void> selectAudio(EngineTrack t) => _select('audio', t);

  @override
  Future<void> selectSubtitle(EngineTrack? t) {
    if (t == null || t.id == 'off') {
      cues.value = '';
      return _call('textOff');
    }
    return _select('text', t);
  }

  @override
  Widget view() => _ExoView(engine: this);

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _events?.cancel();
    if (_id != null) {
      try {
        await _ch.invokeMethod('dispose', {'id': _id});
      } catch (_) {}
    }
    for (final c in [
      _error,
      _completed,
      _height,
      _bufferingC,
      _duration,
      _position,
      _playingC
    ]) {
      await c.close();
    }
  }
}

class _ExoView extends StatelessWidget {
  final ExoEngine engine;
  const _ExoView({required this.engine});

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: engine._ready,
        builder: (_, s) {
          final t = engine._texture;
          final id = engine._id;
          if (id == null || (t == null && !engine.surface)) return const ColoredBox(color: Colors.black);
          return ColoredBox(
            color: Colors.black,
            child: Stack(children: [
              Center(
                child: ValueListenableBuilder<Size>(
                  valueListenable: engine.size,
                  builder: (_, sz, __) => engine.surface
                      ? AspectRatio(
                          aspectRatio:
                              sz.isEmpty ? 16 / 9 : sz.width / sz.height,
                          child: _ExoSurface(id: id))
                      : sz.isEmpty
                      ? const SizedBox.shrink()
                      : AspectRatio(
                          aspectRatio: sz.width / sz.height,
                          child: Texture(textureId: t!)),
                ),
              ),
              Positioned(
                left: 40,
                right: 40,
                bottom: 36,
                child: ValueListenableBuilder<String>(
                  valueListenable: engine.cues,
                  builder: (_, c, __) => c.isEmpty
                      ? const SizedBox.shrink()
                      : Text(c,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            shadows: [
                              Shadow(blurRadius: 4, color: Colors.black),
                              Shadow(
                                  blurRadius: 2,
                                  offset: Offset(1, 1),
                                  color: Colors.black),
                            ],
                          )),
                ),
              ),
            ]),
          );
        },
      );
}

/// Real Android SurfaceView inside the Flutter screen (hybrid composition).
class _ExoSurface extends StatelessWidget {
  final int id;
  const _ExoSurface({required this.id});

  @override
  Widget build(BuildContext context) => ExcludeFocus(
        child: IgnorePointer(
          child: PlatformViewLink(
            viewType: 'zt/exo_view',
            surfaceFactory: (_, c) => AndroidViewSurface(
              controller: c as AndroidViewController,
              gestureRecognizers: const {},
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            ),
            onCreatePlatformView: (p) =>
                PlatformViewsService.initExpensiveAndroidView(
              id: p.id,
              viewType: 'zt/exo_view',
              layoutDirection: TextDirection.ltr,
              creationParams: id,
              creationParamsCodec: const StandardMessageCodec(),
            )
                  ..addOnPlatformViewCreatedListener(p.onPlatformViewCreated)
                  ..create(),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// ExoPlayer first; if a link does not start with it, mpv takes over.
// ---------------------------------------------------------------------------
class AutoEngine extends VideoEngine {
  final bool live;

  /// Known during this session: ExoPlayer showed a picture on this device /
  /// gave sound without picture.
  static bool _exoOk = false, _exoNoPicture = false;

  late VideoEngine _e = _exoNoPicture && !_exoOk
      ? MpvEngine(live: live, software: true)
      : ExoEngine(live: live, surface: VideoQuality.isTv);
  final _inner = ValueNotifier<VideoEngine?>(null);
  final _subs = <StreamSubscription>[];
  String? _url;
  bool _disposed = false;
  Map<String, String> _headers = const {};
  late bool _switched = _e is MpvEngine;

  final _error = StreamController<String>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _height = StreamController<int?>.broadcast();
  final _bufferingC = StreamController<bool>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _playingC = StreamController<bool>.broadcast();

  AutoEngine({required this.live}) {
    _wire();
  }

  void _wire() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs
      ..clear()
      ..add(_e.onError.listen(_onError))
      ..add(_e.onCompleted.listen(_completed.add))
      ..add(_e.onHeight.listen(_height.add))
      ..add(_e.onBuffering.listen(_bufferingC.add))
      ..add(_e.onDuration.listen(_duration.add))
      ..add(_e.onPosition.listen((p) {
        final x = _e;
        if (x is ExoEngine && x.hasFrame) _exoOk = true;
        _position.add(p);
      }))
      ..add(_e.onPlaying.listen(_playingC.add));
    _inner.value = _e;
  }

  /// A link ExoPlayer cannot read at all: hand it to mpv once.
  Future<void> _onError(String msg) async {
    final e = _e;
    if (!_switched && e is ExoEngine && !e.started && _url != null) {
      _switched = true;
      final old = _e;
      final at = old.position;
      // Sound but no picture: the TV's video chip is the problem, so mpv
      // decodes by itself. Other errors: mpv the usual way.
      final noPicture = msg.startsWith('NO_VIDEO');
      if (noPicture) _exoNoPicture = true;
      final mpv = MpvEngine(live: live, software: noPicture);
      _e = mpv;
      _wire();
      await old.dispose();
      if (_disposed) return;
      await mpv.open(_url!, _headers);
      if (!live && at > const Duration(seconds: 15)) {
        try {
          if (mpv.duration == Duration.zero) {
            await mpv.onDuration
                .firstWhere((d) => d > Duration.zero)
                .timeout(const Duration(seconds: 20));
          }
          if (!_disposed) await mpv.seek(at);
        } catch (_) {}
      }
      return;
    }
    if (!_disposed) _error.add(msg);
  }

  @override
  Duration get position => _e.position;
  @override
  Duration get duration => _e.duration;
  @override
  bool get playing => _e.playing;
  @override
  bool get buffering => _e.buffering;
  @override
  Stream<String> get onError => _error.stream;
  @override
  Stream<bool> get onCompleted => _completed.stream;
  @override
  Stream<int?> get onHeight => _height.stream;
  @override
  Stream<bool> get onBuffering => _bufferingC.stream;
  @override
  Stream<Duration> get onDuration => _duration.stream;
  @override
  Stream<Duration> get onPosition => _position.stream;
  @override
  Stream<bool> get onPlaying => _playingC.stream;

  @override
  Future<void> open(String url, Map<String, String> headers) async {
    // Only one channel had a problem: give ExoPlayer the next one.
    if (_switched && _exoOk && url != _url) {
      _switched = false;
      final old = _e;
      _e = ExoEngine(live: live, surface: VideoQuality.isTv);
      _wire();
      await old.dispose();
      if (_disposed) return;
    }
    _url = url;
    _headers = headers;
    return _e.open(url, headers);
  }

  @override
  Future<void> play() => _e.play();
  @override
  Future<void> pause() => _e.pause();
  @override
  Future<void> stop() => _e.stop();
  @override
  Future<void> playOrPause() => _e.playOrPause();
  @override
  Future<void> seek(Duration d) => _e.seek(d);
  @override
  Future<void> setRate(double r) => _e.setRate(r);
  @override
  Future<(List<EngineTrack>, List<EngineTrack>)> tracks() => _e.tracks();
  @override
  Future<void> selectAudio(EngineTrack t) => _e.selectAudio(t);
  @override
  Future<void> selectSubtitle(EngineTrack? t) => _e.selectSubtitle(t);

  @override
  Widget view() => ValueListenableBuilder<VideoEngine?>(
        valueListenable: _inner,
        builder: (_, e, __) => e == null
            ? const ColoredBox(color: Colors.black)
            : KeyedSubtree(key: ObjectKey(e), child: e.view()),
      );

  @override
  Future<void> dispose() async {
    _disposed = true;
    for (final s in _subs) {
      await s.cancel();
    }
    await _e.dispose();
    for (final c in [
      _error,
      _completed,
      _height,
      _bufferingC,
      _duration,
      _position,
      _playingC
    ]) {
      await c.close();
    }
  }
}
