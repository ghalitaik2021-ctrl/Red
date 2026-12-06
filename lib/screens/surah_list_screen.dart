import 'package:flutter/material.dart';

import '../data/quran_api.dart';
import '../widgets/error_view.dart';
import 'surah_reader_screen.dart';

class SurahListScreen extends StatefulWidget {
  const SurahListScreen({super.key});

  @override
  State<SurahListScreen> createState() => _SurahListScreenState();
}

class _SurahListScreenState extends State<SurahListScreen> {
  late Future<List<Surah>> _future;
  String _query = '';
  (int, int)? _last;

  @override
  void initState() {
    super.initState();
    _future = QuranApi.surahs();
    _loadLast();
  }

  Future<void> _loadLast() async {
    final l = await Prefs.lastRead();
    if (mounted) setState(() => _last = l);
  }

  void _open(Surah s, int ayah) {
    Navigator.of(context)
        .push(MaterialPageRoute(
            builder: (_) => SurahReaderScreen(surah: s, startAyah: ayah)))
        .then((_) => _loadLast());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('القرآن الكريم'), centerTitle: true),
      body: FutureBuilder<List<Surah>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError || snap.data == null) {
            return ErrorView(
              message: '${snap.error ?? 'حدث خطأ'}',
              onRetry: () => setState(() => _future = QuranApi.surahs()),
            );
          }
          final all = snap.data!;
          final q = normalizeArabic(_query.trim());
          final list = q.isEmpty
              ? all
              : all
                  .where((s) =>
                      normalizeArabic(s.name).contains(q) ||
                      s.number.toString() == q ||
                      s.englishName.toLowerCase().contains(q.toLowerCase()))
                  .toList();
          final last = _last;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'ابحث عن سورة بالاسم أو الرقم',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              if (last != null && q.isEmpty && last.$1 >= 1 && last.$1 <= all.length)
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.bookmark),
                    title: Text('أكمل القراءة: ${all[last.$1 - 1].name}'),
                    subtitle: Text('الآية ${arDigits(last.$2)}'),
                    onTap: () => _open(all[last.$1 - 1], last.$2),
                  ),
                ),
              Expanded(
                child: ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final s = list[i];
                    return ListTile(
                      leading: CircleAvatar(child: Text(arDigits(s.number))),
                      title: Text(s.name,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                          '${s.typeAr} • ${arDigits(s.ayahCount)} آية • ${s.englishName}'),
                      onTap: () => _open(s, 1),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
