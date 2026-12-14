import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Text fallback fonts for the Linux desktop build (issue #5538).
///
/// Flutter's Material typography for Linux lists `Ubuntu`, `Adwaita Sans`,
/// `Cantarell`, `DejaVu Sans`, `Liberation Sans` and `Arial` as explicit
/// fallbacks behind `Roboto`. DejaVu Sans is on nearly every distribution and
/// carries monochrome outline glyphs for the Emoticons block (U+1F600 to
/// U+1F64F), so a smiley such as U+1F609 resolves to it and never reaches the
/// system's colour emoji font. Emoji outside that block (a ghost, U+1F47B)
/// are not in DejaVu Sans and already render in colour.
///
/// The list stops before DejaVu Sans. When one of these fonts is installed (the
/// GNOME and Ubuntu desktops), a character it lacks goes to fontconfig's own
/// fallback, which picks the colour emoji font for emoji. When none is, the
/// engine's built-in Linux default families take over and still reach DejaVu
/// Sans, so smileys look as they did before: the change fixes the common case
/// and makes no setup worse. No emoji font is
/// named here on purpose: colour emoji fonts also map the digits, `#`, `*` and
/// the space (for keycap sequences), and listing one would let it take those
/// characters on a system without Roboto.
const List<String> linuxTextFontFallback = <String>[
  'Ubuntu',
  'Adwaita Sans',
  'Cantarell',
];

/// Returns [theme] with [linuxTextFontFallback] on every text style when the
/// app runs as a Linux desktop build, and [theme] itself everywhere else.
///
/// [platform] and [isWeb] default to the running build and exist for tests.
/// The web build is excluded even on a Linux host, since there the browser
/// chooses the fonts.
ThemeData withLinuxEmojiFallback(
  ThemeData theme, {
  TargetPlatform? platform,
  bool isWeb = kIsWeb,
}) {
  if (isWeb || (platform ?? defaultTargetPlatform) != TargetPlatform.linux) {
    return theme;
  }
  TextTheme apply(TextTheme textTheme) =>
      textTheme.apply(fontFamilyFallback: linuxTextFontFallback);
  return theme.copyWith(
    textTheme: apply(theme.textTheme),
    primaryTextTheme: apply(theme.primaryTextTheme),
    typography: theme.typography.copyWith(
      black: apply(theme.typography.black),
      white: apply(theme.typography.white),
    ),
  );
}
