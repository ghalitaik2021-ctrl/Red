import 'package:flutter/material.dart';

import '../cloud.dart';
import '../models.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final list = await Cloud.adminList(_pw.text);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) =>
              AdminDevicesScreen(password: _pw.text, initial: list)));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Espace revendeur')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.admin_panel_settings, size: 64),
                const SizedBox(height: 16),
                TextField(
                  controller: _pw,
                  autofocus: true,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Mot de passe',
                    errorText: _error,
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _login(),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _login,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Connexion'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AdminDevicesScreen extends StatefulWidget {
  final String password;
  final List<DeviceRecord> initial;
  const AdminDevicesScreen(
      {super.key, required this.password, required this.initial});

  @override
  State<AdminDevicesScreen> createState() => _AdminDevicesScreenState();
}

class _AdminDevicesScreenState extends State<AdminDevicesScreen> {
  late List<DeviceRecord> _devices = widget.initial;
  String _query = '';
  bool _loading = false;

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await Cloud.adminList(widget.password);
      if (mounted) setState(() => _devices = list);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([DeviceRecord? d]) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => DeviceEditScreen(password: widget.password, device: d)));
    if (changed == true) _reload();
  }

  String _ago(DateTime? t) {
    if (t == null) return 'jamais connecté';
    final d = DateTime.now().difference(t.toLocal());
    if (d.inMinutes < 2) return 'en ligne';
    if (d.inHours < 1) return 'il y a ${d.inMinutes} min';
    if (d.inDays < 1) return 'il y a ${d.inHours} h';
    return 'il y a ${d.inDays} j';
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toUpperCase();
    final list = q.isEmpty
        ? _devices
        : _devices
            .where((d) =>
                d.mac.contains(q) || d.note.toUpperCase().contains(q))
            .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text('Appareils (${_devices.length})'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter un appareil'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Rechercher une MAC ou un client',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Aucun appareil'))
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 96),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final d = list[i];
                      final ok = d.active && d.playlists.isNotEmpty;
                      return ListTile(
                        leading: Icon(Icons.devices,
                            color: ok ? Colors.greenAccent : Colors.white38),
                        title: Text(d.mac,
                            style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold)),
                        subtitle: Text([
                          if (d.note.isNotEmpty) d.note,
                          '${d.playlists.length} playlist(s)',
                          if (!d.active) 'désactivé',
                          _ago(d.lastSeen),
                        ].join(' • ')),
                        trailing: const Icon(Icons.edit),
                        onTap: () => _edit(d),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class DeviceEditScreen extends StatefulWidget {
  final String password;
  final DeviceRecord? device;
  const DeviceEditScreen({super.key, required this.password, this.device});

  @override
  State<DeviceEditScreen> createState() => _DeviceEditScreenState();
}

class _DeviceEditScreenState extends State<DeviceEditScreen> {
  late final _mac = TextEditingController(text: widget.device?.mac ?? '');
  late final _note = TextEditingController(text: widget.device?.note ?? '');
  late bool _active = widget.device?.active ?? true;
  late final List<Playlist> _playlists = [...?widget.device?.playlists];
  bool _busy = false;

  static final _macRe = RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$');

  @override
  void dispose() {
    _mac.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _addPlaylist() async {
    final name = TextEditingController();
    final url = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter une playlist'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nom')),
            const SizedBox(height: 8),
            TextField(
                controller: url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                    labelText: 'Lien M3U', hintText: 'http://...')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ajouter')),
        ],
      ),
    );
    final u = url.text.trim();
    if (ok == true && u.startsWith('http')) {
      setState(() => _playlists.add(Playlist(
          id: '',
          name: name.text.trim().isEmpty
              ? 'Playlist ${_playlists.length + 1}'
              : name.text.trim(),
          url: u)));
    }
    name.dispose();
    url.dispose();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    final mac = _mac.text.trim().toUpperCase().replaceAll('-', ':');
    if (!_macRe.hasMatch(mac)) {
      _snack('Adresse MAC invalide (format AA:BB:CC:DD:EE:FF)');
      return;
    }
    setState(() => _busy = true);
    try {
      await Cloud.adminSave(widget.password,
          mac: mac,
          playlists: _playlists,
          note: _note.text.trim(),
          active: _active);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _snack(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final d = widget.device;
    if (d == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer cet appareil ?'),
        content: Text(d.mac),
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
    try {
      await Cloud.adminDelete(widget.password, d.mac);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _snack(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.device == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? 'Nouvel appareil' : 'Modifier l\'appareil'),
        actions: [
          if (!isNew)
            IconButton(onPressed: _delete, icon: const Icon(Icons.delete)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _mac,
            enabled: isNew,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Adresse MAC',
              hintText: 'AA:BB:CC:DD:EE:FF',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
              labelText: 'Client / note',
              hintText: 'Ex : Ahmed - expire le 01/06',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            value: _active,
            onChanged: (v) => setState(() => _active = v),
            title: const Text('Appareil activé'),
          ),
          const Divider(),
          Row(
            children: [
              const Expanded(
                child: Text('Playlists',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              TextButton.icon(
                onPressed: _addPlaylist,
                icon: const Icon(Icons.add),
                label: const Text('Ajouter'),
              ),
            ],
          ),
          if (_playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Aucune playlist'),
            ),
          for (var i = 0; i < _playlists.length; i++)
            Card(
              child: ListTile(
                title: Text(_playlists[i].name),
                subtitle: Text(_playlists[i].url,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _playlists.removeAt(i)),
                ),
              ),
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Enregistrer'),
          ),
        ],
      ),
    );
  }
}
