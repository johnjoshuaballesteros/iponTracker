import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'ui.dart';

/// A deterrent against casual snooping, not strong encryption.
String _pin = '';
Map<String, dynamic> _sec = {}; // q, a (hash), bio, fails, until
final locked = ValueNotifier<bool>(false);
final bioEnabled = ValueNotifier<bool>(false);
final _auth = LocalAuthentication();
Future<File> _f(String n) async => File(join(await getDatabasesPath(), n));
Future<void> _saveSec() async => (await _f('sec.txt')).writeAsString(jsonEncode(_sec), flush: true);
int get _until => (_sec['until'] as int?) ?? 0;
bool get _lockedOut => _until > DateTime.now().millisecondsSinceEpoch;

String _hash(String p) {
  var h = 2166136261;
  for (final c in 'ipon$p'.codeUnits) {
    h = ((h ^ c) * 16777619) & 0xFFFFFFFF;
  }
  return '$h';
}

Future<void> loadPin() async {
  try {
    _pin = await (await _f('pin.txt')).readAsString();
  } catch (_) {}
  try {
    _sec = jsonDecode(await (await _f('sec.txt')).readAsString()) as Map<String, dynamic>;
  } catch (_) {}
  bioEnabled.value = _sec['bio'] == true && _pin.isNotEmpty;
  locked.value = _pin.isNotEmpty;
}

void _snack(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<void> setPin(BuildContext context) async {
  String pin = '', q = '', a = '';
  final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('PIN'), scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(keyboardType: TextInputType.number, obscureText: true, maxLength: 6, onChanged: (x) => pin = x,
            decoration: InputDecoration(labelText: tr('4-6 digits. Leave empty to remove.', '4-6 na numero. Iwanang blangko para alisin.'))),
        const SizedBox(height: 12),
        TextField(onChanged: (x) => q = x, decoration: InputDecoration(labelText: tr('Security question', 'Tanong pangseguridad'))),
        const SizedBox(height: 12),
        TextField(onChanged: (x) => a = x, decoration: InputDecoration(labelText: tr('Your answer', 'Sagot mo'))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Kanselahin'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save', 'I-save'))),
      ]));
  if (ok != true || !context.mounted) return;
  if (pin.isEmpty) {
    _pin = '';
    _sec = {};
    bioEnabled.value = false;
  } else if (!RegExp(r'^\d{4,6}$').hasMatch(pin) || q.trim().isEmpty || a.trim().isEmpty) {
    return _snack(context, tr('Enter a 4-6 digit PIN, a question and an answer.', 'Maglagay ng 4-6 na numerong PIN, tanong at sagot.'));
  } else {
    _pin = _hash(pin);
    _sec = {..._sec, 'q': q.trim(), 'a': _hash(a.trim().toLowerCase()), 'fails': 0, 'until': 0};
  }
  await (await _f('pin.txt')).writeAsString(_pin, flush: true);
  await _saveSec();
}

Future<void> setBio(BuildContext context, bool on) async {
  if (on) {
    if (_pin.isEmpty) return _snack(context, tr('Set a PIN first.', 'Mag-set muna ng PIN.'));
    try {
      // biometricOnly: only fingerprints already saved on this phone work.
      if (!await _auth.authenticate(localizedReason: tr('Confirm your fingerprint', 'Kumpirmahin ang fingerprint mo'), options: const AuthenticationOptions(biometricOnly: true))) return;
    } catch (_) {
      if (context.mounted) _snack(context, tr('Fingerprint unavailable. Add one in your phone settings first.', 'Walang fingerprint. Magdagdag muna sa settings ng phone.'));
      return;
    }
  }
  _sec['bio'] = on;
  bioEnabled.value = on;
  await _saveSec();
}

class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  createState() => _Gate();
}

class _Gate extends State<LockGate> with WidgetsBindingObserver {
  void rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    locked.addListener(rebuild);
  }

  @override
  void dispose() {
    locked.removeListener(rebuild);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && _pin.isNotEmpty) locked.value = true;
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        if (locked.value) Positioned.fill(child: Overlay(initialEntries: [OverlayEntry(builder: (_) => const _LockScreen())])),
      ]);
}

class _LockScreen extends StatefulWidget {
  const _LockScreen();
  @override
  createState() => _LockState();
}

