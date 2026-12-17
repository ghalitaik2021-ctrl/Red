import 'package:flutter/material.dart';

import '../downloads.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final _dl = Downloads.instance;

  @override
  void initState() {
    super.initState();
    _dl.addListener(_changed);
    _dl.load();
  }

  @override
  void dispose() {
    _dl.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _play(DownloadTask t) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(items: [
        PlayItem(title: t.title, resolve: () async => [t.path]),
      ]),
    ));
  }

  Future<void> _delete(DownloadTask t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Supprimer ce téléchargement ?'),
        content: Text(t.title),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          FilledButton(
              autofocus: true,
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok == true) await _dl.remove(t);
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _dl.tasks;
    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            StbTopBar(
              title: 'Téléchargements',
              actions: [
                Text('Espace utilisé : ${formatBytes(_dl.usedBytes)}',
                    style: const TextStyle(color: kMuted, fontSize: 12)),
              ],
            ),
            Expanded(
              child: tasks.isEmpty
                  ? const StbMessage(
                      icon: Icons.download_for_offline_outlined,
                      text:
                          'Aucun téléchargement.\nDans Vidéo Club ou Séries, ouvrez un titre puis « Télécharger ».\nIdéal avant un voyage : regardez ensuite sans Internet.')
                  : ListView.separated(
                      padding: const EdgeInsets.all(14),
                      itemCount: tasks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _tile(tasks[i], i == 0),
                    ),
            ),
            Container(
              padding: const EdgeInsets.all(10),
              color: const Color(0x55000000),
              child: const Text(
                'Gardez l\'application ouverte pendant le téléchargement. S\'il est coupé, appuyez sur ▶ pour reprendre.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kMuted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(DownloadTask t, bool first) {
    final done = t.status == DlStatus.done;
    String sub = '';
    switch (t.status) {
      case DlStatus.done:
        sub = 'Prêt à regarder hors ligne · ${formatBytes(t.total)}';
      case DlStatus.running:
        sub = t.total > 0
            ? '${(t.progress * 100).toStringAsFixed(0)} % · ${formatBytes(t.received)} / ${formatBytes(t.total)}'
            : 'Téléchargement… ${formatBytes(t.received)}';
      case DlStatus.waiting:
        sub = 'En attente…';
      case DlStatus.paused:
        sub = 'En pause · ${formatBytes(t.received)}${t.total > 0 ? ' / ${formatBytes(t.total)}' : ''}';
      case DlStatus.failed:
        sub = t.error ?? 'Erreur';
    }
    return StbFocus(
      autofocus: first,
      onTap: () {
        if (done) {
          _play(t);
        } else if (t.status == DlStatus.running || t.status == DlStatus.waiting) {
          _dl.pause(t);
        } else {
          _dl.resume(t);
        }
      },
      onLongPress: () => _delete(t),
      builder: (context, f) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: f ? kPanelLight : kPanel.withOpacity(0.9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: f ? kAccent : kLine, width: f ? 2 : 1),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: NetImage(
                  url: t.poster,
                  width: 54,
                  height: 78,
                  fit: BoxFit.cover,
                  fallback: Icons.movie_outlined),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: kText,
                          fontSize: 15,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (!done && t.total > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: t.progress,
                          minHeight: 5,
                          color: kAccent,
                          backgroundColor: kPanelLight,
                        ),
                      ),
                    ),
                  Text(sub,
                      maxLines: 2,
                      style: TextStyle(
                          color: t.status == DlStatus.failed
                              ? Colors.redAccent
                              : done
                                  ? const Color(0xFF3DDC84)
                                  : kMuted,
                          fontSize: 12.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              done
                  ? Icons.play_circle_fill
                  : (t.status == DlStatus.running || t.status == DlStatus.waiting)
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_outline,
              color: kAccent,
              size: 34,
            ),
            IconButton(
              tooltip: 'Supprimer',
              color: kMuted,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(t),
            ),
          ],
        ),
      ),
    );
  }
}
