import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device.dart';
import 'stalker.dart';

enum DlStatus { waiting, running, paused, done, failed }

/// One film / episode saved on the device to watch without Internet.
class DownloadTask {
  final String id;
  final String title;
  final String? poster;
  final String module; // 'vod'
  final String cmd;
  final int? episode;
  String path;
  int total;
  int received;
  DlStatus status;
  String? error;

  DownloadTask({
    required this.id,
    required this.title,
    required this.poster,
    required this.module,
    required this.cmd,
    required this.episode,
    required this.path,
    this.total = 0,
    this.received = 0,
    this.status = DlStatus.waiting,
    this.error,
  });

  double get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'poster': poster,
        'module': module,
        'cmd': cmd,
        'episode': episode,
        'path': path,
        'total': total,
        'received': received,
        'status': status.name,
        'error': error,
      };

  static DownloadTask fromJson(Map j) {
    var st = DlStatus.values.firstWhere((e) => e.name == j['status'],
        orElse: () => DlStatus.paused);
    // A download cut when the app closed is shown as paused.
    if (st == DlStatus.running || st == DlStatus.waiting) st = DlStatus.paused;
    return DownloadTask(
      id: '${j['id']}',
      title: '${j['title'] ?? ''}',
      poster: j['poster'] as String?,
      module: '${j['module'] ?? 'vod'}',
      cmd: '${j['cmd'] ?? ''}',
      episode: j['episode'] is int ? j['episode'] as int : null,
      path: '${j['path'] ?? ''}',
      total: (j['total'] as num?)?.toInt() ?? 0,
      received: (j['received'] as num?)?.toInt() ?? 0,
      status: st,
      error: j['error'] as String?,
    );
  }
}

class Downloads extends ChangeNotifier {
  Downloads._();
  static final Downloads instance = Downloads._();

  final List<DownloadTask> tasks = [];
  bool _loaded = false;
  DownloadTask? _active;
  http.Client? _client;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('downloads');
    if (raw != null) {
      try {
        for (final e in jsonDecode(raw) as List) {
          final t = DownloadTask.fromJson(e as Map);
          if (t.status == DlStatus.done && !File(t.path).existsSync()) continue;
          tasks.add(t);
        }
      } catch (_) {}
    }
    for (final t in tasks) {
      final f = File(t.path);
      if (t.status != DlStatus.done && f.existsSync()) t.received = f.lengthSync();
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        'downloads', jsonEncode(tasks.map((e) => e.toJson()).toList()));
  }

  static Future<Directory> _dir() async {
    Directory? base;
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {}
    base ??= await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/downloads');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  bool has(String id) => tasks.any((t) => t.id == id);

  /// Adds a film / episode to the queue. Returns false if already there.
  Future<bool> add({
    required String id,
    required String title,
    required String? poster,
    required String cmd,
    int? episode,
  }) async {
    await load();
    if (has(id)) return false;
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final dir = await _dir();
    tasks.insert(
      0,
      DownloadTask(
        id: id,
        title: title,
        poster: poster,
        module: 'vod',
        cmd: cmd,
        episode: episode,
        path: '${dir.path}/$safe.part',
      ),
    );
    await _save();
    notifyListeners();
    _next();
    return true;
  }

  void resume(DownloadTask t) {
    if (t.status == DlStatus.done || t.status == DlStatus.running) return;
    t.status = DlStatus.waiting;
    t.error = null;
    notifyListeners();
    _next();
  }

  void pause(DownloadTask t) {
    if (t == _active) {
      _client?.close(); // stops the transfer; handled in _run
    }
    t.status = DlStatus.paused;
    _save();
    notifyListeners();
  }

  Future<void> remove(DownloadTask t) async {
    if (t == _active) _client?.close();
    tasks.remove(t);
    try {
      final f = File(t.path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  int get usedBytes => tasks.fold(0, (a, t) => a + t.received);

  void _next() {
    if (_active != null) return;
    final i = tasks.lastIndexWhere((t) => t.status == DlStatus.waiting);
    if (i < 0) return;
    _run(tasks[i]);
  }

  Future<void> _run(DownloadTask t) async {
    _active = t;
    t.status = DlStatus.running;
    t.error = null;
    notifyListeners();
    final client = http.Client();
    _client = client;
    IOSink? sink;
    try {
      final stb = Session.stb;
      if (stb == null) throw StbException('Portail non connecté.');
      final urls = await stb.links(t.module, t.cmd, episode: t.episode);
      final url = urls.first;
      if (url.contains('.m3u8')) {
        throw StbException('Ce titre ne peut pas être téléchargé (flux en direct).');
      }
      final file = File(t.path);
      var start = file.existsSync() ? file.lengthSync() : 0;
      final req = http.Request('GET', Uri.parse(url));
      req.headers.addAll(Stalker.streamHeaders);
      if (start > 0) req.headers['Range'] = 'bytes=$start-';
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        start = 0; // server ignored the range: start again
      } else if (res.statusCode != 206) {
        throw StbException('Le serveur refuse le téléchargement (${res.statusCode}).');
      }
      final len = res.contentLength ?? 0;
      t.total = len > 0 ? start + len : t.total;
      t.received = start;
      sink = file.openWrite(mode: start > 0 ? FileMode.append : FileMode.write);
      await for (final chunk in res.stream) {
        if (t.status != DlStatus.running) break;
        sink.add(chunk);
        t.received += chunk.length;
        final now = DateTime.now();
        if (now.difference(_lastSave) > const Duration(milliseconds: 700)) {
          _lastSave = now;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (t.status == DlStatus.running) {
        if (t.total > 0 && t.received < t.total) {
          throw StbException('Connexion coupée. Appuyez sur ▶ pour reprendre.');
        }
        final ext = url.toLowerCase().contains('.mkv')
            ? 'mkv'
            : url.toLowerCase().contains('.avi')
                ? 'avi'
                : 'mp4';
        final done = t.path.replaceAll(RegExp(r'\.part$'), '.$ext');
        await file.rename(done);
        t.path = done;
        t.total = t.received;
        t.status = DlStatus.done;
      }
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      if (t.status == DlStatus.running) {
        t.status = DlStatus.failed;
        t.error = e is StbException
            ? e.message
            : 'Connexion coupée. Appuyez sur ▶ pour reprendre.';
      }
    } finally {
      client.close();
      _client = null;
      _active = null;
      await _save();
      notifyListeners();
      _next();
    }
  }
}

String formatBytes(int b) {
  if (b <= 0) return '0 Mo';
  final mb = b / (1024 * 1024);
  if (mb < 1024) return '${mb.toStringAsFixed(0)} Mo';
  return '${(mb / 1024).toStringAsFixed(2)} Go';
}
