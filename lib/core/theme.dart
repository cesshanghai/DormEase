import 'package:flutter/material.dart';

// DormEase brand reds: a rich deep burgundy primary, a darker wine accent, and
// a restrained warm tint for selected and supporting surfaces.
const kMaroon = Color(0xFF7D1938);
const kMaroonDark = Color(0xFF5B0E26);
const kBrandRedLight = Color(0xFF962348);
const kBg = Color(0xFFF8F8F8);
const kSurface = Color(0xFFFFFFFF);
const kBorder = Color(0xFFE5E7EB);
const kTextPrimary = Color(0xFF1F2937);
const kTextSecondary = Color(0xFF667085);
const kBrandTint = Color(0xFFFBF0F3);
const kSuccess = Color(0xFF15803D);
const kSuccessSurface = Color(0xFFECFDF3);
const kWarning = Color(0xFFB45309);
const kWarningSurface = Color(0xFFFFF7E6);
const kError = Color(0xFFB42318);
const kErrorSurface = Color(0xFFFEF3F2);
const kInfo = Color(0xFF0369A1);
const kInfoSurface = Color(0xFFEFF8FF);

abstract final class DmSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

abstract final class DmRadius {
  static const control = 10.0;
  static const card = 14.0;
  static const dialog = 18.0;
  static const pill = 999.0;
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: kMaroon).copyWith(
    primary: kMaroon,
    onPrimary: kSurface,
    primaryContainer: kBrandTint,
    onPrimaryContainer: kMaroonDark,
    secondary: kMaroonDark,
    onSecondary: kSurface,
    secondaryContainer: kBrandTint,
    onSecondaryContainer: kMaroonDark,
    tertiary: kMaroonDark,
    onTertiary: kSurface,
    tertiaryContainer: kBrandTint,
    onTertiaryContainer: kMaroonDark,
    surface: kSurface,
    onSurface: kTextPrimary,
    outline: kBorder,
    error: kError,
    onError: kSurface,
  );
  OutlineInputBorder border(Color c) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(DmRadius.control),
        borderSide: BorderSide(color: c),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kBg,
    iconTheme: const IconThemeData(color: kTextSecondary, size: 20),
    textTheme: const TextTheme(
      headlineSmall:
          TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w700),
      titleLarge:
          TextStyle(fontSize: 20, height: 1.25, fontWeight: FontWeight.w700),
      titleMedium:
          TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45),
      bodySmall: TextStyle(fontSize: 12, height: 1.4),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: kSurface,
      foregroundColor: kTextPrimary,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
          color: kTextPrimary, fontSize: 18, fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: kSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DmRadius.card),
        side: const BorderSide(color: kBorder),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: kSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DmRadius.dialog),
      ),
      titleTextStyle: const TextStyle(
          color: kTextPrimary, fontSize: 20, fontWeight: FontWeight.w700),
      contentTextStyle:
          const TextStyle(color: kTextSecondary, fontSize: 14, height: 1.45),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: kSurface,
      modalBackgroundColor: kSurface,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(DmRadius.dialog),
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: kBorder,
      thickness: 1,
      space: 1,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: kMaroon,
      linearTrackColor: kBrandTint,
      circularTrackColor: kBrandTint,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(kBorder),
      enabledBorder: border(kBorder),
      focusedBorder: border(kMaroon),
      errorBorder: border(kError),
      focusedErrorBorder: border(kError),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kMaroon,
        foregroundColor: kSurface,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DmRadius.control)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: kMaroon,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        side: const BorderSide(color: kBorder),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DmRadius.control)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: kMaroon,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DmRadius.control)),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(
        color: kMaroonDark,
        borderRadius: BorderRadius.circular(DmRadius.control),
      ),
      textStyle: const TextStyle(color: kSurface, fontSize: 12),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: kSurface,
      indicatorColor: kBrandTint,
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? kMaroonDark
                : kTextSecondary,
          )),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: kTextPrimary,
      contentTextStyle: const TextStyle(color: kSurface, fontSize: 14),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DmRadius.control)),
    ),
  );
}
