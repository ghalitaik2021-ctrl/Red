import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const fallbackUserAgents = [
  'VLC/3.0.20 LibVLC/3.0.20',
  'IPTVSmartersPlayer',
  'okhttp/4.12.0',
  'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
];

/// User agent sent to the IPTV server; set to the one that worked.
String userAgent = fallbackUserAgents.first;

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

  static Future<String> download(Playlist playlist) async {
    final Uri uri;
    try {
      uri = Uri.parse(playlist.url.trim());
    } catch (_) {
      throw AppException('Le lien de la playlist n\'est pas valide.');
    }
    // Many IPTV servers only answer well-known players, so try several.
    http.Response? res;
    int? lastStatus;
    for (final ua in fallbackUserAgents) {
      try {
        final r = await http
            .get(uri, headers: {'User-Agent': ua, 'Accept': '*/*'})
            .timeout(const Duration(seconds: 90));
        if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
          res = r;
          userAgent = ua;
          break;
        }
        lastStatus = r.statusCode;
      } catch (_) {
        // try the next user agent
      }
    }
    if (res == null) {
      throw AppException(lastStatus == null
          ? 'Impossible de contacter le serveur. Vérifiez le lien, votre abonnement et votre connexion Internet.'
          : 'Le serveur a refusé la playlist (erreur $lastStatus). Vérifiez que votre abonnement est actif.');
    }
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (!text.contains('#EXTINF') && !text.contains('#EXTM3U')) {
      throw AppException('Ce lien ne contient pas une playlist M3U valide.');
    }
    await (await _cacheFile(playlist.id)).writeAsString(text);
    return text;
  }
}
