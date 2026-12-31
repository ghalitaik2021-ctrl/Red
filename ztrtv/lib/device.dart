import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'source.dart';
import 'stalker.dart';
import 'xtream.dart';

/// Same backend and website as ZTIPTV: the QR code / link opens the website
/// already filled with this device's MAC + hidden key, to edit portals remotely.
const supabaseUrl = 'https://jydjaztpyieaaunzmftk.supabase.co';
const supabaseKey = 'sb_publishable_pSz_ApDvvtrY5JbuAPFvlA_ZNjaEkf-';
const websiteUrl = 'https://smartztr.com/';

class Portal {
  final String name;
  final String url;
  final bool remote; // added from the website
  /// Optional password: needed to see the link, change or delete the list.
  final String pin;

  const Portal(
      {required this.name,
      required this.url,
      this.remote = false,
      this.pin = '',
      this.remoteLocked = false});

  /// Protected on the panel / website (the code itself never comes here).
  final bool remoteLocked;

  bool get locked => pin.isNotEmpty || remoteLocked;

  Map<String, dynamic> toJson() =>
      {
        'name': name,
        'url': url,
        if (pin.isNotEmpty) 'pin': pin,
        if (remoteLocked) 'locked': true,
      };
}

class Device {
  static SharedPreferences? _p;
  static Future<SharedPreferences> get _prefs async =>
      _p ??= await SharedPreferences.getInstance();

  /// Virtual address (02:5A:54:xx:xx:xx), created once per device.
  static const _channel = MethodChannel('zt/device');
  static String? _nativeId;

  /// Hardware-based ID from Android (Widevine / ANDROID_ID). Empty if none.
  static Future<String> nativeId() async {
    if (_nativeId != null) return _nativeId!;
    try {
      if (Platform.isWindows) {
        final r = await Process.run('reg', [
          'query',
          r'HKLM\SOFTWARE\Microsoft\Cryptography',
          '/v',
          'MachineGuid'
        ]);
        final m = RegExp(r'MachineGuid\s+REG_SZ\s+(\S+)').firstMatch('${r.stdout}');
        return _nativeId = m == null ? '' : 'win:${m.group(1)}';
      }
      if (Platform.isMacOS) {
        final r = await Process.run(
            '/usr/sbin/ioreg', ['-rd1', '-c', 'IOPlatformExpertDevice']);
        final m = RegExp(r'"IOPlatformUUID"\s*=\s*"([^"]+)"').firstMatch('${r.stdout}');
        return _nativeId = m == null ? '' : 'mac:${m.group(1)}';
      }
    } catch (_) {
      return _nativeId = '';
    }
    try {
      _nativeId = (await _channel.invokeMethod<String>('deviceId')) ?? '';
    } catch (_) {
      _nativeId = '';
    }
    return _nativeId!;
  }

  static List<int> _hash(String s) => sha256.convert(utf8.encode(s)).bytes;

  /// Virtual address (02:5A:54:xx:xx:xx). Computed from the device
  /// itself, so it stays the same after reinstalling the app.
  static Future<String> mac() async {
    final p = await _prefs;
    final id = await nativeId();
    String mac;
    if (id.isNotEmpty) {
      final h = _hash('ztrtv-mac:$id');
      mac = ['02', '5A', '54', ...h.take(3).map((b) => b.toRadixString(16).padLeft(2, '0'))]
          .join(':')
          .toUpperCase();
    } else {
      final saved = p.getString('stb_mac');
      if (saved != null) return saved;
      final r = Random.secure();
      final tail = List<int>.generate(3, (_) => r.nextInt(256));
      mac = ['02', '5A', '54', ...tail.map((b) => b.toRadixString(16).padLeft(2, '0'))]
          .join(':')
          .toUpperCase();
    }
    await p.setString('stb_mac', mac);
    return mac;
  }

  static Future<String> key() async {
    final p = await _prefs;
    final id = await nativeId();
    if (id.isNotEmpty) {
      final h = _hash('ztrtv-key:$id');
      final n = (h[0] << 24 | h[1] << 16 | h[2] << 8 | h[3]) % 900000;
      return (100000 + n).toString();
    }
    var key = p.getString('stb_key');
    if (key == null) {
      key = (100000 + Random.secure().nextInt(900000)).toString();
      await p.setString('stb_key', key);
    }
    return key;
  }

