import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';

class CmTheme {
  static const _appearanceKey = 'checkmate.appearance.dark.v1';
  static final _mode = ValueNotifier<ThemeMode>(ThemeMode.light);
  static ValueListenable<ThemeMode> get appearance => _mode;

  static Future<void> restoreAppearance() async {
    try {
      final dark = await SharedPreferencesAsync().getBool(_appearanceKey);
      _mode.value = dark == true ? ThemeMode.dark : ThemeMode.light;
    } catch (_) {
      // Storage can be unavailable in a private browser window.
      _mode.value = ThemeMode.light;
    }
  }

  static Future<void> setDark(bool dark) async {
    await SharedPreferencesAsync().setBool(_appearanceKey, dark);
    _mode.value = dark ? ThemeMode.dark : ThemeMode.light;
  }

  // Helpers for existing style factories without a BuildContext.
  static bool get _night => _mode.value == ThemeMode.dark;
  static Color get activeInk => _night ? textPrimaryDark : navy;
  static Color get activeMuted => _night ? textSecondaryDark : slateText;
  static Color get activeLine => _night ? hairlineDividerDark : lineBorder;
  static Color get activePage => _night ? backgroundDark : background;
  static Color get activeSurface => _night ? surfaceDark : surfaceWhite;
  static Color get activeFill => _night ? mutedFieldFillDark : mutedFieldFill;

  static const String fontFamily = 'CheckMate';

  static const Color navy = Color(0xFF111C33);
  static const Color emeraldSuccess = Color(0xFF10B981);
  static const Color amberWarning = Color(0xFFF59E0B);
  static const Color redDanger = Color(0xFFDC2626);
  static const Color slateText = Color(0xFF64748B);
  static const Color lineBorder = Color(0xFFE2E8F0);
  static const Color background = Color(0xFFF8FAFC);
  static const Color surfaceWhite = Color(0xFFFFFFFF);

  static const Color navyTint = Color(0xFFDEEDFF);

  // Brand, semantic, surface & hairline tokens (light — uniform navy/slate)
  static const Color brandIndigo = navy;
  static const Color brandSoft = Color(0xFFF1F5F9);
  static const Color brandBorder = Color(0xFFE2E8F0);
  static const Color successInk = Color(0xFF047857);
  static const Color successSoft = Color(0xFFECFDF5);
  static const Color successBorder = Color(0xFFA7F3D0);
  static const Color dangerSoft = Color(0xFFFEF2F2);
  static const Color dangerBorder = Color(0xFFFECACA);
  static const Color headerGradientStart = Color(0xFF111C33);
  static const Color headerGradientEnd = Color(0xFF1E2D4D);
  static const Color hairlineDivider = Color(0xFFE2E8F0);
  static const Color mutedFieldFill = Color(0xFFF1F5F9);
  static const Color disabledFill = Color(0xFFE2E8F0);
  static const Color disabledInk = Color(0xFF94A3B8);
  static const Color slateShadowBase = Color(0xFF0F172A);

  // Brand, semantic, surface & hairline tokens (dark — uniform navy/slate)
  static const Color backgroundDark = Color(0xFF0B1120);
  static const Color surfaceDark = Color(0xFF111A2E);
  static const Color textPrimaryDark = Color(0xFFF8FAFC);
  static const Color textSecondaryDark = Color(0xFF94A3B8);
  static const Color brandIndigoDark = Color(0xFFCBD5E1);
  static const Color brandSoftDark = Color(0xFF1E293B);
  static const Color brandBorderDark = Color(0xFF334155);
  static const Color successDark = Color(0xFF34D399);
  static const Color successSoftDark = Color(0xFF0B2B24);
  static const Color successBorderDark = Color(0xFF065F46);
  static const Color dangerDark = Color(0xFFF87171);
  static const Color dangerSoftDark = Color(0xFF2D1419);
  static const Color dangerBorderDark = Color(0xFF7F1D1D);
  static const Color headerGradientStartDark = Color(0xFF111C33);
  static const Color headerGradientEndDark = Color(0xFF1E293B);
  static const Color hairlineDividerDark = Color(0xFF1E293B);
  static const Color mutedFieldFillDark = Color(0xFF0F172A);
  static const Color disabledFillDark = Color(0xFF1E293B);
  static const Color disabledInkDark = Color(0xFF64748B);
  static const Color darkShadowBase = Color(0xFF020617);

