import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'main.dart';

/// Steps to protect the child's phone (permissions), then start the guard.
class ChildSetup extends StatefulWidget {
  const ChildSetup({super.key});

  @override
  State<ChildSetup> createState() => _ChildSetupState();
}

class _ChildSetupState extends State<ChildSetup> with WidgetsBindingObserver {
  Map<String, dynamic> _s = {};
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await Guard.state();
    if (mounted) setState(() => _s = s);
  }

  Future<void> _do(String method) async {
    await Guard.call(method);
    await Future.delayed(const Duration(milliseconds: 400));
    await _refresh();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var id = _s['childId'] as String? ?? '';
      if (id.isEmpty) id = Api.newId();
      final code = await Api.register(id);
      await Guard.call('saveChild', {'id': id, 'code': code});
      await Guard.call('start');
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const ChildHome()));
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vpnOk = _s['vpnOk'] == true;
    final adminOk = _s['adminOk'] == true;
    Widget step(int n, String title, String sub, bool ok, String method) => Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: ok ? Colors.green : brand,
              foregroundColor: Colors.white,
              child: ok ? const Icon(Icons.check) : Text('$n'),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(sub),
            trailing: ok ? null : FilledButton(onPressed: () => _do(method), child: const Text('سماح')),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('حماية تليفون الولد')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('عطي هاد الأذونات باش تخدم الحماية مزيان:', style: TextStyle(fontSize: 16)),
        const SizedBox(height: 12),
        step(1, 'الإشعارات', 'باش تبان حالة الحماية فوق', _s['notifOk'] == true, 'requestNotif'),
        step(2, 'فلترة الأنترنيت (VPN)', 'كتحجب المواقع الإباحية وكتقطع الأنترنيت فالوقت', vpnOk, 'requestVpn'),
        step(3, 'منع حذف التطبيق', 'الولد ما يقدرش يمسح التطبيق', adminOk, 'requestAdmin'),
        step(4, 'البطارية', 'باش ما يطفيش التليفون الحماية', _s['batteryOk'] == true, 'requestBattery'),
        const SizedBox(height: 8),
        Card(
          color: Colors.amber.shade50,
          child: ListTile(
            leading: const Icon(Icons.lightbulb_outline),
            title: const Text('نصيحة (اختياري ولكن مزيانة)'),
            subtitle: const Text(
                'فإعدادات VPN، ورك على ⚙️ حدا ZT Family وشعل «VPN دائما شغال» و«حظر الاتصالات بدون VPN».'),
            trailing: TextButton(onPressed: () => _do('openVpnSettings'), child: const Text('حل')),
          ),
        ),
        const SizedBox(height: 16),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: (vpnOk && adminOk && !_busy) ? _start : null,
          icon: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.shield),
          label: const Text('شعل الحماية', style: TextStyle(fontSize: 18)),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () async {
            await Guard.call('setRole', {'role': ''});
            if (!context.mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const RootScreen()), (_) => false);
          },
          child: const Text('رجوع'),
        ),
      ]),
    );
  }
}

/// What the child sees once protected: pairing code, then status.
class ChildHome extends StatefulWidget {
  const ChildHome({super.key});

  @override
  State<ChildHome> createState() => _ChildHomeState();
}

class _ChildHomeState extends State<ChildHome> {
  Map<String, dynamic> _s = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    Guard.call('start');
    Guard.call('sync');
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final s = await Guard.state();
    if (mounted) setState(() => _s = s);
  }

  Future<void> _newCode() async {
    try {
      final id = _s['childId'] as String;
      final code = await Api.register(id);
      await Guard.call('saveChild', {'id': id, 'code': code});
      await Guard.call('sync');
      _refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _parentMenu() async {
    final pin = (_s['pin'] as String? ?? '');
    if (pin.isNotEmpty) {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('الرمز السري ديال الوالدين'),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(hintText: '••••'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, ctrl.text == pin), child: const Text('دخول')),
          ],
        ),
      );
      if (ok != true) {
        if (ok == false && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الرمز غالط')));
        }
        return;
      }
    }
    if (!mounted) return;
    final stop = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('توقيف الحماية'),
        content: const Text('واش بغيتي توقف الحماية وتمسح الربط مع تليفون الوالدين؟ من بعد تقدر تمسح التطبيق.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('وقف الحماية'),
          ),
        ],
      ),
    );
    if (stop != true) return;
    await Guard.call('stop');
    await Guard.call('removeAdmin');
    await Guard.call('reset');
    if (!mounted) return;
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const RootScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final paired = _s['paired'] == true;
    final code = _s['pairCode'] as String? ?? '';
    final locked = _s['locked'] == true;
    final reason = _s['reason'] as String? ?? '';
    final used = (_s['usedMin'] as int?) ?? 0;
    final limit = (_s['dailyLimit'] as int?) ?? 0;
    final vpnOk = _s['vpnOk'] == true;
    final adminOk = _s['adminOk'] == true;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ZT Family'),
        actions: [
          IconButton(onPressed: _parentMenu, icon: const Icon(Icons.lock_person), tooltip: 'الوالدين'),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (!vpnOk || !adminOk)
          Card(
            color: Colors.red.shade50,
            child: ListTile(
              leading: const Icon(Icons.warning, color: Colors.red),
              title: const Text('الحماية ناقصة'),
              subtitle: Text(!vpnOk ? 'الفلترة (VPN) طافية' : 'صلاحية منع الحذف طافية'),
              trailing: FilledButton(
                onPressed: () async {
                  if (!vpnOk) {
                    await Guard.call('requestVpn');
                    await Guard.call('start');
                  } else {
                    await Guard.call('requestAdmin');
                  }
                  _refresh();
                },
                child: const Text('صلح'),
              ),
            ),
          ),
        if (!paired) ...[
          const SizedBox(height: 16),
          const Text('دخل هاد الرمز فتطبيق الوالدين:',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
          const SizedBox(height: 16),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(code.isEmpty ? '------' : code,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 52, fontWeight: FontWeight.bold, letterSpacing: 8)),
          ),
          const SizedBox(height: 8),
          const Text('الرمز صالح 30 دقيقة', textAlign: TextAlign.center),
          TextButton.icon(onPressed: _newCode, icon: const Icon(Icons.refresh), label: const Text('رمز جديد')),
        ] else ...[
          const SizedBox(height: 24),
          Icon(locked ? Icons.wifi_off : Icons.verified_user,
              size: 96, color: locked ? Colors.red : Colors.green),
          const SizedBox(height: 12),
          Text(locked ? 'الأنترنيت مقطوع' : 'التليفون محمي',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          if (locked && reason.isNotEmpty)
            Text(reason, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(Icons.timer),
              title: const Text('الاستعمال اليوم'),
              subtitle: Text(limit > 0 ? '${duration(used)} من ${duration(limit)}' : duration(used)),
            ),
          ),
        ],
      ]),
    );
  }
}
