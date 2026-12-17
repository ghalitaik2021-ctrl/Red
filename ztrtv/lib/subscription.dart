import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Abonnement de l'appareil (essai 7 jours, puis activation par un revendeur).
class Subscription {
  static const _url = 'https://jydjaztpyieaaunzmftk.supabase.co';
  static const _key = 'sb_publishable_pSz_ApDvvtrY5JbuAPFvlA_ZNjaEkf-';

  final String status; // trial | active | expired
  final bool lifetime;
  final DateTime? expiresAt;
  final DateTime? trialEnds;

  const Subscription(
      {required this.status,
      required this.lifetime,
      this.expiresAt,
      this.trialEnds});

  bool get blocked => status == 'expired';

  static Subscription? current;

  static Subscription _parse(Map j) => Subscription(
        status: (j['status'] ?? 'trial').toString(),
        lifetime: j['lifetime'] == true,
        expiresAt: DateTime.tryParse((j['expires_at'] ?? '').toString()),
        trialEnds: DateTime.tryParse((j['trial_ends'] ?? '').toString()),
      );

  /// Asks the server. Offline: last known answer (re-checked against dates).
  /// Returns null when the panel is not installed yet (app stays usable).
  static Future<Subscription?> check(String app, String mac) async {
    final p = await SharedPreferences.getInstance();
    final cacheKey = 'sub:$app';
    try {
      final res = await http
          .post(
            Uri.parse('$_url/rest/v1/rpc/app_status'),
            headers: {'apikey': _key, 'Content-Type': 'application/json'},
            body: jsonEncode({'p_app': app, 'p_mac': mac}),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 404) return current = null;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final j = jsonDecode(utf8.decode(res.bodyBytes));
        if (j is Map) {
          await p.setString(cacheKey, jsonEncode(j));
          return current = _parse(j);
        }
      }
    } catch (_) {}
    final raw = p.getString(cacheKey);
    if (raw == null) return current = null;
    final s = _parse(jsonDecode(raw) as Map);
    final now = DateTime.now();
    var status = s.status;
    if (!s.lifetime) {
      if (status == 'active' && s.expiresAt != null && s.expiresAt!.isBefore(now)) {
        status = 'expired';
      }
      if (status == 'trial' && s.trialEnds != null && s.trialEnds!.isBefore(now)) {
        status = 'expired';
      }
    }
    return current = Subscription(
        status: status,
        lifetime: s.lifetime,
        expiresAt: s.expiresAt,
        trialEnds: s.trialEnds);
  }

  static String _d(DateTime d) {
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year}';
  }

  /// Short text for status bars.
  String get label {
    if (lifetime) return 'Activé à vie';
    if (status == 'active' && expiresAt != null) {
      return 'Activé jusqu\'au ${_d(expiresAt!)}';
    }
    if (status == 'trial' && trialEnds != null) {
      final days = trialEnds!.difference(DateTime.now()).inHours / 24;
      final n = days.ceil().clamp(0, 999);
      return 'Essai gratuit : $n jour${n > 1 ? 's' : ''} restant${n > 1 ? 's' : ''}';
    }
    return 'Expiré';
  }
}

/// Full screen shown when the trial / subscription is over.
class ExpiredScreen extends StatefulWidget {
  final String app;
  final String appName;
  final String mac;
  final Color accent;
  final Color background;
  final Widget Function() next;

  const ExpiredScreen({
    super.key,
    required this.app,
    required this.appName,
    required this.mac,
    required this.accent,
    required this.background,
    required this.next,
  });

  @override
  State<ExpiredScreen> createState() => _ExpiredScreenState();
}

class _ExpiredScreenState extends State<ExpiredScreen> {
  bool _busy = false;
  String? _msg;

  Future<void> _retry() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    final s = await Subscription.check(widget.app, widget.mac);
    if (!mounted) return;
    if (s == null || !s.blocked) {
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute(builder: (_) => widget.next()));
      return;
    }
    setState(() {
      _busy = false;
      _msg = 'Toujours pas activé. Réessayez après l\'activation.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Subscription.current;
    final trialOver = s != null && s.expiresAt == null;
    return Scaffold(
      backgroundColor: widget.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_clock, size: 64, color: widget.accent),
                  const SizedBox(height: 16),
                  Text(
                    trialOver
                        ? 'Votre essai gratuit est terminé'
                        : 'Votre abonnement a expiré',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Contactez votre revendeur, ou payez en ligne sur smartztr.com/activer pour activer ${widget.appName} sur cet appareil.\n1 an ou à vie.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, height: 1.4),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: widget.accent, width: 2),
                    ),
                    child: Column(
                      children: [
                        const Text('Adresse MAC',
                            style: TextStyle(color: Colors.white60)),
                        const SizedBox(height: 4),
                        SelectableText(widget.mac,
                            style: TextStyle(
                                color: widget.accent,
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                fontFamily: 'monospace',
                                letterSpacing: 1)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    autofocus: true,
                    style: FilledButton.styleFrom(
                      backgroundColor: widget.accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 28, vertical: 16),
                    ),
                    onPressed: _busy ? null : _retry,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh),
                    label: const Text('J\'ai activé, vérifier',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  if (_msg != null) ...[
                    const SizedBox(height: 12),
                    Text(_msg!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
