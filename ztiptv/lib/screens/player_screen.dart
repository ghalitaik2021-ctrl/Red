import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models.dart';
import '../storage.dart';

class PlayerScreen extends StatefulWidget {
  final List<Channel> channels;
  final int index;

  const PlayerScreen({super.key, required this.channels, required this.index});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);
  StreamSubscription<String>? _errorSub;
  Timer? _hideTimer;

  late int _i = widget.index;
  String? _error;
  bool _showBar = true;

  Channel get _channel => widget.channels[_i];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _errorSub = _player.stream.error.listen((e) {
      if (mounted) setState(() => _error = e);
    });
    _open();
  }

  void _open() {
    setState(() => _error = null);
    _player.open(Media(_channel.url, httpHeaders: {'User-Agent': userAgent}));
    _flashBar();
  }

  void _flashBar() {
    setState(() => _showBar = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showBar = false);
    });
  }

  void _go(int delta) {
    final n = widget.channels.length;
    if (n < 2) return;
    _i = (_i + delta) % n;
    if (_i < 0) _i += n;
    _open();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.channelUp || k == LogicalKeyboardKey.arrowUp) {
      _go(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.channelDown ||
        k == LogicalKeyboardKey.arrowDown) {
      _go(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.mediaPlayPause) {
      _player.playOrPause();
      _flashBar();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _errorSub?.cancel();
    _player.dispose();
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          children: [
            Positioned.fill(
              child: Video(controller: _controller),
            ),
            if (_error != null)
              Positioned.fill(
                child: Container(
                  color: Colors.black87,
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.signal_wifi_bad,
                          size: 56, color: Colors.white70),
                      const SizedBox(height: 12),
                      const Text('Impossible de lire cette chaîne',
                          style: TextStyle(color: Colors.white, fontSize: 18)),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _open,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Réessayer'),
                      ),
                    ],
                  ),
                ),
              ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 250),
              top: _showBar ? 0 : -90,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      color: Colors.white,
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        _channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (widget.channels.length > 1) ...[
                      IconButton(
                        color: Colors.white,
                        tooltip: 'Chaîne précédente',
                        icon: const Icon(Icons.skip_previous),
                        onPressed: () => _go(-1),
                      ),
                      IconButton(
                        color: Colors.white,
                        tooltip: 'Chaîne suivante',
                        icon: const Icon(Icons.skip_next),
                        onPressed: () => _go(1),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!_showBar)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 48,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _flashBar,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
