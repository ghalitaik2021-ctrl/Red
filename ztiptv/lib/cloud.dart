import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Supabase project used to link devices (MAC) to playlists.
const supabaseUrl = 'https://jydjaztpyieaaunzmftk.supabase.co';
const supabaseKey = 'sb_publishable_pSz_ApDvvtrY5JbuAPFvlA_ZNjaEkf-';

/// Website where customers add their playlist with their MAC + Device Key.
const websiteUrl = 'https://ghalitaik2021-ctrl.github.io/Red/';
const websiteLabel = 'ghalitaik2021-ctrl.github.io/Red';

class DeviceRecord {
  final String mac;
  final List<Playlist> playlists;
  final String note;
  final bool active;
  final DateTime? lastSeen;

  DeviceRecord({
    required this.mac,
    required this.playlists,
    required this.note,
    required this.active,
    this.lastSeen,
  });

  factory DeviceRecord.fromJson(Map<String, dynamic> j) => DeviceRecord(
        mac: j['mac'] as String,
        playlists: Cloud.parsePlaylists(j['playlists']),
        note: (j['note'] as String?) ?? '',
        active: (j['active'] as bool?) ?? true,
        lastSeen: DateTime.tryParse((j['last_seen'] as String?) ?? ''),
      );
}

class Cloud {
  static const _channel = MethodChannel('zt/device');
  static String? _nativeId;

  /// Hardware-based ID from Android (Widevine / ANDROID_ID). Empty if none.
  static Future<String> nativeId() async {
    if (_nativeId != null) return _nativeId!;
    try {
      _nativeId = (await _channel.invokeMethod<String>('deviceId')) ?? '';
    } catch (_) {
      _nativeId = '';
    }
    return _nativeId!;
  }

  /// 8 bytes from a string (FNV-1a 64-bit).
  static List<int> _hash8(String s) {
    var h = 0xcbf29ce484222325;
    for (final c in utf8.encode(s)) {
      h ^= c;
      h *= 0x100000001b3;
    }
    return [for (var i = 0; i < 8; i++) (h >> (8 * i)) & 0xFF];
  }

  /// The device "MAC address". Computed from the device itself (Android),
  /// so it stays the same after reinstalling the app.
  static Future<String> deviceMac() async {
    final p = await SharedPreferences.getInstance();
    final id = await nativeId();
    List<int> bytes;
    if (id.isNotEmpty) {
      final a = _hash8('ztiptv-mac:$id');
      bytes = a.sublist(0, 6);
    } else {
      final saved = p.getString('device_mac');
      if (saved != null) return saved;
      final r = Random.secure();
      bytes = List<int>.generate(6, (_) => r.nextInt(256));
    }
    bytes[0] = (bytes[0] & 0xFE) | 0x02; // locally administered address
    final mac = bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(':')
        .toUpperCase();
    await p.setString('device_mac', mac);
    return mac;
  }

  /// 6-digit key shown next to the MAC; required on the website.
  static Future<String> deviceKey() async {
    final p = await SharedPreferences.getInstance();
    final id = await nativeId();
    if (id.isNotEmpty) {
      final a = _hash8('ztiptv-key:$id');
      final n = (a[0] << 16 | a[1] << 8 | a[2]) % 900000;
      return (100000 + n).toString();
    }
    var key = p.getString('device_key');
    if (key == null) {
      key = (100000 + Random.secure().nextInt(900000)).toString();
      await p.setString('device_key', key);
    }
    return key;
  }

  static String _stableId(String s) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(s)) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return 'srv_${h.toRadixString(16)}';
  }

  static List<Playlist> parsePlaylists(dynamic raw) {
    if (raw is! List) return [];
    final out = <Playlist>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final url = (e['url'] ?? '').toString().trim();
      if (url.isEmpty) continue;
      final name = (e['name'] ?? '').toString().trim();
      out.add(Playlist(
          id: _stableId(url),
          name: name.isEmpty ? 'Playlist ${out.length + 1}' : name,
          url: url));
    }
    return out;
  }

  static Future<dynamic> _rpc(String fn, Map<String, dynamic> body) async {
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/$fn'),
            headers: {
              'apikey': supabaseKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw AppException('Pas de connexion au serveur. Vérifiez Internet.');
    }
    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return text.isEmpty ? null : jsonDecode(text);
    }
    String msg = 'Erreur serveur (${res.statusCode})';
    try {
      final j = jsonDecode(text);
      if (j is Map && j['message'] != null) msg = j['message'].toString();
    } catch (_) {}
    throw AppException(msg);
  }

  static Future<List<Playlist>> devicePlaylists() async {
    final mac = await deviceMac();
    final key = await deviceKey();
    return parsePlaylists(
        await _rpc('device_playlists', {'p_mac': mac, 'p_key': key}));
  }

  static Future<List<DeviceRecord>> adminList(String password) async {
    final r = await _rpc('admin_list', {'p_password': password});
    if (r is! List) return [];
    return r
        .whereType<Map>()
        .map((e) => DeviceRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<void> adminSave(
    String password, {
    required String mac,
    required List<Playlist> playlists,
    required String note,
    required bool active,
  }) =>
      _rpc('admin_save', {
        'p_password': password,
        'p_mac': mac,
        'p_playlists': [
          for (final p in playlists) {'name': p.name, 'url': p.url}
        ],
        'p_note': note,
        'p_active': active,
      });

  static Future<void> adminDelete(String password, String mac) =>
      _rpc('admin_delete', {'p_password': password, 'p_mac': mac});
}
