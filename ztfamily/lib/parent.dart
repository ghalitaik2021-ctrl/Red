import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'main.dart';

class ChildRef {
  final String id;
  String name;
  ChildRef(this.id, this.name);
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class ChildStore {
  static const _key = 'children';

  static Future<List<ChildRef>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => ChildRef(e['id'] as String, (e['name'] as String?) ?? ''))
        .toList();
  }

  static Future<void> save(List<ChildRef> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(list.map((c) => c.toJson()).toList()));
  }
}

/// Parent's phone: list of children.
class ParentHome extends StatefulWidget {
  const ParentHome({super.key});

  @override
  State<ParentHome> createState() => _ParentHomeState();
}

class _ParentHomeState extends State<ParentHome> {
  List<ChildRef> _children = [];
  final Map<String, Map<String, dynamic>?> _info = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _fetchAll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ChildStore.load();
    if (!mounted) return;
    setState(() => _children = list);
    _fetchAll();
  }

  Future<void> _fetchAll() async {
    for (final c in _children) {
      try {
        final r = await Api.get(c.id);
        if (mounted) setState(() => _info[c.id] = r);
      } catch (_) {}
    }
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final code = TextEditingController();
    final pin = TextEditingController();
    String? error;
    bool busy = false;
    final added = await showDialog<ChildRef>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('زيد ولد'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('فتح ZT Family فتليفون الولد، اختار «الولد» وشعل الحماية، غيبان ليك رمز ديال 6 أرقام.'),
              const SizedBox(height: 12),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'سمية الولد')),
              TextField(
                controller: code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'الرمز (6 أرقام)'),
              ),
              TextField(
                controller: pin,
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'رمز سري ديالك',
                    helperText: 'باش ما يقدرش الولد يوقف الحماية بلاه',
                    helperMaxLines: 2),
              ),
              if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (code.text.trim().length != 6 || pin.text.trim().length < 4) {
                        setD(() => error = 'دخل الرمز ديال 6 أرقام ورمز سري فيه 4 أرقام على الأقل');
                        return;
                      }
                      setD(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        final id = await Api.pair(code.text.trim(), name.text.trim(), pin.text.trim());
                        if (id == null || id.isEmpty || id == 'null') {
                          setD(() {
                            busy = false;
                            error = 'الرمز غالط ولا سالا الوقت ديالو';
                          });
                          return;
                        }
                        if (c.mounted) Navigator.pop(c, ChildRef(id, name.text.trim()));
                      } catch (e) {
                        setD(() {
                          busy = false;
                          error = e.toString();
                        });
                      }
                    },
              child: const Text('ربط'),
            ),
          ],
        ),
      ),
    );
    if (added == null) return;
    _children.removeWhere((c) => c.id == added.id);
    _children.add(added);
    await ChildStore.save(_children);
    setState(() {});
    _fetchAll();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ولادي'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'role') {
                await Guard.call('setRole', {'role': ''});
                if (!context.mounted) return;
                Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const RootScreen()), (_) => false);
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'role', child: Text('بدل نوع التليفون'))],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.person_add),
        label: const Text('زيد ولد'),
      ),
      body: _children.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('ما زال ما زدتي حتى ولد.\nورك على «زيد ولد» لتحت.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
              ),
            )
          : RefreshIndicator(
              onRefresh: _fetchAll,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                children: _children.map((c) {
                  final i = _info[c.id];
                  final online = i?['online'] == true;
                  final locked = i?['locked'] == true;
                  final ok = i?['protection_ok'] != false;
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(
                        backgroundColor: !ok ? Colors.red : (locked ? Colors.orange : Colors.green),
                        foregroundColor: Colors.white,
                        child: Icon(!ok ? Icons.warning : (locked ? Icons.wifi_off : Icons.wifi)),
                      ),
                      title: Text(c.name.isEmpty ? 'الولد' : c.name,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      subtitle: Text(i == null
                          ? '...'
                          : [
                              online ? 'متصل' : 'غير متصل',
                              locked ? 'الأنترنيت مقطوع' : 'الأنترنيت خدام',
                              'اليوم: ${duration((i['used_today'] as num?)?.toInt() ?? 0)}',
                              if (!ok) '⚠️ الحماية ناقصة',
                            ].join(' • ')),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () async {
                        await Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => ChildDetail(child: c)));
                        _children = await ChildStore.load();
                        if (mounted) setState(() {});
                        _fetchAll();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
    );
  }
}

