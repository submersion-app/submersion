# Colour emoji on the Linux desktop build

Issue: #5538

## Problem

On the Linux desktop build, smileys such as U+1F609 render as monochrome
outlines, while other emoji (a ghost, U+1F47B) render in colour. Android and
iOS are fine.

## Cause

With no font family of its own, the app falls back to Flutter's Material
typography. On Linux that is `Typography.blackHelsinki` / `whiteHelsinki`:
`Roboto` with the explicit fallback list `Ubuntu`, `Adwaita Sans`,
`Cantarell`, `DejaVu Sans`, `Liberation Sans`, `Arial`. DejaVu Sans is
installed on nearly every distribution and has monochrome glyphs for the
Emoticons block (U+1F600 to U+1F64F). Because it is named explicitly, it wins
for those characters before the engine ever asks fontconfig, which would pick
the colour emoji font. The ghost is not in DejaVu Sans, so it already goes to
fontconfig and renders in colour.

## Change

`withLinuxEmojiFallback` (in `lib/core/theme/linux_emoji_font_fallback.dart`)
replaces the fallback list of every text style with `Ubuntu`, `Adwaita Sans`,
`Cantarell`, in `textTheme`, `primaryTextTheme` and `typography`. The theme
registry applies it to every preset once, at initialisation, next to the snack
bar defaults. Every other build returns the theme unchanged.

## Decisions

- **Cut the list instead of adding an emoji font.** Naming `Noto Color Emoji`
  in the list was rejected: colour emoji fonts also map the digits, `#`, `*`
  and the space for keycap sequences, so on a system without Roboto they
  could take ordinary text. Cutting the list adds no font and leaves
  everything after it to fontconfig.
- **Cut after Cantarell, not just remove DejaVu Sans.** Liberation Sans and
  Arial would then stand in for DejaVu Sans as the text font on systems
  without the first three, which changes how text looks there.
- **No generic `sans-serif` entry.** When none of the listed families is
  installed, the engine falls back to its own Linux default families (Ubuntu,
  Cantarell, DejaVu Sans, Liberation Sans, Arial), which still reach DejaVu
  Sans. A `sans-serif` entry might route those systems (KDE, for one) to the
  desktop's default font and fix them too, but it would change their text font
  and depends on fontconfig alias matching that could not be checked without a
  Linux desktop. Rejected in favour of a change that makes no setup worse.
- **Linux desktop only, web excluded.** Every other build, and the web build on
  a Linux host (the browser picks fonts there), gets the theme unchanged
  (`identical`), which the tests assert per platform.
- **Bundling an emoji font was rejected.** It would add around 10 MB to every
  build for a Linux-only problem.
- **Only the pop-out connect-failed screen is left out.** It builds its own
  `MaterialApp` without the registry and shows a single fixed, localised
  message. The splash, lock and recovery screens and the pop-out window's main
  app all take their theme from the registry and are covered.

## Limits

- On a desktop with none of Ubuntu, Adwaita Sans or Cantarell installed (KDE,
  for one), smileys stay monochrome: the engine's default families still reach
  DejaVu Sans. Nothing gets worse there.
- With no colour emoji font installed, emoji look as before. The change makes
  nothing worse there.
- Text styles that set their own `fontFamilyFallback` outside the theme are not
  affected.
- The registry builds its presets once per process, so the platform is read
  at first access; tests that switch the platform get whatever the first
  access saw and should call `withLinuxEmojiFallback` directly.
- Rendering can only be checked on a real Linux desktop; the unit tests check
  that the list is set on Linux and nowhere else.
