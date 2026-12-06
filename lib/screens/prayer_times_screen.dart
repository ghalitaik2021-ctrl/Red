import 'package:flutter/material.dart';

import '../data/quran_api.dart';
import '../services/location_service.dart';
import '../widgets/error_view.dart';

class PrayerTimesData {
  final Map<String, String> times;
  final String hijri;
  final String gregorian;
  PrayerTimesData(this.times, this.hijri, this.gregorian);
}

class PrayerTimesScreen extends StatefulWidget {
  const PrayerTimesScreen({super.key});

  @override
  State<PrayerTimesScreen> createState() => _PrayerTimesScreenState();
}

class _PrayerTimesScreenState extends State<PrayerTimesScreen> {
  static const _names = {
    'Fajr': 'الفجر',
    'Sunrise': 'الشروق',
    'Dhuhr': 'الظهر',
    'Asr': 'العصر',
    'Maghrib': 'المغرب',
    'Isha': 'العشاء',
  };

  late Future<PrayerTimesData> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  Future<PrayerTimesData> _fetch() async {
    final pos = await LocationService.current();
    // method=21: وزارة الأوقاف المغربية
    final url = 'https://api.aladhan.com/v1/timings'
        '?latitude=${pos.latitude.toStringAsFixed(4)}'
        '&longitude=${pos.longitude.toStringAsFixed(4)}&method=21';
    final j = await getJsonCached(url);
    final data = j['data'] as Map<String, dynamic>;
    final timings = data['timings'] as Map<String, dynamic>;
    final times = <String, String>{
      for (final k in _names.keys)
        k: (timings[k] as String? ?? '--:--').split(' ').first,
    };
    final date = data['date'] as Map<String, dynamic>;
    final hijri = date['hijri'] as Map<String, dynamic>;
    final month = (hijri['month'] as Map<String, dynamic>)['ar'] as String? ?? '';
    return PrayerTimesData(
      times,
      '${hijri['day']} $month ${hijri['year']} هـ',
      date['readable'] as String? ?? '',
    );
  }

  String? _nextPrayer(Map<String, String> times) {
    final now = TimeOfDay.now();
    final nowMin = now.hour * 60 + now.minute;
    for (final k in _names.keys) {
      if (k == 'Sunrise') continue;
      final parts = times[k]!.split(':');
      if (parts.length < 2) continue;
      final m = (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
      if (m > nowMin) return k;
    }
    return 'Fajr';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('أوقات الصلاة'), centerTitle: true),
      body: FutureBuilder<PrayerTimesData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError || snap.data == null) {
            return ErrorView(
              icon: Icons.location_off,
              message: '${snap.error ?? 'حدث خطأ'}',
              onRetry: () => setState(() => _future = _fetch()),
            );
          }
          final d = snap.data!;
          final next = _nextPrayer(d.times);
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _future = _fetch());
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(d.hijri,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge),
                Text(d.gregorian,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.outline)),
                const SizedBox(height: 16),
                for (final e in _names.entries)
                  Card(
                    color: e.key == next ? scheme.primaryContainer : null,
                    child: ListTile(
                      leading: Icon(
                          e.key == next ? Icons.notifications_active : Icons.access_time),
                      title: Text(e.value,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w600)),
                      subtitle: e.key == next ? const Text('الصلاة القادمة') : null,
                      trailing: Text(d.times[e.key]!,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.bold)),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
