import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const userAgent = 'ZTIPTV/1.0';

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
    http.Response res;
    try {
      res = await http
          .get(uri, headers: {'User-Agent': userAgent})
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      throw AppException(
          'Impossible de télécharger la playlist. Vérifiez le lien et votre connexion Internet.');
    }
    if (res.statusCode != 200) {
      throw AppException('Le serveur a répondu avec l\'erreur ${res.statusCode}.');
    }
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (!text.contains('#EXTINF') && !text.contains('#EXTM3U')) {
      throw AppException('Ce lien ne contient pas une playlist M3U valide.');
    }
    await (await _cacheFile(playlist.id)).writeAsString(text);
    return text;
  }
}
