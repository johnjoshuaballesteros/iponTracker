import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'ui.dart';

/// A deterrent against casual snooping, not strong encryption.
String _pin = '';
final locked = ValueNotifier<bool>(false);
Future<File> _f() async => File(join(await getDatabasesPath(), 'pin.txt'));

String _hash(String p) {
  var h = 2166136261;
  for (final c in 'ipon$p'.codeUnits) {
    h = ((h ^ c) * 16777619) & 0xFFFFFFFF;
  }
  return '$h';
}

Future<void> loadPin() async {
  try {
    _pin = await (await _f()).readAsString();
  } catch (_) {}
  locked.value = _pin.isNotEmpty;
}

Future<void> setPin(BuildContext context) async {
  var v = '';
  final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('PIN'),
      content: TextField(keyboardType: TextInputType.number, obscureText: true, maxLength: 6, onChanged: (x) => v = x,
          decoration: InputDecoration(labelText: tr('4-6 digits. Leave empty to remove.', '4-6 na numero. Iwanang blangko para alisin.'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Kanselahin'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save', 'I-save'))),
      ]));
  if (ok != true) return;
  if (v.isNotEmpty && !RegExp(r'^\d{4,6}$').hasMatch(v)) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('PIN must be 4-6 digits.', 'Dapat 4-6 na numero ang PIN.'))));
    return;
  }
  _pin = v.isEmpty ? '' : _hash(v);
  await (await _f()).writeAsString(_pin, flush: true);
}

class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  createState() => _Gate();
}

class _Gate extends State<LockGate> with WidgetsBindingObserver {
  var entry = '';

  void reset() => setState(() => entry = '');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    locked.addListener(reset);
  }

  @override
  void dispose() {
    locked.removeListener(reset);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && _pin.isNotEmpty) locked.value = true;
  }

  void press(String d) {
    final next = entry + d;
    if (_hash(next) == _pin) {
      locked.value = false;
    } else {
      setState(() => entry = next.length >= 6 ? '' : next);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        if (locked.value)
          Positioned.fill(child: Scaffold(body: SafeArea(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Image.asset('assets/logo.png', width: 80),
            const SizedBox(height: 16),
            Text(tr('Enter PIN', 'Ilagay ang PIN')),
            Text('•' * entry.length, style: const TextStyle(fontSize: 32)),
            for (final row in [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['0']])
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final d in row)
                  Padding(padding: const EdgeInsets.all(6), child: FilledButton.tonal(
                      style: FilledButton.styleFrom(minimumSize: const Size(72, 56)), onPressed: () => press(d), child: Text(d))),
              ]),
          ])))),
      ]);
}
