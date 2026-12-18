# Species catalogue names against GBIF and iNaturalist

Issue: #5881. Date: 2026-12-18.

## What was checked

The built-in catalogue (`assets/data/species.json`, 684 species) has one English name per species. Its names in the other app languages live in the ARB files under `species_<id without the sp_ prefix>_name` and were translated from the English. This check compares each of them with vernacular names from GBIF and iNaturalist, using the same selection rule as the species pack (`names.py` of submersion-app/species-pack).

The check is repeatable: `scripts/datasets/species_names/check_catalogue_names.py --out <dir>` (cached responses make a re-run cheap; tests in `check_catalogue_names_test.py`). No ARB file was changed.

## Method

1. Each species is looked up by scientific name with GBIF `/species/match?name=...&strict=true&rank=SPECIES`. Only an EXACT match at species rank counts, with status ACCEPTED or DOUBTFUL (the matched species is read) or SYNONYM (the accepted species is read; 24 species, listed below). Anything else is `no_gbif_match`; fuzzy matches are not taken.
2. All GBIF vernacular names of the species are fetched, and iNaturalist's names through `/v1/taxa?q=<scientific name>&rank=species&all_names=true` (exact name match, about one request a second). For a synonym iNaturalist is asked for the accepted name, since it files the taxon under that.
3. Names equal to the English or the scientific name are dropped before choosing, per language.
4. One name per language: iNaturalist's preferred name when GBIF lists it too; otherwise the name the most GBIF datasets list, ties to WoRMS, then Catalogue of Life, then alphabetical; otherwise iNaturalist's alone. Of a comma list only the first name counts, with its first letter upper-cased.
5. Chinese: the app's Chinese is Simplified, but many GBIF datasets are Traditional. GBIF names with Traditional-only characters are dropped before the pick (a heuristic: a character Big5 encodes and GB2312 does not). iNaturalist's `zh-CN` is Simplified already.
6. Status per species and language: `same` (source equals the current name, case ignored), `differs` (source has a name and it differs), `no_source` (source has none; the current name stays), `no_gbif_match` (no species match, nothing was looked up).

Languages: ar, de, es, fr, he, hu, it, ja, nl, pt, zh.

## Results

| Locale | same | differs | no_source | no_gbif_match |
| --- | ---: | ---: | ---: | ---: |
| ar | 65 | 159 | 450 | 10 |
| de | 304 | 231 | 139 | 10 |
| es | 223 | 288 | 163 | 10 |
| fr | 260 | 316 | 98 | 10 |
| he | 50 | 148 | 476 | 10 |
| hu | 135 | 73 | 466 | 10 |
| it | 212 | 238 | 224 | 10 |
| ja | 318 | 164 | 192 | 10 |
| nl | 218 | 148 | 308 | 10 |
| pt | 221 | 296 | 157 | 10 |
| zh | 254 | 298 | 122 | 10 |

The per-species rows are in `species-catalogue-names/<locale>.csv` (id, scientificName, englishName, currentName, sourceName, status).

## Limitations

- A `differs` row is a lead, not a correction. GBIF vernacular names can be regional, outdated, a name for a whole genus or group, or simply wrong; the current name may be the better one.
- A source name can differ only in wording or spelling (for example a regional variant or a different word order) while meaning the same animal.
- `same` does not mean the most common name. *Octopus vulgaris* shows that the source can agree with a translation that looks literal ("Gewöhnlicher Krake").
- `no_source` is the largest group for several languages: the catalogue's translation is then the only name available and stays unverified.
- Scientific names that GBIF treats as synonyms were read through the accepted species. Names of a different taxonomic concept may then be suggested.
- The Traditional/Simplified filter for Chinese is a heuristic. A Traditional name made only of characters both scripts share passes it.
- Species whose scientific name has no exact species match are not checked at all.

## Species with no exact GBIF species match (10)

Eight of them have a fuzzy match, a different spelling of the same name (for example a gender ending or a doubled letter). They are not taken automatically; the catalogue's spelling may need correcting instead.

