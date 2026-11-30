# Car asset contract

Cars are generated procedurally by `tools/blender/build_cars.py` (shape specs in
`tools/blender/car_specs.py`, shared helpers in `tools/blender/kit.py`). Rebuild headless only:

```
blender -b --python tools/blender/build_cars.py                     # all cars
blender -b --python tools/blender/build_cars.py -- --car raijin      # one car
blender -b --python tools/blender/build_cars.py -- --car kaze --render /tmp/out   # + preview PNGs
```

Output: `assets/cars/<id>/<id>.glb` (glTF binary, modifiers applied, standard Y-up conversion).
No car carries badges, logos, brand names, emblems or text, and none has occupants (dark tinted glass, empty cabin).
The first seven cars are original designs; the second set (`rs3` … `huracan`) are silhouettes inspired by real cars,
recognisable by proportions, lamp and grille shapes only.

## Coordinate frames

| | Blender (authoring) | glTF / Godot (what the game sees) |
|---|---|---|
| Up | +Z | **+Y** |
| Car front | -Y | **+Z** |
| Car left | +X | **+X** |
| Car right | -X | **-X** |
| Origin | on the ground, midway between the axles | same |

Conversion is the exporter's standard one: Godot `(x, y, z)` = Blender `(x, z, -y)`. Units are metres.

> **Note on "forward":** with the authoring frame above (front -Y, left +X), the imported car
> faces **+Z** in Godot, not -Z. That is the native forward of `VehicleBody3D`. If a script expects
> -Z forward, rotate the instanced car scene 180° about Y. Don't flip only the meshes, because the
> left/right empties and the rim orientation depend on this frame.

## Top-level nodes

All nodes sit at the scene root. Mesh nodes have an identity transform; their geometry is already in car space.

