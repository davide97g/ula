# World asset contract (Shinkai city kit)

Original procedural 3D assets for the city: building kit, rooftop clutter, street furniture, and NPC
traffic vehicles. Everything is generated headless in Blender from scripts in this repo. No brands,
logos, readable real names, real car models, real landmarks or people. Signs are blank panels
(`SignPanel`) that the game fills with its own neon text or LED shaders.

| What | Script | Output |
|---|---|---|
| Buildings + rooftop kit | `tools/blender/world/buildings.py` | `assets/world/buildings/<id>.glb`, `buildings_manifest.json` |
| Street furniture / road props | `tools/blender/world/props.py` | `assets/world/props/<id>.glb`, `props_manifest.json` |
| Traffic vehicles | `tools/blender/traffic/build_traffic.py` | `assets/traffic/<id>/<id>.glb`, `traffic_manifest.json` |
| Godot shaders made for these meshes | (hand-written) | `assets/world/shaders/window_glass.gdshader`, `assets/world/shaders/facade.gdshader` |

```
make world        # = blender -b --python tools/blender/world/build_world.py   (buildings + props)
make traffic      # = blender -b --python tools/blender/traffic/build_traffic.py
blender -b --python tools/blender/world/buildings.py -- --only pencil,mansion --render /tmp/prev
blender -b --python tools/blender/world/props.py -- --only lamp_single
blender -b --python tools/blender/traffic/build_traffic.py -- --only taxi --render /tmp/prev
blender -b --python tools/blender/world/preview_street.py -- --out /tmp/prev   # street vignette from the GLBs
```

Shared helpers: `tools/blender/world/wkit.py` (mesh builder with metre UVs, facade/window helpers,
anchors, export, manifest, preview materials). It imports `tools/blender/kit.py` read-only.
Previews (`--render`) are never part of the exported assets.

**Manifests are the source of truth for numbers.** Each `*_manifest.json` lists every node of every
file with its Godot-space position (`pos`), facing (`fwd` = node basis +Z) and glTF extras. Read them
at load time (or read the empties from the instanced scene) instead of hard-coding the values below.

## Common conventions

- Units: metres. glTF binary, exported with the standard Y-up conversion:
  Godot `(x, y, z)` = Blender `(x, z, -y)`.
- **Front = +Z in Godot.** For buildings and props that is the street side; for vehicles it is the
  nose. Left = +X. Origin on the ground (y = 0).
  - Buildings: centre of the nominal footprint.
  - Props: base centre or pole axis.
  - Vehicles: midway between the front and rear axle (like `docs/car-contract.md`).
- Mesh nodes have identity transforms (geometry already in asset space), except vehicle wheel
  meshes (see Traffic).
- Normals: smooth shading with sharp edges above 30°, exported as split normals. No tangents
  exported; Godot's importer generates them.
- Materials are identified by **exact name** and carry sensible default PBR values. Each GLB has its
  own copies. Override by name at import or at runtime, e.g. iterate surfaces and match
  `mesh.surface_get_material(i).resource_name`.
- **UV0** is in metres unless noted (world-aligned per face: on walls u runs left to right as seen
  from outside and v runs up; on roofs and floors it is (x, -z)). This lets tiling shaders work
  without stretching.
- **UV2** (`TEXCOORD_1`) carries data, not a lightmap unwrap:
  - `WindowGlass` / `ShopGlass`: window-grid cell size (bay width, storey height) in m.
  - `SignPanel`: panel size (w, h) in m.
  - Everything else: (0, 0).
  - **Do not import these GLBs with `meshes/light_baking = Static Lightmaps`**: that regenerates
    UV2 and destroys the data. The default import ("Static") keeps it.
- Empties (anchors):
  - Sign, lamp-lens and roof-slot empties: basis **+Z** = the direction the face or lens looks
    (outward normal), +Y up where possible.
  - Prop `light*` empties use Godot's light convention (-Z = light direction); see Props.
  - Size extras (`w`, `h` in m) travel as glTF extras. Godot 4.3+ imports them as node metadata
    (`node.get_meta("extras")`), and they are also in the manifests.
- glTF extras on building LOD0 nodes:
  - `kind`: suggested zone (`street` / `avenue` / `harbor`).
  - `footprint_w`, `footprint_d`, `height`, `desc`.
  - `footprint_note` (what sticks out of the nominal footprint).
  - `deck_height`, `platform_height`, `dock_height` where relevant.

## Buildings (`assets/world/buildings/`)

Each `<id>.glb` contains:

| Node | Kind | Notes |
|---|---|---|
| `<id>` | mesh | LOD0, full detail. Extras as above. |
| `<id>_lod1` | mesh | Simplified massing for distance: same silhouette, flat walls, one glass quad per window row. Uses the same UV/UV2 grid, so the same rooms are lit as on LOD0. Window bands sit 3 cm proud of the wall. |
| `sign_*` | empty | Centre of a blank `SignPanel` face. +Z = outward normal. extras `w`, `h`. |
| `light_red_*` | empty | Aviation obstruction light lens (a small `LightRed` box is modelled there). Blink it. |
| `lamp_*` | empty | Lamp points: entrance downlights, soffit lights, sign flood arms, door lamps. +Z = direction the lamp faces (mostly down). Put an OmniLight/SpotLight here at night, or nothing. |
| `light_wall_*` | empty | Wall-pack floodlights (warehouse). |
| `roof_slot*` | empty | Free flat roof spots for rooftop-kit pieces (+Z = up). |
| `entrance` | empty | Parking entrance at street level. |

Show exactly one of `<id>` / `<id>_lod1`. Use `visibility_range_end` on LOD0 and
`visibility_range_begin` on LOD1, with fade mode SELF and about 30 m of margin. Suggested switch
distances: ~180 m for street buildings, ~350 m for towers, the station and the department store.

### Building list (Godot space; footprint = nominal W (x) by D (z); bounds include balconies, signs, stairs)

