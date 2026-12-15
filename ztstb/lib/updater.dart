import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'config.dart';
import 'widgets/stb.dart';

/// In-app update: when a newer version is published, the app offers it,
/// downloads it and installs it over the current one (settings, MAC and
/// portals are kept). Android only.
class Updater {
  /// Build number given by the build server (--dart-define=BUILD=…).
  static const int build = int.fromEnvironment('BUILD');
  static const _channel = MethodChannel('zt/update');
  static const _base = 'https://github.com/ghalitaik2021-ctrl/Red/releases/download/';
  static String get _tag => isM3u ? 'smartztr-m3u-apk' : 'smartztr-apk';
  static String get _apk => isM3u ? 'SmartZTR-M3U.apk' : 'SmartZTR.apk';
  static bool _checked = false;

  /// Checks once per launch, quietly. Shows a dialog only when needed.
  static Future<void> check(BuildContext context) async {
    if (_checked || !Platform.isAndroid || build == 0) return;
    _checked = true;
    int latest;
    try {
      final r = await http
          .get(Uri.parse('$_base$_tag/version.txt'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      latest = int.tryParse(r.body.trim()) ?? 0;
    } catch (_) {
      return;
    }
    if (latest <= build || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Mise à jour disponible'),
        content: const Text(
            'Une nouvelle version est prête. Elle s\'installe par-dessus : '
            'vos listes, votre MAC et votre abonnement sont conservés.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Plus tard')),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Mettre à jour')),
        ],
      ),
    );
    if (ok == true && context.mounted) await run(context);
  }

  /// Downloads the APK with a progress bar, then asks Android to install it.
  static Future<void> run(BuildContext context) async {
    final progress = ValueNotifier<double?>(null);
    final status = ValueNotifier<String>('Téléchargement…');
    var cancelled = false;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Mise à jour'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<String>(
              valueListenable: status, builder: (_, s, __) => Text(s)),
          const SizedBox(height: 14),
          ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, v, __) =>
                  LinearProgressIndicator(value: v, color: kAccent)),
        ]),
        actions: [
          TextButton(
              autofocus: true,
              onPressed: () {
                cancelled = true;
                Navigator.pop(c);
              },
              child: const Text('Annuler')),
        ],
      ),
    ));
    void close() {
      if (!cancelled && context.mounted) Navigator.of(context).pop();
      cancelled = true;
    }

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/update.apk');
      final client = http.Client();
      try {
        final res = await client
            .send(http.Request('GET', Uri.parse('$_base$_tag/$_apk')))
            .timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) throw 'Erreur ${res.statusCode}';
        final total = res.contentLength ?? 0;
        final sink = file.openWrite();
        var got = 0;
        await for (final chunk in res.stream) {
          if (cancelled) break;
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) progress.value = got / total;
          status.value =
              'Téléchargement… ${(got / 1048576).toStringAsFixed(1)} Mo';
        }
        await sink.close();
      } finally {
        client.close();
      }
      if (cancelled) return;
      status.value = 'Installation…';
      progress.value = null;
      final allowed = await _channel.invokeMethod<bool>('canInstall') ?? true;
      if (!allowed) {
        close();
        if (!context.mounted) return;
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            backgroundColor: kPanel,
            title: const Text('Autorisation nécessaire'),
            content: const Text(
                'Autorisez cette application à installer des mises à jour '
                '(« Autoriser cette source »), puis revenez et choisissez '
                'à nouveau « Mettre à jour ».'),
            actions: [
              FilledButton(
                  autofocus: true,
                  onPressed: () {
                    Navigator.pop(c);
                    _channel.invokeMethod('openInstallSettings');
                  },
                  child: const Text('Ouvrir les paramètres')),
            ],
          ),
        );
        _checked = false; // offer it again when the app comes back
        return;
      }
      await _channel.invokeMethod('install', {'path': file.path});
      close();
    } catch (e) {
      close();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Mise à jour impossible : $e. Réessayez plus tard.')));
      }
    }
  }
}
