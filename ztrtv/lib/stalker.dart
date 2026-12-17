// Portal client (MAG / Stalker portals), unused in ZTR TV apart from shared types.
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'source.dart';

class StbException implements Exception {
  final String message;
  StbException(this.message);

  @override
  String toString() => message;
}

class _AuthFailed implements Exception {}

class Genre {
  final String id;
  final String title;
  const Genre(this.id, this.title);
}

class StbChannel {
  final String id;
  final String name;
  final int number;
  final String cmd;
  final String? logo;
  final String genreId;

  /// Replay (catch-up): number of days kept by the server, 0 = none.
  final int archiveDays;

  const StbChannel({
    required this.id,
    required this.name,
    required this.number,
    required this.cmd,
    required this.logo,
    required this.genreId,
    this.archiveDays = 0,
  });

  bool get hasArchive => archiveDays > 0;
}

/// One programme of the replay guide.
class ArchiveProgram {
  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final String serverTime; // "2026-12-09 20:00:00" as the server sends it
  final bool recorded;

  const ArchiveProgram({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.serverTime,
    required this.recorded,
  });
}

class VodItem {
  final String id;
  final String name;
  final String cmd;
  final String? poster;
  final String description;
  final String year;
  final String rating;
  final bool isSeries;

  /// 'vod' or 'series' : which API module this item comes from.
  final String module;

  const VodItem({
    required this.id,
    required this.name,
    required this.cmd,
    required this.poster,
    required this.description,
    required this.year,
    required this.rating,
    required this.isSeries,
    required this.module,
  });
}

class Season {
  final String id;
  final String name;
  final String cmd;
  final List<int> episodes;
  const Season(
      {required this.id,
      required this.name,
      required this.cmd,
      required this.episodes});
}

class EpgEntry {
  final String title;
  final DateTime start;
  final DateTime end;
  const EpgEntry(this.title, this.start, this.end);
}

class VodPage<T> {
  final List<T> items;
  final int total;
  const VodPage(this.items, this.total);
}

String _s(dynamic v) => v == null ? '' : v.toString();

/// Client for MAG / Stalker / Ministra style portals (MAC authentication).
class Stalker implements Source {
  final String portal;
  final String mac;

  String? _api;
  String? _referer;
  String? _token;
  Timer? _watchdog;
  final http.Client _client = http.Client();

  Stalker(this.portal, this.mac);

  static const userAgent =
      'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';

  /// Headers to use for the video streams too.
  static Map<String, String> get streamHeaders => {'User-Agent': userAgent};

  bool get connected => _token != null;

  static String normalize(String portal) {
    var u = portal.trim();
    if (u.isEmpty) return u;
    if (!u.toLowerCase().startsWith('http')) u = 'http://$u';
    return u;
  }

  /// Possible API addresses for a portal URL such as http://host:port/c/.
  static List<String> candidates(String portal) {
    final u = normalize(portal);
    final uri = Uri.parse(u);
    final origin =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    var path = uri.path;
    if (path.endsWith('.php')) {
      return {u.split('?').first, '$origin/portal.php', '$origin/server/load.php'}
          .toList();
    }
    path = path.replaceAll(RegExp(r'/index\.html?$'), '');
    path = path.replaceAll(RegExp(r'/+$'), '');
    if (path.endsWith('/c')) path = path.substring(0, path.length - 2);
    final out = <String>[
      '$origin$path/portal.php',
      '$origin$path/server/load.php',
      if (!path.contains('stalker_portal'))
        '$origin$path/stalker_portal/server/load.php',
      '$origin/portal.php',
      '$origin/server/load.php',
      '$origin/stalker_portal/server/load.php',
      '$origin/c/portal.php',
      '$origin/c/server/load.php',
    ];
    return out.toSet().toList();
  }

  String get _sn =>
      md5.convert(utf8.encode(mac)).toString().toUpperCase().substring(0, 13);
  String get _deviceId =>
      sha256.convert(utf8.encode(mac)).toString().toUpperCase();
  String get _signature =>
      sha256.convert(utf8.encode(_sn + mac)).toString().toUpperCase();

