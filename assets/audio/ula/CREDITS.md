# ULA audio credits

Every file in this folder is ORIGINAL and generated from scratch by `tools/build_ula_audio.py`
(numpy + scipy synthesis: oscillators, FM, Karplus-Strong strings, filtered noise, synthetic
reverb). No samples, recordings or third-party melodies are used. Rebuild with
`python3 -I tools/build_ula_audio.py` (add `--check` for a numeric report).

WAV loops are L + 0.25 s long, the last 0.25 s an exact copy of the first (loop_player.gd
convention). The OGG stations loop natively without a tail.

| file | duration | size | content |
|---|---|---|---|
| music/radio_afro.ogg | 104.73 s | 1750 KB | "Afro Ceccato" radio station: afrobeats / amapiano, 110 BPM, Bb major |
| music/radio_alte_drill.ogg | 108.17 s | 1943 KB | "Radio Alte" radio station: UK/Italian drill, 142 BPM, F# minor (harmonic) |
| music/radio_bazar.ogg | 121.26 s | 2210 KB | "Radio Bazar" radio station: trap + darbuka + oud, 95 BPM, D Hijaz (Phrygian dominant) |
| music/radio_dembow.ogg | 120.00 s | 1986 KB | "Dembow 246" radio station: reggaeton dembow, 96 BPM, B minor |
| sfx/busted.wav | 2.40 s | 225 KB | busted stinger |
| sfx/cash.wav | 0.80 s | 75 KB | money pickup |
| sfx/door_close.wav | 0.90 s | 84 KB | car door slam |
| sfx/door_open.wav | 0.80 s | 75 KB | car door open |
| sfx/ko.wav | 3.40 s | 318 KB | KO / wasted stinger |
| sfx/mission_fail.wav | 2.60 s | 243 KB | mission failed stinger |
| sfx/mission_pass.wav | 3.30 s | 309 KB | mission passed stinger |
| sfx/mission_start.wav | 2.00 s | 187 KB | mission start stinger |
| sfx/phone.wav | 1.00 s | 93 KB | phone message ping |
| sfx/punch_0.wav | 0.46 s | 43 KB | punch hit |
| sfx/punch_1.wav | 0.46 s | 43 KB | punch hit |
| sfx/punch_2.wav | 0.46 s | 43 KB | punch hit |
| sfx/radio_tune.wav | 0.42 s | 39 KB | radio static between stations |
| sfx/respect.wav | 1.70 s | 159 KB | graffiti done stinger (scratch) |
| sfx/siren_loop.wav | 2.65 s | 248 KB | Italian police two-tone, loop |
| sfx/spray_loop.wav | 1.75 s | 164 KB | aerosol hiss, loop (L + 0.25 s tail) |
| sfx/spray_rattle.wav | 0.95 s | 89 KB | spray can shake |
| sfx/step_0.wav | 0.24 s | 22 KB | sneaker footstep on asphalt |
| sfx/step_1.wav | 0.24 s | 22 KB | sneaker footstep on asphalt |
| sfx/step_2.wav | 0.24 s | 22 KB | sneaker footstep on asphalt |
| sfx/step_3.wav | 0.24 s | 22 KB | sneaker footstep on asphalt |
| sfx/whistle.wav | 0.95 s | 89 KB | pedestrian whistle |
| amb/street_day.wav | 20.25 s | 1898 KB | day street ambience, loop |
| amb/street_night.wav | 20.25 s | 1898 KB | night street ambience, loop |