  // NEW — Hero gradient foreground accents
  static final Color heroBadgeFill = surfaceWhite.withValues(
    alpha: 0.14,
  ); // NEW
  static final Color heroBadgeBorder = surfaceWhite.withValues(
    alpha: 0.22,
  ); // NEW
  static final Color heroSubtitleOnGradient = surfaceWhite.withValues(
    alpha: 0.84,
  ); // NEW

  static const Color transparent = Colors.transparent;
  static final Color mutedOnNavy = surfaceWhite.withValues(alpha: 179 / 255);
  static final Color translucentOnNavy = surfaceWhite.withValues(
    alpha: 61 / 255,
  );
  static final Color sidebarSecondaryText = surfaceWhite.withValues(
    alpha: 0.60,
  );
  static final Color sidebarDivider = surfaceWhite.withValues(alpha: 0.12);
  static final Color sidebarSelectionOverlay = surfaceWhite.withValues(
    alpha: 0.10,
  );
  static final Color sidebarActiveSurface = Color.alphaBlend(
    sidebarDivider,
    navy,
  );

  static Color navigationBackdrop(double progress) =>
      navy.withValues(alpha: 0.50 * progress);

  static final Color dialogBackdrop = navy.withValues(alpha: 138 / 255);
  static final Color sectionDialogBackdrop = navy.withValues(alpha: 97 / 255);
  static final Color studentDialogBackdrop = navy.withValues(alpha: 140 / 255);
  static final Color scorebookDialogBackdrop = navy.withValues(alpha: 0.60);
  static final Color studentDialogShadow = navy.withValues(alpha: 128 / 255);

  static final Color subtleCardShadow = navy.withValues(alpha: 0.03);
  static final Color scanCardShadow = navy.withValues(alpha: 0.04);
  static final Color panelShadow = navy.withValues(alpha: 0.05);
  static final Color fieldShadow = navy.withValues(alpha: 0.06);
  static final Color raisedPanelShadow = navy.withValues(alpha: 0.08);
  static final Color importCardShadow = navy.withValues(alpha: 26 / 255);
  static final Color moduleCardShadow = navy.withValues(alpha: 0.12);
  static final Color darkPanelShadow = navy.withValues(alpha: 0.30);

  // NEW — Reusable header gradients & soft card shadows
  static const LinearGradient cmHeaderGradient = LinearGradient(
    // NEW
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [headerGradientStart, headerGradientEnd],
  );

  static const LinearGradient cmHeaderGradientDark = LinearGradient(
    // NEW
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [headerGradientStartDark, headerGradientEndDark],
  );

  static final List<BoxShadow> cmCardShadow = [
    // NEW
    BoxShadow(
      color: slateShadowBase.withValues(alpha: 0.06),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: slateShadowBase.withValues(alpha: 0.18),
      blurRadius: 24,
      offset: const Offset(0, 8),
      spreadRadius: -12,
    ),
  ];

  static final List<BoxShadow> cmCardShadowDark = [
    // NEW
    BoxShadow(
      color: darkShadowBase.withValues(alpha: 0.30),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: darkShadowBase.withValues(alpha: 0.45),
      blurRadius: 24,
      offset: const Offset(0, 8),
      spreadRadius: -12,
    ),
  ];

  // NEW — Spacing, layout & radius scale
  static const double spaceXxs = 2; // NEW
  static const double spaceXs = 4; // NEW
  static const double spaceSm = 8; // NEW
  static const double spaceMd = 10; // NEW
  static const double spaceLg = 12; // NEW
  static const double spaceXl = 14; // NEW
  static const double space2xl = 20; // NEW

  static const double radiusTile = 12; // NEW
  static const double radiusField = 14; // NEW
  static const double radiusButton = 14; // NEW
  static const double radiusCard = 22; // NEW
  static const double radiusPill = 999; // NEW

