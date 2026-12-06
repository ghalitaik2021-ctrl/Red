import 'package:flutter/material.dart';

import '../cloud.dart';
import '../main.dart';
import '../models.dart';
import '../storage.dart';
import 'admin_screen.dart';
import 'dashboard_screen.dart';

/// Shows the device MAC and the playlists the reseller linked to it.
class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  String _mac = '';
  List<Playlist> _playlists = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final mac = await Cloud.deviceMac();
    List<Playlist> list;
    String? error;
    try {
      list = await Cloud.devicePlaylists(mac);
      await Storage.savePlaylists(list);
    } catch (e) {
      error = e.toString();
      list = await Storage.playlists();
    }
    if (!mounted) return;
    setState(() {
      _mac = mac;
      _playlists = list;
      _error = error;
      _loading = false;
    });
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
        title: const ZtLogo(size: 22),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const Text('Adresse MAC de cet appareil',
                            style: TextStyle(color: Colors.white60)),
                        const SizedBox(height: 8),
                        SelectableText(
                          _mac,
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                            color: scheme.primary,
                          ),
                        ),
                        if (_playlists.isEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Envoyez cette adresse MAC à votre revendeur pour activer l\'application, puis appuyez sur Actualiser.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.orangeAccent)),
                  ),
                const SizedBox(height: 12),
                if (_playlists.isEmpty)
                  FilledButton.icon(
                    autofocus: true,
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Actualiser'),
                  )
                else ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('Vos playlists',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  for (var i = 0; i < _playlists.length; i++)
                    Card(
                      child: ListTile(
                        autofocus: i == 0,
                        leading: const Icon(Icons.playlist_play),
                        title: Text(_playlists[i].name),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(_playlists[i]),
                      ),
                    ),
                ],
                const SizedBox(height: 32),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const AdminLoginScreen())),
                  icon: const Icon(Icons.admin_panel_settings, size: 18),
                  label: const Text('Espace revendeur'),
                ),
              ],
            ),
    );
  }
}
