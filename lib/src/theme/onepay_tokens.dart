import 'package:flutter/material.dart';

/// Design tokens for the Onepay payment sheet.
///
/// Values map 1:1 to the CSS variables on the design canvas
/// ("Onepay Mobile IPG — Bottom sheet UI/UX"). Install on a [ThemeData] via
/// `ThemeData(extensions: [OnepayTokens.light])`, or pass to the sheet through
/// `OnepayConfig.tokens`.
@immutable
class OnepayTokens extends ThemeExtension<OnepayTokens> {
  const OnepayTokens({
    required this.green,
    required this.leaf,
    required this.pine,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.mist,
    required this.sheet,
    required this.line,
    required this.line2,
    required this.row,
    required this.amber,
    required this.amberBg,
    required this.amberBorder,
    required this.brick,
    required this.brickBg,
    required this.brickBorder,
    required this.mint,
    required this.mintBorder,
    required this.save,
    required this.chipText,
    required this.chipSub,
    required this.chipIconBg,
    required this.chipIconFg,
    required this.scrim,
    required this.shadow,
    required this.toggleOff,
    required this.brightness,
  });

  /// Primary actions.
  final Color green;

  /// Live states, progress.
  final Color leaf;

  /// Amount chip, receipt.
  final Color pine;
  final Color ink;
  final Color ink2;
  final Color ink3;

  /// Hosted-page ground.
  final Color mist;

  /// Sheet surface.
  final Color sheet;
  final Color line;
  final Color line2;
  final Color row;
  final Color amber;
  final Color amberBg;
  final Color amberBorder;
  final Color brick;
  final Color brickBg;
  final Color brickBorder;

  /// Icon wells.
  final Color mint;
  final Color mintBorder;

  /// Discount and saving text, readable on [mint].
  final Color save;
  final Color chipText;
  final Color chipSub;
  final Color chipIconBg;
  final Color chipIconFg;

  /// Pine at 46%.
  final Color scrim;
  final BoxShadow shadow;
  final Color toggleOff;
  final Brightness brightness;

  /// Hanken Grotesk, bundled with the SDK (`assets/fonts`), so the host app
  /// needs no font setup.
  static const String fontFamily = 'HankenGrotesk';
  static const String fontPackage = 'onepay_ipg';

  static const OnepayTokens light = OnepayTokens(
    green: Color(0xFF11894B),
    leaf: Color(0xFF0DAE56),
    pine: Color(0xFF0B2E1D),
    ink: Color(0xFF14211A),
    ink2: Color(0xFF56675D),
    ink3: Color(0xFF8A978F),
    mist: Color(0xFFF1F5F2),
    sheet: Color(0xFFFFFFFF),
    line: Color(0xFFD9E3DC),
    line2: Color(0xFFEAF0EC),
    row: Color(0xFFFFFFFF),
    amber: Color(0xFFA8640C),
    amberBg: Color(0xFFFBF1E3),
    amberBorder: Color(0xFFEBD3AE),
    brick: Color(0xFFC4382C),
    brickBg: Color(0xFFFBEAE8),
    brickBorder: Color(0xFFEBC3BE),
    mint: Color(0xFFE4F4EA),
    mintBorder: Color(0xFFBFE3CC),
    save: Color(0xFF0B6B39),
    chipText: Color(0xFFFFFFFF),
    chipSub: Color(0xFF9FD3B6),
    chipIconBg: Color(0xFF1F4A35),
    chipIconFg: Color(0xFFBDEBD0),
    scrim: Color(0x750B2E1D),
    shadow: BoxShadow(
      color: Color(0x2E0B2E1D),
      blurRadius: 40,
      offset: Offset(0, -12),
    ),
    toggleOff: Color(0xFFC9D4CD),
    brightness: Brightness.light,
  );

  static const OnepayTokens dark = OnepayTokens(
    green: Color(0xFF11894B),
    leaf: Color(0xFF0DAE56),
    pine: Color(0xFF0A1F15),
    ink: Color(0xFFEEF4F0),
    ink2: Color(0xFFAEBDB4),
    ink3: Color(0xFF7A8A80),
    mist: Color(0xFF0E1A13),
    sheet: Color(0xFF15241B),
    line: Color(0xFF2A3B31),
    line2: Color(0xFF1E2F25),
    row: Color(0xFF1B2C22),
    amber: Color(0xFFA8640C),
    amberBg: Color(0xFF2E2210),
    amberBorder: Color(0xFF5A4420),
    brick: Color(0xFFC4382C),
    brickBg: Color(0xFF331A17),
    brickBorder: Color(0xFFEBC3BE),
    mint: Color(0xFF163325),
    mintBorder: Color(0xFF28533D),
    save: Color(0xFF7FDCA6),
    chipText: Color(0xFFFFFFFF),
    chipSub: Color(0xFF8FCFA9),
    chipIconBg: Color(0xFF1F4A35),
    chipIconFg: Color(0xFFBDEBD0),
    scrim: Color(0x750B2E1D),
    shadow: BoxShadow(
      color: Color(0x80000000),
      blurRadius: 40,
      offset: Offset(0, -12),
    ),
    toggleOff: Color(0xFF2A3B31),
    brightness: Brightness.dark,
  );

  /// Resolves tokens from the ambient [Theme] extension, falling back to the
  /// light or dark defaults according to the theme brightness.
  static OnepayTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<OnepayTokens>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  // ---- Type scale (size / weight / tracking) -------------------------------