  static const double scannerPageMaxWidth = 640; // NEW
  static const double scannerButtonHeight = 44; // NEW
  static const double scannerAppBarHeight = 48; // NEW

  static const Color cameraFrameStable = Color(0xFF16A34A);
  static const Color cameraFrameDetected = Color(0xFF2563EB);
  static final Color cameraInfoOverlay = navy.withValues(alpha: 0.85);
  static final Color cameraControlsOverlay = navy.withValues(alpha: 0.94);
  static final Color cameraFrameOverlay = navy.withValues(alpha: 0.55);
  static final Color cameraFrameBorder = surfaceWhite.withValues(alpha: 0.80);
  static final Color cameraActionBorder = surfaceWhite.withValues(
    alpha: 98 / 255,
  );
  static final Color cameraRetryBorder = surfaceWhite.withValues(
    alpha: 138 / 255,
  );
  static final Color cameraShutterShadow = navy.withValues(alpha: 0.40);

  // NEW — Brightness-aware color, gradient & shadow resolvers
  static bool _isDark(BuildContext context) => // NEW
      Theme.of(context).brightness == Brightness.dark;

  static Color pageBackground(BuildContext context) => // NEW
      _isDark(context) ? backgroundDark : background;

  static Color cardSurface(BuildContext context) => // NEW
      _isDark(context) ? surfaceDark : surfaceWhite;

  static Color primaryInk(BuildContext context) => // NEW
      _isDark(context) ? textPrimaryDark : navy;

  static Color mutedInk(BuildContext context) => // NEW
      _isDark(context) ? textSecondaryDark : slateText;

  static Color brandColor(BuildContext context) => // NEW
      _isDark(context) ? brandIndigoDark : brandIndigo;

  static Color brandSoftFill(BuildContext context) => // NEW
      _isDark(context) ? brandSoftDark : brandSoft;

  static Color brandStroke(BuildContext context) => // NEW
      _isDark(context) ? brandBorderDark : brandBorder;

  static Color successColor(BuildContext context) => // NEW
      _isDark(context) ? successDark : emeraldSuccess;

  static Color successPillInk(BuildContext context) => // NEW
      _isDark(context) ? successDark : successInk;

  static Color successSoftFill(BuildContext context) => // NEW
      _isDark(context) ? successSoftDark : successSoft;

  static Color successStroke(BuildContext context) => // NEW
      _isDark(context) ? successBorderDark : successBorder;

  static Color dangerColor(BuildContext context) => // NEW
      _isDark(context) ? dangerDark : redDanger;

  static Color dangerSoftFill(BuildContext context) => // NEW
      _isDark(context) ? dangerSoftDark : dangerSoft;

  static Color dangerStroke(BuildContext context) => // NEW
      _isDark(context) ? dangerBorderDark : dangerBorder;

  static Color hairline(BuildContext context) => // NEW
      _isDark(context) ? hairlineDividerDark : hairlineDivider;

  static Color fieldFill(BuildContext context) => // NEW
      _isDark(context) ? mutedFieldFillDark : mutedFieldFill;

  static Color primaryActionFill(BuildContext context) =>
      _isDark(context) ? const Color(0xFF334155) : navy;

  static Color disabledSurface(BuildContext context) => // NEW
      _isDark(context) ? disabledFillDark : disabledFill;

  static Color disabledForeground(BuildContext context) => // NEW
      _isDark(context) ? disabledInkDark : disabledInk;

  static LinearGradient headerGradientFor(BuildContext context) => // NEW
      _isDark(context) ? cmHeaderGradientDark : cmHeaderGradient;

  static List<BoxShadow> cardShadowFor(BuildContext context) => // NEW
      _isDark(context) ? cmCardShadowDark : cmCardShadow;

