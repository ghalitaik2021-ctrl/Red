import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api.dart';
import 'child.dart';
import 'parent.dart';

const brand = Color(0xFF1B5E4B);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLang();
  runApp(ZtFamilyApp());
}

/// Small "عربي / Français" switch used in the app bars.
class LangButton extends StatelessWidget {
  LangButton({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => setLang(lang.value == 'ar' ? 'fr' : 'ar'),
      icon: Icon(Icons.translate),
      label: Text(lang.value == 'ar' ? 'Français' : 'عربي'),
    );
  }
}

class ZtFamilyApp extends StatelessWidget {
  ZtFamilyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: lang,
      builder: (context, l, _) => MaterialApp(
      key: ValueKey(l),
      title: 'ZT Family',
      debugShowCheckedModeBanner: false,
      locale: Locale(l),
      supportedLocales: [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        useMaterial3: true,
      ),
      home: RootScreen(),
    ),
    );
  }
}

/// Opens the right screen depending on what this phone is (parent / child).
class RootScreen extends StatefulWidget {
  RootScreen({super.key});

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
    if (s == null) return Scaffold(body: Center(child: CircularProgressIndicator()));
    final role = s['role'] as String? ?? '';
    if (role == 'parent') return ParentHome();
    if (role == 'child') {
      return (s['enabled'] == true && (s['childId'] as String? ?? '').isNotEmpty)
          ? ChildHome()
          : ChildSetup();
    }
    return RoleScreen(onChosen: _load);
  }
}

class RoleScreen extends StatelessWidget {
  final VoidCallback onChosen;
  RoleScreen({super.key, required this.onChosen});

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
              padding: EdgeInsets.all(20),
              child: Row(children: [
                Icon(icon, size: 48, color: brand),
                SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    SizedBox(height: 4),
                    Text(sub),
                  ]),
                ),
              ]),
            ),
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: EdgeInsets.all(20), children: [
          Align(alignment: AlignmentDirectional.centerEnd, child: LangButton()),
          Image.asset('assets/icon.png', height: 96),
          SizedBox(height: 16),
          Text('ZT Family',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          SizedBox(height: 8),
          Text(tr('هاد التليفون ديال شكون؟'), textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
          SizedBox(height: 24),
          card(Icons.family_restroom, tr('الأب ولا الأم'), tr('كتحكم من هنا فتليفون الولد'), 'parent'),
          SizedBox(height: 12),
          card(Icons.child_care, tr('الولد'), tr('هاد التليفون غيكون محمي ومراقب'), 'child'),
        ]),
      ),
    );
  }
}
