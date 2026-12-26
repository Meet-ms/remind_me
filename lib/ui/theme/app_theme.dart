import 'package:material_ui/material_ui.dart';

import '../../models/condition.dart';

const appFontFamily = 'Urbanist';

/// Colours of the design that the Material colour scheme has no slot for.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.gradient,
    required this.panel,
    required this.time,
    required this.location,
    required this.wifi,
    required this.battery,
    required this.spark,
    required this.tray,
    required this.shadow,
  });

  static const light = AppPalette(
    gradient: [Color(0xFFBFEBD9), Color(0xFFDCEFF0), Color(0xFFF3F7FB)],
    panel: Color(0xFFF7F9FA),
    time: Color(0xFFD9D2FA),
    location: Color(0xFFFBE7A1),
    wifi: Color(0xFFFBC4B4),
    battery: Color(0xFFC5EFD8),
    spark: Color(0xFF1FB386),
    tray: Color(0xFFE4EBEA),
    shadow: Color(0x40000000),
  );

  static const dark = AppPalette(
    gradient: [Color(0xFF133A30), Color(0xFF12262A), Color(0xFF0E1315)],
    panel: Color(0xFF151B1D),
    time: Color(0xFF393260),
    location: Color(0xFF54471A),
    wifi: Color(0xFF5C3128),
    battery: Color(0xFF1F4A37),
    spark: Color(0xFF6FF2C6),
    tray: Color(0xFF0B1012),
    shadow: Color(0x99000000),
  );

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  /// Background of the home screen and pages, top to bottom.
  final List<Color> gradient;

  /// The sheet the tabs and cards sit on.
  final Color panel;
  final Color time;
  final Color location;
  final Color wifi;
  final Color battery;

  /// The light that runs along the Create button's border.
  final Color spark;

  /// Behind the Create bar's buttons: a shade darker than [panel], so the
  /// buttons stand out raised from it.
  final Color tray;

  /// The shadow of raised buttons.
  final Color shadow;

  Color forTrigger(ConditionType? type) => switch (type) {
    ConditionType.time || null => time,
    ConditionType.location => location,
    ConditionType.wifi => wifi,
    ConditionType.battery => battery,
  };

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

ThemeData appTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final palette = isDark ? AppPalette.dark : AppPalette.light;
  final ink = isDark ? const Color(0xFFEDF3F2) : const Color(0xFF16201E);
  final paper = isDark ? const Color(0xFF222A2D) : Colors.white;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF3E9C82),
        brightness: brightness,
      ).copyWith(
        primary: ink,
        onPrimary: paper,
        secondaryContainer: palette.battery,
        onSecondaryContainer: ink,
        surface: paper,
        onSurface: ink,
        error: isDark ? const Color(0xFFFF8A80) : const Color(0xFFD93A34),
      );
  const pill = StadiumBorder();
  OutlineInputBorder field(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(20),
    borderSide: BorderSide(color: color, width: 1.5),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: appFontFamily,
    scaffoldBackgroundColor: palette.panel,
    extensions: [palette],
    cardTheme: CardThemeData(
      color: paper,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: paper),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: paper,
      border: field(scheme.outlineVariant),
      enabledBorder: field(scheme.outlineVariant),
      focusedBorder: field(ink),
      errorBorder: field(scheme.error),
      focusedErrorBorder: field(scheme.error),
    ),
    chipTheme: const ChipThemeData(shape: pill),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: pill),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: pill, backgroundColor: paper),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
