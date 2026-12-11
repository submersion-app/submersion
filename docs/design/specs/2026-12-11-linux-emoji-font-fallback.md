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
  without the first three, which changes how text looks there. Without them,
  fontconfig's fallback gives the desktop's configured sans-serif font, which
  is usually what was shown before.
- **Linux desktop only, web excluded.** Every other build, and the web build on
  a Linux host (the browser picks fonts there), gets the theme unchanged
  (`identical`), which the tests assert per platform.
- **Bundling an emoji font was rejected.** It would add around 10 MB to every
  build for a Linux-only problem.
- **Splash and pop-out error screens are not changed.** They show only fixed,
  localised text without emoji. The pop-out window's main app uses the
  registry and is covered.

## Limits

- With no colour emoji font installed, emoji look as before. The change makes
  nothing worse there.
- Text styles that set their own `fontFamilyFallback` outside the theme are not
  affected.
- Rendering can only be checked on a real Linux desktop; the unit tests check
  that the list is set on Linux and nowhere else.
