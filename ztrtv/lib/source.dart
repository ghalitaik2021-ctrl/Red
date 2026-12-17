import 'stalker.dart';

/// What the screens need from a content source (portal or M3U playlist).
abstract class Source {
  Future<void> connect();
  void dispose();
  Future<String?> accountInfo();

  Future<List<Genre>> liveGenres();
  Future<List<StbChannel>?> allChannels();
  Future<List<StbChannel>> channelsOfGenre(String genreId);
  Future<List<EpgEntry>> shortEpg(String channelId);

  /// Stream URLs, best first. [module] is 'itv' or 'vod'.
  Future<List<String>> links(String module, String cmd, {int? episode});
  Future<String> link(String module, String cmd, {int? episode});

  Future<List<ArchiveProgram>> archiveDay(StbChannel ch, DateTime day);
  Future<List<String>> archiveLinks(StbChannel ch, ArchiveProgram p);

  Future<List<Genre>> vodCategories(String module);
  Future<VodPage<VodItem>> vodPage(String module, String categoryId, int page,
      {String search = ''});
  /// Every film or series of the playlist, for the search.
  Future<List<VodItem>> allVod(String module);
  Future<List<Season>> seasons(VodItem item);
}
