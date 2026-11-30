GODOT ?= godot

.PHONY: run editor import audio cars test race-test

run:
	$(GODOT) --path .

editor:
	$(GODOT) --path . --editor

import:
	$(GODOT) --headless --path . --import

audio:
	python3 -I tools/build_audio.py

cars:
	blender -b --python tools/blender/build_cars.py

# Headless, silent: handling bench + an AI-driven race lap (no windows).
test:
	for c in kaze hibana raijin arashi shiden tsurugi yozora; do $(GODOT) --headless --audio-driver Dummy --path . -s tests/handling_test.gd -- $$c 0 | grep -E "^  "; done

race-test:
	$(GODOT) --headless --audio-driver Dummy --path . -- --race c1 --autodrive --no-radio --telemetry --quit-after 110

# World asset kit (buildings, rooftop kit, street props) and NPC traffic vehicles; headless Blender.
.PHONY: world traffic
world:
	blender -b --python tools/blender/world/build_world.py

traffic:
	blender -b --python tools/blender/traffic/build_traffic.py
