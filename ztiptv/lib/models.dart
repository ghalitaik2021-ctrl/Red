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

class Channel {
  final String name;
  final String url;
  final String? logo;
  final String group;

  const Channel({
    required this.name,
    required this.url,
    required this.group,
    this.logo,
  });
}
