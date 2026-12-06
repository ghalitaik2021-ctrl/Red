import 'package:flutter/material.dart';

import '../models.dart';
import '../storage.dart';
import 'dashboard_screen.dart';

class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  List<Playlist> _playlists = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await Storage.playlists();
    if (mounted) {
      setState(() {
        _playlists = list;
        _loading = false;
      });
    }
  }

  Future<void> _edit([Playlist? existing]) async {
    final result = await showDialog<Playlist>(
      context: context,
      builder: (_) => _PlaylistDialog(existing: existing),
    );
    if (result == null) return;
    final list = [..._playlists];
    final i = list.indexWhere((p) => p.id == result.id);
    if (i >= 0) {
      if (list[i].url != result.url) await Storage.deleteCache(result.id);
      list[i] = result;
    } else {
      list.add(result);
    }
    await Storage.savePlaylists(list);
    setState(() => _playlists = list);
    if (i < 0 && list.length == 1) _open(result);
  }

  Future<void> _delete(Playlist p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer la playlist ?'),
        content: Text(p.name),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    final list = _playlists.where((e) => e.id != p.id).toList();
    await Storage.savePlaylists(list);
    await Storage.deleteCache(p.id);
    await Storage.setFavorites(p.id, {});
    if (await Storage.activeId() == p.id) await Storage.setActiveId(null);
    setState(() => _playlists = list);
  }

  Future<void> _open(Playlist p) async {
    await Storage.setActiveId(p.id);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => DashboardScreen(playlist: p)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes playlists',
            style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
      ),
      floatingActionButton: _playlists.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une playlist'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _playlists.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.live_tv, size: 96, color: scheme.primary),
                        const SizedBox(height: 16),
                        const Text('Bienvenue sur ZTIPTV',
                            style: TextStyle(
                                fontSize: 24, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        const Text(
                          'Ajoutez votre lien M3U pour commencer à regarder.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          autofocus: true,
                          onPressed: () => _edit(),
                          icon: const Icon(Icons.add),
                          label: const Text('Ajouter une playlist M3U'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  itemCount: _playlists.length,
                  itemBuilder: (_, i) {
                    final p = _playlists[i];
                    return Card(
                      child: ListTile(
                        autofocus: i == 0,
                        leading: CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          child: const Icon(Icons.playlist_play),
                        ),
                        title: Text(p.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(p.url,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => _open(p),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) =>
                              v == 'edit' ? _edit(p) : _delete(p),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'edit', child: Text('Modifier')),
                            PopupMenuItem(
                                value: 'delete', child: Text('Supprimer')),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

class _PlaylistDialog extends StatefulWidget {
  final Playlist? existing;
  const _PlaylistDialog({this.existing});

  @override
  State<_PlaylistDialog> createState() => _PlaylistDialogState();
}

class _PlaylistDialogState extends State<_PlaylistDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _url = TextEditingController(text: widget.existing?.url ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _save() {
    final url = _url.text.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      setState(() => _error = 'Le lien doit commencer par http:// ou https://');
      return;
    }
    final name = _name.text.trim().isEmpty ? 'Ma playlist' : _name.text.trim();
    final e = widget.existing;
    Navigator.pop(
      context,
      e == null
          ? Playlist(
              id: DateTime.now().millisecondsSinceEpoch.toString(),
              name: name,
              url: url)
          : e.copyWith(name: name, url: url),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Nouvelle playlist'
          : 'Modifier la playlist'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'Nom', hintText: 'Ex : Mon abonnement'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Lien M3U',
                hintText: 'http://...',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler')),
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
    );
  }
}
