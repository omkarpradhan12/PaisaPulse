import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  @visibleForTesting
  static bool useGoogleFonts = true;

  static ThemeData? _cachedDarkTheme;
  static bool? _cachedDarkFonts;
  static ThemeData? _cachedLightTheme;
  static bool? _cachedLightFonts;

  static const Color bgColor = Color(0xFF0F121B);
  static const Color cardColor = Color(0xFF161925);
  static const Color primaryGreen = Color(0xFF00C458);
  static const Color primaryRed = Color(0xFFE53935);
  static const Color primaryBlue = Color(0xFF1E88E5);
  static const Color primaryYellow = Color(0xFFFFB300);
  static const Color textMain = Colors.white;
  static const Color textMuted = Color(0xFF8A92A6);
  static const Color navBarColor = Color(0xFF11141E);

  // Dynamic getters
  static Color getCardColor(BuildContext context) => Theme.of(context).colorScheme.surface;
  static Color getBgColor(BuildContext context) => Theme.of(context).scaffoldBackgroundColor;
  static Color getTextMain(BuildContext context) => Theme.of(context).textTheme.bodyLarge?.color ?? textMain;
  static Color getTextMuted(BuildContext context) => Theme.of(context).textTheme.bodyMedium?.color ?? textMuted;
  static Color getBorderColor(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF232838) : const Color(0xFFE2E8F0);

  static TextTheme _buildTextTheme(TextTheme base, Color mainColor, Color mutedColor) {
    final themed = useGoogleFonts ? GoogleFonts.interTextTheme(base) : base;
    TextStyle font({required Color color, FontWeight? weight}) => useGoogleFonts
        ? GoogleFonts.inter(color: color, fontWeight: weight)
        : TextStyle(
            color: color,
            fontWeight: weight,
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['Segoe UI Emoji'],
          );

    return themed.copyWith(
      displayLarge: font(color: mainColor, weight: FontWeight.bold),
      displayMedium: font(color: mainColor, weight: FontWeight.bold),
      displaySmall: font(color: mainColor, weight: FontWeight.bold),
      headlineMedium: font(color: mainColor, weight: FontWeight.w600),
      headlineSmall: font(color: mainColor, weight: FontWeight.w600),
      titleLarge: font(color: mainColor, weight: FontWeight.w600),
      titleMedium: font(color: mainColor, weight: FontWeight.w500),
      titleSmall: font(color: mutedColor, weight: FontWeight.w500),
      bodyLarge: font(color: mainColor),
      bodyMedium: font(color: mutedColor),
    );
  }

  static ThemeData get darkTheme {
    if (_cachedDarkTheme != null && _cachedDarkFonts == useGoogleFonts) {
      return _cachedDarkTheme!;
    }
    _cachedDarkFonts = useGoogleFonts;
    _cachedDarkTheme = ThemeData(
      brightness: Brightness.dark,
      fontFamily: useGoogleFonts ? null : 'Roboto',
      fontFamilyFallback: useGoogleFonts ? null : const ['Segoe UI Emoji'],
      scaffoldBackgroundColor: bgColor,
      primaryColor: primaryGreen,
      colorScheme: const ColorScheme.dark(
        primary: primaryGreen,
        secondary: primaryGreen,
        surface: cardColor,
      ),
      textTheme: _buildTextTheme(ThemeData.dark().textTheme, textMain, textMuted),
      appBarTheme: AppBarTheme(
        backgroundColor: bgColor,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: textMain),
        titleTextStyle: TextStyle(
          color: textMain,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          fontFamily: useGoogleFonts ? null : 'Roboto',
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: navBarColor,
        selectedItemColor: primaryGreen,
        unselectedItemColor: textMuted,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF232838), width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bgColor,
        hintStyle: const TextStyle(color: textMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF232838)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF232838)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primaryGreen),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryGreen,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
          textStyle: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            fontFamily: useGoogleFonts ? null : 'Roboto',
          ),
        ),
      ),
    );
    return _cachedDarkTheme!;
  }

  static ThemeData get lightTheme {
    if (_cachedLightTheme != null && _cachedLightFonts == useGoogleFonts) {
      return _cachedLightTheme!;
    }
    _cachedLightFonts = useGoogleFonts;
    const Color lightBg = Color(0xFFF5F7FA);
    const Color lightCard = Colors.white;
    const Color lightTextMain = Color(0xFF1E293B);
    const Color lightTextMuted = Color(0xFF64748B);
    const Color lightNavBar = Colors.white;

    _cachedLightTheme = ThemeData(
      brightness: Brightness.light,
      fontFamily: useGoogleFonts ? null : 'Roboto',
      fontFamilyFallback: useGoogleFonts ? null : const ['Segoe UI Emoji'],
      scaffoldBackgroundColor: lightBg,
      primaryColor: primaryGreen,
      colorScheme: const ColorScheme.light(
        primary: primaryGreen,
        secondary: primaryGreen,
        surface: lightCard,
      ),
      textTheme: _buildTextTheme(ThemeData.light().textTheme, lightTextMain, lightTextMuted),
      appBarTheme: AppBarTheme(
        backgroundColor: lightBg,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: lightTextMain),
        titleTextStyle: TextStyle(
          color: lightTextMain,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          fontFamily: useGoogleFonts ? null : 'Roboto',
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: lightNavBar,
        selectedItemColor: primaryGreen,
        unselectedItemColor: lightTextMuted,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      cardTheme: CardThemeData(
        color: lightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: lightCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightBg,
        hintStyle: const TextStyle(color: lightTextMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primaryGreen),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryGreen,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
          textStyle: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            fontFamily: useGoogleFonts ? null : 'Roboto',
          ),
        ),
      ),
    );
    return _cachedLightTheme!;
  }
}
