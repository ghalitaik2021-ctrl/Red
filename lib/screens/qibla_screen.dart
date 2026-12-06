import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';

import '../services/location_service.dart';
import '../widgets/error_view.dart';

/// Bearing from north (degrees, clockwise) towards the Kaaba.
double qiblaBearing(double lat, double lng) {
  const kaabaLat = 21.4225 * math.pi / 180;
  const kaabaLng = 39.8262 * math.pi / 180;
  final phi = lat * math.pi / 180;
  final lambda = lng * math.pi / 180;
  final y = math.sin(kaabaLng - lambda);
  final x = math.cos(phi) * math.tan(kaabaLat) -
      math.sin(phi) * math.cos(kaabaLng - lambda);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

class QiblaScreen extends StatefulWidget {
  const QiblaScreen({super.key});

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen> {
  double? _qibla;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _qibla = null;
    });
    try {
      final pos = await LocationService.current();
      if (mounted) {
        setState(() => _qibla = qiblaBearing(pos.latitude, pos.longitude));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اتجاه القبلة'), centerTitle: true),
      body: _error != null
          ? ErrorView(icon: Icons.location_off, message: _error!, onRetry: _load)
          : _qibla == null
              ? const Center(child: CircularProgressIndicator())
              : _buildCompass(context, _qibla!),
    );
  }

  Widget _buildCompass(BuildContext context, double qibla) {
    final stream = FlutterCompass.events;
    if (stream == null) return _noSensor(qibla);
    return StreamBuilder<CompassEvent>(
      stream: stream,
      builder: (context, snap) {
        final heading = snap.data?.heading;
        if (heading == null) {
          return snap.connectionState == ConnectionState.waiting
              ? const Center(child: CircularProgressIndicator())
              : _noSensor(qibla);
        }
        final diff = (qibla - heading + 360) % 360;
        final aligned = diff < 5 || diff > 355;
        final scheme = Theme.of(context).colorScheme;
        final color = aligned ? Colors.green.shade700 : scheme.primary;
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                aligned ? 'أنت في اتجاه القبلة ✓' : 'أدر الهاتف حتى يشير السهم إلى الأعلى',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold, color: color),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: 300,
                height: 300,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.rotate(
                      angle: -heading * math.pi / 180,
                      child: _dial(scheme),
                    ),
                    Transform.rotate(
                      angle: diff * math.pi / 180,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.mosque, size: 40, color: color),
                          Icon(Icons.navigation, size: 140, color: color),
                          const SizedBox(height: 60),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text('القبلة: ${qibla.toStringAsFixed(0)}° من الشمال',
                  style: const TextStyle(fontSize: 18)),
              const SizedBox(height: 8),
              Text('أبعد الهاتف عن المعادن والمغناطيس للحصول على دقة أفضل',
                  style: TextStyle(color: scheme.outline),
                  textAlign: TextAlign.center),
            ],
          ),
        );
      },
    );
  }

  Widget _dial(ColorScheme scheme) {
    TextStyle s(bool north) => TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.bold,
        color: north ? Colors.red : scheme.onSurface);
    return Container(
      width: 290,
      height: 290,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outline, width: 3),
      ),
      child: Stack(
        children: [
          Align(
              alignment: Alignment.topCenter,
              child: Padding(
                  padding: const EdgeInsets.all(6), child: Text('ش', style: s(true)))),
          Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                  padding: const EdgeInsets.all(6), child: Text('ج', style: s(false)))),
          Align(
              alignment: Alignment.centerRight,
              child: Padding(
                  padding: const EdgeInsets.all(10), child: Text('ق', style: s(false)))),
          Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                  padding: const EdgeInsets.all(10), child: Text('غ', style: s(false)))),
        ],
      ),
    );
  }

  Widget _noSensor(double qibla) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'هاتفك لا يحتوي على بوصلة.\nاتجاه القبلة هو ${qibla.toStringAsFixed(0)}° من الشمال باتجاه عقارب الساعة.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18),
        ),
      ),
    );
  }
}
