import 'package:flutter/material.dart';

import 'screens/dashboard_screen.dart';
import 'services/live_sensor_stream.dart';

void main() {
  runApp(const SmartWellMonitorApp());
}

/// Akıllı Yeraltı Suyu İzleme ve Pompa Koruma Sistemi ana uygulama bileşeni.
class SmartWellMonitorApp extends StatefulWidget {
  const SmartWellMonitorApp({
    super.key,
    this.liveService,
  });

  /// Testlerde veya dış kaynak enjeksiyonunda özel servis geçmek için opsiyonel.
  final LiveSensorStreamService? liveService;

  @override
  State<SmartWellMonitorApp> createState() => _SmartWellMonitorAppState();
}

class _SmartWellMonitorAppState extends State<SmartWellMonitorApp> {
  late final LiveSensorStreamService _liveService;
  late final bool _ownsService;
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.liveService == null;
    _liveService = widget.liveService ?? LiveSensorStreamService();
  }

  @override
  void dispose() {
    if (_ownsService) {
      _liveService.dispose();
    }
    super.dispose();
  }

  bool _isCurrentlyDark(BuildContext context) {
    if (_themeMode == ThemeMode.system) {
      return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    }
    return _themeMode == ThemeMode.dark;
  }

  void _toggleTheme(BuildContext context) {
    final currentlyDark = _isCurrentlyDark(context);
    setState(() {
      _themeMode = currentlyDark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  ThemeData _buildTheme(Brightness brightness) {
    const seedColor = Color(0xFF0E7490);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: brightness == Brightness.dark
          ? colorScheme.surface
          : const Color(0xFFF4F7F9),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: brightness == Brightness.dark
            ? colorScheme.surface
            : const Color(0xFFF4F7F9),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colorScheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Akıllı Yeraltı Suyu İzleme',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      themeMode: _themeMode,
      home: Builder(
        builder: (innerContext) => DashboardScreen(
          liveService: _liveService,
          isDarkMode: _isCurrentlyDark(innerContext),
          onToggleTheme: () => _toggleTheme(innerContext),
        ),
      ),
    );
  }
}
