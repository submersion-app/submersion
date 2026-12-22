# Certification agency logos

Date: 2026-12-04. Release: v1.8.8.

## Intent

Show each built-in certification agency's real logo instead of the
four-letter text badge. The main reason is that the e-card should look like
the printed card a diver shows at a dive shop; the second is that an agency
should be recognisable at a glance in lists.

## Goals

- All 15 built-in agencies (PADI, SSI, NAUI, SDI, TDI, GUE, RAID, BSAC, CMAS,
  IANTD, PSAI, FFESSM, ACUC, DAN, IART) show their logo, with no setup by the
  diver.
- The logo appears on: the e-card front, the exported e-card image, the
  certification list tile, the certification detail header (full and the
  master-detail embedded header), the certifications summary pane's recent
  list, the course card thumbnail, the agencies list in Settings, and a
  built-in agency's page banner.

## Non-goals

- Logos for custom agencies (a diver-supplied logo, as dive centers have, is
  a possible later change).
- Changing agency colours, the e-card layout beyond the header, or any data.

## Anti-goals

- A logo that is unreadable in either theme. Every logo sits on white, so it
  never depends on the theme.
- A blurry logo: every asset is large enough for the biggest place it is drawn
  (the 80 px detail header at 3x).

## Approaches considered

| Approach | Trade-off | Outcome |
| --- | --- | --- |
| A. Ship a curated logo set with the app | Works for every diver out of the box; uses the agencies' trademarks without a licence (App Store guideline 5.2.1 risk) | **Chosen.** The maintainer accepts the trademark risk. |
| B. Diver adds a logo per agency, like dive-center logos | No legal risk, but almost every e-card would stay text, missing both goals | Rejected |
| C. Our own lettering in each agency's colours | Safe, but not the real card | Rejected |

## Decisions

- **E-card front:** the full-colour logo on a small white rounded plate at the
  top left, in place of the white agency-name text. The status badge stays on
  the right. The exported e-card image draws the same plate.
- **Agency page banner (built-in):** the same white plate as the e-card, in
  place of the white dot beside the name (added after review, approved by
  the maintainer). Custom agencies keep the dot.
- **List tile, detail headers, summary pane, course thumbnail, agencies
  list:** the full-colour logo on a white tile, fitted inside (never cropped),
  in place of the four-letter badge or colour swatch. The white tile keeps a
  hairline outline so it holds its shape on a white surface.
- **Fallback:** custom agencies and "Other" keep today's four-letter badge
  (tile) and white name text (e-card).
- **Assets:** one PNG per agency in `assets/certification_agencies/`, named by
  the enum (`padi.png`, ...), trimmed to the mark, compressed with pngquant.
  The lookup is a getter on the built-in agency, so a missing file is caught by
  a test that asserts every built-in except `other` has an asset that exists.
- **Trademark notice:** `assets/licenses/certification_agency_logos.txt` says
  the logos are trademarks of their owners, used to identify the issuing
  agency, and lists each source. It is registered on the licence page the
  way `brand_typography.dart` registers the font licence.

## Sources (as reviewed)

| Agency | Source | Processing |
| --- | --- | --- |
| PADI | padi.com header SVG | white wordmark recoloured to PADI navy |
| SSI | divessi.com | as published |
| NAUI | naui.org | white wordmark recoloured; sunrise box untouched |
| SDI, TDI | SDI/TDI public brand library (tdisdi.canto.com), letter logos | as published |
| GUE | gue.com | as published |
| RAID | diveraid.com | white wordmark recoloured; globe untouched |
| BSAC | official BSAC logo pack (bsac.com, RGB PNG) | as published |
| CMAS | cmas.org SVG | white recoloured to CMAS navy |
| IANTD | iantd.com | white wordmark recoloured |
| PSAI | psai.com banner | triangle emblem cropped, dark backdrop kept |
| FFESSM | ffessm.fr SVG | as published |
| ACUC | acucinternational.com | as published |
| DAN | dan.org SVG | as published |
| IART | iart.de | as published |

## Left to the builder

- The exact plate and tile padding, sizes, and radii, taken from the UI
  convention APIs, not literals.
- How SVG sources are rasterised to PNG.
- How the e-card image exporter loads and draws the asset.
