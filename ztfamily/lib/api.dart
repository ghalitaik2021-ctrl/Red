import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'i18n.dart';

export 'i18n.dart';

const supabaseUrl = 'https://jydjaztpyieaaunzmftk.supabase.co';
const supabaseKey = 'sb_publishable_pSz_ApDvvtrY5JbuAPFvlA_ZNjaEkf-';

class AppException implements Exception {
  final String message;
  AppException(this.message);
  @override
  String toString() => message;
}

/// Supabase calls (see backend/family.sql).
class Api {
  static Future<dynamic> _rpc(String fn, Map<String, dynamic> body) async {
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/rpc/$fn'),
            headers: {'apikey': supabaseKey, 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(Duration(seconds: 20));
    } catch (_) {
      throw AppException(tr('ما كاينش الاتصال بالأنترنيت'));
    }
    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return text.isEmpty ? null : jsonDecode(text);
    }
    throw AppException(tr('مشكل فالسيرفر ({0})', [res.statusCode]));
  }

  static Future<String> register(String id) async =>
      (await _rpc('fam_register', {'p_id': id})).toString();

  static Future<String?> pair(String code, String name, String pin) async {
    final r = await _rpc('fam_pair', {'p_code': code, 'p_name': name, 'p_pin': pin});
    return r?.toString();
  }

  static Future<Map<String, dynamic>?> get(String id) async =>
      _map(await _rpc('fam_get', {'p_id': id}));

  static Future<Map<String, dynamic>?> set(String id, Map<String, dynamic> p) async =>
      _map(await _rpc('fam_set', {'p_id': id, 'p': p}));

  static Future<Map<String, dynamic>?> allow(String id, int minutes) async =>
      _map(await _rpc('fam_allow', {'p_id': id, 'p_min': minutes}));

  static Future<void> delete(String id) => _rpc('fam_delete', {'p_id': id});

  static Map<String, dynamic>? _map(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  static String newId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return List.generate(32, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

/// Native side (android: MainActivity / GuardService).
class Guard {
  static const _ch = MethodChannel('zt/guard');

  static Future<Map<String, dynamic>> state() async {
    final m = await _ch.invokeMethod<Map>('state');
    return Map<String, dynamic>.from(m ?? {});
  }

  static Future<bool> call(String method, [Map<String, dynamic>? args]) async {
    try {
      return (await _ch.invokeMethod<bool>(method, args)) ?? false;
    } catch (_) {
      return false;
    }
  }
}

String hhmm(int minutes) {
  final h = (minutes ~/ 60) % 24;
  final m = minutes % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

String duration(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (lang.value == 'fr') {
    if (minutes < 60) return '$minutes min';
    return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')}';
  }
  if (minutes < 60) return '$minutes دقيقة';
  final hs = h == 1 ? tr('ساعة') : (h == 2 ? tr('ساعتين') : '$h ساعات');
  return m == 0 ? hs : '$hs و $m دقيقة';
}