| id | footprint W x D (m) | height (m) | bounds x / z (m) | tris LOD0 / LOD1 | zone |
|---|---|---|---|---|---|
| `tower_glass` | 38 x 30 | 136.3 | x -19.1..19.1, z -15.1..19.5 | 3298 / 564 | avenue |
| `tower_hotel` | 34 x 28 | 103.5 | x -17.0..17.0, z -14.0..20.0 | 6672 / 726 | avenue |
| `dept_store` | 48 x 36 | 42.2 | x -24.6..24.6, z -18.6..21.5 | 1343 / 155 | avenue |
| `station` | 84 x 15 | 16.4 | x -42.0..42.0, z -7.5..16.5 | 1662 / 418 | avenue |
| `midrise_tall` | 14 x 18 | 41.7 | x -7.1..7.1, z -9.1..10.6 | 2138 / 230 | avenue |
| `office70s` | 28 x 20 | 41.2 (roof 33.8 + sign) | x -14.2..14.2, z -10.2..10.2 | 3804 / 240 | street |
| `office70s_low` | 28 x 20 | 30.4 (roof 23 + sign) | x -14.2..14.2, z -10.2..10.2 | 2664 / 216 | street |
| `mansion` | 32 x 11 | 36.3 | x -16.0..16.0, z -9.8..7.0 | 5070 / 606 | street |
| `mansion_low` | 25.6 x 11 | 24.5 | x -12.8..12.8, z -9.8..7.0 | 2796 / 394 | street |
| `midrise` | 14 x 18 | 31.5 | x -7.1..7.1, z -9.1..10.6 | 1586 / 176 | street |
| `pencil` | 7.2 x 16 | 32.6 | x -3.6..4.9, z -8.0..9.6 | 1708 / 118 | street |
| `pencil_short` | 7.2 x 16 | 19.8 | x -3.6..4.9, z -8.0..9.6 | 960 / 78 | street |
| `parking` | 30 x 46 | 18.0 | x -18.5..15.1, z -23.1..25.1 | 1793 / 838 | street |
| `shops2` | 18 x 10 | 10.8 | x -9.3..9.3, z -5.6..10.2 | 976 / 66 | street |
| `shops3` | 10 x 12 | 12.1 | x -5.3..6.2, z -6.0..7.2 | 1380 / 86 | street |
| `warehouse` | 44 x 26 | 11.8 | x -22.5..22.5, z -13.5..17.5 | 484 / 108 | harbor |
| `harbor_shed` | 36 x 24 | 9.6 | x -18.3..18.3, z -12.0..12.8 | 152 / 70 | harbor |

What each one is:

- **tower_glass**: glass curtain-wall office tower.
  - Podium (0–14 m): stone piers, lobby glazing, a lit entrance canopy, and two ribbon-window floors.
  - Two chamfered shafts with light aluminium fin and spandrel grids. The first is 30 x 24 m (to
    82 m, 4.0 m storeys); the second, behind a setback, is 22 x 17 m (to 114 m).
  - Crown: an open fin frame with three `Emissive` LED bands, a mechanical core, a mast, and 5 red
    lights. Rooftop tanks and AC units sit on the podium and setback roofs.
- **tower_hotel**: generic hotel or office tower on a notched-corner plan.
  - Precast facade with recessed vertical window strips: per storey, a glass part and a `FacadeAlt`
    spandrel. Corner notches are fully glazed. 24 storeys of 3.3 m from 9 m.
  - Podium with a porte-cochère canopy and a 24 x 2.2 m sign band.
  - Glass penthouse plus a halo frame with `Emissive` edge lines and front/back crown sign faces.
- **pencil**: 7.2 m-wide "pencil" mixed-use building.
  - Shop and awning on the ground floor, with a sign band above.
  - 8 storeys with two wide windows each.
  - A stack of 7 projecting vertical sign boxes on the left of the front. Each box has two faces
    (`sign_v<k>_L` faces +X, `_R` faces -X) and is seen up and down the street.
  - Exterior steel switchback stair on the +X side near the back; AC units, rooftop tank,
    penthouse, downpipe.
  - `pencil_short`: 4 storeys, 3 sign boxes.
- **mansion**: residential slab ("mansion").
  - Front: 5 units per floor with continuous balconies (frosted `FacadeAlt` parapets, unit
    dividers, AC units), sliding doors and windows.
  - Back: open corridors with doors and corridor lamps, plus a stair/elevator core.
  - Ground floor: lobby glass and shutters. Rooftop tank.
  - `mansion_low`: 6 floors, 4 units.
- **office70s**: concrete office from the 1970s/80s.
  - Continuous ribbon windows (with mullions) between deep spandrels with drip ledges.
  - Pilotis ground floor recessed 2.4 m with lit soffit, penthouse, rooftop billboard frame
    (`sign_roof`, 13.8 x 4.3 m) with 4 flood-lamp arms.
  - `office70s_low`: 5 storeys.
- **midrise**: multi-tenant ("zakkyo") building. Every floor has a tenant sign band under its window
  (`sign_floor2..8`) and the front has a projecting full-height vertical sign (`sign_vert_L/R`).
  Shop at street level, tiled sides. `midrise_tall`: 10 floors.
- **dept_store**: department store.
  - Pilastered blank facade and a glazed chamfered corner atrium.
  - Giant sign panels: a vertical banner at the front-left corner (3.6 x 27 m), top bands on the
    front (28 x 4.8 m) and side (40 x 4.8 m), and a crown sign over the corner.
  - Show windows under a lit canopy, and a restaurant ribbon window on the top floor.
- **parking**: open parking structure, 4 decks of 3 m.
  - Concrete upturns with steel cable rails; columns.
  - A ramp lane on the +X side, visible through the open floors, cut out of the slabs.
  - `Emissive` strip lights under every slab, a ticket booth and barrier arm at the entrance, a
    rooftop deck with 3 lamp posts, and a stair tower on -X.
  - A tall blank vertical sign at the front-right for the parking mark.
- **station**: elevated railway station. The track axis runs along X, so place it parallel to the
  road, which it faces with +Z.
  - Viaduct: 9 pier pairs, deck at 9.2 m. Two side platforms (top at 10.3 m) with sloped canopies,
    lit soffits, fences and station-name boards (`sign_platform_*`, facing the tracks).
  - Two ballasted tracks with rails and catenary masts.
  - A glazed concourse under the deck (`sign_concourse`) and a stair housing that runs 9 m out to
    the street (`sign_entrance`).
- **shops2**: row of three 2-storey shops (6 m each). The middle shop has its roll shutter down; the
  others have lit fronts and awnings. Sign bands (`sign_shop0..2`), an upper floor with railings
  and AC units, and a tiled gable roof (`RoofTile`) with gutter and TV antenna.
