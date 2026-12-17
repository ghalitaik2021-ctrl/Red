import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'widgets/stb.dart';

/// When a newer version is published, the app says so and opens the download
/// link. Installed over the current one, settings, MAC and lists are kept.
class Updater {
  /// Build number given by the build server (--dart-define=BUILD=…).
  static const int build = int.fromEnvironment('BUILD');
  static const _channel = MethodChannel('zt/update');
  static const _base = 'https://github.com/ghalitaik2021-ctrl/Red/releases/download/';
  static const _tag = 'ztrtv-apk';
  static const _apk = 'ZTR-TV.apk';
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
            'Une nouvelle version est prête. Téléchargez-la et installez-la par-dessus : '
            'vos listes, votre MAC et votre abonnement sont conservés.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Plus tard')),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Télécharger')),
        ],
      ),
    );
    if (ok == true && context.mounted) await run(context);
  }

  /// Opens the download link in the browser. The app never installs anything
  /// itself, so it does not need the "install packages" permission.
  static Future<void> run(BuildContext context) async {
    const url = '$_base$_tag/$_apk';
    var opened = false;
    try {
      opened = await _channel.invokeMethod<bool>('open', {'url': url}) ?? false;
    } catch (_) {}
    if (opened || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Mise à jour'),
        content: const SelectableText(
            'Téléchargez la nouvelle version avec ce lien :\n\n$url'),
        actions: [
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(c),
              child: const Text('OK')),
        ],
      ),
    );
  }
}
