import 'package:flutter/foundation.dart';

import 'storage.dart';

class AppException implements Exception {
  final String message;
  AppException(this.message);

  @override
  String toString() => message;
}

class Playlist {
  final String id;
  final String name;
  final String url;

  const Playlist({required this.id, required this.name, required this.url});

  Playlist copyWith({String? name, String? url}) =>
      Playlist(id: id, name: name ?? this.name, url: url ?? this.url);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'url': url};

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        name: j['name'] as String,
        url: j['url'] as String,
      );
}

enum ContentType { live, movie, series }

class Channel {
  final String name;
  final String url;
  final String? logo;
  final String group;
  final ContentType type;

  /// For series episodes: the show name and the episode label.
  final String? seriesName;
  final String? episode;

  const Channel({
    required this.name,
    required this.url,
    required this.group,
    required this.type,
    this.logo,
    this.seriesName,
    this.episode,
  });
}

class SeriesShow {
  final String name;
  final String? logo;
  final String group;
  final List<Channel> episodes;

  /// Xtream series id; episodes are then fetched on demand with [loader].
  final String? seriesId;
  Future<List<Channel>> Function()? loader;

  SeriesShow(
      {required this.name,
      required this.group,
      required this.episodes,
      this.logo,
      this.seriesId});
}

class PlaylistData {
  final List<Channel> live;
  final List<Channel> movies;
  final List<SeriesShow> series;
  final List<String> liveGroups;
  final List<String> movieGroups;
  final List<String> seriesGroups;

  PlaylistData({
    required this.live,
    required this.movies,
    required this.series,
    required this.liveGroups,
    required this.movieGroups,
    required this.seriesGroups,
  });
}

/// Favourites of one playlist, shared by every screen.
class Favorites extends ChangeNotifier {
  final String playlistId;
  final Set<String> _keys;

  Favorites(this.playlistId, Set<String> keys) : _keys = keys;

  bool has(String key) => _keys.contains(key);
  int get length => _keys.length;

  void toggle(String key) {
    if (!_keys.remove(key)) _keys.add(key);
    Storage.setFavorites(playlistId, _keys);
    notifyListeners();
  }
}
