import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const fallbackUserAgents = [
  'VLC/3.0.20 LibVLC/3.0.20',
  'Dalvik/2.1.0 (Linux; U; Android 13; SM-A536B Build/TP1A.220624.014)',
  'IPTVSmartersPlayer',
  'okhttp/4.12.0',
  'Lavf/60.16.100',
  'TiviMate/4.7.0 (Android 13)',
  'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
];

/// User agent sent to the IPTV server; set to the one that worked.
String userAgent = fallbackUserAgents.first;

final _client = http.Client();

class Storage {
  static Future<List<Playlist>> playlists() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('playlists');
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => Playlist.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> savePlaylists(List<Playlist> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        'playlists', jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  static Future<String?> activeId() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('active_playlist');
  }

  static Future<void> setActiveId(String? id) async {
    final p = await SharedPreferences.getInstance();
    if (id == null) {
      await p.remove('active_playlist');
    } else {
      await p.setString('active_playlist', id);
    }
  }

  static Future<Set<String>> favorites(String playlistId) async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList('fav:$playlistId') ?? const <String>[]).toSet();
  }

  static Future<void> setFavorites(String playlistId, Set<String> urls) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('fav:$playlistId', urls.toList());
  }

  static Future<File> _cacheFile(String id) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/playlist_$id.m3u');
  }

  static Future<String?> cached(String id) async {
    final f = await _cacheFile(id);
    if (!await f.exists()) return null;
    return f.readAsString();
  }

  static Future<void> deleteCache(String id) async {
    final f = await _cacheFile(id);
    if (await f.exists()) await f.delete();
  }

  /// GET a URL, trying several player user agents (many IPTV servers only
  /// answer well-known players). Returns the body as text.
  static Future<String> fetchText(Uri uri) async {
    final tried = <String>[];
    final agents = <String?>[userAgent, ...fallbackUserAgents, null];
    for (final ua in agents.toSet()) {
      try {
        final req = http.Request('GET', uri)
          ..followRedirects = true
          ..maxRedirects = 10;
        if (ua != null) req.headers['User-Agent'] = ua;
        req.headers['Accept'] = '*/*';
        final streamed =
            await _client.send(req).timeout(const Duration(seconds: 60));
        final r = await http.Response.fromStream(streamed)
            .timeout(const Duration(seconds: 180));
        if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
          if (ua != null) userAgent = ua;
          return utf8.decode(r.bodyBytes, allowMalformed: true);
        }
        tried.add('${r.statusCode}');
      } catch (_) {
        tried.add('X');
      }
    }
    throw AppException(
        'Le serveur IPTV a refusé la connexion (${tried.join('/')}).');
  }

  static Future<String> download(Playlist playlist) async {
    final Uri uri;
    try {
      uri = Uri.parse(playlist.url.trim());
    } catch (_) {
      throw AppException('Le lien de la playlist n\'est pas valide.');
    }
    final String text;
    try {
      text = await fetchText(uri);
    } on AppException catch (e) {
      final shown = playlist.url.length > 90
          ? '${playlist.url.substring(0, 90)}...'
          : playlist.url;
      throw AppException('${e.message}\nLien : $shown');
    }
    if (!text.contains('#EXTINF') && !text.contains('#EXTM3U')) {
      throw AppException('Ce lien ne contient pas une playlist M3U valide.');
    }
    await (await _cacheFile(playlist.id)).writeAsString(text);
    return text;
  }
}
