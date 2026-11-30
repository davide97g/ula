# Graffiti art – credits

All images in this folder (`tag_*`, `piece_*`, `logo_ula`, `stencil_*`, `spot_marker`, `ui_brush`, `wall_grime`)
are generated procedurally by `tools/graffiti/make_graffiti.py` (Python, Pillow + numpy). No third-party artwork.
`_contact.png` is a preview sheet, not shipped.

Rebuild:

    python3 -m venv build/gfx-venv && build/gfx-venv/bin/pip install pillow numpy
    build/gfx-venv/bin/python -I tools/graffiti/make_graffiti.py          # all
    build/gfx-venv/bin/python -I tools/graffiti/make_graffiti.py tag_03   # only names starting with tag_03

## Fonts (in `assets/fonts/ula/`, downloaded from github.com/google/fonts)

| Font | Copyright | License | Source |
| --- | --- | --- | --- |
| Sedgwick Ave Display | 2017 The Sedgwick Ave Project Authors | SIL OFL 1.1 (`OFL-SedgwickAveDisplay.txt`) | google/fonts `ofl/sedgwickavedisplay` |
| Bungee | 2023 The Bungee Project Authors (David Jonathan Ross) | SIL OFL 1.1 (`OFL-Bungee.txt`) | google/fonts `ofl/bungee` |
| Bungee Shade | 2023 The Bungee Project Authors (David Jonathan Ross) | SIL OFL 1.1 (`OFL-BungeeShade.txt`) | google/fonts `ofl/bungeeshade` |
| Rubik Dirt | 2020 The Rubik Filtered Project Authors | SIL OFL 1.1 (`OFL-RubikDirt.txt`) | google/fonts `ofl/rubikdirt` |
| Rubik Spray Paint | 2020 The Rubik Filtered Project Authors | SIL OFL 1.1 (`OFL-RubikSprayPaint.txt`) | google/fonts `ofl/rubikspraypaint` |
| Permanent Marker | Font Diner | Apache License 2.0 (`LICENSE-PermanentMarker.txt`) | google/fonts `apache/permanentmarker` |

Used by the generator: Sedgwick Ave Display, Bungee, Rubik Dirt, Permanent Marker. Bungee Shade and
Rubik Spray Paint are bundled for in-game UI text (same licenses).
