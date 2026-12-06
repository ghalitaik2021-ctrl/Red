import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AppError implements Exception {
  final String message;
  AppError(this.message);

  @override
  String toString() => message;
}

class Surah {
  final int number;
  final String name;
  final String englishName;
  final int ayahCount;
  final String type;

  Surah.fromJson(Map<String, dynamic> j)
      : number = j['number'] as int,
        name = j['name'] as String,
        englishName = j['englishName'] as String,
        ayahCount = j['numberOfAyahs'] as int,
        type = j['revelationType'] as String;

  String get typeAr => type == 'Meccan' ? 'مكية' : 'مدنية';
}

class Ayah {
  final int numberInSurah;
  final String text;
  final String? audio;

  Ayah.fromJson(Map<String, dynamic> j)
      : numberInSurah = j['numberInSurah'] as int,
        text = j['text'] as String,
        audio = j['audio'] as String?;
}

class Reciter {
  final String id;
  final String name;
  const Reciter(this.id, this.name);
}

const List<Reciter> reciters = [
  Reciter('ar.alafasy', 'مشاري راشد العفاسي'),
  Reciter('ar.abdulbasitmurattal', 'عبد الباسط عبد الصمد'),
  Reciter('ar.husary', 'محمود خليل الحصري'),
  Reciter('ar.minshawi', 'محمد صديق المنشاوي'),
];

/// Fetches JSON from the network and keeps a copy so it still works offline.
Future<Map<String, dynamic>> getJsonCached(String url) async {
  final prefs = await SharedPreferences.getInstance();
  final key = 'cache:$url';
  try {
    final res =
        await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (res.statusCode == 200) {
      final body = utf8.decode(res.bodyBytes);
      await prefs.setString(key, body);
      return jsonDecode(body) as Map<String, dynamic>;
    }
  } catch (_) {
    // fall back to cache below
  }
  final cached = prefs.getString(key);
  if (cached != null) {
    return jsonDecode(cached) as Map<String, dynamic>;
  }
  throw AppError('تعذر الاتصال بالإنترنت. تحقق من الاتصال ثم أعد المحاولة.');
}

class QuranApi {
  static const _base = 'https://api.alquran.cloud/v1';

  static Future<List<Surah>> surahs() async {
    final j = await getJsonCached('$_base/surah');
    return (j['data'] as List)
        .map((e) => Surah.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<List<Ayah>> surah(int number, String reciter) async {
    final j = await getJsonCached('$_base/surah/$number/$reciter');
    final data = j['data'] as Map<String, dynamic>;
    return (data['ayahs'] as List)
        .map((e) => Ayah.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}

class Prefs {
  static Future<void> saveLastRead(int surah, int ayah) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('last_surah', surah);
    await p.setInt('last_ayah', ayah);
  }

  static Future<(int, int)?> lastRead() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getInt('last_surah');
    final a = p.getInt('last_ayah');
    if (s == null || a == null) return null;
    return (s, a);
  }

  static Future<String> reciter() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('reciter') ?? reciters.first.id;
  }

  static Future<void> setReciter(String id) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('reciter', id);
  }

  static Future<double> fontSize() async {
    final p = await SharedPreferences.getInstance();
    return p.getDouble('font_size') ?? 26;
  }

  static Future<void> setFontSize(double v) async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('font_size', v);
  }
}

String arDigits(int n) {
  const d = '٠١٢٣٤٥٦٧٨٩';
  return n.toString().split('').map((c) => d[int.parse(c)]).join();
}

/// Removes Arabic diacritics so a search typed without tashkeel still matches.
String normalizeArabic(String s) {
  return s
      .replaceAll(RegExp('[ً-ٰٟۖ-ۭ]'), '')
      .replaceAll('ٱ', 'ا')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا');
}
