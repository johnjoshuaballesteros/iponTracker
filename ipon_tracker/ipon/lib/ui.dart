import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

final prefs = ValueNotifier<(String, ThemeMode)>(('en', ThemeMode.system));
String tr(String en, String tl) => prefs.value.$1 == 'tl' ? tl : en;
Future<File> _file() async => File(join(await getDatabasesPath(), 'prefs.txt'));

Future<void> loadPrefs() async {
  try {
    final p = (await (await _file()).readAsString()).split(',');
    prefs.value = (p[0], ThemeMode.values.byName(p[1]));
  } catch (_) {} // first launch: keep defaults
}

Future<void> setPrefs(String lang, ThemeMode mode) async {
  prefs.value = (lang, mode);
  await (await _file()).writeAsString('$lang,${mode.name}', flush: true);
}

ThemeData theme(Brightness b) {
  final c = ColorScheme.fromSeed(seedColor: const Color(0xFF12724A), brightness: b);
  final r = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  return ThemeData(
    colorScheme: c,
    appBarTheme: const AppBarTheme(scrolledUnderElevation: 0),
    cardTheme: CardThemeData(elevation: 0, color: c.surfaceContainerHigh, shape: r),
    inputDecorationTheme: InputDecorationTheme(filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 52), shape: r)),
  );
}

List<Widget> toggles(BuildContext context) {
  final (lang, mode) = prefs.value;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return [
    TextButton(onPressed: () => setPrefs(lang == 'en' ? 'tl' : 'en', mode), child: Text(lang == 'en' ? 'Tagalog' : 'English')),
    IconButton(tooltip: tr('Light or dark mode', 'Maliwanag o madilim'), icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
        onPressed: () => setPrefs(lang, dark ? ThemeMode.light : ThemeMode.dark)),
  ];
}

class Logo extends StatelessWidget {
  const Logo(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => Image.asset('assets/logo.png', width: size, height: size, filterQuality: FilterQuality.medium);
}

const accts = ['cash', 'gcash', 'bank'];
String acctName(String a) => {'cash': 'Cash', 'gcash': 'GCash', 'bank': tr('Bank account', 'Bank account')}[a] ?? a;
