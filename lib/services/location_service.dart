import 'package:geolocator/geolocator.dart';

import '../data/quran_api.dart';

class LocationService {
  static Future<Position> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw AppError('يرجى تفعيل خدمة الموقع (GPS) في الهاتف.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw AppError('يحتاج التطبيق إلى إذن الموقع لمعرفة القبلة وأوقات الصلاة.');
    }
    try {
      return await Geolocator.getCurrentPosition()
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return last;
      throw AppError('تعذر تحديد موقعك. حاول مرة أخرى في مكان مفتوح.');
    }
  }
}
