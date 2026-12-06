import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class TasbihScreen extends StatefulWidget {
  const TasbihScreen({super.key});

  @override
  State<TasbihScreen> createState() => _TasbihScreenState();
}

class _TasbihScreenState extends State<TasbihScreen> {
  static const _phrases = [
    'سُبْحَانَ اللَّهِ',
    'الْحَمْدُ لِلَّهِ',
    'اللَّهُ أَكْبَرُ',
    'لَا إِلَهَ إِلَّا اللَّهُ',
    'أَسْتَغْفِرُ اللَّهَ',
    'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
  ];
  static const _targets = [33, 100, 0];

  int _count = 0;
  int _rounds = 0;
  int _phrase = 0;
  int _target = 33;

  void _tap() {
    setState(() {
      _count++;
      if (_target > 0 && _count >= _target) {
        _count = 0;
        _rounds++;
        HapticFeedback.heavyImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    });
  }

  void _reset() => setState(() {
        _count = 0;
        _rounds = 0;
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('السبحة'),
        centerTitle: true,
        actions: [
          IconButton(
              tooltip: 'تصفير',
              onPressed: _reset,
              icon: const Icon(Icons.restart_alt)),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: _phrases.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(_phrases[i]),
                selected: i == _phrase,
                onSelected: (_) => setState(() {
                  _phrase = i;
                  _count = 0;
                  _rounds = 0;
                }),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final t in _targets)
                ChoiceChip(
                  label: Text(t == 0 ? 'بدون حد' : '$t'),
                  selected: t == _target,
                  onSelected: (_) => setState(() {
                    _target = t;
                    _count = 0;
                    _rounds = 0;
                  }),
                ),
            ],
          ),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_phrases[_phrase],
                      style: const TextStyle(
                          fontSize: 28, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 24),
                  GestureDetector(
                    onTap: _tap,
                    child: Container(
                      width: 220,
                      height: 220,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primary,
                        boxShadow: [
                          BoxShadow(
                              color: scheme.primary.withOpacity(0.4),
                              blurRadius: 20,
                              spreadRadius: 2),
                        ],
                      ),
                      child: Text('$_count',
                          style: TextStyle(
                              fontSize: 64,
                              fontWeight: FontWeight.bold,
                              color: scheme.onPrimary)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_target > 0)
                    Text('الدورات المكتملة: $_rounds',
                        style: const TextStyle(fontSize: 18)),
                  const SizedBox(height: 8),
                  Text('اضغط على الدائرة للتسبيح',
                      style: TextStyle(color: scheme.outline)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
