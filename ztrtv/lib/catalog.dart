import 'device.dart';
import 'source.dart';
import 'stalker.dart';

/// Content of the open playlist, loaded once and shared by every tab.
/// A failed load is forgotten so that it can be tried again.
class Catalog {
  static Source? _for;
  static final Map<String, Future<Object?>> _memo = {};
  static final Map<String, (DateTime, List<EpgEntry>)> _epg = {};

  static Source get _src {
    final s = Session.stb!;
    if (!identical(s, _for)) {
      _for = s;
      _memo.clear();
      _epg.clear();
    }
    return s;
  }

  static Future<T> _once<T>(String key, Future<T> Function(Source s) load) {
    final s = _src;
    final f = _memo[key];
    if (f != null) return f.then((v) => v as T);
    final n = load(s);
    _memo[key] = n;
    n.then((_) {}, onError: (_) {
      _memo.remove(key);
    });
    return n;
  }

  static Future<List<Genre>> liveGenres() =>
      _once('genres', (s) async => _adultLast(await s.liveGenres()));

  static Future<List<StbChannel>> channels() => _once('channels', (s) async {
        final list = [...?await s.allChannels()];
        list.sort((a, b) => a.number.compareTo(b.number));
        return list;
      });

  static Future<List<Genre>> categories(String module) =>
      _once('cats:$module',
          (s) async => _adultLast(await s.vodCategories(module)));

  static Future<List<VodItem>> firstPage(String module, String cat) =>
      _once('page:$module:$cat', (s) async => (await s.vodPage(module, cat, 1)).items);

  static Future<List<VodItem>> all(String module) =>
      _once('all:$module', (s) => s.allVod(module));

  static Future<List<EpgEntry>> epg(String channelId) async {
    final s = _src;
    final c = _epg[channelId];
    if (c != null && DateTime.now().difference(c.$1).inMinutes < 5) return c.$2;
    final list = await s.shortEpg(channelId);
    _epg[channelId] = (DateTime.now(), list);
    return list;
  }

  static final _adult = RegExp(r'xxx|adult|porn|\+\s?18|18\s?\+', caseSensitive: false);

  static List<Genre> _adultLast(List<Genre> l) => [
        ...l.where((g) => !isAdult(g.title)),
        ...l.where((g) => isAdult(g.title)),
      ];

  /// Adult categories never show up on the home page.
  static bool isAdult(String title) => _adult.hasMatch(title);
}
