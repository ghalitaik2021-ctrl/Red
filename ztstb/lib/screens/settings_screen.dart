import 'package:flutter/material.dart';

import '../device.dart';
import '../stalker.dart';
import '../widgets/stb.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _mac = '';
  String _key = '';
  List<Portal> _portals = [];
  bool _busy = false;
  String? _connecting;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final mac = await Device.mac();
    final key = await Device.key();
    final portals = await Device.allPortals(refresh: false);
    if (!mounted) return;
    setState(() {
      _mac = mac;
      _key = key;
      _portals = portals;
    });
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    final portals = await Device.allPortals();
    if (!mounted) return;
    setState(() {
      _portals = portals;
      _busy = false;
    });
    _toast(portals.isEmpty
        ? 'Aucun portail trouvé pour cette MAC.'
        : '${portals.length} portail(s) trouvé(s).');
  }

  Future<void> _connect(Portal p) async {
    setState(() => _connecting = p.url);
    await Session.open(p);
    if (!mounted) return;
    setState(() => _connecting = null);
    _toast(Session.error == null
        ? 'Connecté à ${p.name}'
        : 'Erreur : ${Session.error}');
  }

  void _toast(String m) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final url = TextEditingController(text: 'http://');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Ajouter un portail'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nom'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Lien du portail',
                  hintText: 'http://exemple.com:8080/c/',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kAccent, foregroundColor: kOnAccent),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Enregistrer')),
        ],
      ),
    );
    final u = Stalker.normalize(url.text);
    if (ok != true || u.length < 12) return;
    final p = Portal(
        name: name.text.trim().isEmpty ? 'Mon portail' : name.text.trim(),
        url: u);
    final local = await Device.localPortals();
    local.removeWhere((e) => Stalker.normalize(e.url) == u);
    local.add(p);
    await Device.saveLocalPortals(local);
    await _init();
    _connect(p);
  }

  Future<void> _delete(Portal p) async {
    final local = await Device.localPortals();
    local.removeWhere((e) => e.url == p.url);
    await Device.saveLocalPortals(local);
    await _init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            const StbTopBar(title: 'Paramètres'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _deviceCard(),
                  const SizedBox(height: 16),
                  _portalsCard(),
                  const SizedBox(height: 16),
                  _helpCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deviceCard() {
    return StbPanel(
      padding: const EdgeInsets.all(18),
      child: Wrap(
        spacing: 40,
        runSpacing: 14,
        children: [
          _big('Adresse MAC', _mac),
          _big('Device Key', _key),
          if (Session.account != null) _big('Expiration', Session.account!),
        ],
      ),
    );
  }

  Widget _big(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 4),
          SelectableText(value,
              style: const TextStyle(
                  color: kAccent,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'monospace',
                  letterSpacing: 1)),
        ],
      );

  Widget _portalsCard() {
    final active = Session.portal?.url;
    return StbPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Portails',
                    style: TextStyle(
                        color: kText,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
              ),
              TextButton.icon(
                onPressed: _busy ? null : _refresh,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: kAccent))
                    : const Icon(Icons.cloud_sync_outlined),
                label: const Text('Actualiser'),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                autofocus: _portals.isEmpty,
                style: FilledButton.styleFrom(
                    backgroundColor: kAccent, foregroundColor: kOnAccent),
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Ajouter'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_portals.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                  'Aucun portail. Ajoutez le lien ici, ou depuis le site avec votre MAC et votre Device Key.',
                  style: TextStyle(color: kMuted)),
            ),
          for (final p in _portals)
            StbRow(
              leadingWidget: Icon(
                  p.remote ? Icons.cloud_outlined : Icons.link,
                  color: kMuted,
                  size: 20),
              text: '${p.name}   —   ${p.url}',
              selected: p.url == active,
              trailing: _connecting == p.url
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: kAccent))
                  : p.url == active
                      ? Icon(
                          Session.error == null
                              ? Icons.check_circle
                              : Icons.error,
                          color: Session.error == null
                              ? const Color(0xFF3DDC84)
                              : Colors.redAccent,
                          size: 20)
                      : null,
              onTap: () => _connect(p),
              onLongPress: p.remote ? null : () => _confirmDelete(p),
            ),
          if (Session.error != null && Session.portal != null) ...[
            const SizedBox(height: 8),
            Text('Erreur : ${Session.error}',
                style: const TextStyle(color: Colors.redAccent)),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDelete(Portal p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Supprimer ce portail ?'),
        content: Text(p.name),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok == true) _delete(p);
  }

  Widget _helpCard() {
    return StbPanel(
      padding: const EdgeInsets.all(16),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Comment activer',
              style: TextStyle(
                  color: kAccent, fontSize: 16, fontWeight: FontWeight.w700)),
          SizedBox(height: 8),
          Text(
            '1. Donnez l\'adresse MAC ci-dessus à votre fournisseur pour qu\'il l\'active sur son portail.\n'
            '2. Ajoutez le lien du portail avec le bouton « Ajouter », ou à distance sur le site '
            '$websiteLabel avec la MAC et la Device Key.\n'
            '3. Appuyez sur « Actualiser » puis choisissez le portail.\n'
            'Appui long sur un portail ajouté ici pour le supprimer.',
            style: TextStyle(color: kText, height: 1.5),
          ),
        ],
      ),
    );
  }
}
