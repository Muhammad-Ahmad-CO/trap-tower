class_name TTDoorMap
extends RefCounted

# Single source of truth for the v1.0.5 door grouping, derived
# programmatically from verification/exceed/assembly-mapping-exceed.json
# (output sha256 350de95b == assembly-time levels.json). Trimmed
# 16 Dec 2026 (user order): 33 doors, 165 stages (L001-L165); doors
# 34-44 (L166-L216) were built as level data (doors closed in
# verification) and removed by that order; Doors 34-44 are not
# built in the shipped game. Every door has 5 stages;
# door 33 (keyloc, L161-L165) is the FINAL door. NEVER derive doors
# by dividing the level index. One template per door, and all
# 33 templates are DISTINCT (zero duplicates) — every door's
# obstacle type differs from every other door's. One palette per
# door (doors 31-33 use palettes 74-76). Slots are variants of one gimmick;
# no difficulty-ramp claim is made anywhere.

# Per door: first level index (0-based), stage count, template, palette.
const DOORS := [
	{"first": 0, "count": 5, "template": "pitfall", "palette": 0},
	{"first": 5, "count": 5, "template": "spike-hops", "palette": 1},
	{"first": 10, "count": 5, "template": "saw-runs", "palette": 2},
	{"first": 15, "count": 5, "template": "popup-spikes", "palette": 3},
	{"first": 20, "count": 5, "template": "triggered-spikes", "palette": 4},
	{"first": 25, "count": 5, "template": "triggered-pillars", "palette": 5},
	{"first": 30, "count": 5, "template": "periodic-pillars", "palette": 6},
	{"first": 35, "count": 5, "template": "swing-saws", "palette": 7},
	{"first": 40, "count": 5, "template": "patrol-saws", "palette": 8},
	{"first": 45, "count": 5, "template": "gap-saws", "palette": 9},
	{"first": 50, "count": 5, "template": "spiked-columns", "palette": 10},
	{"first": 55, "count": 5, "template": "dashed-chains", "palette": 11},
	{"first": 60, "count": 5, "template": "falling-floors", "palette": 12},
	{"first": 65, "count": 5, "template": "tilting-blocks", "palette": 13},
	{"first": 70, "count": 5, "template": "moving-bridges", "palette": 14},
	{"first": 75, "count": 5, "template": "mover-chains", "palette": 15},
	{"first": 80, "count": 5, "template": "ceiling-spikes", "palette": 16},
	{"first": 85, "count": 5, "template": "wall-spikes", "palette": 17},
	{"first": 90, "count": 5, "template": "step-climbs", "palette": 18},
	{"first": 95, "count": 5, "template": "double-gaps", "palette": 19},
	{"first": 100, "count": 5, "template": "pit-bridges", "palette": 20},
	{"first": 105, "count": 5, "template": "gauntlets", "palette": 21},
	{"first": 110, "count": 5, "template": "timed-mixes", "palette": 22},
	{"first": 115, "count": 5, "template": "pillar-alleys", "palette": 23},
	{"first": 120, "count": 5, "template": "pillar-forests", "palette": 24},
	{"first": 125, "count": 5, "template": "grand-mixes", "palette": 25},
	{"first": 130, "count": 5, "template": "mover-lifts", "palette": 26},
	{"first": 135, "count": 5, "template": "tower-descents", "palette": 27},
	{"first": 140, "count": 5, "template": "reversed-runs", "palette": 28},
	{"first": 145, "count": 5, "template": "skyline-city", "palette": 29},
	{"first": 150, "count": 5, "template": "startup", "palette": 74},
	{"first": 155, "count": 5, "template": "keyrun", "palette": 75},
	{"first": 160, "count": 5, "template": "keyloc", "palette": 76},
]

static func door_count() -> int:
	return DOORS.size()

static func door_of(level_index: int) -> int:
	for d in range(DOORS.size()):
		var row: Dictionary = DOORS[d]
		if level_index >= int(row["first"]) and level_index < int(row["first"]) + int(row["count"]):
			return d + 1
	return DOORS.size()

static func door_first_index(door: int) -> int:
	if door < 1 or door > DOORS.size():
		return 0
	return int(DOORS[door - 1]["first"])

static func door_levels(door: int) -> Array:
	var out: Array = []
	if door < 1 or door > DOORS.size():
		return out
	var row: Dictionary = DOORS[door - 1]
	for i in range(int(row["count"])):
		out.append(int(row["first"]) + i)
	return out

static func door_template(door: int) -> String:
	if door < 1 or door > DOORS.size():
		return ""
	return str(DOORS[door - 1]["template"])

static func door_palette(door: int) -> int:
	if door < 1 or door > DOORS.size():
		return 0
	return int(DOORS[door - 1]["palette"])