  TextStyle _style({
    required double size,
    required FontWeight weight,
    required Color color,
    double tracking = 0,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      package: fontPackage,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: size * tracking,
      height: height,
      fontFeatures: const [FontFeature.tabularFigures()],
      // The bundled font is variable: set the wght axis explicitly so every
      // weight renders identically on Android and iOS.
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
    );
  }

  /// Amount, 26 / 600 / -2%.
  TextStyle get amount => _style(
    size: 26,
    weight: FontWeight.w600,
    color: chipText,
    tracking: -0.02,
    height: 1,
  );

  /// Compact amount inside the chip, 17 / 600 / -1%.
  TextStyle get amountCompact => _style(
    size: 17,
    weight: FontWeight.w600,
    color: chipText,
    tracking: -0.01,
    height: 1.25,
  );

  /// Screen title, 20 / 600 / -1%.
  TextStyle get title =>
      _style(size: 20, weight: FontWeight.w600, color: ink, tracking: -0.01);

  /// Row title, 16 / 600.
  TextStyle get rowTitle =>
      _style(size: 16, weight: FontWeight.w600, color: ink);

  /// Button label, 17 / 600.
  TextStyle get button =>
      _style(size: 17, weight: FontWeight.w600, color: Colors.white);

  /// Body, 14 / 400 / ink2.
  TextStyle get body =>
      _style(size: 14, weight: FontWeight.w400, color: ink2, height: 1.45);

  /// Supporting line, 13 / 400 / ink2.
  TextStyle get support =>
      _style(size: 13, weight: FontWeight.w400, color: ink2);

  /// Caption, 12 / 400 / ink3.
  TextStyle get caption =>
      _style(size: 12, weight: FontWeight.w400, color: ink3, height: 1.4);

  /// Text input, 17 / 400.
  TextStyle get input => _style(size: 17, weight: FontWeight.w400, color: ink);

  /// Generic style builder for one-off sizes.
  TextStyle text(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    double tracking = 0,
    double? height,
  }) => _style(
    size: size,
    weight: weight,
    color: color ?? ink,
    tracking: tracking,
    height: height,
  );

  @override
  OnepayTokens copyWith({
    Color? green,
    Color? leaf,
    Color? pine,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? mist,
    Color? sheet,
    Color? line,
    Color? line2,
    Color? row,
    Color? amber,
    Color? amberBg,
    Color? amberBorder,
    Color? brick,
    Color? brickBg,
    Color? brickBorder,
    Color? mint,
    Color? mintBorder,
    Color? save,
    Color? chipText,
    Color? chipSub,
    Color? chipIconBg,
    Color? chipIconFg,
    Color? scrim,
    BoxShadow? shadow,
    Color? toggleOff,
    Brightness? brightness,
  }) {
    return OnepayTokens(
      green: green ?? this.green,
      leaf: leaf ?? this.leaf,
      pine: pine ?? this.pine,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      mist: mist ?? this.mist,
      sheet: sheet ?? this.sheet,
      line: line ?? this.line,
      line2: line2 ?? this.line2,
      row: row ?? this.row,
      amber: amber ?? this.amber,
      amberBg: amberBg ?? this.amberBg,
      amberBorder: amberBorder ?? this.amberBorder,
      brick: brick ?? this.brick,
      brickBg: brickBg ?? this.brickBg,
      brickBorder: brickBorder ?? this.brickBorder,
      mint: mint ?? this.mint,
      mintBorder: mintBorder ?? this.mintBorder,
      save: save ?? this.save,
      chipText: chipText ?? this.chipText,
      chipSub: chipSub ?? this.chipSub,
      chipIconBg: chipIconBg ?? this.chipIconBg,
      chipIconFg: chipIconFg ?? this.chipIconFg,
      scrim: scrim ?? this.scrim,
      shadow: shadow ?? this.shadow,
      toggleOff: toggleOff ?? this.toggleOff,
      brightness: brightness ?? this.brightness,
    );
  }

  @override
  OnepayTokens lerp(ThemeExtension<OnepayTokens>? other, double t) {
    if (other is! OnepayTokens) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return OnepayTokens(
      green: c(green, other.green),
      leaf: c(leaf, other.leaf),
      pine: c(pine, other.pine),
      ink: c(ink, other.ink),
      ink2: c(ink2, other.ink2),
      ink3: c(ink3, other.ink3),
      mist: c(mist, other.mist),
      sheet: c(sheet, other.sheet),
      line: c(line, other.line),
      line2: c(line2, other.line2),
      row: c(row, other.row),
      amber: c(amber, other.amber),
      amberBg: c(amberBg, other.amberBg),
      amberBorder: c(amberBorder, other.amberBorder),
      brick: c(brick, other.brick),
      brickBg: c(brickBg, other.brickBg),
      brickBorder: c(brickBorder, other.brickBorder),
      mint: c(mint, other.mint),
      mintBorder: c(mintBorder, other.mintBorder),
      save: c(save, other.save),
      chipText: c(chipText, other.chipText),
      chipSub: c(chipSub, other.chipSub),
      chipIconBg: c(chipIconBg, other.chipIconBg),
      chipIconFg: c(chipIconFg, other.chipIconFg),
      scrim: c(scrim, other.scrim),
      shadow: BoxShadow.lerp(shadow, other.shadow, t)!,
      toggleOff: c(toggleOff, other.toggleOff),
      brightness: t < 0.5 ? brightness : other.brightness,
    );
  }
}