  /// Link (and QR code) to edit this device's portals from a phone or PC.
  static Future<String> editLink() async {
    final m = await mac();
    final page = isM3u ? 'liste-m3u' : 'portail';
    return '$websiteUrl$page?mac=${Uri.encodeComponent(m)}';
  }

  // ----- Portals -----

  static Future<List<Portal>> localPortals() async {
    final p = await _prefs;
    final raw = p.getString('portals_local');
    if (raw == null) return [];
    return _parse(jsonDecode(raw), remote: false);
  }

  static Future<void> saveLocalPortals(List<Portal> list) async {
    final p = await _prefs;
    await p.setString(
        'portals_local', jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  static Future<List<Portal>> cachedRemotePortals() async {
    final p = await _prefs;
    final raw = p.getString('portals_remote');
    if (raw == null) return [];
    return _parse(jsonDecode(raw), remote: true);
  }

  static List<Portal> _parse(dynamic raw, {required bool remote}) {
    if (raw is! List) return [];
    final out = <Portal>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final url = (e['url'] ?? '').toString().trim();
      if (url.isEmpty) continue;
      final name = (e['name'] ?? '').toString().trim();
      out.add(Portal(
          name: name.isEmpty ? 'Portail ${out.length + 1}' : name,
          url: url,
          remote: remote,
          pin: remote ? '' : (e['pin'] ?? '').toString(),
          remoteLocked: remote && e['locked'] == true));
    }
    return out;
  }

  /// Portals added on the website for this MAC (falls back to cache).
  static Future<List<dynamic>?> _rpc(String fn, Map<String, dynamic> body) async {
    try {
      final res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/$fn'),
            headers: {
              'apikey': supabaseKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final text = utf8.decode(res.bodyBytes);
        final j = text.isEmpty ? [] : jsonDecode(text);
        return j is List ? j : [];
      }
    } catch (_) {}
    return null;
  }

  /// Portals added remotely: by the admin / reseller panel (MAC only)
  /// and by the customer website (MAC + key). Falls back to the cache.
  static Future<List<Portal>> remotePortals() async {
    final m = await mac();
    final results = await Future.wait([
      _rpc('app_portals', {'p_app': remoteAppId, 'p_mac': m}),
      _rpc('device_playlists', {'p_mac': m, 'p_key': await key()}),
    ]);
    if (results.every((r) => r == null)) return cachedRemotePortals();
    final list = <Portal>[
      for (final r in results)
        if (r != null) ..._parse(r, remote: true),
    ];
    final p = await _prefs;
    await p.setString(
        'portals_remote', jsonEncode(list.map((e) => e.toJson()).toList()));
    return list;
  }


  static Future<List<Portal>> allPortals({bool refresh = true}) async {
    final remote = refresh ? await remotePortals() : await cachedRemotePortals();
    final local = await localPortals();
    final seen = <String>{};
    return [
      for (final p in [...remote, ...local])
        if (seen.add(Stalker.normalize(p.url))) p,
    ];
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

  /// Channels watched lately, newest first.
  static Future<List<String>> recentChannels(String portal) async =>
      (await _prefs).getStringList('recent_ch:$portal') ?? const <String>[];

  static Future<void> addRecentChannel(String portal, String id) async {
    final l = [id, ...(await recentChannels(portal)).where((e) => e != id)];
    await (await _prefs)
        .setStringList('recent_ch:$portal', l.take(30).toList());
  }

  static Future<String?> lastChannel(String portal) async =>
      (await _prefs).getString('last_ch:$portal');

  static Future<void> setLastChannel(String portal, String id) async =>
      (await _prefs).setString('last_ch:$portal', id);
}

/// The running session: active portal + connected client.
class Session {
  static Portal? portal;
  static Source? stb;

  /// Headers for video requests (MAG box for portals, VLC for M3U).
  static Map<String, String> get streamHeaders =>
      isM3u ? XtreamSource.streamHeaders : Stalker.streamHeaders;
  static String? error;

  /// Goes up each time a playlist is opened, so the tabs reload.
  static final revision = ValueNotifier<int>(0);
  static String? account;

  static Future<void> open(Portal p) async {
    stb?.dispose();
    portal = p;
    error = null;
    account = null;
    final Source client =
        isM3u ? XtreamSource(p.url) : Stalker(p.url, await Device.mac());
    stb = client;
    await Device.setActiveUrl(p.url);
    try {
      await client.connect();
      account = await client.accountInfo();
    } on StbException catch (e) {
      error = e.message;
    }
    revision.value++;
  }
}
