import 'package:flutter/material.dart';

import '../device.dart';
import '../source.dart';
import '../stalker.dart';
import '../widgets/stb.dart';
import 'player_screen.dart';

/// Replay (catch-up): programmes already broadcast on a channel.
class ReplayScreen extends StatefulWidget {
  final StbChannel channel;
  const ReplayScreen({super.key, required this.channel});

  @override
  State<ReplayScreen> createState() => _ReplayScreenState();
}

class _ReplayScreenState extends State<ReplayScreen> {
  final Source _stb = Session.stb!;
  late final List<DateTime> _days;
  int _day = 0;
  bool _loading = true;
  String? _error;
  List<ArchiveProgram> _progs = const [];
  int _loadId = 0;

  static const _wd = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final n = widget.channel.archiveDays.clamp(1, 14);
    _days = [for (var i = 0; i <= n; i++) today.subtract(Duration(days: i))];
    _load();
  }

  String _dayLabel(int i) {
    if (i == 0) return 'Aujourd\'hui';
    if (i == 1) return 'Hier';
    final d = _days[i];
    return '${_wd[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  }

  Future<void> _load() async {
    final id = ++_loadId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _stb.archiveDay(widget.channel, _days[_day]);
      if (id != _loadId || !mounted) return;
      final now = DateTime.now();
      setState(() {
        _progs = list.where((p) => p.start.isBefore(now)).toList();
        _loading = false;
      });
    } on StbException catch (e) {
      if (id != _loadId || !mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _play(ArchiveProgram p) {
    final ch = widget.channel;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(items: [
        PlayItem(
          title: '${ch.name} · ${hhmm(p.start)} ${p.title}',
          resolve: () => _stb.archiveLinks(ch, p),
        ),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 700;
    final days = StbPanel(
      child: ListView.builder(
        scrollDirection: wide ? Axis.vertical : Axis.horizontal,
        itemCount: _days.length,
        itemBuilder: (context, i) => SizedBox(
          width: wide ? null : 140,
          child: StbRow(
            text: _dayLabel(i),
            selected: i == _day,
            autofocus: i == 0,
            onTap: () {
              setState(() => _day = i);
              _load();
            },
          ),
        ),
      ),
    );
    final list = StbPanel(
      child: _loading
          ? const StbLoading(text: 'Chargement du programme…')
          : _error != null
              ? StbMessage(
                  icon: Icons.error_outline,
                  text: _error!,
                  action: 'Réessayer',
                  onAction: _load)
              : _progs.isEmpty
                  ? const StbMessage(
                      icon: Icons.history_toggle_off,
                      text: 'Aucun programme enregistré pour ce jour.')
                  : ListView.builder(
                      itemCount: _progs.length,
                      itemBuilder: (context, i) {
                        final p = _progs[i];
                        final live = p.end.isAfter(DateTime.now());
                        return StbRow(
                          leading: hhmm(p.start),
                          text: p.title.isEmpty ? 'Programme' : p.title,
                          trailing: Icon(
                              live ? Icons.fiber_manual_record : Icons.play_arrow,
                              size: 18,
                              color: live ? Colors.redAccent : kAccent),
                          onTap: () => _play(p),
                        );
                      },
                    ),
    );
    return Scaffold(
      body: StbBackground(
        child: Column(
          children: [
            StbTopBar(title: 'Replay · ${widget.channel.name}'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 220, child: days),
                          const SizedBox(width: 10),
                          Expanded(child: list),
                        ],
                      )
                    : Column(
                        children: [
                          SizedBox(height: 60, child: days),
                          const SizedBox(height: 8),
                          Expanded(child: list),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