class _LockState extends State<_LockScreen> {
  var entry = '', mode = 0; // 0 PIN, 1 security question, 2 new PIN
  String? msg;
  final text = TextEditingController();
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 5), (_) { if (mounted) setState(() {}); });
    if (bioEnabled.value && !_lockedOut) bio();
  }

  @override
  void dispose() {
    timer?.cancel();
    text.dispose();
    super.dispose();
  }

  Future<void> bio() async {
    try {
      if (await _auth.authenticate(localizedReason: tr('Unlock Balans', 'I-unlock ang Balans'), options: const AuthenticationOptions(biometricOnly: true))) locked.value = false;
    } catch (_) {} // falls back to the PIN keypad
  }

  void press(String d) {
    if (_lockedOut) return;
    final next = entry + d;
    if (_hash(next) == _pin) {
      _sec['pinFails'] = 0;
      _saveSec();
      locked.value = false;
    } else if (next.length >= 6) {
      // 5 wrong full-length tries lock the app for 15 minutes.
      final f = ((_sec['pinFails'] as int?) ?? 0) + 1;
      if (f >= 5) {
        _sec['pinFails'] = 0;
        _sec['until'] = DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch;
      } else {
        _sec['pinFails'] = f;
      }
      _saveSec();
      setState(() => entry = '');
    } else {
      setState(() => entry = next);
    }
  }

  Future<void> check() async {
    if (_lockedOut) return;
    if (_hash(text.text.trim().toLowerCase()) == _sec['a']) {
      _sec['fails'] = 0;
      await _saveSec();
      if (mounted) setState(() { mode = 2; text.clear(); msg = null; });
      return;
    }
    final f = ((_sec['fails'] as int?) ?? 0) + 1;
    if (f >= 3) {
      _sec['fails'] = 0;
      _sec['until'] = DateTime.now().add(const Duration(minutes: 15)).millisecondsSinceEpoch;
    } else {
      _sec['fails'] = f;
    }
    await _saveSec();
    if (mounted) setState(() { text.clear(); msg = f >= 3 ? null : '${tr('Wrong answer. Tries left', 'Maling sagot. Natitirang subok')}: ${3 - f}'; if (f >= 3) mode = 0; });
  }

  Future<void> saveNew() async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(text.text)) return setState(() => msg = tr('PIN must be 4-6 digits.', 'Dapat 4-6 na numero ang PIN.'));
    _pin = _hash(text.text);
    await (await _f('pin.txt')).writeAsString(_pin, flush: true);
    locked.value = false;
  }

  @override
  Widget build(BuildContext context) {
    final out = _lockedOut;
    final logo = Image.asset('assets/logo.png', width: 80);
    Widget body;
    if (mode == 1 || mode == 2) {
      body = Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        logo, const SizedBox(height: 16),
        Text(mode == 1 ? '${_sec['q']}' : tr('Enter a new PIN', 'Maglagay ng bagong PIN'), textAlign: TextAlign.center),
        TextField(controller: text, obscureText: mode == 2, keyboardType: mode == 2 ? TextInputType.number : TextInputType.text, maxLength: mode == 2 ? 6 : null),
        if (msg != null) Text(msg!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        FilledButton(onPressed: mode == 1 ? check : saveNew, child: Text(tr('Continue', 'Magpatuloy'))),
        TextButton(onPressed: () => setState(() { mode = 0; msg = null; text.clear(); }), child: Text(tr('Back', 'Bumalik'))),
      ]));
    } else {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        logo, const SizedBox(height: 16),
        Text(out ? '${tr('Locked until', 'Naka-lock hanggang')} ${TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(_until)).format(context)}' : tr('Enter PIN', 'Ilagay ang PIN')),
        Text('•' * entry.length, style: const TextStyle(fontSize: 32)),
        for (final row in [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['0']])
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final d in row)
              Padding(padding: const EdgeInsets.all(6), child: FilledButton.tonal(style: FilledButton.styleFrom(minimumSize: const Size(72, 56)), onPressed: out ? null : () => press(d), child: Text(d))),
          ]),
        if (bioEnabled.value) IconButton(iconSize: 40, onPressed: out ? null : bio, icon: const Icon(Icons.fingerprint)),
        if (_sec['q'] != null) TextButton(onPressed: out ? null : () => setState(() => mode = 1), child: Text(tr('Forgot PIN?', 'Nakalimutan ang PIN?'))),
      ]);
    }
    return Scaffold(body: SafeArea(child: body));
  }
}