  Map<String, String> _headers(String referer) => {
        'User-Agent': userAgent,
        'X-User-Agent': 'Model: MAG250; Link: WiFi',
        'Referer': referer,
        'Accept': '*/*',
        'Cookie':
            'mac=${Uri.encodeComponent(mac)}; stb_lang=fr; timezone=${Uri.encodeComponent('Africa/Casablanca')}',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  String _refererFor(String api) {
    final i = api.lastIndexOf('/');
    var base = api.substring(0, i);
    if (base.endsWith('/server')) base = base.substring(0, base.length - 7);
    return '$base/c/';
  }

  Future<dynamic> _raw(String api, Map<String, String> params) async {
    final uri = Uri.parse(api)
        .replace(queryParameters: {...params, 'JsHttpRequest': '1-xml'});
    final http.Response res;
    try {
      res = await _client
          .get(uri, headers: _headers(_referer ?? _refererFor(api)))
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw StbException('Pas de connexion au portail. Vérifiez Internet.');
    }
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode == 401 ||
        res.statusCode == 403 ||
        body.contains('Authorization failed')) {
      throw _AuthFailed();
    }
    if (res.statusCode != 200) {
      throw StbException('Erreur du portail (${res.statusCode}).');
    }
    try {
      final j = jsonDecode(body);
      return j is Map ? j['js'] : null;
    } catch (_) {
      throw StbException('Réponse invalide du portail.');
    }
  }

  /// Handshake + profile. Throws [StbException] with a readable message.
  Future<void> connect() async {
    final list = _api != null ? [_api!] : candidates(portal);
    var macRefused = false;
    final errors = <String>[];
    for (final api in list) {
      _token = null;
      _referer = null;
      try {
        final js = await _raw(api, {
          'type': 'stb',
          'action': 'handshake',
          'token': '',
          'prehash': '0',
        });
        final tok = js is Map ? _s(js['token']) : '';
        if (tok.isEmpty) {
          errors.add('pas de jeton');
          continue;
        }
        _token = tok;
        _api = api;
        _referer = _refererFor(api);
        await _profile();
        _startWatchdog();
        return;
      } on _AuthFailed {
        _token = null;
        macRefused = true;
      } on StbException catch (e) {
        _token = null;
        if (e.message.contains('bloqué')) rethrow;
        errors.add(e.message);
      }
    }
    _api = null;
    if (macRefused) {
      throw StbException(
          'Cette adresse MAC ($mac) n\'est pas activée sur ce portail.');
    }
    if (errors.isNotEmpty && errors.every((e) => e.contains('404'))) {
      throw StbException(
          'Le portail refuse la connexion (404).\nVérifiez que la MAC $mac est bien ajoutée sur le serveur, et le lien : ${normalize(portal)}');
    }
    throw StbException(errors.isEmpty
        ? 'Portail introuvable. Vérifiez le lien.'
        : errors.last);
  }

  Future<void> _profile() async {
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    dynamic js;
    try {
      js = await _raw(_api!, {
      'type': 'stb',
      'action': 'get_profile',
      'hd': '1',
      'ver':
          'ImageDescription: 0.2.18-r23-250; ImageDate: Thu Sep 13 11:31:16 EEST 2018; PORTAL version: 5.6.2; API Version: JS API version: 343; STB API version: 146; Player Engine version: 0x58c',
      'num_banks': '2',
      'sn': _sn,
      'stb_type': 'MAG250',
      'client_type': 'STB',
      'image_version': '218',
      'video_out': 'hdmi',
      'device_id': _deviceId,
      'device_id2': _deviceId,
      'signature': _signature,
      'auth_second_step': '1',
      'hw_version': '1.7-BD-00',
      'not_valid_token': '0',
      'timestamp': ts,
      'api_signature': '262',
      'prehash': '',
    });
    } on StbException {
      return; // some portals don't answer get_profile; the token still works
    }
    if (js is Map) {
      if (_s(js['blocked']) == '1') {
        throw StbException('Ce compte est bloqué par le fournisseur.');
      }
      final status = _s(js['status']);
      final msg = _s(js['msg']);
      if (status == '1' && msg.isNotEmpty) throw StbException(msg);
    }
  }

