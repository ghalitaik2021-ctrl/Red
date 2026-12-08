import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api.dart';
import 'child.dart';
import 'parent.dart';

const brand = Color(0xFF1B5E4B);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZtFamilyApp());
}

class ZtFamilyApp extends StatelessWidget {
  const ZtFamilyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZT Family',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        useMaterial3: true,
      ),
      home: const RootScreen(),
    );
  }
}

/// Opens the right screen depending on what this phone is (parent / child).
class RootScreen extends StatefulWidget {
  const RootScreen({super.key});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  Map<String, dynamic>? _state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await Guard.state();
    if (mounted) setState(() => _state = s);
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    if (s == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final role = s['role'] as String? ?? '';
    if (role == 'parent') return const ParentHome();
    if (role == 'child') {
      return (s['enabled'] == true && (s['childId'] as String? ?? '').isNotEmpty)
          ? const ChildHome()
          : const ChildSetup();
    }
    return RoleScreen(onChosen: _load);
  }
}

class RoleScreen extends StatelessWidget {
  final VoidCallback onChosen;
  const RoleScreen({super.key, required this.onChosen});

  @override
  Widget build(BuildContext context) {
    Widget card(IconData icon, String title, String sub, String role) => Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () async {
              await Guard.call('setRole', {'role': role});
              onChosen();
            },
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(children: [
                Icon(icon, size: 48, color: brand),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(sub),
                  ]),
                ),
              ]),
            ),
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          const SizedBox(height: 24),
          Image.asset('assets/icon.png', height: 96),
          const SizedBox(height: 16),
          const Text('ZT Family',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('هاد التليفون ديال شكون؟', textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
          const SizedBox(height: 24),
          card(Icons.family_restroom, 'الأب ولا الأم', 'كتحكم من هنا فتليفون الولد', 'parent'),
          const SizedBox(height: 12),
          card(Icons.child_care, 'الولد', 'هاد التليفون غيكون محمي ومراقب', 'child'),
        ]),
      ),
    );
  }
}
