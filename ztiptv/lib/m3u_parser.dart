import 'dart:convert';

import 'models.dart';

final _attrRe = RegExp(r'([\w-]+)="([^"]*)"');

/// Parses an M3U / M3U8 playlist. Top-level so it can run in an isolate.
List<Channel> parseM3u(String text) {
  final out = <Channel>[];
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
      out.add(Channel(
        name: (name == null || name.isEmpty) ? line : name,
        url: line,
        logo: (logo == null || logo.isEmpty) ? null : logo,
        group: (group == null || group.isEmpty) ? 'Autres' : group,
      ));
      name = null;
      logo = null;
      group = null;
    }
  }
  return out;
}
