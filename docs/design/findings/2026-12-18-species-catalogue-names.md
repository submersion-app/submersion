# Species catalogue names against GBIF, iNaturalist and Wikidata

Issue: #5881. Date: 2026-12-18 (rerun 2026-12-19 after review fixes).

## What was checked

The built-in catalogue (`assets/data/species.json`, 684 species) has one English name per species. Its names in the other app languages live in the ARB files under `species_<id without the sp_ prefix>_name` and were translated from the English. This check compares each of them with vernacular names from GBIF and iNaturalist, picking one name per language with the selection rule of the species pack (`names.py` of submersion-app/species-pack), plus the script, Traditional Chinese, separator and English-equal checks described below, which the pack does not have yet. Wikidata is read as a third, independent source to grade how far a suggestion can be trusted.

The check is repeatable: `scripts/datasets/species_names/check_catalogue_names.py --out <dir>` (cached responses make a re-run cheap; tests in `check_catalogue_names_test.py`). No ARB file was changed.

## Method

1. Each species is looked up by scientific name with GBIF `/species/match?name=...&strict=true&rank=SPECIES&verbose=true`. Only an EXACT match at species rank counts, with status ACCEPTED or DOUBTFUL (the matched species is read) or SYNONYM (the accepted species is read; 24 species, listed below). When GBIF stops at a higher rank because several authors' usages of the name compete (as for *Elodea canadensis*), the single exact, accepted species among its alternatives is taken. Anything else is `no_gbif_match`; fuzzy matches are not taken.
2. All GBIF vernacular names of the species are fetched, and iNaturalist's names through `/v1/taxa?q=<scientific name>&rank=species&all_names=true` (exact name match, about one request a second). For a synonym iNaturalist is asked for the accepted name first and, when it has no taxon of that name, for the catalogue's own name, under which it may still file the species.
3. Names equal to the English or the scientific name are dropped before choosing, per language, except the current name itself: "Orca" or "Zander" is the real name in several languages, so a source that lists it for that language confirms it.
4. One name per language: iNaturalist's preferred name when GBIF lists it too; otherwise the name the most GBIF datasets list, ties to WoRMS, then Catalogue of Life, then alphabetical; otherwise iNaturalist's alone. Of a list only the first name counts (comma, semicolon, and the CJK and Arabic commas and semicolons separate), without a trailing alternate in parentheses, with its first letter upper-cased.
5. Script: for Arabic, Hebrew, Japanese and Chinese a source name needs at least one character of that script, so romanised names that GBIF and iNaturalist file under those languages ("Hamour", "Karish anak") are dropped. Chinese: the app's Chinese is Simplified, but many GBIF datasets are Traditional. GBIF names with Traditional-only characters are dropped before the pick (a heuristic: a character Big5 encodes and GB2312 does not, apart from an allowlist of rare characters Simplified uses too, such as 魟 and 躄). iNaturalist's `zh-CN` is Simplified already.
6. Status per species and language: `same` (source equals the current name, case ignored), `differs` (source has a name and it differs), `no_source` (source has none; the current name stays), `no_gbif_match` (no species match, nothing was looked up).
7. Wikidata: the taxon item is found by its taxon name (P225), using the accepted name and, for a synonym, the catalogue's name too, through the SPARQL endpoint (50 names per request, cached). Per language the item's label (`rdfs:label`) and its "taxon common name" values (P1843) are read, with the same script rule as above. A label equal to the scientific or English name is ignored, unless it is the current name. For Chinese only `zh-hans`, `zh-cn`, `zh-sg` and plain `zh` count (plain `zh` goes through the same Traditional filter); `zh-hant`, `zh-tw` and `zh-hk` are ignored.
8. Flags on the current name (CSV column `flags`): `current_script` (not in the locale's script), `current_traditional` (Traditional-only characters in Chinese), `accent_only` (the suggestion differs only in accents).

### Confidence tiers

Each `differs` row gets a tier from three sources that are read separately: (a) iNaturalist's preferred name, (b) GBIF names from curated checklists only (a source containing "World Register of Marine Species" or "Catalogue of Life"), (c) Wikidata's label or P1843 names. A source confirms the suggestion when it lists the same name, compared case-insensitively after the usual normalisation. The CSV column `sources` lists which of `inat`, `gbif_curated`, `wikidata` confirm it.

- `high`: at least two sources confirm the suggestion, no source confirms the current name, and the two differ in more than accents. A candidate for an automatic correction.
- `review`: everything else, that is fewer than two confirming sources, a source that backs the current name (the sources disagree), or a difference in accents only (often a source that drops accents, or a regional spelling).
- `same`, `no_source` and `no_gbif_match` rows have no tier.

Note that (a) and (b) are not fully independent: the suggestion is picked from them in the first place, and iNaturalist and GBIF share some name sources. Wikidata is the only source outside that pick. Across all languages 896 of the 1,510 `high` rows (59 %) rest on `inat+gbif_curated` alone; 614 have Wikidata among their confirming sources.

Languages: ar, de, es, fr, he, hu, it, ja, nl, pt, zh.

## Results

| Locale | same | differs: high | differs: review | no_source | no_gbif_match |
| --- | ---: | ---: | ---: | ---: | ---: |
| ar | 68 | 85 | 45 | 477 | 9 |
| de | 309 | 139 | 93 | 134 | 9 |
| es | 227 | 172 | 116 | 160 | 9 |
| fr | 265 | 202 | 114 | 94 | 9 |
| he | 51 | 120 | 28 | 476 | 9 |
| hu | 138 | 71 | 2 | 464 | 9 |
| it | 216 | 157 | 82 | 220 | 9 |
| ja | 320 | 132 | 32 | 191 | 9 |
| nl | 227 | 114 | 35 | 299 | 9 |
| pt | 227 | 200 | 95 | 153 | 9 |
| zh | 260 | 118 | 177 | 120 | 9 |

The per-species rows are in `species-catalogue-names/<locale>.csv` (id, scientificName, englishName, currentName, sourceName, status, confidence, sources, flags).

### Flags

| Locale | current_script | current_traditional | accent_only |
| --- | ---: | ---: | ---: |
| ar | 1 | 0 | 2 |
| de | 0 | 0 | 0 |
| es | 0 | 0 | 4 |
| fr | 0 | 0 | 3 |
| he | 0 | 0 | 0 |
| hu | 0 | 0 | 0 |
| it | 0 | 0 | 0 |
| ja | 0 | 0 | 0 |
| nl | 0 | 0 | 0 |
| pt | 0 | 0 | 4 |
| zh | 0 | 2 | 0 |

Current names flagged as out of script or Traditional (the ARB value itself needs a look):

| locale | id | current | flag |
| --- | --- | --- | --- |
| ar | sp_marbled_lungfish | Samak el teen | current_script |
| zh | sp_mexican_tetra | 墨西哥麗脂鯉 | current_traditional |
| zh | sp_north_american_beaver | 北美河貍 | current_traditional |

## Limitations

- A `high` row is a strong lead, a `review` row a weak one; neither is applied without a look. A `differs` row is a lead, not a correction. GBIF vernacular names can be regional, outdated, a name for a whole genus or group, or simply wrong; the current name may be the better one.
- A source name can differ only in wording or spelling (for example a regional variant, a hyphen or a different word order) while meaning the same animal. Accent-only differences are never `high`; other spelling variants can be.
- `same` does not mean the most common name. *Octopus vulgaris* shows that the source can agree with a translation that looks literal ("Gewöhnlicher Krake").
- `no_source` is the largest group for several languages: the catalogue's translation is then the only name available and stays unverified.
- Scientific names that GBIF treats as synonyms were read through the accepted species. Names of a different taxonomic concept may then be suggested, and GBIF's backbone sometimes lags the current name (the catalogue's may be the valid one).
- The Traditional/Simplified filter for Chinese is a heuristic. A Traditional name made only of characters both scripts share passes it, and a rare character Simplified also uses but the allowlist lacks can drop a Simplified name.
- The script rule only asks for one character of the script, so a name mixing a romanisation with native script passes.
- Species whose scientific name has no exact species match are not checked at all.
- Wikidata labels are community-edited and sometimes a plain translation of the English name, so a label can repeat a wrong catalogue name; P1843 values are sparse and often missing for the less common species and languages. Agreement of two sources is therefore evidence, not proof, and the sources are partly dependent (see the tiers).
- Capitalisation of a source name is kept as listed apart from the first letter, so a suggestion can have odd capitals (for example "Poisson Loup à Ocelles").