- **shops3**: 3-storey corner shop.
  - Shopfronts on the front and +X side, with a tiled eave (hisashi) over them.
  - Sign bands on both streets and a 45° corner sign box (`sign_corner_L/R`).
  - Window grilles, AC units, rooftop tank.
- **warehouse**: harbour warehouse.
  - Corrugated `Cladding`, gable roof with ridge vents.
  - 4 roller doors at dock height (1.2 m) on a loading dock, with a cantilever canopy and lamps
    over the doors.
  - High strip windows, a 2-storey office annex at the -X end, and `sign_number` (place the
    warehouse number label there).
- **harbor_shed**: sawtooth-roof shed. North-light glazing faces -Z (back), with a big sliding
  door and side windows on the front.

### Rooftop kit (`assets/world/buildings/rooftop_kit.glb`)

The file holds templates, all at the origin (base centre on y = 0, +Z = front). Instance them by
mesh name onto `roof_slot*` empties or any flat roof (roof heights are in the manifest:
`roof_slot*.pos.y`). Child empties are named `<template>__<name>`.

| node | size x / y / z (m) | tris | child empties | what |
|---|---|---|---|---|
| `rt_water_tank` | 2.4 x 2.7 x 2.0 | 90 | – | FRP panel water tank on a steel stand |
| `rt_ac_cluster` | 6.0 x 2.0 x 1.9 | 196 | – | 3 top-discharge condensers on a base |
| `rt_cooling_tower` | 3.2 x 3.9 x 3.2 | 248 | – | round cooling tower |
| `rt_antenna` | 1.2 x 10.3 x 1.1 | 272 | `rt_antenna__light_red` | lattice mast, two dishes, red light |
| `rt_helipad` | 20.4 x 2.1 x 20.4 | 266 | `rt_helipad__light_pad_0..7` | raised 18 x 18 m emergency pad on 1.6 m legs: ring and H strips (`Reflector`), 8 pad lights (`Emissive`), edge net. Fits `tower_glass` / `tower_hotel` / `dept_store` roofs |
| `rt_billboard` | 12.0 x 6.5 x 3.5 | 324 | `rt_billboard__sign` (w 11.8, h 3.8), `rt_billboard__lamp_0..3` | rooftop billboard frame, catwalk, flood-lamp arms |
| `rt_penthouse` | 6.3 x 3.2 x 4.8 | 48 | `rt_penthouse__lamp` | stair/elevator penthouse, door on +Z |
| `rt_aviation_light` | 0.2 x 1.4 x 0.2 | 38 | `rt_aviation_light__light_red` | obstruction light on a post |
| `rt_railing_4m` | 4.0 x 1.1 x 0.05 | 40 | – | roof railing segment along X (tile it) |

### Building materials and the shaders they expect

| Material | What | UV0 / UV2 | Runtime shader |
|---|---|---|---|
| `Facade` | Main wall: render, tiles, precast, light aluminium fins on towers. Default colour is light warm grey. | metres / 0 | `assets/world/shaders/facade.gdshader` with per-instance `tint` from the zone wall palette (`ZONE_TONES` / `WALL_TONES`). `joint_u/v` give tile or panel joints, plus rain streaks, a damp street band and wetness. |
| `FacadeAlt` | Accent wall: stone podiums, frosted balcony parapets, spandrels, pilasters, dark bands | metres / 0 | same shader, darker tint |
| `Concrete` | Bare concrete: slabs, piers, decks, parking, reveals | metres / 0 | facade shader without joints (`joint_u = 0`), or StandardMaterial |
| `Cladding` | Corrugated metal (warehouses, sheds) | metres / 0 | facade shader with `ribs = 1` (ribs every 0.2 m along u) |
| `WindowGlass` | **All windows** (punched panes, ribbons, curtain walls, strips) | metres aligned to the window grid / **cell size (bay, storey)** | `assets/world/shaders/window_glass.gdshader`. Each UV2 cell is one room: lit in clusters along each storey, with varied colour temperature and level, a few strays, and an occasional flickering TV. Mullions are drawn at cell edges. The seed comes from the instance origin, so instances differ even in a MultiMesh. Suggested `lit_ratio`: avenue 0.55, street 0.45, residential 0.35, harbour 0.15. `night` 0..1 drives day/night. |
| `ShopGlass` | Ground-floor shop and lobby glazing (one cell = one shop bay) | same | the same shader with `lit_ratio ≈ 0.9`, `cluster = 1`, `energy ≈ 5`. Bright interiors. |
| `SignPanel` | Blank sign faces (sign bands, vertical boxes, crowns, billboards) | **0..1 per panel** / **(w, h) m** | game-supplied: `shaders/led_billboard.gdshader`, neon text (Label3D at the matching `sign_*` empty, about 2 cm in front along +Z), or a plain emissive colour. The default material is a faint white emissive. |
| `Emissive` | Light sources: LED crown bands, canopy downlights, strip lights, corridor and door lamps | metres / 0 | StandardMaterial3D emission (warm white, energy 3–6). Crown bands can hue-cycle. |
| `LightRed` | Aviation light lenses | – | `shaders/blink.gdshader` (red, about 1 Hz, duty 0.5) |
| `Trim` | Dark aluminium: frames, mullions, copings, sign box bodies, canopy fascias | metres / 0 | StandardMaterial (as imported) |
| `Metal` | Galvanised steel: stairs, rails, frames, tanks' stands, ducts, poles | metres / 0 | StandardMaterial |
| `Roof` | Flat roofs, metal pitched roofs, canopy tops | (x, -z) metres / 0 | StandardMaterial (dark, rough) |
| `RoofTile` | Kawara-style tiled roofs (shops) | metres / 0 | StandardMaterial; add ridges along v if wanted |
| `Shutter` | Roll shutters, warehouse roller doors | metres / 0 | StandardMaterial metal, ideally horizontal ribs every ~0.1 m along v |
| `Awning` | Shop awnings | metres / 0 | StandardMaterial, recolour per shop (deep red, navy, green, orange) |
| `Reflector` | Road paint on decks, barrier arm, helipad marks | metres / 0 | StandardMaterial (white) |