| Node | Kind | Notes |
|---|---|---|
| `body` | mesh | Base shell, greenhouse, lamps, mirrors, wipers, handles, fuel cap, wheel-well liners, floor, dark interior. It has **no** hood, bumper or skirt surface; those come from the slots below. |
| `bumper_f_0..3` | mesh | Front bumper. 0 = stock, 1 = lip + splitter, 2 = bigger intakes + splitter + 1 canard per side, 3 = big intakes, deep splitter with end plates, 2 canards per side. |
| `bumper_r_0..3` | mesh | Rear bumper. 0 = stock (black valance, blank plate recess, exhaust cut-outs), 1 = 3-fin diffuser, 2 = 5 fins + side vents, 3 = 7 tall fins + big vents. |
| `skirt_0..3` | mesh | Side skirts (both sides in one mesh). 0 = stock, 1 = deeper, 2 = deeper + black blade, 3 = deepest + blade + air-curtain vents. |
| `spoiler_0..5` | 0 = **empty node**, 1..5 mesh | 1 = lip, 2 = ducktail, 3 = mid wing, 4 = big GT wing on uprights, 5 = tall twin-plane wing. On `kaze` (hatchback), 1 and 2 are a roof-edge lip and an extended roof spoiler with side plates. |
| `hood_0..2` | mesh | 0 = stock, 1 = louvred vents, 2 = power bulge + scoop. |
| `roof_scoop_0..1` | 0 = empty node, 1 = mesh | Roof scoop. |
| `exhaust_0..2` | mesh | 0 = small single tip, 1 = big single cannon, 2 = twin tips. All exit at the right-rear (-X) bumper cut-out. |
| `widebody_0..2` | 0 = **empty node**, 1..2 mesh | Over-fenders laid over the body around all four arches (both sides in one mesh). 1 = bolt-on flares in black `Trim` with `Chrome` rivets (lip ≈ 0.048 m out), 2 = full widebody in `Paint` (lip ≈ 0.078 m out, bigger radius, plus a sill strake joining the arches). The wheels must move out with them: **+0.03 m (1) / +0.055 m (2) per side** (`CarStats.WIDEBODY_TRACK`, `build_cars.py WIDE_TRACK`). |
| `popup_L`, `popup_R` | mesh, **optional** (`hibana` only) | Pop-up headlight pods, closed. Unlike every other mesh, the node has a translation: its **origin is the hinge** (rear top edge of the lid, axle along X). Rotate **-60° about local X** to raise them (front edge up); the lens (`Headlight`) then faces +Z. `headlight_L/R` sit at the raised lens centres. A dark `Trim` well under each lid is part of `body`. |
| `tire` | mesh template | At the origin, axle along X. |
| `rim_0..5` | mesh templates | At the origin, face toward **+X** (outboard for the left wheels). 0 = concave 5-spoke, 1 = cross-laced multi-spoke mesh, 2 = 6 split spokes, 3 = deep-dish 8-spoke with stepped lip, 4 = turbine/disc, 5 = 10 thin spokes. |
| `brake_disc` | mesh template | At the origin. Disc centre is 0.03 m inboard (-X) of the wheel centre. |
| `caliper` | mesh template | Placed behind the axle (toward the car's rear), straddling the disc. It should not spin with the wheel. |
| `wheel_FL/FR/RL/RR` | empty | Wheel centres. Axle along X. |
| `headlight_L/R`, `taillight_L/R` | empty | Lens centres. |
| `exhaust_tip` | empty | Centre of the exhaust exit (same point for all 3 exhaust variants; twin tips sit ±0.045 m either side of it in X). |
| `underglow` | empty | Floor centre, height 0.15. |
| `cam_bonnet` | empty | Bonnet camera, about 0.1 m above the hood and 0.3 m ahead of the cowl. |

Show exactly one node per slot (`bumper_f_*`, `bumper_r_*`, `skirt_*`, `spoiler_*`, `hood_*`,
`roof_scoop_*`, `exhaust_*`, `widebody_*`). Every variant shares its boundary with `body` exactly: the parts are cut
from one continuous surface, and their normals were computed on the whole car before splitting. There
are no gaps and no z-fighting.

Wheels: instance `tire`, one `rim_k`, `brake_disc` and `caliper` under each `wheel_*` empty. For
the right side (`wheel_FR`, `wheel_RR`, X < 0), mirror them with scale X = -1 so the rim face points outboard.

## Materials (exact names)

| Material | Use | glTF |
|---|---|---|
| `Paint` | Every painted panel, including on variants. Recolour it at runtime. | opaque, single-sided |
| `Trim` | Black plastic: grilles, intakes, window frames and seals, cowl, panel-gap grooves, wing elements, uprights | opaque |
| `Glass` | Windows (dark tint) | BLEND, double-sided |
| `Headlight` | Headlight lenses and the reverse-light segment of the tail lamps (clear) | BLEND, double-sided |
| `Taillight` | Red tail-lamp lenses | BLEND, double-sided |
| `Chrome` | Reflector bowls, exhaust tips, mirror glass, brake disc | opaque |
| `Interior` | Dark cabin (seats, dash, headliner, door cards), barely visible through the glass | opaque |
| `Tire` | Tyre | opaque |
| `Rim` | Rims | opaque |
| `Caliper` | Brake caliper | opaque |

Normals are exported as custom split normals. They are smooth across panels, with crisp edges at
real creases (panel gaps, lamp recesses, window gaskets). UVs are not meaningful; project vinyls in object space.

## Per-car numbers (Godot space: +Y up, front = +Z, left = +X)

Wheel empties are symmetric: `wheel_FL` = (track/2, radius, wheelbase/2), FR mirrors X, the rear
ones mirror Z. `headlight_R`/`taillight_R` mirror X of the `_L` value. `underglow` is (0, 0.15, 0)
on every car. Triangles count all nodes and all variants (widebody included).

| | `kaze` | `hibana` | `raijin` | `arashi` | `shiden` | `tsurugi` | `yozora` |
|---|---|---|---|---|---|---|---|
| Character | compact 3-door hatch, FWD | tiny 2-seat RWD coupe, pop-up lamps | long-hood 2+2 coupe, RWD drift | upright 4-door AWD rally sedan, stock hood scoop, mud flaps | wide AWD GT coupe, blistered arches | long low wide fastback, RWD V8, huge hips | mid-engine wedge, side intakes, louvred engine lid |
| Length | 4.03 m | 3.70 m | 4.48 m | 4.54 m | 4.55 m | 4.81 m | 4.54 m |
| Width with mirrors | 1.88 m | 1.79 m | 1.90 m | 1.91 m | 1.89 m | 1.97 m | 2.00 m |
| Height | 1.335 m | 1.158 m | 1.265 m | 1.420 m | 1.318 m | 1.235 m | 1.112 m |
| Wheelbase | 2.50 m | 2.30 m | 2.56 m | 2.64 m | 2.64 m | 2.80 m | 2.62 m |
| Track (stock) | 1.490 m | 1.400 m | 1.504 m | 1.530 m | 1.580 m | 1.600 m | 1.620 m |
| Wheel radius | 0.310 m | 0.300 m | 0.320 m | 0.322 m | 0.326 m | 0.335 m | 0.325 m |
| Tyre width / rim bead radius | 0.205 / 0.216 | 0.195 / 0.203 | 0.225 / 0.229 | 0.235 / 0.229 | 0.245 / 0.229 | 0.255 / 0.241 | 0.255 / 0.241 |
| `wheel_FL` | (0.745, 0.310, 1.250) | (0.700, 0.300, 1.150) | (0.752, 0.320, 1.280) | (0.765, 0.322, 1.320) | (0.790, 0.326, 1.320) | (0.800, 0.335, 1.400) | (0.810, 0.325, 1.310) |
| Pop-ups | – | `popup_L/R` | – | – | – | – | – |
| Triangles | ≈59.3k | ≈58.6k | ≈62.0k | ≈64.0k | ≈63.1k | ≈63.9k | ≈62.0k |

### Real-car-inspired set

| | `rs3` | `m3e46` | `giulia` | `rs6` | `m5` |
|---|---|---|---|---|---|
| Character | 5-door AWD hot hatch, single-frame grille shape, flared arches, roof spoiler lip | 2000s RWD coupe, power-dome bonnet, twin kidney shapes, fender gills | RWD sports saloon, triangular grille shape, short overhangs | long AWD performance estate, flared arches, lamps joined by a black strip | big AWD sports saloon, twin kidney shapes |
| Length | 4.40 m | 4.49 m | 4.65 m | 5.00 m | 4.96 m |
| Width with mirrors | 1.91 m | 1.88 m | 1.91 m | 1.95 m | 1.94 m |
| Height | 1.428 m | 1.372 m | 1.430 m | 1.458 m | 1.469 m |
| Wheelbase | 2.63 m | 2.73 m | 2.82 m | 2.93 m | 2.98 m |
| Track (stock) | 1.560 m | 1.510 m | 1.560 m | 1.660 m | 1.600 m |
| Wheel radius | 0.320 m | 0.320 m | 0.330 m | 0.365 m | 0.350 m |
| Tyre width / rim bead radius | 0.255 / 0.241 | 0.235 / 0.229 | 0.255 / 0.241 | 0.285 / 0.279 | 0.275 / 0.254 |
| `wheel_FL` | (0.780, 0.320, 1.315) | (0.755, 0.320, 1.365) | (0.780, 0.330, 1.410) | (0.830, 0.365, 1.465) | (0.800, 0.350, 1.490) |
| Triangles | ≈66.2k | ≈76.7k | ≈77.9k | ≈68.4k | ≈77.6k |

| | `g63` | `granturismo` | `p911` | `f8` | `huracan` |
|---|---|---|---|---|---|
| Character | boxy upright 4x4, round lamps, flat rear (no spare wheel) | long-bonnet 2+2 GT, oval grille shape, wide hips | rear-engine coupe, round lamps on the fenders, full-width tail light bar | mid-engine berlinetta, bonnet duct, twin round tail lamps, side intakes | mid-engine wedge, hexagonal arches, Y lamp graphics, huge side intakes |
| Length | 4.77 m | 4.98 m | 4.54 m | 4.61 m | 4.52 m |
| Width with mirrors | 2.12 m | 1.96 m | 1.93 m | 2.00 m | 1.95 m |
| Height | 1.966 m | 1.353 m | 1.300 m | 1.206 m | 1.165 m |
| Wheelbase | 2.89 m | 2.93 m | 2.45 m | 2.65 m | 2.62 m |
| Track (stock) | 1.640 m | 1.630 m | 1.600 m | 1.640 m | 1.640 m |
| Wheel radius | 0.390 m | 0.345 m | 0.350 m | 0.340 m | 0.330 m |
| Tyre width / rim bead radius | 0.295 / 0.279 | 0.265 / 0.254 | 0.275 / 0.254 | 0.255 / 0.254 | 0.245 / 0.254 |
| `wheel_FL` | (0.820, 0.390, 1.445) | (0.815, 0.345, 1.465) | (0.800, 0.350, 1.225) | (0.820, 0.340, 1.325) | (0.820, 0.330, 1.310) |
| Triangles | ≈64.0k | ≈69.1k | ≈70.1k | ≈71.5k | ≈67.5k |

Per-car variant quirks: `rs3`, `rs6` and `g63` use the hatchback roof-edge lip / extended roof spoiler for
`spoiler_1/2` (like `kaze`); on `g63` the wings `spoiler_3..5` stand on the roof, not on a rear deck. On `p911` and
`g63` the headlights are round lamps in `body` and `headlight_L/R` sit at their centres; on `f8` the tail lamps are
round lamps and `taillight_L/R` sit at the outer one. All of them follow the full node and material contract above.

Lamp, exhaust and bonnet-camera empties are computed by the builder from the lamp regions; read
them from the GLB rather than hard-coding them.

## Runtime notes (scripts/car/car_visual.gd)

- Stance: each wheel's X is pushed out by `WIDEBODY_TRACK[vis.widebody] + OFFSET[cfg.offset]` per
  side. `wheel_positions` (car space, -Z forward) already includes it and is what the physics gets
  through `Car.set_wheels()`. Camber (`CAMBER[cfg.camber]`) is visual only: the steer pivot leans
  the top of each wheel inboard.
- `Glass` is drawn with `shaders/car_glass.gdshader` (tint, windshield sun strip on forward-facing
  glass below the roof line, optional rear-window graphic), `Paint` with `shaders/car_paint.gdshader`
  (vinyls 0..16 and stickers, object-space; u = 0 nose .. 1 tail).
- Pop-ups rise with `lights_on`; the headlight spots only switch on once they are up.
