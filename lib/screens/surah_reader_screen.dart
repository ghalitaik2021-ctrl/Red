import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/quran_api.dart';
import '../widgets/error_view.dart';

class SurahReaderScreen extends StatefulWidget {
  final Surah surah;
  final int startAyah;

  const SurahReaderScreen({super.key, required this.surah, this.startAyah = 1});

  @override
  State<SurahReaderScreen> createState() => _SurahReaderScreenState();
}

class _SurahReaderScreenState extends State<SurahReaderScreen> {
  final AudioPlayer _player = AudioPlayer();
  final List<GlobalKey> _keys = [];
  StreamSubscription<int?>? _indexSub;

  List<Ayah>? _ayahs;
  String? _error;
  String _reciter = reciters.first.id;
  double _fontSize = 26;
  int? _playingIndex;
  bool _sourceReady = false;

  @override
  void initState() {
    super.initState();
    _indexSub = _player.currentIndexStream.listen((i) {
      if (!_sourceReady || i == null || !mounted) return;
      setState(() => _playingIndex = i);
      Prefs.saveLastRead(widget.surah.number, i + 1);
      _scrollTo(i);
    });
    _init();
  }

  Future<void> _init() async {
    _reciter = await Prefs.reciter();
    _fontSize = await Prefs.fontSize();
    await _load(scrollToStart: true);
  }

  Future<void> _load({bool scrollToStart = false}) async {
    setState(() {
      _error = null;
      _ayahs = null;
    });
    try {
      final ayahs = await QuranApi.surah(widget.surah.number, _reciter);
      if (!mounted) return;
      _keys
        ..clear()
        ..addAll(List.generate(ayahs.length, (_) => GlobalKey()));
      setState(() => _ayahs = ayahs);
      if (scrollToStart && widget.startAyah > 1) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _scrollTo(widget.startAyah - 1));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _scrollTo(int i) {
    if (i < 0 || i >= _keys.length) return;
    final ctx = _keys[i].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 400), alignment: 0.2);
    }
  }

  Future<void> _playFrom(int index) async {
    final ayahs = _ayahs;
    if (ayahs == null) return;
    try {
      if (!_sourceReady) {
        final sources = ayahs
            .map((a) => AudioSource.uri(Uri.parse(a.audio ?? '')))
            .toList();
        await _player.setAudioSource(
          ConcatenatingAudioSource(children: sources),
          initialIndex: index,
          initialPosition: Duration.zero,
        );
        _sourceReady = true;
        setState(() => _playingIndex = index);
        Prefs.saveLastRead(widget.surah.number, index + 1);
      } else {
        await _player.seek(Duration.zero, index: index);
      }
      _player.play();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('تعذر تشغيل الصوت. تحقق من الاتصال بالإنترنت.')));
    }
  }

  void _togglePlay() {
    if (_player.playing) {
      _player.pause();
    } else if (!_sourceReady) {
      _playFrom(_playingIndex ?? (widget.startAyah - 1));
    } else {
      _player.play();
    }
  }

  Future<void> _changeReciter(String id) async {
    await _player.stop();
    _sourceReady = false;
    _playingIndex = null;
    _reciter = id;
    await Prefs.setReciter(id);
    await _load();
  }

  void _changeFont(double delta) {
    setState(() => _fontSize = (_fontSize + delta).clamp(18, 44).toDouble());
    Prefs.setFontSize(_fontSize);
  }

  @override
  void dispose() {
    _indexSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.surah.name),
        actions: [
          IconButton(
              tooltip: 'تصغير الخط',
              onPressed: () => _changeFont(-2),
              icon: const Icon(Icons.text_decrease)),
          IconButton(
              tooltip: 'تكبير الخط',
              onPressed: () => _changeFont(2),
              icon: const Icon(Icons.text_increase)),
          PopupMenuButton<String>(
            tooltip: 'اختيار القارئ',
            icon: const Icon(Icons.record_voice_over),
            onSelected: _changeReciter,
            itemBuilder: (_) => reciters
                .map((r) => CheckedPopupMenuItem<String>(
                      value: r.id,
                      checked: r.id == _reciter,
                      child: Text(r.name),
                    ))
                .toList(),
          ),
        ],
      ),
      floatingActionButton: _ayahs == null
          ? null
          : StreamBuilder<PlayerState>(
              stream: _player.playerStateStream,
              builder: (context, snap) {
                final playing = snap.data?.playing ?? false;
                final loading = snap.data?.processingState ==
                        ProcessingState.loading ||
                    snap.data?.processingState == ProcessingState.buffering;
                return FloatingActionButton.extended(
                  onPressed: _togglePlay,
                  icon: loading && playing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(playing ? Icons.pause : Icons.play_arrow),
                  label: Text(playing ? 'إيقاف مؤقت' : 'استماع'),
                );
              },
            ),
      body: _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : _ayahs == null
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'اضغط على آية لسماعها، واضغط مطولًا لحفظ موضع القراءة',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.outline),
                        ),
                      ),
                      for (var i = 0; i < _ayahs!.length; i++)
                        _buildAyah(i, _ayahs![i], scheme),
                    ],
                  ),
                ),
    );
  }

  Widget _buildAyah(int i, Ayah a, ColorScheme scheme) {
    final active = i == _playingIndex;
    return Container(
      key: _keys[i],
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: active ? scheme.primaryContainer : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _playFrom(i),
        onLongPress: () {
          Prefs.saveLastRead(widget.surah.number, a.numberInSurah);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'تم حفظ موضع القراءة عند الآية ${arDigits(a.numberInSurah)}')));
        },
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Text(
            '${a.text}  ﴿${arDigits(a.numberInSurah)}﴾',
            textAlign: TextAlign.justify,
            style: TextStyle(fontSize: _fontSize, height: 1.9),
          ),
        ),
      ),
    );
  }
}
