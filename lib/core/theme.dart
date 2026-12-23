import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// All colours of the app live here, for light and dark mode.
class AppColors {
  final Color bg, card, line, ink, muted, green, greenSoft, onGreen, amber, amberSoft, red, redSoft, blue, blueSoft;
  const AppColors({
    required this.bg,
    required this.card,
    required this.line,
    required this.ink,
    required this.muted,
    required this.green,
    required this.greenSoft,
    required this.onGreen,
    required this.amber,
    required this.amberSoft,
    required this.red,
    required this.redSoft,
    required this.blue,
    required this.blueSoft,
  });

  /// The green of the national flag of Pakistan.
  static const flagGreen = Color(0xFF01411C);

  static const light = AppColors(
    bg: Color(0xFFF4F2EE),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFD9D5CC),
    ink: Color(0xFF16201A),
    muted: Color(0xFF59665E),
    green: flagGreen,
    greenSoft: Color(0xFFE4EEE7),
    onGreen: Color(0xFFFFFFFF),
    amber: Color(0xFF8A5200),
    amberSoft: Color(0xFFFBEFD9),
    red: Color(0xFFA1281F),
    redSoft: Color(0xFFFAE8E5),
    blue: Color(0xFF1D5584),
    blueSoft: Color(0xFFE5EEF6),
  );

  static const dark = AppColors(
    bg: Color(0xFF050706),
    card: Color(0xFF1A221D),
    line: Color(0xFF37433B),
    ink: Color(0xFFEAF0EC),
    muted: Color(0xFFA2AFA7),
    green: Color(0xFF86CFA3),
    greenSoft: Color(0xFF1C3427),
    onGreen: Color(0xFF05230F),
    amber: Color(0xFFF0B95B),
    amberSoft: Color(0xFF3A2C12),
    red: Color(0xFFF19A90),
    redSoft: Color(0xFF3F1F1B),
    blue: Color(0xFF8FC0E8),
    blueSoft: Color(0xFF182C3D),
  );
}

extension ThemeHelpers on BuildContext {
  AppColors get c => Theme.of(this).brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  TextTheme get t => Theme.of(this).textTheme;
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  final text = GoogleFonts.nunitoTextTheme(base.textTheme).apply(bodyColor: c.ink, displayColor: c.ink);
  const radius = BorderRadius.all(Radius.circular(6));
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: color, width: width));

  return base.copyWith(
    scaffoldBackgroundColor: c.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.flagGreen, brightness: brightness).copyWith(
      primary: c.green,
      onPrimary: c.onGreen,
      surface: c.card,
      onSurface: c.ink,
      error: c.red,
      outline: c.line,
    ),
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(fontSize: 28, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.4),
      titleLarge: text.titleLarge?.copyWith(fontSize: 20, height: 1.25, fontWeight: FontWeight.w800, letterSpacing: -0.2),
      titleMedium: text.titleMedium?.copyWith(letterSpacing: 0, fontSize: 16, height: 1.3, fontWeight: FontWeight.w700),
      bodyLarge: text.bodyLarge?.copyWith(letterSpacing: 0, fontSize: 16, height: 1.5),
      bodyMedium: text.bodyMedium?.copyWith(letterSpacing: 0, fontSize: 14.5, height: 1.45),
      bodySmall: text.bodySmall?.copyWith(letterSpacing: 0, fontSize: 13, height: 1.4, color: c.muted),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: Border(bottom: BorderSide(color: c.line)),
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w800, color: c.ink),
    ),
    dividerColor: c.line,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      labelStyle: TextStyle(color: c.muted),
      hintStyle: TextStyle(color: c.muted),
      helperMaxLines: 3,
      errorMaxLines: 3,
      border: border(c.line),
      enabledBorder: border(c.line),
      focusedBorder: border(c.green, 2),
      errorBorder: border(c.red),
      focusedErrorBorder: border(c.red, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.green,
        foregroundColor: c.onGreen,
        minimumSize: const Size(64, 50),
        shape: const RoundedRectangleBorder(borderRadius: radius),
        textStyle: text.titleMedium?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: const Size(64, 48),
        side: BorderSide(color: c.line),
        shape: const RoundedRectangleBorder(borderRadius: radius),
        textStyle: text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.green,
        minimumSize: const Size(48, 44),
        textStyle: text.titleMedium?.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.card,
      selectedColor: c.greenSoft,
      side: BorderSide(color: c.line),
      labelStyle: text.bodyMedium?.copyWith(color: c.ink, fontWeight: FontWeight.w500),
      checkmarkColor: c.green,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(6))),
    ),
    segmentedButtonTheme: const SegmentedButtonThemeData(style: ButtonStyle(shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)))),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.selected) ? c.green : c.muted),
      thumbColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.selected) ? c.onGreen : c.muted),
      trackColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.selected) ? c.green : c.card),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.card,
      indicatorColor: c.greenSoft,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(text.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
