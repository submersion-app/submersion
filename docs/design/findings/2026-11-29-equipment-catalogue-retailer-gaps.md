# Equipment catalogue gaps from a retailer's product list

Date: 2026-11-29
Status: candidate list for planning coverage batches; nothing here is catalogue data

## What this is

A list of products that scuba.com sells and the equipment catalogue
(`submersion-app/equipment-catalogue`, main at `f59be16`,
2652 records) does not appear to hold. It is a
discovery aid for choosing the makers and models of the next research
batches. Every value a record takes still comes from the maker's own
pages, cited, as the coverage design requires; a retailer is never a
source for a field.

## How it was made

- One download of scuba.com's public product sitemap
  (`/gcssitemaps/Products.xml`, listed in its robots.txt) and its brand
  sitemap. No product page was opened, and nothing from a product page
  (description, specs, photos) was read or kept.
- Each product URL slug was split into brand, name words and a gear
  type. Accessories, bundles of several types, sets, apparel and
  non-gear products were left out.
- A product counts as held when a catalogue record of the same maker
  and type family has a model name (or alias) whose words, without
  sizes, type words and filler, are all in the product's words, or the
  other way round.

| Step | Products |
|---|---|
| Product URLs in the sitemap | 7598 |
| Brand not recognised | 150 |
| Accessory or not gear | 3270 |
| No gear type in the name | 1408 |
| Bundle of several types | 254 |
| Already in the catalogue | 952 |
| Missing, maker in the catalogue | 786 (708 after merging identical names) |
| Missing, maker not in the catalogue | 778 (707 after merging identical names) |

## How far to trust it

A spot-check of 14 random rows of this list (makers in the
catalogue) found 11 real gaps. The rest were accessories the
filters missed (a light diffuser) or names the matcher read
differently from the catalogue's ("X1 BladeFin" as "x1 blade fin",
"3mm BARE Feet" as "3 mm feet"). Rows are not merged
across sizes, so one model can appear once per size. Retailer names
also differ from
makers' names: Bigblue lights are listed by lumens, not model code, so
a row may already be held under another name. Treat each row as a
lead to check on the maker's site, not as a confirmed gap.

## Other retailers

- **LeisurePro** serves the same robots.txt as scuba.com and looks like
  the same store, so it adds nothing.
- **Dive Gear Express** returned HTTP 403 for its sitemap and terms page.
- **Divers Supply** answers every automated request, robots.txt
  included, with a Cloudflare bot challenge. Getting past that would
  mean evading its bot protection, so it was not used.
- The terms of use of scuba.com and Dive Gear Express could not be
  fetched automatically and have not been read. Read them in a browser
  before using either site again.

## Makers not in the catalogue

Brands marked *not dive gear* sell surf, swim, paddle or boating products
here. 58 of 84 brands are left after them.

| Brand | Products | Types | Note |
|---|---|---|---|
| Akona | 63 | wetsuit 22, boots 10, gloves 10, mask 6, socks 4, hood 3, reel 3, fins 2, vest 2, smb 1 |  |
| Henderson | 59 | wetsuit 30, gloves 9, hood 9, boots 7, vest 3, socks 1 |  |
| Blue Reef | 45 | mask 8, compass 4, hood 4, instrument 4, snorkel 4, boots 3, smb 3, tank 3, wetsuit 3, fins 2, gloves 2, light 2, reel 2, housing 1 |  |
| Neosport by Henderson | 40 | wetsuit 13, boots 8, gloves 8, hood 5, socks 5, vest 1 |  |
| XCEL | 31 | wetsuit 19, boots 9, gloves 3 | not dive gear |
| Highland | 25 | harness 4, reel 4, firstStage 3, wing 3, backplate 2, boots 2, instrument 2, mask 2, secondStage 2, smb 1 |  |
| Spacefish Army | 24 | socks 19, rashGuard 5 |  |
| Hyperflex | 22 | wetsuit 10, gloves 7, boots 5 |  |
| Pinnacle | 22 | wetsuit 11, gloves 4, hood 4, drysuit 2, boots 1 |  |
| Salvimar | 22 | mask 8, socks 3, fins 2, gloves 2, snorkel 2, wetsuit 2, computer 1, light 1, reel 1 |  |
| Sealife | 21 | lens 8, housing 5, light 4, videoLight 4 |  |
| Bonassi | 20 | mask 7, fins 5, snorkel 3, wetsuit 2, bcd 1, regulator 1, secondStage 1 |  |
| Tektite | 19 | light 15, strobe 4 |  |
| Sharkskin | 18 | vest 7, gloves 4, socks 3, hood 2, wetsuit 2 |  |
| O'Neill | 17 | wetsuit 16, vest 1 | not dive gear |
| Phantom Aquatics | 15 | boots 5, fins 4, wetsuit 3, light 1, mask 1, snorkel 1 |  |
| Riffe | 14 | mask 4, wetsuit 3, fins 2, gloves 2, snorkel 2, reel 1 |  |
| Tovatec | 14 | light 12, videoLight 2 |  |
| NRS | 13 | reel 6, drysuit 5, boots 1, gloves 1 | not dive gear |
| Ocean Reef | 11 | mask 6, firstStage 2, lens 2, fins 1 |  |
| Connelly | 9 | vest 5, boots 2, gloves 1, socks 1 | not dive gear |
| IST | 9 | mask 4, snorkel 3, light 1, vest 1 |  |
| LavaCore | 9 | vest 3, wetsuit 3, gloves 1, hood 1, socks 1 |  |
| Mustang Survival | 9 | vest 5, drysuit 2, hood 1, light 1 | not dive gear |
| ProShot | 9 | mask 4, snorkel 4, housing 1 |  |
| Underwater Kinetics | 9 | light 9 |  |
| ACR | 7 | strobe 4, light 3 | not dive gear |
| Hyperlite | 6 | vest 4, socks 2 | not dive gear |
| Seasoft | 6 | boots 2, harness 1, tank 1, weightPocket 1, wetsuit 1 |  |
| Stormr | 6 | gloves 4, socks 2 |  |
| GoPro | 5 | housing 2, lens 2, wetsuit 1 |  |
| Omer | 5 | socks 4, fins 1 |  |
| Trudive | 5 | wetsuit 5 |  |
| TYR | 5 | fins 3, snorkel 2 | not dive gear |
| Faber | 4 | tank 4 |  |
| O'Brien | 4 | gloves 3, socks 1 | not dive gear |
| Princeton Tec | 4 | light 4 |  |
| Sea Vision | 4 | mask 4 |  |
| Zoggs | 4 | fins 2, mask 2 | not dive gear |
| 500 PSI | 3 | mask 2, drysuit 1 |  |
| Aqua | 3 | light 1, reel 1, snorkel 1 |  |
| Asiwo | 3 | dpv 3 |  |
| Dive Alert | 3 | smb 3 |  |
| Liquid Force | 3 | vest 2, socks 1 | not dive gear |
| OTS | 3 | mask 3 |  |
| Speedo | 3 | gloves 1, snorkel 1, tank 1 | not dive gear |
| Argos | 2 | socks 2 |  |
| Fantasea | 2 | housing 1, lens 1 |  |
| Finis | 2 | fins 1, snorkel 1 | not dive gear |
| FogX | 2 | mask 2 |  |
| Geneinno | 2 | dpv 2 |  |
| Leaderfins | 2 | fins 2 |  |
| Lefeet | 2 | dpv 2 |  |
| Lobster League | 2 | gloves 1, instrument 1 |  |
| OM System | 2 | housing 2 |  |
| Omega Aquatics | 2 | fins 2 |  |
| Onyx | 2 | vest 2 |  |
| Slipins | 2 | wetsuit 2 | not dive gear |
| Spierre | 2 | fins 2 |  |
| Sublue | 2 | dpv 2 |  |
| Advanced Elements | 1 | instrument 1 | not dive gear |
| Airtime Watertime | 1 | wetsuit 1 | not dive gear |
| Aqua Marina | 1 | fins 1 | not dive gear |
| Aquaglide | 1 | instrument 1 | not dive gear |
| Atmos | 1 | computer 1 |  |
| Body Glove | 1 | mask 1 | not dive gear |
| CHASING | 1 | instrument 1 |  |
| Dive Patches International | 1 | fins 1 | not dive gear |
| Firstwatch | 1 | vest 1 |  |
| Flip | 1 | lens 1 |  |
| Gear Aid | 1 | boots 1 | not dive gear |
| H 2Odyssey | 1 | mask 1 |  |
| HO Sports | 1 | gloves 1 | not dive gear |
| Innovative Scuba | 1 | reel 1 |  |
| Kemp USA | 1 | mask 1 | not dive gear |
| Max Air | 1 | tank 1 |  |
| Padi | 1 | drysuit 1 | not dive gear |
| Rapido | 1 | snorkel 1 |  |
| Snorkel Pro | 1 | vest 1 |  |
| Spare Air | 1 | instrument 1 |  |
| Stream2Sea | 1 | mask 1 | not dive gear |
| SunnyLife | 1 | light 1 | not dive gear |
| Tigershark | 1 | lens 1 |  |
| ZUP | 1 | harness 1 |  |

## Makers in the catalogue: products not found

Ordered by how many products are missing. The name is the retailer's,
read from the URL, so it is a search term for the maker's site and
not a model name to copy.

| Maker | Missing | Catalogue records |
|---|---|---|
| Seac | 148 | 5 |
| Cressi | 78 | 216 |
| XS Scuba | 68 | 42 |
| Scubapro | 62 | 160 |
| Mares | 49 | 274 |
| Tusa | 46 | 47 |
| Sherwood | 43 | 13 |
| Genesis | 33 | 3 |
| Bigblue | 29 | 112 |
| Zeagle | 18 | 21 |
| Aqua Lung | 14 | 94 |
| Dive Rite | 14 | 52 |
| Beuchat | 13 | 3 |
| Atomic Aquatics | 9 | 32 |
| Fourth Element | 9 | 61 |
| Oceanic | 9 | 71 |
| Hollis | 8 | 41 |
| BARE | 7 | 97 |
| DUI | 7 | 38 |
| Kraken Sports | 7 | 49 |
| Waterproof | 7 | 52 |
| Divevolk | 5 | 10 |
| OMS | 5 | 25 |
| OrcaTorch | 5 | 45 |
| Apeks | 4 | 84 |
| Catalina Cylinders | 4 | 18 |
| Poseidon | 3 | 35 |
| XDEEP | 2 | 44 |
| Garmin | 1 | 10 |
| Shearwater | 1 | 17 |

### Seac

