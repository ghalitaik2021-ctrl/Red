import 'package:flutter/material.dart';

import '../cloud.dart';
import '../main.dart';
import '../models.dart';
import '../storage.dart';
import 'dashboard_screen.dart';

/// Shows the device MAC + Device Key, the website where the customer adds a
/// playlist, and the playlists linked to this device.
class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  String _mac = '';
  String _key = '';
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
    final key = await Cloud.deviceKey();
    List<Playlist> list;
    String? error;
    try {
      list = await Cloud.devicePlaylists();
      await Storage.savePlaylists(list);
    } catch (e) {
      error = e.toString();
      list = await Storage.playlists();
    }
    if (!mounted) return;
    setState(() {
      _mac = mac;
      _key = key;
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

  Widget _info(String label, String value, Color color, {double size = 28}) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white60)),
        const SizedBox(height: 4),
        SelectableText(
          value,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
            color: color,
          ),
        ),
      ],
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
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            _info('Adresse MAC', _mac, scheme.primary),
                            const SizedBox(height: 16),
                            _info('Device Key', _key, Colors.amber),
                            const Divider(height: 36),
                            const Text(
                              'Pour ajouter votre playlist, allez sur :',
                              style: TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 6),
                            const SelectableText(
                              websiteLabel,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Entrez votre adresse MAC et votre Device Key, ajoutez votre lien M3U, puis appuyez sur Actualiser.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white60),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style:
                                const TextStyle(color: Colors.orangeAccent)),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      autofocus: _playlists.isEmpty,
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Actualiser'),
                    ),
                    if (_playlists.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.only(top: 24, bottom: 8),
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
                  ],
                ),
              ),
            ),
    );
  }
}
