# ULA · Underground Le Alte

Open world in terza persona a **Le Alte (Alte Ceccato), Montecchio Maggiore**: le vie vere da
OpenStreetMap, le attività vere del quartiere trasformate in stile GTA, graffiti, musica, gente.
A piedi o su qualunque auto (anche rubata), con la Polizia Locale alle calcagna.

Godot 4.7, renderer Compatibility (gira anche nel browser), fisica Jolt. Nato da Vicenza
Underground (fisica delle auto, costruttore di città OSM di Ciamioncino).

Mappa © OpenStreetMap contributors (ODbL). Rilievo: AWS Terrain Tiles.

## Avvio

```sh
godot --path .                          # titolo, poi Le Alte
godot --path . -- --play --hour 22      # salta il titolo, di notte
godot --headless --audio-driver Dummy --path . -- --autotest --quit-after 40   # prova a piedi + auto
godot --headless --audio-driver Dummy --path . -- --play --fresh --mtest --quit-after 30   # missioni 1 e 4
godot --headless --path . --export-release "Web" build/web/index.html          # build web
node build/shot/shot.mjs "play&tour=1&hour=12" build/shots/x 300   # catture headless (Chromium)
# (una volta: mkdir -p build/shot && cp tools/shot.mjs build/shot/ && cd build/shot && bun add playwright-core)
```

`--fresh` ignora il salvataggio (`user://ula_save.json`). Sul web gli stessi flag vanno nell'URL:
`index.html?play&hour=22`.

## Comandi

| A piedi | |
|---|---|
| WASD, mouse | muoviti, guarda |
| Shift / Spazio | corri / salta |
| F | sali su un'auto (anche con qualcuno dentro: lo tiri giù) |
| Click | pugno |
| E | interagisci: tagga un muro (tieni premuto), parla con chi dà le missioni, mangia / bevi, outfit, taglio |
| M | mappa grande |

| In auto | |
|---|---|
| WASD | guida · Spazio freno a mano · Shift nitro (sportive) |
| F | scendi (sotto i ~30 km/h) |
| , . | stazione radio · C camera · R raddrizza |

## Cosa c'è

- **Le Alte vere**: 8 × 8 pezzi da 400 m intorno a Piazza San Paolo (`tools/map/bake_map.gd`),
  caricati intorno al giocatore (`scripts/ula/open_world.gd`).
- **Attività reali** (`data/places.json`): 140 tra bar, kebab, pizzerie, alimentari etnici,
  phone center, barbieri, banche, distributori, scuole, chiese, la fabbrica Ceccato, la White House…
  Censimento in `data/places_research.md`, nomi parodia e slogan modificabili a mano in
  `data/places_overrides.json`, poi `python3 -I tools/map/build_places.py`. Ogni attività ha
  insegna (neon di notte), vetrina, tenda, oggetti per tipo (tavolini, cassette di frutta, palo
  del barbiere, spiedo del kebab), gente davanti che parla, musica dai locali.
- **Strade vive** (`scripts/ula/street_life.gd`): tag, sticker, murales e manifesti di eventi sui
  muri che danno sulla strada, festoni e lucine sulle vie principali, la partita di cricket al
  Parco Don Milani.
- **Traffico e gente**: auto vere (tutte guidabili) sulla rete stradale reale, auto parcheggiate,
  pedoni sui marciapiedi che scappano, cadono, si rialzano.
- **Polizia Locale** (`police.gd`): calore da 1 a 5 bombolette, volanti che inseguono sulle strade,
  BECCATO se ti fermano.
- **Graffiti** (`tags.gd`, `data/tag_spots.json`): 30 muri da taggare.
- **Storia** (`missions.gd`): 6 missioni con Zio Bepi, Rafi, Nova, Krux e DJ Kofi.
- **Radio** (`radio.gd`): Radio Alte (drill), Radio Bazar, Afro Ceccato, Dembow 246, musica
  originale generata da `tools/build_ula_audio.py`.
- Giorno / tramonto / notte che scorrono (1 ora di gioco = 75 s).

## Asset

- Graffiti, logo, sticker: `tools/graffiti/make_graffiti.py` (font OFL/Apache in `assets/fonts/ula/`).
- Musica ed effetti: `tools/build_ula_audio.py` (tutto sintetizzato).
- Auto: quelle di Vicenza Underground (`assets/cars/`) e il parco civile (`assets/traffic/`).