| Type | Retailer's name | Product page |
|---|---|---|
| backplate | aluminum backplate modular max bcd | [link](https://www.scuba.com/seac-aluminum-backplate-modular-max-bcd/p/secabpb) |
| bcd | ego bcd | [link](https://www.scuba.com/seac-ego-bcd/p/secbve) |
| bcd | modular bcd | [link](https://www.scuba.com/seac-modular-bcd/p/secbvbk) |
| bcd | smart bcd travel | [link](https://www.scuba.com/seac-smart-bcd-travel/p/secstbc) |
| bcd | type bcd weight integrated | [link](https://www.scuba.com/seac-type-bcd-weight-integrated/p/secbvt) |
| boots | 2 5 mm tropic low boots | [link](https://www.scuba.com/seac-2-5-mm-tropic-low-boots/p/sectsb) |
| boots | 3 mm basic hd boots | [link](https://www.scuba.com/seac-3-mm-basic-hd-boots/p/secbh3b) |
| boots | 5 mm basic hd boots | [link](https://www.scuba.com/seac-5-mm-basic-hd-boots-open-box/p/secbhbob) |
| boots | 5 mm regular boots | [link](https://www.scuba.com/seac-5-mm-regular-boots/p/secbrz5) |
| boots | 6 mm pro hd boots | [link](https://www.scuba.com/seac-6-mm-pro-hd-boots/p/secprb) |
| boots | rock boots 3 mm scuba | [link](https://www.scuba.com/seac-rock-boots-3-mm-scuba/p/sec3rhb) |
| compass | wrist compass scuba | [link](https://www.scuba.com/seac-wrist-compass-scuba/p/secnwc) |
| computer | apnea freediving computer | [link](https://www.scuba.com/seac-apnea-freediving-computer/p/secach) |
| computer | freediving computer | [link](https://www.scuba.com/seac-freediving-computer/p/secpd) |
| computer | partner dive computer | [link](https://www.scuba.com/seac-partner-dive-computer/p/seccomppr) |
| drysuit | unifleece insulating undergarment dry suit | [link](https://www.scuba.com/seac-unifleece-insulating-undergarment-dry-suit/p/secuud) |
| drysuit | warm dry suit | [link](https://www.scuba.com/seac-warm-dry-suit-mens/p/secwds) |
| fins | ala snorkeling fins full foot | [link](https://www.scuba.com/seac-ala-snorkeling-fins-full-foot/p/secaskf) |
| fins | bm30 freediving fins | [link](https://www.scuba.com/seac-bm30-freediving-fins/p/sec30f) |
| fins | bm30 single blade freediving fins | [link](https://www.scuba.com/seac-bm30-single-blade-freediving-fins/p/secbsb) |
| fins | f 100 pro full foot fins | [link](https://www.scuba.com/seac-f-100-pro-full-foot-fins/p/secfpf) |
| fins | fuga full foot fins | [link](https://www.scuba.com/seac-fuga-full-foot-fins/p/secfff) |
| fins | ita short fins | [link](https://www.scuba.com/seac-ita-short-fins/p/secfin) |
| fins | l 30 freediving fins | [link](https://www.scuba.com/seac-l-30-freediving-fins/p/secl3ff) |
| fins | m 30 freediving fins | [link](https://www.scuba.com/seac-m-30-freediving-fins/p/secm3ff) |
| fins | motus freediving fins | [link](https://www.scuba.com/seac-motus-freediving-fins/p/secfmn) |
| fins | motus freediving fins 39 40 | [link](https://www.scuba.com/seac-motus-freediving-fins-39-40-open-box/p/secfmncg39ob) |
| fins | motus single fin blade | [link](https://www.scuba.com/seac-motus-single-fin-blade/p/secmsb) |
| fins | pinne boost fins | [link](https://www.scuba.com/seac-pinne-boost-fins/p/secfbf) |
| fins | pinne style open heel fins | [link](https://www.scuba.com/seac-pinne-style-open-heel-fins/p/secohfs) |
| fins | propulsion fins open heel | [link](https://www.scuba.com/seac-propulsion-fins-open-heel/p/secofp) |
| fins | shout freediving fins | [link](https://www.scuba.com/seac-shout-freediving-fins/p/secfs7) |
| fins | shuttle power fins | [link](https://www.scuba.com/seac-shuttle-power-fins/p/secspf) |
| fins | shuttle sport swimming fins | [link](https://www.scuba.com/seac-shuttle-sport-swimming-fins/p/secshsf) |
| fins | speed s swimming fins | [link](https://www.scuba.com/seac-speed-s-swimming-fins/p/secsssf) |
| fins | speed snorkeling fins | [link](https://www.scuba.com/seac-speed-snorkeling-fins/p/secssf) |
| fins | sprint snorkeling fins | [link](https://www.scuba.com/seac-sprint-snorkeling-fins/p/secspsf) |
| fins | talent freediving fins | [link](https://www.scuba.com/seac-talent-freediving-fins/p/secft) |
| fins | vela oh snorkeling fins | [link](https://www.scuba.com/seac-vela-oh-snorkeling-fins/p/secvosf) |
| fins | w 22 freediving fins | [link](https://www.scuba.com/seac-w-22-freediving-fins/p/secw22f) |
| gloves | 1 5 mm amara comfort gloves | [link](https://www.scuba.com/seac-1-5-mm-amara-comfort-gloves/p/sec15ag) |
| gloves | 2 mm prime gloves | [link](https://www.scuba.com/seac-2-mm-prime-gloves/p/sec2pg) |
| gloves | 2 mm ultraflex gloves | [link](https://www.scuba.com/seac-2-mm-ultraflex-gloves/p/sec2ufg) |
| gloves | 3 5 mm anatomic gloves | [link](https://www.scuba.com/seac-3-5-mm-anatomic-gloves/p/secg3) |
| gloves | 3 5 mm ultraflex gloves | [link](https://www.scuba.com/seac-3-5-mm-ultraflex-gloves/p/sec3ufg) |
| gloves | 3 mm comfort gloves | [link](https://www.scuba.com/seac-3-mm-comfort-gloves/p/sec3cg) |
| gloves | 5 mm ultraflex gloves | [link](https://www.scuba.com/seac-5-mm-ultraflex-gloves/p/sec5ufg) |
| hood | 3 mm standard non bibbed hood | [link](https://www.scuba.com/seac-3-mm-standard-non-bibbed-hood/p/sec3snb) |
| hood | 5 mm standard non bibbed hood | [link](https://www.scuba.com/seac-5-mm-standard-non-bibbed-hood/p/sec5snb) |
| hood | 5 mm tekno bibbed hood | [link](https://www.scuba.com/seac-5-mm-tekno-bibbed-hood/p/sec5tbh) |
| instrument | compact console 3 triple gauges | [link](https://www.scuba.com/seac-compact-console-3-triple-gauges/p/seccc3) |
| instrument | console 2 pressure depth gauge | [link](https://www.scuba.com/seac-console-2-pressure-depth-gauge/p/seccc2) |
| instrument | pressure gauge | [link](https://www.scuba.com/seac-pressure-gauge/p/secpg) |
| lens | extreme prescription lens | [link](https://www.scuba.com/seac-extreme-prescription-lens/p/seclex16) |
| light | 1000 lumens i25 dive light | [link](https://www.scuba.com/seac-1000-lumens-i25-dive-light/p/seci25ldlgry) |
| light | 1500 lumens i35 dive light | [link](https://www.scuba.com/seac-1500-lumens-i35-dive-light/p/seci35ldlgry) |
| light | i50 2000 lumens dive light | [link](https://www.scuba.com/seac-i50-2000-lumens-dive-light/p/seci50dl) |
| light | r3 400 lumens dive light | [link](https://www.scuba.com/seac-r3-400-lumens-dive-light/p/secr3) |
| light | r3 fx 400 lumens dive light | [link](https://www.scuba.com/seac-r3-fx-400-lumens-dive-light/p/secr3fb) |
| mask | ajna frameless scuba diving mask | [link](https://www.scuba.com/seac-ajna-frameless-scuba-diving-mask/p/secadm) |
| mask | anima anti fog dive mask | [link](https://www.scuba.com/seac-anima-anti-fog-dive-mask/p/secandm) |
| mask | appeal dive mask | [link](https://www.scuba.com/seac-appeal-dive-mask/p/secmam) |
| mask | baia snorkeling mask | [link](https://www.scuba.com/seac-baia-snorkeling-mask-kids/p/secasmki) |
| mask | baia snorkeling mask frameless | [link](https://www.scuba.com/seac-baia-snorkeling-mask-frameless-adults/p/secasm) |
| mask | bella snorkeling mask | [link](https://www.scuba.com/seac-bella-snorkeling-mask/p/secbsm) |
| mask | benny swim mask | [link](https://www.scuba.com/seac-benny-junior-swim-mask/p/secsmjrben) |
| mask | boss snorkeling mask | [link](https://www.scuba.com/seac-boss-snorkeling-mask/p/secmbo) |
| mask | camera support gopro mask attachment | [link](https://www.scuba.com/seac-camera-support-gopro-mask-attachment/p/secsfc) |
| mask | chiara dive mask | [link](https://www.scuba.com/seac-chiara-dive-mask/p/secmchi) |
| mask | clear antifog mask | [link](https://www.scuba.com/seac-clear-antifog-mask/p/secclam) |
| mask | eagle spearfishing freediving mask | [link](https://www.scuba.com/seac-eagle-spearfishing-freediving-mask/p/sececlm) |
| mask | elba snorkeling masks | [link](https://www.scuba.com/seac-elba-snorkeling-masks/p/secesm) |
| mask | extreme 50 spearfishing freediving mask | [link](https://www.scuba.com/seac-extreme-50-spearfishing-freediving-mask/p/secmex50) |
| mask | giglio snorkeling masks 2 windows | [link](https://www.scuba.com/seac-giglio-snorkeling-masks-adults-2-windows/p/secgsm) |
| mask | icona diving mask frameless | [link](https://www.scuba.com/seac-icona-diving-mask-frameless/p/secmim) |
| mask | iena dive mask | [link](https://www.scuba.com/seac-iena-dive-mask/p/secmie) |
| mask | one spearfishing freediving mask | [link](https://www.scuba.com/seac-one-spearfishing-freediving-mask/p/secofm) |
| mask | pura anti fog dive mask | [link](https://www.scuba.com/seac-pura-anti-fog-dive-mask/p/secpmas) |
| mask | raptor spearfishing freediving mask | [link](https://www.scuba.com/seac-raptor-spearfishing-freediving-mask/p/secram) |
| mask | rondo frameless mask | [link](https://www.scuba.com/seac-rondo-frameless-mask/p/secrm) |
| mask | sunrise dive mask | [link](https://www.scuba.com/seac-sunrise-dive-mask/p/secmsu) |
| mask | symbol dive mask | [link](https://www.scuba.com/seac-symbol-dive-mask/p/secsdm) |
| mask | vision swim mask | [link](https://www.scuba.com/seac-vision-junior-swim-mask/p/secsgvjrpnk) |
| mask | vita spearfishing freediving mask | [link](https://www.scuba.com/seac-vita-spearfishing-freediving-mask/p/secvsfmwh) |
| mask | wild anti fog spearfishing freediving mask | [link](https://www.scuba.com/seac-wild-anti-fog-spearfishing-freediving-mask/p/secwfdm) |
| mask | x frame frameless diving mask | [link](https://www.scuba.com/seac-x-frame-frameless-diving-mask/p/secxfm) |
| rashGuard | moon rashguard 2 piece spearfishing suit | [link](https://www.scuba.com/seac-blue-moon-men-rashguard-2-piece-spearfishing-suit/p/secbmrm) |
| regulator | it300 230 int regulator | [link](https://www.scuba.com/seac-it300-230-int-regulator/p/secit300i) |
| regulator | it300 300 din regulator | [link](https://www.scuba.com/seac-it300-300-din-regulator/p/secit300d) |
| regulator | it500 230 int regulator | [link](https://www.scuba.com/seac-it500-230-int-regulator/p/seci230) |
| regulator | it500 300 din regulator | [link](https://www.scuba.com/seac-it500-300-din-regulator/p/seci300) |
| regulator | it500 ice 230 int regulator | [link](https://www.scuba.com/seac-it500-ice-230-int-regulator/p/secit230) |
| regulator | it500 ice 300 din regulator | [link](https://www.scuba.com/seac-it500-ice-300-din-regulator/p/secit300) |
| regulator | px100 230 din regulator | [link](https://www.scuba.com/seac-px100-230-din-regulator/p/secp230d) |
| regulator | px100 230 yoke regulator | [link](https://www.scuba.com/seac-px100-230-yoke-regulator/p/secp230i) |
| secondStage | it300 230 int regulator octopus | [link](https://www.scuba.com/seac-it300-230-int-regulator-octopus/p/secsi230i) |
| secondStage | it300 octopus | [link](https://www.scuba.com/seac-it300-octopus/p/secoit300) |
| secondStage | it500 230 int regulator octopus | [link](https://www.scuba.com/seac-it500-230-int-regulator-octopus/p/secsit230) |
| secondStage | it500 ice 230 int regulator octopus | [link](https://www.scuba.com/seac-it500-ice-230-int-regulator-octopus/p/secsi230) |
| secondStage | it500 octopus | [link](https://www.scuba.com/seac-it500-octopus/p/secit500o) |
| secondStage | px100 230 yoke regulator octopus | [link](https://www.scuba.com/seac-px100-230-yoke-regulator-octopus/p/secsp230i) |
| secondStage | px100 octopus adjustable 2nd stage | [link](https://www.scuba.com/seac-px100-octopus-adjustable-2nd-stage/p/secpor) |
| snorkel | fast tech dry snorkel | [link](https://www.scuba.com/seac-fast-tech-dry-snorkel/p/secftd) |
| snorkel | flash snorkel | [link](https://www.scuba.com/seac-flash-snorkel/p/secsnflsh) |
| snorkel | jet freediving snorkel | [link](https://www.scuba.com/seac-jet-freediving-snorkel/p/secjs) |
| snorkel | liquid freediving snorkel | [link](https://www.scuba.com/seac-liquid-freediving-snorkel/p/secls) |
| snorkel | reverse dry snorkel | [link](https://www.scuba.com/seac-reverse-dry-snorkel/p/secsrd) |
| snorkel | reverse snorkel anti splash | [link](https://www.scuba.com/seac-reverse-snorkel-anti-splash/p/secsrs) |
| snorkel | tribe dry snorkel | [link](https://www.scuba.com/seac-tribe-dry-snorkel-kids/p/secsntrbd) |
| snorkel | tribe snorkel | [link](https://www.scuba.com/seac-tribe-snorkel-kids/p/secsntrb) |
| socks | 2 mm prime socks | [link](https://www.scuba.com/seac-2-mm-prime-socks/p/sec2mps) |
| socks | 3 5 mm aantomic socks | [link](https://www.scuba.com/seac-3-5-mm-aantomic-socks/p/secba35) |
| socks | 5 mm aantomic socks | [link](https://www.scuba.com/seac-5-mm-aantomic-socks/p/secba5) |
| socks | 5 mm standard hd socks | [link](https://www.scuba.com/seac-5-mm-standard-hd-socks/p/sec5ahs) |
| vest | 2 5 mm hooded vest | [link](https://www.scuba.com/seac-2-5-mm-women-hooded-vest/p/sec2hvw) |
| vest | 2 5 mm vest | [link](https://www.scuba.com/seac-2-5-mm-men-vest/p/sec25vm) |
| vest | snorkeling vest | [link](https://www.scuba.com/seac-snorkeling-vest-adult/p/secskv) |
| weightPocket | type weight pocket | [link](https://www.scuba.com/seac-type-weight-pocket/p/sect4wp) |
| weightPocket | weight pocket eyelets | [link](https://www.scuba.com/seac-weight-pocket-eyelets/p/secwopm) |
| wetsuit | 1 5 mm dolphin front zip shorty | [link](https://www.scuba.com/seac-1-5-mm-dolphin-girls-front-zip-shorty/p/sec15dsg) |
| wetsuit | 1 5 mm sea full wetsuit | [link](https://www.scuba.com/seac-1-5-mm-sea-full-wetsuit-mens/p/sec15bswm) |
| wetsuit | 2 5 mm ciao shorty wetsuit | [link](https://www.scuba.com/seac-2-5-mm-ciao-men-shorty-wetsuit/p/sec25csm) |
| wetsuit | 2 5 mm sense shorty wetsuit | [link](https://www.scuba.com/seac-2-5-mm-sense-women-shorty-wetsuit/p/secwss3) |
| wetsuit | 2 5 mm trendy shorty wetsuit | [link](https://www.scuba.com/seac-2-5-mm-trendy-women-shorty-wetsuit/p/sec25tsw) |
| wetsuit | 2 5 mm vest wetsuit | [link](https://www.scuba.com/seac-2-5-mm-women-vest-wetsuit/p/sec25vw) |
| wetsuit | 2 mm carezza full wetsuit | [link](https://www.scuba.com/seac-2-mm-carezza-women-full-wetsuit/p/secc25ww) |
| wetsuit | 2 mm relax full wetsuit | [link](https://www.scuba.com/seac-2-mm-relax-women-full-wetsuit/p/secsrw) |
| wetsuit | 3 5 mm liberty front zip shorty wetsuit | [link](https://www.scuba.com/seac-3-5-mm-liberty-women-front-zip-shorty-wetsuit/p/secl3wfsw) |
| wetsuit | 3 mm feel full wetsuit | [link](https://www.scuba.com/seac-3-mm-feel-men-full-wetsuit/p/secf3wm) |
| wetsuit | 3 mm feel s back zip full wetsuit | [link](https://www.scuba.com/seac-3-mm-feel-s-men-back-zip-full-wetsuit/p/secf3mfw) |
| wetsuit | 3 mm invidia full wetsuit | [link](https://www.scuba.com/seac-3-mm-invidia-full-wetsuit-women/p/sec3iww) |
| wetsuit | 3 mm komoda flex full wetsuit | [link](https://www.scuba.com/seac-3-mm-komoda-flex-men-full-wetsuit/p/seckf3m) |
| wetsuit | 3 mm liberty front zip full wetsuit | [link](https://www.scuba.com/seac-3-mm-liberty-women-front-zip-full-wetsuit/p/secl3wffw) |
| wetsuit | 3 mm sense full wetsuit | [link](https://www.scuba.com/seac-3-mm-sense-women-full-wetsuit/p/secws3) |
| wetsuit | 5 mm first full wetsuit | [link](https://www.scuba.com/seac-5-mm-first-kids-full-wetsuit/p/secf5wk) |
| wetsuit | 5 mm komoda flex full wetsuit | [link](https://www.scuba.com/seac-5-mm-komoda-flex-women-full-wetsuit/p/seckf5w) |
| wetsuit | 5 mm komoda full wetsuit | [link](https://www.scuba.com/seac-5-mm-komoda-men-full-wetsuit/p/seckf5m) |
| wetsuit | 5 mm royal 2 piece spearfishing wetsuit | [link](https://www.scuba.com/seac-5-mm-royal-men-2-piece-spearfishing-wetsuit/p/secr5wm) |
| wetsuit | 5 mm space full wetsuit | [link](https://www.scuba.com/seac-5-mm-space-men-full-wetsuit/p/secs5m) |
| wetsuit | 7 mm royal 2 piece spearfishing wetsuit | [link](https://www.scuba.com/seac-7-mm-royal-men-2-piece-spearfishing-wetsuit/p/secr7wm) |
| wetsuit | 7 mm space full wetsuit | [link](https://www.scuba.com/seac-7-mm-space-women-full-wetsuit/p/secs7w) |
| wetsuit | feel 3 mm wetsuit | [link](https://www.scuba.com/seac-feel-3-mm-wetsuit-women-open-box/p/secf3wwob) |
| wetsuit | komoda flex 3 mm wetsuit | [link](https://www.scuba.com/seac-komoda-flex-3-mm-men-wetsuit/p/seckf3m2xlob) |
| wetsuit | makaira 2 mm wetsuit | [link](https://www.scuba.com/seac-makaira-2-mm-men-wetsuit/p/secm2jm) |
| wetsuit | pirana 2 piece wetsuit | [link](https://www.scuba.com/seac-pirana-unisex-2-piece-wetsuit/p/secpfw) |
| wetsuit | sense 3 mm wetsuit | [link](https://www.scuba.com/seac-sense-3-mm-wetsuit-mens/p/secs3wm) |
| wetsuit | snake 3 mm 2 piece wetsuit | [link](https://www.scuba.com/seac-snake-3-mm-2-piece-wetsuit-women/p/secsn3w) |
| wetsuit | snake 5 mm 2 piece wetsuit | [link](https://www.scuba.com/seac-snake-5-mm-2-piece-wetsuit-men/p/secsn5m) |

### Cressi

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | aquapro bcd weight integrated | [link](https://www.scuba.com/cressi-aquapro-bcd-weight-integrated/p/csbapp) |
| bcd | aquawing bcd | [link](https://www.scuba.com/cressi-aquawing-bcd/p/csbawxx) |
| boots | 6 mm baleari phs boots | [link](https://www.scuba.com/cressi-6-mm-baleari-phs-boots/p/csbbp6b) |
| computer | da vinci wrist dive computer | [link](https://www.scuba.com/cressi-da-vinci-wrist-dive-computer/p/csbdvwc) |
| fins | carbon fiber fin spacer | [link](https://www.scuba.com/cressi-carbon-fiber-fin-spacer/p/csbcffsr) |
| fins | gara modular boost freediving fins | [link](https://www.scuba.com/cressi-gara-modular-boost-freediving-fins/p/csbgmbf) |
| fins | gara modular impulse freediving fins | [link](https://www.scuba.com/cressi-gara-modular-impulse-freediving-fins/p/csbfgmi) |
| fins | gara modular sprint freediving fins | [link](https://www.scuba.com/cressi-gara-modular-sprint-freediving-fins/p/csbgmsf) |
| fins | gara modular turbo boost freediving fins | [link](https://www.scuba.com/cressi-gara-modular-turbo-boost-freediving-fins/p/csbgmtbf) |
| fins | gara modular turbo flex spearfishing freediving fins | [link](https://www.scuba.com/cressi-gara-modular-turbo-flex-spearfishing-freediving-fins/p/csbmtfff) |
| fins | gara turbo impulse freediving fins | [link](https://www.scuba.com/cressi-gara-turbo-impulse-freediving-fins/p/csbgmit) |
| fins | insole gara fins | [link](https://www.scuba.com/cressi-insole-gara-fins/p/csbigf) |
| fins | piovra dry fins backpack | [link](https://www.scuba.com/cressi-piovra-dry-fins-backpack/p/csbpdfbag) |
| fins | thor ebs fins | [link](https://www.scuba.com/cressi-thor-ebs-fins/p/csbfte) |
| gloves | 2 mm hunter gloves | [link](https://www.scuba.com/cressi-2-mm-hunter-gloves/p/csbbh2m) |
| gloves | conch dryfiber gloves | [link](https://www.scuba.com/cressi-conch-dryfiber-gloves/p/csbcdg) |
| gloves | hex grip gloves | [link](https://www.scuba.com/cressi-hex-grip-gloves/p/csbhgg) |
| hood | 2 mm solo bibbed hood | [link](https://www.scuba.com/cressi-2-mm-solo-bibbed-hood/p/csbhs) |
| hood | 3 mm solo hood | [link](https://www.scuba.com/cressi-3-mm-solo-hood/p/csb3sh) |
| hood | 5 mm solo hood | [link](https://www.scuba.com/cressi-5-mm-solo-hood/p/csb5sh) |
| hood | 7 5 mm solo flex hood | [link](https://www.scuba.com/cressi-7-5-mm-solo-flex-hood/p/csb75sfh) |
| hood | handex bibbed hood | [link](https://www.scuba.com/cressi-handex-bibbed-hood/p/csbhsh) |
| instrument | da vinci 2 gauge console | [link](https://www.scuba.com/cressi-da-vinci-2-gauge-console/p/csbdv2g) |
| instrument | donatello 2 gauge console | [link](https://www.scuba.com/cressi-donatello-2-gauge-console/p/csbd2g) |
| instrument | miniconsole 2 mini pressure gauges | [link](https://www.scuba.com/cressi-miniconsole-2-mini-pressure-gauges/p/csb2gcg) |
| lens | bifocal optical lens big eyes evo quantum | [link](https://www.scuba.com/cressi-bifocal-optical-lens-big-eyes-evo-quantum/p/csbop) |
| mask | big eyes evolution crystal mask | [link](https://www.scuba.com/cressi-big-eyes-evolution-crystal-mask/p/csbmbec) |
| mask | big eyes evolution hd mirrored mask | [link](https://www.scuba.com/cressi-big-eyes-evolution-hd-mirrored-mask/p/csbmbeebhd) |
| mask | big eyes evolution mask | [link](https://www.scuba.com/cressi-big-eyes-evolution-mask/p/csbmbee) |
| mask | big eyes mask | [link](https://www.scuba.com/cressi-big-eyes-mask/p/csbmbe) |
| mask | calibro spearfishing freediving mask | [link](https://www.scuba.com/cressi-calibro-spearfishing-freediving-mask/p/csbmc) |
| mask | duke dry full face mask | [link](https://www.scuba.com/cressi-duke-dry-full-face-mask/p/csbddffm) |
| mask | f dual frameless mask | [link](https://www.scuba.com/cressi-f-dual-frameless-mask/p/csbfdm) |
| mask | liberty 1 window scuba mask | [link](https://www.scuba.com/cressi-liberty-1-window-scuba-mask/p/csblbm) |
| mask | liberty duo mask | [link](https://www.scuba.com/cressi-liberty-duo-mask/p/csbmdlbk) |
| mask | liberty quattro panaromic mask | [link](https://www.scuba.com/cressi-liberty-quattro-panaromic-mask/p/csblqm) |
| mask | liberty triside mask | [link](https://www.scuba.com/cressi-liberty-triside-mask/p/csbmltbk) |
| mask | lince mask low profile | [link](https://www.scuba.com/cressi-lince-mask-low-profile/p/csbmldbk) |
| mask | metis hunter edition spearfishing freediving mask | [link](https://www.scuba.com/cressi-metis-hunter-edition-spearfishing-freediving-mask/p/csbmmh) |
| mask | metis spearfishing freediving mask | [link](https://www.scuba.com/cressi-metis-spearfishing-freediving-mask/p/csbmet) |
| mask | naxos mask | [link](https://www.scuba.com/cressi-naxos-mask/p/csbnxm) |
| mask | prisma scuba mask | [link](https://www.scuba.com/cressi-prisma-scuba-mask/p/csbpm) |
| mask | quantum scuba masks | [link](https://www.scuba.com/cressi-quantum-scuba-masks/p/csbqsm) |
| mask | rombo spearfishing freediving mask | [link](https://www.scuba.com/cressi-rombo-spearfishing-freediving-mask/p/csbrlvm) |
| mask | tropical mask 2 windows | [link](https://www.scuba.com/cressi-tropical-mask-2-windows/p/csbmt) |
| mask | z2s frameless mask | [link](https://www.scuba.com/cressi-z2s-frameless-mask/p/csbzs2m) |
| mask | zeus scuba mask | [link](https://www.scuba.com/cressi-zeus-scuba-mask/p/csb2lzmp) |
| rashGuard | cobia rash guard | [link](https://www.scuba.com/cressi-cobia-rash-guard-mens/p/csbcrg) |
| rashGuard | hunter rash guard pants | [link](https://www.scuba.com/cressi-hunter-rash-guard-pants-mens/p/csbhp) |
| reel | fishing reel | [link](https://www.scuba.com/cressi-fishing-reel/p/csbrf) |
| snorkel | free diving corsica snorkel | [link](https://www.scuba.com/cressi-free-diving-corsica-snorkel/p/csbscr) |
| snorkel | free diving gringo snorkel | [link](https://www.scuba.com/cressi-free-diving-gringo-snorkel/p/csbsgg) |
| snorkel | mini dry snorkel | [link](https://www.scuba.com/cressi-mini-dry-junior-snorkel/p/csbsmdm) |
| snorkel | supernova dry snorkel | [link](https://www.scuba.com/cressi-supernova-dry-snorkel/p/csbsdd) |
| snorkel | tao dry snorkel | [link](https://www.scuba.com/cressi-tao-dry-snorkel/p/csbtds) |
| socks | 1 5 mm ultra stretch socks | [link](https://www.scuba.com/cressi-1-5-mm-ultra-stretch-socks/p/csbsus) |
| socks | 2 5 mm anti slip socks | [link](https://www.scuba.com/cressi-2-5-mm-anti-slip-socks/p/csbbns) |
| socks | 2 mm canarie lt socks | [link](https://www.scuba.com/cressi-2-mm-canarie-lt-socks/p/csb2cls) |
| socks | 2 mm canarie st socks | [link](https://www.scuba.com/cressi-2-mm-canarie-st-socks/p/csb3cls) |
| socks | 3 mm hunter socks | [link](https://www.scuba.com/cressi-3-mm-hunter-socks/p/csbgh3s) |
| socks | 3 mm palma lt socks | [link](https://www.scuba.com/cressi-3-mm-palma-lt-socks/p/csbbplg) |
| socks | 3 mm palma st low socks | [link](https://www.scuba.com/cressi-3-mm-palma-st-low-socks/p/csbbpst) |
| socks | 4 mm canarie lt socks | [link](https://www.scuba.com/cressi-4-mm-canarie-lt-socks/p/csb4cls) |
| socks | elastic water socks | [link](https://www.scuba.com/cressi-elastic-water-socks/p/csbetws) |
| vest | 2 5 mm base layer hooded vest | [link](https://www.scuba.com/cressi-2-5-mm-base-layer-women-hooded-vest/p/csbb2vw) |
| vest | 2 mm guardian front zip vest | [link](https://www.scuba.com/cressi-2-mm-guardian-men-front-zip-vest/p/csbgrdnm) |
| weightPocket | aquawing weight pocket | [link](https://www.scuba.com/cressi-aquawing-weight-pocket/p/csbiz790300) |
| wetsuit | 2 5 mm bahia flex full wetsuit | [link](https://www.scuba.com/cressi-2-5-mm-bahia-flex-men-full-wetsuit/p/csbb2jm) |
| wetsuit | 2 5 mm balam full wetsuit | [link](https://www.scuba.com/cressi-2-5-mm-balam-men-full-wetsuit/p/csb2bfw) |
| wetsuit | 2 5 mm baula shorty wetsuit | [link](https://www.scuba.com/cressi-2-5-mm-baula-women-shorty-wetsuit/p/csb25bsw) |
| wetsuit | 2 5 mm tahiti shorty | [link](https://www.scuba.com/cressi-2-5-mm-men-tahiti-shorty/p/csbstm) |
| wetsuit | 2 5 mm tahiti shorty wetsuit | [link](https://www.scuba.com/cressi-2-5-mm-women-tahiti-shorty-wetsuit/p/csbstw) |
| wetsuit | 2 mm termico front zip wetsuit | [link](https://www.scuba.com/cressi-2-mm-termico-women-front-zip-wetsuit/p/csbtss) |
| wetsuit | 5 mm balam full wetsuit | [link](https://www.scuba.com/cressi-5-mm-balam-men-full-wetsuit/p/csbbal5m) |
| wetsuit | 5 mm castoro full wetsuit | [link](https://www.scuba.com/cressi-5-mm-castoro-women-full-wetsuit/p/csbc2w) |
| wetsuit | balam full wetsuit 2 5 mm | [link](https://www.scuba.com/cressi-balam-women-full-wetsuit-2-5-mm/p/csb2bfww) |
| wetsuit | baula 2 5 mm shorty wetsuit | [link](https://www.scuba.com/cressi-baula-2-5-mm-men-shorty-wetsuit/p/csb25bsm) |
| wetsuit | castoro 7 mm full wetsuit | [link](https://www.scuba.com/cressi-castoro-men-7-mm-full-wetsuit/p/csbcpm) |

### XS Scuba

| Type | Retailer's name | Product page |
|---|---|---|
| boots | 3 mm deluxe zipper boots | [link](https://www.scuba.com/xs-scuba-3-mm-deluxe-zipper-boots/p/xssbt300) |
| boots | 5 mm deluxe zipper boots | [link](https://www.scuba.com/xs-scuba-5-mm-deluxe-zipper-boots/p/xssbt500) |
| boots | 5 mm sk boot | [link](https://www.scuba.com/xs-scuba-5-mm-sk-boot/p/xssskboot) |
| boots | 6 5 mm deluxe boots | [link](https://www.scuba.com/xs-scuba-6-5-mm-deluxe-boots/p/xssbt650) |
| boots | 8 mm thug boots | [link](https://www.scuba.com/xs-scuba-8-mm-thug-boots/p/xssth8) |
| fins | phenom fins | [link](https://www.scuba.com/xs-scuba-phenom-fins/p/xsspf) |
| fins | propel snorkeling fins | [link](https://www.scuba.com/xs-scuba-jr-propel-snorkeling-fins/p/xssfpj) |
| fins | propel snorkeling fins open heel | [link](https://www.scuba.com/xs-scuba-propel-snorkeling-fins-open-heel/p/xssfpa) |
| gloves | 2 mm bug grabber gloves | [link](https://www.scuba.com/xs-scuba-2-mm-bug-grabber-gloves/p/xssbg2n) |
| gloves | 2 mm hydra gloves | [link](https://www.scuba.com/xs-scuba-2-mm-hydra-gloves/p/xssgh) |
| gloves | 4 3 mm slider gloves | [link](https://www.scuba.com/xs-scuba-4-3-mm-slider-gloves/p/xss4sg) |
| gloves | 4 mm touch gloves | [link](https://www.scuba.com/xs-scuba-4-mm-touch-gloves/p/xssgt) |
| gloves | 5 mm dry five gloves | [link](https://www.scuba.com/xs-scuba-5-mm-dry-five-gloves/p/xssdfg) |
| gloves | sonar gloves | [link](https://www.scuba.com/xs-scuba-sonar-gloves/p/xssgso) |
| gloves | spandex glove liners | [link](https://www.scuba.com/xs-scuba-spandex-glove-liners/p/xssgl) |
| harness | ponypac harness | [link](https://www.scuba.com/xs-scuba-ponypac-harness/p/xsspph) |
| hood | 6 mm standard bibbed hood | [link](https://www.scuba.com/xs-scuba-6-mm-standard-bibbed-hood/p/xsssh) |
| instrument | 1st stage low pressure gauge release valve | [link](https://www.scuba.com/xs-scuba-1st-stage-low-pressure-gauge-release-valve/p/xsslpgrv) |
| instrument | quikvu 3 gauge console | [link](https://www.scuba.com/xs-scuba-quikvu-3-gauge-console/p/xssqvcpdc) |
| light | lt100 300 lumens 3x aaa dive light | [link](https://www.scuba.com/xs-scuba-lt100-300-lumens-3x-aaa-dive-light/p/xsslt100dl) |
| light | lt300 1000 lumens dive light | [link](https://www.scuba.com/xs-scuba-lt300-1000-lumens-dive-light/p/xsslt300dl) |
| mask | cortez mask | [link](https://www.scuba.com/xs-scuba-cortez-mask/p/xssmc) |
| mask | cpr pocket mask oxygen inlet | [link](https://www.scuba.com/xs-scuba-cpr-pocket-mask-oxygen-inlet/p/xsscpmoi) |
| mask | crew frameless mask | [link](https://www.scuba.com/xs-scuba-crew-frameless-mask/p/xssm405) |
| mask | fusion 2 mask | [link](https://www.scuba.com/xs-scuba-fusion-2-junior-mask/p/xssmf2j) |
| mask | fusion 3 mask | [link](https://www.scuba.com/xs-scuba-fusion-3-mask/p/xssmf3) |
| mask | fusion mask | [link](https://www.scuba.com/xs-scuba-fusion-mask/p/xssmf) |
| mask | fusion purge mask | [link](https://www.scuba.com/xs-scuba-fusion-purge-mask/p/xssmfp) |
| mask | goby mask | [link](https://www.scuba.com/xs-scuba-goby-mask-kids/p/xssmg) |
| mask | mask wrap | [link](https://www.scuba.com/xs-scuba-mask-wrap/p/xssbmb) |
| mask | merge frameless mask 3 | [link](https://www.scuba.com/xs-scuba-merge-frameless-mask-3/p/xssmm3) |
| mask | seadive eagleye hydrophobic mask | [link](https://www.scuba.com/xs-scuba-seadive-eagleye-hydrophobic-mask/p/xssmehy) |
| mask | seadive eagleye mask purge | [link](https://www.scuba.com/xs-scuba-seadive-eagleye-mask-purge/p/xssmetp) |
| mask | seadive eagleye true color mask | [link](https://www.scuba.com/xs-scuba-seadive-eagleye-true-color-mask/p/xssmet) |
| mask | seadive eyemax rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-eyemax-rayblocker-hd-mask/p/xssmem) |
| mask | seadive monarch rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-monarch-rayblocker-hd-mask/p/xssmm) |
| mask | seadive ray blocker eagleye hd mask | [link](https://www.scuba.com/xs-scuba-seadive-ray-blocker-eagleye-hd-mask/p/xssmslx) |
| mask | seadive seaclear rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-seaclear-rayblocker-hd-mask/p/xssmsc) |
| mask | seadive seadiver rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-seadiver-rayblocker-hd-mask/p/xssmsdm) |
| mask | seadive seafire rayblocker hd freediving mask | [link](https://www.scuba.com/xs-scuba-seadive-seafire-rayblocker-hd-freediving-mask/p/xssmfd) |
| mask | seadive sealite rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-sealite-rayblocker-hd-mask/p/xssmsl) |
| mask | seadive searover rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-searover-rayblocker-hd-mask/p/xsssrm) |
| mask | seadive seascape rayblocker hd mask | [link](https://www.scuba.com/xs-scuba-seadive-seascape-rayblocker-hd-mask/p/xsssrbm) |
| mask | stalker spearfishing freediving mask | [link](https://www.scuba.com/xs-scuba-stalker-spearfishing-freediving-mask/p/xssma500) |
| reel | finger spool | [link](https://www.scuba.com/xs-scuba-finger-spool/p/xssfr) |
| secondStage | alt air octopus | [link](https://www.scuba.com/xs-scuba-alt-air-octopus/p/xssaao) |
| smb | surface marker buoy 6 ft | [link](https://www.scuba.com/xs-scuba-surface-marker-buoy-6-ft/p/xsssmb6) |
| smb | surface marker buoy smb | [link](https://www.scuba.com/xs-scuba-surface-marker-buoy-smb/p/xsssmb) |
| snorkel | ambush freediving snorkel | [link](https://www.scuba.com/xs-scuba-ambush-freediving-snorkel/p/xssa) |
| snorkel | flo snorkel | [link](https://www.scuba.com/xs-scuba-flo-snorkel/p/xsssf) |
| snorkel | goby dry snorkel | [link](https://www.scuba.com/xs-scuba-goby-dry-snorkel-kids/p/xsssgd) |
| snorkel | metro snorkel | [link](https://www.scuba.com/xs-scuba-metro-snorkel/p/xsssm) |
| snorkel | passage dry top snorkel | [link](https://www.scuba.com/xs-scuba-passage-dry-top-snorkel/p/xsssp) |
| snorkel | sedona elite dry snorkel | [link](https://www.scuba.com/xs-scuba-sedona-elite-dry-snorkel/p/xsssse) |
| socks | 2 mm neoprene socks | [link](https://www.scuba.com/xs-scuba-2-mm-neoprene-socks/p/xssns) |
| socks | beefy socks | [link](https://www.scuba.com/xs-scuba-beefy-socks/p/xsssbf) |
| socks | lycra socks | [link](https://www.scuba.com/xs-scuba-lycra-socks/p/xssls) |
| tank | deluxe cylinder equalizer | [link](https://www.scuba.com/xs-scuba-deluxe-cylinder-equalizer/p/xssdce) |
| tank | faber high pressure steel tank | [link](https://www.scuba.com/xs-scuba-faber-high-pressure-steel-tank/p/xsshpt) |
| tank | standard tank backpack | [link](https://www.scuba.com/xs-scuba-standard-tank-backpack/p/xsssb) |
| tank | steel cylinder carry handle | [link](https://www.scuba.com/xs-scuba-steel-cylinder-carry-handle/p/xsssch) |
| tank | tank muffler | [link](https://www.scuba.com/xs-scuba-tank-muffler/p/xsstm) |
| tank | thermo din valve aluminum cylinders 3000 psi | [link](https://www.scuba.com/xs-scuba-thermo-din-valve-aluminum-cylinders-3000-psi/p/xssvd30) |
| tank | thermo din valve hp steel cylinders 3442 psi | [link](https://www.scuba.com/xs-scuba-thermo-din-valve-hp-steel-cylinders-3442-psi/p/xssvd34) |
| vest | turtle snorkeling vest | [link](https://www.scuba.com/xs-scuba-turtle-snorkeling-vest/p/xsstsv) |
| weightPocket | quick attach single weight pocket | [link](https://www.scuba.com/xs-scuba-quick-attach-single-weight-pocket/p/xssqawp) |
| weightPocket | quick release single weight pocket | [link](https://www.scuba.com/xs-scuba-quick-release-single-weight-pocket/p/xssqrwp) |
| weightPocket | single weight pocket | [link](https://www.scuba.com/xs-scuba-single-weight-pocket/p/xssswpv) |

### Scubapro

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | go bcd air2 | [link](https://www.scuba.com/scubapro-go-bcd-air2/p/scpgbqa) |
| bcd | level bcd air2 | [link](https://www.scuba.com/scubapro-level-bcd-air2/p/scplba) |
| bcd | level bcd bpi | [link](https://www.scuba.com/scubapro-level-bcd-bpi/p/scplbb) |
| boots | 6 5 mm heavy duty boots | [link](https://www.scuba.com/scubapro-6-5-mm-heavy-duty-boots/p/scpbms) |
| computer | aladin 100 wrist dive computer | [link](https://www.scuba.com/scubapro-aladin-100-wrist-dive-computer/p/scpa100bk) |
| computer | galileo 3 titanium wrist dive computer | [link](https://www.scuba.com/scubapro-galileo-3-titanium-wrist-dive-computer/p/scpg3) |
| computer | hud pro dive computer | [link](https://www.scuba.com/scubapro-hud-pro-dive-computer/p/scphpo) |
| computer | hud sport dive computer | [link](https://www.scuba.com/scubapro-hud-sport-dive-computer/p/scphud) |
| fins | go sport fin | [link](https://www.scuba.com/scubapro-go-sport-fin-open-box/p/scpfgsoob) |
| fins | go sport gorilla fin | [link](https://www.scuba.com/scubapro-go-sport-gorilla-fin/p/scpgsgf) |
| firstStage | mark 2 evo regulator din first stage | [link](https://www.scuba.com/scubapro-mark-2-evo-regulator-din-first-stage/p/scpm2ed) |
| firstStage | mark 2 evo regulator first stage | [link](https://www.scuba.com/scubapro-mark-2-evo-regulator-first-stage/p/scpm2e) |
| firstStage | mark 25 evo regulator din first stage | [link](https://www.scuba.com/scubapro-mark-25-evo-regulator-din-first-stage/p/scpm25ed) |
| firstStage | mark 25 evo regulator first stage | [link](https://www.scuba.com/scubapro-mark-25-evo-regulator-first-stage-only/p/scpm25e) |
| gloves | easy don dry glove | [link](https://www.scuba.com/scubapro-easy-don-dry-glove/p/scpged) |
| gloves | easy don dry glove small | [link](https://www.scuba.com/scubapro-easy-don-dry-glove-small/p/scpgedsmob) |
| hood | 3 2 mm everflex bibbed hood | [link](https://www.scuba.com/scubapro-3-2-mm-everflex-bibbed-hood/p/scpeh32) |
| hood | 3 2 mm everflex hood | [link](https://www.scuba.com/scubapro-3-2-mm-everflex-hood/p/scpeh32m) |
| hood | 3 mm everflex sar hood | [link](https://www.scuba.com/scubapro-3-mm-everflex-sar-hood/p/scp3ef) |
| hood | 6 4 mm exodry trilame dry hood | [link](https://www.scuba.com/scubapro-6-4-mm-exodry-trilame-dry-hood/p/scpeh64) |
| hood | 6 5 4 mm everflex bibbed hood | [link](https://www.scuba.com/scubapro-6-5-4-mm-everflex-bibbed-hood/p/scphbe64) |
| hood | novascotia everdry hood 6 4 mm | [link](https://www.scuba.com/scubapro-novascotia-everdry-hood-6-4-mm/p/scphed64) |
| instrument | depth gauge capsule imperial | [link](https://www.scuba.com/scubapro-depth-gauge-capsule-imperial/p/scpdgi) |
| light | k2 light undergarment pants | [link](https://www.scuba.com/scubapro-k2-light-undergarment-pants-mens/p/scpk2lpm) |
| light | k2 light undergarment top | [link](https://www.scuba.com/scubapro-k2-light-undergarment-top-mens/p/scpk2ltm) |
| mask | mini vu mask | [link](https://www.scuba.com/scubapro-mini-vu-mask/p/scpmmv) |
| mask | steel comp mask | [link](https://www.scuba.com/scubapro-steel-comp-mask/p/scpmstc) |
| mask | steel pro dive mask | [link](https://www.scuba.com/scubapro-steel-pro-dive-mask/p/scpmstp) |
| mask | synergy mini mask | [link](https://www.scuba.com/scubapro-synergy-mini-mask/p/scpmsmc) |
| mask | zoom lite dive mask | [link](https://www.scuba.com/scubapro-zoom-lite-dive-mask/p/scpzldm) |
| mask | zoom mask | [link](https://www.scuba.com/scubapro-zoom-mask/p/scpmze) |
| mask | zoom mask corrective lenses | [link](https://www.scuba.com/scubapro-zoom-mask-corrective-lenses/p/scpftcl) |
| reel | s tek expedition reel 1110457 | [link](https://www.scuba.com/scubapro-s-tek-expedition-reel-1110457/p/scpser) |
| reel | s tek spinner spool | [link](https://www.scuba.com/scubapro-s-tek-spinner-spool/p/scpsss) |
| secondStage | c370 frame second stage regulator | [link](https://www.scuba.com/scubapro-c370-frame-second-stage-regulator/p/scpc37cf) |
| secondStage | c370 second stage regulator | [link](https://www.scuba.com/scubapro-c370-second-stage-regulator/p/scpc370w) |
| secondStage | r105 octo | [link](https://www.scuba.com/scubapro-r105-octo/p/scpor105) |
| secondStage | r105 regulator second stage | [link](https://www.scuba.com/scubapro-r105-regulator-second-stage/p/scpr105r) |
| snorkel | fusion dry snorkel | [link](https://www.scuba.com/scubapro-fusion-dry-snorkel/p/scpfds) |
| socks | 2 5 mm hybrid socks | [link](https://www.scuba.com/scubapro-2-5-mm-hybrid-socks/p/scphbs) |
| socks | 2 5 mm rebel hybrid socks | [link](https://www.scuba.com/scubapro-2-5-mm-rebel-hybrid-kids-socks/p/scphsy2) |
| socks | k2 dive socks | [link](https://www.scuba.com/scubapro-k2-dive-socks/p/scpk2s) |
| vest | 2 mm everflex yulex hooded vest | [link](https://www.scuba.com/scubapro-2-mm-everflex-yulex-unisex-hooded-vest/p/scpey2v) |
| vest | 2 mm sport vest | [link](https://www.scuba.com/scubapro-2-mm-sport-vest/p/scp20shv) |
| vest | 5 3 mm everflex yulex hooded vest | [link](https://www.scuba.com/scubapro-5-3-mm-everflex-yulex-women-hooded-vest/p/scpey5hw) |
| vest | cruiser snorkeling vest | [link](https://www.scuba.com/scubapro-cruiser-snorkeling-vest-adult/p/scpcsv) |
| weightPocket | rebel weight pockets | [link](https://www.scuba.com/scubapro-rebel-weight-pockets/p/scprv2wp) |
| wetsuit | 0 5 mm sport full wetsuit | [link](https://www.scuba.com/scubapro-0-5-mm-sport-men-full-wetsuit/p/scpsf05m) |
| wetsuit | 1 mm definition full wetsuit | [link](https://www.scuba.com/scubapro-1-mm-definition-men-full-wetsuit/p/scpdfs1m) |
| wetsuit | 2 5 mm definition shorty wetsuit | [link](https://www.scuba.com/scubapro-2-5-mm-definition-men-shorty-wetsuit/p/scpsd25m) |
| wetsuit | 2 mm sport shorty wetsuit | [link](https://www.scuba.com/scubapro-2-mm-sport-men-shorty-wetsuit/p/scpsps2m) |
| wetsuit | 3 2 mm everflex yulex full wetsuit | [link](https://www.scuba.com/scubapro-3-2-mm-everflex-yulex-men-full-wetsuit/p/scpey3m) |
| wetsuit | 3 mm definition full wetsuit | [link](https://www.scuba.com/scubapro-3-mm-definition-women-full-wetsuit-open-box/p/scpds3wn2xso) |
| wetsuit | 3 mm everflex yulex wetsuit pants | [link](https://www.scuba.com/scubapro-3-mm-everflex-yulex-women-wetsuit-pants/p/scpey3pw) |
| wetsuit | 3 mm sport full wetsuit | [link](https://www.scuba.com/scubapro-3-mm-sport-men-full-wetsuit/p/scpss3m) |
| wetsuit | 5 4 mm everflex yulex full wetsuit | [link](https://www.scuba.com/scubapro-5-4-mm-everflex-yulex-women-full-wetsuit-open-box/p/scpey5wob) |
| wetsuit | 5 mm definition full wetsuit | [link](https://www.scuba.com/scubapro-5-mm-definition-women-full-wetsuit/p/scpds5wn) |
| wetsuit | 5 mm sport full wetsuit | [link](https://www.scuba.com/scubapro-5-mm-sport-men-full-wetsuit/p/scpss5myn) |
| wetsuit | 7 5 mm everflex yulex full wetsuit | [link](https://www.scuba.com/scubapro-7-5-mm-everflex-yulex-women-full-wetsuit/p/scpey7w) |
| wetsuit | 7 mm definition full wetsuit | [link](https://www.scuba.com/scubapro-7-mm-definition-men-full-wetsuit/p/scp63934) |
| wetsuit | upf 50 steamer fullsuit | [link](https://www.scuba.com/scubapro-upf-50-steamer-men-fullsuit/p/scpusm) |
| wing | s tek donut wing 1110434 | [link](https://www.scuba.com/scubapro-s-tek-donut-wing-1110434/p/scpsdw) |

### Mares

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | bcd standard weight system | [link](https://www.scuba.com/mares-bcd-standard-weight-system/p/mrsws) |
| bcd | cargo pocket pure sls bcds | [link](https://www.scuba.com/mares-cargo-pocket-pure-sls-bcds/p/mrscpkt) |
| bcd | ultra weight system bcd | [link](https://www.scuba.com/mares-ultra-weight-system-bcd/p/mrsubcd) |
| fins | avanti super channel full foot fins | [link](https://www.scuba.com/mares-avanti-super-channel-full-foot-fins/p/mrsfasc) |
| fins | avanti super channel open heel fin | [link](https://www.scuba.com/mares-avanti-super-channel-open-heel-fin/p/mrsasb) |
| fins | avanti x3 open heel fins | [link](https://www.scuba.com/mares-avanti-x3-open-heel-fins/p/mrsfax) |
| fins | concorde freediving fins | [link](https://www.scuba.com/mares-concorde-freediving-fins/p/mrsfc) |
| fins | excite open heel fins | [link](https://www.scuba.com/mares-excite-open-heel-fins/p/mrsfex) |
| fins | foot pocket razor fin single | [link](https://www.scuba.com/mares-foot-pocket-razor-fin-single/p/mrsfpr) |
| fins | nateeva snorkeling fins | [link](https://www.scuba.com/mares-nateeva-snorkeling-fins/p/mrsnsf) |
| fins | plana avanti tre full foot fins | [link](https://www.scuba.com/mares-plana-avanti-tre-full-foot-fins/p/mrsfpt) |
| fins | razor pro freediving fins | [link](https://www.scuba.com/mares-razor-pro-freediving-fins/p/mrsfrf) |
| gloves | prism gloves | [link](https://www.scuba.com/mares-prism-gloves/p/mrspg) |
| instrument | instrument mission 3 gauge console | [link](https://www.scuba.com/mares-instrument-mission-3-gauge-console/p/mrsm3si) |
| instrument | puck 4 mission 3 dive console | [link](https://www.scuba.com/mares-puck-4-mission-3-dive-console/p/mrsp4m3s) |
| lens | positive diopters lens x vision liquidskin | [link](https://www.scuba.com/mares-positive-diopters-lens-x-vision-liquidskin/p/mrsxlnclp) |
| lens | x vision ultra liquidskin diopter lens bundle | [link](https://www.scuba.com/mares-x-vision-ultra-liquidskin-diopter-lens-bundle/p/mrsmxlnk) |
| light | eos 25lr 2500 lumens dive light | [link](https://www.scuba.com/mares-eos-25lr-2500-lumens-dive-light/p/mrs415650) |
| mask | flexshell freediving mask | [link](https://www.scuba.com/mares-flexshell-freediving-mask/p/mrsffmbk) |
| mask | pure wire mask | [link](https://www.scuba.com/mares-pure-wire-mask/p/mrspwm) |
| mask | ray mask | [link](https://www.scuba.com/mares-ray-mask/p/mrsmr) |
| mask | samurai x spearfishing freediving mask | [link](https://www.scuba.com/mares-samurai-x-spearfishing-freediving-mask/p/mrssxsmsk) |
| mask | star liquidskin spearfishing freediving mask | [link](https://www.scuba.com/mares-star-liquidskin-spearfishing-freediving-mask/p/mrsmsl) |
| mask | star spearfishing freediving mask | [link](https://www.scuba.com/mares-star-spearfishing-freediving-mask/p/mrsmstbk) |
| mask | tropical mask frameless scuba | [link](https://www.scuba.com/mares-tropical-mask-frameless-scuba-adult/p/mrstmsk) |
| mask | trygon snorkeling mask | [link](https://www.scuba.com/mares-trygon-junior-snorkeling-mask/p/mrsmtj) |
| mask | viper spearfishing freediving mask | [link](https://www.scuba.com/mares-viper-spearfishing-freediving-mask/p/mrsmv) |
| mask | x tream spearfishing freediving mask | [link](https://www.scuba.com/mares-x-tream-spearfishing-freediving-mask/p/mrsxtm) |
| mask | x wire mask | [link](https://www.scuba.com/mares-x-wire-mask/p/mrsxwm) |
| rashGuard | rash guard trilastic shorts | [link](https://www.scuba.com/mares-men-rash-guard-trilastic-shorts/p/mrsmrgts) |
| secondStage | prestige octopus | [link](https://www.scuba.com/mares-prestige-octopus/p/mrspro) |
| secondStage | rover octopus | [link](https://www.scuba.com/mares-rover-octopus/p/mrsro2) |
| snorkel | dual snorkel freediving | [link](https://www.scuba.com/mares-dual-snorkel-freediving/p/mrsdcs) |
| snorkel | element floating freediving snorkel | [link](https://www.scuba.com/mares-element-floating-freediving-snorkel/p/mrsefs) |
| snorkel | element snorkel | [link](https://www.scuba.com/mares-element-snorkel/p/mrsefsgr) |
| socks | 0 5 mm prism socks | [link](https://www.scuba.com/mares-0-5-mm-prism-socks/p/mrsps) |
| socks | 1 5 mm classic sock | [link](https://www.scuba.com/mares-1-5-mm-classic-sock/p/mrsbcs15) |
| socks | 3 mm classic socks | [link](https://www.scuba.com/mares-3-mm-classic-socks/p/mrsbcs3n) |
| socks | 5 mm classic socks | [link](https://www.scuba.com/mares-5-mm-classic-socks/p/mrs5mmcs) |
| socks | 5 mm flex gold socks | [link](https://www.scuba.com/mares-5-mm-flex-gold-socks/p/mrs5fgs) |
| socks | head lycra socks low cut | [link](https://www.scuba.com/mares-head-lycra-socks-low-cut-unisex/p/mrshls) |
| tank | led tank module | [link](https://www.scuba.com/mares-led-tank-module/p/mrsqt) |
| vest | ultra skin hooded vest 0 5 mm | [link](https://www.scuba.com/mares-ultra-skin-men-hooded-vest-0-5-mm/p/mrsus2391) |
| weightPocket | sls weight pocket | [link](https://www.scuba.com/mares-sls-weight-pocket/p/mrsswp) |
| weightPocket | trim weight pocket | [link](https://www.scuba.com/mares-trim-weight-pocket/p/mrstwpk) |
| wetsuit | 3 mm explorere pant wetsuit | [link](https://www.scuba.com/mares-3-mm-explorere-pant-wetsuit/p/mrs3ebcp) |
| wetsuit | 5 mm apnea instinct pant wetsuit | [link](https://www.scuba.com/mares-5-mm-apnea-instinct-men-pant-wetsuit/p/mrs5aipm) |
| wetsuit | tek short pro scuba wetsuit | [link](https://www.scuba.com/mares-tek-short-pro-scuba-wetsuit/p/mrstsp) |
| wing | x wing foot pocket single | [link](https://www.scuba.com/mares-x-wing-foot-pocket-single/p/mrsxcp) |

### Tusa

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | active purge assist apa bcd | [link](https://www.scuba.com/tusa-active-purge-assist-apa-bcd/p/tbtapa) |
| bcd | bb react bcd | [link](https://www.scuba.com/tusa-bb-react-bcd/p/tbtbbrc) |
| bcd | conquest ii bcd bc0201 | [link](https://www.scuba.com/tusa-conquest-ii-bcd-bc0201/p/tbtj201) |
| bcd | crestline bcd | [link](https://www.scuba.com/tusa-crestline-bcd/p/tbtjcl) |
| bcd | liberator bcd awls iii | [link](https://www.scuba.com/tusa-liberator-bcd-awls-iii/p/tbtj103) |
| bcd | liberator sigma ii bcd | [link](https://www.scuba.com/tusa-liberator-sigma-ii-bcd/p/tbtj01) |
| bcd | tina female bcd | [link](https://www.scuba.com/tusa-tina-female-bcd-open-box/p/tbtt04ob) |
| boots | 2 mm marine low cut boot | [link](https://www.scuba.com/tusa-2-mm-marine-low-cut-boot/p/tbt2mlcb) |
| boots | 3 mm hs low boots | [link](https://www.scuba.com/tusa-3-mm-hs-low-boots/p/tbth3s) |
| boots | 5 mm hs boots | [link](https://www.scuba.com/tusa-5-mm-hs-boots/p/tbth5b) |
| boots | 5 mm ss boots | [link](https://www.scuba.com/tusa-5-mm-ss-boots/p/tbts5s) |
| compass | console compass pressure depth gauge | [link](https://www.scuba.com/tusa-console-compass-pressure-depth-gauge/p/tbtcpgc) |
| compass | console pressure gauge compass | [link](https://www.scuba.com/tusa-console-pressure-gauge-compass/p/tbtcgc) |
| compass | sc 0102 wrist compass | [link](https://www.scuba.com/tusa-sc-0102-wrist-compass/p/tbtcwm) |
| computer | element iii wrist dive computer | [link](https://www.scuba.com/tusa-element-iii-wrist-dive-computer/p/tbte3wdc) |
| computer | iq1204 dc solar link dive computer | [link](https://www.scuba.com/tusa-iq1204-dc-solar-link-dive-computer/p/tbtiq1204) |
| computer | iq1204 dive computer | [link](https://www.scuba.com/tusa-iq1204-dive-computer-open-box/p/tbtiq12bkob) |
| computer | iq1301 dive wrist computer | [link](https://www.scuba.com/tusa-iq1301-dive-wrist-computer/p/tbtiq1301) |
| gloves | 2 mm warmwater gloves | [link](https://www.scuba.com/tusa-2-mm-warmwater-gloves/p/tbtgw2) |
| gloves | polymesh tropical gloves | [link](https://www.scuba.com/tusa-polymesh-tropical-gloves/p/tbtgtp) |
| instrument | console pressure depth gauge | [link](https://www.scuba.com/tusa-console-pressure-depth-gauge/p/tbtcgdg) |
| lens | intega corrective negative diopter lens | [link](https://www.scuba.com/tusa-intega-corrective-negative-diopter-lens/p/tbtimcl) |
| lens | intega corrective positive diopter lens | [link](https://www.scuba.com/tusa-intega-corrective-positive-diopter-lens/p/tbtirm) |
| lens | intega corrective reader positive diopter lens | [link](https://www.scuba.com/tusa-intega-corrective-reader-positive-diopter-lens/p/tbtirl) |
| lens | paragon corrective lens | [link](https://www.scuba.com/tusa-paragon-corrective-lens/p/tbtpclens) |
| lens | sport universal optical frame lens | [link](https://www.scuba.com/tusa-sport-universal-optical-frame-lens/p/tbtmlts) |
| mask | ceos mask low profile | [link](https://www.scuba.com/tusa-ceos-mask-low-profile/p/tbtm212) |
| regulator | compact diaphragm regulator | [link](https://www.scuba.com/tusa-compact-diaphragm-regulator-open-box/p/tbtdprob) |
| regulator | rs 1001 regulator | [link](https://www.scuba.com/tusa-rs-1001-regulator-open-box/p/tbtrs1001bko) |
| regulator | rs 1207 regulator | [link](https://www.scuba.com/tusa-rs-1207-regulator-open-box/p/tbtrs1207ob) |
| regulator | rs 681 regulator | [link](https://www.scuba.com/tusa-rs-681-regulator-open-box/p/tbtrs681ob) |
| regulator | rs 790 regulator | [link](https://www.scuba.com/tusa-rs-790-regulator-open-box/p/tbtrs790ob) |
| regulator | ss 81 safe second regulator | [link](https://www.scuba.com/tusa-ss-81-safe-second-regulator/p/tbtss81yw) |
| secondStage | compact diaphragm regulator second stage | [link](https://www.scuba.com/tusa-compact-diaphragm-regulator-second-stage/p/tbtdpr) |
| secondStage | rs 681 regulator first second stage | [link](https://www.scuba.com/tusa-rs-681-regulator-first-second-stage/p/tbtrs681bk) |
| secondStage | ss 0001 safe second octopus | [link](https://www.scuba.com/tusa-ss-0001-safe-second-octopus/p/tbtss01) |
| secondStage | ss0007 octo safe second stage regulator | [link](https://www.scuba.com/tusa-ss0007-octo-safe-second-stage-regulator/p/tbtss0007yw) |
| weightPocket | awls iii weight pockets pair | [link](https://www.scuba.com/tusa-awls-iii-weight-pockets-pair/p/tbtawiii) |
| weightPocket | weight pockets bcj3800 bcj5500 bcj5900 | [link](https://www.scuba.com/tusa-weight-pockets-bcj3800-bcj5500-bcj5900/p/tbtwpn) |
| wetsuit | 2 mm shorty wetsuit | [link](https://www.scuba.com/tusa-women-2-mm-shorty-wetsuit/p/tbtwsw) |
| wetsuit | 2 mm wetsuit bottom | [link](https://www.scuba.com/tusa-2-mm-wetsuit-bottom-women/p/tbtwbwbk) |
| wetsuit | 2 mm wetsuit pant | [link](https://www.scuba.com/tusa-2-mm-wetsuit-pant-men/p/tbtwbmbk) |
| wetsuit | 2 mm wetsuit shorty | [link](https://www.scuba.com/tusa-2-mm-wetsuit-shorty-mens/p/tbtwsmbk) |
| wetsuit | 2 mm wetsuit top | [link](https://www.scuba.com/tusa-2-mm-wetsuit-top-women/p/tbtwtwbk) |
| wetsuit | shorty wetsuit 2 mm | [link](https://www.scuba.com/tusa-kids-shorty-wetsuit-2-mm/p/tbtwkbk) |
| wing | t wing bcd | [link](https://www.scuba.com/tusa-t-wing-bcd/p/tbttwng) |

### Sherwood

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | avid cqr 3 bcd | [link](https://www.scuba.com/sherwood-avid-cqr-3-bcd/p/swdav7) |
| compass | 2 inch brass pressure gauge compass | [link](https://www.scuba.com/sherwood-scuba-2-inch-brass-pressure-gauge-compass/p/swd2bsacc) |
| compass | 3 analog console compass pressure depth gauge | [link](https://www.scuba.com/sherwood-scuba-3-analog-console-compass-pressure-depth-gauge/p/swd3gac) |
| compass | analog console compass pressure gauge metric | [link](https://www.scuba.com/sherwood-scuba-analog-console-compass-pressure-gauge-metric/p/swd2gnc) |
| compass | logic navigational console pressure gauge compass | [link](https://www.scuba.com/sherwood-logic-navigational-console-pressure-gauge-compass/p/swdsl3g) |
| fins | elite fins | [link](https://www.scuba.com/sherwood-scuba-elite-fins/p/swdef) |
| fins | elite full foot fins | [link](https://www.scuba.com/sherwood-scuba-elite-full-foot-fins/p/swdeff) |
| fins | forge scuba fins | [link](https://www.scuba.com/sherwood-forge-scuba-fins/p/swdffr) |
| fins | onyx freediving fins | [link](https://www.scuba.com/sherwood-onyx-freediving-fins/p/swdfo) |
| fins | thresher freediving fins | [link](https://www.scuba.com/sherwood-thresher-freediving-fins/p/swdtff) |
| fins | triton fins | [link](https://www.scuba.com/sherwood-scuba-triton-fins/p/swdftr) |
| instrument | 2 inch brass pressure gauge | [link](https://www.scuba.com/sherwood-scuba-2-inch-brass-pressure-gauge/p/swd2bpga) |
| instrument | 2 inch brass pressure gauge module | [link](https://www.scuba.com/sherwood-scuba-2-inch-brass-pressure-gauge-module/p/swd2bpg) |
| instrument | analog console depth pressure gauge metric | [link](https://www.scuba.com/sherwood-analog-console-depth-pressure-gauge-metric/p/swd2gac) |
| instrument | logic compact console pressure gauge | [link](https://www.scuba.com/sherwood-logic-compact-console-pressure-gauge/p/swdsltg) |
| instrument | pressure gauge module imperial | [link](https://www.scuba.com/sherwood-scuba-pressure-gauge-module-imperial/p/swdpgo) |
| instrument | wrist depth gauge | [link](https://www.scuba.com/sherwood-wrist-depth-gauge/p/swddgwm) |
| lens | corrective lens negative diopter | [link](https://www.scuba.com/sherwood-corrective-lens-negative-diopter/p/swdmcl) |
| light | st2800 2800 lumens dive light | [link](https://www.scuba.com/sherwood-st2800-2800-lumens-dive-light/p/swdldl) |
| mask | ceto mask 1 window | [link](https://www.scuba.com/sherwood-scuba-ceto-mask-1-window/p/swdmc) |
| mask | cruz mask | [link](https://www.scuba.com/sherwood-cruz-mask/p/swdcm) |
| mask | macco frameless 1 window mask | [link](https://www.scuba.com/sherwood-scuba-macco-frameless-1-window-mask/p/swdmmk) |
| mask | mimic frameless mask | [link](https://www.scuba.com/sherwood-scuba-mimic-frameless-mask/p/swdmms) |
| mask | mimic slim frameless mask | [link](https://www.scuba.com/sherwood-scuba-mimic-slim-frameless-mask/p/swdmsms) |
| mask | onyx arl mask | [link](https://www.scuba.com/sherwood-onyx-arl-mask/p/swdmona) |
| mask | rona frameless mask | [link](https://www.scuba.com/sherwood-rona-frameless-mask/p/swdmrn) |
| mask | scope mask low profile 1 window | [link](https://www.scuba.com/sherwood-scuba-scope-mask-low-profile-1-window/p/swdmsc) |
| mask | scope slim mask | [link](https://www.scuba.com/sherwood-scuba-scope-slim-mask/p/swdssm) |
| mask | spectrum mask | [link](https://www.scuba.com/sherwood-scuba-spectrum-mask/p/swdms) |
| mask | targa mask | [link](https://www.scuba.com/sherwood-targa-mask/p/swdmt) |
| mask | vantage mask low profile 2 window | [link](https://www.scuba.com/sherwood-scuba-vantage-mask-low-profile-2-window/p/swdvmrx) |
| mask | vida mask | [link](https://www.scuba.com/sherwood-vida-mask/p/swdmv) |
| regulator | blizzard pro regulator | [link](https://www.scuba.com/sherwood-blizzard-pro-regulator/p/swdbps) |
| regulator | brut pro regulator | [link](https://www.scuba.com/sherwood-brut-pro-regulator/p/swdbrp) |
| regulator | magnum pro regulator | [link](https://www.scuba.com/sherwood-scuba-magnum-pro-regulator/p/swdmps) |
| regulator | oasis pro regulator | [link](https://www.scuba.com/sherwood-oasis-pro-regulator/p/swdops) |
| regulator | sr3 yoke regulator | [link](https://www.scuba.com/sherwood-scuba-sr3-yoke-regulator/p/swdsr3y) |
| secondStage | pro octopus | [link](https://www.scuba.com/sherwood-scuba-pro-octopus/p/swdpor) |
| secondStage | sr3 octopus | [link](https://www.scuba.com/sherwood-scuba-sr3-octopus/p/swdsor) |
| snorkel | onyx snorkel | [link](https://www.scuba.com/sherwood-scuba-onyx-snorkel/p/swdso) |
| snorkel | suri snorkel open top | [link](https://www.scuba.com/sherwood-suri-snorkel-adult-open-top/p/swdssu) |
| snorkel | tiga dry snorkel | [link](https://www.scuba.com/sherwood-scuba-tiga-dry-snorkel/p/swdst) |
| wetsuit | 5 mm marine conservation full wetsuit | [link](https://www.scuba.com/sherwood-scuba-5-mm-marine-conservation-men-full-wetsuit/p/swds5sm) |

### Genesis

| Type | Retailer's name | Product page |
|---|---|---|
| compass | compass module | [link](https://www.scuba.com/genesis-compass-module/p/gnsc) |
| compass | compass retractor | [link](https://www.scuba.com/genesis-compass-retractor/p/gnscr) |
| compass | sherwood compass module | [link](https://www.scuba.com/genesis-sherwood-compass-module-only/p/gnssc7) |
| computer | graviton wrist dive computer watch | [link](https://www.scuba.com/genesis-graviton-wrist-dive-computer-watch/p/gnsgcwc) |
| fins | flow open heel fins | [link](https://www.scuba.com/genesis-flow-open-heel-fins/p/gnsff) |
| fins | icon open heel fins | [link](https://www.scuba.com/genesis-icon-open-heel-fins/p/gnsiohf) |
| instrument | 2 gauge compact console | [link](https://www.scuba.com/genesis-2-gauge-compact-console/p/gnscc6n) |
| instrument | 3 gauge in line console | [link](https://www.scuba.com/genesis-3-gauge-in-line-console/p/gnsctg6n) |
| instrument | brass pressure gauge psi bar | [link](https://www.scuba.com/genesis-brass-pressure-gauge-psi-bar/p/gnspg) |
| instrument | depth gauge 200 ft 60m | [link](https://www.scuba.com/genesis-depth-gauge-200-ft-60m/p/gnsdgn) |
| instrument | gns brass pressure gauge psi bar | [link](https://www.scuba.com/genesis-gns-brass-pressure-gauge-psi-bar/p/gnsbpg) |
| mask | aero mask frameless 1 window | [link](https://www.scuba.com/genesis-aero-mask-frameless-1-window/p/gnsma) |
| mask | bold mask frameless 2 windows | [link](https://www.scuba.com/genesis-bold-mask-frameless-2-windows/p/gnsmbd) |
| mask | charge mask | [link](https://www.scuba.com/genesis-charge-mask/p/gnsmch) |
| mask | glance mask | [link](https://www.scuba.com/genesis-glance-mask/p/gnsmg) |
| mask | icon mask | [link](https://www.scuba.com/genesis-icon-mask/p/gnsmic) |
| mask | rama mask 3 windows | [link](https://www.scuba.com/genesis-rama-mask-3-windows/p/gnsmr) |
| mask | rama purge mask | [link](https://www.scuba.com/genesis-rama-purge-mask/p/gnsmrp) |
| mask | realm mask 1 window | [link](https://www.scuba.com/genesis-realm-mask-1-window/p/gnsrlm) |
| mask | rx mask | [link](https://www.scuba.com/genesis-rx-mask/p/gnsmrx) |
| mask | sigma mask frameless 1 window | [link](https://www.scuba.com/genesis-sigma-mask-frameless-1-window/p/gnssgm) |
| mask | stealth frameless mask | [link](https://www.scuba.com/genesis-stealth-frameless-mask/p/gnsmstbk) |
| mask | tatura mask | [link](https://www.scuba.com/genesis-tatura-mask/p/gnsmt) |
| regulator | argo din regulator | [link](https://www.scuba.com/genesis-argo-din-regulator/p/gnsardf) |
| regulator | argo yoke regulator | [link](https://www.scuba.com/genesis-argo-yoke-regulator/p/gnsarfs) |
| regulator | prana regulator | [link](https://www.scuba.com/genesis-prana-regulator/p/gnspr) |
| secondStage | argo octopus | [link](https://www.scuba.com/genesis-argo-octopus/p/gnsaobh) |
| secondStage | prana octo low profile | [link](https://www.scuba.com/genesis-prana-octo-low-profile/p/gnspo) |
| secondStage | prana regulator bundle octopus | [link](https://www.scuba.com/genesis-prana-regulator-bundle-octopus/p/pckgnspro) |
| snorkel | hydra dry snorkel | [link](https://www.scuba.com/genesis-hydra-dry-snorkel/p/gnshds) |
| snorkel | stealth snorkel | [link](https://www.scuba.com/genesis-stealth-snorkel/p/gnssnl) |
| snorkel | surf snorkel | [link](https://www.scuba.com/genesis-surf-snorkel/p/gnsssr) |
| snorkel | via snorkel dry top | [link](https://www.scuba.com/genesis-via-snorkel-dry-top-adult/p/gnssvia) |

### Bigblue

| Type | Retailer's name | Product page |
|---|---|---|
| gloves | goodman gloves | [link](https://www.scuba.com/bigblue-goodman-gloves/p/bblg) |
| light | 11000 lumens dual beam video tech light | [link](https://www.scuba.com/bigblue-11000-lumens-dual-beam-video-tech-light/p/bbl11ldbvtl) |
| light | 1300 lumens extra wide beam dive light | [link](https://www.scuba.com/bigblue-1300-lumens-extra-wide-beam-dive-light/p/bblal1300xwp) |
| light | 1300 lumens narrow beam dive light | [link](https://www.scuba.com/bigblue-1300-lumens-narrow-beam-dive-light/p/bblal13nb) |
| light | 1300 lumens narrow beam dive light tail switch | [link](https://www.scuba.com/bigblue-1300-lumens-narrow-beam-dive-light-tail-switch-open-box/p/bblal13nptob) |
| light | 1300 lumens wide beam dive light | [link](https://www.scuba.com/bigblue-1300-lumens-wide-beam-dive-light/p/bblal1300wp) |
| light | 1300 lumens wide beam dive light tail switch | [link](https://www.scuba.com/bigblue-1300-lumens-wide-beam-dive-light-tail-switch/p/bblal1300wpt) |
| light | 1800 lumens adjustable beam dive light | [link](https://www.scuba.com/bigblue-1800-lumens-adjustable-beam-dive-light/p/bblcf1800p) |
| light | 2900 lumens dual beam light | [link](https://www.scuba.com/bigblue-2900-lumens-dual-beam-light/p/bbl29bl) |
| light | 2900 lumens narrow beam dive light | [link](https://www.scuba.com/bigblue-2900-lumens-narrow-beam-dive-light/p/bbl29ll) |
| light | 3800 lumens narrow beam technical dive light | [link](https://www.scuba.com/bigblue-3800-lumens-narrow-beam-technical-dive-light/p/bbll80379) |
| light | 4000 lumens canister light | [link](https://www.scuba.com/bigblue-4000-lumens-canister-light/p/bbl40tleb) |
| light | 4000 lumens narrow beam canister light | [link](https://www.scuba.com/bigblue-4000-lumens-narrow-beam-canister-light/p/bbl40tles) |
| light | 450 lumen mini dive light | [link](https://www.scuba.com/bigblue-450-lumen-mini-dive-light/p/bbllmd0119) |
| light | 7000 lumens dual beam canister light | [link](https://www.scuba.com/bigblue-7000-lumens-dual-beam-canister-light/p/bbl7vtl) |
| light | 9000 lumen wide beam 1300 spot light | [link](https://www.scuba.com/bigblue-9000-lumen-wide-beam-1300-spot-light/p/bbl9013wbbk) |
| light | 9000 lumens wide 2900 spot beam light | [link](https://www.scuba.com/bigblue-9000-lumens-wide-2900-spot-beam-light/p/bbl9029wbbk) |
| light | al450wm wide beam 450 lumens led light | [link](https://www.scuba.com/bigblue-al450wm-wide-beam-450-lumens-led-light/p/bbl450wmt) |
| light | aluminum handle tl series lights | [link](https://www.scuba.com/bigblue-aluminum-handle-tl-series-lights/p/bblaha) |
| light | cf100p 1300 lumens dive light | [link](https://www.scuba.com/bigblue-cf100p-1300-lumens-dive-light/p/bbl1300abl) |
| light | cf450 450 lumens dive light | [link](https://www.scuba.com/bigblue-cf450-450-lumens-dive-light/p/bblcf4ibgm) |
| light | marker light | [link](https://www.scuba.com/bigblue-marker-light/p/bblec8c) |
| videoLight | 11000 lumen video light | [link](https://www.scuba.com/bigblue-11000-lumen-video-light/p/bbl11000lvl) |
| videoLight | 15000 lumens video light | [link](https://www.scuba.com/bigblue-15000-lumens-video-light/p/bbl15vl) |
| videoLight | 15000 lumens video light led | [link](https://www.scuba.com/bigblue-15000-lumens-video-light-blue-red-led/p/bbl15vlrr) |
| videoLight | 2900 lumens video light | [link](https://www.scuba.com/bigblue-2900-lumens-video-light/p/bbl29lvlbk) |
| videoLight | 30000 lumen dual beam video light | [link](https://www.scuba.com/bigblue-30000-lumen-dual-beam-video-light/p/bbl3070lsb) |
| videoLight | 4200 lumens video light | [link](https://www.scuba.com/bigblue-4200-lumens-video-light/p/bbl42lvlbk) |
| videoLight | 6200 lumen video light | [link](https://www.scuba.com/bigblue-6200-lumen-video-light/p/bbl62lvl) |

### Zeagle

| Type | Retailer's name | Product page |
|---|---|---|
| backplate | back plates | [link](https://www.scuba.com/zeagle-back-plates/p/zglbp) |
| backplate | deluxe harness backplate | [link](https://www.scuba.com/zeagle-deluxe-harness-backplate/p/zgldhbp) |
| fins | recon fins | [link](https://www.scuba.com/zeagle-recon-fins/p/zglfr) |
| firstStage | envoy ii yoke first stage | [link](https://www.scuba.com/zeagle-envoy-ii-yoke-first-stage/p/zgley) |
| instrument | compact pony pressure gauge | [link](https://www.scuba.com/zeagle-compact-pony-pressure-gauge/p/zglcppg) |
| instrument | slim line co pilot console | [link](https://www.scuba.com/zeagle-slim-line-co-pilot-console/p/zglpcn) |
| mask | scope dual mask | [link](https://www.scuba.com/zeagle-scope-dual-mask/p/zglsdm) |
| mask | scope mono mask | [link](https://www.scuba.com/zeagle-scope-mono-mask/p/zglsmm) |
| regulator | envoy ii din regulator | [link](https://www.scuba.com/zeagle-envoy-ii-din-regulator/p/zgledn) |
| regulator | envoy ii yoke regulator | [link](https://www.scuba.com/zeagle-envoy-ii-yoke-regulator/p/zglen) |
| regulator | f8 din regulator | [link](https://www.scuba.com/zeagle-f8-din-regulator/p/zglf8d) |
| regulator | f8 yoke regulator | [link](https://www.scuba.com/zeagle-f8-yoke-regulator/p/zglf8) |
| regulator | onyx ii yoke regulator | [link](https://www.scuba.com/zeagle-onyx-ii-yoke-regulator/p/zglo) |
| secondStage | envoy ii octopus | [link](https://www.scuba.com/zeagle-envoy-ii-octopus/p/zgloe) |
| secondStage | f8 octopus | [link](https://www.scuba.com/zeagle-f8-octopus/p/zglof8yl) |
| secondStage | f8 yoke regulator octopus | [link](https://www.scuba.com/zeagle-f8-yoke-regulator-octopus/p/zef8y) |
| secondStage | octo z ii octopus | [link](https://www.scuba.com/zeagle-octo-z-ii-octopus/p/zgloz2) |
| snorkel | tango snorkel | [link](https://www.scuba.com/zeagle-tango-snorkel/p/zglstng) |

### Aqua Lung

| Type | Retailer's name | Product page |
|---|---|---|
| fins | sea lion floating fins | [link](https://www.scuba.com/aqualung-adult-sea-lion-floating-fins/p/alsfsl) |
| fins | sport amika fins | [link](https://www.scuba.com/aqualung-sport-amika-fins/p/alsfa) |
| gloves | 5 mm heat gloves | [link](https://www.scuba.com/aqualung-5-mm-heat-gloves/p/udrghm5) |
| hood | 7 4 mm seawave bibbed hood | [link](https://www.scuba.com/aqualung-7-4-mm-seawave-bibbed-hood/p/udrhswf7) |
| instrument | 2 gauge console metric | [link](https://www.scuba.com/aqualung-2-gauge-console-metric/p/udr2gcm) |
| instrument | i330r 2 gauge console | [link](https://www.scuba.com/aqualung-i330r-2-gauge-console/p/udrigsn) |
| mask | cub snorkeling mask | [link](https://www.scuba.com/aqualung-cub-junior-snorkeling-mask/p/udrcjm) |
| mask | plazma frameless mask | [link](https://www.scuba.com/aqualung-plazma-frameless-mask/p/udrpm) |
| regulator | calypso regulator | [link](https://www.scuba.com/aqualung-calypso-regulator/p/udrclr) |
| smb | pocket surface marker buoy | [link](https://www.scuba.com/aqualung-pocket-surface-marker-buoy/p/udrpsmb) |
| snorkel | aquilon snorkel | [link](https://www.scuba.com/aqualung-aquilon-snorkel/p/udras) |
| socks | 3 mm ergo socks | [link](https://www.scuba.com/aqualung-3-mm-ergo-socks/p/udrbenshtg) |
| transmitter | transmitter | [link](https://www.scuba.com/aqualung-transmitter/p/udrt) |
| vest | snorkeler vest | [link](https://www.scuba.com/aqualung-snorkeler-vest-adult/p/alssv) |

### Dive Rite

| Type | Retailer's name | Product page |
|---|---|---|
| harness | harness qr adjustable | [link](https://www.scuba.com/dive-rite-harness-qr-adjustable/p/divbphqra) |
| instrument | mini tech pressure gauge | [link](https://www.scuba.com/dive-rite-mini-tech-pressure-gauge/p/div2762) |
| light | video diffuser primary light | [link](https://www.scuba.com/dive-rite-video-diffuser-primary-light/p/divlt6001) |
| mask | buff mask 10 pack | [link](https://www.scuba.com/dive-rite-buff-mask-10-pack/p/divbfmsk10) |
| mask | es125 mask | [link](https://www.scuba.com/dive-rite-es125-mask/p/divm125bk) |
| mask | es150 frameless mask | [link](https://www.scuba.com/dive-rite-es150-frameless-mask/p/dives150) |
| mask | es155 frameless mask | [link](https://www.scuba.com/dive-rite-es155-frameless-mask/p/divm155gr) |
| reel | 1 75 mm line spool | [link](https://www.scuba.com/dive-rite-1-75-mm-line-spool/p/div1751ks) |
| reel | cookie 30 ft line spool | [link](https://www.scuba.com/dive-rite-cookie-30-ft-line-spool/p/divsc) |
| reel | line arrow reels | [link](https://www.scuba.com/dive-rite-line-arrow-reels/p/div2015) |
| snorkel | flex snorkel | [link](https://www.scuba.com/dive-rite-flex-snorkel/p/divsnrklfbk) |
| weightPocket | 32 lbs 14 5 kg qb weight pocket | [link](https://www.scuba.com/dive-rite-32-lbs-14-5-kg-qb-weight-pocket/p/div3232) |
| weightPocket | 4 lbs 1 8 kg travel weight pocket locking slide | [link](https://www.scuba.com/dive-rite-4-lbs-1-8-kg-travel-weight-pocket-locking-slide/p/div3306) |
| weightPocket | weight pocket system 12 lbs 5 4 kg | [link](https://www.scuba.com/dive-rite-weight-pocket-system-12-lbs-5-4-kg/p/div3210) |

### Beuchat

| Type | Retailer's name | Product page |
|---|---|---|
| fins | mundial one freediving fins | [link](https://www.scuba.com/beuchat-mundial-one-freediving-fins/p/bchmo) |
| gloves | sirocco cut resistant gloves | [link](https://www.scuba.com/beuchat-sirocco-cut-resistant-gloves/p/bchsscrg) |
| hood | 5 mm bibbed hood | [link](https://www.scuba.com/beuchat-5-mm-men-bibbed-hood/p/bch5bhm) |
| mask | maxlux evo mask | [link](https://www.scuba.com/beuchat-maxlux-evo-mask/p/bchmem) |
| mask | maxlux s mask | [link](https://www.scuba.com/beuchat-maxlux-s-mask/p/bchmm) |
| mask | remora spearfishing freediving mask | [link](https://www.scuba.com/beuchat-remora-spearfishing-freediving-mask/p/bchrm) |
| mask | shark spearfishing freediving mask | [link](https://www.scuba.com/beuchat-shark-spearfishing-freediving-mask/p/bchsm) |
| snorkel | spy purge snorkel | [link](https://www.scuba.com/beuchat-spy-purge-snorkel/p/bchsps) |
| snorkel | spy snorkel | [link](https://www.scuba.com/beuchat-spy-snorkel/p/bchss) |
| vest | weight vest | [link](https://www.scuba.com/beuchat-weight-vest/p/bchwv) |
| wetsuit | 2 mm atoll back zip shorty | [link](https://www.scuba.com/beuchat-2-mm-atoll-men-back-zip-shorty/p/bch2asm) |
| wetsuit | 3 mm alzie full wetsuit | [link](https://www.scuba.com/beuchat-3-mm-alzie-women-full-wetsuit/p/bch3afww) |
| wetsuit | alzie 5 mm full wetsuit | [link](https://www.scuba.com/beuchat-alzie-women-5-mm-full-wetsuit/p/bch5afww) |

### Atomic Aquatics

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | bc1 bcd weight integrated | [link](https://www.scuba.com/atomic-aquatics-bc1-bcd-weight-integrated/p/atmbc1) |
| bcd | bc2 bcd | [link](https://www.scuba.com/atomic-aquatics-bc2-bcd/p/atmbc2) |
| fins | blade fins | [link](https://www.scuba.com/atomic-aquatics-blade-fins/p/atmfb) |
| fins | full foot split fins | [link](https://www.scuba.com/atomic-aquatics-full-foot-split-fins/p/atmff) |
| fins | split fins | [link](https://www.scuba.com/atomic-aquatics-split-fins/p/atmfs) |
| fins | x1 blade fin | [link](https://www.scuba.com/atomic-aquatics-x1-blade-fin/p/atmfx1) |
| mask | mask box | [link](https://www.scuba.com/atomic-aquatics-mask-box/p/atmmb) |
| mask | sub frame anti reflective mask | [link](https://www.scuba.com/atomic-aquatics-sub-frame-anti-reflective-mask/p/atmmsfa) |
| mask | sub frame mask | [link](https://www.scuba.com/atomic-aquatics-sub-frame-mask/p/atmmsf) |

### Fourth Element

| Type | Retailer's name | Product page |
|---|---|---|
| gloves | 5 mm hydrolock gloves | [link](https://www.scuba.com/fourth-element-5-mm-hydrolock-gloves/p/frtgl205) |
| hood | 3 mm hood | [link](https://www.scuba.com/fourth-element-3-mm-hood/p/frth3) |
| hood | 5 mm hood | [link](https://www.scuba.com/fourth-element-5-mm-hood/p/frth5) |
| hood | 7 mm coldwater bibbed hood | [link](https://www.scuba.com/fourth-element-7-mm-coldwater-bibbed-hood/p/frt7cb) |
| hood | 7 mm hood | [link](https://www.scuba.com/fourth-element-7-mm-hood/p/frth7) |
| socks | arctic x socks | [link](https://www.scuba.com/fourth-element-arctic-x-socks/p/frtaxs) |
| socks | xerotherm socks | [link](https://www.scuba.com/fourth-element-xerotherm-socks/p/frtxts) |
| vest | x core vest | [link](https://www.scuba.com/fourth-element-x-core-men-vest/p/frtxc) |
| wetsuit | 3 mm xenos shorty wetsuit | [link](https://www.scuba.com/fourth-element-3-mm-xenos-women-shorty-wetsuit/p/frtxw3s) |

### Oceanic

| Type | Retailer's name | Product page |
|---|---|---|
| bcd | biolite travel bcd | [link](https://www.scuba.com/oceanic-biolite-travel-bcd/p/ocnbl) |
| bcd | excursion bc | [link](https://www.scuba.com/oceanic-excursion-bc/p/ocnen) |
| fins | predator freediving fins | [link](https://www.scuba.com/oceanic-predator-freediving-fins/p/ocnpref) |
| housing | smart housing iphone 196 ft | [link](https://www.scuba.com/oceanic-smart-housing-iphone-196-ft/p/ocnshi) |
| instrument | console pressure gauge | [link](https://www.scuba.com/oceanic-console-pressure-gauge/p/ocncpg) |
| instrument | submersible pressure gauge | [link](https://www.scuba.com/oceanic-submersible-pressure-gauge/p/ocnspg) |
| snorkel | pocket snorkel | [link](https://www.scuba.com/oceanic-pocket-snorkel/p/ocnsp) |
| transmitter | transmitter | [link](https://www.scuba.com/oceanic-transmitter/p/ocnat1t) |
| weightPocket | pinch release weight pockets atmos ex100 | [link](https://www.scuba.com/oceanic-pinch-release-weight-pockets-atmos-ex100/p/ocnwpr) |

### Hollis

| Type | Retailer's name | Product page |
|---|---|---|
| firstStage | over pressure relief valve first stage | [link](https://www.scuba.com/hollis-over-pressure-relief-valve-first-stage/p/hlsopfs) |
| instrument | pressure gauge brass module | [link](https://www.scuba.com/hollis-pressure-gauge-brass-module/p/hlspgm) |
| mask | mask pocket | [link](https://www.scuba.com/hollis-mask-pocket/p/hlsmp) |
| reel | seeker reel | [link](https://www.scuba.com/hollis-seeker-reel/p/hlssr) |
| smb | signal marker buoy smb | [link](https://www.scuba.com/hollis-signal-marker-buoy-smb/p/hlsmb) |
| tank | single cylinder mounting plate bolts | [link](https://www.scuba.com/hollis-single-cylinder-mounting-plate-bolts/p/hlssta) |
| wing | dt wings | [link](https://www.scuba.com/hollis-dt-wings/p/hlsdtw) |
| wing | st wings | [link](https://www.scuba.com/hollis-st-wings/p/hlsstw) |

### BARE

| Type | Retailer's name | Product page |
|---|---|---|
| boots | 3 mm feet low boots | [link](https://www.scuba.com/bare-3-mm-feet-low-boots/p/bre3bf) |
| boots | polar stretch mid layer boot liner | [link](https://www.scuba.com/bare-polar-stretch-mid-layer-boot-liner/p/brebb) |
| drysuit | dry suit gaitor system | [link](https://www.scuba.com/bare-dry-suit-gaitor-system/p/bredgs) |
| socks | exowear socks 2 mm | [link](https://www.scuba.com/bare-exowear-socks-2-mm/p/brees) |
| wetsuit | 3 2 mm nixie ultra full wetsuit | [link](https://www.scuba.com/bare-3-2-mm-nixie-ultra-women-full-wetsuit/p/bre3nuf) |
| wetsuit | 5 mm nixie ultra full wetsuit | [link](https://www.scuba.com/bare-5-mm-nixie-ultra-women-full-wetsuit/p/bre5nuf) |
| wetsuit | 7 mm nixie ultra full wetsuit | [link](https://www.scuba.com/bare-7-mm-nixie-ultra-women-full-wetsuit/p/bre7nuf) |

### DUI

| Type | Retailer's name | Product page |
|---|---|---|
| drysuit | cf200se drysuit | [link](https://www.scuba.com/dui-cf200se-men-drysuit/p/duicf200sem) |
| drysuit | clx 450 classic drysuit | [link](https://www.scuba.com/dui-clx-450-classic-women-drysuit/p/duic450w) |
| hood | 11 mm ultra bibbed hood | [link](https://www.scuba.com/dui-11-mm-ultra-bibbed-hood/p/duiu11bh) |
| hood | 7 mm ultra bibbed hood | [link](https://www.scuba.com/dui-7-mm-ultra-bibbed-hood/p/duiu7bh) |
| socks | duotherm ii 300 mid layer socks | [link](https://www.scuba.com/dui-duotherm-ii-300-mid-layer-socks/p/dui720) |
| wetsuit | duotherm ii 150 mid layer jumpsuit | [link](https://www.scuba.com/dui-duotherm-ii-150-mid-layer-jumpsuit/p/duid150j) |
| wetsuit | xm450 jumpsuit | [link](https://www.scuba.com/dui-xm450-jumpsuit/p/duixm450) |

### Kraken Sports

| Type | Retailer's name | Product page |
|---|---|---|
| light | 1000 lumens dive light | [link](https://www.scuba.com/kraken-1000-lumens-dive-light/p/krknr1) |
| light | 1800 lumens dive light | [link](https://www.scuba.com/kraken-1800-lumens-dive-light/p/krkldllpp) |
| light | 2500 lumens dive light | [link](https://www.scuba.com/kraken-2500-lumens-dive-light/p/krk2500dlsl) |
| light | 4000 lumens canister dive light | [link](https://www.scuba.com/kraken-4000-lumens-canister-dive-light/p/krk4000ex) |
| light | 800 lumens dive light | [link](https://www.scuba.com/kraken-800-lumens-dive-light/p/krknr650) |
| light | lep01 2500 lumens dive light | [link](https://www.scuba.com/kraken-lep01-2500-lumens-dive-light/p/krklep01) |
| light | zoomable 1800 lumens dive light | [link](https://www.scuba.com/kraken-zoomable-1800-lumens-dive-light/p/krknr1800z) |

### Waterproof

| Type | Retailer's name | Product page |
|---|---|---|
| drysuit | d3 dry suit | [link](https://www.scuba.com/waterproof-d3-women-dry-suit/p/wpgd3wd) |
| drysuit | dry suit multi tool | [link](https://www.scuba.com/waterproof-dry-suit-multi-tool/p/wpgdsmt) |
| gloves | dry gloves liner | [link](https://www.scuba.com/waterproof-dry-gloves-liner/p/wpgdg) |
| gloves | ultima dry glove ring system | [link](https://www.scuba.com/waterproof-ultima-dry-glove-ring-system/p/wpgudgr) |
| vest | 5 mm 01 hooded vest | [link](https://www.scuba.com/waterproof-5-mm-01-women-hooded-vest/p/wpg5hvw) |
| wetsuit | 2 5 mm w30 shorty wetsuit | [link](https://www.scuba.com/waterproof-2-5-mm-w30-women-shorty-wetsuit-open-box/p/wpgsdn7mob) |
| wetsuit | 3 5 mm tropic full wetsuit | [link](https://www.scuba.com/waterproof-3-5-mm-tropic-men-full-wetsuit/p/wpgw35m) |

### Divevolk

| Type | Retailer's name | Product page |
|---|---|---|
| housing | seatouch 4 max underwater smartphone housing | [link](https://www.scuba.com/divevolk-seatouch-4-max-underwater-smartphone-housing/p/dvks4sh) |
| housing | underwater external shutter seatouch 4 max housing | [link](https://www.scuba.com/divevolk-underwater-external-shutter-seatouch-4-max-housing/p/dvkuwextshtr) |
| lens | dome lens wide angle fisheye | [link](https://www.scuba.com/divevolk-dome-lens-wide-angle-fisheye/p/dvkdl) |
| lens | multifunctional lens pocket | [link](https://www.scuba.com/divevolk-multifunctional-lens-pocket/p/dvklenpocket) |
| transmitter | sealink underwater wifi transmitter | [link](https://www.scuba.com/divevolk-sealink-underwater-wifi-transmitter/p/dvksct) |

### OMS

| Type | Retailer's name | Product page |
|---|---|---|
| drysuit | dui yukon ii dry suit | [link](https://www.scuba.com/oms-dui-yukon-ii-men-dry-suit/p/duidsym) |
| reel | smart stream reel | [link](https://www.scuba.com/oms-smart-stream-reel/p/omsssr) |
| smb | surface marker buoy 6 ft 183 cm open bottom | [link](https://www.scuba.com/oms-surface-marker-buoy-6-ft-183-cm-open-bottom/p/omssmb6ob) |
| smb | surface marker buoy closed bottom | [link](https://www.scuba.com/oms-surface-marker-buoy-closed-bottom/p/omssmb) |
| weightPocket | trim weight pocket 4 lbs 1 8 kg | [link](https://www.scuba.com/oms-trim-weight-pocket-4-lbs-1-8-kg/p/omscwp4) |

### OrcaTorch

| Type | Retailer's name | Product page |
|---|---|---|
| light | flexdive 8000 lumens canister light | [link](https://www.scuba.com/orcatorch-flexdive-8000-lumens-canister-light/p/blrf8lcl) |
| light | flexdive 8000 lumens dive light | [link](https://www.scuba.com/orcatorch-flexdive-8000-lumens-dive-light/p/blrf8ldl) |
| light | flexdive light head | [link](https://www.scuba.com/orcatorch-flexdive-light-head/p/blrfhl) |
| light | torpedo signal lights | [link](https://www.scuba.com/orcatorch-torpedo-signal-lights/p/blrott) |
| videoLight | flexdive 8000 lumens video light | [link](https://www.scuba.com/orcatorch-flexdive-8000-lumens-video-light/p/blrf8lvl) |

### Apeks

| Type | Retailer's name | Product page |
|---|---|---|
| harness | one piece webbed harness | [link](https://www.scuba.com/apeks-one-piece-webbed-harness/p/apxopwh) |
| regulator | atx diving regulator yoke | [link](https://www.scuba.com/apeks-atx-diving-regulator-yoke/p/apxary) |
| secondStage | egress octopus | [link](https://www.scuba.com/apeks-egress-octopus/p/apxeo) |
| transmitter | wireless transmitter | [link](https://www.scuba.com/apeks-wireless-transmitter-open-box/p/apxt2ckob) |

### Catalina Cylinders

| Type | Retailer's name | Product page |
|---|---|---|
| tank | 100 cubic aluminum tank pro valve | [link](https://www.scuba.com/catalina-100-cubic-aluminum-tank-pro-valve/p/aquta1) |
| tank | 53 cubic foot aluminum tank pro valve | [link](https://www.scuba.com/catalina-53-cubic-foot-aluminum-tank-pro-valve/p/aquta53br) |
| tank | 63 cubic foot aluminum tank pro valve | [link](https://www.scuba.com/catalina-63-cubic-foot-aluminum-tank-pro-valve/p/aquta63) |
| tank | 80 cubic foot aluminum tank pro valve | [link](https://www.scuba.com/catalina-80-cubic-foot-aluminum-tank-pro-valve/p/aqutan) |

### Poseidon

| Type | Retailer's name | Product page |
|---|---|---|
| boots | one shoe dive boot | [link](https://www.scuba.com/poseidon-one-shoe-dive-boot-women/p/pososhw) |
| mask | line mask 1 window | [link](https://www.scuba.com/poseidon-line-mask-1-window/p/posblm) |
| mask | threedee mask | [link](https://www.scuba.com/poseidon-threedee-mask/p/posm3d) |

### XDEEP

| Type | Retailer's name | Product page |
|---|---|---|
| backplate | classic aluminum backplate | [link](https://www.scuba.com/xdeep-classic-aluminum-backplate/p/xdcsbal) |
| mask | radical scuba diving mask | [link](https://www.scuba.com/xdeep-radical-scuba-diving-mask/p/xdrm) |

### Garmin

| Type | Retailer's name | Product page |
|---|---|---|
| computer | descent x10 dive computer | [link](https://www.scuba.com/garmin-descent-x10-dive-computer/p/grmdx10) |

### Shearwater

| Type | Retailer's name | Product page |
|---|---|---|
| instrument | peregrine tx console complete psi | [link](https://www.scuba.com/shearwater-peregrine-tx-console-complete-psi/p/swtpdctxcn) |
