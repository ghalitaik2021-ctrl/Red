import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../config.dart';
import '../device.dart';
import '../video_quality.dart';
import '../stalker.dart';
import '../widgets/cards.dart';
import '../widgets/stb.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _mac = '';
  String _link = '';
  bool _busy = false;
  List<Portal> _portals = [];
  String? _connecting;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final mac = await Device.mac();
    final link = await Device.editLink();
    final portals = await Device.allPortals(refresh: false);
    if (!mounted) return;
    setState(() {
      _mac = mac;
      _link = link;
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
        ? (isM3u ? 'Aucune liste pour cette MAC.' : 'Aucun portail pour cette MAC.')
        : '${portals.length} ${isM3u ? 'liste(s)' : 'portail(s)'}.');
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

  Future<void> _add() => _edit(null);

  /// Add a new portal/list (old == null) or change an existing one.
  Future<void> _edit(Portal? old) async {
    if (old != null && !await _askPin(old)) return;
    final name = TextEditingController(text: old?.name ?? '');
    final url = TextEditingController(text: old?.url ?? 'http://');
    final pin = TextEditingController(text: old?.pin ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: Text(old != null
            ? (isM3u ? 'Modifier la liste' : 'Modifier le portail')
            : (isM3u ? 'Ajouter une liste M3U' : 'Ajouter un portail')),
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
                maxLines: isM3u ? 3 : 1,
                decoration: InputDecoration(
                  labelText: isM3u ? 'Lien M3U' : 'Lien du portail',
                  hintText: isM3u
                      ? 'http://serveur:8080/get.php?username=…&password=…&type=m3u_plus'
                      : 'http://exemple.com:8080/c/',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pin,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Mot de passe (facultatif)',
                  helperText:
                      'Protège la liste : il faudra ce mot de passe pour voir le lien, la modifier ou la supprimer.',
                  helperMaxLines: 3,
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
        name: name.text.trim().isEmpty
            ? (isM3u ? 'Ma liste' : 'Mon portail')
            : name.text.trim(),
        url: u,
        pin: pin.text.trim());
    final local = await Device.localPortals();
    final at = old == null ? -1 : local.indexWhere((e) => e.url == old.url);
    local.removeWhere((e) =>
        Stalker.normalize(e.url) == u || (old != null && e.url == old.url));
    if (at >= 0 && at <= local.length) {
      local.insert(at, p);
    } else {
      local.add(p);
    }
    await Device.saveLocalPortals(local);
    await _init();
    // Reconnect when it is new, or when the edited one was the active portal.
    if (old == null || Session.portal?.url == old.url || old.url != u) {
      _connect(p);
    }
  }

  Future<void> _delete(Portal p) async {
    final local = await Device.localPortals();
    local.removeWhere((e) => e.url == p.url);
    await Device.saveLocalPortals(local);
    await _init();
    _toast(isM3u ? 'Liste supprimée.' : 'Portail supprimé.');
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
                  _qualityCard(),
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
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _big('MAC virtuelle', _mac),
        if (Session.account != null) ...[
          const SizedBox(height: 14),
          _big('Expiration', Session.account!),
        ],
      ],
    );
    final qr = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(isM3u ? 'Scannez pour ajouter vos listes' : 'Scannez pour modifier les portails',
            style: TextStyle(color: kMuted, fontSize: 13)),
        const SizedBox(height: 10),
        if (_link.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(8)),
            child: QrImageView(data: _link, size: 170, padding: EdgeInsets.zero),
          ),
        const SizedBox(height: 8),
        SizedBox(
          width: 260,
          child: SelectableText(_link,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kText, fontSize: 11)),
        ),
      ],
    );
    return StbPanel(
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth > 560
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [Expanded(child: info), qr],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [info, const SizedBox(height: 18), Center(child: qr)],
              ),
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
                child: Text(isM3u ? 'Listes M3U' : 'Portails',
                    style: TextStyle(
                        color: kText,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Actualiser',
                color: kAccent,
                onPressed: _busy ? null : _refresh,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: kAccent))
                    : const Icon(Icons.refresh),
              ),
              const SizedBox(width: 4),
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
                  isM3u
                      ? 'Aucune liste. Ajoutez votre lien M3U ici, ou scannez le QR code pour l\'ajouter depuis votre téléphone.'
                      : 'Aucun portail. Ajoutez le lien ici, ou scannez le QR code pour l\'ajouter depuis votre téléphone.',
                  style: TextStyle(color: kMuted)),
            ),
          for (final p in _portals)
            Row(children: [
              Expanded(child: StbRow(
              leadingWidget: Icon(
                  p.remote
                      ? Icons.cloud_outlined
                      : p.locked
                          ? Icons.lock_rounded
                          : Icons.link,
                  color: kMuted,
                  size: 20),
              // Locked list: the link stays hidden.
              text: p.locked ? p.name : '${p.name}   —   ${p.url}',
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
            )),
              if (!p.remote) ...[
                const SizedBox(width: 6),
                _actionButton(Icons.edit_outlined, 'Modifier', kAccent,
                    () => _edit(p)),
                const SizedBox(width: 4),
                _actionButton(Icons.delete_outline, 'Supprimer',
                    Colors.redAccent, () => _confirmDelete(p)),
              ] else
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Tooltip(
                    message: 'Ajouté à distance (modifiable sur smartztr.com)',
                    child: Icon(Icons.lock_outline, color: kMuted, size: 18),
                  ),
                ),
            ]),
          if (Session.error != null && Session.portal != null) ...[
            const SizedBox(height: 8),
            Text('Erreur : ${Session.error}',
                style: const TextStyle(color: Colors.redAccent)),
          ],
        ],
      ),
    );
  }

  /// Big focusable button: works with a finger and with a TV remote.
  Widget _actionButton(
      IconData icon, String tip, Color color, VoidCallback onTap) {
    return Material(
      color: kPanelLight,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        focusColor: color.withOpacity(0.35),
        onTap: onTap,
        child: Tooltip(
          message: tip,
          child: SizedBox(
              width: 46, height: 46, child: Icon(icon, color: color, size: 22)),
        ),
      ),
    );
  }

  /// Locked list: asks its password. True when it is right (or no password).
  Future<bool> _askPin(Portal p) async {
    if (!p.locked) return true;
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Liste protégée'),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Mot de passe'),
          onSubmitted: (_) => Navigator.pop(d, true),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Annuler')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kAccent, foregroundColor: kOnAccent),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Valider')),
        ],
      ),
    );
    if (ok != true) return false;
    if (c.text.trim() == p.pin) return true;
    _toast('Mot de passe incorrect.');
    return false;
  }

  Future<void> _confirmDelete(Portal p) async {
    if (!await _askPin(p)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kPanel,
        title: Text(isM3u ? 'Supprimer cette liste ?' : 'Supprimer ce portail ?'),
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

  Widget _qualityCard() {
    return Column(children: [
      _decoderCard(),
      const SizedBox(height: 16),
      _enhancedCard(),
    ]);
  }

  Widget _decoderCard() {
    return StbPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Décodage vidéo',
              style: TextStyle(color: kText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text(
              '« Recommandé » marche sur la plupart des TV et box. '
              'Si l\'image se fige ou fait des carrés alors que le son continue, '
              'essayez « Direct », puis « Compatible », puis « Logiciel ». '
              'Le changement s\'applique à la prochaine chaîne ouverte.',
              style: TextStyle(color: kMuted, fontSize: 12.5)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (id, label) in VideoQuality.decoders)
              Pill(
                text: label,
                selected: VideoQuality.decoder == id,
                onTap: () async {
                  await VideoQuality.setDecoder(id);
                  if (mounted) setState(() {});
                },
              ),
          ]),
        ],
      ),
    );
  }

  Widget _enhancedCard() {
    return StbPanel(
      padding: const EdgeInsets.all(6),
      child: Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
        value: VideoQuality.enhanced,
        activeColor: kAccent,
        onChanged: (v) async {
          await VideoQuality.setEnhanced(v);
          if (mounted) setState(() {});
        },
        title: const Text('Image améliorée',
            style: TextStyle(color: kText, fontWeight: FontWeight.w700)),
        subtitle: const Text(
            'Image plus nette et plus propre (moins de bandes de couleur). '
            'Recommandé sur les TV et téléphones récents. '
            'Si la vidéo saccade, désactivez-la.',
            style: TextStyle(color: kMuted, fontSize: 12.5)),
        ),
      ),
    );
  }

  Widget _helpCard() {
    return StbPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Comment activer',
              style: TextStyle(
                  color: kAccent, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            isM3u
                ? '1. Ajoutez votre lien M3U : bouton « Ajouter », ou scannez le QR code.\n'
                    '2. Après le QR code, appuyez sur ⟳ puis choisissez la liste.\n'
                    'Appui long sur une liste ajoutée ici pour la supprimer.'
                : '1. Ajoutez l\'adresse MAC ci-dessus sur votre serveur (portail).\n'
                    '2. Ajoutez le lien du portail : bouton « Ajouter », ou scannez le QR code.\n'
                    '3. Après le QR code, appuyez sur ⟳ puis choisissez le portail.\n'
                    'Appui long sur un portail ajouté ici pour le supprimer.',
            style: const TextStyle(color: kText, height: 1.5),
          ),
        ],
      ),
    );
  }
}
