import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Image quality options for the player.
class VideoQuality {
  /// "Image améliorée": better scaling, less banding. Uses more power.
  static bool enhanced = false;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    enhanced = p.getBool('hq_video') ?? false;
  }

  static Future<void> setEnhanced(bool v) async {
    enhanced = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('hq_video', v);
  }

  static VideoControllerConfiguration get controllerConfig => enhanced
      // GPU output so the quality filters below can work.
      ? VideoControllerConfiguration(
          vo: 'gpu',
          hwdec: Platform.isAndroid ? 'mediacodec-copy' : 'auto-copy')
      : const VideoControllerConfiguration();

  /// Bigger buffer (fewer freezes) + optional picture enhancement.
  static Future<void> apply(Player player, {bool live = true}) async {
    // Live channels: a bit more buffer against weak connections.
    // Films: keep mpv's defaults (they worked well).
    final props = <String, String>{
      if (live) 'cache': 'yes',
      if (live) 'demuxer-max-bytes': '64MiB',
      if (live) 'demuxer-readahead-secs': '10',
      'hls-bitrate': 'max',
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
