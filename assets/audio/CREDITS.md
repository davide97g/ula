# Audio credits

Every sound in this folder is **synthesized from scratch** for Neon Run by
`tools/build_audio.py` (numpy + scipy; no samples, no recordings, no third-party audio).
Dedicated to the public domain under **CC0 1.0** along with the script that makes them.
The music is an original composition written as code in the same script.

Rebuild: `python3 -I tools/build_audio.py` (creates `build/audio-venv` with numpy/scipy/soundfile
on first run), then re-import in Godot. `--check` prints duration, peak, RMS, loudness and the
loop-seam stats of every WAV; `--only car/eng_ ui/move` rebuilds a subset.

Format: mono 16-bit WAV, 48 kHz. **Loop files** (engine layers, `turbo_spool`, `nos_loop`,
`skid_*`, `road`, `wind`, `rain_tyres`, `scrape`, `horn`, `amb/*`) are exactly periodic over L
and end with a 0.25 s copy of their start (TAIL, see `scripts/audio/loop_player.gd`).
`music/garage_loop.ogg` is stereo Ogg Vorbis 44.1 kHz **without** a tail: it loops natively
(`scripts/audio/sfx.gd` `music_stream()` sets `loop = true`).

| file | what |
|---|---|
| `car/eng_on_0..5`, `car/eng_off_0..5` | turbo inline-four tuner engine at 1000 / 2500 / 4000 / 5500 / 7000 / 8500 rpm, on-load (growl + intake roar + rasp) and off-load (lighter, burbly overrun with crackles). Firing pulses with per-cylinder imbalance (1-3-4-2), sport-exhaust pipe comb + muffler resonances, waveshaped; brightness and loudness levelled across layers for smooth crossfades |
| `car/eng6_on_0..5`, `car/eng6_off_0..5` | smooth inline-six, same rpm points (3 firings/rev, tighter cylinder balance, longer pipe, softer rasp) |
| `car/engr_on_0..5`, `car/engr_off_0..5` | twin-rotor: two even firings per rev, near-perfect balance, short pipe, hard rasp: buzzy, saw-like scream |
| `car/eng8_on_0..5`, `car/eng8_off_0..5` | cross-plane V8: eight firings per cycle with alternating bank strength/timing (strong half orders = burble), long deep pipe |
| `car/engb_on_0..5`, `car/engb_off_0..5` | flat-four with unequal-length headers: paired, uneven pulses = off-beat rumble |
| `car/eng12_on_0..5`, `car/eng12_off_0..5` | V12: six even firings per rev, tight balance, bright and smooth |
| `car/turbo_spool` | turbo whistle loop (2.9 kHz blade tone + beating partial + whistly hiss), pitched by boost at runtime |
| `car/bov_0`, `car/bov_1`, `car/bov_2` | blow-off valve: sharp pssh, longer pssh with falling whistle, flutter chatter |
| `car/backfire_0..3` | exhaust single bang, double pop, pop series, fast crackle |
| `car/shift` | gear change clunk + gate click + small pop |
| `car/nos_start`, `car/nos_loop` | nitrous purge (valve click + high-pressure hiss), nitrous rush loop |
| `car/skid_asphalt` | loud tyre screech: 5 resonant tonal bands with phase noise, 5.3 Hz warble, stick-slip roughness |
| `car/skid_soft` | lighter tyre scrub |
| `car/road` | tyres on wet asphalt: water hiss, spatter, low rumble |
| `car/wind` | speed wind |
| `car/rain_tyres` | water spray from the tyres |
| `car/impact_0..2` | car into wall: low thud, crunch grains through metal panel modes, ring (`impact_2` + plastic/glass shatter) |
| `car/scrape` | metal scraping along a wall (stick-slip excited panel modes + rasp) |
| `car/start` | starter crank (motor whine, compression rhythm) then catch, rev flare, settle to idle |
| `car/horn` | dual-tone electric horn (G4 + B4), loopable while held |
| `ui/move`, `ui/select`, `ui/back`, `ui/buy`, `ui/error` | menu tick, confirm, back, synthetic "ka-ching", error buzz |
| `ui/count_beep`, `ui/count_go`, `ui/lap`, `ui/finish` | race countdown beep and GO chord, lap arpeggio, finish stinger |
| `ui/whoosh`, `ui/camera_swoosh` | UI panel slide, camera move swoosh (band-pass noise sweeps) |
| `amb/city_night` | 20 s distant city at night: low hum, mains tone, far traffic swells, a far bike |
| `amb/rain` | 10 s steady rain (hiss bed, fine drop ticks, heavier drops) |
| `amb/garage` | 10 s garage room tone with 50 Hz mains hum and a faint fluorescent buzz |
| `music/garage_loop.ogg` | "Garage Loop", original breakbeat/electro instrumental, 95 BPM, F minor, 32 bars (80.8 s): break-style drums, synth bass, detuned-saw pads, FM-bell melody, plucked arp with ping-pong echo, circular reverb |
