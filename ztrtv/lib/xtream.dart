import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'source.dart';
import 'stalker.dart';

String _s(dynamic v) => v == null ? '' : v.toString();

/// M3U playlist source. Xtream-type links (get.php?username=…&password=…)
/// use the Xtream API: live, films, series, EPG, replay. Other M3U links
/// are read as a plain list (channels, films and series by group).
class XtreamSource implements Source {
  final String url;
  XtreamSource(this.url);

  static const userAgent = 'VLC/3.0.20 LibVLC/3.0.20';
  static Map<String, String> get streamHeaders => {'User-Agent': userAgent};

  final http.Client _client = http.Client();

  // Xtream
  String? _base; // http://host:port
  String? _user;
  String? _pass;
  Map? _userInfo;
  bool get _xtream => _base != null;

  // Plain M3U
  final List<_M3uEntry> _entries = [];

  // Caches
  final Map<String, List<StbChannel>> _liveCache = {};
  final Map<String, List<VodItem>> _vodCache = {};

  static String normalize(String u) {
    var s = u.trim();
    if (s.isEmpty) return s;
    if (!s.toLowerCase().startsWith('http')) s = 'http://$s';
    return s;
  }

  // ---------- network ----------

  Future<String> _getText(String u, {Duration timeout = const Duration(seconds: 40)}) async {
    final http.Response res;
    try {
      res = await _client
          .get(Uri.parse(u), headers: streamHeaders)
          .timeout(timeout);
    } catch (_) {
      throw StbException('Pas de connexion au serveur. Vérifiez Internet.');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw StbException('Accès refusé par le serveur (identifiants ou abonnement).');
    }
    if (res.statusCode == 404) {
      throw StbException('Liste introuvable (404). Vérifiez le lien M3U.');
    }
    if (res.statusCode != 200) {
      throw StbException('Erreur du serveur (${res.statusCode}).');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  Future<dynamic> _api(Map<String, String> params) async {
    final q = {'username': _user!, 'password': _pass!, ...params};
    final u = Uri.parse('$_base/player_api.php').replace(queryParameters: q);
    final text = await _getText(u.toString());
    try {
      // Big lists are decoded off the UI thread so scrolling stays smooth.
      if (text.length > 200000) return await compute(jsonDecode, text);
      return jsonDecode(text);
    } catch (_) {
      throw StbException('Réponse invalide du serveur.');
    }
  }

  // ---------- connect ----------

  @override
  Future<void> connect() async {
    final u = Uri.parse(normalize(url));
    final user = u.queryParameters['username'];
    final pass = u.queryParameters['password'];
    if (user != null && pass != null && user.isNotEmpty) {
      _base = '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}';
      _user = user;
      _pass = pass;
      final j = await _api({});
      final info = j is Map ? j['user_info'] : null;
      if (info is! Map || _s(info['auth']) != '1') {
        throw StbException('Identifiants refusés par le serveur.');
      }
      final status = _s(info['status']).toLowerCase();
      if (status.isNotEmpty && status != 'active') {
        throw StbException('Abonnement $status sur le serveur.');
      }
      _userInfo = info;
      return;
    }
    // Plain M3U file
    final text = await _getText(normalize(url), timeout: const Duration(seconds: 90));
    if (!text.trimLeft().startsWith('#EXTM3U') && !text.contains('#EXTINF')) {
      throw StbException('Ce lien n\'est pas une liste M3U valide.');
    }
    _parseM3u(text);
    if (_entries.isEmpty) throw StbException('La liste M3U est vide.');
  }

  @override
  void dispose() => _client.close();

  @override
  Future<String?> accountInfo() async {
    final e = int.tryParse(_s(_userInfo?['exp_date']));
    if (e == null || e == 0) return _xtream ? 'Illimité' : null;
    final d = DateTime.fromMillisecondsSinceEpoch(e * 1000);
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  // ---------- plain M3U ----------

  static final _attr = RegExp(r'([a-zA-Z0-9_-]+)="([^"]*)"');

  void _parseM3u(String text) {
    _entries.clear();
    Map<String, String> attrs = {};
    String name = '';
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF')) {
        attrs = {for (final m in _attr.allMatches(line)) m.group(1)!.toLowerCase(): m.group(2)!};
        final i = line.lastIndexOf(',');
        name = i >= 0 ? line.substring(i + 1).trim() : '';
      } else if (line.startsWith('#EXTGRP:')) {
        attrs['group-title'] ??= line.substring(8).trim();
      } else if (!line.startsWith('#')) {
        final group = (attrs['group-title'] ?? '').trim();
        final lower = line.toLowerCase();
        final kind = lower.contains('/series/')
            ? 'series'
            : lower.contains('/movie/') ||
                    RegExp(r'\.(mkv|mp4|avi|mov)(\?|$)').hasMatch(lower)
                ? 'vod'
                : 'live';
        _entries.add(_M3uEntry(
          name: name.isEmpty ? (attrs['tvg-name'] ?? 'Sans nom') : name,
          url: line,
          group: group.isEmpty ? 'Autres' : group,
          logo: attrs['tvg-logo'],
          kind: kind,
          index: _entries.length,
        ));
        attrs = {};
        name = '';
      }
    }
  }

  List<Genre> _groups(String kind) {
    final seen = <String>{};
    return [
      for (final e in _entries)
        if (e.kind == kind && seen.add(e.group)) Genre(e.group, e.group),
    ];
  }

  // ---------- live ----------

  StbChannel _xChannel(Map m, int i) {
    final id = _s(m['stream_id']);
    final archive = _s(m['tv_archive']) == '1';
    final days = int.tryParse(_s(m['tv_archive_duration'])) ?? 0;
    return StbChannel(
      id: id,
      name: _s(m['name']).trim(),
      number: int.tryParse(_s(m['num'])) ?? i + 1,
      cmd: '$_base/live/$_user/$_pass/$id.ts',
      logo: _s(m['stream_icon']).isEmpty ? null : _s(m['stream_icon']),
      genreId: _s(m['category_id']),
      archiveDays: archive ? (days <= 0 ? 7 : days.clamp(1, 31)) : 0,
    );
  }

  @override
  Future<List<Genre>> liveGenres() async {
    if (!_xtream) return _groups('live');
    final j = await _api({'action': 'get_live_categories'});
    if (j is! List) return [];
    return [
      for (final g in j.whereType<Map>())
        Genre(_s(g['category_id']), _s(g['category_name']).trim()),
    ];
  }

  @override
  Future<List<StbChannel>?> allChannels() async {
    if (!_xtream) {
      var n = 0;
      return [
        for (final e in _entries)
          if (e.kind == 'live')
            StbChannel(
              id: 'm${e.index}',
              name: e.name,
              number: ++n,
              cmd: e.url,
              logo: e.logo,
              genreId: e.group,
            ),
      ];
    }
    if (_liveCache.containsKey('*')) return _liveCache['*'];
    final j = await _api({'action': 'get_live_streams'});
    if (j is! List) return null;
    var i = 0;
    final list = [for (final m in j.whereType<Map>()) _xChannel(m, i++)];
    _liveCache['*'] = list;
    return list;
  }

  @override
  Future<List<StbChannel>> channelsOfGenre(String genreId) async {
    final all = await allChannels() ?? const <StbChannel>[];
    if (genreId == '*') return all;
    return all.where((c) => c.genreId == genreId).toList();
  }

  String _b64(String s) {
    if (s.isEmpty) return s;
    try {
      return utf8.decode(base64.decode(s));
    } catch (_) {
      return s;
    }
  }

  @override
  Future<List<EpgEntry>> shortEpg(String channelId) async {
    if (!_xtream) return [];
    try {
      final j = await _api({
        'action': 'get_short_epg',
        'stream_id': channelId,
        'limit': '4',
      });
      final list = j is Map ? j['epg_listings'] : null;
      if (list is! List) return [];
      final out = <EpgEntry>[];
      for (final e in list.whereType<Map>()) {
        final st = int.tryParse(_s(e['start_timestamp']));
        final et = int.tryParse(_s(e['stop_timestamp']));
        if (st == null || et == null) continue;
        out.add(EpgEntry(
          _b64(_s(e['title'])),
          DateTime.fromMillisecondsSinceEpoch(st * 1000),
          DateTime.fromMillisecondsSinceEpoch(et * 1000),
        ));
      }
      out.removeWhere((e) => e.end.isBefore(DateTime.now()));
      return out;
    } catch (_) {
      return [];
    }
  }

  // ---------- links ----------

  @override
  Future<List<String>> links(String module, String cmd, {int? episode}) async {
    if (episode != null && cmd.startsWith('{')) {
      final map = jsonDecode(cmd) as Map;
      final u = map['$episode'];
      if (u == null) throw StbException('Épisode introuvable.');
      return [u.toString()];
    }
    if (module == 'itv' && _xtream && cmd.endsWith('.ts')) {
      return [cmd, cmd.replaceAll(RegExp(r'\.ts$'), '.m3u8')];
    }
    return [cmd];
  }

  @override
  Future<String> link(String module, String cmd, {int? episode}) async =>
      (await links(module, cmd, episode: episode)).first;

  // ---------- replay ----------

  @override
  Future<List<ArchiveProgram>> archiveDay(StbChannel ch, DateTime day) async {
    if (!_xtream) return [];
    final j = await _api({
      'action': 'get_simple_data_table',
      'stream_id': ch.id,
    });
    final list = j is Map ? j['epg_listings'] : null;
    if (list is! List) return [];
    final out = <ArchiveProgram>[];
    for (final e in list.whereType<Map>()) {
      final st = int.tryParse(_s(e['start_timestamp']));
      final et = int.tryParse(_s(e['stop_timestamp']));
      if (st == null || et == null) continue;
      final start = DateTime.fromMillisecondsSinceEpoch(st * 1000);
      if (start.year != day.year || start.month != day.month || start.day != day.day) {
        continue;
      }
      out.add(ArchiveProgram(
        id: _s(e['id']),
        title: _b64(_s(e['title'])).trim(),
        start: start,
        end: DateTime.fromMillisecondsSinceEpoch(et * 1000),
        serverTime: _s(e['start']),
        recorded: _s(e['has_archive']) != '0',
      ));
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  @override
  Future<List<String>> archiveLinks(StbChannel ch, ArchiveProgram p) async {
    if (!_xtream) throw StbException('Replay indisponible.');
    final minutes = p.end.difference(p.start).inMinutes.clamp(1, 1440);
    String two(int v) => v.toString().padLeft(2, '0');
    final m = RegExp(r'(\d{4}-\d{2}-\d{2})[ T](\d{2}):(\d{2})').firstMatch(p.serverTime);
    final d = p.start;
    final stamp = m != null
        ? '${m.group(1)}:${m.group(2)}-${m.group(3)}'
        : '${d.year}-${two(d.month)}-${two(d.day)}:${two(d.hour)}-${two(d.minute)}';
    return [
      '$_base/timeshift/$_user/$_pass/$minutes/$stamp/${ch.id}.ts',
      '$_base/streaming/timeshift.php?username=$_user&password=$_pass&stream=${ch.id}&start=$stamp&duration=$minutes',
    ];
  }

  // ---------- films / series ----------

  @override
  Future<List<Genre>> vodCategories(String module) async {
    if (!_xtream) return _groups(module == 'series' ? 'series' : 'vod');
    final j = await _api({
      'action': module == 'series' ? 'get_series_categories' : 'get_vod_categories',
    });
    if (j is! List) return [];
    return [
      for (final g in j.whereType<Map>())
        Genre(_s(g['category_id']), _s(g['category_name']).trim()),
    ];
  }

  Future<List<VodItem>> _vodList(String module, String cat) async {
    final key = '$module:$cat';
    final cached = _vodCache[key];
    if (cached != null) return cached;
    List<VodItem> list;
    if (!_xtream) {
      final kind = module == 'series' ? 'series' : 'vod';
      list = [
        for (final e in _entries)
          if (e.kind == kind && (cat == '*' || e.group == cat))
            VodItem(
              id: 'm${e.index}',
              name: e.name,
              cmd: e.url,
              poster: e.logo,
              description: '',
              year: '',
              rating: '',
              isSeries: false,
              module: 'vod',
            ),
      ];
    } else if (module == 'series') {
      final j = await _api({
        'action': 'get_series',
        if (cat != '*') 'category_id': cat,
      });
      list = j is! List
          ? []
          : [
              for (final m in j.whereType<Map>())
                VodItem(
                  id: _s(m['series_id']),
                  name: _s(m['name']).trim(),
                  cmd: '',
                  poster: _s(m['cover']).isEmpty ? null : _s(m['cover']),
                  description: _s(m['plot']).trim(),
                  year: _s(m['releaseDate']).split('-').first,
                  rating: _s(m['rating']),
                  isSeries: true,
                  module: 'series',
                ),
            ];
    } else {
      final j = await _api({
        'action': 'get_vod_streams',
        if (cat != '*') 'category_id': cat,
      });
      list = j is! List
          ? []
          : [
              for (final m in j.whereType<Map>())
                VodItem(
                  id: _s(m['stream_id']),
                  name: _s(m['name']).trim(),
                  cmd:
                      '$_base/movie/$_user/$_pass/${_s(m['stream_id'])}.${_s(m['container_extension']).isEmpty ? 'mp4' : _s(m['container_extension'])}',
                  poster: _s(m['stream_icon']).isEmpty ? null : _s(m['stream_icon']),
                  description: '',
                  year: _s(m['year']),
                  rating: _s(m['rating']),
                  isSeries: false,
                  module: 'vod',
                ),
            ];
    }
    _vodCache[key] = list;
    return list;
  }

  @override
  Future<List<VodItem>> allVod(String module) => _vodList(module, '*');

  @override
  Future<VodPage<VodItem>> vodPage(String module, String categoryId, int page,
      {String search = ''}) async {
    var list = await _vodList(module, categoryId);
    if (search.isNotEmpty) {
      final q = search.toLowerCase();
      list = list.where((e) => e.name.toLowerCase().contains(q)).toList();
    }
    const size = 60;
    final start = (page - 1) * size;
    if (start >= list.length) return VodPage(const [], list.length);
    final end = (start + size).clamp(0, list.length);
    return VodPage(list.sublist(start, end), list.length);
  }

  @override
  Future<List<Season>> seasons(VodItem item) async {
    if (!_xtream || !item.isSeries) return [];
    final j = await _api({'action': 'get_series_info', 'series_id': item.id});
    final eps = j is Map ? j['episodes'] : null;
    final out = <Season>[];
    void addSeason(String key, dynamic list) {
      if (list is! List) return;
      final map = <String, String>{};
      final nums = <int>[];
      for (final e in list.whereType<Map>()) {
        final n = int.tryParse(_s(e['episode_num'])) ?? (nums.length + 1);
        final ext = _s(e['container_extension']).isEmpty
            ? 'mp4'
            : _s(e['container_extension']);
        map['$n'] = '$_base/series/$_user/$_pass/${_s(e['id'])}.$ext';
        nums.add(n);
      }
      if (nums.isEmpty) return;
      nums.sort();
      out.add(Season(
        id: key,
        name: 'Saison $key',
        cmd: jsonEncode(map),
        episodes: nums,
      ));
    }

    if (eps is Map) {
      final keys = eps.keys.map((k) => k.toString()).toList()
        ..sort((a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0));
      for (final k in keys) {
        addSeason(k, eps[k]);
      }
    } else if (eps is List) {
      for (var i = 0; i < eps.length; i++) {
        addSeason('${i + 1}', eps[i]);
      }
    }
    return out;
  }
}

class _M3uEntry {
  final String name;
  final String url;
  final String group;
  final String? logo;
  final String kind; // live | vod | series
  final int index;
  const _M3uEntry({
    required this.name,
    required this.url,
    required this.group,
    required this.logo,
    required this.kind,
    required this.index,
  });
}