| id | scientific name | GBIF matchType | status | GBIF suggests |
| --- | --- | --- | --- | --- |
| sp_canadian_waterweed | Elodea canadensis | HIGHERRANK | ACCEPTED | Tracheophyta |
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

The names of the accepted species are read.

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

## German: all 231 rows with a different source name

| id | scientific name | current | suggested |
| --- | --- | --- | --- |
| sp_amazon_river_dolphin | Inia geoffrensis | Amazonasdelfin | Amazonas-Delphin |
| sp_arabian_angelfish | Pomacanthus asfur | Arabischer Kaiserfisch | Halbmond-Kaiserfisch |
| sp_arapaima | Arapaima gigas | Pirarucu | Piracurù |
| sp_arc_eye_hawkfish | Paracirrhites arcatus | Bogenaugen-Büschelbarsch | Monokel-Korallenwächter |
| sp_arrow_crab | Stenorhynchus seticornis | Pfeilkrabbe | Karibische Spinnenkrabbe |
| sp_banded_butterflyfish | Chaetodon striatus | Gebänderter Falterfisch | Gestreifter Falterfisch |
| sp_banded_sea_krait | Laticauda colubrina | Gebänderter Plattschwanz | Nattern-Plattschwanz |
| sp_bar_jack | Carangoides ruber | Blaustreifen-Stachelmakrele | Seitenstreifen-Stachelmakrele |
| sp_barrel_sponge | Xestospongia muta | Riesen-Fassschwamm | Gigantischer Tonnenschwamm |
| sp_basket_star | Astroboa nuda | Gorgonenhaupt | Nacktes Gorgonenhaupt |
| sp_bat_ray | Myliobatis californica | Fledermausrochen | Kalifornischer Adlerrochen |
| sp_batfish_pinnatus | Platax pinnatus | Rotsaum-Fledermausfisch | Spitzkopf-Fledermausfisch |
| sp_beaded_sea_anemone | Heteractis aurora | Perlen-Seeanemone | Glasperlenanemone |
| sp_bigeye | Heteropriacanthus cruentatus | Glasaugenbarsch | Glasauge |
| sp_bigeye_trevally | Caranx sexfasciatus | Großaugen-Stachelmakrele | Großaugen-Makrele |
| sp_bird_wrasse | Gomphosus varius | Vogel-Lippfisch | Grüner Vogel-Lippfisch |
| sp_black_piranha | Serrasalmus rhombeus | Schwarzer Piranha | Roter Piranha |
| sp_blackfin_barracuda | Sphyraena qenie | Schwarzflossen-Barrakuda | Dunkelflossen-Barrakuda |
| sp_blacktip_shark | Carcharhinus limbatus | Schwarzspitzenhai | Kleiner Schwarzspitzenhai |
| sp_blue_blubber_jellyfish | Catostylus mosaicus | Blaue Blubberqualle | Kreuzqualle |
| sp_blue_button | Porpita porpita | Blauer Knopf | Blauknopf |
| sp_blue_coral | Heliopora coerulea | Blaue Koralle | Blaue Feuerkoralle |
| sp_blue_groper | Achoerodus viridis | Blauer Riesenlippfisch | Östlicher Riesenlippfisch |
| sp_blue_ringed_angelfish | Pomacanthus annularis | Blauring-Kaiserfisch | Ringkaiserfisch |
| sp_blue_ringed_octopus | Hapalochlaena lunulata | Blaugeringelter Krake | Großer Blaugeringelter Krake |
| sp_blue_sea_star | Linckia multifora | Vielfarbiger Seestern | Kometenstern |
| sp_blue_spotted_crab | Portunus pelagicus | Blaupunkt-Schwimmkrabbe | Große Pazifische Schwimmkrabbe |
| sp_blue_spotted_stingray | Neotrygon kuhlii | Blaupunkt-Stechrochen | Grauer Stechrochen |
| sp_blue_striped_grunt | Haemulon sciurus | Blaustreifen-Grunzer | Blaustreifen-Grunzerfisch |
| sp_bluefin_trevally | Caranx melampygus | Blaupunkt-Stachelmakrele | Blauflossen-Makrele |
| sp_bluehead_wrasse | Thalassoma bifasciatum | Blaukopf-Lippfisch | Blaukopf-Junker |
| sp_bobbit_worm | Eunice aphroditois | Bobbit-Wurm | Wunderwurm |
| sp_boring_clam | Tridacna crocea | Bohrmuschel | Eingewachsene Riesenmuschel |
| sp_brain_coral | Diploria labyrinthiformis | Hirnkoralle | Feine Atlantische Hirnkoralle |
| sp_broadclub_cuttlefish | Sepia latimanus | Breitkeulen-Sepia | Breitarm-Sepia |
| sp_bull_kelp | Nereocystis luetkeana | Riesenblasentang | Bullentang |
| sp_cauliflower_coral | Pocillopora damicornis | Blumenkohlkoralle | Himbeer-Koralle |
| sp_chambered_nautilus | Nautilus pompilius | Perlboot | Gemeines Perlboot |
| sp_channel_clinging_crab | Mithrax spinosissimus | Karibische Riesenspinnenkrabbe | Stachelige Seespinne |
| sp_checkerboard_wrasse | Halichoeres hortulanus | Schachbrett-Lippfisch | Schachbrett-Junker |
| sp_chocolate_chip_starfish | Protoreaster nodosus | Knotenseestern | Knotiger Walzen-Seestern |
| sp_christmas_tree_worm | Spirobranchus giganteus | Weihnachtsbaumwurm | Bunter Spiralröhrenwurm |
| sp_chromis_viridis | Chromis viridis | Blaugrüner Riffbarsch | Grünes Schwalbenschwänzchen |
| sp_citron_goby | Gobiodon citrinus | Zitronen-Korallengrundel | Zitronen-Grundel |
| sp_cleaner_shrimp | Lysmata amboinensis | Weißband-Putzergarnele | Indopazifische Weißband-Putzergarnele |
| sp_clown_filefish | Oxymonacanthus longirostris | Orangepunkt-Feilenfisch | Palettenfeilenfisch |
| sp_clown_triggerfish | Balistoides conspicillum | Leoparden-Drückerfisch | Leopard-Drückerfisch |
| sp_collector_urchin | Tripneustes gratilla | Sammler-Seeigel | Gift-Seeigel |
| sp_comb_jelly | Pleurobrachia bachei | Seestachelbeere | Pazifische Seestachelbeere |
| sp_common_cuttlefish | Sepia officinalis | Gemeine Sepia | Gewöhnlicher Tintenfisch |
| sp_common_eagle_ray | Myliobatis aquila | Gemeiner Adlerrochen | Gewöhnlicher Adlerrochen |
| sp_common_lionfish | Pterois volitans | Rotfeuerfisch | Pazifischer Rotfeuerfisch |
| sp_condylactis_anemone | Condylactis gigantea | Karibische Riesenanemone | Karibische Goldrose |
| sp_convict_tang | Acanthurus triostegus | Sträflings-Doktorfisch | Gitter-Doktorfisch |
| sp_copper_rockfish | Sebastes caurinus | Kupfer-Rotbarsch | Kupferfelsenbarsch |
| sp_coral_trout | Plectropomus leopardus | Forellen-Zackenbarsch | Leopard-Forellenbarsch |
| sp_cowfish | Lactoria cornuta | Langhorn-Kuhfisch | Gehörnter Kuhkofferfisch |
| sp_cownose_ray | Rhinoptera bonasus | Kuhnasenrochen | Atlantischer Kuhnasenrochen |
| sp_cowtail_stingray | Pastinachus ater | Kuhschwanz-Stechrochen | Breiter Federschwanzrochen |
| sp_crocodilefish | Cymbacephalus beauforti | Krokodilfisch | Braunkopf-Plattkopf |
| sp_cup_coral | Tubastraea coccinea | Orange Kelchkoralle | Goldene Kelchkoralle |
| sp_cushion_star | Culcita novaeguineae | Kissenseestern | Großer Kissenstern |
| sp_day_octopus | Octopus cyanea | Tagkrake | Großer Blauer Krake |
| sp_devil_ray | Mobula mobular | Riesenteufelsrochen | Ostatlantischer Teufelsrochen |
| sp_devil_scorpionfish | Scorpaenopsis diabolus | Teufels-Drachenkopf | Buckel-Drachenkopf |
| sp_divided_flatworm | Pseudoceros dimidiatus | Geteilter Plattwurm | Symmetrischer Strudelwurm |
| sp_doctorfish | Acanthurus chirurgus | Karibischer Doktorfisch | Streifen-Doktorfisch |
| sp_dogtooth_tuna | Gymnosarda unicolor | Hundszahn-Thunfisch | Einfarben-Thun |
| sp_dottyback_orchid | Pseudochromis fridmani | Orchideen-Zwergbarsch | König Salomonfisch |
| sp_dottyback_royal | Pseudochromis paccagnellae | Königs-Zwergbarsch | Nymphen-Zwergbarsch |
| sp_dugong | Dugong dugon | Dugong | Gabelschwanzseekuh |
| sp_dulse | Palmaria palmata | Lappentang | Roter Lappentang |
| sp_eelgrass | Zostera marina | Gemeines Seegras | Gewöhnliches Seegras |
| sp_emperor_shrimp | Periclimenes imperator | Kaisergarnele | Imperator-Garnele |
| sp_epaulette_shark | Hemiscyllium ocellatum | Epaulettenhai | Schwarzfleckiger Bambushai |
| sp_filefish_scrawled | Aluterus scriptus | Gekritzelter Feilenfisch | Schrift-Feilenfisch |
| sp_finger_coral | Porites porites | Fingerkoralle | Fingerförmige Porenkoralle |
| sp_fire_coral | Millepora dichotoma | Feuerkoralle | Netz-Feuerkoralle |
| sp_fire_goby | Nemateleotris magnifica | Feuergrundel | Pracht-Flügelgrundel |
| sp_fire_worm | Hermodice carunculata | Bärtiger Feuerwurm | Bart-Feuerborstenwurm |
| sp_flamboyant_cuttlefish | Metasepia pfefferi | Pfeffers Prachtsepia | Prachtsepia |
| sp_flatback_sea_turtle | Natator depressus | Australische Plattrückenschildkröte | Wallriffschildkröte |
| sp_flower_pot_coral | Goniopora lobata | Blumentopfkoralle | Margeritenkoralle |
| sp_french_grunt | Haemulon flavolineatum | Franzosen-Grunzer | Französischer Grunzer |
| sp_freshwater_crocodile | Crocodylus johnstoni | Australien-Krokodil | Australisches Süßwasserkrokodil |
| sp_fromia_starfish | Fromia monilis | Eleganter Seestern | Perlenseestern |
| sp_fusilier_bluestreak | Pterocaesio tile | Blaustreifen-Füsilier | Neon-Füsilier |
| sp_garibaldi | Hypsypops rubicundus | Garibaldi | Garibaldifisch |
| sp_giant_carpet_anemone | Stichodactyla gigantea | Riesen-Teppichanemone | Riesenanemone |
| sp_giant_clam | Tridacna gigas | Riesenmuschel | Große Riesenmuschel |
| sp_giant_freshwater_prawn | Macrobrachium rosenbergii | Riesensüßwassergarnele | Hummerkrabbe |
| sp_giant_grouper | Epinephelus lanceolatus | Riesenzackenbarsch | Riesen-Zackenbarsch |
| sp_giant_guitarfish | Rhynchobatus djiddensis | Riesen-Geigenrochen | Großer Geigenrochen |
| sp_giant_pacific_octopus | Enteroctopus dofleini | Riesenkrake | Pazifischer Riesenkrake |
| sp_giant_sea_bass | Stereolepis gigas | Kalifornischer Riesenbarsch | Kalifornischer Judenfisch |
| sp_giant_trevally | Caranx ignobilis | Riesen-Stachelmakrele | Dickkopf-Makrele |
| sp_glass_sponge | Euplectella aspergillum | Venuskörbchen | Gießkannenschwamm |
| sp_golden_mahseer | Tor putitora | Goldener Mahseer | Riesen barbe |
| sp_goliath_grouper | Epinephelus itajara | Goliath-Zackenbarsch | Riesenzackenbarsch |
| sp_great_barracuda | Sphyraena barracuda | Großer Barrakuda | Amerikanischer pfeilhecht |
| sp_green_sawfish | Pristis zijsron | Grüner Sägefisch | Langkamm-Sägerochen |
| sp_haddon_carpet_anemone | Stichodactyla haddoni | Haddons Teppichanemone | Teppichanemone |
| sp_hairy_frogfish | Antennarius striatus | Haariger Anglerfisch | Gestreifter Anglerfisch |
| sp_halimeda | Halimeda tuna | Halimeda-Kalkalge | Pfennigalge |
| sp_hawaiian_monk_seal | Neomonachus schauinslandi | Hawaii-Mönchsrobbe | Hawaiimönchsrobbe |
| sp_hell_fire_anemone | Actinodendron plumosum | Höllenfeuer-Anemone | Gefiederte Anemone |
| sp_hogfish | Lachnolaimus maximus | Schweinslippfisch | Eber-Lippfisch |
| sp_horse_eye_jack | Caranx latus | Pferdeaugen-Stachelmakrele | Großaugenmakrele |
| sp_humphead_snapper | Macolor macularis | Mitternachts-Schnapper | Gelbaugenschnapper |
| sp_king_angelfish | Holacanthus passer | Königs-Kaiserfisch | Kalifornischer Engelfisch |
| sp_lake_sturgeon | Acipenser fulvescens | Seestör | See-Stör |
| sp_lake_whitefish | Coregonus clupeaformis | Nordamerikanische Renke | Heringsmaräne |
| sp_leafy_seadragon | Phycodurus eques | Fetzenfisch | Großer Fetzenfisch |
| sp_leather_coral | Sarcophyton trocheliophorum | Lederkoralle | Elefantenohrkoralle |
| sp_lettuce_coral | Agaricia agaricites | Salatkoralle | Lärchenpilzkoralle |
| sp_lettuce_sea_slug | Elysia crispata | Salat-Meeresschnecke | Kräuselschnecke |
| sp_longfin_bannerfish | Heniochus acuminatus | Gemeiner Wimpelfisch | Wimpelfisch |
| sp_longnose_butterflyfish | Forcipiger flavissimus | Gelber Pinzettfisch | Gelber Masken-Pinzettfisch |
| sp_longnose_hawkfish | Oxycirrhites typus | Langnasen-Büschelbarsch | Langschnauzen-Korallenwächter |
| sp_longspine_squirrelfish | Holocentrus rufus | Langstachel-Husarenfisch | Langstachelhusar |
| sp_lyretail_grouper | Variola louti | Mondsichel-Zackenbarsch | Mondsichel-Juwelenbarsch |
| sp_mahi_mahi | Coryphaena hippurus | Goldmakrele | Gemeine Goldmakrele |
| sp_mandarin_dragonet | Synchiropus splendidus | Mandarinfisch | Mandarin-Leierfisch |
| sp_mangrove_snapper | Lutjanus griseus | Mangroven-Schnapper | Grauer Schnapper |
| sp_mantis_shrimp | Odontodactylus scyllarus | Pfauen-Fangschreckenkrebs | Clown-Fangschreckenkrebs |
| sp_mantis_shrimp_lysiosquilla | Lysiosquillina maculata | Speer-Fangschreckenkrebs | Gepunkteter Fangschreckenkrebs |
| sp_maori_wrasse | Oxycheilinus unifasciatus | Maori-Lippfisch | Banderolen-Prachtlippfisch |
| sp_map_pufferfish | Arothron mappa | Landkarten-Kugelfisch | Mappa-Kugelfisch |
| sp_marble_ray | Taeniurops meyeni | Marmor-Stechrochen | Schwarzflecken-Stechrochen |
| sp_marble_shrimp | Saron marmoratus | Marmorgarnele | Gemeine Marmorgarnele |
| sp_marbled_electric_ray | Torpedo marmorata | Marmorierter Zitterrochen | Marmor-Zitterrochen |
| sp_maxima_clam | Tridacna maxima | Maxima-Riesenmuschel | Kleine Riesenmuschel |
| sp_mimic_octopus | Thaumoctopus mimicus | Mimik-Krake | Mimik-Oktopus |
| sp_nile_tilapia | Oreochromis niloticus | Nil-Tilapie | Nilbuntbarsch |
| sp_nurse_shark | Ginglymostoma cirratum | Ammenhai | Atlantischer Ammenhai |
| sp_ocellate_river_stingray | Potamotrygon motoro | Motoro-Stechrochen | Pfauenaugen-Stechrochen |
| sp_olive_sea_snake | Aipysurus laevis | Olivgrüne Seeschlange | Olive Seeschlange |
| sp_orangeband_surgeonfish | Acanthurus olivaceus | Orangeband-Doktorfisch | Orangefleck-Doktorfisch |
| sp_painted_frogfish | Antennarius pictus | Bemalter Anglerfisch | Rundflecken-Anglerfisch |
| sp_painted_spiny_lobster | Panulirus versicolor | Bunte Languste | Vielfarbige Languste |
| sp_peacock_flounder | Bothus lunatus | Pfauenaugen-Flunder | Pfauenbutt |
| sp_pelagic_thresher_shark | Alopias pelagicus | Pelagischer Fuchshai | Pazifischer Fuchshai |
| sp_pencil_urchin | Heterocentrotus mamillatus | Griffelseeigel | Griffel-Seeigel |
| sp_permit | Trachinotus falcatus | Permit | Pompano |
| sp_phyllidia_varicosa | Phyllidia varicosa | Warzige Phyllidia | Warzenschnecke |
| sp_pikachu_nudibranch | Thecacera pacifica | Pikachu-Nacktschnecke | Pazifische Thecacera |
| sp_pineapple_sea_cucumber | Thelenota ananas | Ananas-Seegurke | Ananas-Seewalze |
| sp_porcelain_crab | Neopetrolisthes maculatus | Anemonen-Porzellankrebs | Punkttupfen-Anemonenkrabbe |
| sp_porcupinefish | Diodon hystrix | Igelfisch | Gepunkteter Igelfisch |
| sp_porkfish | Anisotremus virginicus | Ferkelfisch | Virginia-Grunzer |
| sp_port_jackson_shark | Heterodontus portusjacksoni | Portjackson-Stierkopfhai | Port-Jackson-Stierkopfhai |
| sp_pulsing_xenia | Xenia umbellata | Pulsierende Xenia | Pump-Koralle |
| sp_purple_firefish | Nemateleotris decora | Purpur-Feuergrundel | Veilchenschwanz-Flügelgrundel |
| sp_purple_sea_urchin | Strongylocentrotus purpuratus | Violetter Seeigel | Purpur-Seeigel |
| sp_pygmy_seahorse | Hippocampus bargibanti | Bargibants Zwergseepferdchen | Zwerg-Seepferdchen |
| sp_pyjama_shark | Poroderma africanum | Pyjama-Katzenhai | Pyjamahai |
| sp_quagga_mussel | Dreissena bugensis | Quagga-Muschel | Quagga-Dreikantmuschel |
| sp_queen_angelfish | Holacanthus ciliaris | Königin-Kaiserfisch | Diadem-Kaiserfisch |
| sp_queen_parrotfish | Scarus vetula | Königin-Papageifisch | Königinpapageifisch |
| sp_raccoon_butterflyfish | Chaetodon lunula | Waschbär-Falterfisch | Mondsichel-Falterfisch |
| sp_razorfish | Aeoliscus strigatus | Rasiermesserfisch | Gestreifter Schnepfenmesserfisch |
| sp_red_bellied_piranha | Pygocentrus nattereri | Roter Piranha | Diamant-Piranha |
| sp_regal_angelfish | Pygoplites diacanthus | Pfauen-Kaiserfisch | Pfauenaugen-Kaiserfisch |
| sp_ribbon_eel | Rhinomuraena quaesita | Bandmuräne | Nasenmuräne |
| sp_ringed_pipefish | Doryrhamphus dactyliophorus | Ringel-Seenadel | Gebänderte Seenadel |
| sp_robust_ghost_pipefish | Solenostomus cyanopterus | Robuster Geisterpfeifenfisch | Seegrasgeisterfisch |
| sp_sauger | Sander canadensis | Kanadischer Zander | Kanadische Zander |
| sp_scroll_coral | Turbinaria reniformis | Schriftrollenkoralle | Gelbe Salatkoralle |
| sp_sea_hare | Aplysia dactylomela | Gefleckter Seehase | Geringelter Seehase |
| sp_sea_whip | Leptogorgia virgulata | Peitschengorgonie | Peitschen-Gorgonie |
| sp_sergeant_major | Abudefduf saxatilis | Fünfbinden-Riffbarsch | Gestreifter Sergeant |
| sp_sexy_shrimp | Thor amboinensis | Sexy-Garnele | Hohlkreuzgarnele |
| sp_sharpnose_pufferfish | Canthigaster rostrata | Spitzkopf-Kugelfisch | Karibik-Spitzkopfkugelfisch |
| sp_shortfin_mako_shark | Isurus oxyrinchus | Kurzflossen-Makohai | Kurzflossen-Mako |
| sp_shovelnose_guitarfish | Pseudobatos productus | Schaufelnasen-Geigenrochen | Pazifischer Geigenrochen |
| sp_sling_jaw_wrasse | Epibulus insidiator | Schleuderkiefer-Lippfisch | Stülpmaul-Lippfisch |
| sp_slipper_lobster | Scyllarides latus | Bärenkrebs | Großer Bärenkrebs |
| sp_smalltooth_sawfish | Pristis pectinata | Kleinzahn-Sägefisch | Kammsägefisch |
| sp_snapping_shrimp | Alpheus bellulus | Knallkrebs | Hübscher Knallkrebs |
| sp_snowflake_moray | Echidna nebulosa | Schneeflocken-Muräne | Sternfleckenmuräne |
| sp_social_feather_duster | Bispira brunnea | Geselliger Federbuschwurm | Kolonialer Fächerröhrenwurm |
| sp_sohal_surgeonfish | Acanthurus sohal | Sohal-Doktorfisch | Arabischer Doktorfisch |
| sp_southern_stingray | Hypanus americanus | Südlicher Stechrochen | Amerikanischer Stechrochen |
| sp_spadefish_atlantic | Chaetodipterus faber | Atlantischer Fledermausfisch | Atlantischer Spatenfisch |
| sp_spinner_dolphin | Stenella longirostris | Spinnerdelfin | Ostpazifischer Delfin |
| sp_spiny_lobster | Panulirus argus | Karibische Languste | Karibik-Languste |
| sp_spiny_sea_star | Marthasterias glacialis | Dorniger Seestern | Eisstern |
| sp_splendid_garden_eel | Gorgasia preclara | Prächtiger Röhrenaal | Prachtröhrenaal |
| sp_spotfin_butterflyfish | Chaetodon ocellatus | Fleckflossen-Falterfisch | Nördlicher Falterfisch |
| sp_spotted_dolphin | Stenella frontalis | Atlantischer Fleckendelfin | Zügeldelfin |
| sp_spotted_garden_eel | Heteroconger hassi | Gefleckter Röhrenaal | Ohrfleck-Röhrenaal |
| sp_spotted_jellyfish | Mastigias papua | Gefleckte Qualle | Palau-Qualle |
| sp_spotted_wobbegong | Orectolobus maculatus | Gefleckter Teppichhai | Gemeiner Teppichhai |
| sp_staghorn_coral | Acropora cervicornis | Geweihkoralle | Hirschgeweihkoralle |
| sp_star_coral | Orbicella annularis | Sternkoralle | Knopfkoralle |
| sp_stonefish | Synanceia verrucosa | Riff-Steinfisch | Echter Steinfisch |
| sp_sweetlip_emperor | Lethrinus nebulosus | Gefleckte Kaiserbrasse | Langnasen-Straßenkehrer |
| sp_table_coral | Acropora hyacinthus | Tischkoralle | Hyazinthen-Tischkoralle |
| sp_tawny_nurse_shark | Nebrius ferrugineus | Großer Ammenhai | Indopazifischer Ammenhai |
| sp_three_spot_damselfish | Stegastes planifrons | Dreipunkt-Riffbarsch | Dreifleck-Gregory |
| sp_thresher_shark | Alopias vulpinus | Fuchshai | Gemeiner Fuchshai |
| sp_tiger_cowrie | Cypraea tigris | Tiger-Kaurischnecke | Tigerkauri |
| sp_tiger_shrimp | Penaeus monodon | Tigergarnele | Bärengarnele |
| sp_titan_triggerfish | Balistoides viridescens | Riesendrückerfisch | Grüner Riesendrückerfisch |
| sp_toadstool_leather_coral | Sarcophyton glaucum | Pilz-Lederkoralle | Blaue Pilzkoralle |
| sp_tomato_clownfish | Amphiprion frenatus | Tomaten-Anemonenfisch | Weißbinden-Glühkohlen-Anemonenfisch |
| sp_torch_coral | Euphyllia glabrescens | Fackelkoralle | Anemonenkoralle |
| sp_tree_coral | Dendronephthya hemprichi | Baumkoralle | Hemprichs Bäumchenkoralle |
| sp_tritons_trumpet | Charonia tritonis | Tritonshorn | Echtes Tritonshorn |
| sp_trumpetfish | Aulostomus maculatus | Trompetenfisch | Westatlantischer Trompetenfisch |
| sp_tube_anemone | Cerianthus membranaceus | Zylinderrose | Mittelmeer-Zylinderrose |
| sp_twinspot_snapper | Lutjanus bohar | Zweifleck-Schnapper | Doppelfleck-Schnapper |
| sp_undulated_moray | Gymnothorax undulatus | Wellenlinien-Muräne | Marmormuräne |
| sp_unicornfish | Naso unicornis | Blaudorn-Nasendoktorfisch | Blauklingen-Nasendoktorfisch |
| sp_upside_down_jellyfish | Cassiopea andromeda | Kopfüber-Qualle | Mangrovenqualle |
| sp_venus_sea_fan | Gorgonia flabellum | Venus-Fächergorgonie | Große Fächerkoralle |
| sp_walking_catfish | Clarias batrachus | Wanderwels | Froschwels |
| sp_waspfish | Ablabys taenianotus | Kakadu-Wespenfisch | Kakadu-Stirnflosser |
| sp_weedy_seadragon | Phyllopteryx taeniolatus | Gemeiner Seedrache | Seedrache |
| sp_west_indian_manatee | Trichechus manatus | Karibik-Manati | Karibische Seekuh |
| sp_whitemouth_moray | Gymnothorax meleagris | Weißmaul-Muräne | Perlenmuräne |
| sp_wire_coral | Cirrhipathes spiralis | Drahtkoralle | Spiralen-Dörnchenkoralle |
| sp_yellow_bellied_sea_snake | Hydrophis platurus | Gelbbauch-Seeschlange | Plättchen Seeschlange |
| sp_yellow_tang | Zebrasoma flavescens | Gelber Segelflossen-Doktorfisch | Gelber Segelflossendoktor |
| sp_yellow_tube_sponge | Aplysina fistularis | Gelber Röhrenschwamm | Gelber Tubenschwamm |
| sp_yellowbar_angelfish | Pomacanthus maculosus | Gelbband-Kaiserfisch | Arabischer Kaiserfisch |
| sp_yellowfin_tuna | Thunnus albacares | Gelbflossen-Thunfisch | Gelbflossenthun |
| sp_yellowhead_jawfish | Opistognathus aurifrons | Gelbkopf-Kieferfisch | Goldstirn-Kieferfisch |
| sp_yellowtail_coris | Coris gaimard | Gelbschwanz-Junker | Clown-Junker |
| sp_yellowtail_damselfish | Microspathodon chrysurus | Gelbschwanz-Riffbarsch | Gelbschwanz-Demoisellefisch |
| sp_zander | Sander lucioperca | Zander | Amaul |
