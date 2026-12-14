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

/// Original mark: a sprout growing from a coin.
class Logo extends StatelessWidget {
  const Logo(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _LogoPainter());
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 108);
    final p = Paint()..color = const Color(0xFF12724A);
    c.drawRRect(RRect.fromLTRBR(0, 0, 108, 108, const Radius.circular(28)), p);
    c.drawCircle(const Offset(54, 70), 20, p..color = const Color(0xFFFFC83D));
    p.color = Colors.white;
    c.drawRect(const Rect.fromLTRB(51, 34, 57, 52), p);
    c.drawPath(Path()..moveTo(54, 42)..quadraticBezierTo(30, 42, 28, 22)..quadraticBezierTo(52, 20, 54, 42)
      ..quadraticBezierTo(56, 14, 82, 16)..quadraticBezierTo(80, 42, 54, 42), p);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => false;
}