UV grid detail:
- On every `WindowGlass` / `ShopGlass` face, `floor(UV / UV2)` is a unique (column, storey) index
  within that wall, and each pane lies inside exactly one cell. Shaders must therefore not assume
  that v = 0 at the ground.
- The night shader keys the hash by the object-space normal, so the four walls of a building do
  not show the same lit pattern.

### Placing buildings (integration notes)

The current `track_builder.gd` makes boxes whose local -Z faces the road
(`Basis.looking_at(-r)`). The GLBs face the road with **+Z**, so use `Basis.looking_at(r, UP)`
(where `r` points from the road to the building), or rotate 180° about Y.

- **Setback:** the street face of the nominal footprint is at local z = +footprint_d/2. Things that
  stick out into the sidewalk (balconies, vertical signs, canopies, the station stair, the
  warehouse dock) reach `bounds_max.z` in the manifest. Place the origin at
  `kerb + r * (sidewalk_w + gap + bounds_max.z)` so nothing overhangs the kerb, or use
  `footprint_d/2` and accept that signs overhang the sidewalk, which is realistic for `pencil` and
  `midrise`.
- **Frontage:** use `bounds_max.x - bounds_min.x` as the occupied frontage. Rows of `pencil`,
  `midrise`, `shops2` and `shops3` can touch (0.2–0.4 m gaps). Their blank side walls are meant as
  party walls.
- **Zones:**
  - `street`: shops2, shops3, pencil, midrise, mansion, office70s, parking.
  - `avenue`: towers, dept_store, midrise_tall, station.
  - `harbor` / `dock`: warehouse, harbor_shed, plus containers and the crane from props.
  - `highway` (`low`): shops2, shops3, warehouse, parking.
  - Skyline second row: tower_glass, tower_hotel, midrise_tall and office70s with LOD1 only.
- **Variation without new meshes:**
  - Random 0/180° rotation is **not** allowed for street-facing rows (the front must face the road).
  - Mirroring (scale x = -1) is fine visually but flips the winding, so set `cull_mode` to
    disabled or don't mirror.
  - Vary per instance through the `tint` and `seed` instance uniforms, `lit_ratio` per zone, and
    the sign content.
  - Use rooftop-kit pieces on `roof_slot*`.
  - Do **not** scale non-uniformly: that breaks the metre UVs and the window grid.
- **Draw calls:**
  - Each building has about 10 material surfaces. For hundreds of buildings, either merge LOD0
    meshes per city chunk and per material (like `MeshBag`: append the transformed surface arrays),
    or use one `MultiMeshInstance3D` per (building id, LOD) per chunk.
  - Both keep the shaders working. `window_glass.gdshader` reads the instance origin from
    `MODEL_MATRIX` in `vertex()`, which is per-instance in a MultiMesh.
  - If meshes are *merged*, every building in a chunk shares one origin, so they all get the same
    seed. In that case also pass a per-building seed: bake it into COLOR or CUSTOM0 while merging,
    or vary `seed` per chunk.
- **Collision:** visual meshes only. Keep using the existing invisible walls / box shapes, built
  from the footprint (`footprint_w` x `footprint_d` x `height`).
- **Night lighting:** don't create real lights for every `lamp_*`. Use them for a handful of
  OmniLights near the camera path. Otherwise rely on `Emissive` plus the window shader.
  `light_red_*`: use emissive blink only (no lights).

## Props (street furniture & road props)

Build: `blender -b --python tools/blender/world/props.py [-- --only id1,id2] [--render <dir>] [--no-export]`
(previews: `tools/blender/world/props_preview.py`, never exported). Library use:
`import props; props.build_all(only=None, render_dir=None, export=True)` (resets the Blender scene per prop).

