import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'main.dart';

/// Steps to protect the child's phone (permissions), then start the guard.
class ChildSetup extends StatefulWidget {
  ChildSetup({super.key});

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
    await Future.delayed(Duration(milliseconds: 400));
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
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ChildHome()));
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
              child: ok ? Icon(Icons.check) : Text('$n'),
            ),
            title: Text(title, style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(sub),
            trailing: ok ? null : FilledButton(onPressed: () => _do(method), child: Text(tr('سماح'))),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('حماية تليفون الولد')), actions: [LangButton()]),
      body: ListView(padding: EdgeInsets.all(16), children: [
        Text(tr('عطي هاد الأذونات باش تخدم الحماية مزيان:'), style: TextStyle(fontSize: 16)),
        SizedBox(height: 12),
        step(1, tr('الإشعارات'), tr('باش تبان حالة الحماية فوق'), _s['notifOk'] == true, 'requestNotif'),
        step(2, tr('فلترة الأنترنيت (VPN)'), tr('كتحجب المواقع الإباحية وكتقطع الأنترنيت فالوقت'), vpnOk, 'requestVpn'),
        step(3, tr('منع حذف التطبيق'), tr('الولد ما يقدرش يمسح التطبيق'), adminOk, 'requestAdmin'),
        step(4, tr('البطارية'), tr('باش ما يطفيش التليفون الحماية'), _s['batteryOk'] == true, 'requestBattery'),
        SizedBox(height: 8),
        Card(
          color: Colors.amber.shade50,
          child: ListTile(
            leading: Icon(Icons.lightbulb_outline),
            title: Text(tr('نصيحة (اختياري ولكن مزيانة)')),
            subtitle: Text(
                tr('فإعدادات VPN، ورك على ⚙️ حدا ZT Family وشعل «VPN دائما شغال» و«حظر الاتصالات بدون VPN».')),
            trailing: TextButton(onPressed: () => _do('openVpnSettings'), child: Text(tr('حل'))),
          ),
        ),
        SizedBox(height: 16),
        if (_error != null)
          Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(_error!, style: TextStyle(color: Colors.red)),
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: Size.fromHeight(56)),
          onPressed: (vpnOk && adminOk && !_busy) ? _start : null,
          icon: _busy
              ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(Icons.shield),
          label: Text(tr('شعل الحماية'), style: TextStyle(fontSize: 18)),
        ),
        SizedBox(height: 8),
        TextButton(
          onPressed: () async {
            await Guard.call('setRole', {'role': ''});
            if (!context.mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => RootScreen()), (_) => false);
          },
          child: Text(tr('رجوع')),
        ),
      ]),
    );
  }
}

/// What the child sees once protected: pairing code, then status.
class ChildHome extends StatefulWidget {
  ChildHome({super.key});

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
    _timer = Timer.periodic(Duration(seconds: 3), (_) => _refresh());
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
          title: Text(tr('الرمز السري ديال الوالدين')),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(hintText: '••••'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(c, ctrl.text == pin), child: Text(tr('دخول'))),
          ],
        ),
      );
      if (ok != true) {
        if (ok == false && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('الرمز غالط'))));
        }
        return;
      }
    }
    if (!mounted) return;
    final stop = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('توقيف الحماية')),
        content: Text(tr('واش بغيتي توقف الحماية وتمسح الربط مع تليفون الوالدين؟ من بعد تقدر تمسح التطبيق.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('لا'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('وقف الحماية')),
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
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => RootScreen()), (_) => false);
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
        title: Text('ZT Family'),
        actions: [
          IconButton(onPressed: _parentMenu, icon: Icon(Icons.lock_person), tooltip: tr('الوالدين')),
          LangButton(),
        ],
      ),
      body: ListView(padding: EdgeInsets.all(20), children: [
        if (!vpnOk || !adminOk)
          Card(
            color: Colors.red.shade50,
            child: ListTile(
              leading: Icon(Icons.warning, color: Colors.red),
              title: Text(tr('الحماية ناقصة')),
              subtitle: Text(!vpnOk ? tr('الفلترة (VPN) طافية') : tr('صلاحية منع الحذف طافية')),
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
                child: Text(tr('صلح')),
              ),
            ),
          ),
        if (!paired) ...[
          SizedBox(height: 16),
          Text(tr('دخل هاد الرمز فتطبيق الوالدين:'),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
          SizedBox(height: 16),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(code.isEmpty ? '------' : code,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 52, fontWeight: FontWeight.bold, letterSpacing: 8)),
          ),
          SizedBox(height: 8),
          Text(tr('الرمز صالح 30 دقيقة'), textAlign: TextAlign.center),
          TextButton.icon(onPressed: _newCode, icon: Icon(Icons.refresh), label: Text(tr('رمز جديد'))),
        ] else ...[
          SizedBox(height: 24),
          Icon(locked ? Icons.wifi_off : Icons.verified_user,
              size: 96, color: locked ? Colors.red : Colors.green),
          SizedBox(height: 12),
          Text(locked ? tr('الأنترنيت مقطوع') : tr('التليفون محمي'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          if (locked && reason.isNotEmpty)
            Text(tr(reason), textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
          SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: Icon(Icons.timer),
              title: Text(tr('الاستعمال اليوم')),
              subtitle: Text(limit > 0 ? tr('{0} من {1}', [duration(used), duration(limit)]) : duration(used)),
            ),
          ),
        ],
      ]),
    );
  }
}
