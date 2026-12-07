import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'stalker.dart';

class Portal {
  final String name;
  final String url;
  const Portal({required this.name, required this.url});

  Map<String, dynamic> toJson() => {'name': name, 'url': url};
}

class Device {
  static SharedPreferences? _p;
  static Future<SharedPreferences> get _prefs async =>
      _p ??= await SharedPreferences.getInstance();

  /// Virtual MAG address (00:1A:79:xx:xx:xx), created once per device.
  static Future<String> mac() async {
    final p = await _prefs;
    var mac = p.getString('stb_mac');
    if (mac == null) {
      final r = Random.secure();
      final tail = List<int>.generate(3, (_) => r.nextInt(256));
      mac = ['00', '1A', '79', ...tail.map((b) => b.toRadixString(16).padLeft(2, '0'))]
          .join(':')
          .toUpperCase();
      await p.setString('stb_mac', mac);
    }
    return mac;
  }

  // ----- Portals -----

  static Future<List<Portal>> localPortals() async {
    final p = await _prefs;
    final raw = p.getString('portals_local');
    if (raw == null) return [];
    return _parse(jsonDecode(raw));
  }

  static Future<void> saveLocalPortals(List<Portal> list) async {
    final p = await _prefs;
    await p.setString(
        'portals_local', jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  static List<Portal> _parse(dynamic raw) {
    if (raw is! List) return [];
    final out = <Portal>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final url = (e['url'] ?? '').toString().trim();
      if (url.isEmpty) continue;
      final name = (e['name'] ?? '').toString().trim();
      out.add(Portal(
          name: name.isEmpty ? 'Portail ${out.length + 1}' : name, url: url));
    }
    return out;
  }

  static Future<String?> activeUrl() async =>
      (await _prefs).getString('portal_active');

  static Future<void> setActiveUrl(String url) async =>
      (await _prefs).setString('portal_active', url);

  // ----- Favorites (per portal) -----

  static Future<Set<String>> favorites(String portal) async =>
      ((await _prefs).getStringList('fav:$portal') ?? const <String>[]).toSet();

  static Future<void> setFavorites(String portal, Set<String> ids) async =>
      (await _prefs).setStringList('fav:$portal', ids.toList());

  static Future<String?> lastChannel(String portal) async =>
      (await _prefs).getString('last_ch:$portal');

  static Future<void> setLastChannel(String portal, String id) async =>
      (await _prefs).setString('last_ch:$portal', id);
}

/// The running session: active portal + connected client.
class Session {
  static Portal? portal;
  static Stalker? stb;
  static String? error;
  static String? account;

  static Future<void> open(Portal p) async {
    stb?.dispose();
    portal = p;
    error = null;
    account = null;
    final client = Stalker(p.url, await Device.mac());
    stb = client;
    await Device.setActiveUrl(p.url);
    try {
      await client.connect();
      account = await client.accountInfo();
    } on StbException catch (e) {
      error = e.message;
    }
  }
}