Output: `assets/world/props/<id>.glb`, one prop per file, plus `assets/world/props/props_manifest.json`
(`props.<id>`: `file`, `size_xyz` [W(x), H(y), D(z)] m, `aabb_min/max` (Godot space), `height`, `tris`,
`road`, `kerb_offset`, `nodes[]` with every node's Godot-space `pos`, `fwd` (= node basis +Z) and `extras`).
Read empty positions from the manifest or the GLB rather than hard-coding them.

### Conventions (all props)

- Godot space: +Y up, **front = +Z**, origin on the ground at the base centre (pole axis for poles/lamps/signals).
- **Road-edge props: the road is in front (+Z).** Place them with their basis +Z pointing from the kerb into the carriageway, origin `kerb_offset` metres behind the kerb line (on the sidewalk). Linear props (guardrail, guard pipe, sound wall, barrier) run along local **X**.
- One mesh node per file (`<id>`), identity transform, plus empties. No LOD node (props are small; use `visibility_range_end`).
- UV0 = metres (world-aligned box projection; in Godot u runs along the face, v grows upward) unless noted; UV2 = (0,0) except `SignPanel` faces.
- `SignPanel` faces: UV0 0..1 per panel in standard texture orientation ((0,0) = top-left as seen from the front), **UV2 = (width, height) m**. Blank; the game puts neon/LED shaders or Label3D on them. `sign_*` empties sit on the face centre, basis **+Z = outward face normal**, `extras {w, h}` (+ `double_sided: 1` when the same panel shows on the back).
- **Light empties** (`light*`): Godot light convention, **-Z = light direction** — a `SpotLight3D`/`OmniLight3D` parented with identity transform points the right way.
- **Lens / lamp empties** (`lamp_*`, `ped_*`, `lamp`, `light_red_*`): basis **+Z = direction the lens faces**.
- Material names are per file (each GLB carries its own copies). Colours are defaults; `Paint` is the recolourable one. Emission defaults: `Emissive` is lit (strength 4–8, glTF emissive_strength), `LampRed/Yellow/Green`, `PedRed/PedGreen` export with **emission 0** (game drives them), `LightRed` is lit (strength 8).
- MultiMesh: every prop is a single static mesh with no animation, so all are MultiMesh-safe (use one MultiMeshInstance3D per prop id; the surface materials come along). Small props (cones, posts, bollards, guardrails, manholes) are prime candidates; the crane / bridge / gantry are better as plain instances.

### Prop table (Godot-space numbers; W = X extent, D = Z extent)

| id | W x H x D (m) | tris | road side / kerb offset | materials (runtime intent) |
|---|---|---|---|---|
| `utility_pole` | 0.73 x 12.65 x 2.00 | 1616 | +Z / 0.4 | Concrete pole, Plastic+Rubber (yellow/black base guard), Metal (arms, braces, step bolts), Reflector (ceramic insulators, ID tag), Paint (service box) |
| `utility_pole_transformer` | 1.23 x 12.65 x 2.00 | 2932 | +Z / 0.4 | as above + Paint (two transformer cans on a -X bracket at 8 m, drop leads), Reflector cut-outs |
| `lamp_single` | 0.44 x 9.27 x 3.34 | 502 | +Z / 0.6 | Paint (pole+curved arm, recolour), Metal (base cover), Emissive (LED lens, underside of head) |
| `lamp_double` | 0.44 x 9.87 x 6.24 | 764 | median: arms ±Z / 0 | same; for medians |
| `traffic_signal` | 0.57 x 7.07 x 6.60 | 1040 | +Z / 0.5 | Paint (pole, arm, head body), Metal, Trim (visors, lens backs), LampGreen/LampYellow/LampRed, PedRed/PedGreen (blank, no figures), Plastic (push-button box) |
| `ped_bridge` | 26.2 x 6.95 x 27.2 | 3480 | spans the road along ±Z | Paint (girder, balusters, stairs), Concrete (deck/treads), Metal (handrails), Emissive (3 under-deck fixtures), SignPanel (girder face signs) |
| `guardrail_2m` | 2.00 x 0.85 x 0.28 | 192 | +Z / 0.3 | Paint (white W-beam, post), Metal (bolts), Reflector (amber delineator, emission 0) |
| `guardrail_4m` | 4.00 x 0.85 x 0.28 | 324 | +Z / 0.3 | same |
| `guardpipe_4m` | 4.00 x 0.96 x 0.12 | 240 | +Z / 0.3 | Paint (city guard pipe: 3 rails, posts) |
| `sound_wall` | 4.10 x 4.15 x 0.57 | 256 | +Z / 0 (on the parapet line) | Concrete (0.9 m sloped parapet), Metal (H post at x = -2, top cap), Paint (louvred absorbing panels 0.9–3.0 m), Glass (translucent 3.0–4.0 m) |
| `barrier_concrete` | 1.98 x 0.93 x 0.61 | 72 | either side / 0 | Concrete (Jersey profile), Rubber + Reflector (top delineator, both faces) |
| `vending_machine` | 1.01 x 1.83 x 0.77 | 1302 | front +Z faces the street; back against a facade | Paint (cabinet, recolour), Trim (bezel), Emissive (display backlight + button strips + coin display), Glass, SignPanel (header light box), ProductA/B/C (dummy cans), Metal |
| `bus_stop` | 4.43 x 2.89 x 1.75 | 470 | +Z / 0.6 (open side to the road) | Paint (frame, roof, bench legs), Metal (bench, rails, pole), Glass (back + -X side), Trim, SignPanel (+X light box both faces, round pole disc both faces, timetable box both faces), Emissive (roof light strip), Concrete (pole base) |
| `cone` | 0.38 x 0.70 x 0.38 | 222 | any | Plastic (orange-red), Reflector (2 bands) |
| `construction_barrier` | 1.60 x 1.14 x 0.76 | 364 | +Z faces traffic | Paint (yellow) + Rubber (black) diagonal stripes, Metal A-frames, Emissive (amber flasher — blink it at runtime) |
| `manhole` | 0.69 x 0.012 x 0.69 | 70 | any (on the road) | Metal; **top face UV 0..1** (centre 0.5,0.5) → fits `shaders/manhole.gdshader` directly. Place at road height + 0.005 |
| `post_delineator` | 0.11 x 1.06 x 0.12 | 180 | +Z / 0.3 | Paint (white post), Trim, Reflector (amber discs facing ±X = along the road; emission 0, raise it in headlights) |
| `post_flex` | 0.30 x 0.80 x 0.29 | 194 | any (lane separators) | Plastic (orange), Reflector bands, Rubber base |
| `bollard` | 0.20 x 0.90 x 0.20 | 192 | +Z / 0.3 | Metal, Reflector band |
| `tree_planter` | 5.3 x 7.1 x 5.7 | 1582 | +Z / 0.8 (planter centre) | Concrete (1.5 m square planter), Soil, Metal (grate), Bark, Foliage (single material; add wind/hue-noise shader) |
| `gantry` | 19.8 x 7.95 x 2.9 | 1388 | spans the road; sign faces +Z toward oncoming traffic | Paint (columns, truss), Concrete footings, Metal (sign backs, catwalk, light arms), Trim (sign frames), SignPanel (3 sign faces), Emissive (5 sign-light heads, facing up) |
| `container_20` | 6.12 x 2.60 x 2.45 | 1068 | any; doors at +X | Paint (corrugated walls, rails; recolour), Metal (castings, lock bars, hinges), Trim (floor) |
| `container_40` | 12.26 x 2.60 x 2.45 | 1420 | any; doors at +X | same |
| `harbor_crane` | 24.4 x 79.0 x 97.4 | 1416 | **waterside = +Z** (boom reaches +Z to 66 m); rails along X | Paint (red structure), FacadeAlt (white A-frame/stays/machinery house), Metal (wheels, trolley, ropes), Glass (empty tinted cab), LightRed (warning blocks), Emissive (flood heads) |

### Empties (Godot space)

- **Utility poles** (both variants, identical): wires run along **X**; anchors at insulator tips.
  `wire_anchor_hv0_0/1/2` (0.21, 12.10, 0.88 / 0.38 / -0.88), `wire_anchor_hv1_0/1/2` (0.21, 11.30, same Z),
  `wire_anchor_lv_0/1/2` (0, 9.78 / 9.48 / 9.18, 0.52), `wire_anchor_tel_0` (0, 6.97, -0.33).
  Connect same-named anchors of consecutive poles (catenary sag ≈ 0.5 m HV, 0.8 m LV/tel; radius 0.01–0.015 m). Pole spacing 25–35 m.
- **lamp_single**: `light` (0, 9.15, 2.76), points down. **lamp_double**: `light_F` (0, 9.75, 2.76), `light_B` (0, 9.69, -2.76).
- **traffic_signal**: arm overhangs **+Z** (to z = 6.4); the 3-lamp head hangs at z 4.4–5.2, **lenses face -X** (seen by cars travelling +X). Japanese order: green nearest the pole, red outermost.
  `lamp_green` (-0.165, 5.45, 4.4), `lamp_yellow` (-0.165, 5.45, 4.8), `lamp_red` (-0.165, 5.45, 5.2), fwd (-1,0,0).
  `ped_red` (0, 2.92, 0.40), `ped_green` (0, 2.58, 0.40), fwd +Z (across the road). For traffic flowing -X, rotate the prop 180° about Y and place it on the other kerb.
- **ped_bridge**: deck runs along **Z** from -13.6 to 13.6 (walking surface y = 5.75, clearance under girder 5.0, 3.0 m wide in X); columns at z = ±12 (r 0.32), stairs (2 x 17 steps + 1.4 m landing, 2.0 m wide, solid stringer parapets) run along X on the sidewalks: at the **-Z end** (z ≈ -11.4 … -13.6) they descend toward **+X**, at the **+Z end** (z ≈ +11.4 … +13.6) toward **-X**, reaching x = ±13.1 at ground level. The carriageway must fit inside |z| < 10.5; sidewalks at both ends need ≥ 2.5 m width and ~13 m of free length along X. `light_0/1/2` (0, 4.93, 6 / 0 / -6) down; `sign_A` (-1.563, 5.405, 0) fwd -X, `sign_B` (1.563, 5.405, 0) fwd +X, `{w: 5.0, h: 0.55}`.
- **gantry**: columns at x = ±9.2 (clear span ≈ 17.9 m), sign bottoms at y = 5.25. `sign_0` (-5.4, 6.5, 1.024) `{w 4.6, h 2.5}`, `sign_1` (0.2, 6.5, 1.024) `{w 5.4}`, `sign_2` (5.6, 6.5, 1.024) `{w 3.8}`, fwd +Z. `light_sign_0..4` at y 5.1, z 1.87, **aimed up** (-Z = +Y).
- **bus_stop**: `light` (0, 2.5, 0.65) down; `sign_lightbox` (1.835, 1.225, -0.08) fwd +X `{w 1.02, h 1.83, double_sided}`; `sign_disc` (-2.375, 2.6, 0.6) fwd -X `{w 0.54, h 0.54, double_sided}`.
- **vending_machine**: `light` (0, 1.25, 0.41), aimed at the street (+Z): add a small OmniLight/SpotLight (energy ~1, range 3 m, cool white).
- **construction_barrier**: `lamp` (0, 1.07, 0), fwd +Z; blink the `Emissive` surface (e.g. `shaders/blink.gdshader`).
- **harbor_crane**: `light_red_apex` (0, 78.8, 12.25), `light_red_tip_L/R` (±9.8, 45.7, 65.85), `light_red_mh_L/R` (±8.7, 50.6, -30.45) (slow red blink, omni); `light_white_0..9` at y 40.58 under the girders, z ∈ {55.25, 40.25, 23.25, 0, -15.25}, x ±7.8, aimed down (floodlights, range ~50 m).

### Integration notes

- Japan drives on the left: put `traffic_signal` on the left kerb before a junction, arm over the lanes; its head faces approaching traffic (-X in prop space).
- Guardrails/guard pipes tile along X: guardrail_4m posts at x = ±1, guardrail_2m post at x = 0, so segments placed every 4 m (or 2 m) keep a 2 m post rhythm; guardpipe_4m posts at ±1. Run ends have no end post/terminal.
- `sound_wall` tiles every 4 m along X (its single H-post is at x = -2; add one extra post at the run end if needed). Put it on expressway edges with +Z toward the carriageway.
- Containers stack every 2.591 m (y) exactly; `container_20` x2 end-to-end = one 40 ft footprint (+0.076 m gap).
- `harbor_crane`: rails along X under the legs at z = ±15.25 (gauge 30.5 m), legs at x = ±9; the quay edge should be at z ≈ +17…+20 so the boom (+Z) is over the water.
- `tree_planter`: Foliage is a single closed-blob canopy (backface culling fine). Canopy spans ~5.5 m; keep 6–8 m spacing.
- All glass (`Glass`) is BLEND alpha; `WindowGlass` is not used by props.

## Traffic vehicles (`assets/traffic/<id>/<id>.glb`)

Built by `tools/blender/traffic/build_traffic.py` (helpers in `tools/blender/traffic/vkit.py`, shared
`tools/blender/world/wkit.py`, read-only `tools/blender/kit.py`). Rebuild headless only:

```
blender -b --python tools/blender/traffic/build_traffic.py                         # all 7 types
blender -b --python tools/blender/traffic/build_traffic.py -- --only taxi,bus      # some types
blender -b --python tools/blender/traffic/build_traffic.py -- --render <dir>       # + preview PNGs
```

Every run also merges `assets/traffic/traffic_manifest.json` (key `vehicles` → per type: dimensions,
default colours, every node with its Godot-space position, forward axis, triangles and materials).
Read numbers from the manifest rather than hard-coding them.

All designs are original, Japanese-market, early-2000s in flavour: no badges, logos, readable text
or plates with characters; no occupants (tinted glass, empty dark cabin with seat backs and a dash).

### Frame (identical to docs/car-contract.md)

| | Blender (authoring) | glTF / Godot |
|---|---|---|
| Up | +Z | **+Y** |
| Front | -Y | **+Z** |
| Left | +X | **+X** |
| Origin | on the ground, midway between the front axle and the rearmost axle | same |

`scripts/world/traffic.gd` already instances `res://assets/traffic/<id>/<id>.glb` and rotates it
180° about Y (its traffic frame drives toward -Z). That stays correct for all seven types.

### Nodes (all at the scene root unless noted)

| Node | Kind | Notes |
|---|---|---|
| `body` | mesh | Whole vehicle except the wheels: shell, glass, lamps, bumpers, mirrors, chassis, cargo body, dark interior. Identity transform. |
| `wheel_FL`, `wheel_FR`, `wheel_RL`, `wheel_RR` | empty | Wheel centre. Axle along local X, identity rotation. Steer the front wheels by rotating `wheel_F*` about Y. |
| `wheel_XX_mesh` | mesh, **child of `wheel_XX`** | Tyre + rim, origin at the wheel centre, identity local transform. **Spin it**: `rotation.x += v / wheel_radius * delta` (v > 0 moving forward = toward the asset's +Z; a positive X rotation rolls the top of the wheel toward +Z). Right-side meshes are mirrored geometry (no negative scale), hub always outboard. Left and right axles share one mesh resource per side. |
| `headlight_L/R` | empty | Front lens centres (L = +X). Basis +Z points forward: aim a SpotLight3D along +Z here. |
| `taillight_L/R` | empty | Rear lens centres. Basis +Z points backward (out of the lens). |
| `hazard_FL/FR/RL/RR` | empty | Where to show blinking amber hazard/indicator lamps (front corner lamps / tail clusters). +Z points out of the vehicle. |
| `roof_lamp` | empty, `taxi` only | Centre of the roof sign (andon). The lamp is 0.44 m wide, 0.15 m deep (faces at local z ±0.075), 0.20 m tall. Put a Label3D (e.g. 空車) 0.08 m in front of it along +Z, or tint its `Emissive`. |
| `dest_board` | empty, `bus` only | Centre of the destination board face (1.50 × 0.22 m), facing +Z. The board mesh is blank `Emissive`; put the route text as a Label3D ~0.01 m along +Z (the current placeholder code puts one at y 2.95 – move it to this empty). |
| `beacon` | empty, `garbage` only | Amber roof beacon (`Emissive` cylinder r 0.07 m) – make it rotate/blink. |

Dual rear wheels (`truck`, `garbage`, `bus`): `wheel_RL/RR` is the centre between the two tyres;
the mesh contains both tyres (spacing 0.25 / 0.22 / 0.30 m) and spins as one.

Normals: smooth with crisp creases (custom split normals). UVs are **not** meaningful on vehicles
(the body has none); colour the vehicle through materials only.

### Materials (exact names)

| Material | Use | Suggested runtime treatment |
|---|---|---|
| `Paint` | Main body colour (cab on trucks). | Recolour per instance (StandardMaterial3D albedo, or `shaders/car_paint.gdshader`). |
| `Livery` | Second colour: taxi lower half, bus belt stripe and bumper band, box-truck cargo box (aluminium), packer body + hopper. | Recolour per fleet. |
| `Trim` | Black plastic/rubber: bumpers on taxi/kei/trucks, B-pillars, window seals, grilles, wheel-arch liners, chassis, mirrors arms, side guards, door seams. | Static dark. |
| `Glass` | Side/rear windows and windshields (dark tint). glTF BLEND, double-sided, alpha 0.82. | `shaders/car_glass.gdshader` works; keep it dark (no occupants). |
| `Headlight` | Clear lenses: headlamps, front indicators/fogs, reverse lamps, front/top marker lamps. | Emission off by day; at night ~3–8 energy warm white. |
| `Taillight` | Red lenses (tail clusters, high stop lamps, rear markers). | Emission ~1.5 (tail) / ~5 (braking). |
| `Chrome` | Reflector bowls behind every lens, grille bars, bumper strips, door handles, lock bars, fuel tank, wheel nuts/hub caps. | Static. |
| `Interior` | Dark cabin liner (inward-facing), seat backs, dash. | Static, very dark. |
| `Plate` | Blank licence plates (white; `kei` default is yellow like real kei plates). No characters. | Static; optional tiny decal. |
| `Emissive` | Taxi roof lamp, bus destination board, garbage-truck beacon. Exported glowing warm white (strength 2). | Drive from code (on/off, tint). |
| `Tire`, `Rim` | Wheels only (in `wheel_*_mesh`). | Static. |

Default export colours (`Paint` / `Livery`): kei #f0f0ec / –, hatch #a3202a / –, taxi #e7c13d / #1f3a2d,
minivan #8f99a3 / –, truck #eef0f0 / #c3c8cc, garbage #e9ebe6 / #2f7a4c, bus #ecece8 / #2a6fb0.

### Per-type numbers (Godot space; metres)

`wheel_FR`/`RR` mirror X of the `_L` values; `headlight_R`/`taillight_R` mirror X too.
"Body L/W" = bumper to bumper / body side to side (mirrors excluded); "overall" includes mirrors.
"Centre z" is the Z of the body's bounding-box centre relative to the origin (use it to offset a
collision box; it flips sign after traffic.gd's 180° rotation).

| | `kei` | `hatch` | `taxi` | `minivan` | `truck` | `garbage` | `bus` |
|---|---|---|---|---|---|---|---|
| Character | kei box van, sliding door rail | compact 5-door hatch | 4-door sedan taxi, fender mirrors, roof lamp, two-tone | tall one-box, sliding door, roof rails | cab-over 4 t box truck, aluminium box | 2 t cab-over packer (rear loader) | low-floor city bus, 2 kerb-side (+X) doors |
| Body L / overall | 3.47 / 3.48 | 4.01 / 4.01 | 4.68 / 4.69 | 4.79 / 4.80 | 7.51 / 7.64 | 5.67 / 5.69 | 10.89 / 11.42 |
| Body W / overall | 1.475 / 1.66 | 1.67 / 1.89 | 1.70 / 1.80 | 1.70 / 1.89 | 2.30 / 2.70 | 1.86 / 2.13 | 2.49 / 2.57 |
| Height (roof / max) | 1.89 | 1.51 / 1.62 antenna | 1.52 / 1.74 lamp | 1.87 / 1.90 rails | 3.20 | 2.50 | 3.04 / 3.27 aircon |
| Wheelbase | 2.35 | 2.45 | 2.70 | 2.85 | 4.20 | 2.80 | 5.60 |
| Track front / rear | 1.30 | 1.44 | 1.46 | 1.47 | 1.70 / 1.60 (dual centre) | 1.40 / 1.32 (dual) | 2.06 / 1.80 (dual) |
| Wheel radius | 0.28 | 0.29 | 0.305 | 0.31 | 0.40 | 0.36 | 0.48 |
| `wheel_FL` | (0.65, 0.28, 1.175) | (0.72, 0.29, 1.225) | (0.73, 0.305, 1.35) | (0.735, 0.31, 1.425) | (0.85, 0.40, 2.10) | (0.70, 0.36, 1.40) | (1.03, 0.48, 2.80) |
| `wheel_RL` | (0.65, 0.28, -1.175) | (0.72, 0.29, -1.225) | (0.73, 0.305, -1.35) | (0.735, 0.31, -1.425) | (0.80, 0.40, -2.10) | (0.66, 0.36, -1.40) | (0.90, 0.48, -2.80) |
| `headlight_L` | (0.46, 0.685, 1.755) | (0.44, 0.625, 2.04) | (0.53, 0.645, 2.23) | (0.47, 0.645, 2.305) | (0.76, 0.66, 3.25) | (0.58, 0.60, 2.52) | (0.53, 0.74, 5.28) |
| `taillight_L` | (0.60, 0.74, -1.70) | (0.62, 0.83, -1.92) | (0.52, 0.79, -2.43) | (0.64, 0.80, -2.455) | (0.95, 0.62, -4.27) | (0.82, 0.93, -3.14) | (0.80, 0.90, -5.58) |
| Extra empty | – | – | `roof_lamp` (0, 1.64, -0.30) | – | – | `beacon` (0, 2.30, 1.21) | `dest_board` (0, 2.71, 5.28) |
| Centre z | +0.03 | +0.07 | -0.10 | -0.06 | -0.56 | -0.35 | -0.15 |
| Tris total | 15.9k | 15.9k | 15.9k | 17.1k | 14.1k | 13.4k | 17.2k |
| `body` / one front wheel / one rear wheel | 9.9k / 1.5k / 1.5k | 9.5k / 1.6k / 1.6k | 10.9k / 1.3k / 1.3k | 10.8k / 1.6k / 1.6k | 8.3k / 1.2k / 1.7k | 7.6k / 1.2k / 1.7k | 11.8k / 1.1k / 1.6k |

### Suggested `traffic.gd` KINDS update

The collision box in traffic.gd is centred on the origin; the truck/garbage/bus bodies sit ~0.15–0.56 m
toward the rear (see "Centre z"). Suggested table (len/w/h = body box for collision and lane logic):

```gdscript
const KINDS := {
	"kei":     {"len": 3.47, "w": 1.48, "h": 1.89, "wheelbase": 2.35, "v": [12.0, 16.0], "weight": 4},
	"hatch":   {"len": 4.01, "w": 1.67, "h": 1.51, "wheelbase": 2.45, "v": [13.0, 18.0], "weight": 3},
	"taxi":    {"len": 4.68, "w": 1.70, "h": 1.52, "wheelbase": 2.70, "v": [13.0, 18.0], "weight": 4},
	"minivan": {"len": 4.79, "w": 1.70, "h": 1.87, "wheelbase": 2.85, "v": [12.0, 17.0], "weight": 3},
	"truck":   {"len": 7.51, "w": 2.30, "h": 3.20, "wheelbase": 4.20, "v": [11.0, 15.0], "weight": 2},
	"garbage": {"len": 5.67, "w": 1.86, "h": 2.50, "wheelbase": 2.80, "v": [9.0, 12.0],  "weight": 1},
	"bus":     {"len": 10.89, "w": 2.49, "h": 3.04, "wheelbase": 5.60, "v": [10.0, 13.0], "weight": 1},
}
```

`_add_lights()` hard-codes the hazard / beam positions from len/w; with the GLBs prefer the
`headlight_*`, `taillight_*` and `hazard_*` empties (`model.get_node("hazard_FL").position`, then
rotate by the model's 180°). In tunnels keep substituting `truck` for `bus` as today if wanted.

### Integration notes

- Instancing: each vehicle is ~13–17k triangles in 5 meshes (body + 4 wheels); fine as normal
  instanced scenes for 10–40 cars. Set `visibility_range_end` ~400–600 m on `body` and ~150 m on the
  wheel meshes (they are hard to see further away). No LOD meshes are provided.
- Night: set `Headlight` emission + a SpotLight3D at the `headlight_*` empties (the current
  `_add_lights` beam works), `Taillight` emission, and the `Emissive` parts (taxi lamp, bus board,
  beacon). Materials are shared per GLB, so per-instance colour changes need
  `set_surface_override_material` (or `material_override` on a duplicate) on `body`.
- Bus doors only exist on the left/kerb side (+X), matching left-hand traffic.

## Shaders shipped with the kit (`assets/world/shaders/`)

- `window_glass.gdshader`: for `WindowGlass` / `ShopGlass`. See the building materials table.
  - Uniforms: `lit_ratio`, `stray_ratio`, `cluster`, `energy`, `night`, `mullion_w`, four room
    colours, glass colour/roughness/metallic, and an optional `instance uniform float seed`.
  - It needs only UV/UV2 and the model matrix, so it works on instances, MultiMesh and merged meshes
    (with the seed caveat above).
- `facade.gdshader`: for `Facade` / `FacadeAlt` / `Concrete` / `Cladding`.
  - Uniforms: `base_color`, `instance uniform vec3 tint`, `joint_u/v`, `joint_dark`, `streaks`,
    `ribs` (cladding), `wetness`.
- Neither shader could be compile-checked headless: Godot's `--headless` uses the dummy renderer,
  which doesn't compile shaders. Open them once in the editor, or run the game, before wiring them in.
- The Blender previews use node-graph approximations of the same logic (`wkit.preview_window_glass`).

## How the preview renders are made

- `buildings.py --render <dir>`: per building, a night 3/4 view, a dusk view and a LOD1 view, plus a
  rooftop-kit lineup.
- `props.py --render <dir>`: dusk lineups and night vignettes.
- `build_traffic.py --render <dir>`: day lineups, 3/4 views and night shots.
- `preview_street.py --out <dir>`: re-imports the exported GLBs, so it also round-trips the export.
  It builds a wet night street with buildings on both sides, kerb props, and traffic in the
  left-hand lanes.

## Known limitations

- Buildings carry no textures. All surface detail is geometry plus the shaders above. Without
  `facade.gdshader`, walls are flat colours.
- No interior geometry behind windows. Rooms are emissive cells only (no parallax).
- One fixed design per building id (plus 4 storey-count variants). Variety comes from tint, seed,
  lit ratio, signs and rooftop pieces.
- Party walls of `pencil`, `midrise`, `shops2` and `shops3` are blank. If one is exposed at a
  corner, prefer `shops3`, the corner building.
- No collision meshes are exported for buildings. The vehicles' and props' collision is up to the game.
- Vehicles have no LOD meshes. Wheel meshes are separate draw calls.
