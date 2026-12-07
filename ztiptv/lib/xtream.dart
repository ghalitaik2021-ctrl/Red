import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'storage.dart';

/// Xtream Codes API access, used when the playlist link contains a
/// username and password (that is how IBO Player, Smarters, etc. connect).
class XtreamCreds {
  final String base;
  final String user;
  final String pass;
  const XtreamCreds(this.base, this.user, this.pass);

  Uri api([String? action]) {
    final u = Uri.encodeQueryComponent(user);
    final p = Uri.encodeQueryComponent(pass);
    return Uri.parse('$base/player_api.php?username=$u&password=$p'
        '${action == null ? '' : '&action=$action'}');
  }

  String stream(String kind, String id, String ext) =>
      '$base/$kind/${Uri.encodeComponent(user)}/${Uri.encodeComponent(pass)}/$id.$ext';
}

class XtreamRaw {
  final XtreamCreds creds;
  final String liveCats, live, vodCats, vod, seriesCats, series;
  XtreamRaw(this.creds, this.liveCats, this.live, this.vodCats, this.vod,
      this.seriesCats, this.series);
}

List<dynamic> _list(String json) {
  try {
    final v = jsonDecode(json);
    return v is List ? v : const [];
  } catch (_) {
    return const [];
  }
}

Map<String, String> _cats(String json) => {
      for (final c in _list(json))
        if (c is Map)
          '${c['category_id']}': '${c['category_name'] ?? 'Autres'}'.trim(),
    };

String? _str(dynamic v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty || s == 'null') ? null : s;
}

/// Builds the playlist from Xtream JSON. Top-level so it can run in an isolate.
PlaylistData buildXtreamData(XtreamRaw r) {
  final c = r.creds;
  final liveCats = _cats(r.liveCats);
  final vodCats = _cats(r.vodCats);
  final seriesCats = _cats(r.seriesCats);

  final live = <Channel>[];
  final liveGroups = LinkedHashSet<String>();
  for (final e in _list(r.live)) {
    if (e is! Map) continue;
    final id = _str(e['stream_id']);
    if (id == null) continue;
    final group = liveCats['${e['category_id']}'] ?? 'Autres';
    liveGroups.add(group);
    live.add(Channel(
      name: _str(e['name']) ?? 'Chaîne $id',
      url: c.stream('live', id, 'ts'),
      logo: _str(e['stream_icon']),
      group: group,
      type: ContentType.live,
    ));
  }

  final movies = <Channel>[];
  final movieGroups = LinkedHashSet<String>();
  for (final e in _list(r.vod)) {
    if (e is! Map) continue;
    final id = _str(e['stream_id']);
    if (id == null) continue;
    final group = vodCats['${e['category_id']}'] ?? 'Autres';
    movieGroups.add(group);
    movies.add(Channel(
      name: _str(e['name']) ?? 'Film $id',
      url: c.stream('movie', id, _str(e['container_extension']) ?? 'mp4'),
      logo: _str(e['stream_icon']),
      group: group,
      type: ContentType.movie,
    ));
  }

  final series = <SeriesShow>[];
  final seriesGroups = LinkedHashSet<String>();
  for (final e in _list(r.series)) {
    if (e is! Map) continue;
    final id = _str(e['series_id']);
    if (id == null) continue;
    final group = seriesCats['${e['category_id']}'] ?? 'Autres';
    seriesGroups.add(group);
    series.add(SeriesShow(
      name: _str(e['name']) ?? 'Série $id',
      group: group,
      logo: _str(e['cover']),
      episodes: [],
      seriesId: id,
    ));
  }

  return PlaylistData(
    live: live,
    movies: movies,
    series: series,
    liveGroups: liveGroups.toList(),
    movieGroups: movieGroups.toList(),
    seriesGroups: seriesGroups.toList(),
  );
}

class Xtream {
  static XtreamCreds? fromUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) return null;
    final u = uri.queryParameters['username'];
    final p = uri.queryParameters['password'];
    if (u == null || p == null || u.isEmpty) return null;
    final port = uri.hasPort ? ':${uri.port}' : '';
    return XtreamCreds('${uri.scheme}://${uri.host}$port', u, p);
  }

  static Future<PlaylistData> load(XtreamCreds c) async {
    // Check the account first, so a wrong login gives a clear message.
    final authText = await Storage.fetchText(c.api());
    try {
      final j = jsonDecode(authText);
      final info = j is Map ? j['user_info'] : null;
      if (info is Map) {
        if ('${info['auth']}' == '0') {
          throw AppException('Identifiant ou mot de passe refusé par le serveur IPTV.');
        }
        final status = '${info['status'] ?? ''}'.toLowerCase();
        if (status.isNotEmpty && status != 'active') {
          throw AppException('Abonnement IPTV non actif (statut : ${info['status']}).');
        }
      }
    } on AppException {
      rethrow;
    } catch (_) {
      // Some panels answer with something else; carry on.
    }

    Future<String> get(String action) async {
      try {
        return await Storage.fetchText(c.api(action));
      } catch (_) {
        return '[]';
      }
    }

    final r = await Future.wait([
      get('get_live_categories'),
      get('get_live_streams'),
      get('get_vod_categories'),
      get('get_vod_streams'),
      get('get_series_categories'),
      get('get_series'),
    ]);
    final data = await compute(
        buildXtreamData, XtreamRaw(c, r[0], r[1], r[2], r[3], r[4], r[5]));
    for (final s in data.series) {
      final id = s.seriesId;
      if (id != null) s.loader = () => episodes(c, id, s);
    }
    return data;
  }

  static Future<List<Channel>> episodes(
      XtreamCreds c, String seriesId, SeriesShow show) async {
    final text = await Storage.fetchText(
        c.api('get_series_info&series_id=${Uri.encodeQueryComponent(seriesId)}'));
    final j = jsonDecode(text);
    final eps = j is Map ? j['episodes'] : null;
    final out = <Channel>[];

    void add(String season, dynamic e) {
      if (e is! Map) return;
      final id = _str(e['id']);
      if (id == null) return;
      final num = _str(e['episode_num']) ?? '${out.length + 1}';
      final title = _str(e['title']) ?? '';
      out.add(Channel(
        name: title.isEmpty ? '${show.name} S$season E$num' : title,
        url: c.stream('series', id, _str(e['container_extension']) ?? 'mp4'),
        group: show.group,
        type: ContentType.series,
        logo: show.logo,
        seriesName: show.name,
        episode: 'Saison $season • Épisode $num',
      ));
    }

    if (eps is Map) {
      final seasons = eps.keys.map((k) => '$k').toList()
        ..sort((a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0));
      for (final s in seasons) {
        final list = eps[s];
        if (list is List) {
          for (final e in list) {
            add(s, e);
          }
        }
      }
    } else if (eps is List) {
      for (final list in eps) {
        if (list is List) {
          for (final e in list) {
            add(_str(e is Map ? e['season'] : null) ?? '1', e);
          }
        }
      }
    }
    return out;
  }
}
