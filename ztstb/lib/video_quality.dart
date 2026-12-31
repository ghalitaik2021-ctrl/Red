import 'dart:io';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

/// Image quality options for the player.
class VideoQuality {
  /// "Image améliorée": better scaling, less banding. Uses more power.
  static bool enhanced = false;

  /// How the picture is decoded (Smart ZTR M3U on Android). See engine.dart.
  /// 'auto' ExoPlayer with automatic fallback (on a TV it draws straight on
  /// the screen), 'texture' ExoPlayer inside the app's picture, 'copy' mpv + TV chip, 'sw' decoded by the app.
  static String decoder = 'auto';
  static const decoders = [
    ('auto', 'Recommandé'),
    ('texture', 'Mode 2'),
    ('copy', 'Mode 3'),
    ('sw', 'Logiciel'),
  ];

  /// TV or box without touch screen.
  static bool isTv = false;

  static Future<void> setDecoder(String v) async {
    decoder = v;
    final p = await SharedPreferences.getInstance();
    await p.setString('decoder', v);
  }

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    enhanced = p.getBool('hq_video') ?? false;
    if (isM3u && Platform.isAndroid) {
      decoder = p.getString('decoder') ?? 'auto';
      try {
        isTv = await const MethodChannel('zt/exo').invokeMethod<bool>('isTv') ??
            false;
      } catch (_) {}
    }
  }

  static Future<void> setEnhanced(bool v) async {
    enhanced = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('hq_video', v);
  }

  static VideoControllerConfiguration get controllerConfig => decoder == 'sw'
      ? const VideoControllerConfiguration(vo: 'gpu', hwdec: 'no')
      : enhanced || decoder == 'copy'
      // GPU output so the quality filters below can work.
      ? VideoControllerConfiguration(
          vo: 'gpu',
          hwdec: Platform.isAndroid ? 'mediacodec-copy' : 'auto-copy')
      : const VideoControllerConfiguration();

  /// Bigger buffer (fewer freezes) + optional picture enhancement.
  static Future<void> apply(Player player, {bool live = true}) async {
    final props = <String, String>{
      // When the server drops the connection for a moment, FFmpeg reconnects
      // by itself in the background: the picture keeps going instead of
      // cutting. Live streams also reconnect when the server "ends" them.
      'stream-lavf-o': [
        'reconnect=1',
        'reconnect_streamed=1',
        'reconnect_on_network_error=1',
        'reconnect_delay_max=4',
        if (live) 'reconnect_at_eof=1',
      ].join(','),
      'network-timeout': '15',
      'hls-bitrate': 'max',
      if (live) ...{
        // Keep ~20 s of picture ahead so short slowdowns are not seen.
        'cache': 'yes',
        'cache-secs': '20',
        'demuxer-max-bytes': '96MiB',
        'demuxer-max-back-bytes': '16MiB',
        'demuxer-readahead-secs': '20',
        // If the buffer runs out, wait for 3 s of picture before playing
        // again (one short pause instead of many small freezes).
        'cache-pause': 'yes',
        'cache-pause-wait': '3',
        'cache-pause-initial': 'no',
      },
    };
    if (enhanced) {
      props.addAll({
        'scale': 'ewa_lanczossharp',
        'cscale': 'ewa_lanczossharp',
        'dscale': 'mitchell',
        'sigmoid-upscaling': 'yes',
        'correct-downscaling': 'yes',
        'deband': 'yes',
        'deband-iterations': '2',
        'deband-threshold': '35',
      });
    }
    final platform = player.platform;
    for (final e in props.entries) {
      try {
        await (platform as dynamic).setProperty(e.key, e.value);
      } catch (_) {}
    }
  }
}