  // NEW — Scanner screen typography helpers (uses CmTheme.fontFamily)
  static TextStyle appBarTitleStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: primaryInk(context),
  );

  static TextStyle heroHeadingStyle(BuildContext context) => const TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    height: 1.25,
    color: surfaceWhite,
  );

  static TextStyle heroSubtitleStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: heroSubtitleOnGradient,
  );

  static TextStyle fieldLabelStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.7,
    color: mutedInk(context),
  );

  static TextStyle fieldValueStyle(
    // NEW
    BuildContext context, {
    bool isEmpty = false,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: isEmpty ? FontWeight.w500 : FontWeight.w700,
    height: 1.3,
    color: isEmpty ? mutedInk(context) : primaryInk(context),
  );

  static TextStyle cardTitleStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 15.5,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.15,
    color: primaryInk(context),
  );

  static TextStyle bodyMutedStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: mutedInk(context),
  );

  static TextStyle calloutTextStyle(
    // NEW
    BuildContext context, {
    bool isError = false,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.45,
    color: isError ? dangerColor(context) : primaryInk(context),
  );

  static TextStyle itemsPillStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: successPillInk(context),
  );

  static TextStyle metaChipStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: mutedInk(context),
  );

  static TextStyle partTitleStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: primaryInk(context),
  );

  static TextStyle partDetailStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    color: mutedInk(context),
  );

  static TextStyle partBadgeStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: primaryInk(context),
  );

  static TextStyle trustLabelStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    color: mutedInk(context),
  );

  static TextStyle statusLoadingStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 13.5,
    fontWeight: FontWeight.w600,
    color: primaryInk(context),
  );

  static TextStyle actionButtonTextStyle(BuildContext context) => // NEW
  const TextStyle(
    fontFamily: fontFamily,
    fontSize: 14.5,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.1,
  );

  static TextStyle calloutButtonTextStyle(BuildContext context) => // NEW
  const TextStyle(
    fontFamily: fontFamily,
    fontSize: 13.5,
    fontWeight: FontWeight.w700,
  );

  // NEW — Verification colors and typography
  static const Color verificationCorrectFillInk = navy; // NEW
  static const Color verificationIncorrectFillInk = surfaceWhite; // NEW
  static const Color _verificationLightWarningInk = Color(0xFF92400E); // NEW

  static Color verificationKeyInk(BuildContext context) => // NEW
      _isDark(context) ? emeraldSuccess : successInk;

  static Color verificationWarningInk(BuildContext context) => // NEW
      _isDark(context) ? amberWarning : _verificationLightWarningInk;

  static Color verificationWarningFill(BuildContext context) => // NEW
  Color.alphaBlend(
    amberWarning.withValues(alpha: _isDark(context) ? 0.16 : 0.10),
    cardSurface(context),
  );

  static Color verificationWarningStroke(BuildContext context) => // NEW
      amberWarning.withValues(alpha: _isDark(context) ? 0.5 : 0.42);

  static TextStyle verificationTitleStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 19,
    fontWeight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.25,
    color: primaryInk(context),
  );

  static TextStyle verificationFieldStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.35,
    color: primaryInk(context),
  );

  static TextStyle verificationScoreStyle(BuildContext context) => TextStyle(
    // NEW
    fontFamily: fontFamily,
    fontSize: 19,
    fontWeight: FontWeight.w700,
    color: primaryInk(context),
  );

  static const TextStyle verificationBubbleLetterStyle = TextStyle(
    // UPDATED
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
  );

  // NEW — Scanner screen button styles (explicit enabled vs disabled states)
  static ButtonStyle scannerPrimaryButtonStyle(BuildContext context) => // NEW
  FilledButton.styleFrom(
    backgroundColor: primaryActionFill(context),
    foregroundColor: surfaceWhite,
    disabledBackgroundColor: disabledSurface(context),
    disabledForegroundColor: disabledForeground(context),
    minimumSize: const Size.fromHeight(scannerButtonHeight),
    padding: const EdgeInsets.symmetric(horizontal: spaceXl, vertical: spaceMd),
    elevation: 0,
    textStyle: actionButtonTextStyle(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusButton),
    ),
  );

  static ButtonStyle scannerSecondaryButtonStyle(BuildContext context) => // NEW
  ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(
      Size.fromHeight(scannerButtonHeight),
    ),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: spaceXl, vertical: spaceMd),
    ),
    textStyle: WidgetStatePropertyAll(actionButtonTextStyle(context)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusButton)),
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return fieldFill(context);
      }
      return cardSurface(context);
    }),
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return disabledForeground(context);
      }
      return primaryInk(context);
    }),
    side: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return BorderSide(color: hairline(context));
      }
      return BorderSide(color: primaryInk(context).withValues(alpha: 0.24));
    }),
  );

  static ButtonStyle scannerCalloutButtonStyle(
    // NEW
    BuildContext context, {
    bool isError = false,
  }) => ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: spaceLg, vertical: spaceSm),
    ),
    textStyle: WidgetStatePropertyAll(calloutButtonTextStyle(context)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusTile)),
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return cardSurface(context).withValues(alpha: 0.65);
      }
      return cardSurface(context);
    }),
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return mutedInk(context);
      }
      return isError ? dangerColor(context) : brandColor(context);
    }),
    side: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return BorderSide(color: hairline(context));
      }
      return BorderSide(
        color: isError ? dangerStroke(context) : brandStroke(context),
      );
    }),
  );

  static final ButtonStyle primaryButtonStyle = FilledButton.styleFrom(
    backgroundColor: navy,
    foregroundColor: surfaceWhite,
    minimumSize: const Size(0, 44),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusButton),
    ),
  );

  static InputDecoration defaultInputDecoration(String hint, IconData icon) {
    final borderRadius = BorderRadius.circular(radiusField);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: color, width: width),
        );

    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: activeInk),
      filled: true,
      fillColor: activePage,
      border: border(_night ? textSecondaryDark : lineBorder),
      enabledBorder: border(_night ? textSecondaryDark : lineBorder),
      focusedBorder: border(activeInk, 1.5),
      errorBorder: border(redDanger),
      focusedErrorBorder: border(redDanger, 1.5),
    );
  }

  static SnackBar feedbackSnackBar(
    String message, {
    Color? color,
    Duration duration = const Duration(milliseconds: 4000),
    double? minimumHeight,
  }) {
    final isError = color == redDanger;
    final text = Text(
      message,
      style: color == null
          ? null
          : TextStyle(color: isError ? redDanger : navy),
    );
    return SnackBar(
      duration: duration,
      backgroundColor: isError ? surfaceWhite : color,
      padding: minimumHeight == null
          ? null
          : const EdgeInsets.symmetric(horizontal: 24),
      content: minimumHeight == null
          ? text
          : ConstrainedBox(
              constraints: BoxConstraints(minHeight: minimumHeight),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: text,
                ),
              ),
            ),
    );
  }

  static ThemeData get light => ThemeData(
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: background,
    appBarTheme: const AppBarTheme(
      toolbarHeight: 64,
      backgroundColor: surfaceWhite,
      foregroundColor: navy,
      surfaceTintColor: transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: navy,
      ),
    ),
    colorScheme: const ColorScheme.light(
      primary: navy,
      onPrimary: surfaceWhite,
      primaryContainer: navy,
      onPrimaryContainer: surfaceWhite,
      secondary: navy,
      onSecondary: surfaceWhite,
      secondaryContainer: lineBorder,
      onSecondaryContainer: navy,
      tertiary: navy,
      onTertiary: surfaceWhite,
      tertiaryContainer: lineBorder,
      onTertiaryContainer: navy,
      surface: surfaceWhite,
      onSurface: navy,
      onSurfaceVariant: slateText,
      surfaceDim: lineBorder,
      surfaceBright: surfaceWhite,
      surfaceContainerLowest: surfaceWhite,
      surfaceContainerLow: surfaceWhite,
      surfaceContainer: surfaceWhite,
      surfaceContainerHigh: surfaceWhite,
      surfaceContainerHighest: lineBorder,
      surfaceTint: transparent,
      outline: lineBorder,
      outlineVariant: lineBorder,
      error: redDanger,
      onError: surfaceWhite,
      errorContainer: surfaceWhite,
      onErrorContainer: redDanger,
      inverseSurface: navy,
      onInverseSurface: surfaceWhite,
      inversePrimary: surfaceWhite,
      shadow: navy,
      scrim: navy,
    ),
    dividerColor: lineBorder,
    canvasColor: surfaceWhite,
    shadowColor: navy,
    dialogTheme: DialogThemeData(
      backgroundColor: surfaceWhite,
      surfaceTintColor: transparent,
      barrierColor: dialogBackdrop,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: const TextStyle(
        fontFamily: fontFamily,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: navy,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surfaceWhite,
      surfaceTintColor: transparent,
      modalBarrierColor: dialogBackdrop,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: navy,
        foregroundColor: surfaceWhite,
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: slateText),
    inputDecorationTheme: const InputDecorationThemeData(
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: lineBorder),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: navy, width: 2),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: redDanger),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: redDanger, width: 2),
      ),
    ),
  );

  // Dark theme matching CheckMate tokens
  static ThemeData get dark => ThemeData(
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
    fontFamily: fontFamily,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: backgroundDark,
    appBarTheme: const AppBarTheme(
      toolbarHeight: 64,
      backgroundColor: surfaceDark,
      foregroundColor: textPrimaryDark,
      surfaceTintColor: transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: textPrimaryDark,
      ),
    ),
    colorScheme: const ColorScheme.dark(
      primary: brandIndigoDark,
      onPrimary: backgroundDark,
      primaryContainer: brandSoftDark,
      onPrimaryContainer: textPrimaryDark,
      secondary: brandIndigoDark,
      onSecondary: backgroundDark,
      secondaryContainer: hairlineDividerDark,
      onSecondaryContainer: textPrimaryDark,
      tertiary: successDark,
      onTertiary: backgroundDark,
      tertiaryContainer: successSoftDark,
      onTertiaryContainer: successDark,
      surface: surfaceDark,
      onSurface: textPrimaryDark,
      onSurfaceVariant: textSecondaryDark,
      surfaceDim: backgroundDark,
      surfaceBright: surfaceDark,
      surfaceContainerLowest: backgroundDark,
      surfaceContainerLow: mutedFieldFillDark,
      surfaceContainer: surfaceDark,
      surfaceContainerHigh: surfaceDark,
      surfaceContainerHighest: hairlineDividerDark,
      surfaceTint: transparent,
      outline: hairlineDividerDark,
      outlineVariant: hairlineDividerDark,
      error: dangerDark,
      onError: backgroundDark,
      errorContainer: dangerSoftDark,
      onErrorContainer: dangerDark,
      inverseSurface: surfaceWhite,
      onInverseSurface: navy,
      inversePrimary: navy,
      shadow: darkShadowBase,
      scrim: darkShadowBase,
    ),
    dividerColor: hairlineDividerDark,
    canvasColor: surfaceDark,
    shadowColor: darkShadowBase,
    dialogTheme: DialogThemeData(
      backgroundColor: surfaceDark,
      surfaceTintColor: transparent,
      barrierColor: dialogBackdrop,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: const TextStyle(
        fontFamily: fontFamily,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: textPrimaryDark,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surfaceDark,
      surfaceTintColor: transparent,
      modalBarrierColor: dialogBackdrop,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brandBorderDark,
        foregroundColor: surfaceWhite,
        disabledBackgroundColor: disabledFillDark,
        disabledForegroundColor: textSecondaryDark,
        side: const BorderSide(color: textSecondaryDark),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: brandBorderDark,
        foregroundColor: surfaceWhite,
        disabledBackgroundColor: disabledFillDark,
        disabledForegroundColor: textSecondaryDark,
        side: const BorderSide(color: textSecondaryDark),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: textPrimaryDark,
        disabledForegroundColor: textSecondaryDark,
        side: const BorderSide(color: textSecondaryDark),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: textPrimaryDark,
        disabledForegroundColor: textSecondaryDark,
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: brandIndigoDark,
    ),
    inputDecorationTheme: const InputDecorationThemeData(
      labelStyle: TextStyle(color: textSecondaryDark),
      floatingLabelStyle: TextStyle(color: textPrimaryDark),
      hintStyle: TextStyle(color: textSecondaryDark),
      helperStyle: TextStyle(color: textSecondaryDark),
      prefixIconColor: textSecondaryDark,
      suffixIconColor: textSecondaryDark,
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: textSecondaryDark),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: brandIndigoDark, width: 2),
      ),
      errorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: dangerDark),
      ),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: dangerDark, width: 2),
      ),
    ),
  );
}
