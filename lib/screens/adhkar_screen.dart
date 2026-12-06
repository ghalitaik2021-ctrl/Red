import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Dhikr {
  final String text;
  final int count;
  const Dhikr(this.text, this.count);
}

const _ayatAlKursi =
    'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ ۗ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيمُ';

const _bismillahLaYadurr =
    'بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ';

const _radeetu =
    'رَضِيتُ بِاللَّهِ رَبًّا، وَبِالْإِسْلَامِ دِينًا، وَبِمُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمَ نَبِيًّا';

const Map<String, List<Dhikr>> adhkar = {
  'الصباح': [
    Dhikr(_ayatAlKursi, 1),
    Dhikr(
        'أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
        1),
    Dhikr(
        'اللَّهُمَّ بِكَ أَصْبَحْنَا، وَبِكَ أَمْسَيْنَا، وَبِكَ نَحْيَا، وَبِكَ نَمُوتُ، وَإِلَيْكَ النُّشُورُ',
        1),
    Dhikr(_bismillahLaYadurr, 3),
    Dhikr(_radeetu, 3),
    Dhikr('سُبْحَانَ اللَّهِ وَبِحَمْدِهِ', 100),
  ],
  'المساء': [
    Dhikr(_ayatAlKursi, 1),
    Dhikr(
        'أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
        1),
    Dhikr(
        'اللَّهُمَّ بِكَ أَمْسَيْنَا، وَبِكَ أَصْبَحْنَا، وَبِكَ نَحْيَا، وَبِكَ نَمُوتُ، وَإِلَيْكَ الْمَصِيرُ',
        1),
    Dhikr('أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ شَرِّ مَا خَلَقَ', 3),
    Dhikr(_bismillahLaYadurr, 3),
    Dhikr(_radeetu, 3),
    Dhikr('سُبْحَانَ اللَّهِ وَبِحَمْدِهِ', 100),
  ],
  'بعد الصلاة': [
    Dhikr('أَسْتَغْفِرُ اللَّهَ', 3),
    Dhikr(
        'اللَّهُمَّ أَنْتَ السَّلَامُ وَمِنْكَ السَّلَامُ، تَبَارَكْتَ يَا ذَا الْجَلَالِ وَالْإِكْرَامِ',
        1),
    Dhikr('سُبْحَانَ اللَّهِ', 33),
    Dhikr('الْحَمْدُ لِلَّهِ', 33),
    Dhikr('اللَّهُ أَكْبَرُ', 33),
    Dhikr(
        'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
        1),
    Dhikr(_ayatAlKursi, 1),
  ],
};

class AdhkarScreen extends StatelessWidget {
  const AdhkarScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sections = adhkar.keys.toList();
    return DefaultTabController(
      length: sections.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأذكار'),
          centerTitle: true,
          bottom: TabBar(tabs: [for (final s in sections) Tab(text: s)]),
        ),
        body: TabBarView(
          children: [
            for (final s in sections)
              ListView(
                padding: const EdgeInsets.all(12),
                children: [for (final d in adhkar[s]!) DhikrCard(dhikr: d)],
              ),
          ],
        ),
      ),
    );
  }
}

class DhikrCard extends StatefulWidget {
  final Dhikr dhikr;
  const DhikrCard({super.key, required this.dhikr});

  @override
  State<DhikrCard> createState() => _DhikrCardState();
}

class _DhikrCardState extends State<DhikrCard> {
  late int _left = widget.dhikr.count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = _left == 0;
    return Card(
      color: done ? scheme.surfaceContainerHighest : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (_left > 0) {
            HapticFeedback.lightImpact();
            setState(() => _left--);
          }
        },
        onLongPress: () => setState(() => _left = widget.dhikr.count),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.dhikr.text,
                  textAlign: TextAlign.justify,
                  style: TextStyle(
                      fontSize: 20,
                      height: 1.8,
                      color: done ? scheme.outline : null)),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Chip(
                  avatar: Icon(done ? Icons.check : Icons.repeat, size: 18),
                  label: Text(done ? 'تم' : 'المتبقي: $_left'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