  void _startWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(minutes: 2), (_) async {
      try {
        await _raw(_api!, {
          'type': 'watchdog',
          'action': 'get_events',
          'init': '0',
          'cur_play_type': '1',
          'event_active_id': '0',
        });
      } catch (_) {}
    });
  }

  void dispose() {
    _watchdog?.cancel();
    _client.close();
  }

  /// Authenticated call; reconnects once if the token expired.
  Future<dynamic> call(Map<String, String> params) async {
    if (_token == null) await connect();
    try {
      return await _raw(_api!, params);
    } on _AuthFailed {
      _token = null;
      await connect();
      try {
        return await _raw(_api!, params);
      } on _AuthFailed {
        throw StbException(
            'Cette adresse MAC n\'est pas activée sur ce portail.');
      }
    }
  }

  // ---------- Account ----------

  /// Expiry / account text, if the portal gives it.
  Future<String?> accountInfo() async {
    try {
      final js = await call({'type': 'account_info', 'action': 'get_main_info'});
      if (js is! Map) return null;
      for (final k in ['end_date', 'phone', 'expire_billing_date', 'tariff_expired_date']) {
        final v = _s(js[k]).trim();
        if (v.isNotEmpty && v != '0000-00-00 00:00:00') return v;
      }
    } catch (_) {}
    return null;
  }

  // ---------- Live TV ----------

  Future<List<Genre>> liveGenres() async {
    final js = await call({'type': 'itv', 'action': 'get_genres'});
    return _genres(js);
  }

  List<Genre> _genres(dynamic js) {
    if (js is! List) return [];
    return [
      for (final g in js.whereType<Map>())
        if (_s(g['id']) != '*' && _s(g['id']).isNotEmpty)
          Genre(_s(g['id']), _s(g['title']).trim().isEmpty
              ? 'Catégorie ${_s(g['id'])}'
              : _s(g['title']).trim()),
    ];
  }

  StbChannel _channel(Map m) => StbChannel(
        id: _s(m['id']),
        name: _s(m['name']).trim(),
        number: int.tryParse(_s(m['number'])) ?? 0,
        cmd: _s(m['cmd']),
        logo: _s(m['logo']).isEmpty ? null : _absolute(_s(m['logo'])),
        genreId: _s(m['tv_genre_id']),
        archiveDays: _archiveDays(m),
      );

  static int _archiveDays(Map m) {
    final on = _s(m['tv_archive']) == '1' ||
        _s(m['archive']) == '1' ||
        _s(m['enable_tv_archive']) == '1';
    if (!on) return 0;
    var d = int.tryParse(_s(m['tv_archive_duration'])) ?? 0;
    if (d > 31) d = (d / 24).ceil(); // some portals give hours
    return d <= 0 ? 7 : d.clamp(1, 31);
  }

  String _absolute(String u) {
    if (u.startsWith('http')) return u;
    final base = Uri.parse(_api ?? normalize(portal));
    final origin =
        '${base.scheme}://${base.host}${base.hasPort ? ':${base.port}' : ''}';
    return u.startsWith('/') ? '$origin$u' : '$origin/$u';
  }

  /// All channels of the portal (fast path), or null if not supported.
  Future<List<StbChannel>?> allChannels() async {
    try {
      final js = await call({'type': 'itv', 'action': 'get_all_channels'});
      final data = js is Map ? js['data'] : null;
      if (data is! List || data.isEmpty) return null;
      return data.whereType<Map>().map(_channel).toList();
    } on StbException {
      return null;
    }
  }

  Future<List<StbChannel>> channelsOfGenre(String genreId) async {
    final out = <StbChannel>[];
    for (var p = 1; p <= 80; p++) {
      final js = await call({
        'type': 'itv',
        'action': 'get_ordered_list',
        'genre': genreId,
        'force_ch_link_check': '',
        'fav': '0',
        'sortby': 'number',
        'hd': '0',
        'p': '$p',
      });
      if (js is! Map) break;
      final data = js['data'];
      if (data is! List || data.isEmpty) break;
      out.addAll(data.whereType<Map>().map(_channel));
      final total = int.tryParse(_s(js['total_items'])) ?? 0;
      if (out.length >= total) break;
    }
    return out;
  }

  Future<List<EpgEntry>> shortEpg(String channelId) async {
    try {
      final js = await call({
        'type': 'itv',
        'action': 'get_short_epg',
        'ch_id': channelId,
        'size': '4',
      });
      if (js is! List) return [];
      final out = <EpgEntry>[];
      for (final e in js.whereType<Map>()) {
        final s = int.tryParse(_s(e['start_timestamp']));
        final t = int.tryParse(_s(e['stop_timestamp']));
        if (s == null || t == null) continue;
        out.add(EpgEntry(
          _decode(_s(e['name'])),
          DateTime.fromMillisecondsSinceEpoch(s * 1000),
          DateTime.fromMillisecondsSinceEpoch(t * 1000),
        ));
      }
      out.removeWhere((e) => e.end.isBefore(DateTime.now()));
      return out;
    } catch (_) {
      return [];
    }
  }

  String _decode(String s) {
    // Some portals send base64 titles.
    if (s.isNotEmpty && RegExp(r'^[A-Za-z0-9+/]+=*$').hasMatch(s) && s.length % 4 == 0 && s.length > 12) {
      try {
        final d = utf8.decode(base64.decode(s));
        if (!d.contains('�')) return d;
      } catch (_) {}
    }
    return s;
  }

  // ---------- Links ----------

  static String _clean(String c) {
    final i = c.indexOf('http');
    return (i >= 0 ? c.substring(i) : c).trim();
  }

  static final _hostInPath =
      RegExp(r'[a-z0-9.-]+\.[a-z]{2,}:\d+(?=/)', caseSensitive: false);

  /// Some portals glue two links together, like
  /// http://h.com:8080/u/p/h.com:8080/u/p/123?play_token=x
  /// This rebuilds http://h.com:8080/u/p/123?play_token=x.
  static String? _repair(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;
    final schemeEnd = url.indexOf('://');
    final pathStart = url.indexOf('/', schemeEnd + 3);
    if (pathStart < 0) return null;
    final rest = url.substring(pathStart);
    final m = _hostInPath.allMatches(rest).toList();
    if (m.isEmpty) return null;
    final tail = rest.substring(m.last.end);
    return url.substring(0, pathStart) + tail;
  }

  static bool _usableDirect(String u) {
    if (!u.startsWith('http')) return false;
    final uri = Uri.tryParse(u);
    if (uri == null || uri.host.isEmpty) return false;
    return uri.host != 'localhost' && uri.host != '127.0.0.1';
  }

  /// Stream URLs to try, best first. [module] is 'itv' or 'vod'.
  Future<List<String>> links(String module, String cmd, {int? episode}) async {
    final out = <String>[];
    final direct = _clean(cmd);
    try {
      final js = await call({
        'type': module,
        'action': 'create_link',
        'cmd': cmd,
        if (episode != null) 'series': '$episode',
        'forced_storage': 'undefined',
        'disable_ad': '0',
        'download': '0',
      });
      final url = js is Map ? _clean(_s(js['cmd'])) : '';
      if (url.startsWith('http')) {
        final fixed = _repair(url);
        if (fixed != null) {
          out.add(fixed);
          if (_usableDirect(direct) && episode == null) out.add(direct);
          out.add(url);
        } else {
          out.add(url);
          if (_usableDirect(direct) && episode == null) out.add(direct);
        }
      }
    } on StbException {
      if (!_usableDirect(direct)) rethrow;
    }
    if (out.isEmpty && _usableDirect(direct)) out.add(direct);
    if (out.isEmpty) throw StbException('Lien de lecture introuvable.');
    return out.toSet().toList();
  }

  Future<String> link(String module, String cmd, {int? episode}) async =>
      (await links(module, cmd, episode: episode)).first;


  // ---------- Replay (catch-up) ----------

  /// Programmes of one day for a channel (server guide).
  Future<List<ArchiveProgram>> archiveDay(StbChannel ch, DateTime day) async {
    final date =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final out = <ArchiveProgram>[];
    final seen = <String>{};
    for (var p = 1; p <= 12; p++) {
      final js = await call({
        'type': 'epg',
        'action': 'get_simple_data_table',
        'ch_id': ch.id,
        'date': date,
        'p': '$p',
      });
      if (js is! Map) break;
      final data = js['data'];
      if (data is! List || data.isEmpty) break;
      var added = 0;
      for (final e in data.whereType<Map>()) {
        final st = int.tryParse(_s(e['start_timestamp']));
        final et = int.tryParse(_s(e['stop_timestamp']));
        if (st == null || et == null) continue;
        final id = _s(e['id']).isEmpty ? '$st' : _s(e['id']);
        if (!seen.add(id)) continue;
        added++;
        out.add(ArchiveProgram(
          id: id,
          title: _decode(_s(e['name'])).trim(),
          start: DateTime.fromMillisecondsSinceEpoch(st * 1000),
          end: DateTime.fromMillisecondsSinceEpoch(et * 1000),
          serverTime: _s(e['time']),
          recorded: _s(e['mark_archive']) != '0',
        ));
      }
      final total = int.tryParse(_s(js['total_items'])) ?? 0;
      if (added == 0 || out.length >= total) break;
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  /// Stream URLs for a past programme, best first.
  Future<List<String>> archiveLinks(StbChannel ch, ArchiveProgram p) async {
    final out = <String>[];
    try {
      final js = await call({
        'type': 'tv_archive',
        'action': 'create_link',
        'cmd': 'auto /media/${p.id}.mpg',
        'series': '',
        'forced_storage': '',
        'disable_ad': '0',
        'download': '0',
        'force_ch_link_check': '0',
      });
      final url = js is Map ? _clean(_s(js['cmd'])) : '';
      if (url.startsWith('http')) out.add(_repair(url) ?? url);
    } on StbException {
      // try the timeshift address below
    }
    // Xtream-style servers: /timeshift/user/pass/minutes/YYYY-MM-DD:HH-MM/id.ts
    try {
      final live = await links('itv', ch.cmd);
      for (final l in live) {
        final u = Uri.parse(l);
        final seg = u.pathSegments.where((e) => e.isNotEmpty).toList();
        if (seg.length < 3) continue;
        final id = seg.last.split('.').first;
        final user = seg[seg.length - 3];
        final pass = seg[seg.length - 2];
        if (int.tryParse(id) == null) continue;
        final minutes = p.end.difference(p.start).inMinutes.clamp(1, 1440);
        final st = _serverStamp(p);
        final origin =
            '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}';
        out.add('$origin/timeshift/$user/$pass/$minutes/$st/$id.ts');
        break;
      }
    } catch (_) {}
    if (out.isEmpty) {
      throw StbException('Replay indisponible pour ce programme.');
    }
    return out.toSet().toList();
  }

  static String _serverStamp(ArchiveProgram p) {
    final m = RegExp(r'(\d{4}-\d{2}-\d{2})[ T](\d{2}):(\d{2})')
        .firstMatch(p.serverTime);
    if (m != null) return '${m.group(1)}:${m.group(2)}-${m.group(3)}';
    final d = p.start;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}:${two(d.hour)}-${two(d.minute)}';
  }

  // ---------- Films / Séries ----------

  /// [module] : 'vod' (films) or 'series'.
  Future<List<Genre>> vodCategories(String module) async {
    final js = await call({'type': module, 'action': 'get_categories'});
    return _genres(js);
  }

  VodItem _vod(Map m, String module) {
    final poster = _s(m['screenshot_uri']).isNotEmpty
        ? _s(m['screenshot_uri'])
        : _s(m['cover_big']).isNotEmpty
            ? _s(m['cover_big'])
            : _s(m['logo']);
    return VodItem(
      id: _s(m['id']),
      name: _s(m['name']).trim(),
      cmd: _s(m['cmd']),
      poster: poster.isEmpty ? null : _absolute(poster),
      description: _s(m['description']).trim(),
      year: _s(m['year']).trim(),
      rating: _s(m['rating_imdb']).trim(),
      isSeries: module == 'series' || _s(m['is_series']) == '1',
      module: module,
    );
  }

  Future<VodPage<VodItem>> vodPage(String module, String categoryId, int page,
      {String search = ''}) async {
    final js = await call({
      'type': module,
      'action': 'get_ordered_list',
      'category': categoryId,
      'genre': categoryId,
      'movie_id': '0',
      'season_id': '0',
      'episode_id': '0',
      'sortby': 'added',
      'hd': '0',
      'not_ended': '0',
      'fav': '0',
      if (search.isNotEmpty) 'search': search,
      'p': '$page',
    });
    if (js is! Map) return const VodPage([], 0);
    final data = js['data'];
    final items = data is List
        ? data.whereType<Map>().map((m) => _vod(m, module)).toList()
        : <VodItem>[];
    return VodPage(items, int.tryParse(_s(js['total_items'])) ?? items.length);
  }

  @override
  Future<List<VodItem>> allVod(String module) async => const [];

  Future<List<Season>> seasons(VodItem item) async {
    final js = await call({
      'type': item.module,
      'action': 'get_ordered_list',
      'movie_id': item.id,
      'season_id': '0',
      'episode_id': '0',
      'sortby': 'added',
      'p': '1',
    });
    final data = js is Map ? js['data'] : null;
    if (data is! List) return [];
    final out = <Season>[];
    for (final m in data.whereType<Map>()) {
      final eps = <int>[];
      final raw = m['series'];
      if (raw is List) {
        for (final e in raw) {
          final n = int.tryParse(_s(e));
          if (n != null) eps.add(n);
        }
      }
      out.add(Season(
        id: _s(m['id']),
        name: _s(m['name']).trim().isEmpty
            ? 'Saison ${out.length + 1}'
            : _s(m['name']).trim(),
        cmd: _s(m['cmd']),
        episodes: eps,
      ));
    }
    return out;
  }
}
