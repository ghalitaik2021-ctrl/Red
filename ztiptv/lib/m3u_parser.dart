import 'dart:collection';
import 'dart:convert';

import 'models.dart';

final _attrRe = RegExp(r'([\w-]+)="([^"]*)"');
final _episodeRe =
    RegExp(r'S(\d{1,2})\s*[-_. ]?\s*E(\d{1,4})', caseSensitive: false);
final _videoExtRe =
    RegExp(r'\.(mp4|mkv|avi|mov|wmv|flv|webm|m4v)$', caseSensitive: false);
final _trailingRe = RegExp(r'[\s\-_.|:]+$');

ContentType _classify(String name, String url, String group) {
  final u = url.toLowerCase();
  final g = group.toLowerCase();
  if (u.contains('/series/')) return ContentType.series;
  if (u.contains('/movie/')) return ContentType.movie;
  final hasEpisode = _episodeRe.hasMatch(name);
  if (g.contains('serie') ||
      g.contains('série') ||
      g.contains('مسلسل') ||
      (hasEpisode && !g.contains('live'))) {
    return ContentType.series;
  }
  final path = Uri.tryParse(url)?.path ?? url;
  if (_videoExtRe.hasMatch(path)) {
    return hasEpisode ? ContentType.series : ContentType.movie;
  }
  if (g.contains('vod') ||
      g.contains('film') ||
      g.contains('movie') ||
      g.contains('cinema') ||
      g.contains('أفلام') ||
      g.contains('افلام')) {
    return ContentType.movie;
  }
  return ContentType.live;
}

Channel _makeChannel(String name, String url, String? logo, String group) {
  final type = _classify(name, url, group);
  String? seriesName;
  String? episode;
  if (type == ContentType.series) {
    final m = _episodeRe.firstMatch(name);
    if (m != null) {
      seriesName = name.substring(0, m.start).replaceAll(_trailingRe, '').trim();
      final rest = name.substring(m.end).trim();
      episode = 'S${m.group(1)} E${m.group(2)}${rest.isEmpty ? '' : ' $rest'}';
    }
    if (seriesName == null || seriesName.isEmpty) seriesName = name;
    episode ??= name;
  }
  return Channel(
    name: name,
    url: url,
    logo: logo,
    group: group,
    type: type,
    seriesName: seriesName,
    episode: episode,
  );
}

/// Parses an M3U playlist into live channels, movies and series.
/// Top-level so it can run in a background isolate with `compute`.
PlaylistData buildPlaylistData(String text) {
  final live = <Channel>[];
  final movies = <Channel>[];
  final shows = LinkedHashMap<String, SeriesShow>();
  final liveGroups = LinkedHashSet<String>();
  final movieGroups = LinkedHashSet<String>();
  final seriesGroups = LinkedHashSet<String>();

  String? name;
  String? logo;
  String? group;

  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF')) {
      final attrs = <String, String>{
        for (final m in _attrRe.allMatches(line))
          m.group(1)!.toLowerCase(): m.group(2)!,
      };
      final lastQuote = line.lastIndexOf('"');
      final comma = line.indexOf(',', lastQuote < 0 ? 0 : lastQuote);
      var title = comma >= 0 ? line.substring(comma + 1).trim() : '';
      if (title.isEmpty) title = attrs['tvg-name'] ?? '';
      name = title;
      logo = attrs['tvg-logo'];
      group = attrs['group-title'];
    } else if (line.startsWith('#EXTGRP:')) {
      final g = line.substring(8).trim();
      if (group == null || group.isEmpty) group = g;
    } else if (line.startsWith('#')) {
      continue;
    } else {
      final c = _makeChannel(
        (name == null || name.isEmpty) ? line : name,
        line,
        (logo == null || logo.isEmpty) ? null : logo,
        (group == null || group.isEmpty) ? 'Autres' : group,
      );
      switch (c.type) {
        case ContentType.live:
          live.add(c);
          liveGroups.add(c.group);
        case ContentType.movie:
          movies.add(c);
          movieGroups.add(c.group);
        case ContentType.series:
          final key = c.seriesName!;
          final show = shows.putIfAbsent(
            key,
            () => SeriesShow(
                name: key, group: c.group, logo: c.logo, episodes: []),
          );
          show.episodes.add(c);
          seriesGroups.add(show.group);
      }
      name = null;
      logo = null;
      group = null;
    }
  }

  return PlaylistData(
    live: live,
    movies: movies,
    series: shows.values.toList(),
    liveGroups: liveGroups.toList(),
    movieGroups: movieGroups.toList(),
    seriesGroups: seriesGroups.toList(),
  );
}