/// Parent controls for one child.
class ChildDetail extends StatefulWidget {
  final ChildRef child;
  const ChildDetail({super.key, required this.child});

  @override
  State<ChildDetail> createState() => _ChildDetailState();
}

class _ChildDetailState extends State<ChildDetail> {
  Map<String, dynamic>? _d;
  Timer? _timer;
  bool _busy = false;

  String get _id => widget.child.id;

  @override
  void initState() {
    super.initState();
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _fetch());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    try {
      final r = await Api.get(_id);
      if (mounted) setState(() => _d = r);
    } catch (_) {}
  }

  Future<void> _run(Future<Map<String, dynamic>?> Function() f, [String? done]) async {
    setState(() => _busy = true);
    try {
      final r = await f();
      if (!mounted) return;
      setState(() => _d = r ?? _d);
      if (done != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _set(Map<String, dynamic> p, [String? done]) => _run(() => Api.set(_id, p), done);

  Future<void> _pickTime(String key, int current) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: w!,
      ),
    );
    if (t != null) _set({key: t.hour * 60 + t.minute});
  }

  Future<void> _changePin() async {
    final ctrl = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('رمز سري جديد'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          maxLength: 6,
          obscureText: true,
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (pin != null && pin.length >= 4) _set({'pin': pin}, 'تبدل الرمز السري');
  }

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: widget.child.name);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('سمية الولد'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    widget.child.name = name;
    final list = await ChildStore.load();
    for (final c in list) {
      if (c.id == _id) c.name = name;
    }
    await ChildStore.save(list);
    _set({'name': name});
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حيد هاد الولد'),
        content: const Text('غادي تحيد الربط وتتوقف القواعد. باش تحيد التطبيق من تليفونو، دخل الرمز السري فيه ووقف الحماية.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حيد'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.delete(_id);
    } catch (_) {}
    final list = await ChildStore.load();
    list.removeWhere((c) => c.id == _id);
    await ChildStore.save(list);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.child.name.isEmpty ? 'الولد' : widget.child.name),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'name') _rename();
              if (v == 'pin') _changePin();
              if (v == 'delete') _delete();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'name', child: Text('بدل السمية')),
              PopupMenuItem(value: 'pin', child: Text('بدل الرمز السري')),
              PopupMenuItem(value: 'delete', child: Text('حيد هاد الولد')),
            ],
          ),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(onRefresh: _fetch, child: _body(d)),
    );
  }

  Widget _body(Map<String, dynamic> d) {
    final online = d['online'] == true;
    final locked = d['locked'] == true;
    final reason = d['lock_reason'] as String? ?? '';
    final lockNow = d['lock_now'] == true;
    final ok = d['protection_ok'] != false;
    final note = d['status_note'] as String? ?? '';
    final used = (d['used_today'] as num?)?.toInt() ?? 0;
    final limit = (d['daily_limit'] as num?)?.toInt() ?? 0;
    final bedOn = d['bed_enabled'] == true;
    final bedStart = (d['bed_start'] as num?)?.toInt() ?? 1320;
    final bedEnd = (d['bed_end'] as num?)?.toInt() ?? 420;
    final serverNow = (d['server_now'] as num?)?.toInt() ?? 0;
    final allowUntil = (d['allow_until'] as num?)?.toInt() ?? 0;
    final extraLeft = allowUntil > serverNow ? ((allowUntil - serverNow) / 60000).ceil() : 0;
    final lastSeen = DateTime.tryParse(d['last_seen'] as String? ?? '')?.toLocal();

    const limits = [0, 30, 60, 90, 120, 180, 240, 300];

    return ListView(padding: const EdgeInsets.all(16), children: [
      if (!ok)
        Card(
          color: Colors.red.shade50,
          child: ListTile(
            leading: const Icon(Icons.warning, color: Colors.red, size: 36),
            title: const Text('⚠️ الحماية ناقصة فتليفون الولد',
                style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(note.isEmpty ? 'شي حاجة طافية' : note),
          ),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Icon(locked ? Icons.wifi_off : Icons.wifi, size: 56, color: locked ? Colors.red : Colors.green),
            const SizedBox(height: 8),
            Text(locked ? 'الأنترنيت مقطوع' : 'الأنترنيت خدام',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            if (locked && reason.isNotEmpty) Text(reason),
            if (extraLeft > 0) Text('وقت زايد باقي: ${duration(extraLeft)}'),
            const SizedBox(height: 4),
            Text(
              online
                  ? 'التليفون متصل دابا'
                  : (lastSeen == null
                      ? 'التليفون ما زال ما تصلش'
                      : 'آخر اتصال: ${hhmm(lastSeen.hour * 60 + lastSeen.minute)} (${lastSeen.day}/${lastSeen.month})'),
              style: TextStyle(color: online ? Colors.green.shade700 : Colors.grey.shade700),
            ),
            const SizedBox(height: 4),
            Text('الاستعمال اليوم: ${duration(used)}${limit > 0 ? ' من ${duration(limit)}' : ''}'),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: lockNow ? Colors.green : Colors.red),
                onPressed: _busy
                    ? null
                    : () => lockNow
                        ? _set({'lock_now': false}, 'رجع الأنترنيت')
                        : _set({'lock_now': true, 'allow_until': 0}, 'تقطع الأنترنيت'),
                icon: Icon(lockNow ? Icons.lock_open : Icons.block),
                label: Text(lockNow ? 'رجع ليه الأنترنيت' : 'قطع الأنترنيت دابا',
                    style: const TextStyle(fontSize: 18)),
              ),
            ),
            const SizedBox(height: 12),
            const Text('عطيه وقت زايد (حتى فوقت النعاس):'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final m in [15, 30, 60])
                OutlinedButton(
                  onPressed: _busy ? null : () => _run(() => Api.allow(_id, m), 'تعطا ليه ${duration(m)}'),
                  child: Text('+${duration(m)}'),
                ),
              if (extraLeft > 0)
                TextButton(
                  onPressed: _busy ? null : () => _set({'allow_until': 0}, 'تحيد الوقت الزايد'),
                  child: const Text('حيد الوقت الزايد'),
                ),
            ]),
          ]),
        ),
      ),
      Card(
        child: Column(children: [
          SwitchListTile(
            secondary: const Icon(Icons.bedtime),
            title: const Text('وقت النعاس', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: const Text('الأنترنيت كيتقطع بوحدو فهاد الوقت كل نهار'),
            value: bedOn,
            onChanged: _busy ? null : (v) => _set({'bed_enabled': v}),
          ),
          if (bedOn)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime('bed_start', bedStart),
                    child: Text('من ${hhmm(bedStart)}', style: const TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime('bed_end', bedEnd),
                    child: Text('حتى ${hhmm(bedEnd)}', style: const TextStyle(fontSize: 18)),
                  ),
                ),
              ]),
            ),
        ]),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.hourglass_bottom),
          title: const Text('الوقت المسموح فالنهار', style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text('ملي يسالي، الأنترنيت كيتقطع حتى لغدا'),
          trailing: DropdownButton<int>(
            value: limits.contains(limit) ? limit : null,
            hint: Text(duration(limit)),
            items: [
              for (final l in limits)
                DropdownMenuItem(value: l, child: Text(l == 0 ? 'بلا حد' : duration(l))),
            ],
            onChanged: _busy ? null : (v) => _set({'daily_limit': v ?? 0}),
          ),
        ),
      ),
      const Card(
        child: ListTile(
          leading: Icon(Icons.shield),
          title: Text('المواقع الإباحية محجوبة ديما'),
          subtitle: Text('والبحث الآمن مفعّل فـ Google و YouTube'),
        ),
      ),
    ]);
  }
}