## Follow-up corrections

The `differs` rows were then checked against sources outside the GBIF and iNaturalist pick, and a name was corrected only where two of them agree on it:

- German (#5885): German Wikipedia article title and Meerwasser-Lexikon.
- Dutch, Japanese and French (#5937): the Wikipedia article title in that language, and the Nederlands Soortenregister or Observation.org (Dutch), WoRMS (Japanese) or DORIS (French).

The per-row results of the Dutch, Japanese and French checks, including the rows that were not changed, are in `species-catalogue-names/<locale>-review.csv`. Columns: id, scientificName, currentName, sourceName, wikiTitle, wikiUrl, secondSource, secondName, secondUrl, fishbase (cross-check only), newName (set only where the name was changed), decision, evidence. Decisions: `take_suggestion` and `other` (changed, to the suggested name or to another name both sources agree on), `keep` (the sources confirm the current name), `single_source`, `conflict`, `no_evidence`, `group_name`, `unverified_lead` (Wikipedia article that does not name the species) and `excluded` (met the rule but was left out by hand; the PR says why). These rows are the starting point for a review by someone who knows the language.

## Species with no exact GBIF species match (9)

7 of them have a fuzzy match: GBIF suggests a close name, often a different spelling (a gender ending or a doubled letter), sometimes a name GBIF's backbone has not updated. They are not taken automatically; each needs a look at whether the catalogue's spelling or GBIF's is current.

| id | scientific name | GBIF matchType | status | GBIF suggests |
| --- | --- | --- | --- | --- |
| sp_candy_crab | Hoplophrys oatesi | FUZZY | ACCEPTED | Hoplophrys oatesii |
| sp_caribbean_reef_shark | Carcharhinus perezi | FUZZY | ACCEPTED | Carcharhinus perezii |
| sp_clown_nudibranch | Ceratosoma amoena | FUZZY | ACCEPTED | Ceratosoma amoenum |
| sp_flame_angelfish | Centropyge loricula | FUZZY | ACCEPTED | Centropyge loriculus |
| sp_largemouth_bass | Micropterus nigricans | NONE | - | - |
| sp_red_eared_slider | Trachemys scripta elegans | NONE | - | - |
| sp_red_knob_starfish | Protoreaster linckii | FUZZY | ACCEPTED | Protoreaster lincki |
| sp_spider_crab | Cyclocoeloma tuberculata | FUZZY | ACCEPTED | Cyclocoeloma tuberculatum |
| sp_zebra_shark | Stegostoma tigrinum | FUZZY | SYNONYM | Stegostoma fasciatum |

## Synonym matches (24)

The names of the accepted species are read (iNaturalist and Wikidata are asked for the catalogue's name too).

| id | catalogue scientific name | accepted species |
| --- | --- | --- |
| sp_atlantic_torpedo_ray | Torpedo nobiliana | Tetronarce nobiliana |
| sp_bar_jack | Carangoides ruber | Caranx ruber |
| sp_blue_pseudoceros_flatworm | Pseudoceros bifurcus | Pseudoceros liparus |
| sp_broadclub_cuttlefish | Sepia latimanus | Ascarosepion latimanus |
| sp_cabbage_coral | Turbinaria peltata | Duncanopsammia peltata |
| sp_channel_clinging_crab | Mithrax spinosissimus | Maguimithrax spinosissimus |
| sp_dottyback_royal | Pseudochromis paccagnellae | Pictichromis paccagnellae |
| sp_feather_star | Oxycomanthus bennetti | Anneissia bennetti |
| sp_flabellina_exoptata | Flabellina exoptata | Coryphellina exoptata |
| sp_flamboyant_cuttlefish | Metasepia pfefferi | Ascarosepion pfefferi |
| sp_freshwater_crocodile | Crocodylus johnstoni | Crocodylus johnsoni |
| sp_frogspawn_coral | Euphyllia divisa | Fimbriaphyllia divisa |
| sp_giant_cuttlefish | Sepia apama | Ascarosepion apama |
| sp_hammer_coral | Euphyllia ancora | Fimbriaphyllia ancora |
| sp_long_tentacle_anemone | Macrodactyla doreensis | Condylactis doreensis |
| sp_magnificent_sea_anemone | Heteractis magnifica | Radianthus magnifica |
| sp_mantis_shrimp_lysiosquilla | Lysiosquillina maculata | Lysiosquilla maculata |
| sp_pharaoh_cuttlefish | Sepia pharaonis | Acanthosepion pharaonis |
| sp_ringed_pipefish | Doryrhamphus dactyliophorus | Dunckerocampus dactyliophorus |
| sp_risbecia_tryoni | Risbecia tryoni | Hypselodoris tryoni |
| sp_round_stingray | Urobatis halleri | Urolophus halleri |
| sp_sand_anemone | Heteractis malu | Radianthus malu |
| sp_sea_plume | Pseudopterogorgia americana | Antillogorgia americana |
| sp_thorny_oyster | Spondylus varians | Spondylus varius |

## German: all 232 rows with a different source name

| id | scientific name | current | suggested | confidence | sources |
| --- | --- | --- | --- | --- | --- |
| sp_amazon_river_dolphin | Inia geoffrensis | Amazonasdelfin | Amazonas-Delphin | review | gbif_curated |
| sp_arabian_angelfish | Pomacanthus asfur | Arabischer Kaiserfisch | Halbmond-Kaiserfisch | high | inat+gbif_curated |
| sp_arapaima | Arapaima gigas | Pirarucu | Piracurù | review | inat |
| sp_arc_eye_hawkfish | Paracirrhites arcatus | Bogenaugen-Büschelbarsch | Monokel-Korallenwächter | high | inat+gbif_curated+wikidata |
| sp_arrow_crab | Stenorhynchus seticornis | Pfeilkrabbe | Karibische Spinnenkrabbe | high | inat+gbif_curated |
| sp_banded_butterflyfish | Chaetodon striatus | Gebänderter Falterfisch | Gestreifter Falterfisch | high | inat+gbif_curated+wikidata |
| sp_banded_sea_krait | Laticauda colubrina | Gebänderter Plattschwanz | Nattern-Plattschwanz | high | inat+gbif_curated+wikidata |
| sp_bar_jack | Carangoides ruber | Blaustreifen-Stachelmakrele | Seitenstreifen-Stachelmakrele | high | inat+gbif_curated |
| sp_barrel_sponge | Xestospongia muta | Riesen-Fassschwamm | Gigantischer Tonnenschwamm | review | gbif_curated |
| sp_basket_star | Astroboa nuda | Gorgonenhaupt | Nacktes Gorgonenhaupt | high | inat+gbif_curated |
| sp_bat_ray | Myliobatis californica | Fledermausrochen | Kalifornischer Adlerrochen | high | inat+wikidata |
| sp_batfish_pinnatus | Platax pinnatus | Rotsaum-Fledermausfisch | Spitzkopf-Fledermausfisch | high | inat+gbif_curated+wikidata |
| sp_beaded_sea_anemone | Heteractis aurora | Perlen-Seeanemone | Glasperlenanemone | high | inat+gbif_curated |
| sp_bigeye | Heteropriacanthus cruentatus | Glasaugenbarsch | Glasauge | review | gbif_curated |
| sp_bigeye_trevally | Caranx sexfasciatus | Großaugen-Stachelmakrele | Großaugen-Makrele | high | inat+gbif_curated |
| sp_bird_wrasse | Gomphosus varius | Vogel-Lippfisch | Grüner Vogel-Lippfisch | high | inat+gbif_curated |
| sp_black_piranha | Serrasalmus rhombeus | Schwarzer Piranha | Roter Piranha | review | inat+gbif_curated |
| sp_blackfin_barracuda | Sphyraena qenie | Schwarzflossen-Barrakuda | Dunkelflossen-Barrakuda | high | inat+gbif_curated |
| sp_blacktip_shark | Carcharhinus limbatus | Schwarzspitzenhai | Kleiner Schwarzspitzenhai | review | inat+gbif_curated+wikidata |
| sp_blue_blubber_jellyfish | Catostylus mosaicus | Blaue Blubberqualle | Kreuzqualle | high | inat+gbif_curated |
| sp_blue_button | Porpita porpita | Blauer Knopf | Blauknopf | high | inat+gbif_curated |
| sp_blue_coral | Heliopora coerulea | Blaue Koralle | Blaue Feuerkoralle | review | gbif_curated |
| sp_blue_groper | Achoerodus viridis | Blauer Riesenlippfisch | Östlicher Riesenlippfisch | high | inat+gbif_curated |
| sp_blue_ringed_angelfish | Pomacanthus annularis | Blauring-Kaiserfisch | Ringkaiserfisch | high | inat+gbif_curated+wikidata |
| sp_blue_ringed_octopus | Hapalochlaena lunulata | Blaugeringelter Krake | Großer Blaugeringelter Krake | high | inat+gbif_curated |
| sp_blue_sea_star | Linckia multifora | Vielfarbiger Seestern | Kometenstern | high | inat+gbif_curated+wikidata |
| sp_blue_spotted_crab | Portunus pelagicus | Blaupunkt-Schwimmkrabbe | Große Pazifische Schwimmkrabbe | high | inat+gbif_curated |
| sp_blue_spotted_stingray | Neotrygon kuhlii | Blaupunkt-Stechrochen | Grauer Stechrochen | high | inat+gbif_curated |
| sp_blue_striped_grunt | Haemulon sciurus | Blaustreifen-Grunzer | Blaustreifen-Grunzerfisch | high | inat+gbif_curated |
| sp_bluefin_trevally | Caranx melampygus | Blaupunkt-Stachelmakrele | Blauflossen-Makrele | high | inat+gbif_curated |
| sp_bluehead_wrasse | Thalassoma bifasciatum | Blaukopf-Lippfisch | Blaukopf-Junker | high | inat+gbif_curated |
| sp_bobbit_worm | Eunice aphroditois | Bobbit-Wurm | Wunderwurm | review | gbif_curated |
| sp_boring_clam | Tridacna crocea | Bohrmuschel | Eingewachsene Riesenmuschel | high | inat+gbif_curated |
| sp_brain_coral | Diploria labyrinthiformis | Hirnkoralle | Feine Atlantische Hirnkoralle | review | gbif_curated |
| sp_broadclub_cuttlefish | Sepia latimanus | Breitkeulen-Sepia | Breitarm-Sepia | high | inat+gbif_curated+wikidata |
| sp_bull_kelp | Nereocystis luetkeana | Riesenblasentang | Bullentang | review | inat |
| sp_cauliflower_coral | Pocillopora damicornis | Blumenkohlkoralle | Himbeer-Koralle | high | inat+gbif_curated |
| sp_chambered_nautilus | Nautilus pompilius | Perlboot | Gemeines Perlboot | high | inat+gbif_curated+wikidata |
| sp_channel_clinging_crab | Mithrax spinosissimus | Karibische Riesenspinnenkrabbe | Stachelige Seespinne | review | gbif_curated |
| sp_checkerboard_wrasse | Halichoeres hortulanus | Schachbrett-Lippfisch | Schachbrett-Junker | high | inat+gbif_curated |
| sp_chocolate_chip_starfish | Protoreaster nodosus | Knotenseestern | Knotiger Walzen-Seestern | high | inat+gbif_curated |
| sp_christmas_tree_worm | Spirobranchus giganteus | Weihnachtsbaumwurm | Bunter Spiralröhrenwurm | review | inat+gbif_curated |
| sp_chromis_viridis | Chromis viridis | Blaugrüner Riffbarsch | Grünes Schwalbenschwänzchen | high | inat+gbif_curated+wikidata |
| sp_citron_goby | Gobiodon citrinus | Zitronen-Korallengrundel | Zitronen-Grundel | high | inat+gbif_curated |
| sp_cleaner_shrimp | Lysmata amboinensis | Weißband-Putzergarnele | Indopazifische Weißband-Putzergarnele | review | inat+gbif_curated+wikidata |
| sp_clown_filefish | Oxymonacanthus longirostris | Orangepunkt-Feilenfisch | Palettenfeilenfisch | review | inat+gbif_curated |
| sp_clown_triggerfish | Balistoides conspicillum | Leoparden-Drückerfisch | Leopard-Drückerfisch | high | inat+gbif_curated+wikidata |
| sp_collector_urchin | Tripneustes gratilla | Sammler-Seeigel | Gift-Seeigel | review | gbif_curated |
| sp_comb_jelly | Pleurobrachia bachei | Seestachelbeere | Pazifische Seestachelbeere | review | gbif_curated |
| sp_common_cuttlefish | Sepia officinalis | Gemeine Sepia | Gewöhnlicher Tintenfisch | review | inat+gbif_curated+wikidata |
| sp_common_eagle_ray | Myliobatis aquila | Gemeiner Adlerrochen | Gewöhnlicher Adlerrochen | high | inat+gbif_curated+wikidata |
| sp_common_lionfish | Pterois volitans | Rotfeuerfisch | Pazifischer Rotfeuerfisch | high | inat+gbif_curated+wikidata |
| sp_condylactis_anemone | Condylactis gigantea | Karibische Riesenanemone | Karibische Goldrose | high | gbif_curated+wikidata |
| sp_convict_tang | Acanthurus triostegus | Sträflings-Doktorfisch | Gitter-Doktorfisch | review | inat+gbif_curated |
| sp_copper_rockfish | Sebastes caurinus | Kupfer-Rotbarsch | Kupferfelsenbarsch | review | inat |
| sp_coral_trout | Plectropomus leopardus | Forellen-Zackenbarsch | Leopard-Forellenbarsch | high | inat+gbif_curated |
| sp_cowfish | Lactoria cornuta | Langhorn-Kuhfisch | Gehörnter Kuhkofferfisch | review | inat |
| sp_cownose_ray | Rhinoptera bonasus | Kuhnasenrochen | Atlantischer Kuhnasenrochen | high | inat+gbif_curated |
| sp_cowtail_stingray | Pastinachus ater | Kuhschwanz-Stechrochen | Breiter Federschwanzrochen | high | inat+gbif_curated |
| sp_crocodilefish | Cymbacephalus beauforti | Krokodilfisch | Braunkopf-Plattkopf | high | inat+gbif_curated+wikidata |
| sp_cup_coral | Tubastraea coccinea | Orange Kelchkoralle | Goldene Kelchkoralle | high | inat+gbif_curated |
| sp_cushion_star | Culcita novaeguineae | Kissenseestern | Großer Kissenstern | high | inat+gbif_curated+wikidata |
| sp_day_octopus | Octopus cyanea | Tagkrake | Großer Blauer Krake | high | inat+gbif_curated+wikidata |
| sp_devil_ray | Mobula mobular | Riesenteufelsrochen | Ostatlantischer Teufelsrochen | high | inat+gbif_curated |
| sp_devil_scorpionfish | Scorpaenopsis diabolus | Teufels-Drachenkopf | Buckel-Drachenkopf | high | inat+wikidata |
| sp_divided_flatworm | Pseudoceros dimidiatus | Geteilter Plattwurm | Symmetrischer Strudelwurm | review | gbif_curated |
| sp_doctorfish | Acanthurus chirurgus | Karibischer Doktorfisch | Streifen-Doktorfisch | high | inat+gbif_curated |
| sp_dogtooth_tuna | Gymnosarda unicolor | Hundszahn-Thunfisch | Einfarben-Thun | high | inat+gbif_curated+wikidata |
| sp_dottyback_orchid | Pseudochromis fridmani | Orchideen-Zwergbarsch | König Salomonfisch | high | inat+gbif_curated |
| sp_dottyback_royal | Pseudochromis paccagnellae | Königs-Zwergbarsch | Nymphen-Zwergbarsch | high | inat+wikidata |
| sp_dugong | Dugong dugon | Dugong | Gabelschwanzseekuh | review | inat+gbif_curated+wikidata |
| sp_dulse | Palmaria palmata | Lappentang | Roter Lappentang | review | inat |
| sp_eelgrass | Zostera marina | Gemeines Seegras | Gewöhnliches Seegras | review | inat+gbif_curated+wikidata |
| sp_emperor_shrimp | Periclimenes imperator | Kaisergarnele | Imperator-Garnele | review | gbif_curated |
| sp_epaulette_shark | Hemiscyllium ocellatum | Epaulettenhai | Schwarzfleckiger Bambushai | review | inat+gbif_curated |
| sp_filefish_scrawled | Aluterus scriptus | Gekritzelter Feilenfisch | Schrift-Feilenfisch | high | inat+wikidata |
| sp_finger_coral | Porites porites | Fingerkoralle | Fingerförmige Porenkoralle | review | gbif_curated |
| sp_fire_coral | Millepora dichotoma | Feuerkoralle | Netz-Feuerkoralle | high | inat+gbif_curated |
| sp_fire_goby | Nemateleotris magnifica | Feuergrundel | Pracht-Flügelgrundel | review | inat |
| sp_fire_worm | Hermodice carunculata | Bärtiger Feuerwurm | Bart-Feuerborstenwurm | high | inat+gbif_curated+wikidata |
| sp_flamboyant_cuttlefish | Metasepia pfefferi | Pfeffers Prachtsepia | Prachtsepia | high | inat+gbif_curated+wikidata |
| sp_flatback_sea_turtle | Natator depressus | Australische Plattrückenschildkröte | Wallriffschildkröte | high | inat+gbif_curated+wikidata |
| sp_flower_pot_coral | Goniopora lobata | Blumentopfkoralle | Margeritenkoralle | high | inat+gbif_curated |
| sp_french_grunt | Haemulon flavolineatum | Franzosen-Grunzer | Französischer Grunzer | high | inat+gbif_curated+wikidata |
| sp_freshwater_crocodile | Crocodylus johnstoni | Australien-Krokodil | Australisches Süßwasserkrokodil | review | gbif_curated |
| sp_fromia_starfish | Fromia monilis | Eleganter Seestern | Perlenseestern | high | inat+gbif_curated |
| sp_fusilier_bluestreak | Pterocaesio tile | Blaustreifen-Füsilier | Neon-Füsilier | high | inat+gbif_curated |
| sp_garibaldi | Hypsypops rubicundus | Garibaldi | Garibaldifisch | high | inat+wikidata |
| sp_giant_carpet_anemone | Stichodactyla gigantea | Riesen-Teppichanemone | Riesenanemone | high | inat+gbif_curated+wikidata |
| sp_giant_clam | Tridacna gigas | Riesenmuschel | Große Riesenmuschel | high | inat+gbif_curated |
| sp_giant_freshwater_prawn | Macrobrachium rosenbergii | Riesensüßwassergarnele | Hummerkrabbe | review | gbif_curated |
| sp_giant_grouper | Epinephelus lanceolatus | Riesenzackenbarsch | Riesen-Zackenbarsch | review | inat+gbif_curated |
| sp_giant_guitarfish | Rhynchobatus djiddensis | Riesen-Geigenrochen | Großer Geigenrochen | high | inat+wikidata |
| sp_giant_pacific_octopus | Enteroctopus dofleini | Riesenkrake | Pazifischer Riesenkrake | high | inat+gbif_curated+wikidata |
| sp_giant_sea_bass | Stereolepis gigas | Kalifornischer Riesenbarsch | Kalifornischer Judenfisch | high | gbif_curated+wikidata |
| sp_giant_trevally | Caranx ignobilis | Riesen-Stachelmakrele | Dickkopf-Makrele | high | inat+gbif_curated |
| sp_glass_sponge | Euplectella aspergillum | Venuskörbchen | Gießkannenschwamm | high | gbif_curated+wikidata |
| sp_golden_mahseer | Tor putitora | Goldener Mahseer | Riesen barbe | high | inat+gbif_curated |
| sp_goliath_grouper | Epinephelus itajara | Goliath-Zackenbarsch | Riesenzackenbarsch | high | inat+gbif_curated |
| sp_great_barracuda | Sphyraena barracuda | Großer Barrakuda | Amerikanischer pfeilhecht | review | gbif_curated+wikidata |
| sp_green_sawfish | Pristis zijsron | Grüner Sägefisch | Langkamm-Sägerochen | high | inat+wikidata |
| sp_haddon_carpet_anemone | Stichodactyla haddoni | Haddons Teppichanemone | Teppichanemone | high | inat+gbif_curated+wikidata |
| sp_hairy_frogfish | Antennarius striatus | Haariger Anglerfisch | Gestreifter Anglerfisch | high | inat+gbif_curated+wikidata |
| sp_halimeda | Halimeda tuna | Halimeda-Kalkalge | Pfennigalge | review | inat |
| sp_hawaiian_monk_seal | Neomonachus schauinslandi | Hawaii-Mönchsrobbe | Hawaiimönchsrobbe | high | inat+gbif_curated |
| sp_hell_fire_anemone | Actinodendron plumosum | Höllenfeuer-Anemone | Gefiederte Anemone | review | gbif_curated |
| sp_hogfish | Lachnolaimus maximus | Schweinslippfisch | Eber-Lippfisch | high | inat+gbif_curated+wikidata |
| sp_horse_eye_jack | Caranx latus | Pferdeaugen-Stachelmakrele | Großaugenmakrele | review | inat+gbif_curated |
| sp_humphead_snapper | Macolor macularis | Mitternachts-Schnapper | Gelbaugenschnapper | high | inat+gbif_curated+wikidata |
| sp_king_angelfish | Holacanthus passer | Königs-Kaiserfisch | Kalifornischer Engelfisch | high | inat+gbif_curated+wikidata |
| sp_lake_sturgeon | Acipenser fulvescens | Seestör | See-Stör | review | gbif_curated+wikidata |
| sp_lake_whitefish | Coregonus clupeaformis | Nordamerikanische Renke | Heringsmaräne | high | gbif_curated+wikidata |
| sp_leafy_seadragon | Phycodurus eques | Fetzenfisch | Großer Fetzenfisch | high | inat+gbif_curated+wikidata |
| sp_leather_coral | Sarcophyton trocheliophorum | Lederkoralle | Elefantenohrkoralle | review | gbif_curated |
| sp_lettuce_coral | Agaricia agaricites | Salatkoralle | Lärchenpilzkoralle | review | gbif_curated |
| sp_lettuce_sea_slug | Elysia crispata | Salat-Meeresschnecke | Kräuselschnecke | review | gbif_curated |
| sp_longfin_bannerfish | Heniochus acuminatus | Gemeiner Wimpelfisch | Wimpelfisch | review | gbif_curated |
| sp_longnose_butterflyfish | Forcipiger flavissimus | Gelber Pinzettfisch | Gelber Masken-Pinzettfisch | high | inat+gbif_curated+wikidata |
| sp_longnose_hawkfish | Oxycirrhites typus | Langnasen-Büschelbarsch | Langschnauzen-Korallenwächter | high | inat+gbif_curated+wikidata |
| sp_longspine_squirrelfish | Holocentrus rufus | Langstachel-Husarenfisch | Langstachelhusar | high | inat+gbif_curated+wikidata |
| sp_lyretail_grouper | Variola louti | Mondsichel-Zackenbarsch | Mondsichel-Juwelenbarsch | high | inat+gbif_curated |
| sp_mahi_mahi | Coryphaena hippurus | Goldmakrele | Gemeine Goldmakrele | review | inat+gbif_curated+wikidata |
| sp_mandarin_dragonet | Synchiropus splendidus | Mandarinfisch | Mandarin-Leierfisch | review | inat+gbif_curated |
| sp_mangrove_snapper | Lutjanus griseus | Mangroven-Schnapper | Grauer Schnapper | high | inat+gbif_curated+wikidata |
| sp_mantis_shrimp | Odontodactylus scyllarus | Pfauen-Fangschreckenkrebs | Clown-Fangschreckenkrebs | review | inat+gbif_curated |
| sp_mantis_shrimp_lysiosquilla | Lysiosquillina maculata | Speer-Fangschreckenkrebs | Gepunkteter Fangschreckenkrebs | review | gbif_curated |
| sp_maori_wrasse | Oxycheilinus unifasciatus | Maori-Lippfisch | Banderolen-Prachtlippfisch | high | inat+wikidata |
| sp_map_pufferfish | Arothron mappa | Landkarten-Kugelfisch | Mappa-Kugelfisch | review | inat+gbif_curated |
| sp_marble_ray | Taeniurops meyeni | Marmor-Stechrochen | Schwarzflecken-Stechrochen | high | inat+gbif_curated |
| sp_marble_shrimp | Saron marmoratus | Marmorgarnele | Gemeine Marmorgarnele | review | gbif_curated |
| sp_marbled_electric_ray | Torpedo marmorata | Marmorierter Zitterrochen | Marmor-Zitterrochen | high | inat+gbif_curated+wikidata |
| sp_maxima_clam | Tridacna maxima | Maxima-Riesenmuschel | Kleine Riesenmuschel | review | gbif_curated |
| sp_mimic_octopus | Thaumoctopus mimicus | Mimik-Krake | Mimik-Oktopus | high | inat+gbif_curated |
| sp_nile_tilapia | Oreochromis niloticus | Nil-Tilapie | Nilbuntbarsch | review | gbif_curated |
| sp_nurse_shark | Ginglymostoma cirratum | Ammenhai | Atlantischer Ammenhai | high | inat+gbif_curated+wikidata |
| sp_ocellate_river_stingray | Potamotrygon motoro | Motoro-Stechrochen | Pfauenaugen-Stechrochen | high | inat+gbif_curated+wikidata |
| sp_olive_sea_snake | Aipysurus laevis | Olivgrüne Seeschlange | Olive Seeschlange | review | gbif_curated |
| sp_orangeband_surgeonfish | Acanthurus olivaceus | Orangeband-Doktorfisch | Orangefleck-Doktorfisch | high | inat+gbif_curated+wikidata |
| sp_painted_frogfish | Antennarius pictus | Bemalter Anglerfisch | Rundflecken-Anglerfisch | high | inat+gbif_curated |
| sp_painted_spiny_lobster | Panulirus versicolor | Bunte Languste | Vielfarbige Languste | review | inat+gbif_curated+wikidata |
| sp_peacock_flounder | Bothus lunatus | Pfauenaugen-Flunder | Pfauenbutt | high | inat+gbif_curated+wikidata |
| sp_pelagic_thresher_shark | Alopias pelagicus | Pelagischer Fuchshai | Pazifischer Fuchshai | review | inat+gbif_curated+wikidata |
| sp_pencil_urchin | Heterocentrotus mamillatus | Griffelseeigel | Griffel-Seeigel | review | inat+gbif_curated |
| sp_permit | Trachinotus falcatus | Permit | Pompano | review | inat |
| sp_phyllidia_varicosa | Phyllidia varicosa | Warzige Phyllidia | Warzenschnecke | high | inat+gbif_curated |
| sp_pikachu_nudibranch | Thecacera pacifica | Pikachu-Nacktschnecke | Pazifische Thecacera | high | inat+gbif_curated |
| sp_pineapple_sea_cucumber | Thelenota ananas | Ananas-Seegurke | Ananas-Seewalze | high | inat+gbif_curated+wikidata |
| sp_porcelain_crab | Neopetrolisthes maculatus | Anemonen-Porzellankrebs | Punkttupfen-Anemonenkrabbe | review | gbif_curated |
| sp_porcupinefish | Diodon hystrix | Igelfisch | Gepunkteter Igelfisch | high | inat+wikidata |
| sp_porkfish | Anisotremus virginicus | Ferkelfisch | Virginia-Grunzer | high | inat+gbif_curated+wikidata |
| sp_port_jackson_shark | Heterodontus portusjacksoni | Portjackson-Stierkopfhai | Port-Jackson-Stierkopfhai | high | inat+gbif_curated+wikidata |
| sp_pulsing_xenia | Xenia umbellata | Pulsierende Xenia | Pump-Koralle | review | gbif_curated |
| sp_purple_firefish | Nemateleotris decora | Purpur-Feuergrundel | Veilchenschwanz-Flügelgrundel | high | inat+gbif_curated |
| sp_purple_sea_urchin | Strongylocentrotus purpuratus | Violetter Seeigel | Purpur-Seeigel | high | inat+gbif_curated |
| sp_pygmy_seahorse | Hippocampus bargibanti | Bargibants Zwergseepferdchen | Zwerg-Seepferdchen | high | inat+gbif_curated+wikidata |
| sp_pyjama_shark | Poroderma africanum | Pyjama-Katzenhai | Pyjamahai | high | inat+gbif_curated |
| sp_quagga_mussel | Dreissena bugensis | Quagga-Muschel | Quagga-Dreikantmuschel | review | gbif_curated+wikidata |
| sp_queen_angelfish | Holacanthus ciliaris | Königin-Kaiserfisch | Diadem-Kaiserfisch | high | inat+gbif_curated |
| sp_queen_parrotfish | Scarus vetula | Königin-Papageifisch | Königinpapageifisch | high | inat+gbif_curated |
| sp_raccoon_butterflyfish | Chaetodon lunula | Waschbär-Falterfisch | Mondsichel-Falterfisch | high | inat+gbif_curated+wikidata |
| sp_razorfish | Aeoliscus strigatus | Rasiermesserfisch | Gestreifter Schnepfenmesserfisch | review | inat+gbif_curated+wikidata |
| sp_red_bellied_piranha | Pygocentrus nattereri | Roter Piranha | Diamant-Piranha | review | inat+gbif_curated |
| sp_regal_angelfish | Pygoplites diacanthus | Pfauen-Kaiserfisch | Pfauenaugen-Kaiserfisch | review | inat+gbif_curated |
| sp_ribbon_eel | Rhinomuraena quaesita | Bandmuräne | Nasenmuräne | high | inat+gbif_curated+wikidata |
| sp_ringed_pipefish | Doryrhamphus dactyliophorus | Ringel-Seenadel | Gebänderte Seenadel | high | inat+gbif_curated+wikidata |
| sp_robust_ghost_pipefish | Solenostomus cyanopterus | Robuster Geisterpfeifenfisch | Seegrasgeisterfisch | review | inat+gbif_curated |
| sp_round_stingray | Urobatis halleri | Rundstechrochen | Kalifornischer Rundstechrochen | high | inat+wikidata |
| sp_sand_anemone | Heteractis malu | Sandanemone | Hawaii Anemone | review | inat |
| sp_sauger | Sander canadensis | Kanadischer Zander | Kanadische Zander | review | inat+gbif_curated |
| sp_scroll_coral | Turbinaria reniformis | Schriftrollenkoralle | Gelbe Salatkoralle | high | inat+gbif_curated |
| sp_sea_hare | Aplysia dactylomela | Gefleckter Seehase | Geringelter Seehase | high | inat+gbif_curated |
| sp_sea_whip | Leptogorgia virgulata | Peitschengorgonie | Peitschen-Gorgonie | review | gbif_curated |
| sp_sergeant_major | Abudefduf saxatilis | Fünfbinden-Riffbarsch | Gestreifter Sergeant | high | inat+gbif_curated |
| sp_sexy_shrimp | Thor amboinensis | Sexy-Garnele | Hohlkreuzgarnele | high | inat+gbif_curated+wikidata |
| sp_sharpnose_pufferfish | Canthigaster rostrata | Spitzkopf-Kugelfisch | Karibik-Spitzkopfkugelfisch | review | inat |
| sp_shortfin_mako_shark | Isurus oxyrinchus | Kurzflossen-Makohai | Kurzflossen-Mako | review | inat+gbif_curated |
| sp_shovelnose_guitarfish | Pseudobatos productus | Schaufelnasen-Geigenrochen | Pazifischer Geigenrochen | review | inat+gbif_curated |
| sp_sling_jaw_wrasse | Epibulus insidiator | Schleuderkiefer-Lippfisch | Stülpmaul-Lippfisch | high | inat+gbif_curated |
| sp_slipper_lobster | Scyllarides latus | Bärenkrebs | Großer Bärenkrebs | high | inat+gbif_curated+wikidata |
| sp_smalltooth_sawfish | Pristis pectinata | Kleinzahn-Sägefisch | Kammsägefisch | review | gbif_curated |
| sp_snapping_shrimp | Alpheus bellulus | Knallkrebs | Hübscher Knallkrebs | review | gbif_curated |
| sp_snowflake_moray | Echidna nebulosa | Schneeflocken-Muräne | Sternfleckenmuräne | high | inat+gbif_curated+wikidata |
| sp_social_feather_duster | Bispira brunnea | Geselliger Federbuschwurm | Kolonialer Fächerröhrenwurm | review | gbif_curated |
| sp_sohal_surgeonfish | Acanthurus sohal | Sohal-Doktorfisch | Arabischer Doktorfisch | high | inat+gbif_curated+wikidata |
| sp_southern_stingray | Hypanus americanus | Südlicher Stechrochen | Amerikanischer Stechrochen | review | inat+gbif_curated |
| sp_spadefish_atlantic | Chaetodipterus faber | Atlantischer Fledermausfisch | Atlantischer Spatenfisch | high | inat+gbif_curated+wikidata |
| sp_spinner_dolphin | Stenella longirostris | Spinnerdelfin | Ostpazifischer Delfin | review | inat+gbif_curated+wikidata |
| sp_spiny_lobster | Panulirus argus | Karibische Languste | Karibik-Languste | review | inat+gbif_curated+wikidata |
| sp_spiny_sea_star | Marthasterias glacialis | Dorniger Seestern | Eisstern | high | inat+gbif_curated |
| sp_splendid_garden_eel | Gorgasia preclara | Prächtiger Röhrenaal | Prachtröhrenaal | review | inat |
| sp_spotfin_butterflyfish | Chaetodon ocellatus | Fleckflossen-Falterfisch | Nördlicher Falterfisch | high | inat+gbif_curated+wikidata |
| sp_spotted_dolphin | Stenella frontalis | Atlantischer Fleckendelfin | Zügeldelfin | review | inat+gbif_curated+wikidata |
| sp_spotted_garden_eel | Heteroconger hassi | Gefleckter Röhrenaal | Ohrfleck-Röhrenaal | high | inat+gbif_curated+wikidata |
| sp_spotted_jellyfish | Mastigias papua | Gefleckte Qualle | Palau-Qualle | high | inat+gbif_curated |
| sp_spotted_wobbegong | Orectolobus maculatus | Gefleckter Teppichhai | Gemeiner Teppichhai | review | inat+gbif_curated+wikidata |
| sp_staghorn_coral | Acropora cervicornis | Geweihkoralle | Hirschgeweihkoralle | review | gbif_curated |
| sp_star_coral | Orbicella annularis | Sternkoralle | Knopfkoralle | review | gbif_curated |
| sp_stonefish | Synanceia verrucosa | Riff-Steinfisch | Echter Steinfisch | high | inat+gbif_curated+wikidata |
| sp_sweetlip_emperor | Lethrinus nebulosus | Gefleckte Kaiserbrasse | Langnasen-Straßenkehrer | high | inat+gbif_curated |
| sp_table_coral | Acropora hyacinthus | Tischkoralle | Hyazinthen-Tischkoralle | review | gbif_curated |
| sp_tawny_nurse_shark | Nebrius ferrugineus | Großer Ammenhai | Indopazifischer Ammenhai | high | inat+wikidata |
| sp_three_spot_damselfish | Stegastes planifrons | Dreipunkt-Riffbarsch | Dreifleck-Gregory | high | inat+gbif_curated |
| sp_thresher_shark | Alopias vulpinus | Fuchshai | Gemeiner Fuchshai | review | inat+gbif_curated+wikidata |
| sp_tiger_cowrie | Cypraea tigris | Tiger-Kaurischnecke | Tigerkauri | review | gbif_curated |
| sp_tiger_shrimp | Penaeus monodon | Tigergarnele | Bärengarnele | review | gbif_curated |
| sp_titan_triggerfish | Balistoides viridescens | Riesendrückerfisch | Grüner Riesendrückerfisch | high | inat+gbif_curated |
| sp_toadstool_leather_coral | Sarcophyton glaucum | Pilz-Lederkoralle | Blaue Pilzkoralle | high | inat+gbif_curated |
| sp_tomato_clownfish | Amphiprion frenatus | Tomaten-Anemonenfisch | Weißbinden-Glühkohlen-Anemonenfisch | high | inat+gbif_curated+wikidata |
| sp_torch_coral | Euphyllia glabrescens | Fackelkoralle | Anemonenkoralle | review | inat |
| sp_tree_coral | Dendronephthya hemprichi | Baumkoralle | Hemprichs Bäumchenkoralle | high | inat+gbif_curated |
| sp_tritons_trumpet | Charonia tritonis | Tritonshorn | Echtes Tritonshorn | review | gbif_curated |
| sp_trumpetfish | Aulostomus maculatus | Trompetenfisch | Westatlantischer Trompetenfisch | high | inat+gbif_curated+wikidata |
| sp_tube_anemone | Cerianthus membranaceus | Zylinderrose | Mittelmeer-Zylinderrose | review | inat+gbif_curated |
| sp_twinspot_snapper | Lutjanus bohar | Zweifleck-Schnapper | Doppelfleck-Schnapper | high | inat+gbif_curated |
| sp_undulated_moray | Gymnothorax undulatus | Wellenlinien-Muräne | Marmormuräne | review | inat |
| sp_unicornfish | Naso unicornis | Blaudorn-Nasendoktorfisch | Blauklingen-Nasendoktorfisch | review | inat |
| sp_upside_down_jellyfish | Cassiopea andromeda | Kopfüber-Qualle | Mangrovenqualle | high | inat+gbif_curated |
| sp_venus_sea_fan | Gorgonia flabellum | Venus-Fächergorgonie | Große Fächerkoralle | review | gbif_curated |
| sp_walking_catfish | Clarias batrachus | Wanderwels | Froschwels | high | gbif_curated+wikidata |
| sp_waspfish | Ablabys taenianotus | Kakadu-Wespenfisch | Kakadu-Stirnflosser | high | inat+gbif_curated |
| sp_weedy_seadragon | Phyllopteryx taeniolatus | Gemeiner Seedrache | Seedrache | high | inat+gbif_curated+wikidata |
| sp_west_indian_manatee | Trichechus manatus | Karibik-Manati | Karibische Seekuh | review | inat+gbif_curated |
| sp_whitemouth_moray | Gymnothorax meleagris | Weißmaul-Muräne | Perlenmuräne | high | inat+gbif_curated |
| sp_wire_coral | Cirrhipathes spiralis | Drahtkoralle | Spiralen-Dörnchenkoralle | review | gbif_curated |
| sp_yellow_bellied_sea_snake | Hydrophis platurus | Gelbbauch-Seeschlange | Plättchen Seeschlange | review | gbif_curated |
| sp_yellow_tang | Zebrasoma flavescens | Gelber Segelflossen-Doktorfisch | Gelber Segelflossendoktor | high | inat+gbif_curated+wikidata |
| sp_yellow_tube_sponge | Aplysina fistularis | Gelber Röhrenschwamm | Gelber Tubenschwamm | review | gbif_curated |
| sp_yellowbar_angelfish | Pomacanthus maculosus | Gelbband-Kaiserfisch | Arabischer Kaiserfisch | high | inat+gbif_curated |
| sp_yellowfin_tuna | Thunnus albacares | Gelbflossen-Thunfisch | Gelbflossenthun | review | gbif_curated |
| sp_yellowhead_jawfish | Opistognathus aurifrons | Gelbkopf-Kieferfisch | Goldstirn-Kieferfisch | high | inat+gbif_curated |
| sp_yellowtail_coris | Coris gaimard | Gelbschwanz-Junker | Clown-Junker | review | inat |
| sp_yellowtail_damselfish | Microspathodon chrysurus | Gelbschwanz-Riffbarsch | Gelbschwanz-Demoisellefisch | high | inat+gbif_curated |

## Spanish, Italian and Portuguese follow-up

The `differs` rows for Spanish, Italian and Portuguese were checked the same way as the Dutch, Japanese and French ones: a name changed only where the species' Wikipedia article in that language and a second source agree on it, no second source lists the current name, and the name is not a genus or group name. Second sources: WoRMS and Spain's official list of commercial names (BOE) for Spanish, Observation.org and WoRMS for Italian and Portuguese. Most Spanish, Italian and Portuguese articles are titled by the scientific name, so the Wikipedia name is the one the article's lead gives. The catalogue's Portuguese is European Portuguese, and a name only used in Brazil was not taken (`variant_mismatch`). A name another catalogue species already has was not taken either (`name_collision`).

Spanish needed a stricter look than the rule alone: many Spanish WoRMS names come from Mexican lists, and Spanish Wikipedia leads often give several names. Of 22 names that met the rule, 17 were left out (`excluded`): names FishBase gives only for one country, names that are not the article's main name, names FishBase contradicts, trade names, and shortened generic forms.

Changed: 5 Spanish, 12 Italian and 4 Portuguese names. The per-row results are in `species-catalogue-names/<locale>-review.csv` with the columns id, scientificName, currentName, sourceName, wikiTitle, wikiUrl, secondSource, secondName, secondUrl, fishbase (cross-check only), newName (set only where the name was changed), decision and evidence.

Three names that were not in the app language's script were corrected without this check: two Chinese names in Traditional characters, converted character by character to Simplified, and an Arabic name that was a romanisation, replaced by the Arabic name iNaturalist and the curated GBIF checklists agree on.

## Hebrew and Hungarian follow-up

Same rule as for the other languages. Wikipedia titles were looked up through the API and the English article's language links, without Wikidata.

- Hebrew: the second source is mostly the animal name lists of the Academy of the Hebrew Language, the body that sets Hebrew names, with WoRMS and Observation.org besides. Hebrew Wikipedia often cites the Academy itself, so the two sources are not fully independent; the Academy's name is the standard one either way. 45 names changed; several of them only change the word form (for example the adjective or the definite article). Six were left out (`excluded`): five where WoRMS or the Academy itself gives a different name, and the short form for the orca, which could read as a generic word.
- Hungarian: few curated sources exist. The second sources are the Hungarian text of EU regulations, Observation.org, the Tropicarium Budapest public aquarium and an ornamental fish reference. Four names changed; two were left out because the second sources disagree with each other.

The per-row results are in `species-catalogue-names/he-review.csv` and `hu-review.csv`, with the same columns as the other `-review.csv` files plus `allSecondSources`. The `secondSource`, `secondName` and `secondUrl` columns hold one second source; `allSecondSources` lists every second source the row was checked against, each as `source: name <url>`, so every source named in `evidence` can be followed.

