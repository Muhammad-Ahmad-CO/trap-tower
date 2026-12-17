class_name TTLevelData
extends RefCounted

# Strict runtime validation of res://data/levels.json per LEVEL_SCHEMA.md v3.
# Mirrors tools/check_levels.py rules 1-4: versions, fields, unknown
# kind/type = hard error, bounds, safe zones, standing on solid ground.
# Fail fast: any error returns a message; the Game scene refuses to load.
# Rules 7-8 (grounding, HUD keep-out) are WARN-AND-LOAD here: see
# validate_visual_rules. They never block loading; the harness enforces
# them hard. Rule 9 (density) is harness-only and is not checked here.

const SCHEMA_VERSION := 5
const SAFE_ZONE := 40.0
const GROUND_TOL := 4.0
const MIN_PLATFORM_H := 16.0
const SAW_R_MIN := 18.0
const SAW_R_MAX := 40.0
const DASHED_MIN_ON := 0.9
const DASHED_MIN_OFF := 0.5
# Keys-splice fix cycle 2 (17 Dec 2026, skeptic MED-1): the 12
# chapter-key table spots + 9 door-local keys are exact-pinned
# (level id -> the one key centre [x, y]). validate_level
# rejects a deleted / moved / duplicated key, a key on any
# non-table level, and (normal orientation) a key rect inside
# a solid platform. L026 sits at (116,464): behind spawn
# (166,484), clear of the left wall (x4..96) and of the star
# (200,449). `keys` is not mirrored, so the pin holds in both
# orientations; the solid rule is normal-only (an unmirrored
# key can sit inside mirrored geometry -- keys are hidden in
# nightmare). Mirrors tools/check_levels.py KEY_PINS -- the
# two validators must never drift.
const KEY_PINS := {
	"L002": [700, 462], "L017": [60, 320], "L023": [528, 368],
	"L026": [116, 464], "L080": [358, 364], "L086": [70, 316],
	"L097": [1170, 460], "L117": [80, 602], "L135": [160, 366],
	"L150": [200, 462], "L153": [125, 510], "L158": [66, 458],
	"L156": [162, 408], "L157": [740, 455], "L159": [1266, 457],
	"L160": [642, 167], "L161": [162, 408], "L162": [740, 455],
	"L163": [66, 458], "L164": [1266, 457], "L165": [642, 167],
}
# F-AUDIT-3 carve-outs (user decision, 26 Nov 2026, 01:45 PKT — ALL THREE
# strips on L010 approved, F-AUDIT-3 Q1-Q3): the official Mission 2
# Stage E carries THREE repeating pop-up spike strips, all periodic
# T=5.4 s, seated on the walk-bar top y434, tips y420, 14 px tall.
# Each carve-out below is scoped to its exact rect on level L010 ONLY;
# no threshold is changed for any other level, strip, or hazard.
# Mirrors tools/check_levels.py (L010_STRIP_*_RECT /
# L010_ON_TIME_EXEMPT) -- the two validators must never drift. The
# strip-cap carve-out has NO runtime mirror (the cap is checker-only).
# F-AUDIT-3 FIX ROUND 2 (user decision, 26 Nov 2026, 13:39 PKT): the R
# strip was narrowed 285 -> 284 px (right edge 1199 -> 1198) so the
# 15 px-wide hero rect at spawn x[1198.5, 1213.5] clears it by 0.5 px.
const L010_STRIP_L_RECT := Rect2(144, 420, 93, 14)
const L010_STRIP_M_RECT := Rect2(530, 420, 187, 14)
const L010_STRIP_R_RECT := Rect2(914, 420, 284, 14)
# Doors 1-3 polish carve-outs (user decision, 27 Nov 2026 — official
# parity; see LEVEL_SCHEMA.md polish section). Each const mirrors an
# exact carve-out in tools/check_levels.py — the two must never drift.
# P-D2-10: L008 R1 pop-up rect, on_time 0.3 s (see _l008_on_time_exempt).
const L008_R1_RECT := Rect2(528, 516, 40, 14)
# P-D2-5: L008 R2 pop-up rect, accepted inside the door safe zone.
const L008_DOOR_EXEMPT_RECT := Rect2(812, 516, 50, 14)
# P-D2-16 / P-D2-14: L009 joined spike strip, accepted over the strip
# cap and inside the spawn safe zone (down at spawn).
const L009_STRIP_RECT := Rect2(80, 420, 204, 14)
# P-D2-3 / P-D2-4: L009 step bands — 40 px wide, 48 px rises. The
# w < 48 landing check and the 48 px resting overlap are both relaxed
# to 40 px for exactly these ten rects on L009 only.
const L009_STEP_OVERLAP := 40.0
const L009_STEP_BAND_RECTS := [
	Rect2(280, 482, 40, 16), Rect2(320, 530, 40, 16),
	Rect2(360, 578, 40, 16), Rect2(400, 626, 40, 16),
	Rect2(440, 626, 40, 16), Rect2(840, 626, 40, 16),
	Rect2(880, 578, 40, 16), Rect2(920, 530, 40, 16),
	Rect2(960, 482, 40, 16), Rect2(1000, 482, 40, 16),
]
# P-D2-4 (bounds): the ten visual masses above the bands are also
# 40 px wide, so the _validate_geometry landing check uses the union.
const L009_STEP_VISUAL_RECTS := [
	Rect2(280, 292, 40, 190), Rect2(320, 292, 40, 238),
	Rect2(360, 292, 40, 286), Rect2(400, 292, 40, 334),
	Rect2(440, 292, 40, 334), Rect2(840, 292, 40, 334),
	Rect2(880, 292, 40, 286), Rect2(920, 292, 40, 238),
	Rect2(960, 292, 40, 190), Rect2(1000, 292, 40, 190),
]
const L009_STEP_RECTS := L009_STEP_BAND_RECTS + L009_STEP_VISUAL_RECTS
# P-D1-1: L003 narrowed walk band. P-D2-13: L008 cap perch. Both are
# seeded grounded iff exactly that rect AND a `visual` mass's bottom
# touches its top with >= 48 px x-overlap (B1(b) pattern).
const L003_BAND_RECT := Rect2(288, 482, 716, 16)
const L008_PERCH_RECT := Rect2(576, 98, 144, 16)
# Door 4 D7-4 (27 Nov 2026, rev. 2 Skeptic B6): the five invisible
# platforms (L017 x3, L019 x2) are seeded grounded UNCONDITIONALLY on
# exact (level id + rect) match -- NO visual-carry condition. The
# B1(b) visual-carry pattern can NEVER fire for `draw:false`
# platforms, so this is a NEW unconditional exact-rect seed branch,
# not a B1(b) mirror. Each entry is [level_id, rect]. Mirrors
# tools/check_levels.py RULE7_D04_SEED_RECTS -- the two must never drift.
# Door-4 recheck-fix (27 Nov 2026): R-2 extended L019 pad 2 to
# [640,338,176,16] (reaches the right floor). R-3 (L017 pad 3 to
# [636,302,140,16]) was REVERTED: the extension broke the pinned gate
# (coins[6] newly unreachable — see IMPLEMENTATION.md §R-3), so the
# seed is restored to the starting rect. The seeds move WITH the data —
# an exact-rect seed that no longer matches its platform fails
# grounding, so the two lists must be edited together.
const RULE7_D04_SEED_RECTS := [
	["L017", Rect2(400, 302, 112, 16)],
	["L017", Rect2(520, 302, 96, 16)],
	["L017", Rect2(680, 302, 96, 16)],
	["L019", Rect2(528, 338, 96, 16)],
	["L019", Rect2(640, 338, 176, 16)],
]
# P-D2-15: L008 Stage C backdrop visuals, tops restored to y52.
const L008_STAGE_C_RECTS := [
	Rect2(80, 52, 448, 434), Rect2(576, 52, 48, 434),
	Rect2(672, 52, 48, 434), Rect2(576, 52, 144, 46),
]
# P-D2-13: L008 cap spawn (feet y98 < 134, accepted — exact spawn only).
const L008_CAP_SPAWN := Vector2(646, 98)
# Door 5 user decision D7-D4/D7-D3 (27 Nov 2026): the official Mission 5
# B/C ceilings and D ceiling teeth sit at the top of the screen (y52-56).
# Exact rects only, scoped to the named levels. Mirrors
# tools/check_levels.py D05_KEEPOUT_PLATFORM_RECTS / D05_L024_TEETH_RECTS
# -- the two must never drift. Canonical name is D05_L024_TEETH_RECTS
# (R1: one const, referenced by both the keepout hazard hook and the
# seating hook).
const D05_KEEPOUT_PLATFORM_RECTS := [
	Rect2(4, 56, 1270, 42), Rect2(4, 56, 1270, 138),
]
const D05_L024_TEETH_RECTS := [
	Rect2(384, 52, 96, 14), Rect2(648, 52, 48, 14),
	Rect2(792, 52, 48, 14),
]
# Door 6 D7-D4 (28 Nov 2026): L026/L027/L028 ceiling beam and
# L029/L030 pillars top y56 (official). Exact rects only, scoped to
# the named levels. Mirrors tools/check_levels.py
# D06_KEEPOUT_PLATFORM_RECTS -- the two must never drift.
const D06_KEEPOUT_PLATFORM_RECTS := [
	Rect2(4, 56, 1270, 140),
	Rect2(4, 56, 140, 664),
	Rect2(1150, 56, 124, 664),
]
# Door 6 D7-D8 (28 Nov 2026): the 17 dynamic platforms that float
# over pits/shafts with no solid support (official video). Exact
# (level, rect) pairs only. Mirrors tools/check_levels.py
# D06_GROUNDING_EXEMPT_RECTS (there a (level, rect-tuple) frozenset;
# here a level -> rects dict) -- the two must never drift.
# Recheck-fix pass 1 (28 Nov 2026): 18 -> 17 — L027's 4th mover
# (1054,484,142,48) removed (R-3, solid ledge instead); L028's
# piston rect moved to its official bottom rest (576,580,144,48)
# (R-5 inversion).
# Recheck-fix pass 2 (28 Nov 2026): 17 -> 19 — L027 is FIVE movers,
# not four (fresh adjudication: the 5th hides merged with the left
# ground at load, the 4th was never a ledge); the 96-mover and the
# 1056-mover both float and both need the exemption.
const D06_GROUNDING_EXEMPT_RECTS := {
	"L026": [Rect2(240, 484, 144, 48)],
	"L027": [Rect2(96, 484, 144, 48), Rect2(336, 484, 144, 48),
		Rect2(576, 484, 144, 48), Rect2(816, 484, 144, 48),
		Rect2(1056, 484, 144, 48)],
	"L028": [Rect2(576, 580, 144, 48)],
	"L029": [Rect2(432, 340, 48, 48), Rect2(528, 340, 48, 48),
		Rect2(624, 340, 48, 48), Rect2(720, 340, 48, 48),
		Rect2(816, 340, 48, 48)],
	"L030": [Rect2(384, 532, 96, 48), Rect2(480, 484, 96, 48),
		Rect2(576, 436, 96, 48), Rect2(672, 388, 96, 48),
		Rect2(768, 340, 96, 48), Rect2(864, 292, 96, 48),
		Rect2(958, 244, 96, 48)],  # pass 3: step5 94 -> 96 (flush)
}
# Door 7 D7-4 (28 Nov 2026): the official A/B/C ceilings, the D
# hanging column and the D/E walls sit at the top of the screen
# (y56). Exact rects only, scoped to L031-L035. Mirrors
# tools/check_levels.py D07_KEEPOUT_PLATFORM_RECTS -- the two must
# never drift.
const D07_KEEPOUT_PLATFORM_RECTS := [
	Rect2(484, 56, 792, 240),
	Rect2(4, 56, 44, 664),
	Rect2(4, 56, 1272, 42),
	Rect2(4, 56, 92, 40),
	Rect2(196, 56, 44, 236),
	Rect2(1248, 56, 28, 572),
	Rect2(4, 56, 1272, 90),
]
# Door 7 D7-4 (28 Nov 2026): L034's cap spawn feet y100 < 134
# (official Stage D start, measured 98 in the video; transcribed
# 100). Scoped to that exact spawn on L034 only (L008_CAP_SPAWN
# pattern). Mirrors tools/check_levels.py D07_CAP_SPAWN.
const D07_CAP_SPAWN := Vector2(118, 100)
# Door 7 D7-5 (28 Nov 2026): the official A/B/C/D/E solid masses
# are floating slabs (no solid support below them -- the video
# proves it). Unconditional exact-rect seeds (RULE7_D04 pattern).
# Mirrors tools/check_levels.py D07_GROUNDING_SEED_RECTS -- the two
# must never drift.
const D07_GROUNDING_SEED_RECTS := [
	["L031", Rect2(484, 56, 792, 240)],
	["L031", Rect2(100, 296, 1176, 48)],
	["L032", Rect2(4, 56, 1272, 42)],
	["L032", Rect2(4, 98, 44, 342)],
	["L032", Rect2(1248, 98, 28, 342)],
	["L033", Rect2(4, 56, 1272, 42)],
	["L033", Rect2(1248, 98, 28, 290)],
	["L034", Rect2(4, 56, 92, 40)],
	["L034", Rect2(4, 96, 92, 56)],
	["L034", Rect2(96, 104, 48, 48)],
	["L034", Rect2(196, 56, 44, 236)],
	["L034", Rect2(1248, 56, 28, 572)],
	["L035", Rect2(4, 56, 1272, 90)],
	["L035", Rect2(4, 146, 44, 294)],
	["L035", Rect2(1248, 146, 28, 294)],
]
# Door 7 D7-11 (28 Nov 2026): the ferry, glider, piston, column
# and hanging pads float (no solid support -- the video proves
# it). Exact (level, rest-rect) only. Static pads are NOT in this
# set: they ground via their stems (or the shaft-flank rule for the
# B gap-1 spring). Mirrors tools/check_levels.py
# D07_SPRING_FLOATING_RECTS (there a (level, rect-tuple)
# frozenset; here a level -> rects dict) -- the two must never drift.
const D07_SPRING_FLOATING_RECTS := {
	"L032": [Rect2(830, 524, 32, 8)],
	"L033": [Rect2(324, 524, 72, 8), Rect2(948, 524, 72, 8)],
	"L034": [Rect2(144, 520, 48, 8)],
	"L035": [Rect2(376, 524, 70, 8), Rect2(518, 524, 70, 8),
		Rect2(662, 524, 70, 8), Rect2(806, 524, 70, 8)],
}
const FALL_MIN_STAND := 0.45
const MOVING_MIN_PERIOD := 1.6
const MIN_DELAY := 0.25
const HUD_KEEPOUT_Y := 90.0
const SPAWN_MIN_Y := 134.0
const DOOR_MIN_Y := 174.0
const SHAFT_TOL := 8.0
const REST_OVERLAP := 48.0
const SWING_SAMPLES := 13
# Rule 7 (v1.0.9 Lane A): floating main-floor slab exception — the
# official game's floors ARE floating slabs. A solid rect is grounded
# iff it is the level's designated main floor (widest solid; tie ->
# lowest top on screen) AND w >= 800 AND h >= 100 AND top in
# y 200..500. Identical bounds/designation in tools/check_levels.py
# (main_floor_index / is_floating_slab) and the autopilot
# (_main_floor_index / _main_floor_slab_ok): the three must never
# drift. All other grounding rules unchanged.
const SLAB_MIN_W := 800.0
const SLAB_MIN_H := 100.0
const SLAB_TOP_MIN_Y := 200.0
const SLAB_TOP_MAX_Y := 500.0

const PLATFORM_KINDS = ["solid", "dashed", "falling", "tilting", "moving", "visual", "collapsing", "spring", "warp", "scale", "train", "proximity_slide", "drop_bar", "pillar_retract", "piston", "gap_filler", "elevator", "thinning", "crate", "rise_slab", "slide_slab", "rise_bridge", "lift", "popup", "rise_slide", "pit_fill", "lever_slab", "lever_rotor", "lever_square", "lever_bridge", "lever_swing",
    "soko_box", "soko_disc", "soko_sweep", "soko_lift", "reveal_panel", "climb_shaft", "bomb_product", "bomb_bar", "crumble_bar", "spring_pad", "dash_row", "proximity_gate", "moving_gap", "pit_segment", "popup_block", "sliding_door", "beat_row", "blink_segment", "slide_bump", "pulse_bar", "descending_pillar", "tab_square", "spawn_block", "grille", "key_cover"]  # Door 25 (11 Dec 2026, DESIGN-SPEC rev. 3.1 section 10)  # Door 23 (10 Dec 2026, DESIGN-SPEC rev. 3 section 10)  # Door 22 (09 Dec 2026, DESIGN-SPEC rev. 4 section 10)
const HAZARD_TYPES = ["spikes", "saw", "spiked_column", "hanging_pillar", "teeth_wave", "spiral_trap", "ball", "saw_column", "square_saw", "bomb_row", "bomb_single", "bomb_block", "bomb_roller", "bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow", "descending_ceiling", "ceiling_band", "fleeing_door", "slot_door", "warp_zone", "rolling_saw", "rain_burst", "jetpack_teeth_station", "circuit_saw", "homing_block", "sharp_carrier", "escape_carrier", "startup_carrier", "keyrun_saw"]  # Door 24 (10 Dec 2026, DESIGN-SPEC rev. 3 section 10)  # Door 26 (11 Dec 2026, DESIGN-SPEC rev. 3 section 10)
const SPIKE_DIRS = ["up", "down", "left", "right"]
const STABLE_KINDS = ["solid", "moving"]


# Door 8 D8-4 (29 Nov 2026): the official top bands / top mass / wall
# tops sit at y56 (official). Exact rects only, scoped to L036-L040.
# Mirrors tools/check_levels.py D08_KEEPOUT_PLATFORM_RECTS -- the two
# must never drift.
const D08_KEEPOUT_PLATFORM_RECTS := [
	Rect2(4, 56, 1272, 44),
	Rect2(4, 56, 1272, 188),
	Rect2(4, 56, 92, 44),
	Rect2(1248, 56, 28, 192),
]
# Door 8 D8-6 (29 Nov 2026): the official top bands, masses, bars,
# arches, pillars and slabs are floating (no solid support below them
# -- the video proves it). Unconditional exact-rect seeds.
# Mirrors tools/check_levels.py D08_GROUNDING_SEED_RECTS -- the two
# must never drift.
const D08_GROUNDING_SEED_RECTS := [
	["L036", Rect2(4, 56, 1272, 44)],
	["L036", Rect2(4, 100, 284, 192)],
	["L036", Rect2(1200, 100, 76, 48)],
	["L036", Rect2(1248, 148, 28, 192)],
	["L036", Rect2(4, 292, 44, 48)],
	["L036", Rect2(4, 340, 284, 190)],
	["L036", Rect2(576, 340, 192, 190)],
	["L036", Rect2(1056, 340, 220, 190)],
	["L036", Rect2(4, 530, 812, 98)],
	["L036", Rect2(864, 530, 412, 98)],
	["L036", Rect2(816, 530, 48, 98)],
	["L037", Rect2(4, 56, 1272, 44)],
	["L037", Rect2(48, 148, 144, 48)],
	["L037", Rect2(384, 148, 240, 48)],
	["L037", Rect2(672, 148, 238, 48)],
	["L037", Rect2(1056, 100, 46, 336)],
	["L037", Rect2(1248, 100, 28, 336)],
	["L037", Rect2(1152, 292, 96, 48)],
	["L038", Rect2(864, 148, 46, 48)],
	["L038", Rect2(624, 484, 48, 48)],
	["L039", Rect2(4, 56, 1272, 188)],
	["L039", Rect2(4, 244, 44, 144)],
	["L039", Rect2(1248, 244, 28, 96)],
	["L039", Rect2(48, 340, 96, 48)],
	["L039", Rect2(144, 340, 96, 48)],
	["L039", Rect2(240, 340, 96, 48)],
	["L039", Rect2(336, 340, 96, 48)],
	["L039", Rect2(432, 340, 96, 48)],
	["L039", Rect2(528, 340, 96, 48)],
	["L039", Rect2(624, 340, 336, 48)],
	["L039", Rect2(960, 340, 316, 48)],
	["L039", Rect2(528, 580, 96, 48)],
	["L040", Rect2(4, 56, 92, 44)],
	["L040", Rect2(4, 100, 44, 48)],
	["L040", Rect2(4, 148, 92, 384)],
	["L040", Rect2(528, 100, 48, 48)],
	["L040", Rect2(1008, 100, 46, 48)],
	["L040", Rect2(1248, 56, 28, 192)],
]
# Door 8 D8-5 (29 Nov 2026): frame-edge walls and the three non-wall
# w46 rects are structural, never landing surfaces. Exact (level,
# rect) pairs only, scoped to L036-L040. Mirrors
# tools/check_levels.py D08_WALL_MIN_RECTS -- the two must never drift.
const D08_WALL_MIN_RECTS := [
	["L036", Rect2(4, 292, 44, 48)],
	["L036", Rect2(1248, 148, 28, 192)],
	["L037", Rect2(4, 100, 44, 620)],
	["L037", Rect2(1056, 100, 46, 336)],
	["L037", Rect2(1248, 100, 28, 336)],
	["L037", Rect2(1248, 484, 28, 236)],  # R-D8-3 wall strip (rev. 2.4)
	["L038", Rect2(864, 148, 46, 48)],
	["L038", Rect2(1248, 196, 28, 192)],
	["L038", Rect2(1248, 436, 28, 96)],
	["L038", Rect2(4, 340, 44, 96)],
	["L038", Rect2(4, 484, 44, 48)],
	["L038", Rect2(4, 580, 44, 140)],
	["L038", Rect2(1248, 580, 28, 140)],
	["L039", Rect2(4, 244, 44, 144)],
	["L039", Rect2(1248, 244, 28, 96)],
	["L040", Rect2(4, 100, 44, 48)],
	["L040", Rect2(1008, 100, 46, 48)],
	["L040", Rect2(1248, 56, 28, 192)],
]
# Door 9 D9-4 (29 Nov 2026): the official top masses / walls sit at
# y8 (official). Exact rects only, scoped to L041-L045. Mirrors
# tools/check_levels.py D09_KEEPOUT_PLATFORM_RECTS -- the two must
# never drift.
const D09_KEEPOUT_PLATFORM_RECTS := [
	Rect2(4, 8, 666, 188),
	Rect2(1248, 8, 28, 712),
	Rect2(4, 8, 1272, 92),
	Rect2(4, 8, 380, 92),
	Rect2(436, 8, 840, 44),
	Rect2(436, 8, 44, 380),
	Rect2(1248, 64, 28, 656),
	Rect2(4, 8, 1272, 284),
	Rect2(4, 8, 1272, 284),
]
# Door 9 D9-4 (29 Nov 2026): the L041 top-right teeth hazard sits at
# y80 (official). Exact rect only, scoped to L041. Mirrors
# tools/check_levels.py D09_L041_TEETH_RECT.
const D09_L041_TEETH_RECT := Rect2(1186, 80, 62, 20)
# Door 9 D9-6 (29 Nov 2026): the official top masses, hanging ledges,
# floating blocks, staircase steps, door ledges and scale pads are
# floating (no solid support below them -- the video proves it).
# Unconditional exact-rect seeds. Mirrors tools/check_levels.py
# D09_GROUNDING_SEED_RECTS -- the two must never drift. (L045's
# upper-floor band is transcribed as five pieces per D9-23
# (rev. 6, R3-3: the pocket span is 4 px lower), so the band
# contributes five seeds, not one.)
const D09_GROUNDING_SEED_RECTS := [
	["L041", Rect2(4, 8, 666, 188)],
	["L041", Rect2(466, 196, 26, 16)],
	["L041", Rect2(4, 196, 380, 44)],
	["L041", Rect2(576, 196, 94, 44)],
	["L041", Rect2(4, 240, 44, 148)],
	["L041", Rect2(576, 240, 94, 152)],
	["L041", Rect2(4, 388, 522, 98)],
	["L041", Rect2(576, 392, 94, 94)],
	["L041", Rect2(4, 486, 522, 48)],
	["L041", Rect2(1244, 494, 32, 22)],
	["L041", Rect2(48, 240, 336, 4)],
	["L042", Rect2(4, 8, 1272, 92)],
	["L042", Rect2(4, 100, 92, 194)],
	["L042", Rect2(4, 294, 188, 46)],
	["L042", Rect2(4, 340, 44, 290)],
	["L042", Rect2(1152, 100, 124, 432)],
	["L042", Rect2(1248, 532, 28, 44)],
	["L043", Rect2(4, 8, 380, 92)],
	["L043", Rect2(436, 8, 840, 44)],
	["L043", Rect2(4, 100, 44, 490)],
	["L043", Rect2(4, 294, 380, 94)],
	["L043", Rect2(244, 248, 140, 46)],
	["L043", Rect2(290, 196, 94, 52)],
	["L043", Rect2(336, 150, 48, 46)],
	["L043", Rect2(436, 8, 44, 380)],
	["L043", Rect2(1056, 150, 220, 46)],
	["L043", Rect2(978, 236, 10, 10)],
	["L043", Rect2(960, 246, 46, 46)],
	["L043", Rect2(960, 236, 46, 2)],
	["L043", Rect2(834, 380, 10, 10)],
	["L043", Rect2(816, 390, 46, 46)],
	["L043", Rect2(816, 380, 46, 2)],
	["L043", Rect2(60, 288, 28, 6)],
	["L044", Rect2(4, 8, 1272, 284)],
	["L044", Rect2(4, 340, 618, 48)],
	["L044", Rect2(4, 292, 44, 290)],
	["L044", Rect2(720, 532, 46, 48)],
	["L044", Rect2(864, 484, 46, 48)],
	["L044", Rect2(1008, 438, 46, 46)],
	["L044", Rect2(1164, 372, 22, 16)],
	["L044", Rect2(1152, 388, 46, 48)],
	["L045", Rect2(4, 8, 1272, 284)],
	["L045", Rect2(4, 292, 522, 44)],
	["L045", Rect2(4, 336, 380, 48)],
	["L045", Rect2(816, 292, 460, 44)],
	["L045", Rect2(912, 336, 364, 48)],
	["L045", Rect2(4, 384, 380, 48)],
	["L045", Rect2(384, 388, 172, 44)],
	["L045", Rect2(576, 388, 142, 44)],
	["L045", Rect2(768, 388, 144, 44)],
	["L045", Rect2(912, 384, 364, 48)],
	["L045", Rect2(4, 432, 476, 96)],
	["L045", Rect2(816, 432, 460, 96)],
	["L045", Rect2(480, 432, 74, 4)],
	["L045", Rect2(576, 432, 142, 4)],
	["L045", Rect2(768, 432, 48, 4)],
	["L045", Rect2(864, 336, 48, 4)],
]
# Door 9 D9-5 (29 Nov 2026): side walls (44/28/34 px), floating
# blocks, stems and scale pads/zones are structural / triggers, never
# landing surfaces. Exact (level, rect) pairs only, scoped to
# L041-L045. Mirrors tools/check_levels.py D09_WALL_MIN_RECTS --
# the two must never drift.
const D09_WALL_MIN_RECTS := [
	["L041", Rect2(466, 196, 26, 16)],
	["L041", Rect2(4, 240, 44, 148)],
	["L041", Rect2(1244, 494, 32, 22)],
	["L041", Rect2(1248, 8, 28, 712)],
	["L041", Rect2(60, 372, 24, 18)],
	["L041", Rect2(684, 516, 24, 18)],
	["L042", Rect2(4, 340, 44, 290)],
	["L042", Rect2(924, 612, 24, 16)],
	["L042", Rect2(1248, 532, 28, 44)],
	["L043", Rect2(4, 100, 44, 490)],
	["L043", Rect2(336, 150, 48, 46)],
	["L043", Rect2(436, 8, 44, 380)],
	["L043", Rect2(978, 236, 10, 10)],
	["L043", Rect2(960, 246, 46, 46)],
	["L043", Rect2(960, 236, 46, 2)],
	["L043", Rect2(834, 380, 10, 10)],
	["L043", Rect2(816, 390, 46, 46)],
	["L043", Rect2(816, 380, 46, 2)],
	["L043", Rect2(1248, 64, 28, 656)],
	["L043", Rect2(56, 516, 22, 18)],
	["L043", Rect2(60, 288, 28, 6)],
	["L044", Rect2(4, 292, 44, 290)],
	["L044", Rect2(1248, 288, 28, 432)],
	["L044", Rect2(720, 532, 46, 48)],
	["L044", Rect2(864, 484, 46, 48)],
	["L044", Rect2(1008, 438, 46, 46)],
	["L044", Rect2(1164, 372, 22, 16)],
	["L044", Rect2(1152, 388, 46, 48)],
	["L044", Rect2(580, 564, 42, 18)],
	["L045", Rect2(392, 372, 32, 18)],
	["L045", Rect2(640, 372, 42, 18)],
	["L045", Rect2(640, 516, 42, 18)],
]
# Door 10 D10-9 (30 Nov 2026): the L049 right side wall
# [1248,100,28,432] is a structural wall (measured from the official
# stage-D frames -- the IoU gate exposed it: the spec's §6 "Top
# corridor" [96,100,1150,94] implies the walls but never listed them
# as rects). 28 px wide, never a landing surface (its top is at y100,
# under the ceiling, unreachable). Exact (level, rect) pair only,
# L049 only. Mirrors tools/check_levels.py D10_WALL_MIN_RECTS --
# the two must never drift.
const D10_WALL_MIN_RECTS := [
	["L049", Rect2(1248, 100, 28, 432)],
]
# Door 9 D9-5 (29 Nov 2026): the two C floating-block stems are
# 10 px tall (rev. 7, R4-5: own measurement) -- stem tops, not
# landings. The H8 set name is historical. Exact (level, rect)
# pairs only. Rev. 5 (R2-1/R2-3): the four 4 px tall strips join
# this set -- the L041 ceiling bar and the three L045 shaft bridge
# pieces (rev. 5 cycle 2, R2-3b, splits the old right piece around
# the collapsing channel) are measured geometry, not landings
# (same class as the stems). Rev. 7 (R4-3): the L045 right-step
# corner strip [864,336,48,4] (h4) joins this set. Rev. 7
# (R4-5b): the two C floating-block caps [960,236,46,2] +
# [816,380,46,2] (h2) join this set -- flat top bars,
# measured geometry, not landings (same class as the stems).
# Mirrors tools/check_levels.py D09_STEM_H8_RECTS.
const D09_STEM_H8_RECTS := [
	["L043", Rect2(978, 236, 10, 10)],
	["L043", Rect2(960, 236, 46, 2)],
	["L043", Rect2(834, 380, 10, 10)],
	["L043", Rect2(816, 380, 46, 2)],
	["L043", Rect2(60, 288, 28, 6)],
	["L041", Rect2(48, 240, 336, 4)],
	["L045", Rect2(480, 432, 74, 4)],
	["L045", Rect2(576, 432, 142, 4)],
	["L045", Rect2(768, 432, 48, 4)],
	["L045", Rect2(864, 336, 48, 4)],
]
# Door 9 D9-18(d) (29 Nov 2026): L043's door stands on a high ledge
# (base y148 < 174) -- the official door is high in the room. The
# door-base minimum does not apply to this ledge-mounted door.
# Mirrors tools/check_levels.py D09_LEDGE_DOOR.
const D09_LEDGE_DOOR := ["L043", Vector2(1169, 148)]
# Door 10 D10-1 (30 Nov 2026): the official Door-mission rooms are
# mostly EMPTY (the video proves it -- big empty rooms, one moving
# door), so the ceiling masses, the L048 maze bars and the L049
# ledge mass are floating slabs (no solid support below them).
# Unconditional exact-rect seeds. Mirrors tools/check_levels.py
# D10_GROUNDING_SEED_RECTS -- the two must never drift.
const D10_GROUNDING_SEED_RECTS := [
	["L046", Rect2(0, 0, 1280, 340)],
	["L047", Rect2(0, 0, 1280, 292)],
	["L048", Rect2(0, 0, 1280, 52)],
	# Fix round 2 (30 Nov 2026, recheck pass 1 R1-1): the five L048
	# maze bars are 48 tall, not 46 (24 solid rows per bar in the
	# official; see DESIGN-SPEC.md rev. 3.3). Exact-rect seeds; must
	# track the data and the check_levels.py mirror.
	["L048", Rect2(144, 100, 958, 48)],
	["L048", Rect2(624, 52, 526, 46)],
	["L048", Rect2(192, 196, 1082, 48)],
	["L048", Rect2(4, 292, 1096, 48)],
	["L048", Rect2(192, 388, 1082, 48)],
	["L049", Rect2(0, 0, 1280, 100)],
	["L049", Rect2(4, 196, 380, 334)],
	["L050", Rect2(0, 0, 1280, 100)],
]
# Door 10 D10-2 (30 Nov 2026): rule-8 keep-out carve-outs -- the
# official ceiling masses / walls sit at y0/y52 (measured). Exact
# rects only, scoped to L046-L050. Mirrors tools/check_levels.py
# D10_KEEPOUT_PLATFORM_RECTS -- the two must never drift.
const D10_KEEPOUT_PLATFORM_RECTS := [
	Rect2(0, 0, 1280, 340),
	Rect2(0, 0, 1280, 292),
	Rect2(0, 0, 1280, 52),
	# Fix round 2 (30 Nov 2026, recheck pass 1 R1-1): mass left of
	# pocket is 48 tall, not 46 (DESIGN-SPEC.md rev. 3.3).
	Rect2(144, 52, 480, 48),
	Rect2(624, 52, 526, 46),
	Rect2(0, 52, 144, 528),
	Rect2(1152, 52, 128, 528),
	Rect2(0, 0, 1280, 100),
]
# Door 10 D-1 (coordinator decision, 30 Nov 2026): L048's cap spawn
# (646,98) is the official Stage C start (feet y98 < 134). Scoped to
# that exact spawn on L048 only. Mirrors tools/check_levels.py
# D10_CAP_SPAWN.
const D10_CAP_SPAWN := Vector2(646, 98)
# Door 10 D10-3 (30 Nov 2026): L046's fixed popup teeth
# [624,472,48,12] sit under the door home by design (the door hops
# away before the hero can enter; the teeth pop at the first hop).
# Scoped to that ONE exact rect on L046 only. Mirrors
# tools/check_levels.py (hazard_near_door).
const D10_L046_TEETH_RECT := Rect2(624, 472, 48, 12)
# Door 11 D11 (30 Nov 2026): Saw Mission (L051-L055). New OPTIONAL
# saw fields (wave / radius_keys / roll / snap / retract_trigger /
# pop_trigger / shuttle_vanish / rideable / spawn_delay_s /
# growth_trigger_dist) + carve-outs C1-C8. Mirrors
# tools/check_levels.py D11_* -- the two must never drift.
# C1: saw radius carve-outs -- [level, x, y, max_r]. The base `r`
# and every radius_keys value must be <= max_r for these exact
# (level, saw) pairs; every other saw keeps 18..40.
const D11_SAW_R_MAX := [
	["L051", 408.0, 483.0, 48.0],
	["L052", 332.0, 483.0, 136.0],
	["L053", 646.0, 396.0, 204.0],
	["L055", 320.0, 220.0, 48.0],
	["L055", 1020.0, 314.0, 48.0],
]
# C2: rule-7 suspended saws (L055 E1/E2 never touch solid; they are
# the rideable platforms). Exact (level, x, y) only.
const D11_RULE7_SUSPENDED_SAWS := [
	["L055", 320.0, 220.0],
	["L055", 1020.0, 314.0],
]
# C3+C7+C8: bounds minima exemptions -- exact (level, rect) pairs.
# C3: the 8 D ladder rungs (40x6); C7: the C step (16x10); C8: the
# two D vertical bars (w46). Used for BOTH the w>=48 and h>=16
# minima (rungs/step fail both; bars fail w only).
const D11_BOUNDS_EXEMPT_RECTS := [
	["L053", Rect2(1072, 524, 16, 10)],
	["L054", Rect2(290, 148, 46, 384)],
	["L054", Rect2(768, 340, 46, 242)],
	["L054", Rect2(340, 196, 40, 6)],
	["L054", Rect2(340, 244, 40, 6)],
	["L054", Rect2(340, 292, 40, 6)],
	["L054", Rect2(340, 340, 40, 6)],
	["L054", Rect2(724, 388, 40, 6)],
	["L054", Rect2(724, 438, 40, 6)],
	["L054", Rect2(724, 486, 40, 6)],
	["L054", Rect2(724, 532, 40, 6)],
]
# C5: rule-8 keep-out carve-outs -- the official top masses sit at
# y52 (measured). Exact rects only, scoped to L054/L055.
const D11_KEEPOUT_PLATFORM_RECTS := [
	Rect2(288, 52, 988, 96),
	Rect2(4, 52, 236, 98),
	Rect2(1056, 52, 220, 192),
]
# C6: L054's spawn (154,98) is the official Stage D start (feet
# y98 < 134). Scoped to that exact spawn on L054 only.
const D11_CAP_SPAWN := Vector2(154, 98)
# D11 door-zone exemption: the A/B patrol saws reach the door safe
# zone at the far end of their patrol (A to x1088, B to x1056; the
# door rect starts x1108). The door is enterable when the saw is at
# the left end of its patrol (the hero times the entry -- the
# autopilot + crossing probe prove it); the static "any position"
# check cannot model a patrolling saw. Exact (level, saw) only.
const D11_DOOR_ZONE_SAWS := [
	["L051", 408.0, 483.0],
	["L052", 332.0, 483.0],
]
# D11-G-1: grounding seeds -- the official D11 floating masses /
# rungs (no solid support below them; the video proves it).
# Unconditional exact-rect seeds. Mirrors tools/check_levels.py
# D11_GROUNDING_SEED_RECTS -- the two must never drift.
const D11_GROUNDING_SEED_RECTS := [
	["L051", Rect2(98, 486, 1100, 142)],
	["L052", Rect2(146, 486, 1004, 142)],
	["L053", Rect2(4, 390, 188, 144)],
	["L053", Rect2(242, 390, 812, 94)],
	["L053", Rect2(1104, 390, 172, 144)],
	["L053", Rect2(4, 534, 1272, 94)],
	["L053", Rect2(1072, 524, 16, 10)],
	["L054", Rect2(288, 52, 988, 96)],
	["L054", Rect2(290, 390, 428, 142)],
	["L054", Rect2(386, 196, 428, 144)],
	["L054", Rect2(768, 340, 46, 242)],
	["L054", Rect2(4, 582, 1272, 46)],
	["L054", Rect2(340, 196, 40, 6)],
	["L054", Rect2(340, 244, 40, 6)],
	["L054", Rect2(340, 292, 40, 6)],
	["L054", Rect2(340, 340, 40, 6)],
	["L054", Rect2(724, 388, 40, 6)],
	["L054", Rect2(724, 438, 40, 6)],
	["L054", Rect2(724, 486, 40, 6)],
	["L054", Rect2(724, 532, 40, 6)],
	["L055", Rect2(4, 52, 236, 98)],
	["L055", Rect2(4, 196, 284, 336)],
	["L055", Rect2(4, 582, 284, 46)],
	["L055", Rect2(1056, 52, 220, 192)],
	["L055", Rect2(1056, 294, 220, 190)],
	["L055", Rect2(1104, 582, 172, 46)],
]
# Door 12 D12 (01 Dec 2026): Flappy Mission (L056-L060).
# Carve-outs C1-C12, DESIGN-SPEC rev. 3 §7. Mirrors
# tools/check_levels.py D12_* -- the two must never drift.
# NOTE (D12-EXT): the BUILT rects below use the extended
# below-y626 geometry (D below-gap partners to y720, C floor band
# h108, E bottom-left block h138) -- NOT the spec §6 pre-extension
# sizes ([4, 612, 1272, 14] etc.). The C6 h<16 carve-out is dropped
# as a consequence: no built D12 platform is h < 16.
# C2: rule-8 platform tops y52 (exact rects only).
const D12_KEEPOUT_PLATFORM_RECTS := [
	Rect2(4, 52, 1272, 62),
	Rect2(242, 52, 46, 240),
	Rect2(384, 52, 46, 288),
	Rect2(528, 52, 46, 144),
	Rect2(672, 52, 46, 432),
	Rect2(816, 52, 46, 240),
	Rect2(960, 52, 46, 288),
	Rect2(1104, 52, 46, 288),
	Rect2(50, 52, 46, 98),
]
# C3: L060's door base (25, 148) < 174 (door-base minimum).
const D12_LEDGE_DOOR := Vector2(25, 148)
# C5: platform w < 48 (exact (level, rect) pairs).
const D12_BOUNDS_EXEMPT_RECTS := [
	["L057", Rect2(98, 150, 46, 238)],
	["L057", Rect2(1008, 196, 46, 48)],
	["L057", Rect2(1008, 340, 46, 48)],
	["L057", Rect2(1008, 486, 46, 46)],
	["L059", Rect2(242, 52, 46, 240)],
	["L059", Rect2(242, 390, 46, 330)],
	["L059", Rect2(384, 52, 46, 288)],
	["L059", Rect2(384, 438, 46, 282)],
	["L059", Rect2(528, 52, 46, 144)],
	["L059", Rect2(528, 294, 46, 426)],
	["L059", Rect2(672, 52, 46, 432)],
	["L059", Rect2(672, 582, 46, 138)],
	["L059", Rect2(816, 52, 46, 240)],
	["L059", Rect2(816, 390, 46, 330)],
	["L059", Rect2(960, 52, 46, 288)],
	["L059", Rect2(960, 438, 46, 282)],
	["L059", Rect2(1104, 52, 46, 288)],
	["L059", Rect2(1104, 438, 46, 282)],
	["L060", Rect2(50, 52, 46, 98)],
	["L060", Rect2(4, 294, 44, 46)],
	["L060", Rect2(4, 438, 44, 46)],
	["L060", Rect2(4, 582, 44, 138)],
	["L060", Rect2(1248, 196, 28, 48)],
	["L060", Rect2(1248, 340, 28, 48)],
	["L060", Rect2(1230, 486, 44, 44)],
]
# C7: rule-7 grounding seeds (exact (level, rect) pairs; BUILT
# rects, see D12-EXT above). The two proximity_slide blocks are
# seeded too -- they are solid wall geometry, not trigger pads.
const D12_GROUNDING_SEED_RECTS := [
	["L056", Rect2(4, 486, 140, 46)],
	["L057", Rect2(98, 150, 46, 238)],
	["L057", Rect2(4, 342, 140, 46)],
	["L057", Rect2(1008, 196, 46, 48)],
	["L057", Rect2(1008, 340, 46, 48)],
	["L057", Rect2(1008, 486, 46, 46)],
	["L057", Rect2(4, 446, 60, 28)],
	["L058", Rect2(4, 340, 50, 48)],
	["L058", Rect2(1008, 390, 142, 46)],
	["L058", Rect2(4, 52, 1272, 62)],
	["L058", Rect2(4, 612, 1272, 108)],
	["L059", Rect2(242, 52, 46, 240)],
	["L059", Rect2(242, 390, 46, 330)],
	["L059", Rect2(384, 52, 46, 288)],
	["L059", Rect2(384, 438, 46, 282)],
	["L059", Rect2(528, 52, 46, 144)],
	["L059", Rect2(528, 294, 46, 426)],
	["L059", Rect2(672, 52, 46, 432)],
	["L059", Rect2(672, 582, 46, 138)],
	["L059", Rect2(816, 52, 46, 240)],
	["L059", Rect2(816, 390, 46, 330)],
	["L059", Rect2(960, 52, 46, 288)],
	["L059", Rect2(960, 438, 46, 282)],
	["L059", Rect2(1104, 52, 46, 288)],
	["L059", Rect2(1104, 438, 46, 282)],
	["L059", Rect2(1200, 390, 74, 44)],
	["L059", Rect2(4, 390, 90, 44)],
	["L060", Rect2(50, 52, 46, 98)],
	["L060", Rect2(4, 150, 92, 46)],
	["L060", Rect2(4, 294, 44, 46)],
	["L060", Rect2(4, 438, 44, 46)],
	["L060", Rect2(4, 582, 44, 138)],
	["L060", Rect2(1248, 196, 28, 48)],
	["L060", Rect2(1248, 340, 28, 48)],
	["L060", Rect2(1230, 486, 44, 44)],
]
# Door 13 D13-4 (01 Dec 2026): rule-8 keep-out (tops y52 < 90) --
# 13 exact rects (DESIGN-SPEC rev. 3 §7 D13-4). Mirrors
# tools/check_levels.py D13_KEEPOUT_PLATFORM_RECTS -- the two must
# never drift.
const D13_KEEPOUT_PLATFORM_RECTS := [
	Rect2(144, 52, 48, 48),
	Rect2(1104, 52, 46, 48),
	Rect2(100, 52, 140, 48),
	Rect2(384, 52, 48, 48),
	Rect2(576, 52, 142, 48),
	Rect2(816, 52, 142, 48),
	Rect2(384, 52, 144, 48),
	Rect2(672, 52, 142, 48),
	Rect2(960, 52, 142, 48),
	Rect2(288, 52, 44, 50),
	Rect2(636, 52, 24, 16),
	Rect2(48, 52, 1200, 48),
]
# Door 13 D13-5 (01 Dec 2026): rule-2 w<48 minima -- 15 exact
# (level, rect) pairs (DESIGN-SPEC rev. 3 §7 D13-5). The drop_bar
# (w44), nub318 (w24), wall nub (w16), pillars/notches/nubs (w44-46)
# are structural / triggers, never landing surfaces. Mirrors
# tools/check_levels.py D13_BOUNDS_EXEMPT_RECTS -- the two must
# never drift.
const D13_BOUNDS_EXEMPT_RECTS := [
	["L061", Rect2(1104, 52, 46, 48)],
	["L062", Rect2(146, 388, 46, 98)],
	["L062", Rect2(386, 388, 46, 98)],
	["L062", Rect2(624, 388, 46, 98)],
	["L062", Rect2(864, 388, 46, 98)],
	["L062", Rect2(1104, 388, 46, 98)],
	["L063", Rect2(1152, 532, 46, 48)],
	["L064", Rect2(288, 52, 44, 50)],
	["L064", Rect2(636, 52, 24, 16)],
	["L064", Rect2(48, 256, 16, 26)],
	["L065", Rect2(720, 100, 46, 48)],
	["L065", Rect2(1008, 100, 46, 48)],
	["L065", Rect2(292, 196, 44, 50)],
	["L065", Rect2(576, 196, 46, 50)],
	["L065", Rect2(864, 196, 46, 50)],
]
# Door 13 D13-6 (01 Dec 2026): rule-7 grounding seeds -- 39 exact
# (level, rect) pairs (DESIGN-SPEC rev. 3 §7 D13-6). L061 all 7
# rects; L062 the 5 w46 pillars + the 4 top bars (the floor mass is
# grounded by the floating-slab exception; the w48 wall block rests
# on it with 48 px overlap and needs no seed); L063 all 9 rects;
# L064 the 2 ledges + long bar + drop_bar + nub318 + wall nub (the
# lower bar is grounded -- bottom at y720); L065 the ceiling band +
# 3 notches + long bar + 3 nubs (the floor mass is grounded --
# bottom at y720). The B/C pillar and nub resting overlaps are
# 44-46 px, below the rule-7 >= 48 px resting overlap, which is why
# the pillars/nubs are seeded rather than rested. NOTE: unlike the
# D07-D12 seed lists this one holds NON-solid kinds too (the L061
# falling platform, the L064 drop_bar) -- the seed branch in
# _vis_grounded_flags accepts solid/falling/drop_bar for D13, and
# validate_visual_rules exempts a seeded falling/drop_bar from the
# unsupported check. Mirrors tools/check_levels.py
# D13_GROUNDING_SEED_RECTS -- the two must never drift.
const D13_GROUNDING_SEED_RECTS := [
	["L061", Rect2(48, 486, 144, 46)],
	["L061", Rect2(292, 486, 140, 46)],
	["L061", Rect2(576, 486, 142, 46)],
	["L061", Rect2(864, 486, 142, 46)],
	["L061", Rect2(1104, 486, 144, 46)],
	["L061", Rect2(144, 52, 48, 48)],
	["L061", Rect2(1104, 52, 46, 48)],
	["L062", Rect2(146, 388, 46, 98)],
	["L062", Rect2(386, 388, 46, 98)],
	["L062", Rect2(624, 388, 46, 98)],
	["L062", Rect2(864, 388, 46, 98)],
	["L062", Rect2(1104, 388, 46, 98)],
	["L062", Rect2(100, 52, 140, 48)],
	["L062", Rect2(384, 52, 48, 48)],
	["L062", Rect2(576, 52, 142, 48)],
	["L062", Rect2(816, 52, 142, 48)],
	["L063", Rect2(48, 532, 48, 48)],
	["L063", Rect2(100, 52, 140, 48)],
	["L063", Rect2(384, 52, 144, 48)],
	["L063", Rect2(672, 52, 142, 48)],
	["L063", Rect2(960, 52, 142, 48)],
	["L063", Rect2(244, 580, 140, 48)],
	["L063", Rect2(528, 580, 142, 48)],
	["L063", Rect2(816, 580, 142, 48)],
	["L063", Rect2(1152, 532, 46, 48)],
	["L064", Rect2(48, 534, 144, 46)],
	["L064", Rect2(1104, 534, 144, 46)],
	["L064", Rect2(480, 582, 334, 46)],
	["L064", Rect2(288, 52, 44, 50)],
	["L064", Rect2(636, 52, 24, 16)],
	["L064", Rect2(48, 256, 16, 26)],
	["L065", Rect2(48, 52, 1200, 48)],
	["L065", Rect2(432, 100, 48, 48)],
	["L065", Rect2(720, 100, 46, 48)],
	["L065", Rect2(1008, 100, 46, 48)],
	["L065", Rect2(48, 246, 1054, 142)],
	["L065", Rect2(292, 196, 44, 50)],
	["L065", Rect2(576, 196, 46, 50)],
	["L065", Rect2(864, 196, 46, 50)],
]
# Door 14 D14-4 (01 Dec 2026): rule-8 keep-out (top y52 < 90) --
# 1 exact rect: the L068 ceiling band. Mirrors
# tools/check_levels.py D14_KEEPOUT_PLATFORM_RECTS -- the two must
# never drift.
const D14_KEEPOUT_PLATFORM_RECTS := [
	Rect2(48, 52, 1198, 40),
]
# Door 14 D14-5 (01 Dec 2026): rule-2 w<48 minima -- exact
# (level, rect) pairs (DESIGN-SPEC rev. 3.1 §6). Mirrors
# tools/check_levels.py D14_BOUNDS_EXEMPT_RECTS -- the two must
# never drift.
const D14_BOUNDS_EXEMPT_RECTS := [
	["L066", Rect2(1216, 476, 12, 8)],
	["L066", Rect2(576, 342, 46, 44)],
	["L067", Rect2(48, 532, 42, 46)],  # D14-DATA-21 (cycle 3): official ledge 46 px tall, was 34
	["L068", Rect2(624, 94, 44, 94)],  # D14 fix-round 1 (F-4): spine h94, was 50
	["L068", Rect2(48, 190, 42, 528)],
	["L068", Rect2(624, 288, 44, 46)],  # D14 fix-round 1 (F-4): spine2 h46, was 40
	["L068", Rect2(624, 432, 44, 46)],  # D14 fix-round 1 (F-4): spine3 h46, was 40
	["L068", Rect2(1202, 576, 44, 142)],
	["L069", Rect2(624, 96, 46, 46)],  # D14 fix-round 1: top block 46x46, was 44x44
	["L069", Rect2(624, 674, 44, 46)],
	["L070", Rect2(432, 482, 44, 46)],  # D14 fix-round 3 (F3-2): in-mask 44x46, was 42x44
	["L070", Rect2(528, 434, 46, 46)],  # D14 fix-round 3 (F3-2): in-mask 46x46, was 42x44
	["L070", Rect2(624, 386, 46, 46)],  # D14 fix-round 3 (F3-2): in-mask 46x46, was 42x44
	["L070", Rect2(720, 338, 46, 46)],  # D14 fix-round 3 (F3-2): in-mask 46x46, was 42x44
	["L070", Rect2(816, 288, 48, 48)],  # D14 fix-round 3 (F3-2): in-mask 48x48, was 42x44 at y290
]
# Door 14 fix-round 1 (01 Dec 2026): below-frame rest rects --
# the L067 pistons rest with their tops at y712 and platR2 rests
# with its top at y720 (off-screen), so their bodies (48/48/42/40
# px tall) legitimately extend below the 720 frame -- officially
# they emerge from below the frame (the video proves the rest tops;
# the bodies continue below the frame edge). Scoped to these exact
# rects on L067 only; the moving ENDS are all in bounds (the
# pistons rise to y592/y252, platR2 to y190). Mirrors
# tools/check_levels.py D14_BELOW_FRAME_RECTS -- the two must
# never drift.
const D14_BELOW_FRAME_RECTS := [
	["L067", Rect2(408, 712, 94, 48)],
	["L067", Rect2(744, 712, 92, 48)],
	["L067", Rect2(176, 712, 204, 42)],
	["L067", Rect2(1008, 720, 142, 40)],
]
# Door 19 rev. 3.5 D19-10 (04 Dec 2026, recheck fix round 1):
# lift 5's rest rect is 480 tall (top y578, bottom y1058) -- the
# block is rigid and exits the frame, so its body legitimately
# extends below the 720 frame at rest (the D14 precedent: the
# L067 pistons / platR2). Scoped to these exact rects on L094
# only; the moving END (top_y -480) is above the frame, not
# below it. Mirrors tools/check_levels.py D19_BELOW_FRAME_RECTS
# -- the two must never drift.
const D19_BELOW_FRAME_RECTS := [
	["L094", Rect2(1000, 578, 46, 480)],
	["L094", Rect2(234, 578, 46, 480)],
]
# Door 14 fix-round 1 (01 Dec 2026, V-1): moving-end rects that
# legitimately leave the frame -- L070 Bar C slides fully off the
# LEFT edge (rest x952, dx -1000, end x-48, right edge 92 at full
# extension), as officially (f15395-f15555: slides off, teleports
# back). Scoped to this exact end rect on L070 only. The checker
# does not bounds-check moving ends, so this list lives in the
# runtime validator only (no check_levels.py mirror).
const D14_MOVING_END_EXEMPT_RECTS := [
	["L070", Rect2(-48, 338, 140, 44)],
]
# Door 14 D14-1 (01 Dec 2026): saw radius carve-out -- the L068
# corridor saw is a 92 px disc (r46, measured). Mirrors
# tools/check_levels.py D14_SAW_R_MAX -- the two must never drift.
# (Centre y215, rev. 3.3 — was y194 before the fix round.)
const D14_SAW_R_MAX := [
	["L068", 1200.0, 215.0, 46.0],
]
# Door 14 D14-2 (01 Dec 2026): rule-7 suspended saws -- the L067
# B saws float 14 px above P1's top (burst-gated, never seated).
# Exact (level, x, y) only. Mirrors tools/check_levels.py
# D14_RULE7_SUSPENDED_SAWS -- the two must never drift.
const D14_RULE7_SUSPENDED_SAWS := [
	["L067", 262.0, 216.0],
	["L067", 310.0, 216.0],
	["L067", 358.0, 216.0],
]
# Door 14 D14-3 (01 Dec 2026): door-zone exemption -- the L069 D
# disc IS the door guardian (centre at the door); the door is
# enterable only while the disc is small (hold_min window).
# Exact (level, x, y) only. Mirrors tools/check_levels.py
# D14_DOOR_ZONE_SAWS -- the two must never drift.
const D14_DOOR_ZONE_SAWS := [
	["L069", 646.0, 644.0],
]
# Door 14 D14-5 (01 Dec 2026): rule-7 grounding seeds -- 39 exact
# (level, rect) pairs. Mirrors tools/check_levels.py
# D14_GROUNDING_SEED_RECTS -- the two must never drift.
const D14_GROUNDING_SEED_RECTS := [
	["L066", Rect2(48, 342, 528, 44)],
	["L066", Rect2(622, 342, 528, 44)],
	["L066", Rect2(576, 342, 46, 44)],
	["L066", Rect2(48, 486, 1032, 92)],
	["L066", Rect2(1150, 486, 96, 92)],
	["L066", Rect2(1216, 476, 12, 8)],
	["L066", Rect2(1080, 486, 70, 92)],  # D14 fix-round 1 (F-11): lift body h92, was 44
	["L067", Rect2(48, 532, 42, 46)],  # D14-DATA-21 (cycle 3): official ledge 46 px tall, was 34
	["L067", Rect2(1156, 144, 90, 48)],  # D14-DATA-21 (cycle 3): official ledge 48 px tall, was 44
	["L067", Rect2(408, 712, 94, 48)],  # D14 fix-round 1 (M-4/F-3): piston rest y712, was 672
	["L067", Rect2(744, 712, 92, 48)],  # D14 fix-round 1 (M-4/F-3): piston rest y712, was 672
	["L067", Rect2(176, 712, 204, 42)],  # D14 fix-round 1 (M-3): P1 rest y712, was 678
	["L067", Rect2(460, 310, 546, 44)],  # D14 fix-round 1 (M-6/F-2): platR to x1006, h44
	["L067", Rect2(1008, 720, 142, 40)],  # D14 fix-round 1 (M-7): platR2 rest y720, was 470
	["L068", Rect2(48, 52, 1198, 40)],
	["L068", Rect2(624, 94, 44, 94)],  # D14 fix-round 1 (F-4): spine h94, was 50
	["L068", Rect2(48, 144, 90, 44)],
	["L068", Rect2(48, 240, 1150, 46)],
	["L068", Rect2(624, 288, 44, 46)],  # D14 fix-round 1 (F-4): spine2 h46, was 40
	["L068", Rect2(48, 388, 1198, 42)],
	["L068", Rect2(624, 432, 44, 46)],  # D14 fix-round 1 (F-4): spine3 h46, was 40
	["L068", Rect2(48, 532, 1198, 42)],
	["L069", Rect2(624, 96, 46, 46)],  # D14 fix-round 1: top block 46x46, was 44x44
	["L070", Rect2(432, 482, 44, 46)],  # D14 fix-round 3 (F3-2): in-mask 44x46, was 42x44
	["L070", Rect2(528, 434, 46, 46)],  # D14 fix-round 3 (F3-2): in-mask 46x46, was 42x44
	["L070", Rect2(624, 386, 46, 46)],  # D14 fix-round 3 (F3-2): in-mask 46x46, was 42x44
	["L070", Rect2(720, 338, 46, 46)],  # D14 fix-round 3 (F3-2): in-mask 46x46, was 42x44
	["L070", Rect2(816, 288, 48, 48)],  # D14 fix-round 3 (F3-2): in-mask 48x48, was 42x44 at y290
	["L070", Rect2(912, 240, 94, 478)],
	["L070", Rect2(142, 560, 140, 42)],  # D14 fix-round 1 (M-14/F-9): E lift rest y560, was 546
	["L070", Rect2(142, 98, 140, 44)],
	["L070", Rect2(240, 144, 140, 44)],
	["L070", Rect2(952, 338, 140, 44)],
	["L070", Rect2(368, 532, 138, 44)],  # D14 fix-round 1 (F-8): y266 bar h44, was 26
	["L070", Rect2(142, 604, 140, 42)],
]
# Door 14 D14-6 (01 Dec 2026): L069's spawn (644,96) is the
# official Stage D start (feet y96 < 134). Scoped to that exact
# spawn on L069 only. Mirrors tools/check_levels.py D14_CAP_SPAWN.
const D14_CAP_SPAWN := Vector2(644, 96)
# Door 14 D14-7 (01 Dec 2026): L067's door stands on a high ledge
# (base y142 < 174). Scoped to that exact door on L067 only.
# Mirrors tools/check_levels.py D14_LEDGE_DOOR.
const D14_LEDGE_DOOR := Vector2(1223, 142)
# Door 13 D13-2 (01 Dec 2026): the L064 drop_bar teeth hang from
# the bar's underside (a drop_bar, not a solid), so no solid bottom
# sits at y102 -- accepted unseated, exact rect only. Mirrors
# tools/check_levels.py D13_TEETH_RECTS -- the two must never drift.
const D13_TEETH_RECT := Rect2(292, 102, 40, 10)
# Door 15 D15-R8 (02 Dec 2026): rule-8 keep-out (tops y48-y70 <
# 90) -- exact (level, rect) pairs: the official geometry genuinely
# starts at y48-52 (the top chrome is y0-52; D06 precedent).
# Mirrors tools/check_levels.py D15_KEEPOUT_PLATFORM_RECTS -- the
# two must never drift.
const D15_KEEPOUT_PLATFORM_RECTS := [
	["L071", Rect2(622, 52, 48, 668)],
	["L072", Rect2(1250, 52, 30, 668)],
	["L073", Rect2(0, 70, 44, 314)],
	["L073", Rect2(1250, 52, 30, 380)],
	["L074", Rect2(0, 70, 44, 648)],
	["L074", Rect2(286, 52, 48, 380)],
	["L074", Rect2(574, 52, 48, 380)],
	["L074", Rect2(864, 52, 48, 380)],
	["L074", Rect2(1152, 52, 48, 380)],
	["L074", Rect2(286, 48, 240, 46)],
	["L074", Rect2(574, 48, 242, 46)],
	["L074", Rect2(864, 48, 240, 46)],
]
# Door 15 D15-R2 (02 Dec 2026): rule-2 w<48 / h<16 minima --
# exact (level, rect) pairs: the L072 right wall (w30), the L073
# walls (w44/w30), the L074 left wall (w44) + right wall (w30),
# and the four L074 nubs (visual, w24/h12). Structural walls /
# visual bumps, never wide landing surfaces. Mirrors
# tools/check_levels.py D15_BOUNDS_EXEMPT_RECTS -- the two must
# never drift.
const D15_BOUNDS_EXEMPT_RECTS := [
	["L072", Rect2(1250, 52, 30, 668)],
	["L073", Rect2(0, 70, 44, 314)],
	["L073", Rect2(0, 530, 44, 188)],
	["L073", Rect2(1250, 52, 30, 380)],
	["L073", Rect2(1250, 530, 30, 188)],
	["L074", Rect2(0, 70, 44, 648)],
	["L074", Rect2(1250, 436, 30, 282)],
	["L074", Rect2(56, 128, 24, 12)],
	["L074", Rect2(490, 128, 24, 12)],
	["L074", Rect2(1020, 128, 24, 12)],
	["L074", Rect2(732, 226, 24, 10)],
]
# Door 15 D15-4 (02 Dec 2026): saw radius MIN carve-out -- the
# five L072 saws ship r16 (Ø32, measured -- the lethal radius is
# smaller than the drawn Ø48; the schema fixes lethal = r, so the
# design ships r16 with the visual cost stated, spec §7 D15-4).
# [level, x, y, min_r]. Every other saw keeps 18..40. Mirrors
# tools/check_levels.py D15_SAW_R_MIN -- the two must never drift.
const D15_SAW_R_MIN := [
	["L072", 20.0, 604.0, 16.0],
	["L072", 162.0, 604.0, 16.0],
	["L072", 308.0, 604.0, 16.0],
	["L072", 452.0, 604.0, 16.0],
	["L072", 596.0, 604.0, 16.0],
]
# Door 15 D15-R7 (saws) (02 Dec 2026): rule-7 suspended saws --
# the five L072 discs float in the open fall zone (nearest solid
# 74 px), as in the official. Exact (level, x, y) only. Mirrors
# tools/check_levels.py D15_RULE7_SUSPENDED_SAWS -- the two must
# never drift.
const D15_RULE7_SUSPENDED_SAWS := [
	["L072", 20.0, 604.0],
	["L072", 162.0, 604.0],
	["L072", 308.0, 604.0],
	["L072", 452.0, 604.0],
	["L072", 596.0, 604.0],
]
# Door 15 D15-R7 (02 Dec 2026, fix round): rule-7 grounding seeds
# -- 44 exact (level, rect) pairs. The official Wraparound stages
# are floating bars / blocks / pillars / ledges by design (the video
# proves it). Seeds are `solid` kind, PLUS the four L074
# `pillar_retract` segments (rev. 4.1: the segments are seeded as
# LOAD-STATE grounding only -- continuous with the seeded hanging
# above and the floor-grounded stump below -- so the door ledge can
# rest on the P4 segment via _resting_on; the segments are motion,
# not static grounding, per spec §7). Mirrors
# tools/check_levels.py D15_GROUNDING_SEED_RECTS -- the two must
# never drift.
const D15_GROUNDING_SEED_RECTS := [
	["L071", Rect2(574, 288, 144, 48)],
	["L072", Rect2(0, 482, 92, 48)],
	["L072", Rect2(1056, 144, 224, 48)],
	["L072", Rect2(1056, 192, 48, 144)],
	["L072", Rect2(1152, 288, 128, 48)],
	["L073", Rect2(0, 70, 44, 314)],
	["L073", Rect2(0, 530, 44, 188)],
	["L073", Rect2(1250, 52, 30, 380)],
	["L073", Rect2(1250, 530, 30, 188)],
	["L073", Rect2(0, 384, 188, 48)],
	["L073", Rect2(0, 482, 286, 46)],
	["L073", Rect2(430, 482, 96, 46)],
	["L073", Rect2(672, 482, 96, 46)],
	["L073", Rect2(912, 482, 96, 48)],
	["L073", Rect2(1152, 482, 128, 46)],
	["L074", Rect2(286, 52, 48, 380)],
	["L074", Rect2(574, 52, 48, 380)],
	["L074", Rect2(864, 52, 48, 380)],
	["L074", Rect2(1152, 52, 48, 380)],
	["L074", Rect2(286, 432, 48, 146)],
	["L074", Rect2(574, 432, 48, 146)],
	["L074", Rect2(864, 432, 48, 146)],
	["L074", Rect2(1152, 432, 48, 146)],
	["L074", Rect2(430, 144, 192, 48)],
	["L074", Rect2(672, 144, 240, 48)],
	["L074", Rect2(960, 144, 240, 48)],
	["L074", Rect2(286, 240, 144, 48)],
	["L074", Rect2(574, 240, 242, 48)],
	["L074", Rect2(864, 240, 240, 48)],
	["L074", Rect2(0, 144, 188, 48)],
	["L074", Rect2(0, 288, 188, 48)],
	["L074", Rect2(0, 70, 44, 648)],
	["L074", Rect2(1250, 436, 30, 282)],
	["L075", Rect2(0, 144, 960, 48)],
	["L075", Rect2(1104, 144, 176, 46)],
	["L075", Rect2(0, 240, 574, 48)],
	["L075", Rect2(720, 240, 560, 48)],
	["L075", Rect2(0, 336, 286, 48)],
	["L075", Rect2(430, 336, 850, 48)],
	["L075", Rect2(0, 434, 864, 46)],
	["L075", Rect2(1008, 434, 272, 46)],
	["L075", Rect2(0, 530, 574, 48)],
	["L075", Rect2(720, 530, 560, 48)],
	["L075", Rect2(574, 580, 146, 92)],
]
# Door 15 D15-R7 (teeth seating) (02 Dec 2026): the L073 bottom
# strip hangs in the wrap zone (no pit-floor solid exists in the
# official) and the L074 spike-floor segments rise into view with
# nothing beneath them -- accepted unseated, exact (level, rect)
# only. Mirrors tools/check_levels.py D15_TEETH_RECTS -- the two
# must never drift.
const D15_TEETH_RECTS := [
	["L073", Rect2(238, 640, 240, 76)],
	["L074", Rect2(44, 672, 242, 44)],
	["L074", Rect2(334, 672, 240, 44)],
	["L074", Rect2(622, 672, 242, 44)],
	["L074", Rect2(912, 672, 286, 44)],
	["L074", Rect2(1200, 672, 48, 44)],
]
# Door 15 D15-E1 (02 Dec 2026): L075's door stands on bar 1
# (base y144 < 174). Scoped to that exact door on L075 only.
# Mirrors tools/check_levels.py D15_LEDGE_DOOR.
const D15_LEDGE_DOOR := Vector2(308, 144)
# Door 15 D15-A3 (02 Dec 2026): rule-3 timing-aware door safe
# zone -- the L071 crossbar spikes [574,274,48,14] overlap the
# rest door rect, but the spikes are DOWN at rest and the door
# slides away on the same exit_bottom trigger before they pop
# (0.13 s later; L009 P-D2-14 precedent). Exact (level, rect)
# only. Mirrors tools/check_levels.py D15_DOOR_ZONE_SPIKES.
const D15_DOOR_ZONE_SPIKES := [
	["L071", Rect2(574, 274, 48, 14)],
]
# Door 16 D16-1 (02 Dec 2026): rule-2 w<48 / h<16 minima -- exact
# (level, rect) pairs: the L078 top-right mass (w30) and the four
# L079 walls/pillars (w44/w46/w30/w30). Structural walls, never wide
# landing surfaces. Fix round 2 cycle 1 (R2-A1(b)): the L077 P2
# piston [382,288,24,240] is a moving trigger column, not a wide
# landing surface -- when closed it is a 24-px walk surface (the
# official S2 slot, hero ~13 px wide); when open it IS the slot.
# Mirrors tools/check_levels.py D16_BOUNDS_EXEMPT_RECTS -- the two
# must never drift.
const D16_BOUNDS_EXEMPT_RECTS := [
	["L077", Rect2(382, 288, 24, 240)],
	["L078", Rect2(1250, 52, 30, 42)],
	["L079", Rect2(0, 52, 44, 668)],
	["L079", Rect2(1154, 52, 46, 284)],
	["L079", Rect2(1250, 52, 30, 284)],
	["L079", Rect2(1250, 384, 30, 336)],
]
# Door 16 D16 (02 Dec 2026): rule-8 keep-out (tops y52 < 90) --
# exact (level, rect) pairs: the official geometry genuinely starts
# at y52 (the top chrome is y0-52; D06 precedent). Mirrors
# tools/check_levels.py D16_KEEPOUT_PLATFORM_RECTS -- the two must
# never drift.
const D16_KEEPOUT_PLATFORM_RECTS := [
	["L077", Rect2(0, 52, 1280, 90)],
	["L078", Rect2(1250, 52, 30, 42)],
	["L078", Rect2(870, 52, 52, 36)],
	["L079", Rect2(0, 52, 44, 668)],
	["L079", Rect2(1154, 52, 46, 284)],
	["L079", Rect2(1250, 52, 30, 284)],
	# Rev. 4.4 (R-A1): the L079 wall cap [1200,52,50,44] — the
	# official dark rect, present from load, fading on the first
	# wrap-hang.
	["L079", Rect2(1200, 52, 50, 44)],
]
# Door 16 D16 (02 Dec 2026): rule-7 grounding seeds -- 12 exact
# (level, rect) pairs. The Palace Final stages are floating bars /
# pillars / a walk band by design (the video proves it). Mirrors
# tools/check_levels.py D16_GROUNDING_SEED_RECTS -- the two must
# never drift.
const D16_GROUNDING_SEED_RECTS := [
	["L076", Rect2(46, 384, 1200, 16)],
	["L077", Rect2(0, 52, 1280, 90)],
	["L077", Rect2(92, 288, 1108, 240)],
	["L078", Rect2(332, 568, 48, 58)],
	["L078", Rect2(430, 240, 192, 48)],
	["L078", Rect2(672, 240, 192, 48)],
	["L078", Rect2(334, 230, 48, 58)],
	["L078", Rect2(620, 240, 50, 48)],
	["L078", Rect2(1250, 52, 30, 42)],
	["L079", Rect2(0, 336, 1280, 48)],
	["L079", Rect2(1154, 52, 46, 284)],
	["L079", Rect2(1250, 52, 30, 284)],
]
# Door 16 D16-7 (02 Dec 2026): saw radius MAX carve-out -- the two
# L079 saws ship r50 (measured -- the giant gate blades are bigger
# than the schema's 18..40; D16 IS in the saw family, so the family
# check applies and the max is widened by exact (level, x, y)
# only). [level, x, y, max_r]. Every other saw keeps 18..40.
# Mirrors tools/check_levels.py D16_SAW_R_MAX -- the two must never
# drift.
const D16_SAW_R_MAX := [
	["L079", 62.0, 336.0, 50.0],
	["L079", 85.0, 384.0, 50.0],
]
# Door 16 D16-7 (02 Dec 2026): the two L079 gate saws are hidden at
# load and appear only in the reveal (spec §4), so they are
# time-gated OUT of the spawn and door safe zones -- exact
# (level, x, y) only. Mirrors tools/check_levels.py
# D16_DOOR_ZONE_SAWS / D16_SPAWN_ZONE_SAWS -- the two must never
# drift.
const D16_DOOR_ZONE_SAWS := [
	["L079", 62.0, 336.0],
	["L079", 85.0, 384.0],
]
const D16_SPAWN_ZONE_SAWS := [
	["L079", 62.0, 336.0],
	["L079", 85.0, 384.0],
]
# Door 17 D17-1 (03 Dec 2026): Ball Mission (L081-L085).
# Carve-outs, DESIGN-SPEC rev. 3.1 §6/§8. Mirrors
# tools/check_levels.py D17_* -- the two must never drift.
# NIGHTMARE LOAD (03 Dec 2026): game.gd _build_from_dict DOES
# re-validate the level dict it is given (game.gd:197), and in
# nightmare mode that dict is the TTNightmare.apply() output --
# so every exact-rect list below accepts BOTH the shipped rect
# and its deterministic mirror (x' = 1280 - x - w). The L015
# slide-end precedent: mirrored L015 validates '' only with the
# mirror form included. The checker side stays normal-mode only
# (it validates the shipped file); only level_data.gd needs both
# forms. Verified live 03 Dec with probes/nm_d17_load_probe.gd:
# without the mirror forms, 4/5 mirrored D17 levels fail
# validation at load (L081-L083 w-min, L084 spawn_delay_s pin).
# Rule-2 w<48 / h<16 minima -- exact (level, rect) pairs: the
# eight 8-px side walls (structural, never landing surfaces) and
# the L084 wall strip (w42, structural).
const D17_BOUNDS_EXEMPT_RECTS := [
	["L081", Rect2(32, 98, 8, 428)],
	["L081", Rect2(1238, 98, 8, 428)],
	["L082", Rect2(32, 0, 8, 526)],
	["L082", Rect2(1238, 0, 8, 526)],
	["L083", Rect2(32, 48, 8, 526)],
	["L083", Rect2(1238, 48, 8, 526)],
	["L084", Rect2(32, 0, 8, 526)],
	["L084", Rect2(1238, 0, 8, 526)],
	["L084", Rect2(40, 92, 42, 386)],
	# Mirror forms (nightmare load -- see the header note above).
	["L081", Rect2(1240, 98, 8, 428)],
	["L081", Rect2(34, 98, 8, 428)],
	["L082", Rect2(1240, 0, 8, 526)],
	["L082", Rect2(34, 0, 8, 526)],
	["L083", Rect2(1240, 48, 8, 526)],
	["L083", Rect2(34, 48, 8, 526)],
	["L084", Rect2(1240, 0, 8, 526)],
	["L084", Rect2(34, 0, 8, 526)],
	["L084", Rect2(1198, 92, 42, 386)],
]
# Door 17 D17-5 (03 Dec 2026): rule-8 keep-out (tops y < 90) --
# exact (level, rect) pairs: the L081 top surround band, the
# L082/L084 side walls + side surrounds (top y0), the L083 top
# band + side walls + side surrounds (top y48). Plus the mirror
# forms (nightmare load -- see the D17-1 header note; the two
# full-width bands are self-mirroring and need no second entry).
const D17_KEEPOUT_PLATFORM_RECTS := [
	["L081", Rect2(0, 0, 1280, 98)],
	["L082", Rect2(32, 0, 8, 526)],
	["L082", Rect2(1238, 0, 8, 526)],
	["L082", Rect2(0, 0, 40, 720)],
	["L082", Rect2(1238, 0, 42, 720)],
	["L083", Rect2(0, 0, 1280, 48)],
	["L083", Rect2(32, 48, 8, 526)],
	["L083", Rect2(1238, 48, 8, 526)],
	["L083", Rect2(0, 48, 40, 672)],
	["L083", Rect2(1238, 48, 42, 672)],
	["L084", Rect2(32, 0, 8, 526)],
	["L084", Rect2(1238, 0, 8, 526)],
	["L084", Rect2(0, 0, 40, 720)],
	["L084", Rect2(1238, 0, 42, 720)],
	# Mirror forms.
	["L082", Rect2(1240, 0, 8, 526)],
	["L082", Rect2(34, 0, 8, 526)],
	["L082", Rect2(1240, 0, 40, 720)],
	["L082", Rect2(0, 0, 42, 720)],
	["L083", Rect2(1240, 48, 8, 526)],
	["L083", Rect2(34, 48, 8, 526)],
	["L083", Rect2(1240, 48, 40, 672)],
	["L083", Rect2(0, 48, 42, 672)],
	["L084", Rect2(1240, 0, 8, 526)],
	["L084", Rect2(34, 0, 8, 526)],
	["L084", Rect2(1240, 0, 40, 720)],
	["L084", Rect2(0, 0, 42, 720)],
]
# Door 17 D17-4 (03 Dec 2026): rule-7 grounding seeds -- 12 exact
# (level, rect) pairs + 12 mirror forms: the eight side walls, the
# L084 wall strip, the L081 thinning platform and the two L085 side
# platforms. Kinds (solid, thinning) -- the thinning seed is a
# no-op for the fixpoint itself (only solids enter it) and is
# consumed by the thinning branch of the grounding check. Plus the
# mirror forms (nightmare load -- see the D17-1 header note).
const D17_GROUNDING_SEED_RECTS := [
	["L081", Rect2(32, 98, 8, 428)],
	["L081", Rect2(1238, 98, 8, 428)],
	["L081", Rect2(88, 314, 1102, 94)],
	["L082", Rect2(32, 0, 8, 526)],
	["L082", Rect2(1238, 0, 8, 526)],
	["L083", Rect2(32, 48, 8, 526)],
	["L083", Rect2(1238, 48, 8, 526)],
	["L084", Rect2(32, 0, 8, 526)],
	["L084", Rect2(1238, 0, 8, 526)],
	["L084", Rect2(40, 92, 42, 386)],
	["L085", Rect2(0, 242, 324, 46)],
	["L085", Rect2(952, 242, 328, 46)],
	# Mirror forms.
	["L081", Rect2(1240, 98, 8, 428)],
	["L081", Rect2(34, 98, 8, 428)],
	["L081", Rect2(90, 314, 1102, 94)],
	["L082", Rect2(1240, 0, 8, 526)],
	["L082", Rect2(34, 0, 8, 526)],
	["L083", Rect2(1240, 48, 8, 526)],
	["L083", Rect2(34, 48, 8, 526)],
	["L084", Rect2(1240, 0, 8, 526)],
	["L084", Rect2(34, 0, 8, 526)],
	["L084", Rect2(1198, 92, 42, 386)],
	["L085", Rect2(956, 242, 324, 46)],
	["L085", Rect2(0, 242, 328, 46)],
]
# Door 17 D17-B1 (03 Dec 2026): the L082 giant disc enters from
# above the frame by design (centre y -276, r 580): its data rect
# (638, -276, 1160, 1160) is accepted out of bounds and above the
# keep-out line. Exact (level, rect) only -- plus its mirror form
# (642, -276, 1160, 1160): the centre x mirrors as a point
# (1280 - 638 = 642). Nightmare load -- see the D17-1 header note.
const D17_BALL_BOUNDS_EXEMPT := [
	["L082", Rect2(638, -276, 1160, 1160)],
	["L082", Rect2(642, -276, 1160, 1160)],
]
# Door 17 D17-8 (03 Dec 2026): the L085 pit spikes sit on the
# frame bottom (y612 + 108 = 720) with no solid under them (the
# pit is the death plane) -- accepted unseated -- and are the pit
# floor, not a jumpable strip (strip cap is harness-only, so only
# the seating half is mirrored here). Exact (level, rect) only.
const D17_TEETH_RECTS := [
	["L085", Rect2(0, 612, 1280, 108)],
]
# Door 17 D17-2 (03 Dec 2026): the L084 third spike [966,514,14,14]
# overlaps the rest door zone, but the door teleports away on the
# hero-cx 456 trigger before the hero can reach it. Exact (level,
# rect) only -- plus its mirror form [300,514,14,14]. Nightmare
# load -- see the D17-1 header note.
const D17_DOOR_ZONE_SPIKES := [
	["L084", Rect2(966, 514, 14, 14)],
	["L084", Rect2(300, 514, 14, 14)],
]
# Door 18 D18-1 (03 Dec 2026): Crates Mission (L086-L090).
# Carve-outs, DESIGN-SPEC rev. 3.1 §6/§7. Mirrors
# tools/check_levels.py D18_* -- the two must never drift.
# NIGHTMARE LOAD: every exact-rect list below accepts BOTH the
# shipped rect and its deterministic mirror (x' = 1280 - x - w
# for rects, x' = 1280 - x for points -- the D17-NM lesson:
# game.gd _build_from_dict re-validates the TTNightmare.apply()
# output at load, so a list without the mirror forms fails 4/5
# mirrored D17 levels; the same holds for D18). Centre-based
# rects (the saw_column bbox) mirror their x as a POINT
# (45 -> 1235), like the D17 ball (638 -> 642).
# Rule-2 w<48 minima -- exact (level, rect) pairs: the three D
# tabs T1/T2/T3 (38-40 px) and the E tab M3 (42 px, D18-DATA-4).
const D18_BOUNDS_EXEMPT_RECTS := [
	["L089", Rect2(330, 192, 40, 48)],
	["L089", Rect2(572, 192, 38, 48)],
	["L089", Rect2(812, 192, 38, 48)],
	["L090", Rect2(1002, 52, 42, 44)],
	# Mirror forms.
	["L089", Rect2(910, 192, 40, 48)],
	["L089", Rect2(670, 192, 38, 48)],
	["L089", Rect2(430, 192, 38, 48)],
	["L090", Rect2(236, 52, 42, 44)],
]
# Door 18 D18-5 (03 Dec 2026): rule-8 keep-out (tops y < 90) --
# exact (level, rect) pairs: the top/side surrounds + the E maze
# bars M1/M3 + the D wall W1. The two full-width top bands are
# self-mirroring and need no second entry.
const D18_KEEPOUT_PLATFORM_RECTS := [
	["L086", Rect2(0, 0, 1280, 96)],
	["L087", Rect2(0, 0, 1280, 96)],
	["L088", Rect2(0, 0, 1280, 48)],
	["L088", Rect2(0, 48, 38, 672)],
	["L088", Rect2(1238, 48, 42, 672)],
	["L089", Rect2(0, 0, 182, 578)],
	["L089", Rect2(1190, 0, 90, 578)],
	["L089", Rect2(1094, 0, 96, 240)],
	["L090", Rect2(0, 0, 38, 626)],
	["L090", Rect2(1238, 0, 42, 626)],
	["L090", Rect2(806, 48, 48, 386)],
	["L090", Rect2(1002, 52, 42, 44)],
	# Mirror forms.
	["L088", Rect2(1242, 48, 38, 672)],
	["L088", Rect2(0, 48, 42, 672)],
	["L089", Rect2(1098, 0, 182, 578)],
	["L089", Rect2(0, 0, 90, 578)],
	["L089", Rect2(90, 0, 96, 240)],
	["L090", Rect2(1242, 0, 38, 626)],
	["L090", Rect2(0, 0, 42, 626)],
	["L090", Rect2(426, 48, 48, 386)],
	["L090", Rect2(236, 52, 42, 44)],
]
# Door 18 D18-7 (03 Dec 2026): rule-7 grounding seeds -- every
# floating gameplay rect in the five stages (see the checker-side
# list for the per-stage rationale). Kinds (solid, crate,
# rise_slab, slide_slab, rise_bridge, falling) -- the crate seeds are NOT
# no-ops for the fixpoint: C1a/C2a are the supports C1b/C2b rest
# on. Plus the mirror forms.
const D18_GROUNDING_SEED_RECTS := [
	["L086", Rect2(38, 336, 384, 46)],
	["L086", Rect2(566, 336, 288, 46)],
	["L086", Rect2(998, 336, 240, 46)],
	["L086", Rect2(182, 288, 96, 48)],
	["L086", Rect2(182, 240, 96, 48)],
	["L086", Rect2(710, 288, 96, 48)],
	["L086", Rect2(710, 240, 96, 48)],
	["L087", Rect2(354, 288, 136, 52)],
	["L087", Rect2(372, 340, 50, 94)],
	["L087", Rect2(710, 290, 48, 48)],
	["L088", Rect2(614, 192, 240, 48)],
	["L088", Rect2(638, 144, 192, 48)],
	["L088", Rect2(926, 240, 192, 48)],
	["L088", Rect2(998, 288, 144, 48)],
	["L088", Rect2(230, 386, 192, 48)],
	["L088", Rect2(374, 436, 48, 48)],
	["L088", Rect2(926, 386, 192, 48)],
	["L088", Rect2(902, 436, 144, 48)],
	["L088", Rect2(758, 482, 96, 48)],
	["L088", Rect2(974, 530, 192, 48)],
	["L088", Rect2(1192, 338, 48, 48)],
	["L088", Rect2(998, 578, 240, 48)],
	["L088", Rect2(38, 530, 144, 48)],
	["L089", Rect2(230, 240, 192, 96)],
	["L089", Rect2(330, 192, 40, 48)],
	["L089", Rect2(470, 240, 192, 96)],
	["L089", Rect2(572, 192, 38, 48)],
	["L089", Rect2(710, 240, 192, 96)],
	["L089", Rect2(812, 192, 38, 48)],
	["L089", Rect2(1094, 0, 96, 240)],
	["L089", Rect2(952, 240, 238, 98)],
	["L089", Rect2(182, 530, 144, 48)],
	["L089", Rect2(1046, 530, 144, 48)],
	["L089", Rect2(350, 530, 192, 46)],
	["L089", Rect2(594, 530, 192, 46)],
	["L089", Rect2(834, 530, 192, 46)],
	["L090", Rect2(806, 48, 48, 386)],
	["L090", Rect2(998, 96, 240, 48)],
	["L090", Rect2(1002, 52, 42, 44)],
	["L090", Rect2(806, 192, 290, 50)],
	["L090", Rect2(998, 288, 240, 50)],
	["L090", Rect2(806, 388, 290, 46)],
	["L090", Rect2(854, 482, 384, 48)],
	["L090", Rect2(38, 578, 858, 48)],
	["L090", Rect2(956, 578, 282, 48)],
	# D18-DATA-9: the L090 pit bridge at rest (floor-level, like
	# F1/F2) -- plus its mirror form below.
	["L090", Rect2(896, 578, 60, 48)],
	# Mirror forms.
	["L086", Rect2(858, 336, 384, 46)],
	["L086", Rect2(426, 336, 288, 46)],
	["L086", Rect2(42, 336, 240, 46)],
	["L086", Rect2(1002, 288, 96, 48)],
	["L086", Rect2(1002, 240, 96, 48)],
	["L086", Rect2(474, 288, 96, 48)],
	["L086", Rect2(474, 240, 96, 48)],
	["L087", Rect2(790, 288, 136, 52)],
	["L087", Rect2(858, 340, 50, 94)],
	["L087", Rect2(522, 290, 48, 48)],
	["L088", Rect2(426, 192, 240, 48)],
	["L088", Rect2(450, 144, 192, 48)],
	["L088", Rect2(162, 240, 192, 48)],
	["L088", Rect2(138, 288, 144, 48)],
	["L088", Rect2(858, 386, 192, 48)],
	["L088", Rect2(858, 436, 48, 48)],
	["L088", Rect2(162, 386, 192, 48)],
	["L088", Rect2(234, 436, 144, 48)],
	["L088", Rect2(426, 482, 96, 48)],
	["L088", Rect2(114, 530, 192, 48)],
	["L088", Rect2(40, 338, 48, 48)],
	["L088", Rect2(42, 578, 240, 48)],
	["L088", Rect2(1098, 530, 144, 48)],
	["L089", Rect2(858, 240, 192, 96)],
	["L089", Rect2(910, 192, 40, 48)],
	["L089", Rect2(618, 240, 192, 96)],
	["L089", Rect2(670, 192, 38, 48)],
	["L089", Rect2(378, 240, 192, 96)],
	["L089", Rect2(430, 192, 38, 48)],
	["L089", Rect2(90, 0, 96, 240)],
	["L089", Rect2(90, 240, 238, 98)],
	["L089", Rect2(954, 530, 144, 48)],
	["L089", Rect2(90, 530, 144, 48)],
	["L089", Rect2(738, 530, 192, 46)],
	["L089", Rect2(494, 530, 192, 46)],
	["L089", Rect2(254, 530, 192, 46)],
	["L090", Rect2(426, 48, 48, 386)],
	["L090", Rect2(42, 96, 240, 48)],
	["L090", Rect2(236, 52, 42, 44)],
	["L090", Rect2(184, 192, 290, 50)],
	["L090", Rect2(42, 288, 240, 50)],
	["L090", Rect2(184, 388, 290, 46)],
	["L090", Rect2(42, 482, 384, 48)],
	["L090", Rect2(384, 578, 858, 48)],
	["L090", Rect2(42, 578, 282, 48)],
	["L090", Rect2(324, 578, 60, 48)],
]
# Door 18 D18-1 (03 Dec 2026): the L090 saw-column data rect is
# the column's bounding box (centre x0 45, centre y 310, 152x732):
# the top disc reaches y-56 by design. Exact (level, rect) only --
# plus its mirror form (1235, 310, 152, 732): the centre x mirrors
# as a point (1280 - 45 = 1235), like the D17 ball.
const D18_SAW_COLUMN_BOUNDS_EXEMPT := [
	["L090", Rect2(45, 310, 152, 732)],
	["L090", Rect2(1235, 310, 152, 732)],
]
# Door 18 (03 Dec 2026): the pit-floor strips sit with no solid
# under them (L086 SP0, L089 SG, L090 PT) -- accepted unseated.
# Exact (level, rect) only, plus mirror forms. Mirrors
# tools/check_levels.py D18_TEETH_RECTS.
const D18_TEETH_RECTS := [
	["L086", Rect2(422, 370, 574, 10)],
	["L089", Rect2(326, 560, 720, 16)],
	["L090", Rect2(896, 610, 60, 14)],
	["L086", Rect2(284, 370, 574, 10)],
	["L089", Rect2(234, 560, 720, 16)],
	["L090", Rect2(324, 610, 60, 14)],
]
# Door 18 (03 Dec 2026): the L090 square saw [1098,534,42,42]
# (true rect) sits 9 px from the rest door rect, but it is a
# one-shot that disappears ts 17.3, ~5 s before the hero reaches
# the door. Exact (level, rect) only -- plus its mirror form
# [140,534,42,42]. Mirrors tools/check_levels.py
# D18_DOOR_ZONE_SAWS.
const D18_DOOR_ZONE_SAWS := [
	["L090", Rect2(1098, 534, 42, 42)],
	["L090", Rect2(140, 534, 42, 42)],
]
# Door 18 (03 Dec 2026): the L090 door rect overlaps M8 [854,482,
# 384,48] by 6 px only because the checker's 36x54 door is taller
# than the video door (34x42, top y536; M8 bottom y530 -- 6 px
# clearance in the video). Exact (level, rect) only, plus its
# mirror form. Mirrors tools/check_levels.py D18_DOOR_BLOCK_EXEMPT.
const D18_DOOR_BLOCK_EXEMPT := [
	["L090", Rect2(854, 482, 384, 48)],
	["L090", Rect2(42, 482, 384, 48)],
]
# Door 18 (03 Dec 2026): the L090 cap spawn (1164,94) is the
# official Stage E start (feet y94 < 134). Scoped to that exact
# spawn on L090 only -- plus its mirror form (116, 94): the spawn
# x mirrors as a point. Mirrors tools/check_levels.py
# D18_CAP_SPAWN.
const D18_CAP_SPAWN := [
	[1164.0, 94.0],
	[116.0, 94.0],
]
# Door 19 D19-5 (04 Dec 2026): rule-2 w<48 minima -- exact
# (level, rect) pairs: the four D lifts (46 px, lift 6 is 42 px)
# and the four C popups (44 px, swept rects). Plus mirror forms.
# Mirrors tools/check_levels.py D19_BOUNDS_EXEMPT_RECTS.
const D19_BOUNDS_EXEMPT_RECTS := [
	["L094", Rect2(232, 578, 46, 142)],
	["L094", Rect2(616, 578, 46, 142)],
	["L094", Rect2(1000, 578, 46, 480)],
	["L094", Rect2(1146, 436, 42, 284)],
	["L093", Rect2(424, 290, 44, 98)],
	["L093", Rect2(520, 290, 44, 98)],
	["L093", Rect2(664, 290, 44, 98)],
	["L093", Rect2(904, 290, 44, 98)],
	# Door 19 rev. 3.5 D19-13: the L092 floor fill (38w < 48, so
	# it needs the min-width exemption).
	["L092", Rect2(422, 482, 38, 194)],
	# Door 19 rev. 3.5 D19-15: the L095 right-edge block (38w).
	["L095", Rect2(1240, 528, 38, 50)],
	# Door 19 rev. 3.7 D19-20: the L094 outer-column top
	# steps (38w/41w < 48, static solids; rev. 3.8 D19-22).
	["L094", Rect2(0, 94, 38, 100)],
	["L094", Rect2(1239, 94, 41, 100)],
	# Door 19 rev. 3.7 D19-21: the L094 gap-6 ribbed collar,
	# 28 `visual` rects (3-15w, h2-8 — the h<16 branch
	# consults this same list, D15 precedent). Order:
	# necks, mids, wides (§6).
	["L094", Rect2(1143, 198, 15, 8)],
	["L094", Rect2(1176, 198, 15, 8)],
	["L094", Rect2(1143, 214, 15, 6)],
	["L094", Rect2(1176, 214, 15, 6)],
	["L094", Rect2(1143, 228, 15, 8)],
	["L094", Rect2(1176, 228, 15, 8)],
	["L094", Rect2(1143, 196, 9, 2)],
	["L094", Rect2(1182, 196, 9, 2)],
	["L094", Rect2(1143, 206, 9, 2)],
	["L094", Rect2(1182, 206, 9, 2)],
	["L094", Rect2(1143, 210, 9, 4)],
	["L094", Rect2(1182, 210, 9, 4)],
	["L094", Rect2(1143, 220, 9, 4)],
	["L094", Rect2(1182, 220, 9, 4)],
	["L094", Rect2(1143, 226, 9, 2)],
	["L094", Rect2(1182, 226, 9, 2)],
	["L094", Rect2(1143, 236, 9, 2)],
	["L094", Rect2(1182, 236, 9, 2)],
	["L094", Rect2(1143, 192, 3, 4)],
	["L094", Rect2(1188, 192, 3, 4)],
	["L094", Rect2(1143, 208, 3, 2)],
	["L094", Rect2(1188, 208, 3, 2)],
	["L094", Rect2(1143, 224, 3, 2)],
	["L094", Rect2(1188, 224, 3, 2)],
	["L094", Rect2(1143, 238, 3, 2)],
	["L094", Rect2(1188, 238, 3, 2)],
	["L094", Rect2(1143, 240, 3, 2)],
	["L094", Rect2(1188, 240, 3, 2)],
	# Door 19 rev. 3.9 D19-28: the L094 floor mass below y622
	# (46w/42w `visual` rects in the four lift gaps, y622-720;
	# visual-only, below the walkable floor).
	["L094", Rect2(232, 622, 46, 98)],
	["L094", Rect2(616, 622, 46, 98)],
	["L094", Rect2(1000, 622, 46, 98)],
	["L094", Rect2(1146, 622, 42, 98)],
	# Mirror forms.
	["L094", Rect2(1002, 578, 46, 142)],
	["L094", Rect2(618, 578, 46, 142)],
	["L094", Rect2(234, 578, 46, 480)],
	["L094", Rect2(92, 436, 42, 284)],
	["L092", Rect2(820, 482, 38, 194)],
	["L095", Rect2(2, 528, 38, 50)],
	# Door 19 rev. 3.7 D19-20/21: mirror forms of the
	# L094 side strips + the gap-6 collar ribs.
	# (Strips rev. 3.8 D19-22: 38/41.)
	["L094", Rect2(1242, 94, 38, 100)],
	["L094", Rect2(0, 94, 41, 100)],
	["L094", Rect2(122, 198, 15, 8)],
	["L094", Rect2(89, 198, 15, 8)],
	["L094", Rect2(122, 214, 15, 6)],
	["L094", Rect2(89, 214, 15, 6)],
	["L094", Rect2(122, 228, 15, 8)],
	["L094", Rect2(89, 228, 15, 8)],
	["L094", Rect2(128, 196, 9, 2)],
	["L094", Rect2(89, 196, 9, 2)],
	["L094", Rect2(128, 206, 9, 2)],
	["L094", Rect2(89, 206, 9, 2)],
	["L094", Rect2(128, 210, 9, 4)],
	["L094", Rect2(89, 210, 9, 4)],
	["L094", Rect2(128, 220, 9, 4)],
	["L094", Rect2(89, 220, 9, 4)],
	["L094", Rect2(128, 226, 9, 2)],
	["L094", Rect2(89, 226, 9, 2)],
	["L094", Rect2(128, 236, 9, 2)],
	["L094", Rect2(89, 236, 9, 2)],
	["L094", Rect2(134, 192, 3, 4)],
	["L094", Rect2(89, 192, 3, 4)],
	["L094", Rect2(134, 208, 3, 2)],
	["L094", Rect2(89, 208, 3, 2)],
	["L094", Rect2(134, 224, 3, 2)],
	["L094", Rect2(89, 224, 3, 2)],
	["L094", Rect2(134, 238, 3, 2)],
	["L094", Rect2(89, 238, 3, 2)],
	["L094", Rect2(134, 240, 3, 2)],
	["L094", Rect2(89, 240, 3, 2)],
	# Door 19 rev. 3.9 D19-28: mirror forms of the floor
	# mass below y622.
	["L094", Rect2(1002, 622, 46, 98)],
	["L094", Rect2(618, 622, 46, 98)],
	["L094", Rect2(234, 622, 46, 98)],
	["L094", Rect2(92, 622, 42, 98)],
	["L093", Rect2(812, 290, 44, 98)],
	["L093", Rect2(716, 290, 44, 98)],
	["L093", Rect2(572, 290, 44, 98)],
	["L093", Rect2(332, 290, 44, 98)],
]
# Door 19 D19-6 (04 Dec 2026): rule-8 keep-out (tops y < 90) --
# exact (level, rect) pairs: the A surround + top band, the B
# ceiling masses + the three ACCEL swept rects (y0 cap is a MODEL
# choice) + the D lift-5 swept rect (rest-to-destination union,
# rev. 3.5 D19-10), the D top band (full-width, self-mirroring),
# and the E left top mass. The ACCEL swept rects are the shaft
# columns [x, 0, w, 720] -- _vis_sweep_rect computes them, so
# these entries are consumed there. Plus mirror forms.
# Mirrors tools/check_levels.py D19_KEEPOUT_PLATFORM_RECTS.
const D19_KEEPOUT_PLATFORM_RECTS := [
	["L091", Rect2(0, 0, 182, 720)],
	["L091", Rect2(182, 0, 1098, 94)],
	["L092", Rect2(0, 0, 278, 334)],
	["L092", Rect2(328, 0, 94, 334)],
	["L092", Rect2(520, 0, 142, 334)],
	["L092", Rect2(808, 0, 472, 334)],
	["L092", Rect2(460, 0, 60, 720)],
	["L092", Rect2(664, 0, 140, 720)],
	# Door 19 rev. 3.5 D19-11: the G1 block's swept rect.
	["L092", Rect2(278, 0, 48, 720)],
	["L094", Rect2(0, 0, 1280, 94)],
	# Door 19 rev. 3.5 D19-10: lift 5's swept rect (rest top
	# y578 to top_y -480, block 480 tall: union y-480..y1058).
	["L094", Rect2(1000, -480, 46, 1538)],
	["L095", Rect2(0, 0, 374, 240)],
	# Door 19 rev. 3.7 D19-19: the L095 top mass right upper
	# block (tops y0 < 90 — the extension + the new block).
	["L095", Rect2(904, 0, 376, 240)],
	["L095", Rect2(856, 0, 48, 100)],
	# Mirror forms (the D top band is full-width, self-mirroring).
	["L091", Rect2(1098, 0, 182, 720)],
	["L091", Rect2(0, 0, 1098, 94)],
	["L092", Rect2(1002, 0, 278, 334)],
	["L092", Rect2(858, 0, 94, 334)],
	["L092", Rect2(618, 0, 142, 334)],
	["L092", Rect2(0, 0, 472, 334)],
	["L092", Rect2(760, 0, 60, 720)],
	["L092", Rect2(476, 0, 140, 720)],
	["L092", Rect2(954, 0, 48, 720)],
	["L094", Rect2(234, -480, 46, 1538)],
	["L095", Rect2(906, 0, 374, 240)],
	# Door 19 rev. 3.7 D19-19: mirror forms of the upper block.
	["L095", Rect2(0, 0, 376, 240)],
	["L095", Rect2(376, 0, 48, 100)],
]
# Door 19 D19-8 (04 Dec 2026): rule-7 grounding seeds -- every
# floating gameplay rect + the floating solids in the five stages
# (see the checker-side list for the per-stage rationale). Kinds
# (solid, lift, popup, rise_slide, pit_fill) -- the new-kind seeds
# are no-ops for the fixpoint itself (only solids enter the while
# loop) and are consumed by the D19 branch of
# validate_visual_rules below. Plus the mirror forms (the L091
# rise_slide [568, 334, 144, 100] and the L094 top band
# [0, 0, 1280, 94] are self-mirroring).
const D19_GROUNDING_SEED_RECTS := [
	["L094", Rect2(232, 578, 46, 142)],
	["L094", Rect2(616, 578, 46, 142)],
	["L094", Rect2(1000, 578, 46, 480)],
	["L094", Rect2(1146, 436, 42, 284)],
	["L092", Rect2(460, 482, 60, 194)],
	["L092", Rect2(664, 482, 140, 194)],
	# Door 19 rev. 3.5 D19-11: the G1 block (new lift).
	["L092", Rect2(278, 482, 48, 194)],
	["L095", Rect2(376, 580, 142, 140)],
	["L095", Rect2(714, 96, 138, 144)],  # rev. 3.9 D19-26: top y96 (was 100).
	# Door 19 fix round 1 (D19-FIX1): the E ledge (rev. 3.2;
	# rev. 3.8 D19-24: x855, w49).
	["L095", Rect2(855, 200, 49, 242)],
	["L093", Rect2(424, 290, 44, 98)],
	["L093", Rect2(520, 290, 44, 98)],
	["L093", Rect2(664, 290, 44, 98)],
	["L093", Rect2(904, 290, 44, 98)],
	["L091", Rect2(568, 334, 144, 100)],
	["L091", Rect2(806, 244, 146, 190)],  # rev. 3.9 D19-27: rest rect (was the filled block).
	["L091", Rect2(182, 0, 1098, 94)],
	# Door 19 rev. 3.9 D19-27: the L091 big-mass left half
	# (the slot split cut its right-middle support; the
	# ceiling-left + ceiling-right left half rest on it).
	["L091", Rect2(280, 336, 526, 98)],
	["L092", Rect2(0, 0, 278, 334)],
	["L092", Rect2(328, 0, 94, 334)],
	["L092", Rect2(520, 0, 142, 334)],
	["L092", Rect2(808, 0, 472, 334)],
	["L092", Rect2(0, 482, 278, 194)],
	["L092", Rect2(326, 482, 96, 194)],
	# Door 19 rev. 3.5 D19-13: the L092 floor fill (38w, below
	# the _resting_on 48 px rule, so it is seeded, not rested).
	["L092", Rect2(422, 482, 38, 194)],
	["L092", Rect2(518, 482, 144, 194)],
	["L092", Rect2(806, 482, 474, 194)],
	["L093", Rect2(0, 388, 230, 94)],
	["L093", Rect2(280, 388, 190, 94)],
	["L093", Rect2(520, 388, 190, 94)],
	["L093", Rect2(760, 388, 190, 94)],
	["L093", Rect2(1000, 388, 280, 94)],
	["L094", Rect2(0, 0, 1280, 94)],
	# Door 19 rev. 3.7 D19-20: the L094 side strips (resting
	# overlap 38/41 < 48, so they are seeded like the
	# D19-13 floor fill; rev. 3.8 D19-22).
	["L094", Rect2(0, 94, 38, 100)],
	["L094", Rect2(1239, 94, 41, 100)],
	["L095", Rect2(0, 0, 374, 240)],
	["L095", Rect2(520, 96, 194, 144)],  # rev. 3.9 D19-26: top y96 (was 100).
	# Door 19 fix round 1 (D19-FIX1): the notch cut -- top mass
	# right [852,100,428,140] -> [852,100,52,100] +
	# [904,100,376,140]; mid mass 3 [854,240,426,288] ->
	# [904,240,376,288] only (the visual filler [855,442,49,86]
	# is not solid and needs no seed).
	["L095", Rect2(852, 96, 52, 104)],  # rev. 3.9 D19-26: top y96 (was 100).
	["L095", Rect2(904, 0, 376, 240)],  # rev. 3.7 D19-19: upper-block extension.
	["L095", Rect2(856, 0, 48, 100)],  # rev. 3.7 D19-19: new upper block.
	["L095", Rect2(0, 240, 374, 288)],
	["L095", Rect2(520, 240, 192, 296)],  # rev. 3.6 D19-18: bottom y536 (was 288 / y528).
	["L095", Rect2(904, 240, 376, 288)],
	# Mirror forms.
	["L094", Rect2(1002, 578, 46, 142)],
	["L094", Rect2(618, 578, 46, 142)],
	["L094", Rect2(234, 578, 46, 480)],
	["L094", Rect2(92, 436, 42, 284)],
	["L092", Rect2(760, 482, 60, 194)],
	["L092", Rect2(476, 482, 140, 194)],
	["L092", Rect2(954, 482, 48, 194)],
	["L092", Rect2(820, 482, 38, 194)],
	["L095", Rect2(762, 580, 142, 140)],
	["L095", Rect2(428, 96, 138, 144)],  # rev. 3.9 D19-26 (mirror).
	["L093", Rect2(812, 290, 44, 98)],
	["L093", Rect2(716, 290, 44, 98)],
	["L093", Rect2(572, 290, 44, 98)],
	["L093", Rect2(332, 290, 44, 98)],
	["L091", Rect2(328, 244, 146, 190)],  # rev. 3.9 D19-27 (mirror).
	["L091", Rect2(0, 0, 1098, 94)],
	["L091", Rect2(474, 336, 526, 98)],  # rev. 3.9 D19-27 (mirror).
	["L092", Rect2(1002, 0, 278, 334)],
	["L092", Rect2(858, 0, 94, 334)],
	["L092", Rect2(618, 0, 142, 334)],
	["L092", Rect2(0, 0, 472, 334)],
	["L092", Rect2(1002, 482, 278, 194)],
	["L092", Rect2(858, 482, 96, 194)],
	["L092", Rect2(618, 482, 144, 194)],
	["L092", Rect2(0, 482, 474, 194)],
	["L093", Rect2(1050, 388, 230, 94)],
	["L093", Rect2(810, 388, 190, 94)],
	["L093", Rect2(570, 388, 190, 94)],
	["L093", Rect2(330, 388, 190, 94)],
	["L093", Rect2(0, 388, 280, 94)],
	["L095", Rect2(906, 0, 374, 240)],
	# Door 19 rev. 3.7 D19-20: mirror forms of the L094
	# side strips. (Rev. 3.8 D19-22: 38/41.)
	["L094", Rect2(1242, 94, 38, 100)],
	["L094", Rect2(0, 94, 41, 100)],
	["L095", Rect2(566, 96, 194, 144)],  # rev. 3.9 D19-26 (mirror).
	# Door 19 fix round 1 (D19-FIX1): mirror forms of the
	# notch-cut split rects + the ledge.
	["L095", Rect2(376, 200, 49, 242)],
	["L095", Rect2(376, 96, 52, 104)],  # rev. 3.9 D19-26 (mirror).
	["L095", Rect2(0, 0, 376, 240)],  # rev. 3.7 D19-19: mirror of the extension.
	["L095", Rect2(376, 0, 48, 100)],  # rev. 3.7 D19-19: mirror of the new block.
	["L095", Rect2(906, 240, 374, 288)],
	["L095", Rect2(568, 240, 192, 296)],  # rev. 3.6 D19-18: mirror of the extended mass.
	["L095", Rect2(0, 240, 376, 288)],
]
# Door 19 (04 Dec 2026): the L091 spike strips sit with no solid
# under them only in the sense the checker caps them -- the notch
# teeth sit on the big-mass top and the pit teeth sit on the pit
# floor, so the strip cap (w > 60) is waived for these exact
# (level, rect) pairs only in tools/check_levels.py
# D19_STRIP_CAP_EXEMPT. The cap is checker-only and has NO runtime
# mirror (the F-AUDIT-3 precedent).
# Door 19 (04 Dec 2026): the L095 door rect overlaps mid mass 3
# by 6 px only because the checker's 36x54 door is taller than
# the video door (panel 36 tall, top y540; mass bottom y528 --
# 12 px clearance in the video). Exact (level, rect) only, plus
# its mirror form. Mirrors tools/check_levels.py
# D19_DOOR_BLOCK_EXEMPT.
const D19_DOOR_BLOCK_EXEMPT := [
	# Door 19 fix round 1 (D19-FIX1): the notch cut moved mid
	# mass 3 from [854,240,426,288] to [904,240,376,288].
	["L095", Rect2(904, 240, 376, 288)],
	["L095", Rect2(0, 240, 376, 288)],
]
# Door 19 (04 Dec 2026): D19_TEETH_RECTS is EMPTY -- both L091
# teeth seat on solids (the notch teeth on the big-mass top, the
# pit teeth on the pit-bottom), so no unseated-teeth exemption
# exists. Kept as an empty const so the mirror is explicit:
# adding a teeth rect here without the checker-side entry is a
# drift. Mirrors tools/check_levels.py D19_TEETH_RECTS.
const D19_TEETH_RECTS := []
# Door 20 (05 Dec 2026): D20 constants. Mirrors
# tools/check_levels.py D20_* -- the two must never drift.
const D20_BOUNDS_EXEMPT_RECTS := [
	["L100", Rect2(40, 240, 44, 46)],
	["L100", Rect2(616, 242, 44, 44)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L100", Rect2(1196, 240, 44, 46)],
	["L100", Rect2(620, 242, 44, 44)],
]
# Door 20 (05 Dec 2026): the L099 bridge bar rests with its top
# 48 px above the frame (the bar is 288 tall, the visible rest
# is y0-240; it slides down into the shaft). Exact (level, rect)
# only. Mirrors tools/check_levels.py D20_ABOVE_FRAME_RECTS --
# the two must never drift.
const D20_ABOVE_FRAME_RECTS := [
	["L099", Rect2(758, -48, 48, 288)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L099", Rect2(474, -48, 48, 288)],
]
# Door 20 (05 Dec 2026): keep-out exemptions -- the L096 right
# wall + slab rest rect + slab swept rect [0,0,1280,576] (SS8),
# the L099 side walls + bridge rest rect + bridge swept rect
# [610,-48,196,578] (SS8). Exact (level, rect) only. Mirrors
# tools/check_levels.py D20_KEEPOUT_PLATFORM_RECTS -- the two
# must never drift.
const D20_KEEPOUT_PLATFORM_RECTS := [
	["L096", Rect2(1096, 0, 182, 720)],
	["L096", Rect2(0, 0, 179, 482)],
	["L096", Rect2(0, 0, 1280, 576)],
	["L099", Rect2(0, 0, 36, 576)],
	["L099", Rect2(1240, 0, 38, 576)],
	["L099", Rect2(758, -48, 48, 288)],
	["L099", Rect2(610, -48, 196, 578)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L096", Rect2(2, 0, 182, 720)],
	["L096", Rect2(1101, 0, 179, 482)],
	["L099", Rect2(1244, 0, 36, 576)],
	["L099", Rect2(2, 0, 38, 576)],
	["L099", Rect2(474, -48, 48, 288)],
	["L099", Rect2(474, -48, 196, 578)],
]
# Door 20 (05 Dec 2026): grounding seeds -- every D20 solid that
# does not reach the floor (the rooms end at y576, the control
# bar below) plus every lever rest rect (load-state grounding
# only). The L098 masses bottom at y720 and ground by the
# fixpoint (no seed). Kinds (solid, lever_slab, lever_rotor,
# lever_square, lever_bridge, lever_swing). Mirrors
# tools/check_levels.py D20_GROUNDING_SEED_RECTS -- the two must
# never drift.
const D20_GROUNDING_SEED_RECTS := [
	["L096", Rect2(0, 484, 1280, 92)],
	["L096", Rect2(1096, 0, 182, 720)],
	["L096", Rect2(0, 0, 179, 482)],
	["L097", Rect2(0, 480, 132, 96)],
	["L097", Rect2(1144, 480, 134, 48)],
	["L097", Rect2(132, 482, 336, 48)],
	["L097", Rect2(470, 482, 336, 48)],
	["L097", Rect2(804, 482, 336, 48)],
	["L098", Rect2(472, 242, 332, 332)],
	["L098", Rect2(1144, 384, 134, 24)],
	["L098", Rect2(127, 219, 303, 185)],  # fix round 1 (F-LA2): deployed AABB at -30 deg
	["L099", Rect2(36, 242, 576, 44)],
	["L099", Rect2(900, 242, 344, 44)],
	["L099", Rect2(664, 242, 236, 246)],
	["L099", Rect2(712, 488, 188, 88)],
	["L099", Rect2(0, 532, 900, 44)],
	["L099", Rect2(758, -48, 48, 288)],
	["L100", Rect2(40, 240, 44, 46)],
	# Rev. 3.2 / DATA-19 (spec-fix round, SF2): stack seed (0,541,276,24)
	# — the old (0,534,276,30) sat 4.8 px too high.
	["L100", Rect2(0, 541, 276, 24)],
	["L100", Rect2(616, 242, 44, 44)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L096", Rect2(2, 0, 182, 720)],
	["L096", Rect2(1101, 0, 179, 482)],
	["L097", Rect2(1148, 480, 132, 96)],
	["L097", Rect2(2, 480, 134, 48)],
	["L097", Rect2(812, 482, 336, 48)],
	["L097", Rect2(474, 482, 336, 48)],
	["L097", Rect2(140, 482, 336, 48)],
	["L098", Rect2(476, 242, 332, 332)],
	["L098", Rect2(2, 384, 134, 24)],
	["L098", Rect2(850, 219, 303, 185)],
	["L099", Rect2(668, 242, 576, 44)],
	["L099", Rect2(36, 242, 344, 44)],
	["L099", Rect2(380, 242, 236, 246)],
	["L099", Rect2(380, 488, 188, 88)],
	["L099", Rect2(380, 532, 900, 44)],
	["L099", Rect2(474, -48, 48, 288)],
	["L100", Rect2(1196, 240, 44, 46)],
	["L100", Rect2(1004, 541, 276, 24)],
	["L100", Rect2(620, 242, 44, 44)],
]
# Door 20 (05 Dec 2026): door-block exemptions -- the L096 slab
# rest rect + the two door posts overlap the LEFT door rect by
# design (the door stands under the slab's rest position; the
# slab is vertical at load and the posts are its frame), and
# the L099 centre-mass upper overlaps the door rect by design
# (the door is inset in its front face, D20-DATA-1). Exact
# (level, rect) only. Mirrors tools/check_levels.py
# D20_DOOR_BLOCK_EXEMPT -- the two must never drift.
const D20_DOOR_BLOCK_EXEMPT := [
	["L096", Rect2(0, 0, 179, 482)],
	["L099", Rect2(664, 242, 236, 246)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L096", Rect2(1101, 0, 179, 482)],
	["L099", Rect2(380, 242, 236, 246)],
]
# Door 21 (06 Dec 2026): D21-10 -- the 44-wide Soko rects
# (boxes, shaft landings, maze-gate plugs,
# L102 panels / shafts / L-shaft floor, L105 lift). Exact
# (level, rect) only.
# (Recheck fix round 3, R2-A4: the old top-notch entry
# [576,80,28,14] is REMOVED, not updated -- the new tab
# [576,96,28,18] is 18 px tall >= 16, so it needs no min-H
# exemption.)
# Mirrors tools/check_levels.py D21_BOUNDS_EXEMPT_RECTS --
# the two must never drift. (The L103 door-pillar entries
# were REMOVED, recheck fix round 1, R1-A1 / D21-DATA-23
# WITHDRAWN -- the pillars never existed.)
const D21_BOUNDS_EXEMPT_RECTS := [
	["L101", Rect2(424, 578, 44, 46)],
	["L102", Rect2(520, 144, 44, 192)],
	["L102", Rect2(712, 194, 44, 238)],
	["L102", Rect2(808, 190, 44, 434)],
	["L102", Rect2(808, 528, 44, 96)],
	["L102", Rect2(808, 624, 44, 48)],
	["L103", Rect2(40, 238, 44, 16)],
	["L103", Rect2(136, 382, 44, 16)],
	["L103", Rect2(232, 192, 44, 50)],
	["L103", Rect2(232, 334, 44, 16)],
	["L103", Rect2(232, 382, 44, 16)],
	["L103", Rect2(232, 480, 44, 16)],
	["L103", Rect2(232, 576, 44, 16)],
	["L103", Rect2(328, 192, 44, 96)],
	["L103", Rect2(616, 192, 44, 96)],
	["L103", Rect2(616, 238, 44, 16)],
	["L103", Rect2(616, 286, 44, 16)],
	["L103", Rect2(616, 626, 44, 46)],
	["L103", Rect2(904, 192, 44, 96)],
	["L103", Rect2(1000, 192, 44, 50)],
	["L103", Rect2(1096, 334, 44, 16)],
	["L103", Rect2(1096, 382, 44, 16)],
	["L103", Rect2(1096, 480, 44, 16)],
	["L103", Rect2(1096, 576, 44, 16)],
	["L105", Rect2(568, 434, 44, 46)],
	["L102", Rect2(376, 432, 380, 4)],
	# Min-H only (fix round 1 cycle 3, Skeptic F-L4 / D21-DATA-23):
	# the L102 y190-194 seam rects are 4 px tall, never landing
	# surfaces. Exact (level, rect) pairs only.
	["L102", Rect2(0, 190, 520, 4)],
	["L102", Rect2(564, 190, 244, 4)],
	["L102", Rect2(852, 190, 428, 4)],
	# Min-H only (recheck fix round 2, F-SK6 / D21-DATA-31): the
	# L102 pocket lip [618, 576, 138, 2] is 2 px tall (a dark lip
	# at the top of the pocket opening), never a landing surface.
	["L102", Rect2(618, 576, 138, 2)],
	# Min-H only (recheck fix round 3 cycle 2, F-SK10 /
	# D21-DATA-37): the L104 4x2 patch [1092, 530, 4, 2] is 2 px
	# tall, never a landing surface.
	["L104", Rect2(1092, 530, 4, 2)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L101", Rect2(812, 578, 44, 46)],
	["L102", Rect2(716, 144, 44, 192)],
	["L102", Rect2(524, 194, 44, 238)],
	["L102", Rect2(428, 190, 44, 434)],
	["L102", Rect2(428, 528, 44, 96)],
	["L102", Rect2(428, 624, 44, 48)],
	["L103", Rect2(1196, 238, 44, 16)],
	["L103", Rect2(1100, 382, 44, 16)],
	["L103", Rect2(1004, 192, 44, 50)],
	["L103", Rect2(1004, 334, 44, 16)],
	["L103", Rect2(1004, 382, 44, 16)],
	["L103", Rect2(1004, 480, 44, 16)],
	["L103", Rect2(1004, 576, 44, 16)],
	["L103", Rect2(908, 192, 44, 96)],
	["L103", Rect2(620, 192, 44, 96)],
	["L103", Rect2(620, 238, 44, 16)],
	["L103", Rect2(620, 286, 44, 16)],
	["L103", Rect2(620, 626, 44, 46)],
	["L103", Rect2(332, 192, 44, 96)],
	["L103", Rect2(236, 192, 44, 50)],
	["L103", Rect2(140, 334, 44, 16)],
	["L103", Rect2(140, 382, 44, 16)],
	["L103", Rect2(140, 480, 44, 16)],
	["L103", Rect2(140, 576, 44, 16)],
	["L105", Rect2(668, 434, 44, 46)],
	["L102", Rect2(524, 432, 380, 4)],
	# Mirror forms of the cycle-3 seam rects (x' = 1280 - x - w).
	["L102", Rect2(760, 190, 520, 4)],
	["L102", Rect2(472, 190, 244, 4)],
	["L102", Rect2(0, 190, 428, 4)],
	# Mirror form of the recheck fix round 2 pocket lip (F-SK6).
	["L102", Rect2(524, 576, 138, 2)],
	# Mirror form of the recheck fix round 3 cycle 2 patch
	# (F-SK10): x' = 1280 - 1092 - 4 = 184.
	["L104", Rect2(184, 530, 4, 2)],
]
# Door 21 D21-19 (06 Dec 2026): the eight soko_sweep rest
# rects extend below y720 (row A bottom 810, row B bottom
# 858). Exact (level, rect) only. Mirrors
# tools/check_levels.py D21_BELOW_FRAME_RECTS -- the two
# must never drift.
const D21_BELOW_FRAME_RECTS := [
	["L103", Rect2(38, 784, 192, 192)],
	["L103", Rect2(182, 736, 192, 192)],
	["L103", Rect2(326, 784, 192, 192)],
	["L103", Rect2(470, 736, 192, 192)],
	["L103", Rect2(614, 784, 192, 192)],
	["L103", Rect2(758, 736, 192, 192)],
	["L103", Rect2(902, 784, 192, 192)],
	["L103", Rect2(1046, 736, 192, 192)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L103", Rect2(1050, 784, 192, 192)],
	["L103", Rect2(906, 736, 192, 192)],
	["L103", Rect2(762, 784, 192, 192)],
	["L103", Rect2(618, 736, 192, 192)],
	["L103", Rect2(474, 784, 192, 192)],
	["L103", Rect2(330, 736, 192, 192)],
	["L103", Rect2(186, 784, 192, 192)],
	["L103", Rect2(42, 736, 192, 192)],
]
# Door 21 (06 Dec 2026): keep-out exemptions -- the L101
# walls + ceiling-saw rest, the L102 top band, the L103
# top band + pillar tops, the L104 top band + mass band,
# the L105 top wall. Exact (level, rect) only.
# (Recheck fix round 3, R2-A4: the old top-notch entry
# [576,80,28,14] is REMOVED, not updated -- the new tab
# [576,96,28,18] starts at y96 >= 90, so it needs no
# keep-out exemption.)
# Mirrors tools/check_levels.py D21_KEEPOUT_PLATFORM_RECTS
# -- the two must never drift.
const D21_KEEPOUT_PLATFORM_RECTS := [
	["L101", Rect2(0, 0, 278, 720)],  # recheck fix round 1, F-R1-3: wall 276->278
	["L101", Rect2(696, 0, 218, 60)],
	["L101", Rect2(1000, 0, 280, 720)],
	["L102", Rect2(0, 0, 1280, 96)],
	["L103", Rect2(0, 0, 176, 144)],
	["L103", Rect2(176, 0, 342, 144)],
	["L103", Rect2(520, 0, 44, 48)],  # recheck fix round 1, R1-A1: h96->48
	["L103", Rect2(712, 0, 44, 48)],  # recheck fix round 1, R1-A1: h96->48
	["L103", Rect2(760, 0, 520, 144)],
	["L104", Rect2(176, 0, 390, 42)],
	["L104", Rect2(176, 42, 1104, 102)],
	["L104", Rect2(714, 0, 566, 42)],
	# Recheck fix round 2 (F-SK4 / D21-DATA-30): the L104 ceiling
	# hole fill [566, 0, 148, 42]. Its mirror is itself
	# (1280-566-148 = 566), so no separate mirror entry is needed.
	["L104", Rect2(566, 0, 148, 42)],
	["L105", Rect2(0, 0, 1280, 96)],  # recheck fix round 1, R1-A5 + F-R1-3: ceiling 94->96
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L101", Rect2(1002, 0, 278, 720)],
	["L101", Rect2(366, 0, 218, 60)],
	["L101", Rect2(0, 0, 280, 720)],
	["L103", Rect2(1104, 0, 176, 144)],
	["L103", Rect2(762, 0, 342, 144)],
	["L103", Rect2(716, 0, 44, 48)],
	["L103", Rect2(524, 0, 44, 48)],
	["L103", Rect2(0, 0, 520, 144)],
	["L104", Rect2(714, 0, 390, 42)],
	["L104", Rect2(0, 42, 1104, 102)],
	["L104", Rect2(0, 0, 566, 42)],
]
# Door 21 D21-15 (06 Dec 2026): grounding seeds -- every
# D21 floating solid plus every new-kind rest rect, plus
# the implementation deviations (D21-DATA-1 mid-bar
# floor, D21-DATA-2 L-shaft climb, the L101 ceiling-saw
# rest, the five maze-gate plugs). Kinds (solid, soko_box,
# soko_disc, soko_lift, reveal_panel, climb_shaft).
# soko_sweep is grounding-exempt by kind (no seed).
# Mirrors tools/check_levels.py D21_GROUNDING_SEED_RECTS
# -- the two must never drift.
const D21_GROUNDING_SEED_RECTS := [
	["L101", Rect2(272, 142, 736, 48)],
	["L101", Rect2(424, 578, 44, 46)],
	["L101", Rect2(636, 528, 284, 48)],
	["L101", Rect2(696, 0, 218, 60)],
	["L101", Rect2(704, 382, 216, 48)],
	["L101", Rect2(732, 286, 188, 48)],
	["L101", Rect2(732, 334, 188, 48)],
	["L101", Rect2(816, 190, 104, 48)],
	["L101", Rect2(816, 238, 104, 48)],
	["L101", Rect2(816, 432, 104, 50)],
	["L101", Rect2(816, 480, 104, 48)],
	["L102", Rect2(88, 480, 764, 48)],
	["L102", Rect2(88, 528, 764, 48)],
	["L102", Rect2(100, 480, 48, 48)],
	["L102", Rect2(376, 432, 380, 48)],
	["L102", Rect2(376, 384, 380, 48)],  # fix round 1, Verifier F-2a: middle-corridor panel
	["L102", Rect2(492, 576, 48, 48)],
	["L102", Rect2(520, 96, 93, 48)],  # recheck fix round 1, F-R1-2: 96->93
	["L102", Rect2(520, 142, 236, 48)],
	["L102", Rect2(520, 144, 44, 192)],
	["L102", Rect2(520, 238, 236, 48)],
	["L102", Rect2(520, 288, 236, 48)],
	["L102", Rect2(520, 336, 236, 48)],
	["L102", Rect2(712, 194, 44, 238)],
	["L102", Rect2(756, 576, 52, 48)],  # recheck fix round 1, R1-A2: pocket cover panel
	["L102", Rect2(804, 480, 48, 48)],
	["L102", Rect2(808, 190, 44, 434)],
	["L102", Rect2(808, 528, 44, 96)],
	["L102", Rect2(808, 624, 44, 48)],
	["L103", Rect2(40, 190, 1196, 48)],
	["L103", Rect2(40, 238, 44, 16)],
	["L103", Rect2(40, 286, 236, 48)],
	["L103", Rect2(40, 528, 428, 48)],
	["L103", Rect2(136, 382, 44, 16)],
	["L103", Rect2(232, 192, 44, 50)],
	["L103", Rect2(232, 334, 44, 16)],
	["L103", Rect2(232, 382, 44, 16)],
	["L103", Rect2(232, 432, 812, 48)],
	["L103", Rect2(232, 480, 44, 16)],
	["L103", Rect2(232, 576, 44, 16)],
	["L103", Rect2(328, 192, 44, 96)],
	["L103", Rect2(328, 336, 620, 48)],
	["L103", Rect2(520, 528, 236, 48)],
	["L103", Rect2(568, 96, 142, 48)],  # recheck fix round 2, F-SK2: door block 566->568, h46->48
	["L103", Rect2(616, 192, 44, 96)],
	["L103", Rect2(616, 238, 44, 16)],
	["L103", Rect2(616, 286, 44, 16)],
	["L103", Rect2(616, 626, 44, 46)],
	["L103", Rect2(808, 528, 428, 48)],
	["L103", Rect2(904, 192, 44, 96)],
	["L103", Rect2(1000, 192, 44, 50)],
	["L103", Rect2(1000, 286, 236, 48)],
	["L103", Rect2(1096, 334, 44, 16)],
	["L103", Rect2(1096, 382, 44, 16)],
	["L103", Rect2(1096, 480, 44, 16)],
	["L103", Rect2(1096, 576, 44, 16)],
	["L104", Rect2(136, 532, 140, 44)],  # recheck fix round 3, R2-A2: top y528->532, bottom stays y576
	["L104", Rect2(280, 190, 574, 48)],
	["L104", Rect2(324, 286, 864, 48)],
	["L104", Rect2(328, 384, 622, 48)],
	["L105", Rect2(568, 434, 44, 46)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L101", Rect2(812, 578, 44, 46)],
	["L101", Rect2(360, 528, 284, 48)],
	["L101", Rect2(366, 0, 218, 60)],
	["L101", Rect2(360, 382, 216, 48)],
	["L101", Rect2(360, 286, 188, 48)],
	["L101", Rect2(360, 334, 188, 48)],
	["L101", Rect2(360, 190, 104, 48)],
	["L101", Rect2(360, 238, 104, 48)],
	["L101", Rect2(360, 432, 104, 50)],
	["L101", Rect2(360, 480, 104, 48)],
	["L102", Rect2(428, 480, 764, 48)],
	["L102", Rect2(428, 528, 764, 48)],
	["L102", Rect2(1132, 480, 48, 48)],
	["L102", Rect2(524, 432, 380, 4)],
	["L102", Rect2(740, 576, 48, 48)],
	["L102", Rect2(524, 384, 380, 48)],  # fix round 1, Verifier F-2a (mirrored)
	["L102", Rect2(664, 96, 93, 48)],  # recheck fix round 1, F-R1-2 (mirrored)
	["L102", Rect2(524, 142, 236, 48)],
	["L102", Rect2(716, 144, 44, 192)],
	["L102", Rect2(524, 238, 236, 48)],
	["L102", Rect2(524, 288, 236, 48)],
	["L102", Rect2(524, 336, 236, 48)],
	["L102", Rect2(524, 194, 44, 238)],
	["L102", Rect2(472, 576, 52, 48)],  # recheck fix round 1, R1-A2 (mirrored)
	["L102", Rect2(428, 480, 48, 48)],
	["L102", Rect2(428, 190, 44, 434)],
	["L102", Rect2(428, 528, 44, 96)],
	["L102", Rect2(428, 624, 44, 48)],
	["L103", Rect2(44, 190, 1196, 48)],
	["L103", Rect2(1196, 238, 44, 16)],
	["L103", Rect2(1004, 286, 236, 48)],
	["L103", Rect2(812, 528, 428, 48)],
	["L103", Rect2(1100, 382, 44, 16)],
	["L103", Rect2(1004, 192, 44, 50)],
	["L103", Rect2(1004, 334, 44, 16)],
	["L103", Rect2(1004, 382, 44, 16)],
	["L103", Rect2(236, 432, 812, 48)],
	["L103", Rect2(1004, 480, 44, 16)],
	["L103", Rect2(1004, 576, 44, 16)],
	["L103", Rect2(908, 192, 44, 96)],
	["L103", Rect2(332, 336, 620, 48)],
	["L103", Rect2(524, 528, 236, 48)],
	["L103", Rect2(570, 96, 142, 48)],  # recheck fix round 2, F-SK2 (mirrored)
	["L103", Rect2(620, 192, 44, 96)],
	["L103", Rect2(620, 238, 44, 16)],
	["L103", Rect2(620, 286, 44, 16)],
	["L103", Rect2(620, 626, 44, 46)],
	["L103", Rect2(44, 528, 428, 48)],
	["L103", Rect2(332, 192, 44, 96)],
	["L103", Rect2(236, 192, 44, 50)],
	["L103", Rect2(44, 286, 236, 48)],
	["L103", Rect2(140, 334, 44, 16)],
	["L103", Rect2(140, 382, 44, 16)],
	["L103", Rect2(140, 480, 44, 16)],
	["L103", Rect2(140, 576, 44, 16)],
	["L104", Rect2(1004, 532, 140, 44)],  # recheck fix round 3, R2-A2 (mirror)
	["L104", Rect2(426, 190, 574, 48)],
	["L104", Rect2(92, 286, 864, 48)],
	["L104", Rect2(330, 384, 622, 48)],
	["L105", Rect2(668, 434, 44, 46)],
]
# Door 21 (06 Dec 2026, fix round 1): the L104 door rect
# overlaps the top bar by 6 px only because the checker's
# 36x54 door is taller than the video door. Exact
# (level, rect) only. Mirrors tools/check_levels.py
# D21_DOOR_BLOCK_EXEMPT -- the two must never drift.
const D21_DOOR_BLOCK_EXEMPT := [
	["L104", Rect2(280, 190, 574, 48)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L104", Rect2(426, 190, 574, 48)],
]
# Door 21 (06 Dec 2026, fix round 1): the L103 spawn
# point is strictly inside the H6 floor rect because the
# soko_box it stands on is embedded in the floor. Exact
# (level, rect) only. Mirrors tools/check_levels.py
# D21_SPAWN_INSIDE_EXEMPT -- the two must never drift.
const D21_SPAWN_INSIDE_EXEMPT := [
	["L103", Rect2(40, 624, 1196, 96)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L103", Rect2(44, 624, 1196, 96)],
]
# Door 21 D21-17 (06 Dec 2026): the L104 upper teeth
# [1048, 242, 140, 12] dir-down hang with no solid bottom
# within 4 px of their top. Exact (level, rect) only.
# Mirrors tools/check_levels.py D21_TEETH_SEAT_EXEMPT --
# the two must never drift.
const D21_TEETH_SEAT_EXEMPT := [
	["L104", Rect2(1048, 242, 140, 12)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L104", Rect2(92, 242, 140, 12)],
]
# Door 24 D24 (10 Dec 2026): the L116 hanging spikes (shafts are
# visual blue, no solid above) and the L118 teeth (staircase mass
# is visual gold, no solid under) are unseated by design. Exact
# (level, rect) pairs only. Mirrors tools/check_levels.py
# D24_TEETH_SEAT_EXEMPT -- the two must never drift.
const D24_TEETH_SEAT_EXEMPT := [
	["L116", Rect2(280, 230, 42, 24)],
	["L116", Rect2(520, 230, 42, 24)],
	["L116", Rect2(760, 230, 42, 24)],
	["L116", Rect2(1000, 230, 42, 24)],
	["L118", Rect2(0, 344, 224, 12)],
	["L118", Rect2(240, 296, 128, 12)],
	["L118", Rect2(384, 244, 128, 12)],
	["L118", Rect2(528, 196, 128, 12)],
	["L118", Rect2(672, 148, 128, 12)],
	["L118", Rect2(816, 100, 128, 12)],
	["L118", Rect2(960, 52, 128, 12)],
	["L118", Rect2(1104, 4, 160, 12)],
	# Mirror forms (nightmare).
	["L116", Rect2(958, 230, 42, 24)],
	["L116", Rect2(718, 230, 42, 24)],
	["L116", Rect2(478, 230, 42, 24)],
	["L116", Rect2(238, 230, 42, 24)],
	["L118", Rect2(1056, 344, 224, 12)],
	["L118", Rect2(912, 296, 128, 12)],
	["L118", Rect2(768, 244, 128, 12)],
	["L118", Rect2(624, 196, 128, 12)],
	["L118", Rect2(480, 148, 128, 12)],
	["L118", Rect2(336, 100, 128, 12)],
	["L118", Rect2(192, 52, 128, 12)],
	["L118", Rect2(16, 4, 160, 12)],
]
# Door 24 D24 (10 Dec 2026): the L116 / L117 / L120 spawns sit
# 2-4 px inside their floor tops by spec (Godot floor snap
# handles it). Exact (level, rect) pairs only. Mirrors
# tools/check_levels.py D24_SPAWN_INSIDE_EXEMPT -- the two must
# never drift.
const D24_SPAWN_INSIDE_EXEMPT := [
	["L116", Rect2(0, 478, 1280, 42)],
	["L117", Rect2(0, 622, 1280, 98)],
	["L120", Rect2(0, 574, 182, 44)],
	# Mirror forms (nightmare). L116 / L117 floors are full
	# width (mirror to themselves); the L120 segment mirrors
	# to [1098, 574, 182, 44].
	["L116", Rect2(0, 478, 1280, 42)],
	["L117", Rect2(0, 622, 1280, 98)],
	["L120", Rect2(1098, 574, 182, 44)],
]
# Door 21 D21-14 (06 Dec 2026): ledge doors -- the L101/L102
# doors stand on the top-corridor / top-bar walk lines (base
# y142) and the L103 door stands on the door block (base y94).
# Exact (level, door) pairs only. Mirrors
# tools/check_levels.py D21_LEDGE_DOORS -- the two must never
# drift.
const D21_LEDGE_DOORS := [
	["L101", Vector2(350, 142)],
	["L102", Vector2(686, 142)],
	["L103", Vector2(638, 94)],
	# Mirror forms (nightmare).
	["L101", Vector2(930, 142)],
	["L102", Vector2(594, 142)],
	["L103", Vector2(642, 94)],
]

# Door 22 (09 Dec 2026): the four L107 bomb products
# are 32 px wide by design (the bomb pot width); they
# are the win-route steps (E13). Exact (level, rect)
# only. Mirrors tools/check_levels.py
# D22_BOUNDS_EXEMPT_RECTS -- the two must never drift.
const D22_BOUNDS_EXEMPT_RECTS := [
	["L107", Rect2(240.0, 240.0, 32.0, 52.0)],
	["L107", Rect2(432.0, 338.0, 32.0, 50.0)],
	["L107", Rect2(720.0, 434.0, 32.0, 46.0)],
	["L107", Rect2(1008.0, 440.0, 32.0, 44.0)],
	# Recheck fix round 1 (09 Dec 2026, DESIGN-SPEC rev. 4.4,
	# DATA-54): the six L107 join fillers are seam-join geometry,
	# never standalone landing surfaces -- their tops are flush with
	# a neighbouring step top (the 46 px shaft filler continues the
	# ledge top at y484). Exact (level, rect) only.
	["L107", Rect2(222.0, 292.0, 10.0, 428.0)],
	["L107", Rect2(418.0, 388.0, 6.0, 332.0)],
	["L107", Rect2(658.0, 480.0, 2.0, 240.0)],
	["L107", Rect2(806.0, 480.0, 2.0, 240.0)],
	["L107", Rect2(994.0, 484.0, 46.0, 236.0)],
	["L107", Rect2(1190.0, 484.0, 2.0, 236.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L107", Rect2(1008.0, 240.0, 32.0, 52.0)],
	["L107", Rect2(816.0, 338.0, 32.0, 50.0)],
	["L107", Rect2(528.0, 434.0, 32.0, 46.0)],
	["L107", Rect2(240.0, 440.0, 32.0, 44.0)],
	["L107", Rect2(1048.0, 292.0, 10.0, 428.0)],
	["L107", Rect2(856.0, 388.0, 6.0, 332.0)],
	["L107", Rect2(620.0, 480.0, 2.0, 240.0)],
	["L107", Rect2(472.0, 480.0, 2.0, 240.0)],
	["L107", Rect2(240.0, 484.0, 46.0, 236.0)],
	["L107", Rect2(88.0, 484.0, 2.0, 236.0)],
]
# Door 22 E15 (09 Dec 2026): the L110 ceiling bar +
# side walls sit at y0-y48 by design. Exact (level,
# rect) only. Mirrors tools/check_levels.py
# D22_KEEPOUT_PLATFORM_RECTS -- the two must never
# drift.
const D22_KEEPOUT_PLATFORM_RECTS := [
	["L110", Rect2(0.0, 0.0, 178.0, 720.0)],
	["L110", Rect2(0.0, 48.0, 1280.0, 46.0)],
	["L110", Rect2(1096.0, 0.0, 182.0, 720.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L110", Rect2(1102.0, 0.0, 178.0, 720.0)],
	["L110", Rect2(2.0, 0.0, 182.0, 720.0)],
]
# Door 22 (09 Dec 2026): grounding seeds -- the L106
# floor, L109 mass, L108 strip, L106 bar, the four
# L107 products, and the L110 bars (ceiling + B1-B4
# crumble bars + Bar 5 solid). Kinds (solid,
# bomb_product, bomb_bar, crumble_bar). Mirrors
# tools/check_levels.py D22_GROUNDING_SEED_RECTS --
# the two must never drift.
const D22_GROUNDING_SEED_RECTS := [
	["L106", Rect2(0.0, 484.0, 1280.0, 236.0)],
	["L106", Rect2(304.0, 352.0, 92.0, 18.0)],
	["L107", Rect2(240.0, 240.0, 32.0, 52.0)],
	["L107", Rect2(432.0, 338.0, 32.0, 50.0)],
	["L107", Rect2(720.0, 434.0, 32.0, 46.0)],
	["L107", Rect2(1008.0, 440.0, 32.0, 44.0)],
	["L108", Rect2(0.0, 436.0, 1280.0, 42.0)],
	["L109", Rect2(40.0, 532.0, 1196.0, 188.0)],
	["L110", Rect2(0.0, 48.0, 1280.0, 46.0)],
	["L110", Rect2(0.0, 532.0, 1280.0, 44.0)],
	["L110", Rect2(178.0, 244.0, 866.0, 44.0)],
	["L110", Rect2(178.0, 436.0, 866.0, 44.0)],
	["L110", Rect2(230.0, 146.0, 866.0, 44.0)],
	["L110", Rect2(230.0, 340.0, 866.0, 44.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L106", Rect2(884.0, 352.0, 92.0, 18.0)],
	["L107", Rect2(1008.0, 240.0, 32.0, 52.0)],
	["L107", Rect2(816.0, 338.0, 32.0, 50.0)],
	["L107", Rect2(528.0, 434.0, 32.0, 46.0)],
	["L107", Rect2(240.0, 440.0, 32.0, 44.0)],
	["L109", Rect2(44.0, 532.0, 1196.0, 188.0)],
	["L110", Rect2(236.0, 244.0, 866.0, 44.0)],
	["L110", Rect2(236.0, 436.0, 866.0, 44.0)],
	["L110", Rect2(184.0, 146.0, 866.0, 44.0)],
	["L110", Rect2(184.0, 340.0, 866.0, 44.0)],
]
# Door 22 E21 (09 Dec 2026, implementation lane): the
# slid L110 door rect overlaps the left wall because
# the door slides INTO the wall face (its slid frame
# posts are at x136-138 / 178; the frame rects are
# the trigger-zone bounds, spec section 2.5). Exact
# (level, rect) only. Mirrors tools/check_levels.py
# D22_DOOR_BLOCK_EXEMPT -- the two must never drift.
const D22_DOOR_BLOCK_EXEMPT := [
	["L110", Rect2(0.0, 0.0, 178.0, 720.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L110", Rect2(1102.0, 0.0, 178.0, 720.0)],
]
# Door 22 (09 Dec 2026): bomb hazard types + D22 level ids.
# Mirrors tools/check_levels.py BOMB_HAZARD_TYPES /
# D22_LEVEL_IDS -- the two must never drift.
const BOMB_HAZARD_TYPES := ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]
const D22_LEVEL_IDS := ["L106", "L107", "L108", "L109", "L110"]

# Door 23 D23-6 (10 Dec 2026): the D23 sub-48-wide /
# sub-16-tall rects are structural bumps, trigger bars
# or dash-row bounding boxes, never landing surfaces.
# Exact (level, rect) only. Mirrors
# tools/check_levels.py D23_BOUNDS_EXEMPT_RECTS --
# the two must never drift.
const D23_BOUNDS_EXEMPT_RECTS := [
	["L111", Rect2(528.0, 464.0, 26.0, 18.0)],
	["L112", Rect2(1240.0, 336.0, 38.0, 46.0)],
	["L112", Rect2(1240.0, 384.0, 38.0, 38.0)],
	["L114", Rect2(140.0, 98.0, 420.0, 4.0)],
	["L114", Rect2(236.0, 194.0, 902.0, 4.0)],
	["L114", Rect2(284.0, 242.0, 804.0, 4.0)],
	["L114", Rect2(340.0, 512.0, 18.0, 18.0)],
	["L114", Rect2(476.0, 290.0, 516.0, 4.0)],
	["L114", Rect2(524.0, 338.0, 180.0, 4.0)],
	["L114", Rect2(572.0, 146.0, 468.0, 4.0)],
	["L114", Rect2(903.0, 401.0, 50.0, 4.0)],
	["L114", Rect2(952.0, 482.0, 46.0, 44.0)],
	["L114", Rect2(1047.0, 496.0, 50.0, 4.0)],
	["L114", Rect2(1052.0, 514.0, 38.0, 16.0)],
	["L114", Rect2(1160.0, 378.0, 10.0, 8.0)],
	["L115", Rect2(78.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(90.0, 328.0, 40.0, 4.0)],
	["L115", Rect2(234.0, 474.0, 40.0, 4.0)],
	["L115", Rect2(248.0, 574.0, 14.0, 4.0)],
	["L115", Rect2(320.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(617.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(330.0, 328.0, 40.0, 4.0)],
	["L115", Rect2(474.0, 424.0, 40.0, 4.0)],
	["L115", Rect2(520.0, 232.0, 40.0, 4.0)],
	["L115", Rect2(604.0, 0.0, 12.0, 144.0)],
	["L115", Rect2(664.0, 0.0, 12.0, 144.0)],
	["L115", Rect2(714.0, 232.0, 40.0, 4.0)],
	["L115", Rect2(762.0, 424.0, 40.0, 4.0)],
	["L115", Rect2(900.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(906.0, 328.0, 40.0, 4.0)],
	["L115", Rect2(1002.0, 474.0, 40.0, 4.0)],
	["L115", Rect2(1008.0, 576.0, 26.0, 2.0)],
	["L115", Rect2(1134.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(1146.0, 328.0, 40.0, 4.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L111", Rect2(726.0, 464.0, 26.0, 18.0)],
	["L112", Rect2(2.0, 336.0, 38.0, 46.0)],
	["L112", Rect2(2.0, 384.0, 38.0, 38.0)],
	["L114", Rect2(720.0, 98.0, 420.0, 4.0)],
	["L114", Rect2(142.0, 194.0, 902.0, 4.0)],
	["L114", Rect2(192.0, 242.0, 804.0, 4.0)],
	["L114", Rect2(922.0, 512.0, 18.0, 18.0)],
	["L114", Rect2(288.0, 290.0, 516.0, 4.0)],
	["L114", Rect2(576.0, 338.0, 180.0, 4.0)],
	["L114", Rect2(240.0, 146.0, 468.0, 4.0)],
	["L114", Rect2(327.0, 401.0, 50.0, 4.0)],
	["L114", Rect2(282.0, 482.0, 46.0, 44.0)],
	["L114", Rect2(183.0, 496.0, 50.0, 4.0)],
	["L114", Rect2(190.0, 514.0, 38.0, 16.0)],
	["L114", Rect2(110.0, 378.0, 10.0, 8.0)],
	["L115", Rect2(1162.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(1150.0, 328.0, 40.0, 4.0)],
	["L115", Rect2(1006.0, 474.0, 40.0, 4.0)],
	["L115", Rect2(1018.0, 574.0, 14.0, 4.0)],
	["L115", Rect2(920.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(623.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(910.0, 328.0, 40.0, 4.0)],
	["L115", Rect2(766.0, 424.0, 40.0, 4.0)],
	["L115", Rect2(720.0, 232.0, 40.0, 4.0)],
	["L115", Rect2(526.0, 232.0, 40.0, 4.0)],
	["L115", Rect2(478.0, 424.0, 40.0, 4.0)],
	["L115", Rect2(340.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(334.0, 328.0, 40.0, 4.0)],
	["L115", Rect2(238.0, 474.0, 40.0, 4.0)],
	["L115", Rect2(246.0, 576.0, 26.0, 2.0)],
	["L115", Rect2(106.0, 570.0, 40.0, 4.0)],
	["L115", Rect2(94.0, 328.0, 40.0, 4.0)],
]
# Door 23 (10 Dec 2026): the L114 side walls and the
# L115 tower pillars reach y0 by design. Exact (level,
# rect) only. Mirrors tools/check_levels.py
# D23_KEEPOUT_PLATFORM_RECTS -- the two must never
# drift.
const D23_KEEPOUT_PLATFORM_RECTS := [
	["L114", Rect2(0.0, 0.0, 82.0, 530.0)],
	["L114", Rect2(1192.0, 0.0, 86.0, 530.0)],
	["L115", Rect2(604.0, 0.0, 12.0, 144.0)],
	["L115", Rect2(664.0, 0.0, 12.0, 144.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L114", Rect2(1198.0, 0.0, 82.0, 530.0)],
	["L114", Rect2(2.0, 0.0, 86.0, 530.0)],
]
# Door 23 (10 Dec 2026): grounding seeds -- the
# floating solids (L111 upper bars + floor, L112 bar +
# right stubs, L113 all ten bars, L114 bands + ledge,
# L115 floor + base block + left ledge) plus the small
# rects whose support overlap is < 48 (L111 nub, L114
# notch/protrusion/nub/T-nub, L115 nubs + pillars).
# Door 23 fix round (10 Dec 2026, DESIGN-SPEC rev. 4):
# D23-15 -- the L112 lower-mid rects [1000,384,90,38] +
# [1240,384,38,38] are kind `visual` now (normal + mirror
# forms removed; `visual` is grounding-exempt by kind,
# the D23-13 precedent). D23-16 -- the L115 pillar entries
# stay: each seeds the SOLID pillar in one mode (normal
# 604 / nightmare 664).
# Mirrors tools/check_levels.py
# D23_GROUNDING_SEED_RECTS -- the two must never drift.
const D23_GROUNDING_SEED_RECTS := [
	["L111", Rect2(0.0, 340.0, 946.0, 42.0)],
	["L111", Rect2(0.0, 484.0, 1278.0, 42.0)],
	["L111", Rect2(528.0, 464.0, 26.0, 18.0)],
	["L111", Rect2(1000.0, 340.0, 278.0, 42.0)],
	["L112", Rect2(712.0, 292.0, 566.0, 42.0)],
	["L112", Rect2(1240.0, 336.0, 38.0, 46.0)],
	["L113", Rect2(0.0, 100.0, 276.0, 42.0)],
	["L113", Rect2(0.0, 196.0, 948.0, 42.0)],
	["L113", Rect2(0.0, 292.0, 278.0, 42.0)],
	["L113", Rect2(0.0, 388.0, 948.0, 42.0)],
	["L113", Rect2(0.0, 484.0, 1278.0, 42.0)],
	["L113", Rect2(326.0, 100.0, 952.0, 42.0)],
	["L113", Rect2(326.0, 292.0, 626.0, 42.0)],
	["L113", Rect2(994.0, 292.0, 284.0, 42.0)],
	["L113", Rect2(998.0, 196.0, 280.0, 42.0)],
	["L113", Rect2(998.0, 388.0, 280.0, 42.0)],
	["L114", Rect2(0.0, 146.0, 226.0, 44.0)],
	["L114", Rect2(0.0, 436.0, 994.0, 42.0)],
	["L114", Rect2(0.0, 532.0, 1278.0, 42.0)],
	["L114", Rect2(340.0, 512.0, 18.0, 18.0)],
	["L114", Rect2(1052.0, 514.0, 38.0, 16.0)],
	["L114", Rect2(1144.0, 388.0, 134.0, 46.0)],
	["L114", Rect2(1160.0, 378.0, 10.0, 8.0)],
	["L115", Rect2(0.0, 196.0, 82.0, 36.0)],
	["L115", Rect2(40.0, 580.0, 1194.0, 42.0)],
	["L115", Rect2(248.0, 574.0, 14.0, 4.0)],
	["L115", Rect2(604.0, 0.0, 12.0, 144.0)],
	["L115", Rect2(604.0, 146.0, 72.0, 46.0)],
	["L115", Rect2(664.0, 0.0, 12.0, 144.0)],
	["L115", Rect2(1008.0, 576.0, 26.0, 2.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L111", Rect2(334.0, 340.0, 946.0, 42.0)],
	["L111", Rect2(2.0, 484.0, 1278.0, 42.0)],
	["L111", Rect2(726.0, 464.0, 26.0, 18.0)],
	["L111", Rect2(2.0, 340.0, 278.0, 42.0)],
	["L112", Rect2(2.0, 292.0, 566.0, 42.0)],
	["L112", Rect2(2.0, 336.0, 38.0, 46.0)],
	["L113", Rect2(1004.0, 100.0, 276.0, 42.0)],
	["L113", Rect2(332.0, 196.0, 948.0, 42.0)],
	["L113", Rect2(1002.0, 292.0, 278.0, 42.0)],
	["L113", Rect2(332.0, 388.0, 948.0, 42.0)],
	["L113", Rect2(2.0, 484.0, 1278.0, 42.0)],
	["L113", Rect2(2.0, 100.0, 952.0, 42.0)],
	["L113", Rect2(328.0, 292.0, 626.0, 42.0)],
	["L113", Rect2(2.0, 292.0, 284.0, 42.0)],
	["L113", Rect2(2.0, 196.0, 280.0, 42.0)],
	["L113", Rect2(2.0, 388.0, 280.0, 42.0)],
	["L114", Rect2(1054.0, 146.0, 226.0, 44.0)],
	["L114", Rect2(286.0, 436.0, 994.0, 42.0)],
	["L114", Rect2(2.0, 532.0, 1278.0, 42.0)],
	["L114", Rect2(922.0, 512.0, 18.0, 18.0)],
	["L114", Rect2(190.0, 514.0, 38.0, 16.0)],
	["L114", Rect2(2.0, 388.0, 134.0, 46.0)],
	["L114", Rect2(110.0, 378.0, 10.0, 8.0)],
	["L115", Rect2(1198.0, 196.0, 82.0, 36.0)],
	["L115", Rect2(46.0, 580.0, 1194.0, 42.0)],
	["L115", Rect2(1018.0, 574.0, 14.0, 4.0)],
	["L115", Rect2(246.0, 576.0, 26.0, 2.0)],
]
# Door 23 (10 Dec 2026): the L114 dash row y98 passes
# above the door white window through the door rect's
# top headroom band. Exact (level, rect) only. Mirrors
# tools/check_levels.py D23_DOOR_BLOCK_EXEMPT -- the
# two must never drift.
const D23_DOOR_BLOCK_EXEMPT := [
	["L114", Rect2(140.0, 98.0, 420.0, 4.0)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L114", Rect2(720.0, 98.0, 420.0, 4.0)],
]
# Door 23 (10 Dec 2026): bullet hazard types + D23 level ids
# + L115 density exemption. Mirrors tools/check_levels.py
# BULLET_HAZARD_TYPES / D23_LEVEL_IDS /
# D23_DENSITY_EXEMPT_BOTH -- the two must never drift.
const BULLET_HAZARD_TYPES := ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]
const D23_LEVEL_IDS := ["L111", "L112", "L113", "L114", "L115"]
const D23_DENSITY_EXEMPT_BOTH := ["L115"]
# Door 23 D23-1 / D23-2 (10 Dec 2026): the L114 + L115 doors
# stand on high ledges / the tower base (base y146 < 174,
# above the 144 hard minimum). Exact doors only. Mirrors
# tools/check_levels.py D23_LEDGE_DOORS -- the two must
# never drift.
const D23_LEDGE_DOORS := [
	["L114", Vector2(159, 146)],
	["L115", Vector2(638, 146)],
	# Mirror forms (nightmare): L114 x159 -> 1121, L115 x638 -> 642.
	["L114", Vector2(1121, 146)],
	["L115", Vector2(642, 146)],
]
# Door 24 D24 (10 Dec 2026, DESIGN-SPEC rev. 3 section 10) --
# mirrors tools/check_levels.py D24_* -- the two must never drift.
const D24_LEVEL_IDS := ["L116", "L117", "L118", "L119", "L120"]
# Rule 2 (landing minimum 48w / 16h): the D24 rects that are
# structural / decorative / dash-row bounding boxes, never landing
# surfaces. Exact (level, rect) pairs only. L116 shafts (42w);
# L117 notches (26w, one 12h); L118 step-1 left (36w) + notches
# (16w, 12h); L119 dash-row boxes (h4) + blue bar (44w); L120
# fence columns (40w).
const D24_BOUNDS_EXEMPT_RECTS := [
	["L116", Rect2(280, 0, 42, 230)],
	["L116", Rect2(520, 0, 42, 230)],
	["L116", Rect2(760, 0, 42, 230)],
	["L116", Rect2(1000, 0, 42, 230)],
	["L117", Rect2(816, 146, 26, 18)],
	["L117", Rect2(432, 242, 26, 18)],
	["L117", Rect2(1056, 338, 26, 18)],
	["L117", Rect2(240, 436, 26, 12)],
	["L118", Rect2(0, 352, 36, 174)],
	["L118", Rect2(232, 514, 16, 12)],
	["L118", Rect2(376, 514, 16, 12)],
	["L118", Rect2(520, 514, 16, 12)],
	["L118", Rect2(664, 514, 16, 12)],
	["L118", Rect2(808, 514, 16, 12)],
	["L118", Rect2(952, 514, 16, 12)],
	["L118", Rect2(1096, 514, 16, 12)],
	["L119", Rect2(332, 144, 612, 4)],
	["L119", Rect2(332, 192, 612, 4)],
	["L119", Rect2(380, 240, 372, 4)],
	["L119", Rect2(332, 288, 612, 4)],
	["L119", Rect2(380, 336, 564, 4)],
	["L119", Rect2(428, 384, 468, 4)],
	["L119", Rect2(332, 432, 564, 4)],
	["L119", Rect2(332, 528, 612, 4)],
	["L119", Rect2(616, 580, 44, 138)],
	["L120", Rect2(184, 580, 40, 138)],
	["L120", Rect2(328, 580, 40, 138)],
	["L120", Rect2(472, 580, 40, 138)],
	["L120", Rect2(760, 580, 40, 138)],
	["L120", Rect2(904, 580, 40, 138)],
	["L120", Rect2(1048, 580, 40, 138)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the checker
	# never sees a mirrored dict, so its list stays
	# normal-only; D19 precedent).
	["L116", Rect2(958, 0, 42, 230)],
	["L116", Rect2(718, 0, 42, 230)],
	["L116", Rect2(478, 0, 42, 230)],
	["L116", Rect2(238, 0, 42, 230)],
	["L117", Rect2(438, 146, 26, 18)],
	["L117", Rect2(822, 242, 26, 18)],
	["L117", Rect2(198, 338, 26, 18)],
	["L117", Rect2(1014, 436, 26, 12)],
	["L118", Rect2(1244, 352, 36, 174)],
	["L118", Rect2(1032, 514, 16, 12)],
	["L118", Rect2(888, 514, 16, 12)],
	["L118", Rect2(744, 514, 16, 12)],
	["L118", Rect2(600, 514, 16, 12)],
	["L118", Rect2(456, 514, 16, 12)],
	["L118", Rect2(312, 514, 16, 12)],
	["L118", Rect2(168, 514, 16, 12)],
	["L119", Rect2(336, 144, 612, 4)],
	["L119", Rect2(336, 192, 612, 4)],
	["L119", Rect2(528, 240, 372, 4)],
	["L119", Rect2(336, 288, 612, 4)],
	["L119", Rect2(336, 336, 564, 4)],
	["L119", Rect2(384, 384, 468, 4)],
	["L119", Rect2(384, 432, 564, 4)],
	["L119", Rect2(336, 528, 612, 4)],
	["L119", Rect2(620, 580, 44, 138)],
	["L120", Rect2(1056, 580, 40, 138)],
	["L120", Rect2(912, 580, 40, 138)],
	["L120", Rect2(768, 580, 40, 138)],
	["L120", Rect2(480, 580, 40, 138)],
	["L120", Rect2(336, 580, 40, 138)],
	["L120", Rect2(192, 580, 40, 138)],
]
# Rule 8 keep-out (HUD band y < 90): the D24 rects that reach y0 /
# y48 / y64 by design (masses, shafts, tower top, top steps).
# Exact rects only.
const D24_KEEPOUT_PLATFORM_RECTS := [
	["L116", Rect2(0, 0, 1280, 478)],
	["L116", Rect2(280, 0, 42, 230)],
	["L116", Rect2(520, 0, 42, 230)],
	["L116", Rect2(760, 0, 42, 230)],
	["L116", Rect2(1000, 0, 42, 230)],
	["L117", Rect2(568, 48, 140, 98)],
	["L117", Rect2(568, 48, 140, 16)],
	["L118", Rect2(1088, 16, 176, 510)],
	["L118", Rect2(944, 64, 144, 462)],
	["L120", Rect2(0, 0, 1280, 574)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the checker
	# never sees a mirrored dict, so its list stays
	# normal-only; D19 precedent).
	["L116", Rect2(958, 0, 42, 230)],
	["L116", Rect2(718, 0, 42, 230)],
	["L116", Rect2(478, 0, 42, 230)],
	["L116", Rect2(238, 0, 42, 230)],
	["L117", Rect2(572, 48, 140, 98)],
	["L117", Rect2(572, 48, 140, 16)],
	["L118", Rect2(16, 16, 176, 510)],
	["L118", Rect2(192, 64, 144, 462)],
]
# Rule 7 grounding seeds (exact (level, rect) pairs): the floating
# D24 solids. L116 floor; L117 floor + five step tops (they rest
# on the visual pyramid, not on a solid); L118 floor; L120 four
# floor segments. L119 has no solids (dash rows are
# grounding-exempt by kind).
const D24_GROUNDING_SEED_RECTS := [
	["L116", Rect2(0, 478, 1280, 42)],
	["L117", Rect2(0, 622, 1280, 98)],
	["L117", Rect2(568, 48, 140, 16)],
	["L117", Rect2(708, 146, 240, 16)],
	["L117", Rect2(328, 242, 240, 16)],
	["L117", Rect2(708, 338, 480, 16)],
	["L117", Rect2(184, 436, 144, 16)],
	["L118", Rect2(0, 526, 1280, 194)],
	["L120", Rect2(0, 574, 182, 44)],
	["L120", Rect2(202, 574, 432, 44)],
	["L120", Rect2(654, 574, 370, 44)],
	["L120", Rect2(1044, 574, 236, 44)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the checker
	# never sees a mirrored dict, so its list stays
	# normal-only; D19 precedent).
	["L117", Rect2(572, 48, 140, 16)],
	["L117", Rect2(332, 146, 240, 16)],
	["L117", Rect2(712, 242, 240, 16)],
	["L117", Rect2(92, 338, 480, 16)],
	["L117", Rect2(952, 436, 144, 16)],
	["L120", Rect2(1098, 574, 182, 44)],
	["L120", Rect2(646, 574, 432, 44)],
	["L120", Rect2(256, 574, 370, 44)],
	["L120", Rect2(0, 574, 236, 44)],
]
# Door-base carve-outs D24-5 / D24-10: the L117 door is embedded
# in the tower top (base y102 < 174) and the L119 door stands on
# the y528 dash row (base y576, no solid top within tolerance).
# Exact doors only (normal + mirror forms).
const D24_LEDGE_DOORS := [
	["L117", Vector2(638, 102)],
	["L119", Vector2(638, 576)],
	["L117", Vector2(642, 102)],
	["L119", Vector2(642, 576)],
]
# Door-block exemptions: the D24 door rects overlap their support
# by design. L116/L118/L120: the door base sits 2-4 px below the
# floor top (the official door is sunk into the floor, spec §6);
# L117: the door is embedded in the tower-top solid; L119: the
# y528 dash-row bounding box passes through the door rect.
# Exact (level, rect) pairs only.
const D24_DOOR_BLOCK_EXEMPT := [
	["L116", Rect2(0, 478, 1280, 42)],
	["L117", Rect2(568, 48, 140, 16)],
	["L118", Rect2(0, 526, 1280, 194)],
	["L119", Rect2(332, 528, 612, 4)],
	["L120", Rect2(1044, 574, 236, 44)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the checker
	# never sees a mirrored dict, so its list stays
	# normal-only; D19 precedent).
	["L117", Rect2(572, 48, 140, 16)],
	["L119", Rect2(336, 528, 612, 4)],
	["L120", Rect2(0, 574, 236, 44)],
]

# Door 25 D25 (11 Dec 2026, DESIGN-SPEC rev. 3.1 section 10) --
# mirrors tools/check_levels.py D25_* -- the two must never drift.
const D25_LEVEL_IDS := ["L121", "L122", "L123", "L124", "L125"]

# Door 26 D26 (11 Dec 2026, DESIGN-SPEC rev. 3 §§6/7/10) --
# mirrors tools/check_levels.py D26_* -- the two must never drift.
const D26_LEVEL_IDS := ["L126", "L127", "L128", "L129", "L130"]

# Door 27 D27 (12 Dec 2026, DESIGN-SPEC rev. 3 sections 6/7/10) --
# mirrors tools/check_levels.py D27_* -- the two must never drift.
const D27_LEVEL_IDS := ["L131", "L132", "L133", "L134", "L135"]
# Door 27 (12 Dec 2026, fix round 1): L132 / L133 / L134 carry no
# hazards -- their threats live in platforms (blink_segment /
# beat_row / pulse_bar + slide_bump). Mirrors
# tools/check_levels.py D27_NO_HAZARD_LEVELS.
const D27_NO_HAZARD_LEVELS := ["L132", "L133", "L134"]
# Door-block exemption (Door 27 fix round 1): the L131 door rect
# overlaps the bottom walk band by 4 px by design (door base 530
# sits 4 px below the band top 526; the D24 "door sunk into its
# support" precedent). Exact (level, rect) pair only, normal +
# mirror forms. The rect is the PLATFORM rect that may intersect
# the door rect. Mirrors tools/check_levels.py D27_DOOR_BLOCK_EXEMPT.
const D27_DOOR_BLOCK_EXEMPT := [
	["L131", Rect2(232, 526, 814, 4)],
	["L131", Rect2(234, 526, 814, 4)],
]
# Spawn-inside: the L132 spawn (108, 146) sits 2 px inside bar A
# top (144) by spec (Godot floor snap handles it). Exact (level,
# rect) pair only, normal + mirror forms. Mirrors
# tools/check_levels.py D27_SPAWN_INSIDE_EXEMPT.
const D27_SPAWN_INSIDE_EXEMPT := [
	["L132", Rect2(0, 144, 1094, 48)],
	["L132", Rect2(186, 144, 1094, 48)],
]
# Rule 2 (landing minimum 48w / 16h): the L131 walk bands are 4 px
# tall by design (the masses draw the look); the L133 risers and
# the L134 bumps are 46 px wide by design (the official 46 px
# blocks). Exact (level, rect) pairs only, normal + mirror forms.
const D27_BOUNDS_EXEMPT_RECTS := [
	["L131", Rect2(232, 188, 94, 4)],
	["L131", Rect2(232, 330, 814, 4)],
	["L131", Rect2(232, 526, 814, 4)],
	["L131", Rect2(954, 188, 94, 4)],
	["L131", Rect2(234, 330, 814, 4)],
	["L131", Rect2(234, 526, 814, 4)],
	["L133", Rect2(1144, 290, 46, 46)],
	["L133", Rect2(1096, 338, 46, 46)],
	["L133", Rect2(760, 386, 46, 46)],
	["L133", Rect2(712, 434, 46, 46)],
	["L133", Rect2(376, 484, 46, 44)],
	["L133", Rect2(90, 290, 46, 46)],
	["L133", Rect2(138, 338, 46, 46)],
	["L133", Rect2(474, 386, 46, 46)],
	["L133", Rect2(522, 434, 46, 46)],
	["L133", Rect2(858, 484, 46, 44)],
	["L134", Rect2(520, 192, 46, 48)],
	["L134", Rect2(712, 192, 46, 48)],
	["L134", Rect2(904, 192, 46, 48)],
	["L134", Rect2(424, 434, 46, 46)],
	["L134", Rect2(664, 434, 46, 46)],
	["L134", Rect2(904, 434, 46, 46)],
	["L134", Rect2(714, 192, 46, 48)],
	["L134", Rect2(522, 192, 46, 48)],
	["L134", Rect2(330, 192, 46, 48)],
	["L134", Rect2(810, 434, 46, 46)],
	["L134", Rect2(570, 434, 46, 46)],
	["L134", Rect2(330, 434, 46, 46)],
	# Door 27 recheck fix round 1 (rev. 4, F3): the L131 teeth
	# islands/tips inside the four mass-edge notches are visual
	# (h6/h4 < 16), never landing surfaces (D15 visual-nub
	# precedent). The w-chain skips visuals but the h-chain does
	# not, so they need exemptions here. Exact (level, rect)
	# pairs only, normal + mirror forms.
	["L131", Rect2(530, 322, 10, 6)],
	["L131", Rect2(546, 322, 8, 6)],
	["L131", Rect2(548, 328, 4, 4)],
	["L131", Rect2(914, 322, 10, 6)],
	["L131", Rect2(930, 322, 8, 6)],
	["L131", Rect2(932, 328, 4, 4)],
	["L131", Rect2(530, 514, 10, 6)],
	["L131", Rect2(544, 514, 12, 6)],
	["L131", Rect2(548, 520, 4, 6)],
	["L131", Rect2(722, 514, 10, 6)],
	["L131", Rect2(736, 514, 12, 6)],
	["L131", Rect2(740, 520, 4, 6)],
	["L131", Rect2(740, 322, 10, 6)],
	["L131", Rect2(726, 322, 8, 6)],
	["L131", Rect2(728, 328, 4, 4)],
	["L131", Rect2(356, 322, 10, 6)],
	["L131", Rect2(342, 322, 8, 6)],
	["L131", Rect2(344, 328, 4, 4)],
	["L131", Rect2(740, 514, 10, 6)],
	["L131", Rect2(724, 514, 12, 6)],
	["L131", Rect2(728, 520, 4, 6)],
	["L131", Rect2(548, 514, 10, 6)],
	["L131", Rect2(532, 514, 12, 6)],
	["L131", Rect2(536, 520, 4, 6)],
]
# Rule 7 grounding seeds (exact (level, rect) pairs): EVERY
# non-visual D27 platform floats by design (the rooms have no
# floor slab; the walk bands / bars / risers / bumps / squares /
# beat rows / pulse bars are official floating geometry).
# 46 entries (rev. 4: + L134 plateau), normal form only (the mirror is covered by the
# nightmare twin compare + the G11 probe).
const D27_GROUNDING_SEED_RECTS := [
	["L131", Rect2(232, 188, 94, 4)],
	["L131", Rect2(232, 330, 814, 4)],
	["L131", Rect2(232, 526, 814, 4)],
	["L132", Rect2(0, 144, 1094, 48)],
	["L132", Rect2(1192, 144, 88, 48)],
	["L132", Rect2(0, 290, 86, 46)],
	["L132", Rect2(184, 290, 1096, 46)],
	["L132", Rect2(0, 434, 710, 46)],
	["L132", Rect2(808, 434, 286, 46)],
	["L132", Rect2(1192, 434, 88, 46)],
	["L132", Rect2(0, 580, 614, 46)],
	["L132", Rect2(808, 580, 472, 46)],
	["L132", Rect2(710, 434, 98, 46)],
	["L133", Rect2(808, 242, 286, 46)],
	["L133", Rect2(472, 338, 238, 46)],
	["L133", Rect2(88, 434, 238, 46)],
	["L133", Rect2(1144, 290, 46, 46)],
	["L133", Rect2(1096, 338, 46, 46)],
	["L133", Rect2(760, 386, 46, 46)],
	["L133", Rect2(712, 434, 46, 46)],
	["L133", Rect2(376, 484, 46, 44)],
	["L133", Rect2(1192, 242, 88, 46)],
	["L133", Rect2(808, 338, 332, 46)],
	["L133", Rect2(424, 434, 332, 46)],
	["L133", Rect2(0, 532, 372, 46)],
	["L134", Rect2(136, 240, 1144, 46)],
	["L134", Rect2(0, 192, 86, 96)],
	["L134", Rect2(136, 192, 238, 48)],
	["L134", Rect2(520, 192, 46, 48)],
	["L134", Rect2(712, 192, 46, 48)],
	["L134", Rect2(904, 192, 46, 48)],
	["L134", Rect2(1096, 192, 184, 48)],
	["L134", Rect2(0, 480, 1280, 46)],
	["L134", Rect2(424, 434, 46, 46)],
	["L134", Rect2(664, 434, 46, 46)],
	["L134", Rect2(904, 434, 46, 46)],
	["L134", Rect2(1096, 434, 184, 46)],
	["L134", Rect2(0, 436, 230, 44)],
	["L135", Rect2(0, 386, 182, 94)],
	["L135", Rect2(232, 386, 94, 94)],
	["L135", Rect2(376, 386, 94, 94)],
	["L135", Rect2(520, 386, 94, 94)],
	["L135", Rect2(664, 386, 94, 94)],
	["L135", Rect2(808, 386, 94, 94)],
	["L135", Rect2(952, 386, 94, 94)],
	["L135", Rect2(1096, 386, 184, 94)],
]
# Door 28 (12 Dec 2026, DESIGN-SPEC rev. 4+C1-C4): Jetpack door
# (L136-L140, palette 71). Mirrors tools/check_levels.py D28_* --
# the two must never drift.
const D28_LEVEL_IDS := ["L136", "L137", "L138", "L139", "L140"]
const D28_DOOR_BLOCK_EXEMPT := [
	["L137", Rect2(1096, 148, 184, 140)],
	["L137", Rect2(0, 148, 184, 140)],
	["L137", Rect2(1096, 192, 144, 50)],
	["L137", Rect2(40, 192, 144, 50)],
]
const D28_BOUNDS_EXEMPT_RECTS := [
	["L137", Rect2(92, 244, 40, 44)],
	["L137", Rect2(1148, 244, 40, 44)],
	["L137", Rect2(616, 0, 44, 134)],
	["L137", Rect2(620, 0, 44, 134)],
	["L139", Rect2(232, 292, 44, 44)],
	["L139", Rect2(424, 292, 44, 44)],
	["L139", Rect2(616, 292, 44, 44)],
	["L139", Rect2(808, 292, 44, 44)],
	["L139", Rect2(1000, 292, 44, 44)],
	["L139", Rect2(1004, 292, 44, 44)],
	["L139", Rect2(812, 292, 44, 44)],
	["L139", Rect2(620, 292, 44, 44)],
	["L139", Rect2(428, 292, 44, 44)],
	["L139", Rect2(236, 292, 44, 44)],
	["L140", Rect2(0, 0, 36, 720)],
	["L140", Rect2(1244, 0, 36, 720)],
]
const D28_KEEPOUT_EXEMPT_RECTS := [
	["L136", Rect2(0, 0, 1280, 96)],
	["L137", Rect2(616, 0, 44, 134)],
	["L137", Rect2(620, 0, 44, 134)],
	["L140", Rect2(0, 0, 36, 720)],
	["L140", Rect2(1244, 0, 36, 720)],
]
const D28_GROUNDING_SEED_RECTS := [
	["L136", Rect2(0, 0, 1280, 96)],
	["L137", Rect2(92, 244, 40, 44)],
	["L137", Rect2(1148, 244, 40, 44)],
	["L137", Rect2(1096, 148, 184, 140)],
	["L137", Rect2(0, 148, 184, 140)],
	["L137", Rect2(1096, 192, 144, 50)],
	["L137", Rect2(40, 192, 144, 50)],
	["L137", Rect2(616, 0, 44, 134)],
	["L137", Rect2(620, 0, 44, 134)],
	["L138", Rect2(184, 240, 908, 192)],
	["L138", Rect2(568, 432, 140, 288)],
	["L138", Rect2(524, 532, 232, 44)],
	["L138", Rect2(188, 240, 908, 192)],
	["L138", Rect2(572, 432, 140, 288)],
	["L138", Rect2(524, 532, 232, 44)],
	["L139", Rect2(0, 292, 84, 44)],
	["L139", Rect2(1196, 292, 84, 44)],
	["L139", Rect2(232, 292, 44, 44)],
	["L139", Rect2(424, 292, 44, 44)],
	["L139", Rect2(616, 292, 44, 44)],
	["L139", Rect2(808, 292, 44, 44)],
	["L139", Rect2(1000, 292, 44, 44)],
	["L139", Rect2(1004, 292, 44, 44)],
	["L139", Rect2(812, 292, 44, 44)],
	["L139", Rect2(620, 292, 44, 44)],
	["L139", Rect2(428, 292, 44, 44)],
	["L139", Rect2(236, 292, 44, 44)],
	["L140", Rect2(0, 172, 612, 92)],
	["L140", Rect2(664, 172, 616, 92)],
	["L140", Rect2(36, 412, 48, 44)],
	["L140", Rect2(668, 172, 612, 92)],
	["L140", Rect2(0, 172, 616, 92)],
	["L140", Rect2(1196, 412, 48, 44)],
]
const D28_LEDGE_DOORS := [
	["L140", Vector2(542, 142)], ["L140", Vector2(738, 142)],
]
# Phase-room slide OOB exceptions (D28-1 exhaustive, slide only).
const D28_SLIDE_OOB_RECTS := [
	Rect2(0, 724, 612, 92), Rect2(664, 724, 616, 92),
	Rect2(36, 724, 48, 44),
	Rect2(564, -44, 146, 44), Rect2(570, -44, 146, 44),
	Rect2(0, -144, 564, 144), Rect2(710, -144, 570, 144),
	Rect2(136, 720, 1144, 48),
	Rect2(-564, 0, 564, 622), Rect2(1280, 0, 570, 622),
	Rect2(668, 724, 612, 92), Rect2(0, 724, 616, 92),
	Rect2(1196, 724, 48, 44),
	Rect2(716, -144, 564, 144), Rect2(0, -144, 570, 144),
	Rect2(0, 720, 1144, 48),
	Rect2(716, 0, 564, 622), Rect2(-570, 0, 570, 622),
	Rect2(1280, 0, 564, 622),
]
# Door 29 (14 Dec 2026, DESIGN-SPEC rev. 2.3 sections 6/7/10):
# Sharp door (L141-L145, palette 72). Mirrors
# tools/check_levels.py D29_* -- the two must never drift.
const D29_LEVEL_IDS := ["L141", "L142", "L143", "L144", "L145"]
const D29_BOUNDS_EXEMPT_RECTS := [
	["L144", Rect2(0, 0, 36, 720)],
	["L144", Rect2(1240, 0, 40, 720)],
	["L144", Rect2(1244, 0, 36, 720)],
	["L144", Rect2(0, 0, 40, 720)],
]
const D29_KEEPOUT_EXEMPT_RECTS := [
	["L144", Rect2(0, 0, 36, 720)],
	["L144", Rect2(1240, 0, 40, 720)],
	["L144", Rect2(1244, 0, 36, 720)],
	["L144", Rect2(0, 0, 40, 720)],
]
const D29_GROUNDING_SEED_RECTS := [
	["L143", Rect2(0, 482, 1280, 46)],
	["L144", Rect2(0, 144, 902, 46)],
	["L144", Rect2(950, 144, 330, 46)],
	["L144", Rect2(0, 242, 326, 46)],
	["L144", Rect2(372, 242, 908, 46)],
	["L144", Rect2(0, 338, 902, 46)],
	["L144", Rect2(950, 338, 330, 46)],
	["L144", Rect2(0, 434, 326, 46)],
	["L144", Rect2(372, 434, 818, 46)],
	["L144", Rect2(1190, 434, 50, 46)],
	["L144", Rect2(330, 144, 950, 46)],
	["L144", Rect2(0, 144, 330, 46)],
	["L144", Rect2(954, 242, 326, 46)],
	["L144", Rect2(0, 242, 908, 46)],
	["L144", Rect2(330, 338, 950, 46)],
	["L144", Rect2(0, 338, 330, 46)],
	["L144", Rect2(954, 434, 326, 46)],
	["L144", Rect2(90, 434, 818, 46)],
	["L144", Rect2(40, 434, 50, 46)],
	["L145", Rect2(0, 144, 132, 48)],
	["L145", Rect2(1148, 144, 132, 48)],
	["L145", Rect2(136, 144, 280, 16)],
	["L145", Rect2(864, 144, 280, 16)],
	["L145", Rect2(120, 336, 300, 16)],
	["L145", Rect2(860, 336, 300, 16)],
	["L145", Rect2(764, 432, 262, 16)],
	["L145", Rect2(254, 432, 262, 16)],
	["L145", Rect2(172, 578, 260, 16)],
	["L145", Rect2(848, 578, 260, 16)],
	["L145", Rect2(860, 578, 284, 16)],
	["L145", Rect2(136, 578, 284, 16)],
	["L145", Rect2(1004, 144, 88, 16)],
	["L145", Rect2(188, 144, 88, 16)],
]
const D29_LEDGE_DOORS := [
	["L145", Vector2(110, 144)], ["L145", Vector2(1170, 144)],
]
# Door 32 (15 Dec 2026, DESIGN-SPEC rev.4.1 sections 6/7/10):
# Keyrun door (L156-L160, palette 75). Mirrors
# tools/check_levels.py D32_* -- never drift.
const D32_LEVEL_IDS := ["L156", "L157", "L158", "L159", "L160"]
const D32_SEED_COUNTS := {"L156": 6, "L157": 17, "L158": 7, "L159": 13, "L160": 13}
const D32_GROUNDING_SEED_RECTS := [
	["L156", Rect2(240, 482, 96, 16)],
	["L156", Rect2(984, 482, 68, 16)],
	["L156", Rect2(240, 482, 48, 238)],
	["L156", Rect2(336, 482, 48, 238)],
	["L156", Rect2(1000, 482, 48, 238)],
	["L156", Rect2(234, 434, 96, 48)],
	["L157", Rect2(4, 436, 712, 242)],
	["L157", Rect2(810, 436, 464, 242)],
	["L157", Rect2(716, 480, 94, 198)],
	["L157", Rect2(186, 388, 146, 48)],
	["L157", Rect2(236, 340, 96, 48)],
	["L157", Rect2(284, 292, 48, 48)],
	["L157", Rect2(426, 388, 146, 48)],
	["L157", Rect2(476, 340, 96, 48)],
	["L157", Rect2(524, 292, 48, 48)],
	["L157", Rect2(666, 388, 98, 48)],
	["L157", Rect2(716, 340, 96, 48)],
	["L157", Rect2(764, 292, 48, 48)],
	["L157", Rect2(908, 388, 240, 48)],
	["L157", Rect2(956, 340, 192, 48)],
	["L157", Rect2(1004, 292, 144, 48)],
	["L157", Rect2(1052, 244, 96, 48)],
	["L157", Rect2(1100, 196, 48, 48)],
	["L158", Rect2(4, 56, 1272, 90)],
	["L158", Rect2(4, 146, 38, 294)],
	["L158", Rect2(1242, 146, 38, 294)],
	["L158", Rect2(4, 440, 38, 280)],
	["L158", Rect2(90, 440, 240, 280)],
	["L158", Rect2(42, 480, 48, 240)],
	["L158", Rect2(954, 440, 326, 280)],
	["L159", Rect2(2, 486, 184, 46)],
	["L159", Rect2(282, 486, 142, 46)],
	["L159", Rect2(570, 486, 144, 46)],
	["L159", Rect2(858, 486, 144, 46)],
	["L159", Rect2(1098, 486, 182, 46)],
	["L159", Rect2(0, 0, 42, 720)],
	["L159", Rect2(1242, 0, 38, 432)],
	["L159", Rect2(1242, 532, 38, 188)],
	["L159", Rect2(186, 0, 144, 48)],
	["L159", Rect2(378, 0, 240, 48)],
	["L159", Rect2(666, 0, 240, 48)],
	["L159", Rect2(954, 0, 326, 48)],
	["L159", Rect2(954, 48, 48, 44)],
	["L160", Rect2(0, 144, 618, 48)],
	["L160", Rect2(618, 144, 48, 48)],
	["L160", Rect2(666, 144, 288, 48)],
	["L160", Rect2(1098, 144, 182, 48)],
	["L160", Rect2(0, 240, 574, 48)],
	["L160", Rect2(720, 240, 560, 48)],
	["L160", Rect2(0, 336, 286, 48)],
	["L160", Rect2(430, 336, 850, 48)],
	["L160", Rect2(0, 434, 864, 46)],
	["L160", Rect2(1008, 434, 272, 46)],
	["L160", Rect2(0, 530, 574, 48)],
	["L160", Rect2(720, 530, 560, 48)],
	["L160", Rect2(574, 580, 146, 92)],
	["L156", Rect2(944, 482, 96, 16)],
	["L156", Rect2(228, 482, 68, 16)],
	["L156", Rect2(992, 482, 48, 238)],
	["L156", Rect2(896, 482, 48, 238)],
	["L156", Rect2(232, 482, 48, 238)],
	["L156", Rect2(950, 434, 96, 48)],
	["L157", Rect2(564, 436, 712, 242)],
	["L157", Rect2(6, 436, 464, 242)],
	["L157", Rect2(470, 480, 94, 198)],
	["L157", Rect2(948, 388, 146, 48)],
	["L157", Rect2(948, 340, 96, 48)],
	["L157", Rect2(948, 292, 48, 48)],
	["L157", Rect2(708, 388, 146, 48)],
	["L157", Rect2(708, 340, 96, 48)],
	["L157", Rect2(708, 292, 48, 48)],
	["L157", Rect2(516, 388, 98, 48)],
	["L157", Rect2(468, 340, 96, 48)],
	["L157", Rect2(468, 292, 48, 48)],
	["L157", Rect2(132, 388, 240, 48)],
	["L157", Rect2(132, 340, 192, 48)],
	["L157", Rect2(132, 292, 144, 48)],
	["L157", Rect2(132, 244, 96, 48)],
	["L157", Rect2(132, 196, 48, 48)],
	["L158", Rect2(4, 56, 1272, 90)],
	["L158", Rect2(1238, 146, 38, 294)],
	["L158", Rect2(0, 146, 38, 294)],
	["L158", Rect2(1238, 440, 38, 280)],
	["L158", Rect2(950, 440, 240, 280)],
	["L158", Rect2(1190, 480, 48, 240)],
	["L158", Rect2(0, 440, 326, 280)],
	["L159", Rect2(1094, 486, 184, 46)],
	["L159", Rect2(856, 486, 142, 46)],
	["L159", Rect2(566, 486, 144, 46)],
	["L159", Rect2(278, 486, 144, 46)],
	["L159", Rect2(0, 486, 182, 46)],
	["L159", Rect2(1238, 0, 42, 720)],
	["L159", Rect2(0, 0, 38, 432)],
	["L159", Rect2(0, 532, 38, 188)],
	["L159", Rect2(950, 0, 144, 48)],
	["L159", Rect2(662, 0, 240, 48)],
	["L159", Rect2(374, 0, 240, 48)],
	["L159", Rect2(0, 0, 326, 48)],
	["L159", Rect2(278, 48, 48, 44)],
	["L160", Rect2(662, 144, 618, 48)],
	["L160", Rect2(614, 144, 48, 48)],
	["L160", Rect2(326, 144, 288, 48)],
	["L160", Rect2(0, 144, 182, 48)],
	["L160", Rect2(706, 240, 574, 48)],
	["L160", Rect2(0, 240, 560, 48)],
	["L160", Rect2(994, 336, 286, 48)],
	["L160", Rect2(0, 336, 850, 48)],
	["L160", Rect2(416, 434, 864, 46)],
	["L160", Rect2(0, 434, 272, 46)],
	["L160", Rect2(706, 530, 574, 48)],
	["L160", Rect2(0, 530, 560, 48)],
	["L160", Rect2(560, 580, 146, 92)],
]
const D32_EXTRA_GROUNDING_SEED_RECTS := [
	["L158", Rect2(376, 524, 70, 8)],
	["L158", Rect2(518, 524, 70, 8)],
	["L158", Rect2(662, 524, 70, 8)],
	["L158", Rect2(806, 524, 70, 8)],
	["L160", Rect2(954, 144, 144, 48)],
	["L160", Rect2(574, 240, 146, 48)],
	["L160", Rect2(286, 336, 144, 48)],
	["L160", Rect2(864, 434, 144, 46)],
	["L160", Rect2(574, 530, 146, 48)],
	["L158", Rect2(834, 524, 70, 8)],
	["L158", Rect2(692, 524, 70, 8)],
	["L158", Rect2(548, 524, 70, 8)],
	["L158", Rect2(404, 524, 70, 8)],
	["L160", Rect2(182, 144, 144, 48)],
	["L160", Rect2(560, 240, 146, 48)],
	["L160", Rect2(850, 336, 144, 48)],
	["L160", Rect2(272, 434, 144, 46)],
	["L160", Rect2(560, 530, 146, 48)],
]
const D32_BOUNDS_EXEMPT_RECTS := [
	["L156", Rect2(240, 482, 96, 16)],
	["L156", Rect2(336, 482, 648, 16)],
	["L156", Rect2(984, 482, 68, 16)],
	["L158", Rect2(4, 146, 38, 294)],
	["L158", Rect2(1242, 146, 38, 294)],
	["L158", Rect2(4, 440, 38, 280)],
	["L158", Rect2(376, 524, 70, 8)],
	["L158", Rect2(518, 524, 70, 8)],
	["L158", Rect2(662, 524, 70, 8)],
	["L158", Rect2(806, 524, 70, 8)],
	["L159", Rect2(0, 0, 42, 720)],
	["L159", Rect2(1242, 0, 38, 432)],
	["L159", Rect2(1242, 532, 38, 188)],
	["L159", Rect2(1242, 432, 38, 54)],
	["L159", Rect2(0, 432, 38, 54)],
	["L156", Rect2(944, 482, 96, 16)],
	["L156", Rect2(296, 482, 648, 16)],
	["L156", Rect2(228, 482, 68, 16)],
	["L158", Rect2(1238, 146, 38, 294)],
	["L158", Rect2(0, 146, 38, 294)],
	["L158", Rect2(1238, 440, 38, 280)],
	["L158", Rect2(834, 524, 70, 8)],
	["L158", Rect2(692, 524, 70, 8)],
	["L158", Rect2(548, 524, 70, 8)],
	["L158", Rect2(404, 524, 70, 8)],
	["L159", Rect2(1238, 0, 42, 720)],
	["L159", Rect2(0, 0, 38, 432)],
	["L159", Rect2(0, 532, 38, 188)],
]
const D32_KEEPOUT_EXEMPT_RECTS := [
	["L158", Rect2(4, 56, 1272, 90)],
	["L159", Rect2(0, 0, 42, 720)],
	["L159", Rect2(1242, 0, 38, 432)],
	["L159", Rect2(186, 0, 144, 48)],
	["L159", Rect2(378, 0, 240, 48)],
	["L159", Rect2(666, 0, 240, 48)],
	["L159", Rect2(954, 0, 326, 48)],
	["L159", Rect2(954, 48, 48, 44)],
	["L158", Rect2(4, 56, 1272, 90)],
	["L159", Rect2(1238, 0, 42, 720)],
	["L159", Rect2(0, 0, 38, 432)],
	["L159", Rect2(950, 0, 144, 48)],
	["L159", Rect2(662, 0, 240, 48)],
	["L159", Rect2(374, 0, 240, 48)],
	["L159", Rect2(0, 0, 326, 48)],
	["L159", Rect2(278, 48, 48, 44)],
]
const D32_LEDGE_DOORS := [
	["L160", Vector2(308, 144)], ["L160", Vector2(972, 144)],
]
# Door 33 (16 Dec 2026, DESIGN-SPEC rev.2 sections 6/7/10):
# Keyloc door (L161-L165, palette 76). Mirrors
# tools/check_levels.py D33_* -- never drift.
const D33_LEVEL_IDS := ["L161", "L162", "L163", "L164", "L165"]
const D33_SEED_COUNTS := {"L161": 6, "L162": 17, "L163": 7, "L164": 13, "L165": 13}
const D33_GROUNDING_SEED_RECTS := [
	["L161", Rect2(240, 482, 96, 16)],
	["L161", Rect2(984, 482, 68, 16)],
	["L161", Rect2(240, 482, 48, 238)],
	["L161", Rect2(336, 482, 48, 238)],
	["L161", Rect2(1000, 482, 48, 238)],
	["L161", Rect2(234, 434, 96, 48)],
	["L162", Rect2(4, 436, 712, 242)],
	["L162", Rect2(810, 436, 464, 242)],
	["L162", Rect2(716, 480, 94, 198)],
	["L162", Rect2(186, 388, 146, 48)],
	["L162", Rect2(236, 340, 96, 48)],
	["L162", Rect2(284, 292, 48, 48)],
	["L162", Rect2(426, 388, 146, 48)],
	["L162", Rect2(476, 340, 96, 48)],
	["L162", Rect2(524, 292, 48, 48)],
	["L162", Rect2(666, 388, 98, 48)],
	["L162", Rect2(716, 340, 96, 48)],
	["L162", Rect2(764, 292, 48, 48)],
	["L162", Rect2(908, 388, 240, 48)],
	["L162", Rect2(956, 340, 192, 48)],
	["L162", Rect2(1004, 292, 144, 48)],
	["L162", Rect2(1052, 244, 96, 48)],
	["L162", Rect2(1100, 196, 48, 48)],
	["L163", Rect2(4, 56, 1272, 90)],
	["L163", Rect2(4, 146, 38, 294)],
	["L163", Rect2(1242, 146, 38, 294)],
	["L163", Rect2(4, 440, 38, 280)],
	["L163", Rect2(90, 440, 240, 280)],
	["L163", Rect2(42, 480, 48, 240)],
	["L163", Rect2(954, 440, 326, 280)],
	["L164", Rect2(2, 486, 184, 46)],
	["L164", Rect2(282, 486, 142, 46)],
	["L164", Rect2(570, 486, 144, 46)],
	["L164", Rect2(858, 486, 144, 46)],
	["L164", Rect2(1098, 486, 182, 46)],
	["L164", Rect2(0, 0, 42, 720)],
	["L164", Rect2(1242, 0, 38, 432)],
	["L164", Rect2(1242, 532, 38, 188)],
	["L164", Rect2(186, 0, 144, 48)],
	["L164", Rect2(378, 0, 240, 48)],
	["L164", Rect2(666, 0, 240, 48)],
	["L164", Rect2(954, 0, 326, 48)],
	["L164", Rect2(954, 48, 48, 44)],
	["L165", Rect2(0, 144, 618, 48)],
	["L165", Rect2(618, 144, 48, 48)],
	["L165", Rect2(666, 144, 288, 48)],
	["L165", Rect2(1098, 144, 182, 48)],
	["L165", Rect2(0, 240, 574, 48)],
	["L165", Rect2(720, 240, 560, 48)],
	["L165", Rect2(0, 336, 286, 48)],
	["L165", Rect2(430, 336, 850, 48)],
	["L165", Rect2(0, 434, 864, 46)],
	["L165", Rect2(1008, 434, 272, 46)],
	["L165", Rect2(0, 530, 574, 48)],
	["L165", Rect2(720, 530, 560, 48)],
	["L165", Rect2(574, 580, 146, 92)],
	["L161", Rect2(944, 482, 96, 16)],
	["L161", Rect2(228, 482, 68, 16)],
	["L161", Rect2(992, 482, 48, 238)],
	["L161", Rect2(896, 482, 48, 238)],
	["L161", Rect2(232, 482, 48, 238)],
	["L161", Rect2(950, 434, 96, 48)],
	["L162", Rect2(564, 436, 712, 242)],
	["L162", Rect2(6, 436, 464, 242)],
	["L162", Rect2(470, 480, 94, 198)],
	["L162", Rect2(948, 388, 146, 48)],
	["L162", Rect2(948, 340, 96, 48)],
	["L162", Rect2(948, 292, 48, 48)],
	["L162", Rect2(708, 388, 146, 48)],
	["L162", Rect2(708, 340, 96, 48)],
	["L162", Rect2(708, 292, 48, 48)],
	["L162", Rect2(516, 388, 98, 48)],
	["L162", Rect2(468, 340, 96, 48)],
	["L162", Rect2(468, 292, 48, 48)],
	["L162", Rect2(132, 388, 240, 48)],
	["L162", Rect2(132, 340, 192, 48)],
	["L162", Rect2(132, 292, 144, 48)],
	["L162", Rect2(132, 244, 96, 48)],
	["L162", Rect2(132, 196, 48, 48)],
	["L163", Rect2(4, 56, 1272, 90)],
	["L163", Rect2(1238, 146, 38, 294)],
	["L163", Rect2(0, 146, 38, 294)],
	["L163", Rect2(1238, 440, 38, 280)],
	["L163", Rect2(950, 440, 240, 280)],
	["L163", Rect2(1190, 480, 48, 240)],
	["L163", Rect2(0, 440, 326, 280)],
	["L164", Rect2(1094, 486, 184, 46)],
	["L164", Rect2(856, 486, 142, 46)],
	["L164", Rect2(566, 486, 144, 46)],
	["L164", Rect2(278, 486, 144, 46)],
	["L164", Rect2(0, 486, 182, 46)],
	["L164", Rect2(1238, 0, 42, 720)],
	["L164", Rect2(0, 0, 38, 432)],
	["L164", Rect2(0, 532, 38, 188)],
	["L164", Rect2(950, 0, 144, 48)],
	["L164", Rect2(662, 0, 240, 48)],
	["L164", Rect2(374, 0, 240, 48)],
	["L164", Rect2(0, 0, 326, 48)],
	["L164", Rect2(278, 48, 48, 44)],
	["L165", Rect2(662, 144, 618, 48)],
	["L165", Rect2(614, 144, 48, 48)],
	["L165", Rect2(326, 144, 288, 48)],
	["L165", Rect2(0, 144, 182, 48)],
	["L165", Rect2(706, 240, 574, 48)],
	["L165", Rect2(0, 240, 560, 48)],
	["L165", Rect2(994, 336, 286, 48)],
	["L165", Rect2(0, 336, 850, 48)],
	["L165", Rect2(416, 434, 864, 46)],
	["L165", Rect2(0, 434, 272, 46)],
	["L165", Rect2(706, 530, 574, 48)],
	["L165", Rect2(0, 530, 560, 48)],
	["L165", Rect2(560, 580, 146, 92)],
]
const D33_EXTRA_GROUNDING_SEED_RECTS := [
	["L163", Rect2(376, 524, 70, 8)],
	["L163", Rect2(518, 524, 70, 8)],
	["L163", Rect2(662, 524, 70, 8)],
	["L163", Rect2(806, 524, 70, 8)],
	["L165", Rect2(954, 144, 144, 48)],
	["L165", Rect2(574, 240, 146, 48)],
	["L165", Rect2(286, 336, 144, 48)],
	["L165", Rect2(864, 434, 144, 46)],
	["L165", Rect2(574, 530, 146, 48)],
	["L163", Rect2(834, 524, 70, 8)],
	["L163", Rect2(692, 524, 70, 8)],
	["L163", Rect2(548, 524, 70, 8)],
	["L163", Rect2(404, 524, 70, 8)],
	["L165", Rect2(182, 144, 144, 48)],
	["L165", Rect2(560, 240, 146, 48)],
	["L165", Rect2(850, 336, 144, 48)],
	["L165", Rect2(272, 434, 144, 46)],
	["L165", Rect2(560, 530, 146, 48)],
]
const D33_BOUNDS_EXEMPT_RECTS := [
	["L161", Rect2(240, 482, 96, 16)],
	["L161", Rect2(336, 482, 648, 16)],
	["L161", Rect2(984, 482, 68, 16)],
	["L163", Rect2(4, 146, 38, 294)],
	["L163", Rect2(1242, 146, 38, 294)],
	["L163", Rect2(4, 440, 38, 280)],
	["L163", Rect2(376, 524, 70, 8)],
	["L163", Rect2(518, 524, 70, 8)],
	["L163", Rect2(662, 524, 70, 8)],
	["L163", Rect2(806, 524, 70, 8)],
	["L164", Rect2(0, 0, 42, 720)],
	["L164", Rect2(1242, 0, 38, 432)],
	["L164", Rect2(1242, 532, 38, 188)],
	["L164", Rect2(1242, 432, 38, 54)],
	["L164", Rect2(0, 432, 38, 54)],
	["L161", Rect2(944, 482, 96, 16)],
	["L161", Rect2(296, 482, 648, 16)],
	["L161", Rect2(228, 482, 68, 16)],
	["L163", Rect2(1238, 146, 38, 294)],
	["L163", Rect2(0, 146, 38, 294)],
	["L163", Rect2(1238, 440, 38, 280)],
	["L163", Rect2(834, 524, 70, 8)],
	["L163", Rect2(692, 524, 70, 8)],
	["L163", Rect2(548, 524, 70, 8)],
	["L163", Rect2(404, 524, 70, 8)],
	["L164", Rect2(1238, 0, 42, 720)],
	["L164", Rect2(0, 0, 38, 432)],
	["L164", Rect2(0, 532, 38, 188)],
]
const D33_KEEPOUT_EXEMPT_RECTS := [
	["L163", Rect2(4, 56, 1272, 90)],
	["L164", Rect2(0, 0, 42, 720)],
	["L164", Rect2(1242, 0, 38, 432)],
	["L164", Rect2(186, 0, 144, 48)],
	["L164", Rect2(378, 0, 240, 48)],
	["L164", Rect2(666, 0, 240, 48)],
	["L164", Rect2(954, 0, 326, 48)],
	["L164", Rect2(954, 48, 48, 44)],
	["L163", Rect2(4, 56, 1272, 90)],
	["L164", Rect2(1238, 0, 42, 720)],
	["L164", Rect2(0, 0, 38, 432)],
	["L164", Rect2(950, 0, 144, 48)],
	["L164", Rect2(662, 0, 240, 48)],
	["L164", Rect2(374, 0, 240, 48)],
	["L164", Rect2(0, 0, 326, 48)],
	["L164", Rect2(278, 48, 48, 44)],
]
const D33_LEDGE_DOORS := [
	["L165", Vector2(308, 144)], ["L165", Vector2(972, 144)],
]
# Door 31 (15 Dec 2026, DESIGN-SPEC rev. 3.1 sections 6/7/10):
# Startup door (L151-L155, palette 74). Mirrors
# tools/check_levels.py D31_* -- the two must never drift.
const D31_LEVEL_IDS := ["L151", "L152", "L153", "L154", "L155"]
const D31_BOUNDS_EXEMPT_RECTS := [
	["L153", Rect2(1054, 530, 44, 190)],
	["L153", Rect2(182, 530, 44, 190)],
	["L154", Rect2(830, 530, 44, 190)],
	["L154", Rect2(406, 530, 44, 190)],
	["L155", Rect2(275, 530, 44, 190)],
	["L155", Rect2(961, 530, 44, 190)],
	["L155", Rect2(1231, 384, 44, 336)],
	["L155", Rect2(5, 384, 44, 336)],
]
const D31_GROUNDING_SEED_RECTS := [
	["L151", Rect2(0, 530, 336, 190)],
	["L151", Rect2(944, 530, 336, 190)],
	["L151", Rect2(384, 530, 896, 190)],
	["L151", Rect2(0, 530, 896, 190)],
	["L152", Rect2(0, 530, 1280, 190)],
	["L152", Rect2(0, 530, 1280, 190)],
	["L153", Rect2(0, 530, 480, 190)],
	["L153", Rect2(800, 530, 480, 190)],
	["L153", Rect2(528, 530, 382, 190)],
	["L153", Rect2(370, 530, 382, 190)],
	["L153", Rect2(1054, 530, 44, 190)],
	["L153", Rect2(182, 530, 44, 190)],
	["L153", Rect2(1152, 530, 128, 190)],
	["L153", Rect2(0, 530, 128, 190)],
	["L154", Rect2(0, 530, 251, 190)],
	["L154", Rect2(1029, 530, 251, 190)],
	["L154", Rect2(301, 530, 383, 190)],
	["L154", Rect2(596, 530, 383, 190)],
	["L154", Rect2(830, 530, 44, 190)],
	["L154", Rect2(406, 530, 44, 190)],
	["L154", Rect2(926, 530, 354, 190)],
	["L154", Rect2(0, 530, 354, 190)],
	["L155", Rect2(0, 530, 177, 190)],
	["L155", Rect2(1103, 530, 177, 190)],
	["L155", Rect2(275, 530, 44, 190)],
	["L155", Rect2(961, 530, 44, 190)],
	["L155", Rect2(419, 530, 861, 190)],
	["L155", Rect2(0, 530, 861, 190)],
	["L155", Rect2(1231, 384, 44, 336)],
	["L155", Rect2(5, 384, 44, 336)],
]
# Door 30 (15 Dec 2026, DESIGN-SPEC rev. 2.4 sections 6/7/10):
# Escape door (L146-L150, palette 73). Mirrors
# tools/check_levels.py D30_* -- the two must never drift.
const D30_LEVEL_IDS := ["L146", "L147", "L148", "L149", "L150"]
const D30_BOUNDS_EXEMPT_RECTS := [
	["L146", Rect2(0, 384, 46, 336)],
	["L146", Rect2(228, 192, 136, 8)],
	["L146", Rect2(228, 240, 40, 8)],
	["L146", Rect2(228, 288, 40, 8)],
	["L146", Rect2(228, 336, 40, 8)],
	["L146", Rect2(228, 384, 40, 8)],
	["L146", Rect2(228, 432, 40, 8)],
	["L146", Rect2(228, 480, 40, 8)],
	["L146", Rect2(446, 156, 20, 28)],
	["L146", Rect2(466, 0, 46, 190)],
	["L146", Rect2(768, 0, 46, 190)],
	["L146", Rect2(814, 156, 20, 28)],
	["L146", Rect2(916, 192, 136, 8)],
	["L146", Rect2(1012, 240, 40, 8)],
	["L146", Rect2(1012, 288, 40, 8)],
	["L146", Rect2(1012, 336, 40, 8)],
	["L146", Rect2(1012, 384, 40, 8)],
	["L146", Rect2(1012, 432, 40, 8)],
	["L146", Rect2(1012, 480, 40, 8)],
	["L146", Rect2(1234, 384, 46, 336)],
	["L147", Rect2(0, 0, 26, 530)],
	["L147", Rect2(6, 0, 46, 530)],
	["L147", Rect2(1228, 0, 46, 530)],
	["L147", Rect2(1254, 0, 26, 530)],
	["L149", Rect2(314, 380, 22, 102)],
	["L149", Rect2(944, 380, 22, 102)],
	["L150", Rect2(0, 336, 40, 146)],
	["L150", Rect2(0, 336, 42, 146)],
	["L150", Rect2(1238, 336, 42, 146)],
	["L150", Rect2(1240, 336, 40, 146)],
]
const D30_KEEPOUT_EXEMPT_RECTS := [
	["L146", Rect2(0, 0, 190, 384)],
	["L146", Rect2(130, 0, 94, 480)],
	["L146", Rect2(466, 0, 46, 190)],
	["L146", Rect2(768, 0, 46, 190)],
	["L146", Rect2(1056, 0, 94, 480)],
	["L146", Rect2(1090, 0, 190, 384)],
	["L147", Rect2(0, 0, 26, 530)],
	["L147", Rect2(6, 0, 46, 530)],
	["L147", Rect2(1228, 0, 46, 530)],
	["L147", Rect2(1254, 0, 26, 530)],
	["L148", Rect2(0, 0, 1280, 94)],
	["L149", Rect2(0, 0, 288, 384)],
	["L149", Rect2(992, 0, 288, 384)],
	["L150", Rect2(0, 0, 1280, 336)],
]
const D30_GROUNDING_SEED_RECTS := [
	["L146", Rect2(0, 0, 190, 384)],
	["L146", Rect2(0, 384, 46, 336)],
	["L146", Rect2(0, 530, 1056, 46)],
	["L146", Rect2(0, 576, 190, 48)],
	["L146", Rect2(34, 530, 94, 46)],
	["L146", Rect2(130, 0, 94, 480)],
	["L146", Rect2(224, 530, 1056, 46)],
	["L146", Rect2(228, 192, 136, 8)],
	["L146", Rect2(228, 240, 40, 8)],
	["L146", Rect2(228, 288, 40, 8)],
	["L146", Rect2(228, 336, 40, 8)],
	["L146", Rect2(228, 384, 40, 8)],
	["L146", Rect2(228, 432, 40, 8)],
	["L146", Rect2(228, 480, 40, 8)],
	["L146", Rect2(446, 156, 20, 28)],
	["L146", Rect2(466, 0, 46, 190)],
	["L146", Rect2(528, 434, 48, 48)],
	["L146", Rect2(704, 434, 48, 48)],
	["L146", Rect2(768, 0, 46, 190)],
	["L146", Rect2(814, 156, 20, 28)],
	["L146", Rect2(916, 192, 136, 8)],
	["L146", Rect2(1012, 240, 40, 8)],
	["L146", Rect2(1012, 288, 40, 8)],
	["L146", Rect2(1012, 336, 40, 8)],
	["L146", Rect2(1012, 384, 40, 8)],
	["L146", Rect2(1012, 432, 40, 8)],
	["L146", Rect2(1012, 480, 40, 8)],
	["L146", Rect2(1056, 0, 94, 480)],
	["L146", Rect2(1090, 0, 190, 384)],
	["L146", Rect2(1090, 576, 190, 48)],
	["L146", Rect2(1152, 530, 94, 46)],
	["L146", Rect2(1234, 384, 46, 336)],
	["L147", Rect2(0, 0, 26, 530)],
	["L147", Rect2(0, 530, 266, 94)],
	["L147", Rect2(6, 0, 46, 530)],
	["L147", Rect2(6, 530, 286, 94)],
	["L147", Rect2(316, 530, 622, 94)],
	["L147", Rect2(342, 530, 622, 94)],
	["L147", Rect2(988, 530, 286, 94)],
	["L147", Rect2(1014, 530, 266, 94)],
	["L147", Rect2(1228, 0, 46, 530)],
	["L147", Rect2(1254, 0, 26, 530)],
	["L148", Rect2(0, 0, 1280, 94)],
	["L148", Rect2(0, 94, 222, 338)],
	["L148", Rect2(0, 530, 96, 94)],
	["L148", Rect2(0, 530, 462, 94)],
	["L148", Rect2(194, 530, 526, 94)],
	["L148", Rect2(560, 530, 526, 94)],
	["L148", Rect2(818, 530, 462, 94)],
	["L148", Rect2(1058, 94, 222, 338)],
	["L148", Rect2(1184, 530, 96, 94)],
	["L149", Rect2(0, 0, 288, 384)],
	["L149", Rect2(0, 384, 144, 98)],
	["L149", Rect2(0, 482, 336, 238)],
	["L149", Rect2(314, 380, 22, 102)],
	["L149", Rect2(944, 380, 22, 102)],
	["L149", Rect2(944, 482, 336, 238)],
	["L149", Rect2(992, 0, 288, 384)],
	["L149", Rect2(1136, 384, 144, 98)],
	["L150", Rect2(0, 0, 1280, 336)],
	["L150", Rect2(0, 336, 40, 146)],
	["L150", Rect2(0, 336, 42, 146)],
	["L150", Rect2(0, 482, 1280, 238)],
	["L150", Rect2(1238, 336, 42, 146)],
	["L150", Rect2(1240, 336, 40, 146)],
]
const D30_TEETH_SEAT_EXEMPT := [
	["L148", Rect2(810, 94, 28, 10)],
	["L148", Rect2(442, 94, 28, 10)],
]
# Rule 2 (landing minimum 48w): the L130 pillars are 42-44 px
# wide by design (the official pillars). Exact (level, rect)
# pairs only, normal + mirror forms. Door 26 recheck fix round
# 1 (11 Dec 2026, S1/S2): the pillars now reach y0 (p1 is its
# HOME rect; mirror x = 1280 - x - w).
const D26_BOUNDS_EXEMPT_RECTS := [
	["L130", Rect2(328, 0, 42, 142)],
	["L130", Rect2(616, 0, 42, 142)],
	["L130", Rect2(904, 0, 44, 142)],
	["L130", Rect2(910, 0, 42, 142)],
	["L130", Rect2(622, 0, 42, 142)],
	["L130", Rect2(332, 0, 44, 142)],
]
# Door-block exemption (D26-5): the L130 door rect is embedded in
# / hangs below the right top block by design (the door is entered
# by rising from bar 3). Exact (level, rect) pairs only, normal +
# mirror forms. The rect is the PLATFORM rect that may intersect
# the door rect.
const D26_DOOR_BLOCK_EXEMPT := [
	["L130", Rect2(1192, 52, 86, 138)],
	["L130", Rect2(2, 52, 86, 138)],
]
# Rule 2 (landing minimum 48w / 16h): the D25 rects that are
# dash-row bounding boxes (h8, one entry per segment) or narrow
# structural rects, never landing surfaces. Exact (level, rect)
# pairs only. Derived from the shipped data (see the header of
# edit_level_data_d25.py); 63 entries + mirrors.
const D25_BOUNDS_EXEMPT_RECTS := [
	["L121", Rect2(188, 144, 86, 8)],
	["L121", Rect2(1004, 144, 86, 8)],
	["L121", Rect2(284, 192, 86, 8)],
	["L121", Rect2(908, 192, 86, 8)],
	["L121", Rect2(188, 240, 86, 8)],
	["L121", Rect2(1004, 240, 86, 8)],
	["L121", Rect2(284, 288, 86, 8)],
	["L121", Rect2(908, 288, 86, 8)],
	["L121", Rect2(188, 336, 86, 8)],
	["L121", Rect2(1004, 336, 86, 8)],
	["L121", Rect2(284, 384, 86, 8)],
	["L121", Rect2(908, 384, 86, 8)],
	["L121", Rect2(1004, 432, 86, 8)],
	["L123", Rect2(236, 144, 134, 8)],
	["L123", Rect2(428, 144, 86, 8)],
	["L123", Rect2(620, 144, 88, 8)],
	["L123", Rect2(764, 144, 134, 8)],
	["L123", Rect2(188, 192, 86, 8)],
	["L123", Rect2(572, 192, 36, 8)],
	["L123", Rect2(908, 192, 86, 8)],
	["L123", Rect2(140, 240, 86, 8)],
	["L123", Rect2(476, 240, 134, 8)],
	["L123", Rect2(188, 288, 86, 8)],
	["L123", Rect2(188, 336, 86, 8)],
	["L123", Rect2(92, 384, 134, 8)],
	["L124", Rect2(616, 0, 44, 430)],
	["L124", Rect2(40, 532, 44, 44)],
	["L124", Rect2(1196, 474, 36, 54)],
	["L124", Rect2(140, 144, 86, 8)],
	["L124", Rect2(764, 144, 86, 8)],
	["L124", Rect2(140, 192, 86, 8)],
	["L124", Rect2(764, 192, 86, 8)],
	["L124", Rect2(140, 240, 86, 8)],
	["L124", Rect2(764, 240, 86, 8)],
	["L124", Rect2(140, 288, 86, 8)],
	["L124", Rect2(764, 288, 86, 8)],
	["L124", Rect2(140, 336, 86, 8)],
	["L124", Rect2(764, 336, 86, 8)],
	["L124", Rect2(140, 384, 86, 8)],
	["L124", Rect2(764, 384, 86, 8)],
	["L124", Rect2(140, 432, 86, 8)],
	["L124", Rect2(764, 432, 86, 8)],
	["L124", Rect2(140, 484, 86, 8)],
	["L124", Rect2(764, 484, 86, 8)],
	["L125", Rect2(616, 96, 44, 94)],
	["L125", Rect2(616, 532, 44, 44)],
	["L125", Rect2(472, 484, 44, 42)],
	["L125", Rect2(760, 484, 44, 42)],
	["L125", Rect2(476, 192, 134, 8)],
	["L125", Rect2(668, 192, 36, 8)],
	["L125", Rect2(764, 192, 38, 8)],
	["L125", Rect2(380, 240, 86, 8)],
	["L125", Rect2(812, 240, 86, 8)],
	["L125", Rect2(380, 288, 86, 8)],
	["L125", Rect2(812, 288, 86, 8)],
	["L125", Rect2(428, 336, 86, 8)],
	["L125", Rect2(764, 336, 86, 8)],
	["L125", Rect2(428, 384, 86, 8)],
	["L125", Rect2(764, 384, 86, 8)],
	["L125", Rect2(432, 432, 82, 8)],
	["L125", Rect2(768, 432, 82, 8)],
	["L125", Rect2(572, 484, 38, 8)],
	["L125", Rect2(668, 484, 86, 8)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L121", Rect2(1006, 144, 86, 8)],
	["L121", Rect2(190, 144, 86, 8)],
	["L121", Rect2(910, 192, 86, 8)],
	["L121", Rect2(286, 192, 86, 8)],
	["L121", Rect2(1006, 240, 86, 8)],
	["L121", Rect2(190, 240, 86, 8)],
	["L121", Rect2(910, 288, 86, 8)],
	["L121", Rect2(286, 288, 86, 8)],
	["L121", Rect2(1006, 336, 86, 8)],
	["L121", Rect2(190, 336, 86, 8)],
	["L121", Rect2(910, 384, 86, 8)],
	["L121", Rect2(286, 384, 86, 8)],
	["L121", Rect2(190, 432, 86, 8)],
	["L123", Rect2(910, 144, 134, 8)],
	["L123", Rect2(766, 144, 86, 8)],
	["L123", Rect2(572, 144, 88, 8)],
	["L123", Rect2(382, 144, 134, 8)],
	["L123", Rect2(1006, 192, 86, 8)],
	["L123", Rect2(672, 192, 36, 8)],
	["L123", Rect2(286, 192, 86, 8)],
	["L123", Rect2(1054, 240, 86, 8)],
	["L123", Rect2(670, 240, 134, 8)],
	["L123", Rect2(1006, 288, 86, 8)],
	["L123", Rect2(1006, 336, 86, 8)],
	["L123", Rect2(1054, 384, 134, 8)],
	["L124", Rect2(620, 0, 44, 430)],
	["L124", Rect2(1196, 532, 44, 44)],
	["L124", Rect2(48, 474, 36, 54)],
	["L124", Rect2(1054, 144, 86, 8)],
	["L124", Rect2(430, 144, 86, 8)],
	["L124", Rect2(1054, 192, 86, 8)],
	["L124", Rect2(430, 192, 86, 8)],
	["L124", Rect2(1054, 240, 86, 8)],
	["L124", Rect2(430, 240, 86, 8)],
	["L124", Rect2(1054, 288, 86, 8)],
	["L124", Rect2(430, 288, 86, 8)],
	["L124", Rect2(1054, 336, 86, 8)],
	["L124", Rect2(430, 336, 86, 8)],
	["L124", Rect2(1054, 384, 86, 8)],
	["L124", Rect2(430, 384, 86, 8)],
	["L124", Rect2(1054, 432, 86, 8)],
	["L124", Rect2(430, 432, 86, 8)],
	["L124", Rect2(1054, 484, 86, 8)],
	["L124", Rect2(430, 484, 86, 8)],
	["L125", Rect2(620, 96, 44, 94)],
	["L125", Rect2(620, 532, 44, 44)],
	["L125", Rect2(764, 484, 44, 42)],
	["L125", Rect2(476, 484, 44, 42)],
	["L125", Rect2(670, 192, 134, 8)],
	["L125", Rect2(576, 192, 36, 8)],
	["L125", Rect2(478, 192, 38, 8)],
	["L125", Rect2(814, 240, 86, 8)],
	["L125", Rect2(382, 240, 86, 8)],
	["L125", Rect2(814, 288, 86, 8)],
	["L125", Rect2(382, 288, 86, 8)],
	["L125", Rect2(766, 336, 86, 8)],
	["L125", Rect2(430, 336, 86, 8)],
	["L125", Rect2(766, 384, 86, 8)],
	["L125", Rect2(430, 384, 86, 8)],
	["L125", Rect2(766, 432, 82, 8)],
	["L125", Rect2(430, 432, 82, 8)],
	["L125", Rect2(670, 484, 38, 8)],
	["L125", Rect2(526, 484, 86, 8)],
]
# Rule 8 keep-out (HUD band y < 90): the D25 rects that reach y0
# by design -- the L122 top mass + even-column slabs, the L124
# central bar + both walls (rest + the left wall's closed/swept
# rect). Exact rects only. 9 entries + mirrors.
const D25_KEEPOUT_PLATFORM_RECTS := [
	["L122", Rect2(88, 0, 1052, 142)],
	["L122", Rect2(232, 0, 44, 574)],
	["L122", Rect2(520, 0, 44, 574)],
	["L122", Rect2(808, 0, 44, 574)],
	["L122", Rect2(1096, 0, 44, 574)],
	["L124", Rect2(616, 0, 44, 430)],
	["L124", Rect2(-574, 0, 574, 576)],
	["L124", Rect2(0, 0, 574, 576)],
	["L124", Rect2(1280, 0, 580, 576)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L122", Rect2(140, 0, 1052, 142)],
	["L122", Rect2(1004, 0, 44, 574)],
	["L122", Rect2(716, 0, 44, 574)],
	["L122", Rect2(428, 0, 44, 574)],
	["L122", Rect2(140, 0, 44, 574)],
	["L124", Rect2(620, 0, 44, 430)],
	["L124", Rect2(1280, 0, 574, 576)],
	["L124", Rect2(706, 0, 574, 576)],
	["L124", Rect2(-580, 0, 580, 576)],
]
# Rule 7 grounding seeds (exact (level, rect) pairs): EVERY
# non-visual, non-dash_row D25 platform floats by design (the
# rooms have no floor slab; the walk bands / bars / walls / door
# are runtime-driven or official floating geometry). 63 entries
# + mirrors. The new kinds (moving_gap / pit_segment /
# popup_block / sliding_door) and the moving / dashed entries
# are seeded here too (see validate_visual_rules).
const D25_GROUNDING_SEED_RECTS := [
	["L121", Rect2(0, 96, 180, 286)],
	["L121", Rect2(1096, 96, 182, 286)],
	["L121", Rect2(328, 96, 284, 46)],
	["L121", Rect2(614, 96, 48, 46)],
	["L121", Rect2(664, 96, 284, 46)],
	["L121", Rect2(0, 482, 258, 92)],
	["L121", Rect2(1000, 482, 278, 94)],
	["L122", Rect2(1184, 484, 50, 90)],
	["L122", Rect2(0, 580, 1280, 16)],
	["L122", Rect2(88, 144, 158, 16)],
	["L122", Rect2(276, 144, 256, 16)],
	["L122", Rect2(608, 144, 210, 16)],
	["L122", Rect2(852, 144, 256, 16)],
	["L122", Rect2(86, 192, 48, 16)],
	["L122", Rect2(86, 240, 48, 16)],
	["L122", Rect2(86, 288, 48, 16)],
	["L122", Rect2(86, 336, 48, 16)],
	["L122", Rect2(86, 384, 48, 16)],
	["L122", Rect2(86, 432, 48, 16)],
	["L122", Rect2(86, 480, 48, 16)],
	["L122", Rect2(86, 528, 48, 16)],
	["L122", Rect2(374, 192, 48, 16)],
	["L122", Rect2(374, 240, 48, 16)],
	["L122", Rect2(374, 288, 48, 16)],
	["L122", Rect2(374, 336, 48, 16)],
	["L122", Rect2(374, 384, 48, 16)],
	["L122", Rect2(374, 432, 48, 16)],
	["L122", Rect2(374, 480, 48, 16)],
	["L122", Rect2(374, 528, 48, 16)],
	["L122", Rect2(662, 192, 48, 16)],
	["L122", Rect2(662, 240, 48, 16)],
	["L122", Rect2(662, 288, 48, 16)],
	["L122", Rect2(662, 336, 48, 16)],
	["L122", Rect2(662, 384, 48, 16)],
	["L122", Rect2(662, 432, 48, 16)],
	["L122", Rect2(662, 480, 48, 16)],
	["L122", Rect2(662, 528, 48, 16)],
	["L122", Rect2(950, 192, 48, 16)],
	["L122", Rect2(950, 240, 48, 16)],
	["L122", Rect2(950, 288, 48, 16)],
	["L122", Rect2(950, 336, 48, 16)],
	["L122", Rect2(950, 384, 48, 16)],
	["L122", Rect2(950, 432, 48, 16)],
	["L122", Rect2(950, 480, 48, 16)],
	["L122", Rect2(950, 528, 48, 16)],
	["L123", Rect2(0, 386, 84, 44)],
	["L123", Rect2(1192, 386, 86, 44)],
	["L123", Rect2(0, 482, 1280, 238)],
	["L124", Rect2(616, 0, 44, 430)],
	["L124", Rect2(280, 136, 284, 54)],
	["L124", Rect2(904, 144, 284, 46)],
	["L124", Rect2(568, 532, 92, 42)],
	["L124", Rect2(660, 532, 48, 42)],
	["L124", Rect2(40, 532, 44, 44)],
	["L124", Rect2(-574, 0, 574, 576)],
	["L124", Rect2(1280, 0, 580, 576)],
	["L124", Rect2(1196, 474, 36, 54)],
	["L125", Rect2(616, 96, 44, 94)],
	["L125", Rect2(568, 338, 92, 44)],
	["L125", Rect2(660, 338, 48, 44)],
	["L125", Rect2(616, 532, 44, 44)],
	["L125", Rect2(472, 484, 44, 42)],
	["L125", Rect2(760, 484, 44, 42)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L121", Rect2(1100, 96, 180, 286)],
	["L121", Rect2(2, 96, 182, 286)],
	["L121", Rect2(668, 96, 284, 46)],
	["L121", Rect2(618, 96, 48, 46)],
	["L121", Rect2(332, 96, 284, 46)],
	["L121", Rect2(1022, 482, 258, 92)],
	["L121", Rect2(2, 482, 278, 94)],
	["L122", Rect2(46, 484, 50, 90)],
	["L122", Rect2(1034, 144, 158, 16)],
	["L122", Rect2(748, 144, 256, 16)],
	["L122", Rect2(462, 144, 210, 16)],
	["L122", Rect2(172, 144, 256, 16)],
	["L122", Rect2(1146, 192, 48, 16)],
	["L122", Rect2(1146, 240, 48, 16)],
	["L122", Rect2(1146, 288, 48, 16)],
	["L122", Rect2(1146, 336, 48, 16)],
	["L122", Rect2(1146, 384, 48, 16)],
	["L122", Rect2(1146, 432, 48, 16)],
	["L122", Rect2(1146, 480, 48, 16)],
	["L122", Rect2(1146, 528, 48, 16)],
	["L122", Rect2(858, 192, 48, 16)],
	["L122", Rect2(858, 240, 48, 16)],
	["L122", Rect2(858, 288, 48, 16)],
	["L122", Rect2(858, 336, 48, 16)],
	["L122", Rect2(858, 384, 48, 16)],
	["L122", Rect2(858, 432, 48, 16)],
	["L122", Rect2(858, 480, 48, 16)],
	["L122", Rect2(858, 528, 48, 16)],
	["L122", Rect2(570, 192, 48, 16)],
	["L122", Rect2(570, 240, 48, 16)],
	["L122", Rect2(570, 288, 48, 16)],
	["L122", Rect2(570, 336, 48, 16)],
	["L122", Rect2(570, 384, 48, 16)],
	["L122", Rect2(570, 432, 48, 16)],
	["L122", Rect2(570, 480, 48, 16)],
	["L122", Rect2(570, 528, 48, 16)],
	["L122", Rect2(282, 192, 48, 16)],
	["L122", Rect2(282, 240, 48, 16)],
	["L122", Rect2(282, 288, 48, 16)],
	["L122", Rect2(282, 336, 48, 16)],
	["L122", Rect2(282, 384, 48, 16)],
	["L122", Rect2(282, 432, 48, 16)],
	["L122", Rect2(282, 480, 48, 16)],
	["L122", Rect2(282, 528, 48, 16)],
	["L123", Rect2(1196, 386, 84, 44)],
	["L123", Rect2(2, 386, 86, 44)],
	["L124", Rect2(620, 0, 44, 430)],
	["L124", Rect2(716, 136, 284, 54)],
	["L124", Rect2(92, 144, 284, 46)],
	["L124", Rect2(620, 532, 92, 42)],
	["L124", Rect2(572, 532, 48, 42)],
	["L124", Rect2(1196, 532, 44, 44)],
	["L124", Rect2(1280, 0, 574, 576)],
	["L124", Rect2(-580, 0, 580, 576)],
	["L124", Rect2(48, 474, 36, 54)],
	["L125", Rect2(620, 96, 44, 94)],
	["L125", Rect2(620, 338, 92, 44)],
	["L125", Rect2(572, 338, 48, 44)],
	["L125", Rect2(620, 532, 44, 44)],
	["L125", Rect2(764, 484, 44, 42)],
	["L125", Rect2(476, 484, 44, 42)],
]
# Door-base carve-out D25-14: the L125 door is embedded in its
# door block (base y142 < 174, frame top y88 < 90 keep-out).
# Exact door only, normal + mirror forms.
const D25_LEDGE_DOORS := [
	["L125", Vector2(638, 142)],
	["L125", Vector2(642, 142)],
]
# Door-block exemptions: the D25 door rects overlap their support
# by design. L124: the door rect IS the sliding door's rest rect;
# L125: the door is embedded in its door block (D25-14). L122 was
# listed here until the fix round (11 Dec 2026, D25-DATA-18): its
# door stood buried in the right block [1142,484,92,90] and was
# unreachable (the block face stops the hero 6 px short of the
# door rect); the block is now split -- solid [1184,484,50,90]
# plus a visual 6 px sliver [1142,484,6,90] -- leaving a 36 px
# door gap, so the door no longer overlaps any solid and needs no
# exemption. Exact (level, rect) pairs only.
const D25_DOOR_BLOCK_EXEMPT := [
	["L124", Rect2(1196, 474, 36, 54)],
	["L125", Rect2(616, 96, 44, 94)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L124", Rect2(48, 474, 36, 54)],
	["L125", Rect2(620, 96, 44, 94)],
]
# Spawn-inside: the L121 spawn (1165, 484) sits 2 px inside the
# bottom-right bar top (482) by spec (Godot floor snap handles
# it). Exact (level, rect) pair only, normal + mirror forms.
const D25_SPAWN_INSIDE_EXEMPT := [
	["L121", Rect2(1000, 482, 278, 94)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L121", Rect2(2, 482, 278, 94)],
]
# Rule 7 seating: the L122 S7 side teeth [936, 296, 24, 40] dir
# left mount on the col-7 face -- the nearest solid face is the
# col-7 walk band at x950, 10 px from the teeth's right edge
# (the bands are draw:false collision at the visual band's
# place). Accepted unseated by design. Exact pair only, normal
# + mirror forms. Mirrors tools/check_levels.py
# D25_TEETH_SEAT_EXEMPT.
const D25_TEETH_SEAT_EXEMPT := [
	["L122", Rect2(936, 296, 24, 40)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L122", Rect2(320, 296, 24, 40)],
]
# Side-frame rests: the L124 walls rest OUTSIDE the frame by
# design -- the left wall rest [-574, 0, 574, 576] (x < 0) and
# the right wall rest [1280, 0, 580, 576] (x+w = 1860 > 1280).
# They slide into the frame at runtime. Exact pairs only,
# normal + mirror forms. Mirrors tools/check_levels.py
# D25_SIDE_FRAME_RECTS.
const D25_SIDE_FRAME_RECTS := [
	["L124", Rect2(-574, 0, 574, 576)],
	["L124", Rect2(1280, 0, 580, 576)],
	# Mirror forms (nightmare) -- validate_level /
	# validate_visual_rules also run on the mirrored
	# dicts, so these lists carry both forms (the
	# checker never sees a mirrored dict, so its list
	# stays normal-only; D19 precedent).
	["L124", Rect2(1280, 0, 574, 576)],
	["L124", Rect2(-580, 0, 580, 576)],
]


# Door 9 D9-18(a)(b)(c) (29 Nov 2026): the three door rects that a
# solid platform overlaps by design -- L042's door is mounted ON
# the right wall (lower wall [1204,576,72,54], recheck fix 1:
# the F-4 step-in moved the notch down), L044's door is
# blocked by the top mass by 6 px ([4,8,1272,284], recheck fix 1:
# the F-6 top-mass extension), L045's door is
# blocked by the upper-right mass by 4 px ([816,292,460,44])
# (rev. 6, R3-3: the (e) exemption is REMOVED -- the pocket-span
# split raises the band top under the door to y388, so the
# checker's door rect no longer overlaps any band piece).
# Without this exemption validate_file rejects the whole file
# (load_levels returns zero levels -- the real game cannot load).
# Exact (level, rect) pairs only. Mirrors tools/check_levels.py
# D09_DOOR_BLOCK_EXEMPT -- the two must never drift.
const D09_DOOR_BLOCK_EXEMPT := [
	["L042", Rect2(1204, 576, 72, 54)],
	["L044", Rect2(4, 8, 1272, 284)],
	["L045", Rect2(816, 292, 460, 44)],
]
static func load_levels(path := "res://data/levels.json") -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"levels": [], "error": "levels file missing: " + path, "warnings": []}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"levels": [], "error": "levels.json is not a JSON object", "warnings": []}
	var tuning := TTuning.load_tuning()
	if tuning.is_empty():
		return {"levels": [], "error": "tuning.json missing or invalid", "warnings": []}
	# Count/id-set pin (fix cycle 2, 16 Dec 2026, skeptic LOW6):
	# the shipped files must hold exactly their level ids, in
	# order — an extra L166 or a missing L165 rejects the whole
	# file instead of silently loading 166/164 levels. Mirrors
	# the check_levels.py CLI pin; keep the two in step.
	var expect_ids: Array = []
	if path == "res://data/levels.json":
		expect_ids = _expected_ids("L", 165)
	elif path == "res://data/bonus_levels.json":
		expect_ids = _expected_ids("B", 5)
	var err := validate_file(parsed, tuning, expect_ids)
	if err != "":
		return {"levels": [], "error": err, "warnings": []}
	# Warn-and-load visual rules (7-8): warnings never block loading.
	var warnings: Array[String] = []
	for lv in parsed["levels"]:
		for w in validate_visual_rules(lv, tuning):
			push_warning(w)
			warnings.append(w)
	return {"levels": parsed["levels"], "error": "", "warnings": warnings}


static func _expected_ids(prefix: String, total: int) -> Array:
	var out: Array = []
	for i in range(1, total + 1):
		out.append(prefix + "%03d" % i)
	return out


# expect_ids (optional): exact ordered id set the file must hold
# (count pin, LOW6). Empty = no pin (fixtures/subsets); load_levels
# pins the two shipped files.
static func validate_file(data: Dictionary, tuning: Dictionary,
		expect_ids: Array = []) -> String:
	if int(data.get("schema_version", -1)) != SCHEMA_VERSION:
		return "schema_version must be %d" % SCHEMA_VERSION
	if int(data.get("tuning_version", -1)) != int(tuning.get("tuning_version", -2)):
		return "tuning_version mismatch with tuning.json"
	var levels: Variant = data.get("levels", null)
	if typeof(levels) != TYPE_ARRAY or (levels as Array).is_empty():
		return "levels must be a non-empty array"
	if not expect_ids.is_empty():
		var got: Array = []
		for lv in levels:
			got.append(str(lv.get("id", "")) if lv is Dictionary else "?")
		if got != expect_ids:
			var first_diff := "count differs"
			for i in range(mini(got.size(), expect_ids.size())):
				if got[i] != expect_ids[i]:
					first_diff = "first diff at index %d: got %s, want %s" \
						% [i, got[i], expect_ids[i]]
					break
			return "level id set mismatch (count pin): expected %d levels %s..%s in order, got %d (%s)" \
				% [expect_ids.size(), expect_ids[0],
					expect_ids[expect_ids.size() - 1], got.size(), first_diff]
	var seen := {}
	var idx := 0
	for lv in levels:
		if typeof(lv) != TYPE_DICTIONARY:
			return "levels[%d] is not an object" % idx
		var id := str(lv.get("id", ""))
		if id == "":
			return "levels[%d] missing id" % idx
		if seen.has(id):
			return "duplicate level id " + id
		seen[id] = true
		var err := validate_level(lv, idx, tuning)
		if err != "":
			return "level %s: %s" % [id, err]
		idx += 1
	return ""


# Door 8 D8-5 helper (29 Nov 2026): True iff (lv_id, r) is one of the
# exact D08 wall-minimum rects. Mirrors tools/check_levels.py
# D08_WALL_MIN_RECTS -- the two must never drift.
static func _d08_wall_min_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D08_WALL_MIN_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 9 D9-5 helper (29 Nov 2026): True iff (lv_id, r) is one of the
# exact D09 wall-minimum / scale-pad rects. Mirrors
# tools/check_levels.py D09_WALL_MIN_RECTS -- the two must never drift.
static func _d09_wall_min_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D09_WALL_MIN_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 10 D10-9 helper (30 Nov 2026): True iff (lv_id, r) is the exact
# L049 right-wall rect. Mirrors tools/check_levels.py
# D10_WALL_MIN_RECTS -- the two must never drift.
static func _d10_wall_min_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D10_WALL_MIN_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 11 D11 helpers (30 Nov 2026): bounds / saw-radius / rule-7
# carve-outs. Mirrors tools/check_levels.py D11_* -- the two must
# never drift.
static func _d11_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D11_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 12 D12 helper (01 Dec 2026): True iff (lv_id, r) is one of
# the exact D12 w<48 rects (C5). Mirrors tools/check_levels.py
# D12_BOUNDS_EXEMPT_RECTS -- the two must never drift.
static func _d12_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D12_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 13 D13 helper (01 Dec 2026): True iff (lv_id, r) is one of
# the exact D13 w<48 rects (D13-5). Mirrors tools/check_levels.py
# D13_BOUNDS_EXEMPT_RECTS -- the two must never drift.
static func _d13_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D13_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 13 D13 helper (01 Dec 2026): True iff (lv_id, r) is one of
# the exact D13 rule-7 grounding seeds (D13-6). Mirrors
# tools/check_levels.py D13_GROUNDING_SEED_RECTS -- the two must
# never drift.
static func _d13_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D13_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 14 D14 helper (01 Dec 2026): True iff (lv_id, r) is one of
# the exact D14 w<48 rects (D14-5). Mirrors tools/check_levels.py
# D14_BOUNDS_EXEMPT_RECTS -- the two must never drift.
static func _d14_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D14_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 14 fix-round 1 helper (01 Dec 2026): True iff (lv_id, r) is
# one of the exact D14 below-frame rest rects (the L067 pistons /
# platR2, whose bodies legitimately extend below the 720 frame).
# Mirrors tools/check_levels.py D14_BELOW_FRAME_RECTS -- the two
# must never drift.
static func _d14_below_frame(lv_id: String, r: Rect2) -> bool:
	for pair in D14_BELOW_FRAME_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 19 rev. 3.5 D19-10 helper (04 Dec 2026): True iff
# (lv_id, r) is one of the exact D19 below-frame rest rects
# (L094 lift 5, whose 480-tall body legitimately extends below
# the 720 frame at rest). Mirrors tools/check_levels.py
# D19_BELOW_FRAME_RECTS -- the two must never drift.
static func _d19_below_frame(lv_id: String, r: Rect2) -> bool:
	for pair in D19_BELOW_FRAME_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 14 fix-round 1 helper (01 Dec 2026, V-1): True iff (lv_id,
# r) is one of the exact D14 moving-end rects that legitimately
# leave the frame (L070 Bar C, slides fully off the left edge).
# Runtime validator only -- the checker does not bounds-check
# moving ends, so there is no check_levels.py mirror.
static func _d14_moving_end_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D14_MOVING_END_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 14 D14 helper (01 Dec 2026): True iff (lv_id, r) is one of
# the exact D14 rule-7 grounding seeds (D14-5). Mirrors
# tools/check_levels.py D14_GROUNDING_SEED_RECTS -- the two must
# never drift.
static func _d14_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D14_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Max allowed saw radius for an exact (level, saw centre) pair
# (C1); SAW_R_MAX (40) everywhere else.
# Door 14 D14-1 (01 Dec 2026): also consults D14_SAW_R_MAX (the
# L068 corridor saw, r46). Mirrors tools/check_levels.py
# D11_SAW_R_MAX / D14_SAW_R_MAX.
static func _d11_saw_max_r(lv_id: String, cx: float, cy: float) -> float:
	for row in D11_SAW_R_MAX:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return float(row[3])
	for row in D14_SAW_R_MAX:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return float(row[3])
	return SAW_R_MAX


# True iff the saw at (lv_id, cx, cy) is a rule-7-suspended
# rideable saw (C2: L055 E1/E2).
static func _d11_rule7_suspended(lv_id: String, cx: float, cy: float) -> bool:
	for row in D11_RULE7_SUSPENDED_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# Door 14 D14 helper (01 Dec 2026): True iff the saw at
# (lv_id, cx, cy) is a rule-7-suspended burst saw (D14-2: the
# L067 B saws float 14 px above P1's top, burst-gated, never
# seated). Mirrors tools/check_levels.py
# D14_RULE7_SUSPENDED_SAWS -- the two must never drift.
static func _d14_rule7_suspended(lv_id: String, cx: float, cy: float) -> bool:
	for row in D14_RULE7_SUSPENDED_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# True iff the saw at (lv_id, cx, cy) is a D11 patrol saw exempt
# from the door safe zone (its patrol reaches the zone only at the
# far end; the door is enterable during the left phase).
static func _d11_door_zone_saw(lv_id: String, cx: float, cy: float) -> bool:
	for row in D11_DOOR_ZONE_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# Door 14 D14 helper (01 Dec 2026): True iff the saw at
# (lv_id, cx, cy) is the D-disc door guardian (D14-3: the L069
# disc IS the door guardian; the door is enterable only while the
# disc is small). Mirrors tools/check_levels.py
# D14_DOOR_ZONE_SAWS -- the two must never drift.
static func _d14_door_zone_saw(lv_id: String, cx: float, cy: float) -> bool:
	for row in D14_DOOR_ZONE_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# Door 15 D15 helper (02 Dec 2026): True iff (lv_id, r) is one of
# the exact D15 w<48 / h<16 rects (D15-R2). Mirrors
# tools/check_levels.py D15_BOUNDS_EXEMPT_RECTS -- the two must
# never drift.
static func _d15_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D15_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 15 D15 helper (02 Dec 2026): True iff (lv_id, r) is one of
# the exact D15 keep-out rects (D15-R8). Mirrors
# tools/check_levels.py D15_KEEPOUT_PLATFORM_RECTS -- the two
# must never drift.
static func _d15_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D15_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 15 D15 helper (02 Dec 2026): True iff (lv_id, r) is one of
# the exact D15 rule-7 grounding seeds (D15-R7). Mirrors
# tools/check_levels.py D15_GROUNDING_SEED_RECTS -- the two must
# never drift.
static func _d15_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D15_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Min allowed saw radius for an exact (level, saw centre) pair
# (D15-4: the five L072 saws, r16); SAW_R_MIN (18) everywhere
# else. Mirrors tools/check_levels.py D15_SAW_R_MIN.
static func _d15_saw_min_r(lv_id: String, cx: float, cy: float) -> float:
	for row in D15_SAW_R_MIN:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return float(row[3])
	return SAW_R_MIN


# Door 15 D15 helper (02 Dec 2026): True iff the saw at
# (lv_id, cx, cy) is a rule-7-suspended fall-zone saw (D15-R7:
# the five L072 discs float in the open fall zone, nearest solid
# 74 px). Mirrors tools/check_levels.py
# D15_RULE7_SUSPENDED_SAWS -- the two must never drift.
static func _d15_rule7_suspended(lv_id: String, cx: float, cy: float) -> bool:
	for row in D15_RULE7_SUSPENDED_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# Door 15 D15 helper (02 Dec 2026): True iff the spikes rect at
# (lv_id, r) is the D15-A3 timing-aware door-zone rect (the L071
# crossbar spikes, DOWN at rest; the door slides away before they
# pop). Mirrors tools/check_levels.py D15_DOOR_ZONE_SPIKES.
static func _d15_door_zone_spikes(lv_id: String, r: Rect2) -> bool:
	for pair in D15_DOOR_ZONE_SPIKES:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 16 D16 helper (02 Dec 2026): True iff (lv_id, r) is one of
# the exact D16 w<48 / h<16 rects (D16-1). Mirrors
# tools/check_levels.py D16_BOUNDS_EXEMPT_RECTS -- the two must
# never drift.
static func _d16_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D16_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 16 D16 helper (02 Dec 2026): True iff (lv_id, r) is one of
# the exact D16 keep-out rects. Mirrors tools/check_levels.py
# D16_KEEPOUT_PLATFORM_RECTS -- the two must never drift.
static func _d16_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D16_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 16 D16 helper (02 Dec 2026): True iff (lv_id, r) is one of
# the exact D16 rule-7 grounding seeds. Mirrors
# tools/check_levels.py D16_GROUNDING_SEED_RECTS -- the two must
# never drift.
static func _d16_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D16_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Max allowed saw radius for an exact (level, saw centre) pair
# (D16-7: the two L079 gate saws, r50); SAW_R_MAX (40) everywhere
# else. Mirrors tools/check_levels.py D16_SAW_R_MAX.
static func _d16_saw_max_r(lv_id: String, cx: float, cy: float) -> float:
	for row in D16_SAW_R_MAX:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return float(row[3])
	return SAW_R_MAX


# Door 16 D16-7 helper (02 Dec 2026): True iff the saw at
# (lv_id, cx, cy) is one of the two L079 gate saws -- hidden at
# load, appearing only in the reveal, so time-gated OUT of the
# door safe zone. Mirrors tools/check_levels.py
# D16_DOOR_ZONE_SAWS -- the two must never drift.
static func _d16_door_zone_saw(lv_id: String, cx: float, cy: float) -> bool:
	for row in D16_DOOR_ZONE_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# Door 16 D16-7 helper (02 Dec 2026): same pair, time-gated OUT
# of the spawn safe zone. Mirrors tools/check_levels.py
# D16_SPAWN_ZONE_SAWS -- the two must never drift.
static func _d16_spawn_zone_saw(lv_id: String, cx: float, cy: float) -> bool:
	for row in D16_SPAWN_ZONE_SAWS:
		if lv_id == str(row[0]) and cx == float(row[1]) and cy == float(row[2]):
			return true
	return false


# Door 17 D17 helper (03 Dec 2026): True iff (lv_id, r) is one of
# the exact D17 w<48 / h<16 rects (D17-1). Mirrors
# tools/check_levels.py D17_BOUNDS_EXEMPT_RECTS -- the two must
# never drift.
static func _d17_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D17_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 17 D17 helper (03 Dec 2026): True iff (lv_id, r) is one of
# the exact D17 keep-out rects. Mirrors tools/check_levels.py
# D17_KEEPOUT_PLATFORM_RECTS -- the two must never drift.
static func _d17_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D17_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 17 D17 helper (03 Dec 2026): True iff (lv_id, r) is one of
# the exact D17 rule-7 grounding seeds. Mirrors
# tools/check_levels.py D17_GROUNDING_SEED_RECTS -- the two must
# never drift.
static func _d17_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D17_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 17 D17-B1 helper (03 Dec 2026): True iff (lv_id, r) is the
# L082 giant disc's data rect. Mirrors tools/check_levels.py
# D17_BALL_BOUNDS_EXEMPT -- the two must never drift.
static func _d17_ball_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D17_BALL_BOUNDS_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 17 D17-2 helper (03 Dec 2026): True iff (lv_id, r) is the
# L084 third spike. Mirrors tools/check_levels.py
# D17_DOOR_ZONE_SPIKES -- the two must never drift.
static func _d17_door_zone_spikes(lv_id: String, r: Rect2) -> bool:
	for pair in D17_DOOR_ZONE_SPIKES:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 18 D18 helpers (03 Dec 2026): True iff (lv_id, r) is one of
# the exact D18 rects. Mirrors tools/check_levels.py D18_* -- the
# two must never drift.
static func _d18_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D18_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D18_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D18_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_saw_column_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D18_SAW_COLUMN_BOUNDS_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_teeth_rect(lv_id: String, r: Rect2) -> bool:
	for pair in D18_TEETH_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_door_zone_saw(lv_id: String, r: Rect2) -> bool:
	for pair in D18_DOOR_ZONE_SAWS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D18_DOOR_BLOCK_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d18_cap_spawn(x: float, y: float) -> bool:
	for pair in D18_CAP_SPAWN:
		if x == float(pair[0]) and y == float(pair[1]):
			return true
	return false


# Door 19 D19 helpers (04 Dec 2026): True iff (lv_id, r) is one of
# the exact D19 rects. Mirrors tools/check_levels.py D19_* -- the
# two must never drift.
static func _d19_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D19_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d19_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D19_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d19_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D19_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d19_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D19_DOOR_BLOCK_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false

# Door 20 D20 helpers (05 Dec 2026): True iff (lv_id, r) is one of
# the exact D20 rects. Mirrors tools/check_levels.py D20_* -- the
# two must never drift.
static func _d20_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D20_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d20_above_frame(lv_id: String, r: Rect2) -> bool:
	for pair in D20_ABOVE_FRAME_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d20_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D20_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d20_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D20_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d20_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D20_DOOR_BLOCK_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 21 D21 helpers (06 Dec 2026): True iff (lv_id, r) is one of
# the exact D21 rects. Mirrors tools/check_levels.py D21_* -- the
# two must never drift.
static func _d21_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D21_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d21_below_frame(lv_id: String, r: Rect2) -> bool:
	for pair in D21_BELOW_FRAME_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d21_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D21_KEEPOUT_PLATFORM_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d21_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D21_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d21_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D21_DOOR_BLOCK_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 22 (09 Dec 2026, DESIGN-SPEC rev. 4 section 7): the
# Bomb-door carve-outs. Mirrors tools/check_levels.py
# D22_BOUNDS_EXEMPT_RECTS / D22_KEEPOUT_PLATFORM_RECTS /
# D22_GROUNDING_SEED_RECTS / D22_DOOR_BLOCK_EXEMPT -- the two
# must never drift.
static func _d22_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D22_BOUNDS_EXEMPT_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d22_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D22_KEEPOUT_PLATFORM_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d22_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for e in D22_GROUNDING_SEED_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d22_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D22_DOOR_BLOCK_EXEMPT:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


# Door 23 (10 Dec 2026, DESIGN-SPEC rev. 3 section 7): the
# Bullets-door carve-outs. Mirrors tools/check_levels.py
# D23_BOUNDS_EXEMPT_RECTS / D23_KEEPOUT_PLATFORM_RECTS /
# D23_GROUNDING_SEED_RECTS / D23_DOOR_BLOCK_EXEMPT -- the two
# must never drift.
static func _d23_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D23_BOUNDS_EXEMPT_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d23_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D23_KEEPOUT_PLATFORM_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d23_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for e in D23_GROUNDING_SEED_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d23_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D23_DOOR_BLOCK_EXEMPT:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


# D24_BOUNDS_EXEMPT_RECTS / D24_KEEPOUT_PLATFORM_RECTS /
# D24_GROUNDING_SEED_RECTS / D24_DOOR_BLOCK_EXEMPT -- the two
# must never drift (tools/check_levels.py D24_*).
static func _d24_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D24_BOUNDS_EXEMPT_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d24_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D24_KEEPOUT_PLATFORM_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d24_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for e in D24_GROUNDING_SEED_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d24_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D24_DOOR_BLOCK_EXEMPT:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


# D25_BOUNDS_EXEMPT_RECTS / D25_KEEPOUT_PLATFORM_RECTS /
# D25_GROUNDING_SEED_RECTS / D25_DOOR_BLOCK_EXEMPT /
# D25_SPAWN_INSIDE_EXEMPT / D25_TEETH_SEAT_EXEMPT /
# D25_SIDE_FRAME_RECTS -- the two must never drift
# (tools/check_levels.py D25_*).
static func _d25_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D25_BOUNDS_EXEMPT_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d25_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D25_KEEPOUT_PLATFORM_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d25_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D25_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d25_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D25_DOOR_BLOCK_EXEMPT:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


# D26_BOUNDS_EXEMPT_RECTS / D26_DOOR_BLOCK_EXEMPT -- the two must
# never drift (tools/check_levels.py D26_*).
static func _d26_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D26_BOUNDS_EXEMPT_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d26_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D26_DOOR_BLOCK_EXEMPT:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d27_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D27_DOOR_BLOCK_EXEMPT:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


# D27_BOUNDS_EXEMPT_RECTS / D27_GROUNDING_SEED_RECTS -- the two must
# never drift (tools/check_levels.py D27_*).
static func _d27_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D27_BOUNDS_EXEMPT_RECTS:
		if str(e[0]) == lv_id and (e[1] as Rect2) == r:
			return true
	return false


static func _d27_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for pair in D27_GROUNDING_SEED_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d28_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D28_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d28_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D28_KEEPOUT_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d28_grounding_seed(lv_id: String, r: Rect2) -> bool:
	for e in D28_GROUNDING_SEED_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d28_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D28_DOOR_BLOCK_EXEMPT:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d29_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D29_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d29_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D29_KEEPOUT_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d32_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D32_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d32_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D32_KEEPOUT_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d33_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D33_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d33_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D33_KEEPOUT_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d31_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D31_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d30_bounds_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D30_BOUNDS_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d30_keepout_exempt(lv_id: String, r: Rect2) -> bool:
	for e in D30_KEEPOUT_EXEMPT_RECTS:
		if lv_id == str(e[0]) and r == (e[1] as Rect2):
			return true
	return false


static func _d25_spawn_inside_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D25_SPAWN_INSIDE_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d27_spawn_inside_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D27_SPAWN_INSIDE_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d25_side_frame(lv_id: String, r: Rect2) -> bool:
	for pair in D25_SIDE_FRAME_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d21_spawn_inside_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D21_SPAWN_INSIDE_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d24_spawn_inside_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D24_SPAWN_INSIDE_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


static func _d21_teeth_seat_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D21_TEETH_SEAT_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false



# Max radius a saw ever reaches: the base `r`, or the largest value
# in any radius_keys list it carries. Used by rule 7 (touch) and
# rule 8 (keep-out) so the envelope, not the rest radius, is
# checked. Mirrors tools/check_levels.py saw_max_radius.
static func _saw_max_radius(h: Dictionary) -> float:
	var m := float(h.get("r", 0))
	for key in ["radius_keys", "radius_keys_opening", "radius_keys_crossing"]:
		if not h.has(key):
			continue
		var keys: Array = h[key]
		for k in keys:
			if typeof(k) == TYPE_DICTIONARY:
				m = maxf(m, float((k as Dictionary).get("r", 0)))
	# Door 14 D14-3 (01 Dec 2026): a pulse saw reaches `r_max`
	# (the L069 D disc grows to r196). Mirrors
	# tools/check_levels.py saw_max_radius.
	if h.has("pulse") and typeof(h["pulse"]) == TYPE_DICTIONARY:
		m = maxf(m, float((h["pulse"] as Dictionary).get("r_max", 0)))
	return m


# Door 9 D9-5 helper (29 Nov 2026): True iff (lv_id, r) is one of the
# two 10 px tall C floating-block stems (rev. 7, R4-5). Mirrors
# tools/check_levels.py D09_STEM_H8_RECTS -- the two must never drift.
static func _d09_stem_h8_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D09_STEM_H8_RECTS:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false


# Door 9 D9-18 helper (29 Nov 2026): True iff (lv_id, r) is one of
# the three door-block-exempt solids (D9-18(a)(b)(c)). Mirrors
# tools/check_levels.py D09_DOOR_BLOCK_EXEMPT -- the two must never
# drift.
static func _d09_door_block_exempt(lv_id: String, r: Rect2) -> bool:
	for pair in D09_DOOR_BLOCK_EXEMPT:
		if lv_id == str(pair[0]) and r == (pair[1] as Rect2):
			return true
	return false
# strips on L010 (exact rect AND exact measured on_time: L 0.5 s,
# M 0.7 s). R's 1.0 s passes the 0.90 s floor -- NO exemption for R.
# Mirrors tools/check_levels.py _l010_on_time_exempt.
static func _l010_on_time_exempt(lv_id: String, h: Dictionary) -> bool:
	if lv_id != "L010":
		return false
	var r := Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"]))
	var ot := float(h.get("on_time", -1.0))
	return (r == L010_STRIP_L_RECT and ot == 0.5) \
		or (r == L010_STRIP_M_RECT and ot == 0.7)


# Polish carve-out P-D2-10 (27 Nov 2026): True iff h is the L008 R1
# pop-up (exact rect AND exact measured on_time 0.3 s). R1 is the
# official Mission 2 Stage D right pop-up, period 2.3 s, first pop
# t87.6 in the video. Scoped to that ONE rect on L008 only.
# Mirrors tools/check_levels.py _l008_r1_on_time_exempt.
static func _l008_on_time_exempt(lv_id: String, h: Dictionary) -> bool:
	if lv_id != "L008":
		return false
	var r := Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"]))
	var ot := float(h.get("on_time", -1.0))
	return r == L008_R1_RECT and ot == 0.3


# Door 21 D21-16 (06 Dec 2026): True iff h is one of the two L101
# hidden pop-up spikes (exact rect AND exact on_time 0.4 s normal /
# 0.32 s nightmare). Mirrors tools/check_levels.py
# _d21_on_time_exempt.
static func _d21_on_time_exempt(lv_id: String, h: Dictionary) -> bool:
	if lv_id != "L101":
		return false
	var r := Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"]))
	var ot := float(h.get("on_time", -1.0))
	# Mirrored rects (NM): x432 -> 824, x528 -> 728 (x' = 1280-x-w).
	# on_time compared with is_equal_approx: 0.4*0.8 in float is
	# 0.32000000000000006, which != literal 0.32 under ==.
	return (r == Rect2(432, 128, 24, 14) and (is_equal_approx(ot, 0.4) or is_equal_approx(ot, 0.32))) \
		or (r == Rect2(528, 128, 24, 14) and (is_equal_approx(ot, 0.4) or is_equal_approx(ot, 0.32))) \
		or (r == Rect2(824, 128, 24, 14) and is_equal_approx(ot, 0.32)) \
		or (r == Rect2(728, 128, 24, 14) and is_equal_approx(ot, 0.32))


# Rule (e) exception, v1.0.9 Lane C3 — mirrors
# tools/check_levels.py no_hazard_kind_exception exactly (the two
# must never drift), EXTENDED by Lane F to D36: doors whose mechanic
# set holds no hazard kind (MAPPING-V109.md §4: D06 {dashed},
# D15 {dashed, moving}, D20 {moving, tilting}, D36 {dashed, falling})
# may have zero hazards iff the level holds >= 3 platforms of its
# door's mechanic kinds. Valid only while these doors' sets stay
# hazard-free (MAPPING-AMENDMENTS.md A3).
static func _no_hazard_kind_exception(lv: Dictionary) -> bool:
	var varn := str(lv.get("variation", ""))
	# Door 2 user decision B9(a), 25 Nov 2026, RESCINDED for D02S5V1
	# by the user's F-AUDIT-3 decision of 26 Nov 2026 (01:45 PKT,
	# Q1-Q3: ALL THREE strips approved): the official Mission 2 Stage E
	# (variation D02S5V1, level L010) DOES have repeating periodic
	# pop-up spike strips -- L [144,420,93,14] (5 teeth, on_time
	# 0.5 s), M [530,420,187,14] (10 teeth, on_time 0.7 s),
	# R [914,420,284,14] (15 teeth, on_time 1.0 s), all period 5.4 s,
	# seated on the walk-bar top y434, tips y420. The earlier
	# "one-shot triggered strip [140,420,100,14], trigger_x ~800"
	# record is refuted: the strips are repeating, and trigger_x ~800
	# is refuted (the winning run crosses 800 with no pop). L010 now
	# carries the three strips, so D02S5V1 is removed from this
	# exception; any other level with empty hazards fails exactly as
	# before. Mirrors tools/check_levels.py NO_HAZARD_VARIATIONS --
	# the two must never drift.
	# Door 3 user decision D7-3(a), 25 Nov 2026 (D7-1(d): five levels):
	# D03S1V1-D03S5V1 (L011-L015) carry no hazards -- the official
	# Mission 3 has NO spikes on any stage (DESIGN-SPEC §1.3). Scoped
	# to these FIVE variation ids only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Doors 1-3 polish, P-D1-2 (27 Nov 2026): D01S4V1/D01S5V1
	# (L004/L005) carry no hazards -- the official Mission 1 stages
	# D/E have no spikes (the spike_left hazards were deleted from
	# the data). Scoped to these TWO variation ids only. Mirrors
	# tools/check_levels.py NO_HAZARD_VARIATIONS -- the two must
	# never drift.
	# Door 4 user decision D7-3, 27 Nov 2026 (D7-1(d): five levels):
	# D04S1V1-D04S5V1 (L016-L020) carry no hazards -- the official
	# Mission 4 has NO spikes on any stage (DESIGN-SPEC §1.3).
	# Scoped to these FIVE variation ids only. Mirrors
	# tools/check_levels.py NO_HAZARD_VARIATIONS -- the two must
	# never drift.
	# Door 5 user decision D7-6, 27 Nov 2026 (D7-1(d): two levels):
	# D05S1V1 (L021) and D05S5V1 (L025) carry no hazards -- the
	# official Mission 5 stages A and E have NO spikes (dark-red scan
	# over all 1109 10fps frames finds no spike cluster in normal
	# play; DESIGN-SPEC §1.3). Scoped to these TWO variation ids only.
	# Mirrors tools/check_levels.py NO_HAZARD_VARIATIONS -- the two
	# must never drift.
	# Door 6 decision D7-D6, 28 Nov 2026: D06S1V1 (L026), D06S2V1
	# (L027) and D06S3V1 (L028) carry no hazards -- the official
	# Mission 6 stages A, B and C have NO spikes (DESIGN-SPEC §1.3);
	# A/B/C hold only `moving` platforms, so the D06S kind exception
	# ({dashed}, >= 3) does not cover them. Scoped to these THREE
	# variation ids only; D/E pass via the kind exception (>= 3
	# dashed each). Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift. The D06S
	# kind entry is deliberately NOT widened (D7-D6).
	# Door 7 D7-7 (28 Nov 2026): D07S4V1 (L034) and D07S5V1 (L035)
	# carry no hazards -- the official Mission 7 stages D and E
	# have NO spikes (DESIGN-SPEC §1.3). Scoped to these TWO
	# variation ids only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Door 8 D8-2 (29 Nov 2026): D08S2V1 (L037), D08S3V1 (L038),
	# D08S4V1 (L039) and D08S5V1 (L040) carry no hazards -- the
	# hazard is the open pit (B, E), the fatal top shaft (C), or the
	# collapsing floor (D), not spikes. Scoped to these FOUR
	# variation ids only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Door 9 D9-2 (29 Nov 2026): D09S4V1 (L044) and D09S5V1 (L045)
	# carry no hazards -- the hazard is the open void (D) or the
	# shaft/fall (E), not spikes. Scoped to these TWO variation ids
	# only. Mirrors tools/check_levels.py NO_HAZARD_VARIATIONS --
	# the two must never drift.
	# Door 10 D10-5 (30 Nov 2026): D10S4V1 (L049) carries no hazards
	# -- the hazard is the open shaft void (a missed landing is a
	# death), not spikes. Scoped to this ONE variation id only.
	# Mirrors tools/check_levels.py NO_HAZARD_VARIATIONS -- the two
	# must never drift.
	# Door 12 D12 C4 (01 Dec 2026): D12S1V1 (L056), D12S2V1 (L057)
	# and D12S5V1 (L060) carry no hazards -- the official stages
	# A/B/E have NO spikes/saws (the hazards are the void, the
	# timed traps, and the wall maze). Scoped to these THREE
	# variation ids only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Door 13 D13-9 (01 Dec 2026): D13S1V1 (L061), D13S2V1 (L062)
	# and D13S3V1 (L063) carry no hazards -- the official stages
	# A/B/C have NO spikes/saws (the hazard is the falling platform
	# in A, the pillars/bars in B/C). Scoped to these THREE
	# variation ids only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Door 14 D14-9 (01 Dec 2026): D14S5V1 (L070) carries no
	# hazards -- the official Stage E is a pure movement/puzzle
	# stage (the hazard is the void + the sinking staircase).
	# Scoped to this ONE variation id only. Mirrors
	# tools/check_levels.py NO_HAZARD_VARIATIONS -- the two must
	# never drift.
	# Door 16 D16-13 (02 Dec 2026): D16S2V1 (L077) and D16S3V1
	# (L078) carry no hazards -- the hazard is the pistons (B) or
	# the gap / elevator / warp (C), not spikes. Scoped to these
	# TWO variation ids only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Door 18 D18-4 (03 Dec 2026): D18S2V1 (L087) and D18S3V1
	# (L088) carry no hazards -- the hazard is the pit fall (B)
	# or the open pit + crumble (C), not spikes (the D07 L034/L035
	# precedent). Scoped to these TWO variation ids only. Mirrors
	# tools/check_levels.py NO_HAZARD_VARIATIONS -- the two must
	# never drift.
	# Door 19 D19-4 (04 Dec 2026): D19S2V1 (L092), D19S3V1 (L093),
	# D19S4V1 (L094) and D19S5V1 (L095) carry no hazards -- the
	# hazard is the piston ride (B), the popups (C), the lift
	# ride (D) or the lift ride (E), not spikes (the D07
	# L034/L035 precedent). Scoped to these FOUR variation ids
	# only. Mirrors tools/check_levels.py NO_HAZARD_VARIATIONS --
	# the two must never drift.
	# Door 24 decision D24 (10 Dec 2026): D24S2V1 (L117) carries
	# no hazards -- the official Stage B is a pure climb (the
	# pyramid is the challenge, not spikes). Scoped to this ONE
	# variation id only. Mirrors tools/check_levels.py
	# NO_HAZARD_VARIATIONS -- the two must never drift.
	# Door 25 decision D25 (11 Dec 2026): D25S3V1 (L123, the pit
	# is a platform kind), D25S4V1 (L124, walls / door / pit are
	# platform kinds) and D25S5V1 (L125, block / square are
	# platform kinds) carry no hazards -- their lethality is the
	# pit fall / wall crush / timed square, not spikes. Scoped to
	# these THREE variation ids only. Mirrors
	# tools/check_levels.py NO_HAZARD_VARIATIONS -- the two must
	# never drift.
	if varn in ["D01S4V1", "D01S5V1", "D03S1V1", "D03S2V1", "D03S3V1", "D03S4V1", "D03S5V1", "D04S1V1", "D04S2V1", "D04S3V1", "D04S4V1", "D04S5V1", "D05S1V1", "D05S5V1", "D06S1V1", "D06S2V1", "D06S3V1", "D07S4V1", "D07S5V1", "D08S2V1", "D08S3V1", "D08S4V1", "D08S5V1", "D09S4V1", "D09S5V1", "D10S4V1", "D12S1V1", "D12S2V1", "D12S5V1", "D13S1V1", "D13S2V1", "D13S3V1", "D14S5V1", "D16S2V1", "D16S3V1", "D18S2V1", "D18S3V1", "D19S2V1", "D19S3V1", "D19S4V1", "D19S5V1", "D20S1V1", "D20S2V1", "D20S3V1", "D20S4V1", "D20S5V1", "D21S5V1", "D24S2V1", "D25S3V1", "D25S4V1", "D25S5V1", "D32S1V1", "D32S2V1", "D32S3V1", "D32S4V1", "D33S1V1", "D33S2V1", "D33S3V1", "D33S4V1"]:
		return true
	var kinds: Array = []
	if varn.begins_with("D06S"):
		kinds = ["dashed"]
	elif varn.begins_with("D15S"):
		kinds = ["dashed", "moving"]
	elif varn.begins_with("D20S"):
		# Door 20 decision D20 (05 Dec 2026): the five lever
		# kinds are the hazard (the slab crush / the rotor
		# ride / the square ride / the bridge ride / the swing
		# ride), not spikes. Mirrors tools/check_levels.py
		# NO_HAZARD_KIND_DOORS -- the two must never drift.
		kinds = ["lever_slab", "lever_rotor", "lever_square", "lever_bridge", "lever_swing"]
	elif varn.begins_with("D21S"):
		# Door 21 decision D21 (06 Dec 2026): the six Soko kinds
		# are the hazard (the box steps / the disc ride / the
		# sweep rise / the lift ride / the panel reveal / the
		# shaft climb), not spikes. L103 passes via this kind
		# route (8 sweeps + 1 box >= 3); L105 passes via the
		# variation list (D21-12, one lift only). Mirrors
		# tools/check_levels.py NO_HAZARD_KIND_DOORS -- the two
		# must never drift.
		kinds = ["soko_box", "soko_disc", "soko_sweep", "soko_lift", "reveal_panel", "climb_shaft"]
	elif varn.begins_with("D36S"):
		kinds = ["dashed", "falling"]
	else:
		return false
	var n := 0
	for p in lv.get("platforms", []):
		if typeof(p) == TYPE_DICTIONARY and kinds.has(str(p.get("kind", ""))):
			n += 1
	return n >= 3


# Door 10 (30 Nov 2026): `door_motion` validation -- the moving-door
# record on L046-L050 (DESIGN-SPEC rev. 3.1 §6). Mirrors
# tools/check_levels.py _check_door_motion -- the two must never
# drift. Speeds are px/s in 720-space; cx values are 720-space
# door-centre x; times are seconds. Model values (spec §8) are
# validated exactly like measured ones -- the distinction lives in
# the spec, not in the data.
static func _validate_door_motion(lv: Dictionary) -> String:
	var where := "door_motion"
	if str(lv.get("id", "")) not in ["L046", "L047", "L048", "L049", "L050", "L056", "L057", "L058", "L059", "L081", "L084", "L089", "L136", "L138", "L139", "L140"]:
		return "'door_motion' is scoped to L046-L050 + L056-L059 + L081/L084/L089 + L136/L138/L139/L140 only"
	var dm: Variant = lv.get("door_motion")
	if typeof(dm) != TYPE_DICTIONARY:
		return where + " must be an object"
	var kind := str(dm.get("kind", ""))
	if not ["flee", "train", "slide", "roam", "rise", "slide_crossing", "flee_slide", "flee_teleport", "travel_sine", "slide_in", "swap", "reveal_descend"].has(kind):
		return where + ": unknown kind '" + kind + "' (hard error)"
	# Door 12 D12 C10 (01 Dec 2026): the D10 kinds stay scoped to
	# L046-L050 and the D12 kinds to L056-L059 -- a kind on the
	# wrong door is a hard error, so neither contract can be
	# silently redefined by data accident.
	if ["flee", "train", "slide", "roam"].has(kind) \
			and str(lv.get("id", "")) not in ["L046", "L047", "L048", "L049", "L050"]:
		return where + ": kind '" + kind + "' is scoped to L046-L050 only"
	if ["rise", "slide_crossing", "flee_slide"].has(kind) \
			and str(lv.get("id", "")) not in ["L056", "L057", "L058", "L059"]:
		return where + ": kind '" + kind + "' is scoped to L056-L059 only"
	# Door 17 D17-4 (03 Dec 2026): the D17 kinds stay scoped to
	# their own level -- flee_teleport to L081, travel_sine to
	# L084. Mirrors tools/check_levels.py _check_door_motion --
	# the two must never drift.
	if kind == "flee_teleport" and str(lv.get("id", "")) not in ["L081", "L089"]:
		return where + ": kind 'flee_teleport' is scoped to L081/L089 only"
	if kind == "travel_sine" and str(lv.get("id", "")) != "L084":
		return where + ": kind 'travel_sine' is scoped to L084 only"
	# Door 28: slide_in / swap / reveal_descend (dict triggers).
	if kind in ["slide_in", "swap", "reveal_descend"]:
		var scope: Array = {"slide_in": ["L136", "L139"],
			"swap": ["L138"], "reveal_descend": ["L140"]}[kind]
		if str(lv.get("id", "")) not in scope:
			return where + ": kind '" + kind + "' scoped to " \
				+ "/".join(scope) + " only"
		if str(dm.get("reset", "")) != "on_respawn":
			return where + ": " + kind + " needs reset 'on_respawn'"
		if kind == "slide_in":
			if str(dm.get("from", "")) not in ["left", "right"]:
				return where + ": slide_in 'from' must be left/right"
			# Recheck fix round 1 (S2): offscreen start_cx required;
			# linear form carries speed_px_s, ease form carries
			# slide_s + easing="ease_in_out" (exactly one form).
			if not _is_num(dm.get("start_cx", null)) \
					or float(dm["start_cx"]) < -100.0 \
					or float(dm["start_cx"]) > 1380.0:
				return where + ": slide_in 'start_cx' must be -100..1380"
			var has_speed: bool = dm.has("speed_px_s")
			var has_ease: bool = dm.has("slide_s") or dm.has("easing")
			if has_speed == has_ease:
				return where + ": slide_in needs exactly one of speed_px_s / slide_s+easing"
			if has_speed and (not _is_num(dm.get("speed_px_s", null)) \
					or float(dm["speed_px_s"]) < 10.0 \
					or float(dm["speed_px_s"]) > 600.0):
				return where + ": slide_in 'speed_px_s' must be 10..600"
			if has_ease and (not _is_num(dm.get("slide_s", null)) \
					or float(dm["slide_s"]) < 0.05 \
					or float(dm["slide_s"]) > 2.0 \
					or str(dm.get("easing", "")) != "ease_in_out"):
				return where + ": slide_in ease form needs slide_s 0.05..2.0 + easing ease_in_out"
			var trg_d: Variant = dm.get("trigger", null)
			if typeof(trg_d) != TYPE_DICTIONARY \
					or str((trg_d as Dictionary).get("kind", "")) \
						not in ["hero_cx_le", "hero_cx_ge"]:
				return where + ": slide_in trigger kind hard error"
			if not _is_num((trg_d as Dictionary).get("cx", null)) \
					or float((trg_d as Dictionary)["cx"]) < 0.0 \
					or float((trg_d as Dictionary)["cx"]) > 1280.0:
				return where + ": slide_in trigger 'cx' outside 0..1280"
			var rt: Variant = (trg_d as Dictionary).get("requires_touch", null)
			if rt != null and str(rt) not in ["right_block_top", "left_block_top"]:
				return where + ": unknown requires_touch (hard error)"
		elif kind == "swap":
			var to: Variant = dm.get("to", null)
			if typeof(to) != TYPE_DICTIONARY \
					or not _is_num((to as Dictionary).get("x", null)) \
					or not _is_num((to as Dictionary).get("y", null)) \
					or float((to as Dictionary)["x"]) < 0.0 \
					or float((to as Dictionary)["x"]) > 1280.0 \
					or float((to as Dictionary)["y"]) < 0.0 \
					or float((to as Dictionary)["y"]) > 720.0:
				return where + ": swap 'to' must be {x, y} in bounds"
			if not _is_num(dm.get("slide_s", null)) \
					or float(dm["slide_s"]) < 0.05 \
					or float(dm["slide_s"]) > 2.0:
				return where + ": swap 'slide_s' must be 0.05..2.0"
			var trg_s: Variant = dm.get("trigger", null)
			if typeof(trg_s) != TYPE_DICTIONARY \
					or str((trg_s as Dictionary).get("kind", "")) \
						not in ["hero_cx_le", "hero_cx_ge"] \
					or not _is_num((trg_s as Dictionary).get("cx", null)) \
					or float((trg_s as Dictionary)["cx"]) < 0.0 \
					or float((trg_s as Dictionary)["cx"]) > 1280.0:
				return where + ": swap trigger invalid (hard error)"
		else:
			if not _is_num(dm.get("speed_px_s", null)) \
					or float(dm["speed_px_s"]) < 10.0 \
					or float(dm["speed_px_s"]) > 600.0:
				return where + ": reveal_descend 'speed_px_s' 10..600"
			if str(dm.get("trigger_state", "")) != "T8":
				return where + ": reveal_descend needs trigger_state 'T8'"
		return ""
	var trig := str(dm.get("trigger", ""))
	if trig == "":
		return where + ": missing 'trigger'"
	if kind == "rise":
		if trig != "crossing":
			return where + ": rise needs trigger 'crossing'"
		var e_r1 := _req_num(dm, "trigger_cx", where, 0.0, true)
		if e_r1 != "":
			return e_r1
		if float(dm["trigger_cx"]) < 0.0 or float(dm["trigger_cx"]) > 1280.0:
			return where + ": 'trigger_cx' outside 0..1280"
		for f in ["rise_px", "rise_speed_px_s"]:
			var e_r2 := _req_num(dm, f, where, 0.0, true)
			if e_r2 != "":
				return e_r2
			if float(dm[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		if str(dm.get("reset", "")) != "on_respawn":
			return where + ": rise needs reset 'on_respawn'"
	elif kind == "slide_crossing":
		if trig != "crossing":
			return where + ": slide_crossing needs trigger 'crossing'"
		var e_s1 := _req_num(dm, "trigger_cx", where, 0.0, true)
		if e_s1 != "":
			return e_s1
		if float(dm["trigger_cx"]) < 0.0 or float(dm["trigger_cx"]) > 1280.0:
			return where + ": 'trigger_cx' outside 0..1280"
		var e_s2 := _req_num(dm, "slide_px", where, 0.0, false)
		if e_s2 != "":
			return e_s2
		if float(dm["slide_px"]) == 0.0:
			return where + ": 'slide_px' must be != 0"
		var e_s3 := _req_num(dm, "slide_speed_px_s", where, 0.0, true)
		if e_s3 != "":
			return e_s3
		if float(dm["slide_speed_px_s"]) <= 0.0:
			return where + ": 'slide_speed_px_s' must be > 0"
		if not ["left", "right"].has(str(dm.get("direction", ""))):
			return where + ": unknown direction '" + str(dm.get("direction", "")) + "' (hard error)"
		if str(dm.get("reset", "")) != "on_respawn":
			return where + ": slide_crossing needs reset 'on_respawn'"
	elif kind == "flee_slide":
		if trig != "crossing":
			return where + ": flee_slide needs trigger 'crossing'"
		var e_f1 := _req_num(dm, "trigger_cx", where, 0.0, true)
		if e_f1 != "":
			return e_f1
		if float(dm["trigger_cx"]) < 0.0 or float(dm["trigger_cx"]) > 1280.0:
			return where + ": 'trigger_cx' outside 0..1280"
		for f in ["slide_off_speed_px_s", "slide_in_speed_px_s"]:
			var e_f2 := _req_num(dm, f, where, 0.0, true)
			if e_f2 != "":
				return e_f2
			if float(dm[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		var e_f3 := _req_num(dm, "gone_s", where, 0.0, true)
		if e_f3 != "":
			return e_f3
		if float(dm["gone_s"]) < 0.0:
			return where + ": 'gone_s' must be >= 0"
		var e_f4 := _req_num(dm, "slide_in_cx", where, 0.0, true)
		if e_f4 != "":
			return e_f4
		if float(dm["slide_in_cx"]) < 0.0 or float(dm["slide_in_cx"]) > 1280.0:
			return where + ": 'slide_in_cx' outside 0..1280"
		if str(dm.get("teleport_home", "")) != "on_respawn":
			return where + ": flee_slide needs teleport_home 'on_respawn'"
	elif kind == "flee_teleport":
		# Door 18 D18-1 (03 Dec 2026, L089): the dict-trigger form
		# -- the door hides 0.23 s when the hero's feet cross
		# feet_y 376 while falling, then teleports to second_rect
		# and stays; the rest pedestal P1 retracts progressively
		# to zero width (delay ~0.6 s, rate ~140 px/s). Shape-only
		# validation (durations/speeds scale x0.65/x1.54 in
		# nightmare mode -- the checker pins the exact shipped
		# values). L081 bump/slide fields are forbidden here.
		# Mirrors tools/check_levels.py _check_door_motion -- the
		# two must never drift.
		if str(lv.get("id", "")) == "L089":
			var trg: Variant = dm.get("trigger", null)
			if typeof(trg) != TYPE_DICTIONARY:
				return where + ": L089 flee_teleport needs 'trigger' as an object"
			if str((trg as Dictionary).get("kind", "")) != "hero_descend":
				return where + ": L089 trigger kind must be 'hero_descend'"
			var e_d1 := _req_num(trg as Dictionary, "feet_y", where + ".trigger", 0.0, false)
			if e_d1 != "":
				return e_d1
			if float((trg as Dictionary)["feet_y"]) < 0.0 or float((trg as Dictionary)["feet_y"]) > 720.0:
				return where + ": L089 trigger 'feet_y' outside 0..720"
			var sr: Variant = dm.get("second_rect", null)
			if typeof(sr) != TYPE_ARRAY or (sr as Array).size() != 4:
				return where + ": 'second_rect' must be [x, y, w, h]"
			for v in sr:
				if not _is_num(v):
					return where + ": 'second_rect' entries must be numbers"
			if float(sr[0]) < 0.0 or float(sr[0]) + float(sr[2]) > 1280.0 \
					or float(sr[1]) < 0.0 or float(sr[1]) + float(sr[3]) > 720.0:
				return where + ": 'second_rect' outside bounds"
			var e_d2 := _req_num(dm, "hide_s", where, 0.0, false)
			if e_d2 != "":
				return e_d2
			if float(dm["hide_s"]) < 0.0:
				return where + ": 'hide_s' must be >= 0"
			var ret: Variant = dm.get("retract", null)
			if typeof(ret) != TYPE_DICTIONARY:
				return where + ": 'retract' must be an object"
			for f in ["delay_s", "rate_px_s"]:
				var e_d3 := _req_num(ret as Dictionary, f, where + ".retract", 0.0, true)
				if e_d3 != "":
					return e_d3
				if float((ret as Dictionary)[f]) < 0.0:
					return where + ": retract '" + f + "' must be >= 0"
			if float((ret as Dictionary)["rate_px_s"]) <= 0.0:
				return where + ": retract 'rate_px_s' must be > 0"
			if str(dm.get("reset", "")) != "on_respawn":
				return where + ": flee_teleport needs reset 'on_respawn'"
			for f in ["trigger_cx", "hidden_s", "reappear_bump_x", "slide_target_bump_x", "slide_speed", "flee2_speed", "flee2_trigger_cx", "flee2_light_cx", "flee2_target_light_cx"]:
				if dm.has(f):
					return where + ": L089 flee_teleport must not carry L081 field '" + f + "'"
			return ""
		# Door 17 D17-4 (03 Dec 2026, L081): the sunk door (22x16
		# bump, no win) hides 0.6 s on the hero-cx crossing,
		# reappears sunk and slides left, then on a second crossing
		# teleports far left, rises instantly and slides right to
		# its final light cx. All cx are 720-space hero/door-centre
		# x; bump x are left edges. Mirrors
		# tools/check_levels.py _check_door_motion -- the two must
		# never drift.
		if trig != "crossing":
			return where + ": flee_teleport needs trigger 'crossing'"
		var e_t1 := _req_num(dm, "trigger_cx", where, 0.0, true)
		if e_t1 != "":
			return e_t1
		if float(dm["trigger_cx"]) < 0.0 or float(dm["trigger_cx"]) > 1280.0:
			return where + ": 'trigger_cx' outside 0..1280"
		var e_t2 := _req_num(dm, "hidden_s", where, 0.0, false)
		if e_t2 != "":
			return e_t2
		for f in ["reappear_bump_x", "slide_target_bump_x"]:
			var e_t3 := _req_num(dm, f, where, 0.0, false)
			if e_t3 != "":
				return e_t3
		for f in ["slide_speed", "flee2_speed"]:
			var e_t4 := _req_num(dm, f, where, 0.0, true)
			if e_t4 != "":
				return e_t4
			if float(dm[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		for f in ["flee2_trigger_cx", "flee2_light_cx", "flee2_target_light_cx"]:
			var e_t5 := _req_num(dm, f, where, 0.0, true)
			if e_t5 != "":
				return e_t5
			if float(dm[f]) < 0.0 or float(dm[f]) > 1280.0:
				return where + ": '" + f + "' outside 0..1280"
		if str(dm.get("reset", "")) != "on_respawn":
			return where + ": flee_teleport needs reset 'on_respawn'"
	elif kind == "travel_sine":
		# Door 17 D17-4 (03 Dec 2026, L084): the door rests static
		# until the hero-cx crossing, then teleports to
		# teleport_rect, rises diagonally rise_s to
		# rise_target_rect while the vertical sine already runs,
		# then drifts left at drift_speed (clamp rect x >=
		# clamp_x) with y following the sine on the stage clock.
		# Mirrors tools/check_levels.py _check_door_motion -- the
		# two must never drift.
		if trig != "crossing":
			return where + ": travel_sine needs trigger 'crossing'"
		var e_s1 := _req_num(dm, "trigger_cx", where, 0.0, true)
		if e_s1 != "":
			return e_s1
		if float(dm["trigger_cx"]) < 0.0 or float(dm["trigger_cx"]) > 1280.0:
			return where + ": 'trigger_cx' outside 0..1280"
		for f in ["teleport_rect", "rise_target_rect"]:
			var rr: Variant = dm.get(f, null)
			if typeof(rr) != TYPE_ARRAY or (rr as Array).size() != 4:
				return where + ": '" + f + "' must be [x, y, w, h]"
			for v in rr:
				if not _is_num(v):
					return where + ": '" + f + "' entries must be numbers"
			if float(rr[0]) < 0.0 or float(rr[0]) + float(rr[2]) > 1280.0 \
					or float(rr[1]) < 0.0 or float(rr[1]) + float(rr[3]) > 720.0:
				return where + ": '" + f + "' outside bounds"
		for f in ["rise_s", "rise_top_s", "drift_speed", "drift_fall_g", "drift_rise_g"]:
			var e_s2 := _req_num(dm, f, where, 0.0, true)
			if e_s2 != "":
				return e_s2
			if float(dm[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		for f in ["clamp_x", "drift_apex_cy", "drift_trough_cy"]:
			var e_s3 := _req_num(dm, f, where, 0.0, false)
			if e_s3 != "":
				return e_s3
		if float(dm["drift_trough_cy"]) <= float(dm["drift_apex_cy"]):
			return where + ": 'drift_trough_cy' must be > 'drift_apex_cy'"
		if float(dm["rise_top_s"]) >= float(dm["rise_s"]):
			return where + ": 'rise_top_s' must be < 'rise_s'"
		if str(dm.get("reset", "")) != "on_respawn":
			return where + ": travel_sine needs reset 'on_respawn'"
	elif kind == "flee":
		if trig != "proximity":
			return where + ": flee needs trigger 'proximity'"
		for f in ["proximity_px_hop1", "proximity_px_hop2", "proximity_escape_px"]:
			var e := _req_num(dm, f, where, 0.0, true)
			if e != "":
				return e
			if float(dm[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		for f in ["hold_hop1_s", "hold_far_s"]:
			var e2 := _req_num(dm, f, where, 0.0, true)
			if e2 != "":
				return e2
		var atts: Variant = dm.get("attempts", null)
		if typeof(atts) != TYPE_ARRAY or (atts as Array).size() != 3:
			return where + ": flee needs 'attempts' (array, exactly 3)"
		for a in (atts as Array):
			if typeof(a) != TYPE_DICTIONARY:
				return where + ": 'attempts' entries must be objects"
			var hops: Variant = (a as Dictionary).get("hops", null)
			if typeof(hops) != TYPE_ARRAY or (hops as Array).size() != 2:
				return where + ": each attempt needs 'hops' (array, exactly 2)"
			for h in (hops as Array):
				if typeof(h) != TYPE_DICTIONARY:
					return where + ": 'hops' entries must be objects"
				var e3 := _req_num(h, "to_cx", where, 0.0, true)
				if e3 != "":
					return e3
				if float(h["to_cx"]) < 0.0 or float(h["to_cx"]) > 1280.0:
					return where + ": 'to_cx' outside 0..1280"
				var e4 := _req_num(h, "speed", where, 0.0, true)
				if e4 != "":
					return e4
				if float(h["speed"]) <= 0.0:
					return where + ": 'speed' must be > 0"
		var ft: Variant = dm.get("final_teleport", null)
		if typeof(ft) != TYPE_DICTIONARY:
			return where + ": flee needs 'final_teleport' (object)"
		var e5 := _req_num(ft, "to_cx", where, 0.0, true)
		if e5 != "":
			return e5
		if float(ft["to_cx"]) < 0.0 or float(ft["to_cx"]) > 1280.0:
			return where + ": 'final_teleport.to_cx' outside 0..1280"
		var e6 := _req_num(ft, "dissolve_s", where, 0.0, true)
		if e6 != "":
			return e6
	elif kind == "train":
		if trig != "board":
			return where + ": train needs trigger 'board'"
		for f in ["pre_placed_cx", "spawn_cx", "exit_door_cx"]:
			var e := _req_num(dm, f, where, 0.0, true)
			if e != "":
				return e
			if float(dm[f]) < 0.0 or float(dm[f]) > 1280.0:
				return where + ": '" + f + "' outside 0..1280"
		var e7 := _req_num(dm, "step_px", where, 0.0, false)
		if e7 != "":
			return e7
		if float(dm["step_px"]) == 0.0:
			return where + ": 'step_px' must be != 0"
		for f in ["step_period_s", "sink_px_s"]:
			var e8 := _req_num(dm, f, where, 0.0, true)
			if e8 != "":
				return e8
			if float(dm[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		var e9 := _req_num(dm, "max_doors", where, 1.0, true)
		if e9 != "":
			return e9
		for f in ["sink_fade_start_s", "sink_out_s", "exit_materialize_delay_s"]:
			var e10 := _req_num(dm, f, where, 0.0, true)
			if e10 != "":
				return e10
		if float(dm["sink_fade_start_s"]) >= float(dm["sink_out_s"]):
			return where + ": 'sink_fade_start_s' must be < 'sink_out_s'"
	elif kind == "slide":
		if trig != "clock":
			return where + ": slide needs trigger 'clock'"
		var e11 := _req_num(dm, "hold_s", where, 0.0, true)
		if e11 != "":
			return e11
		var wps: Variant = dm.get("waypoints", null)
		if typeof(wps) != TYPE_ARRAY or (wps as Array).is_empty():
			return where + ": slide needs 'waypoints' (non-empty array)"
		for w in (wps as Array):
			if typeof(w) != TYPE_DICTIONARY:
				return where + ": 'waypoints' entries must be objects"
			var e12 := _req_num(w, "cx", where, 0.0, true)
			if e12 != "":
				return e12
			if float(w["cx"]) < 0.0 or float(w["cx"]) > 1280.0:
				return where + ": 'waypoints.cx' outside 0..1280"
			var e13 := _req_num(w, "speed", where, 0.0, true)
			if e13 != "":
				return e13
			if float(w["speed"]) <= 0.0:
				return where + ": 'waypoints.speed' must be > 0"
		var end := str(dm.get("end", ""))
		if not ["stop", "sink_then_resurface"].has(end):
			return where + ": unknown end '" + end + "' (hard error)"
		if end == "sink_then_resurface":
			var sk: Variant = dm.get("sink", null)
			if typeof(sk) != TYPE_DICTIONARY:
				return where + ": 'sink_then_resurface' needs 'sink' (object)"
			var e14 := _req_num(sk, "frames", where, 1.0, true)
			if e14 != "":
				return e14
			var e15 := _req_num(sk, "to_dy", where, 0.0, true)
			if e15 != "":
				return e15
			if float(sk["to_dy"]) <= 0.0:
				return where + ": 'sink.to_dy' must be > 0"
			var e16 := _req_num(dm, "resurface_cx", where, 0.0, true)
			if e16 != "":
				return e16
			if float(dm["resurface_cx"]) < 0.0 or float(dm["resurface_cx"]) > 1280.0:
				return where + ": 'resurface_cx' outside 0..1280"
			var e17 := _req_num(dm, "hold_far_s", where, 0.0, true)
			if e17 != "":
				return e17
			if str(dm.get("return", "")) != "teleport_home":
				return where + ": 'sink_then_resurface' needs return 'teleport_home'"
			var e18 := _req_num(dm, "door_top_spring_px_s", where, 0.0, true)
			if e18 != "":
				return e18
			if float(dm["door_top_spring_px_s"]) <= 0.0:
				return where + ": 'door_top_spring_px_s' must be > 0"
			var stf: Variant = dm.get("spring_trigger_feet_y", null)
			if typeof(stf) != TYPE_ARRAY or (stf as Array).size() != 2:
				return where + ": 'spring_trigger_feet_y' must be [y0, y1]"
			for v in (stf as Array):
				if not _is_num(v) or float(v) < 0.0 or float(v) > 720.0:
					return where + ": 'spring_trigger_feet_y' entries must be numbers in 0..720"
			if float((stf as Array)[0]) >= float((stf as Array)[1]):
				return where + ": 'spring_trigger_feet_y' must satisfy y0 < y1"
			if dm.has("win_only_far") and not (dm["win_only_far"] is bool):
				return where + ": 'win_only_far' must be a bool"
	elif kind == "roam":
		if trig != "clock":
			return where + ": roam needs trigger 'clock'"
		var e19 := _req_num(dm, "hold_s", where, 0.0, true)
		if e19 != "":
			return e19
		var steps: Variant = dm.get("steps", null)
		if typeof(steps) != TYPE_ARRAY or (steps as Array).is_empty():
			return where + ": roam needs 'steps' (non-empty array)"
		for s in (steps as Array):
			if typeof(s) != TYPE_DICTIONARY:
				return where + ": 'steps' entries must be objects"
			var op := str(s.get("op", ""))
			if not ["hold", "slide", "sink", "snap"].has(op):
				return where + ": unknown step op '" + op + "' (hard error)"
			if op == "hold":
				var e20 := _req_num(s, "s", where, 0.0, true)
				if e20 != "":
					return e20
			elif op == "slide":
				var e21 := _req_num(s, "to_cx", where, 0.0, true)
				if e21 != "":
					return e21
				if float(s["to_cx"]) < 0.0 or float(s["to_cx"]) > 1280.0:
					return where + ": 'steps.to_cx' outside 0..1280"
				var e22 := _req_num(s, "speed", where, 0.0, true)
				if e22 != "":
					return e22
				if float(s["speed"]) <= 0.0:
					return where + ": 'steps.speed' must be > 0"
				if s.has("sink_at_cx"):
					var e23 := _req_num(s, "sink_at_cx", where, 0.0, true)
					if e23 != "":
						return e23
					if float(s["sink_at_cx"]) < 0.0 or float(s["sink_at_cx"]) > 1280.0:
						return where + ": 'sink_at_cx' outside 0..1280"
			elif op == "sink":
				var e24 := _req_num(s, "absent_s", where, 0.0, true)
				if e24 != "":
					return e24
				var e25 := _req_num(s, "reappear_cx", where, 0.0, true)
				if e25 != "":
					return e25
				if float(s["reappear_cx"]) < 0.0 or float(s["reappear_cx"]) > 1280.0:
					return where + ": 'reappear_cx' outside 0..1280"
			elif op == "snap":
				var e26 := _req_num(s, "to_cx", where, 0.0, true)
				if e26 != "":
					return e26
				if float(s["to_cx"]) < 0.0 or float(s["to_cx"]) > 1280.0:
					return where + ": 'steps.to_cx' outside 0..1280"
		if dm.has("retract"):
			var rt: Variant = dm.get("retract", null)
			if typeof(rt) != TYPE_DICTIONARY:
				return where + ": 'retract' must be an object"
			var rc: Variant = rt.get("rect", null)
			if typeof(rc) != TYPE_ARRAY or (rc as Array).size() != 4:
				return where + ": 'retract.rect' must be [x, y, w, h]"
			for v in (rc as Array):
				if not _is_num(v) or float(v) < 0.0:
					return where + ": 'retract.rect' entries must be non-negative numbers"
			if float((rc as Array)[0]) + float((rc as Array)[2]) > 1280.0 \
					or float((rc as Array)[1]) + float((rc as Array)[3]) > 720.0:
				return where + ": 'retract.rect' outside 0..1280 / 0..720"
			if str(rt.get("from", "")) not in ["left", "right"]:
				return where + ": 'retract.from' must be 'left' or 'right'"
			var e27 := _req_num(rt, "duration_s", where, 0.0, true)
			if e27 != "":
				return e27
			if float(rt["duration_s"]) <= 0.0:
				return where + ": 'retract.duration_s' must be > 0"
			var e28 := _req_num(rt, "trigger_door_cx", where, 0.0, true)
			if e28 != "":
				return e28
			if float(rt["trigger_door_cx"]) < 0.0 or float(rt["trigger_door_cx"]) > 1280.0:
				return where + ": 'retract.trigger_door_cx' outside 0..1280"
	return ""


# Door 12 D12 (01 Dec 2026): `flap` validation -- the level-level
# flap mechanic (DESIGN-SPEC rev. 3 §5/§6). Scoped to L056-L060
# only. `enabled` must be true (a flap record that disables
# flapping is a typo); fly_speed / flap_velocity > 0; flap_rise
# is the measured rise (62); apex_interval is DESCRIPTIVE ONLY
# (the official's observed cadence, M9) -- validated as a
# positive number, never used as a runtime rate limit.
static func _validate_flap(lv: Dictionary) -> String:
	var where := "flap"
	if str(lv.get("id", "")) not in ["L056", "L057", "L058", "L059", "L060"]:
		return "'flap' is scoped to L056-L060 only"
	var fl: Variant = lv.get("flap")
	if typeof(fl) != TYPE_DICTIONARY:
		return where + " must be an object"
	if not bool((fl as Dictionary).get("enabled", false)):
		return where + ": 'enabled' must be true"
	for f in ["fly_speed", "flap_velocity", "flap_rise", "apex_interval", "run_speed"]:
		var e := _req_num(fl, f, where, 0.0, true)
		if e != "":
			return e
		if float((fl as Dictionary)[f]) <= 0.0:
			return where + ": '" + f + "' must be > 0"
	return ""


# Door 13 D13 (01 Dec 2026): `gravity_flip` validation --
# the level-level gravity-flip mechanic (DESIGN-SPEC rev. 3 §5/§6).
# Scoped to L061-L065 only. `enabled` must be true;
# `rise_speed_px_s` must be > 0 (shipped value 900, MODEL -- the
# measured fastest mean rise 885 px/s, capped at 900). Mirrors
# tools/check_levels.py _check_gravity_flip -- the two must never
# drift.
static func _validate_gravity_flip(lv: Dictionary) -> String:
	var where := "gravity_flip"
	if str(lv.get("id", "")) not in ["L061", "L062", "L063", "L064", "L065", "L159", "L164"]:
		return "'gravity_flip' is scoped to L061-L065 + L159 + L164 only"
	var gf: Variant = lv.get("gravity_flip")
	if typeof(gf) != TYPE_DICTIONARY:
		return where + " must be an object"
	if not bool((gf as Dictionary).get("enabled", false)):
		return where + ": 'enabled' must be true"
	var e := _req_num(gf, "rise_speed_px_s", where, 0.0, true)
	if e != "":
		return e
	if float((gf as Dictionary)["rise_speed_px_s"]) <= 0.0:
		return where + ": 'rise_speed_px_s' must be > 0"
	return ""


# Door 15 D15-2 (02 Dec 2026): `door_slide` validation -- the
# level-level Stage A door slide (DESIGN-SPEC rev. 3 §7). The
# slide fires on a bottom-exit event whose exit centre-x falls
# inside [x_min, x_max] (720 space), after `delay_s`, sliding
# the door `dx` px over `duration_s`. Scoped to L071 only.
# Mirrors tools/check_levels.py _check_door_slide -- the two
# must never drift.
static func _validate_door_slide(lv: Dictionary) -> String:
	var where := "door_slide"
	if str(lv.get("id", "")) == "L071":
		var ds: Variant = lv.get("door_slide")
		if typeof(ds) != TYPE_DICTIONARY:
			return where + " must be an object"
		if str((ds as Dictionary).get("trigger", "")) != "exit_bottom":
			return where + ": 'trigger' must be 'exit_bottom'"
		for f in ["x_min", "x_max"]:
			var e := _req_num(ds, f, where, 0.0, false)
			if e != "":
				return e
			if float((ds as Dictionary)[f]) > 1280.0:
				return where + ": '" + f + "' outside 0..1280"
		if float((ds as Dictionary)["x_min"]) > float((ds as Dictionary)["x_max"]):
			return where + ": 'x_min' must be <= 'x_max'"
		var e2 := _req_num(ds, "delay_s", where, 0.0, false)
		if e2 != "":
			return e2
		var e3 := _req_num(ds, "dx", where, 0.0, false)
		if e3 != "":
			return e3
		if float((ds as Dictionary)["dx"]) == 0.0:
			return where + ": 'dx' must be non-zero"
		var e4 := _req_num(ds, "duration_s", where, 0.0, true)
		if e4 != "":
			return e4
		if float((ds as Dictionary)["duration_s"]) <= 0.0:
			return where + ": 'duration_s' must be > 0"
		return ""
	# Door 16 D16-10 (02 Dec 2026, D16-DATA-2): L076/L077 carry
	# `door_slide` as an ARRAY of hero-cx-triggered steps (the D15
	# single-object exit_bottom form cannot express two slides, nor
	# a slide that moves a platform segment): {trigger:
	# hero_cx_ge|hero_cx_le, trigger_x, dx (null for wrap steps),
	# speed_px_s, wrap, settle_x (wrap steps, door RECT left edge),
	# opens_pit, slide_segment (L077)}. L076 step 1: off-frame
	# right + wrap re-entry, settle rect-left x100; step 2: slide
	# left 48 px + opens the pit. L077: one step, door + P5 segment
	# slide right 48 px. Mirrors tools/check_levels.py
	# _check_door_slide -- the two must never drift.
	if str(lv.get("id", "")) != "L076" and str(lv.get("id", "")) != "L077":
		return "'door_slide' is scoped to L071/L076/L077 only"
	var ds2: Variant = lv.get("door_slide")
	if typeof(ds2) != TYPE_ARRAY or (ds2 as Array).is_empty():
		return where + " must be a non-empty array on " + str(lv.get("id", ""))
	if str(lv.get("id", "")) == "L076" and (ds2 as Array).size() != 2:
		return where + ": L076 needs exactly 2 steps"
	if str(lv.get("id", "")) == "L077" and (ds2 as Array).size() != 1:
		return where + ": L077 needs exactly 1 step"
	for si in range((ds2 as Array).size()):
		var step: Variant = (ds2 as Array)[si]
		var sw := "%s[%d]" % [where, si]
		if typeof(step) != TYPE_DICTIONARY:
			return sw + " must be an object"
		var sd := step as Dictionary
		if str(sd.get("trigger", "")) != "hero_cx_ge" and str(sd.get("trigger", "")) != "hero_cx_le":
			return sw + ": 'trigger' must be 'hero_cx_ge' or 'hero_cx_le'"
		var e_tx := _req_num(sd, "trigger_x", sw, 0.0, false)
		if e_tx != "":
			return e_tx
		if float(sd["trigger_x"]) < 0.0 or float(sd["trigger_x"]) > 1280.0:
			return sw + ": 'trigger_x' outside 0..1280"
		if not (sd.get("wrap") is bool):
			return sw + ": 'wrap' must be a bool"
		if sd["wrap"] == true:
			if sd.get("dx") != null:
				return sw + ": wrap steps must not carry 'dx'"
			var e_sx := _req_num(sd, "settle_x", sw, 0.0, false)
			if e_sx != "":
				return e_sx
			if float(sd["settle_x"]) < 0.0 or float(sd["settle_x"]) > 1280.0:
				return sw + ": 'settle_x' outside 0..1280"
		else:
			var e_dx := _req_num(sd, "dx", sw, 0.0, false)
			if e_dx != "":
				return e_dx
			if float(sd["dx"]) == 0.0:
				return sw + ": 'dx' must be non-zero"
		var e_sp := _req_num(sd, "speed_px_s", sw, 0.0, true)
		if e_sp != "":
			return e_sp
		if float(sd["speed_px_s"]) <= 0.0:
			return sw + ": 'speed_px_s' must be > 0"
		if sd.has("opens_pit") and not (sd["opens_pit"] is bool):
			return sw + ": 'opens_pit' must be a bool"
		if sd.has("slide_segment"):
			var seg: Variant = sd["slide_segment"]
			if typeof(seg) != TYPE_ARRAY or (seg as Array).size() != 4:
				return sw + ": 'slide_segment' must be [x, y, w, h]"
			for v in seg:
				if not _is_num(v):
					return sw + ": 'slide_segment' entries must be numbers"
			if float(seg[0]) < 0.0 or float(seg[0]) + float(seg[2]) > 1280.0 or float(seg[1]) < 0.0 or float(seg[1]) + float(seg[3]) > 720.0:
				return sw + ": 'slide_segment' outside bounds"
	return ""


# Door 16 D16-10 (02 Dec 2026): the D16 level fields --
# `invert_palette` (L076), `pit` (L076), `launch_zone` (L078),
# `vertical_wrap` (L079), `reveal` (L079), `underbar_hang`
# (L079), `door_teleport` (L080), `sweep` (L080), and per-level
# `jump_velocity` (L077/L078 -- the measured win arcs; NOT
# `launch_rise`, Door 5 L024 only). Each is scoped by id; any
# other level carrying one fails. Mirrors tools/check_levels.py
# _check_d16_fields -- the two must never drift.
static func _validate_d16_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lv.has("invert_palette"):
		# Door 25 D25 (11 Dec 2026): L122 swaps bg/platform
		# (bg blue #2331A0, platforms tan #C5815F) -- the
		# Door 16 L076 precedent, generic in the builder.
		# Door 26 D26 (11 Dec 2026): L127 swaps bg/platform
		# (the D16 L076 / D25 L122 precedent, generic in the builder).
		if lid != "L076" and lid != "L122" and lid != "L127" and lid != "L131" and lid != "L150":
			return "'invert_palette' is scoped to L076 / L122 / L127 / L131 / L150 only"
		if lv["invert_palette"] != true:
			return "'invert_palette' must be true"
	if lv.has("pit"):
		if lid != "L076":
			return "'pit' is scoped to L076 only"
		var pit: Variant = lv["pit"]
		if typeof(pit) != TYPE_DICTIONARY:
			return "'pit' must be an object"
		var xr: Variant = (pit as Dictionary).get("x_range")
		if typeof(xr) != TYPE_ARRAY or (xr as Array).size() != 2:
			return "'pit.x_range' must be [x_min, x_max]"
		for v in xr:
			if not _is_num(v):
				return "'pit.x_range' entries must be numbers"
		if float(xr[0]) < 0.0 or float(xr[0]) > float(xr[1]) or float(xr[1]) > 1280.0:
			return "'pit.x_range' outside 0..1280 or min > max"
		var e_py := _req_num(pit, "y", "pit", 0.0, false)
		if e_py != "":
			return e_py
		if float((pit as Dictionary)["y"]) < 0.0 or float((pit as Dictionary)["y"]) > 720.0:
			return "'pit.y' outside 0..720"
	if lv.has("launch_zone"):
		if lid != "L078":
			return "'launch_zone' is scoped to L078 only"
		var lz: Variant = lv["launch_zone"]
		if typeof(lz) != TYPE_DICTIONARY:
			return "'launch_zone' must be an object"
		var lxr: Variant = (lz as Dictionary).get("x_range")
		if typeof(lxr) != TYPE_ARRAY or (lxr as Array).size() != 2:
			return "'launch_zone.x_range' must be [x_min, x_max]"
		for v in lxr:
			if not _is_num(v):
				return "'launch_zone.x_range' entries must be numbers"
		if float(lxr[0]) < 0.0 or float(lxr[0]) > float(lxr[1]) or float(lxr[1]) > 1280.0:
			return "'launch_zone.x_range' outside 0..1280 or min > max"
		var e_lr := _req_num(lz, "launch_rise_px", "launch_zone", 0.0, true)
		if e_lr != "":
			return e_lr
		if float((lz as Dictionary)["launch_rise_px"]) <= 0.0:
			return "'launch_zone.launch_rise_px' must be > 0"
	if lv.has("vertical_wrap"):
		if lid != "L079":
			return "'vertical_wrap' is scoped to L079 only"
		if lv["vertical_wrap"] != true:
			return "'vertical_wrap' must be true"
	if lv.has("reveal"):
		if lid != "L079":
			return "'reveal' is scoped to L079 only"
		var rv: Variant = lv["reveal"]
		if typeof(rv) != TYPE_DICTIONARY:
			return "'reveal' must be an object"
		var e_ro := _req_num(rv, "onset_s", "reveal", 0.0, false)
		if e_ro != "":
			return e_ro
		var e_rd := _req_num(rv, "duration_s", "reveal", 0.0, true)
		if e_rd != "":
			return e_rd
		if float((rv as Dictionary)["duration_s"]) <= 0.0:
			return "'reveal.duration_s' must be > 0"
	if lv.has("underbar_hang"):
		if lid != "L079":
			return "'underbar_hang' is scoped to L079 only"
		var uh: Variant = lv["underbar_hang"]
		if typeof(uh) != TYPE_DICTIONARY:
			return "'underbar_hang' must be an object"
		var uxr: Variant = (uh as Dictionary).get("x_range")
		if typeof(uxr) != TYPE_ARRAY or (uxr as Array).size() != 2:
			return "'underbar_hang.x_range' must be [x_min, x_max]"
		for v in uxr:
			if not _is_num(v):
				return "'underbar_hang.x_range' entries must be numbers"
		if float(uxr[0]) < 0.0 or float(uxr[0]) > float(uxr[1]) or float(uxr[1]) > 1280.0:
			return "'underbar_hang.x_range' outside 0..1280 or min > max"
	if lv.has("door_teleport"):
		if lid != "L080":
			return "'door_teleport' is scoped to L080 only"
		var dt: Variant = lv["door_teleport"]
		if typeof(dt) != TYPE_DICTIONARY:
			return "'door_teleport' must be an object"
		var rest: Variant = (dt as Dictionary).get("rest")
		if typeof(rest) != TYPE_ARRAY or (rest as Array).size() != 4:
			return "'door_teleport.rest' must be [x, y, w, h]"
		for v in rest:
			if not _is_num(v):
				return "'door_teleport.rest' entries must be numbers"
		if float(rest[0]) < 0.0 or float(rest[0]) + float(rest[2]) > 1280.0 or float(rest[1]) < 0.0 or float(rest[1]) + float(rest[3]) > 720.0:
			return "'door_teleport.rest' outside bounds"
		var rr: Variant = (dt as Dictionary).get("rest_range_x")
		if typeof(rr) != TYPE_ARRAY or (rr as Array).size() != 2:
			return "'door_teleport.rest_range_x' must be [x_min, x_max]"
		for v in rr:
			if not _is_num(v):
				return "'door_teleport.rest_range_x' entries must be numbers"
		if float(rr[0]) < 0.0 or float(rr[0]) > float(rr[1]) or float(rr[1]) > 1280.0:
			return "'door_teleport.rest_range_x' outside 0..1280 or min > max"
		var e_tc := _req_num(dt, "teleport_trigger_cx", "door_teleport", 0.0, false)
		if e_tc != "":
			return e_tc
		if float((dt as Dictionary)["teleport_trigger_cx"]) < 0.0 or float((dt as Dictionary)["teleport_trigger_cx"]) > 1280.0:
			return "'door_teleport.teleport_trigger_cx' outside 0..1280"
		var e_fs := _req_num(dt, "flee_speed_px_s", "door_teleport", 0.0, true)
		if e_fs != "":
			return e_fs
		if float((dt as Dictionary)["flee_speed_px_s"]) <= 0.0:
			return "'door_teleport.flee_speed_px_s' must be > 0"
		var e_fd := _req_num(dt, "flee_trigger_dist", "door_teleport", 0.0, false)
		if e_fd != "":
			return e_fd
	if lv.has("sweep"):
		if lid != "L080":
			return "'sweep' is scoped to L080 only"
		var sw: Variant = lv["sweep"]
		if typeof(sw) != TYPE_DICTIONARY:
			return "'sweep' must be an object"
		var e_ss := _req_num(sw, "speed_px_s", "sweep", 0.0, true)
		if e_ss != "":
			return e_ss
		if float((sw as Dictionary)["speed_px_s"]) <= 0.0:
			return "'sweep.speed_px_s' must be > 0"
		if str((sw as Dictionary).get("trigger", "")) != "teleport+4.7s":
			return "'sweep.trigger' must be 'teleport+4.7s'"
	if lv.has("jump_velocity"):
		# Per-level jump (player.apply_level): L077 -651 (rise 68)
		# and L078 -660 (rise 70) are the measured win arcs; L024
		# keeps its -2800 (Door 5 super-launch). Any other level
		# carrying one fails.
		if lid != "L024" and lid != "L077" and lid != "L078" and lid != "L131" and lid != "L132" and lid != "L133" and lid != "L134" and lid != "L135":
			return "'jump_velocity' is scoped to L024 / L077 / L078 / L131-L135 only"
		if not _is_num(lv["jump_velocity"]) or float(lv["jump_velocity"]) < -2800.0 or float(lv["jump_velocity"]) > -570.0:
			return "'jump_velocity' must be a number in -2800..-570"
		if (lid == "L077" or lid == "L078" or lid == "L131" or lid == "L132" or lid == "L133" or lid == "L134" or lid == "L135") and (float(lv["jump_velocity"]) < -700.0 or float(lv["jump_velocity"]) > -570.0):
			return "'jump_velocity' on " + lid + " must be in -700..-570"
	return ""


# Door 17 D17-1 (03 Dec 2026): the Ball Mission composition
# (DESIGN-SPEC rev. 3.1 §6). D17 carries no level-scope fields of
# its own (the extras live in platforms / hazards / door_motion,
# validated there); this method pins the mission identity instead:
# palette 60 on all five levels, and the exact ball / thinning /
# spike composition of each stage. Mirrors tools/check_levels.py
# _check_d17_fields -- the two must never drift.
static func _validate_d17_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L081", "L082", "L083", "L084", "L085"]:
		return ""
	if int(lv.get("palette", -1)) != 60:
		return "Door 17 levels must use palette 60"
	var balls: Array = []
	var thins := 0
	var spikes: Array = []
	for h in (lv.get("hazards", []) as Array):
		if typeof(h) == TYPE_DICTIONARY and str((h as Dictionary).get("type", "")) == "ball":
			balls.append(h)
		if typeof(h) == TYPE_DICTIONARY and str((h as Dictionary).get("type", "")) == "spikes":
			spikes.append(h)
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) == TYPE_DICTIONARY and str((p as Dictionary).get("kind", "")) == "thinning":
			thins += 1
	var modes: Array = []
	for b in balls:
		modes.append(str((b as Dictionary).get("mode", "")))
	if lid == "L081":
		if thins != 1:
			return "L081 needs exactly one thinning platform"
		if modes != ["track"]:
			return "L081 needs exactly one track ball"
		if not spikes.is_empty():
			return "L081 carries no spikes"
	elif lid == "L082":
		if modes != ["plunge"]:
			return "L082 needs exactly one plunge ball"
		if not balls.is_empty() and (balls[0] as Dictionary).get("lethal", true) != false:
			return "L082 plunge disc must be non-lethal"
		if thins != 0 or not spikes.is_empty():
			return "L082 carries no thinning / spikes"
	elif lid == "L083":
		if modes != ["bounce", "bounce", "bounce", "bounce", "bounce", "bounce", "bounce"]:
			return "L083 needs exactly seven bounce balls"
		if thins != 0 or not spikes.is_empty():
			return "L083 carries no thinning / spikes"
	elif lid == "L084":
		if modes != ["drift", "drift", "drift"]:
			return "L084 needs exactly three drift balls"
		if spikes.size() != 3:
			return "L084 needs exactly three spikes"
		for s in spikes:
			# D17-NM (03 Dec 2026): the mirrored L084 carries the
			# nightmare-scaled delay 3.3 x 0.65 = 2.145 -- accept
			# both, since validate_level runs on the
			# TTNightmare.apply() output too (game.gd:197).
			var sd := float((s as Dictionary).get("spawn_delay_s", -1.0))
			if absf(sd - 3.3) > 0.01 and absf(sd - 2.145) > 0.01:
				return "L084 spikes need spawn_delay_s 3.3 (2.145 mirrored)"
		if thins != 0:
			return "L084 carries no thinning platform"
	elif lid == "L085":
		if modes != ["bounce", "bounce", "bounce", "bounce", "bounce"]:
			return "L085 needs exactly five bounce balls"
		for b in balls:
			if (b as Dictionary).get("rideable", false) != true:
				return "L085 balls must all be rideable"
			if (b as Dictionary).get("lethal", true) != false:
				return "L085 balls must all be non-lethal"
		var collapsible := 0
		for b in balls:
			if (b as Dictionary).get("collapsible", false) == true:
				collapsible += 1
		if collapsible != 1:
			return "L085 needs exactly one collapsible ball"
		if spikes.size() != 1:
			return "L085 needs exactly one spike rect"
		var sp: Dictionary = spikes[0]
		if Rect2(float(sp.get("x", -1)), float(sp.get("y", -1)), float(sp.get("w", -1)), float(sp.get("h", -1))) != Rect2(0, 612, 1280, 108):
			return "L085 pit spikes must be [0, 612, 1280, 108]"
		if thins != 0:
			return "L085 carries no thinning platform"
	return ""


# Door 18 D18-1 (03 Dec 2026): the Crates Mission composition
# (DESIGN-SPEC rev. 3.1 §6). Mirrors tools/check_levels.py
# _check_d18_fields -- the two must never drift. Shape/count
# validation only: the exact shipped spike rects are accepted in
# BOTH forms (shipped and nightmare-mirrored -- validate_level
# runs on the TTNightmare.apply() output too), and the crumble /
# timed-slide values are pinned by the checker (durations and
# speeds scale in nightmare mode).
static func _validate_d18_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L086", "L087", "L088", "L089", "L090"]:
		return ""
	if int(lv.get("palette", -1)) != 61:
		return "Door 18 levels must use palette 61"
	var crates: Array = []
	var rise_slabs := 0
	var slide_slabs := 0
	var rise_bridges := 0
	var spikes: Array = []
	var saw_columns := 0
	var square_saws := 0
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "crate":
			crates.append(p)
		elif k == "rise_slab":
			rise_slabs += 1
		elif k == "slide_slab":
			slide_slabs += 1
		elif k == "rise_bridge":
			rise_bridges += 1
	for h in (lv.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var t := str((h as Dictionary).get("type", ""))
		if t == "spikes":
			spikes.append(h)
		elif t == "saw_column":
			saw_columns += 1
		elif t == "square_saw":
			square_saws += 1
	if lid == "L086":
		if crates.size() != 2:
			return "L086 needs exactly two crates"
		if rise_slabs != 0 or slide_slabs != 0:
			return "L086 carries no rise/slide slabs"
		if saw_columns != 0 or square_saws != 0:
			return "L086 carries no saws"
		if spikes.size() != 1:
			return "L086 needs exactly one spike rect"
		var sp: Dictionary = spikes[0]
		var r := Rect2(float(sp.get("x", -1)), float(sp.get("y", -1)), float(sp.get("w", -1)), float(sp.get("h", -1)))
		if r != Rect2(422, 370, 574, 10) and r != Rect2(284, 370, 574, 10):
			return "L086 pit spikes must be [422, 370, 574, 10] (284 mirrored)"
		if lv.has("door_motion"):
			return "L086 must not carry door_motion"
	elif lid == "L087":
		if crates.size() != 2:
			return "L087 needs exactly two crates"
		if slide_slabs != 1:
			return "L087 needs exactly one slide_slab"
		if rise_slabs != 0:
			return "L087 carries no rise_slab"
		if not spikes.is_empty() or saw_columns != 0 or square_saws != 0:
			return "L087 carries no hazards at all"
	elif lid == "L088":
		if crates.size() != 5:
			return "L088 needs exactly five crates"
		for c in crates:
			if not (c as Dictionary).has("crumble"):
				return "L088 crates must all crumble"
		if rise_slabs != 0 or slide_slabs != 0:
			return "L088 carries no slabs"
		if not spikes.is_empty() or saw_columns != 0 or square_saws != 0:
			return "L088 carries no hazards at all"
	elif lid == "L089":
		if crates.size() != 3:
			return "L089 needs exactly three crates"
		if rise_slabs != 3:
			return "L089 needs exactly three rise_slabs"
		if slide_slabs != 0:
			return "L089 carries no slide_slab"
		if spikes.size() != 1:
			return "L089 needs exactly one spike rect"
		var sp2: Dictionary = spikes[0]
		var r2 := Rect2(float(sp2.get("x", -1)), float(sp2.get("y", -1)), float(sp2.get("w", -1)), float(sp2.get("h", -1)))
		if r2 != Rect2(326, 560, 720, 16) and r2 != Rect2(234, 560, 720, 16):
			return "L089 pit spikes must be [326, 560, 720, 16] (234 mirrored)"
		if not lv.has("door_motion"):
			return "L089 needs door_motion"
		if saw_columns != 0 or square_saws != 0:
			return "L089 carries no saws"
	elif lid == "L090":
		if not crates.is_empty() or rise_slabs != 0 or slide_slabs != 0:
			return "L090 carries no crates / slabs"
		if rise_bridges != 1:
			return "L090 needs exactly one rise_bridge"
		if saw_columns != 1:
			return "L090 needs exactly one saw_column"
		if square_saws != 1:
			return "L090 needs exactly one square_saw"
		if spikes.size() != 1:
			return "L090 needs exactly one spike rect"
		var sp3: Dictionary = spikes[0]
		var r3 := Rect2(float(sp3.get("x", -1)), float(sp3.get("y", -1)), float(sp3.get("w", -1)), float(sp3.get("h", -1)))
		if r3 != Rect2(896, 610, 60, 14) and r3 != Rect2(324, 610, 60, 14):
			return "L090 pit spikes must be [896, 610, 60, 14] (324 mirrored)"
		if lv.has("door_motion"):
			return "L090 must not carry door_motion"
	return ""


# Door 19 D19 (04 Dec 2026): number-array equality helper (JSON
# numbers arrive as float; nested arrays compare element-wise).
static func _d19_arr_eq(a: Variant, want: Array) -> bool:
	if typeof(a) != TYPE_ARRAY:
		return false
	var arr: Array = a
	if arr.size() != want.size():
		return false
	for i in range(arr.size()):
		if typeof(arr[i]) == TYPE_ARRAY and typeof(want[i]) == TYPE_ARRAY:
			if not _d19_arr_eq(arr[i], want[i]):
				return false
		elif not _is_num(arr[i]) or absf(float(arr[i]) - float(want[i])) > 0.01:
			return false
	return true


static func _validate_d19_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L091", "L092", "L093", "L094", "L095"]:
		return ""
	if int(lv.get("palette", -1)) != 62:
		return "Door 19 levels must use palette 62"
	var lifts: Array = []
	var popups: Array = []
	var rise_slide: Variant = null
	var pit_fill: Variant = null
	var spikes: Array = []
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "lift":
			lifts.append(p)
		elif k == "popup":
			popups.append(p)
		elif k == "rise_slide":
			rise_slide = p
		elif k == "pit_fill":
			pit_fill = p
	for h in (lv.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		if str((h as Dictionary).get("type", "")) == "spikes":
			spikes.append(h)
	if lid == "L091":
		if rise_slide == null or pit_fill == null:
			return "L091 needs exactly one rise_slide and one pit_fill"
		if not lifts.is_empty() or not popups.is_empty():
			return "L091 carries no lifts / popups"
		if spikes.size() != 2:
			return "L091 needs exactly two spike rects"
		var rs: Dictionary = rise_slide
		var r_rs := Rect2(float(rs.get("x", -1)), float(rs.get("y", -1)), float(rs.get("w", -1)), float(rs.get("h", -1)))
		if r_rs != Rect2(568, 334, 144, 100):
			return "L091 rise_slide must be [568, 334, 144, 100] (self-mirroring)"
		# Door 19 rev. 3.5 D19-12: two-phase rise -- the block
		# rests hidden below the walkway (top y334) and slow-fills
		# to it (fill_h 90 at fill_v 90) on the fill trigger, dwells
		# fill_dwell_s, then the fast rise. fill_v / fill_dwell_s
		# are UNSCALED in nightmare (D19-NM-2 extension); the
		# fill_trigger mirrors (x 1024 -> 256, dir flips) -- the
		# mirror form is accepted here because the game validates
		# the mirrored dict at load (D19-FIX2a pattern).
		if absf(float(rs.get("fill_h", -1)) - 90.0) > 0.01:
			return "L091 rise_slide fill_h must be 90"
		if absf(float(rs.get("fill_v", -1)) - 90.0) > 0.01:
			return "L091 rise_slide fill_v must be 90"
		if absf(float(rs.get("fill_dwell_s", -1)) - 0.3) > 0.01:
			return "L091 rise_slide fill_dwell_s must be 0.3"
		var ftr: Variant = rs.get("fill_trigger", null)
		if typeof(ftr) != TYPE_DICTIONARY:
			return "L091 rise_slide fill_trigger must be an object"
		if str((ftr as Dictionary).get("kind", "")) != "hero_cx":
			return "L091 rise_slide fill_trigger kind must be 'hero_cx'"
		var _fx := float((ftr as Dictionary).get("x", -1))
		var _fd := str((ftr as Dictionary).get("dir", ""))
		if not ((absf(_fx - 1024.0) <= 0.01 and _fd == "left") \
				or (absf(_fx - 256.0) <= 0.01 and _fd == "right")):
			return "L091 rise_slide fill_trigger must be {x 1024, dir left} (mirror {x 256, dir right})"
		if absf(float((ftr as Dictionary).get("feet_max", -1)) - 280.0) > 0.01:
			return "L091 rise_slide fill_trigger feet_max must be 280"
		var pf: Dictionary = pit_fill
		var r_pf := Rect2(float(pf.get("x", -1)), float(pf.get("y", -1)), float(pf.get("w", -1)), float(pf.get("h", -1)))
		if r_pf != Rect2(806, 244, 146, 190) and r_pf != Rect2(328, 244, 146, 190):
			return "L091 pit_fill must be [806, 244, 146, 190] (328 mirrored)"
		for sp in spikes:
			var r_sp: Dictionary = sp
			var r := Rect2(float(r_sp.get("x", -1)), float(r_sp.get("y", -1)), float(r_sp.get("w", -1)), float(r_sp.get("h", -1)))
			if r != Rect2(568, 322, 140, 12) and r != Rect2(806, 612, 144, 12) \
					and r != Rect2(572, 322, 140, 12) and r != Rect2(330, 612, 144, 12):
				return "L091 spikes must be [568, 322, 140, 12] / [806, 612, 144, 12] (mirrors 572 / 330)"
			if str(r_sp.get("dir", "")) != "up" or not bool(r_sp.get("lethal", false)):
				return "L091 spikes must be up + lethal"
			if int(r_sp.get("teeth_h", -1)) != 12 or int(r_sp.get("teeth_n", -1)) != 9:
				return "L091 spikes must be teeth_h 12 / teeth_n 9"
	elif lid == "L092":
		if lifts.size() != 3:
			return "L092 needs exactly three lifts"
		if not popups.is_empty() or rise_slide != null or pit_fill != null:
			return "L092 carries no popups / rise_slide / pit_fill"
		if not spikes.is_empty():
			return "L092 carries no hazards at all"
		var want_b := [Rect2(278, 482, 48, 194), Rect2(460, 482, 60, 194), Rect2(664, 482, 140, 194)]
		var want_bm := [Rect2(954, 482, 48, 194), Rect2(760, 482, 60, 194), Rect2(476, 482, 140, 194)]
		for li in lifts:
			var ld: Dictionary = li
			var rl := Rect2(float(ld.get("x", -1)), float(ld.get("y", -1)), float(ld.get("w", -1)), float(ld.get("h", -1)))
			if not want_b.has(rl) and not want_bm.has(rl):
				return "L092 lifts must be [278, 482, 48, 194] / [460, 482, 60, 194] / [664, 482, 140, 194] (mirrors 954 / 760 / 476)"
			if str(ld.get("profile", "")) != "accel":
				return "L092 lifts must be profile 'accel'"
			# Door 19 D19-FIX2a (04 Dec 2026): the accel / v0 checks
			# accept the nightmare mirror forms too (accel /(0.65^2)
			# -> 712 / 715, v0 /0.65 -> 111) -- the game validates
			# the mirrored dict at load (game.gd:197), so the
			# validator must not reject its own transform's output.
			# (D18 precedent: level_data.gd:4134 sink_rate 30 / 30/0.65.)
			var lacc := float(ld.get("accel", -1))
			if absf(lacc - 301.0) > 0.01 and absf(lacc - 302.0) > 0.01 \
					and absf(lacc - 301.0 / (0.65 * 0.65)) > 0.01 and absf(lacc - 302.0 / (0.65 * 0.65)) > 0.01:
				return "L092 lift accel must be 301 / 302 (mirrors 712 / 715)"
			if absf(float(ld.get("v0", -1)) - 72.0) > 0.01 and absf(float(ld.get("v0", -1)) - 72.0 / 0.65) > 0.01:
				return "L092 lift v0 must be 72 (mirror 111)"
			# Door 19 rev. 3.5 D19-11 / rev. 3.6 D19-17: the G1 block
			# AND the two pistons EXIT the frame (top_y -194 -- the
			# Verifier's win-attempt track has G1 GONE at ts 77.0;
			# the Skeptic's win-attempt scan has P1 GONE 77.600-79.0
			# and P2 GONE 81.000-82.0 after ~0.27 s top-0 crossings;
			# the rev. 3.5 "piston latch unobserved / top_y 0 stands"
			# premise is WITHDRAWN).
			if rl == Rect2(278, 482, 48, 194) or rl == Rect2(954, 482, 48, 194):
				if absf(float(ld.get("top_y", -1)) - (-194.0)) > 0.01:
					return "L092 G1 block top_y must be -194"
			elif absf(float(ld.get("top_y", -1)) - (-194.0)) > 0.01:
				return "L092 piston top_y must be -194"
			if str(ld.get("trigger", "")) != "stand":
				return "L092 lift trigger must be 'stand'"
			if str(ld.get("reset", "")) != "on_retry":
				return "L092 lift reset must be 'on_retry'"
	elif lid == "L093":
		if popups.size() != 4:
			return "L093 needs exactly four popups"
		if not lifts.is_empty() or rise_slide != null or pit_fill != null:
			return "L093 carries no lifts / rise_slide / pit_fill"
		if not spikes.is_empty():
			return "L093 carries no hazards at all"
		var want_p := [Rect2(424, 290, 44, 98), Rect2(520, 290, 44, 98), Rect2(664, 290, 44, 98), Rect2(904, 290, 44, 98)]
		var want_pm := [Rect2(812, 290, 44, 98), Rect2(716, 290, 44, 98), Rect2(572, 290, 44, 98), Rect2(332, 290, 44, 98)]
		for pi in popups:
			var pd: Dictionary = pi
			var rp := Rect2(float(pd.get("x", -1)), float(pd.get("y", -1)), float(pd.get("w", -1)), float(pd.get("h", -1)))
			if not want_p.has(rp) and not want_pm.has(rp):
				return "L093 popups must be the four swept rects [424/520/664/904, 290, 44, 98] (mirrors 812/716/572/332)"
			if absf(float(pd.get("rise_h", -1)) - 98.0) > 0.01:
				return "L093 popup rise_h must be 98"
			# D19-FIX2a: accept the nightmare mirror forms too
			# (rise_v /0.65 -> 786, hold_s x0.65 -> 0.205,
			# retract_v /0.65 -> 937) -- see the L092 note above.
			if absf(float(pd.get("rise_v", -1)) - 511.0) > 0.01 and absf(float(pd.get("rise_v", -1)) - 511.0 / 0.65) > 0.01:
				return "L093 popup rise_v must be 511 (mirror 786)"
			if absf(float(pd.get("hold_s", -1)) - 0.315) > 0.01 and absf(float(pd.get("hold_s", -1)) - 0.315 * 0.65) > 0.01:
				return "L093 popup hold_s must be 0.315 (mirror 0.205)"
			if absf(float(pd.get("retract_v", -1)) - 609.0) > 0.01 and absf(float(pd.get("retract_v", -1)) - 609.0 / 0.65) > 0.01:
				return "L093 popup retract_v must be 609 (mirror 937)"
			var trg: Variant = pd.get("trigger", null)
			if typeof(trg) != TYPE_DICTIONARY:
				return "L093 popup trigger must be an object"
			if str((trg as Dictionary).get("kind", "")) != "proximity":
				return "L093 popup trigger kind must be 'proximity'"
			if absf(float((trg as Dictionary).get("dist_px", -1)) - 50.0) > 0.01:
				return "L093 popup trigger dist_px must be 50"
			if str(pd.get("reset", "")) != "on_respawn":
				return "L093 popup reset must be 'on_respawn'"
	elif lid == "L094":
		if lifts.size() != 4:
			return "L094 needs exactly four lifts"
		if not popups.is_empty() or rise_slide != null or pit_fill != null:
			return "L094 carries no popups / rise_slide / pit_fill"
		if not spikes.is_empty():
			return "L094 carries no hazards at all"
		var want_l := [Rect2(232, 578, 46, 142), Rect2(616, 578, 46, 142), Rect2(1000, 578, 46, 480), Rect2(1146, 436, 42, 284)]
		var want_lm := [Rect2(1002, 578, 46, 142), Rect2(618, 578, 46, 142), Rect2(234, 578, 46, 480), Rect2(92, 436, 42, 284)]
		var carriers := 0
		for li2 in lifts:
			var ld2: Dictionary = li2
			var rl := Rect2(float(ld2.get("x", -1)), float(ld2.get("y", -1)), float(ld2.get("w", -1)), float(ld2.get("h", -1)))
			if not want_l.has(rl) and not want_lm.has(rl):
				return "L094 lifts must be [232/616, 578, 46, 142] + [1000, 578, 46, 480] + [1146, 436, 42, 284] (mirrors 1002/618/234/92)"
			if str(ld2.get("profile", "")) != "latch":
				return "L094 lifts must be profile 'latch'"
			if str(ld2.get("trigger", "")) != "proximity":
				return "L094 lift trigger must be 'proximity'"
			if str(ld2.get("reset", "")) != "on_death":
				return "L094 lift reset must be 'on_death'"
			if bool(ld2.get("carries_door", false)):
				carriers += 1
				if rl != Rect2(1146, 436, 42, 284) and rl != Rect2(92, 436, 42, 284):
					return "L094 only lift 6 carries the door"
				# D19-FIX2a: accept the nightmare mirror form too
				# (speed /0.65 -> 246) -- see the L092 note above.
				if absf(float(ld2.get("speed", -1)) - 160.0) > 0.01 and absf(float(ld2.get("speed", -1)) - 160.0 / 0.65) > 0.01:
					return "L094 lift 6 speed must be 160 (mirror 246)"
				if absf(float(ld2.get("top_y", -1)) - 194.0) > 0.01:
					return "L094 lift 6 top_y must be 194"
				if not _d19_arr_eq(ld2.get("plateaus"), [386, 290, 194]):
					return "L094 lift 6 plateaus must be [386, 290, 194]"
				if not _d19_arr_eq(ld2.get("burst_gaps"), [[230, 280], [614, 664], [998, 1048]]) \
						and not _d19_arr_eq(ld2.get("burst_gaps"), [[1000, 1050], [616, 666], [232, 282]]):
					return "L094 lift 6 burst_gaps must be [[230,280],[614,664],[998,1048]] (mirror [[1000,1050],[616,666],[232,282]])"
			elif rl == Rect2(1000, 578, 46, 480) or rl == Rect2(234, 578, 46, 480):
				# D19-FIX2a: accept the nightmare mirror forms too
				# (speed /0.65 -> 226, speed2 /0.65 -> 462,
				# pause_s x0.65 -> 0.13) -- see the L092 note above.
				# Door 19 rev. 3.5 D19-10: lift 5 never latches --
				# it exits the frame (top_y -480, block 480 tall);
				# F5's "top y60 stands" is WITHDRAWN.
				if absf(float(ld2.get("speed", -1)) - 147.0) > 0.01 and absf(float(ld2.get("speed", -1)) - 147.0 / 0.65) > 0.01:
					return "L094 lift 5 speed must be 147 (mirror 226)"
				if absf(float(ld2.get("speed2", -1)) - 300.0) > 0.01 and absf(float(ld2.get("speed2", -1)) - 300.0 / 0.65) > 0.01:
					return "L094 lift 5 speed2 must be 300 (mirror 462)"
				if absf(float(ld2.get("pause_y", -1)) - 386.0) > 0.01:
					return "L094 lift 5 pause_y must be 386"
				if absf(float(ld2.get("pause_s", -1)) - 0.2) > 0.01 and absf(float(ld2.get("pause_s", -1)) - 0.2 * 0.65) > 0.01:
					return "L094 lift 5 pause_s must be 0.2 (mirror 0.13)"
				if absf(float(ld2.get("top_y", -1)) - (-480.0)) > 0.01:
					return "L094 lift 5 top_y must be -480"
			else:
				# D19-FIX2a: accept the nightmare mirror forms too
				# (speed /0.65 -> 452 / 462) -- see the L092 note.
				if absf(float(ld2.get("speed", -1)) - 294.0) > 0.01 and absf(float(ld2.get("speed", -1)) - 300.0) > 0.01 \
						and absf(float(ld2.get("speed", -1)) - 294.0 / 0.65) > 0.01 and absf(float(ld2.get("speed", -1)) - 300.0 / 0.65) > 0.01:
					return "L094 lifts 1/3 speed must be 294 / 300 (mirrors 452 / 462)"
				if absf(float(ld2.get("top_y", -1)) - 194.0) > 0.01:
					return "L094 lifts 1/3 top_y must be 194"
		if carriers != 1:
			return "L094 needs exactly one carries_door lift"
		var dr: Dictionary = lv.get("door", {})
		if (absf(float(dr.get("x", -1)) - 1168.0) > 0.01 or absf(float(dr.get("y", -1)) - 432.0) > 0.01) \
				and (absf(float(dr.get("x", -1)) - 112.0) > 0.01 or absf(float(dr.get("y", -1)) - 432.0) > 0.01):
			return "L094 door must be stored at REST (1168, 432) (112 mirrored)"
	elif lid == "L095":
		if lifts.size() != 3:
			return "L095 needs exactly three lifts"
		if not popups.is_empty() or rise_slide != null or pit_fill != null:
			return "L095 carries no popups / rise_slide / pit_fill"
		if not spikes.is_empty():
			return "L095 carries no hazards at all"
		var seen_l1 := false
		var seen_l2 := false
		var seen_ledge := false
		for li3 in lifts:
			var ld3: Dictionary = li3
			var r3 := Rect2(float(ld3.get("x", -1)), float(ld3.get("y", -1)), float(ld3.get("w", -1)), float(ld3.get("h", -1)))
			if str(ld3.get("profile", "")) != "const":
				return "L095 lifts must be profile 'const'"
			if str(ld3.get("reset", "")) != "on_retry":
				return "L095 lift reset must be 'on_retry'"
			if r3 == Rect2(376, 580, 142, 140) or r3 == Rect2(762, 580, 142, 140):
				seen_l1 = true
				# D19-FIX2a: accept the nightmare mirror form too
				# (speed /0.65 -> 65) -- see the L092 note above.
				if absf(float(ld3.get("speed", -1)) - 42.0) > 0.01 and absf(float(ld3.get("speed", -1)) - 42.0 / 0.65) > 0.01:
					return "L095 lift 1 speed must be 42 (mirror 65)"
				if absf(float(ld3.get("top_y", -1)) - 98.0) > 0.01:
					return "L095 lift 1 top_y must be 98"
				if str(ld3.get("trigger", "")) != "stand":
					return "L095 lift 1 trigger must be 'stand'"
			elif r3 == Rect2(714, 96, 138, 144) or r3 == Rect2(428, 96, 138, 144):
				seen_l2 = true
				if absf(float(ld3.get("speed", -1)) - 42.0) > 0.01 and absf(float(ld3.get("speed", -1)) - 42.0 / 0.65) > 0.01:
					return "L095 lift 2 speed must be 42 (mirror 65)"
				if absf(float(ld3.get("top_y", -1)) - 580.0) > 0.01:
					return "L095 lift 2 top_y must be 580"
				if str(ld3.get("trigger", "")) != "stand":
					return "L095 lift 2 trigger must be 'stand'"
				# Rev. 3.3: lift 2 descends continuously to the
				# floor (top_y 580) and does NOT return (the rev.
				# 3.2 return_speed law was a misreading of a
				# separate rising disc -- see DESIGN-SPEC §2E).
			elif r3 == Rect2(855, 200, 49, 242) or r3 == Rect2(376, 200, 49, 242):
				seen_ledge = true
				# Door 19 fix round 1 (D19-FIX1): the E ledge
				# (DESIGN-SPEC rev. 3.2 §2E) -- speed 160 (NM
				# mirror 160/0.65 -> 246), top_y 286, trigger
				# 'near' with trigger_zone [700,280,860,340]
				# (mirror [420,280,580,340]).
				if absf(float(ld3.get("speed", -1)) - 160.0) > 0.01 and absf(float(ld3.get("speed", -1)) - 160.0 / 0.65) > 0.01:
					return "L095 ledge speed must be 160 (mirror 246)"
				if absf(float(ld3.get("top_y", -1)) - 286.0) > 0.01:
					return "L095 ledge top_y must be 286"
				if str(ld3.get("trigger", "")) != "near":
					return "L095 ledge trigger must be 'near'"
				if not _d19_arr_eq(ld3.get("trigger_zone"), [700, 280, 860, 340]) \
						and not _d19_arr_eq(ld3.get("trigger_zone"), [420, 280, 580, 340]):
					return "L095 ledge trigger_zone must be [700,280,860,340] (mirror [420,280,580,340])"
			else:
				return "L095 lifts must be [376, 580, 142, 140] / [714, 96, 138, 144] / [855, 200, 49, 242] (mirrors 762 / 428 / 376)"
		if not seen_l1 or not seen_l2 or not seen_ledge:
			return "L095 needs lift 1 + lift 2 + the ledge"
	return ""



# Door 20 D20 (05 Dec 2026): the Levers Mission composition
# (palette 63 + per-stage lever / solid / visual counts + exact
# shipped values, normal AND nightmare-mirror forms -- the game
# validates the mirrored dict at load, so the validator must
# accept its own transform's output, D19-FIX2a pattern).
# Mirrors tools/check_levels.py _check_d20_fields -- the two must
# never drift.
static func _validate_d20_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L096", "L097", "L098", "L099", "L100"]:
		return ""
	if int(lv.get("palette", -1)) != 63:
		return "Door 20 levels must use palette 63"
	var slabs: Array = []
	var rotors: Array = []
	var squares: Array = []
	var bridges: Array = []
	var swings: Array = []
	var solids: Array = []
	var visuals: Array = []
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "lever_slab":
			slabs.append(p)
		elif k == "lever_rotor":
			rotors.append(p)
		elif k == "lever_square":
			squares.append(p)
		elif k == "lever_bridge":
			bridges.append(p)
		elif k == "lever_swing":
			swings.append(p)
		elif k == "solid":
			solids.append(p)
		elif k == "visual":
			visuals.append(p)
	if not (lv.get("hazards", []) as Array).is_empty():
		return lid + " carries no hazards (D20)"

	# Door 20 D20-1 (05 Dec 2026): Array.sort() is a NO-OP on
	# Rect2 (no < operator -- the array stays in insertion
	# order), so every rect list below is sorted with this
	# explicit (x, y, w, h) comparator. (Found by the load
	# probe: L098 failed only because its builder order
	# [square, shelf, ramp] is not the sorted order.)
	var sort_rects := func(a: Rect2, b: Rect2) -> bool:
		if a.position.x != b.position.x:
			return a.position.x < b.position.x
		if a.position.y != b.position.y:
			return a.position.y < b.position.y
		if a.size.x != b.size.x:
			return a.size.x < b.size.x
		return a.size.y < b.size.y

	# Exact-rect helper (normal form, mirror form, or both).
	# `want` is a list of rects; `got` is the sorted list of
	# the level's rects for that kind.
	# (Kept inline per level below -- no shared helper, the
	# D19 pattern lists both forms explicitly.)
	if lid == "L096":
		if slabs.size() != 1:
			return "L096 needs exactly one lever_slab"
		var s0: Dictionary = slabs[0]
		var rs := Rect2(float(s0.get("x", -1)), float(s0.get("y", -1)), float(s0.get("w", -1)), float(s0.get("h", -1)))
		if rs != Rect2(0, 0, 179, 482) and rs != Rect2(1101, 0, 179, 482):
			return "L096 lever_slab must be [0, 0, 179, 482] (1101 mirrored)"
		var pv: Array = s0.get("pivot", [])
		if pv.size() != 2 or (Vector2(float(pv[0]), float(pv[1])) != Vector2(12, 262) and Vector2(float(pv[0]), float(pv[1])) != Vector2(1268, 262)):
			return "L096 slab pivot must be (12, 262) (1268 mirrored)"
		if absf(float(s0.get("omega_deg_s", 0)) - 25.1) > 0.01 and absf(float(s0.get("omega_deg_s", 0)) + 25.1) > 0.01:
			return "L096 slab omega must be 25.1 (mirror -25.1)"
		if absf(float(s0.get("sweep_deg", 0)) - 108.0) > 0.01:
			return "L096 slab sweep must be 108"
		if absf(float(s0.get("rest_s", 0)) - 0.86) > 0.01 or absf(float(s0.get("first_rest_s", 0)) - 1.38) > 0.01:
			return "L096 slab rest must be 0.86 / first 1.38"
		if str(s0.get("trigger", "")) != "load" or str(s0.get("crush", "")) != "leading":
			return "L096 slab trigger must be 'load', crush 'leading'"
		var want_solids := [Rect2(0, 484, 1280, 92), Rect2(1096, 0, 182, 720)]
		var want_solids_m := [Rect2(0, 484, 1280, 92), Rect2(2, 0, 182, 720)]
		var got_solids: Array = []
		for q in solids:
			got_solids.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		got_solids.sort_custom(sort_rects)
		want_solids.sort_custom(sort_rects)
		want_solids_m.sort_custom(sort_rects)
		if got_solids != want_solids and got_solids != want_solids_m:
			return "L096 solids must be the floor and the right wall (mirrors)"
		# D20-DATA-12 (fix cycle 1): the door posts are VISUAL.
		var got_vis: Array = []
		for q in visuals:
			got_vis.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		got_vis.sort_custom(sort_rects)
		var want_vis := [Rect2(14, 440, 6, 42), Rect2(54, 440, 6, 42)]
		var want_vis_m := [Rect2(1220, 440, 6, 42), Rect2(1260, 440, 6, 42)]
		want_vis.sort_custom(sort_rects)
		want_vis_m.sort_custom(sort_rects)
		if got_vis != want_vis and got_vis != want_vis_m:
			return "L096 visuals must be the door posts (D20-DATA-12, mirrors)"
		if not rotors.is_empty() or not squares.is_empty() or not bridges.is_empty() or not swings.is_empty():
			return "L096 carries no rotors/squares/bridges/swings"
		var dr: Dictionary = lv.get("door", {})
		if (Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(37, 480) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1243, 480)):
			return "L096 door must be (37, 480) (1243 mirrored)"
		var dd: Dictionary = lv.get("decoy_door", {})
		if (Vector2(float(dd.get("x", -1)), float(dd.get("y", -1))) != Vector2(1022, 480) and Vector2(float(dd.get("x", -1)), float(dd.get("y", -1))) != Vector2(258, 480)):
			return "L096 decoy_door must be (1022, 480) (258 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if (Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(252, 480) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1028, 480)):
			return "L096 spawn must be (252, 480) (1028 mirrored)"
	elif lid == "L097":
		if rotors.size() != 3:
			return "L097 needs exactly three lever_rotors"
		var want_rotors := [Rect2(132, 482, 336, 48), Rect2(470, 482, 336, 48), Rect2(804, 482, 336, 48)]
		var want_rotors_m := [Rect2(140, 482, 336, 48), Rect2(474, 482, 336, 48), Rect2(812, 482, 336, 48)]
		var got_rotors: Array = []
		var got_omegas: Array = []
		for q in rotors:
			got_rotors.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
			got_omegas.append(float((q as Dictionary).get("omega_deg_s", 0)))
		got_rotors.sort_custom(sort_rects)
		want_rotors.sort_custom(sort_rects)
		want_rotors_m.sort_custom(sort_rects)
		if got_rotors != want_rotors and got_rotors != want_rotors_m:
			return "L097 rotors must be [132, 482, 336, 48] / [470, 482, 336, 48] / [804, 482, 336, 48] (mirrors)"
		got_omegas.sort()
		if got_omegas != [-11.0, 13.0, 51.0] and got_omegas != [-51.0, -13.0, 11.0]:
			return "L097 rotor omegas must be [-11, 13, 51] (mirrors negated)"
		var want_s2 := [Rect2(0, 480, 132, 96), Rect2(1144, 480, 134, 48)]
		var want_s2_m := [Rect2(2, 480, 134, 48), Rect2(1148, 480, 132, 96)]
		var got_s2: Array = []
		for q in solids:
			got_s2.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		got_s2.sort_custom(sort_rects)
		want_s2.sort_custom(sort_rects)
		want_s2_m.sort_custom(sort_rects)
		if got_s2 != want_s2 and got_s2 != want_s2_m:
			return "L097 solids must be the left ledge and the right ledge (mirrors, D20-DATA-2)"
		if not slabs.is_empty() or not squares.is_empty() or not bridges.is_empty() or not swings.is_empty() or not visuals.is_empty():
			return "L097 carries no slabs/squares/bridges/swings/visuals"
		var dr2: Dictionary = lv.get("door", {})
		if (Vector2(float(dr2.get("x", -1)), float(dr2.get("y", -1))) != Vector2(1214, 480) and Vector2(float(dr2.get("x", -1)), float(dr2.get("y", -1))) != Vector2(66, 480)):
			return "L097 door must be (1214, 480) (66 mirrored)"
		var sp2: Dictionary = lv.get("spawn", {})
		if (Vector2(float(sp2.get("x", -1)), float(sp2.get("y", -1))) != Vector2(60, 480) and Vector2(float(sp2.get("x", -1)), float(sp2.get("y", -1))) != Vector2(1220, 480)):
			return "L097 spawn must be (60, 480) (1220 mirrored)"
	elif lid == "L098":
		if squares.size() != 3:
			return "L098 needs exactly three lever_squares (square + shelf + ramp)"
		# Door 20 fix round 1 (F-LA2): the ramp rect is the DEPLOYED
		# AABB of the rigid bar at -30 deg (x127.5-429.2, y219.2-403.8),
		# not the old telescoping diagonal's bbox. The old rect was the
		# deployed bbox too; the rest bar is [132, 387, 338, 18].
		var want_sq := [Rect2(127, 219, 303, 185), Rect2(472, 242, 332, 332), Rect2(1144, 384, 134, 24)]
		var want_sq_m := [Rect2(2, 384, 134, 24), Rect2(476, 242, 332, 332), Rect2(850, 219, 303, 185)]
		var got_sq: Array = []
		var got_parts: Array = []
		for q in squares:
			got_sq.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
			got_parts.append(str((q as Dictionary).get("part", "")))
		got_sq.sort_custom(sort_rects)
		want_sq.sort_custom(sort_rects)
		want_sq_m.sort_custom(sort_rects)
		if got_sq != want_sq and got_sq != want_sq_m:
			return "L098 squares must be [472, 242, 332, 332] + shelf [1144, 384, 134, 24] + ramp AABB [127, 219, 303, 185] (mirrors)"
		got_parts.sort()
		if got_parts != ["ramp", "shelf", "square"]:
			return "L098 lever_square parts must be exactly one 'square', one 'shelf' and one 'ramp'"
		var want_s3 := [Rect2(0, 384, 132, 336), Rect2(1144, 384, 134, 336)]
		var want_s3_m := [Rect2(2, 384, 134, 336), Rect2(1148, 384, 132, 336)]
		var got_s3: Array = []
		for q in solids:
			got_s3.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		got_s3.sort_custom(sort_rects)
		want_s3.sort_custom(sort_rects)
		want_s3_m.sort_custom(sort_rects)
		if got_s3 != want_s3 and got_s3 != want_s3_m:
			return "L098 solids must be the left mass and the right mass (mirrors)"
		if not slabs.is_empty() or not rotors.is_empty() or not bridges.is_empty() or not swings.is_empty() or not visuals.is_empty():
			return "L098 carries no slabs/rotors/bridges/swings/visuals"
		var dr3: Dictionary = lv.get("door", {})
		if (Vector2(float(dr3.get("x", -1)), float(dr3.get("y", -1))) != Vector2(1166, 384) and Vector2(float(dr3.get("x", -1)), float(dr3.get("y", -1))) != Vector2(114, 384)):
			return "L098 door must be (1166, 384) (114 mirrored)"
		var sp3: Dictionary = lv.get("spawn", {})
		if (Vector2(float(sp3.get("x", -1)), float(sp3.get("y", -1))) != Vector2(108, 384) and Vector2(float(sp3.get("x", -1)), float(sp3.get("y", -1))) != Vector2(1172, 384)):
			return "L098 spawn must be (108, 384) (1172 mirrored)"
	elif lid == "L099":
		if bridges.size() != 1:
			return "L099 needs exactly one lever_bridge"
		var b0: Dictionary = bridges[0]
		var rb := Rect2(float(b0.get("x", -1)), float(b0.get("y", -1)), float(b0.get("w", -1)), float(b0.get("h", -1)))
		if rb != Rect2(758, -48, 48, 288) and rb != Rect2(474, -48, 48, 288):
			return "L099 lever_bridge must be [758, -48, 48, 288] (474 mirrored)"
		if absf(float(b0.get("slide_target_cx", 0)) - 634.0) > 0.01 and absf(float(b0.get("slide_target_cx", 0)) - 646.0) > 0.01:
			return "L099 bridge slide_target_cx must be 634 (mirror 646)"
		var trg: Variant = b0.get("trigger", null)
		if typeof(trg) != TYPE_DICTIONARY:
			return "L099 bridge trigger must be an object"
		var tx := float((trg as Dictionary).get("x", -1))
		var td := str((trg as Dictionary).get("dir", ""))
		if not ((absf(tx - 860.0) <= 0.01 and td == "left") or (absf(tx - 420.0) <= 0.01 and td == "right")):
			return "L099 bridge trigger must be {x 860, dir left} (mirror {x 420, dir right})"
		var want_s4 := [Rect2(36, 242, 576, 44), Rect2(0, 532, 900, 44), Rect2(664, 242, 236, 246), Rect2(712, 488, 188, 88), Rect2(900, 242, 344, 44)]
		var want_s4_m := [Rect2(36, 242, 344, 44), Rect2(380, 242, 236, 246), Rect2(380, 488, 188, 88), Rect2(380, 532, 900, 44), Rect2(668, 242, 576, 44)]
		var got_s4: Array = []
		for q in solids:
			got_s4.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		got_s4.sort_custom(sort_rects)
		want_s4.sort_custom(sort_rects)
		want_s4_m.sort_custom(sort_rects)
		if got_s4 != want_s4 and got_s4 != want_s4_m:
			return "L099 solids must be the top floors (D20-DATA-15: left ends at x36, right at x1244), the centre mass split (D20-DATA-1) and the bottom floor (mirrors)"
		var want_v4 := [Rect2(0, 0, 36, 576), Rect2(48, 224, 28, 16), Rect2(238, 512, 32, 18), Rect2(1200, 224, 30, 16), Rect2(1240, 0, 38, 576)]
		var want_v4_m := [Rect2(2, 0, 38, 576), Rect2(50, 224, 30, 16), Rect2(1010, 512, 32, 18), Rect2(1204, 224, 28, 16), Rect2(1244, 0, 36, 576)]
		var got_v4: Array = []
		for q in visuals:
			got_v4.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		got_v4.sort_custom(sort_rects)
		want_v4.sort_custom(sort_rects)
		want_v4_m.sort_custom(sort_rects)
		if got_v4 != want_v4 and got_v4 != want_v4_m:
			return "L099 visuals must be the side walls (D20-DATA-15) + the three nubs (DATA-7, decor only)"
		if not slabs.is_empty() or not rotors.is_empty() or not squares.is_empty() or not swings.is_empty():
			return "L099 carries no slabs/rotors/squares/swings"
		var dr4: Dictionary = lv.get("door", {})
		if (Vector2(float(dr4.get("x", -1)), float(dr4.get("y", -1))) != Vector2(685, 530) and Vector2(float(dr4.get("x", -1)), float(dr4.get("y", -1))) != Vector2(595, 530)):
			return "L099 door must be (685, 530) (595 mirrored)"
		var sp4: Dictionary = lv.get("spawn", {})
		if (Vector2(float(sp4.get("x", -1)), float(sp4.get("y", -1))) != Vector2(1068, 240) and Vector2(float(sp4.get("x", -1)), float(sp4.get("y", -1))) != Vector2(212, 240)):
			return "L099 spawn must be (1068, 240) (212 mirrored)"
	elif lid == "L100":
		if swings.size() != 7:
			return "L100 needs exactly seven lever_swings (six bars + the hubs entry)"
		# Rev. 3.2 / DATA-19 (spec-fix round, SF2): the stack rect is
		# (0,541,276,24) — the old (0,534,276,30) sat 4.8 px too high.
		var want_sw := [Rect2(0, 541, 276, 24), Rect2(0, 541, 276, 24), Rect2(0, 541, 276, 24), Rect2(0, 541, 276, 24), Rect2(0, 541, 276, 24), Rect2(0, 541, 276, 24), Rect2(616, 242, 44, 44)]
		var want_sw_m := [Rect2(620, 242, 44, 44), Rect2(1004, 541, 276, 24), Rect2(1004, 541, 276, 24), Rect2(1004, 541, 276, 24), Rect2(1004, 541, 276, 24), Rect2(1004, 541, 276, 24), Rect2(1004, 541, 276, 24)]
		var got_sw: Array = []
		var got_idx: Array = []
		for q in swings:
			got_sw.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
			got_idx.append(int((q as Dictionary).get("bar_index", -99)))
		got_sw.sort_custom(sort_rects)
		want_sw.sort_custom(sort_rects)
		want_sw_m.sort_custom(sort_rects)
		if got_sw != want_sw and got_sw != want_sw_m:
			return "L100 swings must be six bars stacked at [0, 541, 276, 24] + the hubs entry at [616, 242, 44, 44] (mirrors)"
		got_idx.sort()
		if got_idx != [-1, 0, 1, 2, 3, 4, 5]:
			return "L100 swing bar_index values must be -1..5"
		var want_s5 := [Rect2(40, 240, 44, 46)]
		var want_s5_m := [Rect2(1196, 240, 44, 46)]
		var got_s5: Array = []
		for q in solids:
			got_s5.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
		if got_s5 != want_s5 and got_s5 != want_s5_m:
			return "L100 solids must be only the pedestal [40, 240, 44, 46] (1196 mirrored)"
		if not slabs.is_empty() or not rotors.is_empty() or not squares.is_empty() or not bridges.is_empty() or not visuals.is_empty():
			return "L100 carries no slabs/rotors/squares/bridges/visuals"
		var dr5: Dictionary = lv.get("door", {})
		if (Vector2(float(dr5.get("x", -1)), float(dr5.get("y", -1))) != Vector2(62, 240) and Vector2(float(dr5.get("x", -1)), float(dr5.get("y", -1))) != Vector2(1218, 240)):
			return "L100 door must be (62, 240) (1218 mirrored)"
		var sp5: Dictionary = lv.get("spawn", {})
		if (Vector2(float(sp5.get("x", -1)), float(sp5.get("y", -1))) != Vector2(108, 540) and Vector2(float(sp5.get("x", -1)), float(sp5.get("y", -1))) != Vector2(1172, 540)):
			return "L100 spawn must be (108, 540) (1172 mirrored, rev. 3.2 / DATA-19 — D20-DATA-10 superseded)"
	return ""

# Door 21 (06 Dec 2026): the Soko Mission composition
# (DESIGN-SPEC rev. 5.1 SS2/SS8). Mirrors
# tools/check_levels.py _check_d21_fields -- the two must
# never drift.
# Door 21 (06 Dec 2026): sorted Rect2 list of a platform array
# (for _validate_d21_fields). GDScript 4.3 does not resolve a
# lambda stored in a local var as a direct call, so this is a
# static helper instead of an inline lambda.
static func _d21_sorted_rects(ps: Array) -> Array:
	var out: Array = []
	for q in ps:
		out.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		if a.position.x != b.position.x:
			return a.position.x < b.position.x
		if a.position.y != b.position.y:
			return a.position.y < b.position.y
		if a.size.x != b.size.x:
			return a.size.x < b.size.x
		return a.size.y < b.size.y)
	return out


# Door 22 (09 Dec 2026, DESIGN-SPEC rev. 4): the Bomb Mission
# composition. Mirrors tools/check_levels.py _check_d22_fields --
# the two must never drift. All times are LEVEL-CLOCK times
# (video time minus the level start, D22-DATA-0); the mirror
# forms are the section-5 nightmare values (speeds x1.54, times
# x0.65, 1-decimal rounding, cx mirrored; the L110 slide_t is
# trigger-slaved: mirrored last bomb + 1.8 s).
# Door 22 (09 Dec 2026, DESIGN-SPEC rev. 4): the Bomb Mission
# composition. Mirrors tools/check_levels.py _check_d22_fields --
# the two must never drift. All times are LEVEL-CLOCK times
# (video time minus the level start, D22-DATA-0); the mirror
# forms are the section-5 nightmare values (speeds x1.54, times
# x0.65, 1-decimal rounding, cx mirrored; the L110 slide_t is
# trigger-slaved: mirrored last bomb + 1.8 s).
static func _d22_sorted_rects(ps: Array) -> Array:
	var out: Array = []
	for q in ps:
		out.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		if a.position.x != b.position.x:
			return a.position.x < b.position.x
		if a.position.y != b.position.y:
			return a.position.y < b.position.y
		return a.size.x < b.size.x)
	return out


static func _d22_deep_eq(a: Variant, b: Variant) -> bool:
	# Recursive equality with is_equal_approx for numbers (ints
	# and floats compare numerically), so the mirrored pins
	# accept nightmare.gd's rounded values.
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		return is_equal_approx(float(a), float(b))
	if typeof(a) != typeof(b):
		return false
	if typeof(a) == TYPE_ARRAY:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in range((a as Array).size()):
			if not _d22_deep_eq((a as Array)[i], (b as Array)[i]):
				return false
		return true
	if typeof(a) == TYPE_DICTIONARY:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in (a as Dictionary).keys():
			if not (b as Dictionary).has(k):
				return false
			if not _d22_deep_eq((a as Dictionary)[k], (b as Dictionary)[k]):
				return false
		return true
	return a == b


# Door 23 (10 Dec 2026, DESIGN-SPEC rev. 3): the Bullets
# Mission composition. Mirrors tools/check_levels.py
# _check_d23_fields -- the two must never drift. All times are
# LEVEL-CLOCK times (video time minus the level start,
# D23-DATA-0); the mirror forms are the section-5 nightmare
# values (speeds x1.54, times x0.65, 1-decimal rounding, cx
# mirrored; L113 gun_flip_times UNSCALED, door_flip_times x0.65,
# arrangements swapped).
static func _d23_sorted_rects(ps: Array) -> Array:
	var out: Array = []
	for q in ps:
		out.append(Rect2(float((q as Dictionary).get("x", -1)), float((q as Dictionary).get("y", -1)), float((q as Dictionary).get("w", -1)), float((q as Dictionary).get("h", -1))))
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		if a.position.x != b.position.x:
			return a.position.x < b.position.x
		if a.position.y != b.position.y:
			return a.position.y < b.position.y
		return a.size.x < b.size.x)
	return out


static func _d23_deep_eq(a: Variant, b: Variant) -> bool:
	# Recursive equality with is_equal_approx for numbers (ints
	# and floats compare numerically), so the mirrored pins
	# accept nightmare.gd's rounded values.
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		return is_equal_approx(float(a), float(b))
	if typeof(a) != typeof(b):
		return false
	if typeof(a) == TYPE_ARRAY:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in range((a as Array).size()):
			if not _d23_deep_eq((a as Array)[i], (b as Array)[i]):
				return false
		return true
	if typeof(a) == TYPE_DICTIONARY:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in (a as Dictionary).keys():
			if not (b as Dictionary).has(k):
				return false
			if not _d23_deep_eq((a as Dictionary)[k], (b as Dictionary)[k]):
				return false
		return true
	return a == b


static func _validate_d23_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L111", "L112", "L113", "L114", "L115"]:
		return ""
	if int(lv.get("palette", -1)) != 66:
		return "Door 23 levels must use palette 66"
	var solids: Array = []
	var visuals: Array = []
	var pads: Array = []
	var rows: Array = []
	var gates: Array = []
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "solid":
			solids.append(p)
		elif k == "visual":
			visuals.append(p)
		elif k == "spring_pad":
			pads.append(p)
		elif k == "dash_row":
			rows.append(p)
		elif k == "proximity_gate":
			gates.append(p)
	if lid == "L111":
		var want_solids := [Rect2(0.0, 340.0, 946.0, 42.0), Rect2(0.0, 484.0, 1278.0, 42.0), Rect2(528.0, 464.0, 26.0, 18.0), Rect2(1000.0, 340.0, 278.0, 42.0)]
		var want_solids_m := [Rect2(2.0, 340.0, 278.0, 42.0), Rect2(2.0, 484.0, 1278.0, 42.0), Rect2(334.0, 340.0, 946.0, 42.0), Rect2(726.0, 464.0, 26.0, 18.0)]
		if _d23_sorted_rects(solids) != want_solids and _d23_sorted_rects(solids) != want_solids_m:
			return "L111 solids must be the exact shipped rects (mirrors)"
		var want_visuals := [Rect2(1048.0, 384.0, 44.0, 42.0), Rect2(1048.0, 440.0, 44.0, 42.0)]
		var want_visuals_m := [Rect2(188.0, 384.0, 44.0, 42.0), Rect2(188.0, 440.0, 44.0, 42.0)]
		if _d23_sorted_rects(visuals) != want_visuals and _d23_sorted_rects(visuals) != want_visuals_m:
			return "L111 visuals must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1214, 484) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(66, 484):
			return "L111 door must be (1214, 484) (66, 484 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(60, 336) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1220, 336):
			return "L111 spawn must be (60, 336) (1220, 336 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 2:
			return "L111 needs exactly 2 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 1144, "y": 292, "w": 44, "h": 36, "tab": [1160, 328, 14, 10], "direction": "left", "lane_cy": 312, "bullet_size": [44, 32], "speed_px_s": 240, "cadence_s": 1.5, "spawn_cx": 1130, "despawn": "left_edge", "first_shot_t": 1.067, "reset_on_death": "pause_or_reset", "telegraph": {"dash_y": 290, "dash_w": 12, "dash_gap": 4, "dash_colour": "#214F67", "dash_x0": 176, "dash_x1": 300, "dash_h": 2}}) and not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 92, "y": 292, "w": 44, "h": 36, "tab": [106, 328, 14, 10], "direction": "right", "lane_cy": 312, "bullet_size": [44, 32], "speed_px_s": 369.6, "cadence_s": 1.0, "spawn_cx": 150, "despawn": "right_edge", "first_shot_t": 0.7, "reset_on_death": "pause_or_reset", "telegraph": {"dash_y": 290, "dash_w": 12, "dash_gap": 4, "dash_colour": "#214F67", "dash_x0": 980, "dash_x1": 1104, "dash_h": 2}}):
			return "L111 hazards[0] bullet_gun must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d23_deep_eq(hz1, {"type": "bullet_stream", "x": 0, "y": 440, "w": 44, "h": 32, "direction": "right", "lane_cy": 456, "bullet_size": [44, 32], "speed_px_s": 238, "cadence_s": 0.45, "spawn_cx": 10, "despawn": "right_edge", "start_t": 47.5, "start_trigger": "unresolved — timer_or_hero_x_le_546", "origin": "off_screen_left"}) and not _d23_deep_eq(hz1, {"type": "bullet_stream", "x": 1236, "y": 440, "w": 44, "h": 32, "direction": "left", "lane_cy": 456, "bullet_size": [44, 32], "speed_px_s": 366.5, "cadence_s": 0.3, "spawn_cx": 1270, "despawn": "left_edge", "start_t": 30.9, "start_trigger": "unresolved — timer_or_hero_x_ge_734", "origin": "off_screen_right"}):
			return "L111 hazards[1] bullet_stream must be the spec fields (mirrors)"
	if lid == "L112":
		var want_solids := [Rect2(0.0, 436.0, 1278.0, 186.0), Rect2(712.0, 292.0, 566.0, 42.0), Rect2(712.0, 336.0, 378.0, 46.0), Rect2(1240.0, 336.0, 38.0, 46.0)]
		var want_solids_m := [Rect2(2.0, 292.0, 566.0, 42.0), Rect2(2.0, 336.0, 38.0, 46.0), Rect2(2.0, 436.0, 1278.0, 186.0), Rect2(190.0, 336.0, 378.0, 46.0)]
		if _d23_sorted_rects(solids) != want_solids and _d23_sorted_rects(solids) != want_solids_m:
			return "L112 solids must be the exact shipped rects (mirrors)"
		# Door 23 fix round (10 Dec 2026, DESIGN-SPEC rev. 4,
		# D23-15): the lower-mid rects are kind `visual`.
		var want_visuals := [Rect2(1000.0, 384.0, 90.0, 38.0), Rect2(1240.0, 384.0, 38.0, 38.0)]
		var want_visuals_m := [Rect2(2.0, 384.0, 38.0, 38.0), Rect2(190.0, 384.0, 90.0, 38.0)]
		if _d23_sorted_rects(visuals) != want_visuals and _d23_sorted_rects(visuals) != want_visuals_m:
			return "L112 visuals must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1166, 436) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(114, 436):
			return "L112 door must be (1166, 436) (114, 436 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1020, 288) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(260, 288):
			return "L112 spawn must be (1020, 288) (260, 288 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 1:
			return "L112 needs exactly 1 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 40, "y": 388, "w": 42, "h": 34, "tab": [56, 424, 10, 10], "direction": "right", "lane_cy": 408, "bullet_size": [44, 32], "speed_px_s_fast": 300, "speed_px_s_slow": 240, "slow_rule": "hero_cx_ge_900_at_fire", "shot_times": [9.0, 13.7, 17.8, 21.8, 25.7, 32.933, 36.167, 39.7, 43.7, 53.733], "cadence_s": null, "cadence_status": "irregular — explicit shot_times authoritative", "spawn_cx": 100, "despawn": "right_edge", "first_shot_t": 9.0, "reset_on_death": "pause_or_reset"}) and not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 1198, "y": 388, "w": 42, "h": 34, "tab": [1214, 424, 10, 10], "direction": "left", "lane_cy": 408, "bullet_size": [44, 32], "speed_px_s_fast": 462.0, "speed_px_s_slow": 369.6, "slow_rule": "hero_cx_le_380_at_fire", "shot_times": [5.9, 8.9, 11.6, 14.2, 16.7, 21.4, 23.5, 25.8, 28.4, 34.9], "cadence_s": null, "cadence_status": "irregular — explicit shot_times authoritative", "spawn_cx": 1180, "despawn": "left_edge", "first_shot_t": 5.9, "reset_on_death": "pause_or_reset"}):
			return "L112 hazards[0] bullet_gun must be the spec fields (mirrors)"
	if lid == "L113":
		var want_solids := [Rect2(0.0, 100.0, 276.0, 42.0), Rect2(0.0, 196.0, 948.0, 42.0), Rect2(0.0, 292.0, 278.0, 42.0), Rect2(0.0, 388.0, 948.0, 42.0), Rect2(0.0, 484.0, 1278.0, 42.0), Rect2(326.0, 100.0, 952.0, 42.0), Rect2(326.0, 292.0, 626.0, 42.0), Rect2(994.0, 292.0, 284.0, 42.0), Rect2(998.0, 196.0, 280.0, 42.0), Rect2(998.0, 388.0, 280.0, 42.0)]
		var want_solids_m := [Rect2(2.0, 100.0, 952.0, 42.0), Rect2(2.0, 196.0, 280.0, 42.0), Rect2(2.0, 292.0, 284.0, 42.0), Rect2(2.0, 388.0, 280.0, 42.0), Rect2(2.0, 484.0, 1278.0, 42.0), Rect2(328.0, 292.0, 626.0, 42.0), Rect2(332.0, 196.0, 948.0, 42.0), Rect2(332.0, 388.0, 948.0, 42.0), Rect2(1002.0, 292.0, 278.0, 42.0), Rect2(1004.0, 100.0, 276.0, 42.0)]
		if _d23_sorted_rects(solids) != want_solids and _d23_sorted_rects(solids) != want_solids_m:
			return "L113 solids must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1214, 484) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(66, 484):
			return "L113 door must be (1214, 484) (66, 484 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(306, 100) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(974, 100):
			return "L113 spawn must be (306, 100) (974, 100 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 3:
			return "L113 needs exactly 3 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 1192, "y": 50, "w": 44, "h": 36, "tab": [1207, 88, 14, 10], "direction": "left", "lane_cy": 71, "bullet_size": [44, 32], "speed_px_s": 360, "spawn_cx": 1176, "despawn": "left_edge"}) and not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 44, "y": 50, "w": 44, "h": 36, "tab": [59, 88, 14, 10], "direction": "right", "lane_cy": 71, "bullet_size": [44, 32], "speed_px_s": 554.4, "spawn_cx": 104, "despawn": "right_edge"}):
			return "L113 hazards[0] bullet_gun must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d23_deep_eq(hz1, {"type": "bullet_volley", "x": 0, "y": 55, "w": 1280, "h": 32, "lanes": [{"cy": 71, "dir": "left", "spawn_cx": 1176}, {"cy": 167, "dir": "right", "spawn_cx": 100}, {"cy": 263, "dir": "by_arrangement", "spawn_cx": "by_arrangement"}, {"cy": 360, "dir": "by_arrangement", "spawn_cx": "by_arrangement"}], "bullet_size": [44, 32], "speed_px_s": 360, "volley_times": [5.633, 8.6, 12.5, 18.7, 21.7, 28.1, 31.2, 37.2, 40.2, 44.2, 47.4, 58.2, 61.1, 65.1, 69.1], "interval_s": 3.0}) and not _d23_deep_eq(hz1, {"type": "bullet_volley", "x": 0, "y": 55, "w": 1280, "h": 32, "lanes": [{"cy": 71, "dir": "right", "spawn_cx": 104}, {"cy": 167, "dir": "left", "spawn_cx": 1180}, {"cy": 263, "dir": "by_arrangement", "spawn_cx": "by_arrangement"}, {"cy": 360, "dir": "by_arrangement", "spawn_cx": "by_arrangement"}], "bullet_size": [44, 32], "speed_px_s": 554.4, "volley_times": [3.7, 5.6, 8.1, 12.2, 14.1, 18.3, 20.3, 24.2, 26.1, 28.7, 30.8, 37.8, 39.7, 42.3, 44.9], "interval_s": 2.0}):
			return "L113 hazards[1] bullet_volley must be the spec fields (mirrors)"
		var hz2: Dictionary = (lv.get("hazards", []) as Array)[2]
		if not _d23_deep_eq(hz2, {"type": "bullet_lane5", "x": 1154, "y": 440, "w": 44, "h": 32, "lane_cy": 456, "direction": "left", "bullet_size": [44, 32], "speed_px_s": 360, "spawn_cx": 1176, "active_from_t": 51.8, "gun": "unresolved", "cadence_s": null, "cadence_status": "unresolved"}) and not _d23_deep_eq(hz2, {"type": "bullet_lane5", "x": 82, "y": 440, "w": 44, "h": 32, "lane_cy": 456, "direction": "right", "bullet_size": [44, 32], "speed_px_s": 554.4, "spawn_cx": 104, "active_from_t": 33.7, "gun": "unresolved", "cadence_s": null, "cadence_status": "unresolved"}):
			return "L113 hazards[2] bullet_lane5 must be the spec fields (mirrors)"
		var ms: Dictionary = lv.get("mirror_state", {})
		if not _d23_deep_eq(ms, {"initial": "A", "gun_flip_times": [11.533, 17.0, 27.133, 35.333, 43.167, 55.1, 64.1], "door_flip_times": [51.6, 55.167, 72.867], "gun_flip_trigger": "hero_leftward_crossing_x646_bar3 + flip_on_death_blank_after_crossing", "door_flip_trigger": "unresolved", "arrangement_a": {"gun_bar2": {"side": "right", "rect": [1199, 238, 46, 48]}, "gun_bar3": {"side": "left", "rect": [34, 334, 36, 48]}, "gap_block": {"side": "right", "rect": [953, 291, 40, 44]}, "door": {"side": "right", "rect": [1198, 440, 32, 38]}}, "arrangement_b": {"gun_bar2": {"side": "left", "rect": [38, 238, 44, 48]}, "gun_bar3": {"side": "right", "rect": [1177, 334, 46, 48]}, "gap_block": {"side": "left", "rect": [279, 291, 46, 44]}, "door": {"side": "left", "rect": [94, 440, 32, 38]}}}) and not _d23_deep_eq(ms, {"initial": "B", "gun_flip_times": [11.533, 17.0, 27.133, 35.333, 43.167, 55.1, 64.1], "door_flip_times": [33.5, 35.9, 47.4], "gun_flip_trigger": "hero_rightward_crossing_x634_bar3 + flip_on_death_blank_after_crossing", "door_flip_trigger": "unresolved", "arrangement_a": {"gun_bar2": {"side": "right", "rect": [1198, 238, 44, 48]}, "gun_bar3": {"side": "left", "rect": [57, 334, 46, 48]}, "gap_block": {"side": "right", "rect": [955, 291, 46, 44]}, "door": {"side": "right", "rect": [1154, 440, 32, 38]}}, "arrangement_b": {"gun_bar2": {"side": "left", "rect": [35, 238, 46, 48]}, "gun_bar3": {"side": "right", "rect": [1210, 334, 36, 48]}, "gap_block": {"side": "left", "rect": [287, 291, 40, 44]}, "door": {"side": "left", "rect": [50, 440, 32, 38]}}}):
			return "L113 mirror_state must be the spec state (initial A, 7 gun flips, 3 door flips, arrangements A/B; mirrors B, unscaled gun flips, x0.65 door flips)"
	if lid == "L114":
		var want_solids := [Rect2(0.0, 0.0, 82.0, 530.0), Rect2(0.0, 146.0, 226.0, 44.0), Rect2(0.0, 436.0, 994.0, 42.0), Rect2(0.0, 532.0, 1278.0, 42.0), Rect2(340.0, 512.0, 18.0, 18.0), Rect2(1052.0, 514.0, 38.0, 16.0), Rect2(1144.0, 388.0, 134.0, 46.0), Rect2(1160.0, 378.0, 10.0, 8.0), Rect2(1192.0, 0.0, 86.0, 530.0)]
		var want_solids_m := [Rect2(2.0, 0.0, 86.0, 530.0), Rect2(2.0, 388.0, 134.0, 46.0), Rect2(2.0, 532.0, 1278.0, 42.0), Rect2(110.0, 378.0, 10.0, 8.0), Rect2(190.0, 514.0, 38.0, 16.0), Rect2(286.0, 436.0, 994.0, 42.0), Rect2(922.0, 512.0, 18.0, 18.0), Rect2(1054.0, 146.0, 226.0, 44.0), Rect2(1198.0, 0.0, 82.0, 530.0)]
		if _d23_sorted_rects(solids) != want_solids and _d23_sorted_rects(solids) != want_solids_m:
			return "L114 solids must be the exact shipped rects (mirrors)"
		var want_pads := [Rect2(903.0, 401.0, 50.0, 4.0), Rect2(1047.0, 496.0, 50.0, 4.0)]
		var want_pads_m := [Rect2(183.0, 496.0, 50.0, 4.0), Rect2(327.0, 401.0, 50.0, 4.0)]
		if _d23_sorted_rects(pads) != want_pads and _d23_sorted_rects(pads) != want_pads_m:
			return "L114 pads must be the exact shipped rects (mirrors)"
		var want_rows := [Rect2(140.0, 98.0, 420.0, 4.0), Rect2(236.0, 194.0, 902.0, 4.0), Rect2(284.0, 242.0, 804.0, 4.0), Rect2(476.0, 290.0, 516.0, 4.0), Rect2(524.0, 338.0, 180.0, 4.0), Rect2(572.0, 146.0, 468.0, 4.0)]
		var want_rows_m := [Rect2(142.0, 194.0, 902.0, 4.0), Rect2(192.0, 242.0, 804.0, 4.0), Rect2(240.0, 146.0, 468.0, 4.0), Rect2(288.0, 290.0, 516.0, 4.0), Rect2(576.0, 338.0, 180.0, 4.0), Rect2(720.0, 98.0, 420.0, 4.0)]
		if _d23_sorted_rects(rows) != want_rows and _d23_sorted_rects(rows) != want_rows_m:
			return "L114 rows must be the exact shipped rects (mirrors)"
		var want_gates := [Rect2(952.0, 482.0, 46.0, 44.0)]
		var want_gates_m := [Rect2(282.0, 482.0, 46.0, 44.0)]
		if _d23_sorted_rects(gates) != want_gates and _d23_sorted_rects(gates) != want_gates_m:
			return "L114 gates must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(159, 146) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1121, 146):
			return "L114 door must be (159, 146) (1121, 146 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(444, 528) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(836, 528):
			return "L114 spawn must be (444, 528) (836, 528 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 3:
			return "L114 needs exactly 3 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 0, "y": 488, "w": 44, "h": 32, "direction": "right", "lane_cy": 504, "bullet_size": [44, 32], "speed_px_s": 590, "spawn_cx": 126, "despawn_cx": 1024, "cadence_s": 5.4, "first_shot_t": 2.7, "reset_on_death": "pause_or_reset", "origin": "left_wall"}) and not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 1236, "y": 488, "w": 44, "h": 32, "direction": "left", "lane_cy": 504, "bullet_size": [44, 32], "speed_px_s": 908.6, "spawn_cx": 1154, "despawn_cx": 256, "cadence_s": 3.5, "first_shot_t": 1.8, "reset_on_death": "pause_or_reset", "origin": "right_wall"}):
			return "L114 hazards[0] bullet_gun must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d23_deep_eq(hz1, {"type": "bullet_drift", "x": 900, "y": 100, "w": 100, "h": 16, "bullet_size": [44, 32], "speed_px_s": 110, "directions": "both", "path": "diagonal", "vy_range_px_s": [-60, 60], "cy_range": [116, 430], "spawn_x_range": [900, 1000], "spawn": "unresolved", "cadence_s": null, "cadence_status": "unresolved"}) and not _d23_deep_eq(hz1, {"type": "bullet_drift", "x": 280, "y": 100, "w": 100, "h": 16, "bullet_size": [44, 32], "speed_px_s": 169.4, "directions": "both", "path": "diagonal", "vy_range_px_s": [-92.4, 92.4], "cy_range": [116, 430], "spawn_x_range": [280, 380], "spawn": "unresolved", "cadence_s": null, "cadence_status": "unresolved"}):
			return "L114 hazards[1] bullet_drift must be the spec fields (mirrors)"
		var hz2: Dictionary = (lv.get("hazards", []) as Array)[2]
		if not _d23_deep_eq(hz2, {"type": "bullet_dashrow", "x": 0, "y": 322, "w": 44, "h": 82, "bullet_size": [44, 32], "speed_px_s": 115, "path": "diagonal", "vy_range_px_s": [-60, 60], "lanes": [{"cy": 338, "dir": "right"}, {"cy": 372, "dir": "right"}, {"cy": 388, "dir": "left"}], "spawn": "unresolved", "cadence_s": null, "cadence_status": "unresolved"}) and not _d23_deep_eq(hz2, {"type": "bullet_dashrow", "x": 1236, "y": 322, "w": 44, "h": 82, "bullet_size": [44, 32], "speed_px_s": 177.1, "path": "diagonal", "vy_range_px_s": [-92.4, 92.4], "lanes": [{"cy": 338, "dir": "left"}, {"cy": 372, "dir": "left"}, {"cy": 388, "dir": "right"}], "spawn": "unresolved", "cadence_s": null, "cadence_status": "unresolved"}):
			return "L114 hazards[2] bullet_dashrow must be the spec fields (mirrors)"
		var _pb9: Dictionary = {"kind": "proximity_gate", "x": 952, "y": 482, "w": 46, "h": 44, "rect": [952, 482, 46, 44], "vanish_cx": 930, "reappear_on_respawn": true, "solid_while_present": "unproven"}
		var _pbm9: Dictionary = {"kind": "proximity_gate", "x": 282, "y": 482, "w": 46, "h": 44, "rect": [952, 482, 46, 44], "vanish_cx": 930, "reappear_on_respawn": true, "solid_while_present": "unproven"}
		var _found_pb9 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "proximity_gate":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(952, 482, 46, 44) and _d23_deep_eq(_qd, _pb9):
					_found_pb9 = true
				if _qr == Rect2(282, 482, 46, 44) and _d23_deep_eq(_qd, _pbm9):
					_found_pb9 = true
		if not _found_pb9:
			return "L114 proximity_gate [952, 482, 46, 44] must be the spec fields (mirrors)"
		var _pb10: Dictionary = {"kind": "dash_row", "x": 140, "y": 98, "w": 420, "h": 4, "row_y": 98, "segments": [{"x0": 140, "x1": 176}, {"x0": 428, "x1": 560}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _pbm10: Dictionary = {"kind": "dash_row", "x": 720, "y": 98, "w": 420, "h": 4, "row_y": 98, "segments": [{"x0": 720, "x1": 852}, {"x0": 1104, "x1": 1140}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _found_pb10 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "dash_row":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(140, 98, 420, 4) and _d23_deep_eq(_qd, _pb10):
					_found_pb10 = true
				if _qr == Rect2(720, 98, 420, 4) and _d23_deep_eq(_qd, _pbm10):
					_found_pb10 = true
		if not _found_pb10:
			return "L114 dash_row [140, 98, 420, 4] must be the spec fields (mirrors)"
		var _pb11: Dictionary = {"kind": "dash_row", "x": 572, "y": 146, "w": 468, "h": 4, "row_y": 146, "segments": [{"x0": 572, "x1": 656}, {"x0": 812, "x1": 1040}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _pbm11: Dictionary = {"kind": "dash_row", "x": 240, "y": 146, "w": 468, "h": 4, "row_y": 146, "segments": [{"x0": 240, "x1": 468}, {"x0": 624, "x1": 708}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _found_pb11 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "dash_row":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(572, 146, 468, 4) and _d23_deep_eq(_qd, _pb11):
					_found_pb11 = true
				if _qr == Rect2(240, 146, 468, 4) and _d23_deep_eq(_qd, _pbm11):
					_found_pb11 = true
		if not _found_pb11:
			return "L114 dash_row [572, 146, 468, 4] must be the spec fields (mirrors)"
		var _pb12: Dictionary = {"kind": "dash_row", "x": 236, "y": 194, "w": 902, "h": 4, "row_y": 194, "segments": [{"x0": 236, "x1": 320}, {"x0": 524, "x1": 608}, {"x0": 764, "x1": 800}, {"x0": 860, "x1": 1138}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _pbm12: Dictionary = {"kind": "dash_row", "x": 142, "y": 194, "w": 902, "h": 4, "row_y": 194, "segments": [{"x0": 142, "x1": 420}, {"x0": 480, "x1": 516}, {"x0": 672, "x1": 756}, {"x0": 960, "x1": 1044}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _found_pb12 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "dash_row":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(236, 194, 902, 4) and _d23_deep_eq(_qd, _pb12):
					_found_pb12 = true
				if _qr == Rect2(142, 194, 902, 4) and _d23_deep_eq(_qd, _pbm12):
					_found_pb12 = true
		if not _found_pb12:
			return "L114 dash_row [236, 194, 902, 4] must be the spec fields (mirrors)"
		var _pb13: Dictionary = {"kind": "dash_row", "x": 284, "y": 242, "w": 804, "h": 4, "row_y": 242, "segments": [{"x0": 284, "x1": 368}, {"x0": 476, "x1": 560}, {"x0": 956, "x1": 1088}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _pbm13: Dictionary = {"kind": "dash_row", "x": 192, "y": 242, "w": 804, "h": 4, "row_y": 242, "segments": [{"x0": 192, "x1": 324}, {"x0": 720, "x1": 804}, {"x0": 912, "x1": 996}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _found_pb13 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "dash_row":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(284, 242, 804, 4) and _d23_deep_eq(_qd, _pb13):
					_found_pb13 = true
				if _qr == Rect2(192, 242, 804, 4) and _d23_deep_eq(_qd, _pbm13):
					_found_pb13 = true
		if not _found_pb13:
			return "L114 dash_row [284, 242, 804, 4] must be the spec fields (mirrors)"
		var _pb14: Dictionary = {"kind": "dash_row", "x": 476, "y": 290, "w": 516, "h": 4, "row_y": 290, "segments": [{"x0": 476, "x1": 560}, {"x0": 860, "x1": 992}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _pbm14: Dictionary = {"kind": "dash_row", "x": 288, "y": 290, "w": 516, "h": 4, "row_y": 290, "segments": [{"x0": 288, "x1": 420}, {"x0": 720, "x1": 804}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _found_pb14 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "dash_row":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(476, 290, 516, 4) and _d23_deep_eq(_qd, _pb14):
					_found_pb14 = true
				if _qr == Rect2(288, 290, 516, 4) and _d23_deep_eq(_qd, _pbm14):
					_found_pb14 = true
		if not _found_pb14:
			return "L114 dash_row [476, 290, 516, 4] must be the spec fields (mirrors)"
		var _pb15: Dictionary = {"kind": "dash_row", "x": 524, "y": 338, "w": 180, "h": 4, "row_y": 338, "segments": [{"x0": 524, "x1": 704}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _pbm15: Dictionary = {"kind": "dash_row", "x": 576, "y": 338, "w": 180, "h": 4, "row_y": 338, "segments": [{"x0": 576, "x1": 756}], "dash_h": 4, "dash_colour": "#214F67", "one_way": true}
		var _found_pb15 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "dash_row":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(524, 338, 180, 4) and _d23_deep_eq(_qd, _pb15):
					_found_pb15 = true
				if _qr == Rect2(576, 338, 180, 4) and _d23_deep_eq(_qd, _pbm15):
					_found_pb15 = true
		if not _found_pb15:
			return "L114 dash_row [524, 338, 180, 4] must be the spec fields (mirrors)"
		var _pb16: Dictionary = {"kind": "spring_pad", "x": 1047, "y": 496, "w": 50, "h": 4, "bar": [1047, 496, 50, 4], "stem": [1068, 498, 4, 32], "colour": "#3E6162", "launch_vy_px_s": -1020, "pop_up": true, "pop_up_trigger": "unresolved — proximity default"}
		var _pbm16: Dictionary = {"kind": "spring_pad", "x": 183, "y": 496, "w": 50, "h": 4, "bar": [183, 496, 50, 4], "stem": [208, 498, 4, 32], "colour": "#3E6162", "launch_vy_px_s": -1020, "pop_up": true, "pop_up_trigger": "unresolved — proximity default"}
		var _found_pb16 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(1047, 496, 50, 4) and _d23_deep_eq(_qd, _pb16):
					_found_pb16 = true
				if _qr == Rect2(183, 496, 50, 4) and _d23_deep_eq(_qd, _pbm16):
					_found_pb16 = true
		if not _found_pb16:
			return "L114 spring_pad [1047, 496, 50, 4] must be the spec fields (mirrors)"
		var _pb17: Dictionary = {"kind": "spring_pad", "x": 903, "y": 401, "w": 50, "h": 4, "bar": [903, 401, 50, 4], "stem": [924, 404, 4, 32], "colour": "#3E6162", "launch_vy_px_s": -1020, "pop_up": true, "pop_up_trigger": "unresolved — proximity default"}
		var _pbm17: Dictionary = {"kind": "spring_pad", "x": 327, "y": 401, "w": 50, "h": 4, "bar": [327, 401, 50, 4], "stem": [352, 404, 4, 32], "colour": "#3E6162", "launch_vy_px_s": -1020, "pop_up": true, "pop_up_trigger": "unresolved — proximity default"}
		var _found_pb17 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(903, 401, 50, 4) and _d23_deep_eq(_qd, _pb17):
					_found_pb17 = true
				if _qr == Rect2(327, 401, 50, 4) and _d23_deep_eq(_qd, _pbm17):
					_found_pb17 = true
		if not _found_pb17:
			return "L114 spring_pad [903, 401, 50, 4] must be the spec fields (mirrors)"
	if lid == "L115":
		var want_solids := [Rect2(0.0, 196.0, 82.0, 36.0), Rect2(40.0, 580.0, 1194.0, 42.0), Rect2(248.0, 574.0, 14.0, 4.0), Rect2(604.0, 0.0, 12.0, 144.0), Rect2(604.0, 146.0, 72.0, 46.0), Rect2(1008.0, 576.0, 26.0, 2.0)]
		var want_solids_m := [Rect2(46.0, 580.0, 1194.0, 42.0), Rect2(246.0, 576.0, 26.0, 2.0), Rect2(604.0, 146.0, 72.0, 46.0), Rect2(664.0, 0.0, 12.0, 144.0), Rect2(1018.0, 574.0, 14.0, 4.0), Rect2(1198.0, 196.0, 82.0, 36.0)]
		if _d23_sorted_rects(solids) != want_solids and _d23_sorted_rects(solids) != want_solids_m:
			return "L115 solids must be the exact shipped rects (mirrors)"
		# Door 23 fix round (10 Dec 2026, DESIGN-SPEC rev. 4,
		# D23-16): the right tower pillar is kind `visual`;
		# the left pillar stays solid (mirrored: right solid).
		var want_visuals := [Rect2(664.0, 0.0, 12.0, 144.0)]
		var want_visuals_m := [Rect2(604.0, 0.0, 12.0, 144.0)]
		if _d23_sorted_rects(visuals) != want_visuals and _d23_sorted_rects(visuals) != want_visuals_m:
			return "L115 visuals must be the exact shipped rects (mirrors)"
		var want_pads := [Rect2(78.0, 570.0, 40.0, 4.0), Rect2(90.0, 328.0, 40.0, 4.0), Rect2(234.0, 474.0, 40.0, 4.0), Rect2(320.0, 570.0, 40.0, 4.0), Rect2(330.0, 328.0, 40.0, 4.0), Rect2(474.0, 424.0, 40.0, 4.0), Rect2(520.0, 232.0, 40.0, 4.0), Rect2(617.0, 570.0, 40.0, 4.0), Rect2(714.0, 232.0, 40.0, 4.0), Rect2(762.0, 424.0, 40.0, 4.0), Rect2(900.0, 570.0, 40.0, 4.0), Rect2(906.0, 328.0, 40.0, 4.0), Rect2(1002.0, 474.0, 40.0, 4.0), Rect2(1134.0, 570.0, 40.0, 4.0), Rect2(1146.0, 328.0, 40.0, 4.0)]
		var want_pads_m := [Rect2(94.0, 328.0, 40.0, 4.0), Rect2(106.0, 570.0, 40.0, 4.0), Rect2(238.0, 474.0, 40.0, 4.0), Rect2(334.0, 328.0, 40.0, 4.0), Rect2(340.0, 570.0, 40.0, 4.0), Rect2(478.0, 424.0, 40.0, 4.0), Rect2(526.0, 232.0, 40.0, 4.0), Rect2(623.0, 570.0, 40.0, 4.0), Rect2(720.0, 232.0, 40.0, 4.0), Rect2(766.0, 424.0, 40.0, 4.0), Rect2(910.0, 328.0, 40.0, 4.0), Rect2(920.0, 570.0, 40.0, 4.0), Rect2(1006.0, 474.0, 40.0, 4.0), Rect2(1150.0, 328.0, 40.0, 4.0), Rect2(1162.0, 570.0, 40.0, 4.0)]
		if _d23_sorted_rects(pads) != want_pads and _d23_sorted_rects(pads) != want_pads_m:
			return "L115 pads must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(638, 146) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(642, 146):
			return "L115 door must be (638, 146) (642, 146 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(492, 578) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(788, 578):
			return "L115 spawn must be (492, 578) (788, 578 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 1:
			return "L115 needs exactly 1 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 40, "y": 148, "w": 42, "h": 34, "tab": [56, 184, 10, 10], "bullet_kind": "boomerang", "spawn": {"x": 104, "y": 168}, "bullet_size": [44, 32], "muzzle_speed_px_s": 310, "muzzle_duration_s": 0.15, "seeker_speed_px_s": 105, "steer_target": "hero_centre", "steer_tick": "physics tick (60 Hz)", "turnaround_rule": "emergent_seeker", "despawn": "return_to_gun_22px", "one_at_a_time": true, "spawn_trigger": "unresolved — hero_at_floor_spawn_area", "spawn_times": [10.4, 53.0, 76.9, 90.7, 103.1, 118.5], "second_reversal": "emergent — same law", "reset_on_death": true}) and not _d23_deep_eq(hz0, {"type": "bullet_gun", "x": 1198, "y": 148, "w": 42, "h": 34, "tab": [1214, 184, 10, 10], "bullet_kind": "boomerang", "spawn": {"x": 1176, "y": 168}, "bullet_size": [44, 32], "muzzle_speed_px_s": 477.4, "muzzle_duration_s": 0.1, "seeker_speed_px_s": 161.7, "steer_target": "hero_centre", "steer_tick": "physics tick (60 Hz)", "turnaround_rule": "emergent_seeker", "despawn": "return_to_gun_22px", "one_at_a_time": true, "spawn_trigger": "unresolved — hero_at_floor_spawn_area", "spawn_times": [10.4, 53.0, 76.9, 90.7, 103.1, 118.5], "second_reversal": "emergent — same law", "reset_on_death": true}):
			return "L115 hazards[0] bullet_gun must be the spec fields (mirrors)"
		var _pb7: Dictionary = {"kind": "spring_pad", "x": 520, "y": 232, "w": 40, "h": 4, "bar": [520, 232, 40, 4], "stem": [538, 234, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm7: Dictionary = {"kind": "spring_pad", "x": 720, "y": 232, "w": 40, "h": 4, "bar": [720, 232, 40, 4], "stem": [738, 234, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb7 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(520, 232, 40, 4) and _d23_deep_eq(_qd, _pb7):
					_found_pb7 = true
				if _qr == Rect2(720, 232, 40, 4) and _d23_deep_eq(_qd, _pbm7):
					_found_pb7 = true
		if not _found_pb7:
			return "L115 spring_pad [520, 232, 40, 4] must be the spec fields (mirrors)"
		var _pb8: Dictionary = {"kind": "spring_pad", "x": 714, "y": 232, "w": 40, "h": 4, "bar": [714, 232, 40, 4], "stem": [732, 234, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm8: Dictionary = {"kind": "spring_pad", "x": 526, "y": 232, "w": 40, "h": 4, "bar": [526, 232, 40, 4], "stem": [544, 234, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb8 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(714, 232, 40, 4) and _d23_deep_eq(_qd, _pb8):
					_found_pb8 = true
				if _qr == Rect2(526, 232, 40, 4) and _d23_deep_eq(_qd, _pbm8):
					_found_pb8 = true
		if not _found_pb8:
			return "L115 spring_pad [714, 232, 40, 4] must be the spec fields (mirrors)"
		var _pb9: Dictionary = {"kind": "spring_pad", "x": 90, "y": 328, "w": 40, "h": 4, "bar": [90, 328, 40, 4], "stem": [108, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm9: Dictionary = {"kind": "spring_pad", "x": 1150, "y": 328, "w": 40, "h": 4, "bar": [1150, 328, 40, 4], "stem": [1168, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb9 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(90, 328, 40, 4) and _d23_deep_eq(_qd, _pb9):
					_found_pb9 = true
				if _qr == Rect2(1150, 328, 40, 4) and _d23_deep_eq(_qd, _pbm9):
					_found_pb9 = true
		if not _found_pb9:
			return "L115 spring_pad [90, 328, 40, 4] must be the spec fields (mirrors)"
		var _pb10: Dictionary = {"kind": "spring_pad", "x": 330, "y": 328, "w": 40, "h": 4, "bar": [330, 328, 40, 4], "stem": [348, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm10: Dictionary = {"kind": "spring_pad", "x": 910, "y": 328, "w": 40, "h": 4, "bar": [910, 328, 40, 4], "stem": [928, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb10 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(330, 328, 40, 4) and _d23_deep_eq(_qd, _pb10):
					_found_pb10 = true
				if _qr == Rect2(910, 328, 40, 4) and _d23_deep_eq(_qd, _pbm10):
					_found_pb10 = true
		if not _found_pb10:
			return "L115 spring_pad [330, 328, 40, 4] must be the spec fields (mirrors)"
		var _pb11: Dictionary = {"kind": "spring_pad", "x": 906, "y": 328, "w": 40, "h": 4, "bar": [906, 328, 40, 4], "stem": [924, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm11: Dictionary = {"kind": "spring_pad", "x": 334, "y": 328, "w": 40, "h": 4, "bar": [334, 328, 40, 4], "stem": [352, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb11 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(906, 328, 40, 4) and _d23_deep_eq(_qd, _pb11):
					_found_pb11 = true
				if _qr == Rect2(334, 328, 40, 4) and _d23_deep_eq(_qd, _pbm11):
					_found_pb11 = true
		if not _found_pb11:
			return "L115 spring_pad [906, 328, 40, 4] must be the spec fields (mirrors)"
		var _pb12: Dictionary = {"kind": "spring_pad", "x": 1146, "y": 328, "w": 40, "h": 4, "bar": [1146, 328, 40, 4], "stem": [1164, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm12: Dictionary = {"kind": "spring_pad", "x": 94, "y": 328, "w": 40, "h": 4, "bar": [94, 328, 40, 4], "stem": [112, 330, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb12 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(1146, 328, 40, 4) and _d23_deep_eq(_qd, _pb12):
					_found_pb12 = true
				if _qr == Rect2(94, 328, 40, 4) and _d23_deep_eq(_qd, _pbm12):
					_found_pb12 = true
		if not _found_pb12:
			return "L115 spring_pad [1146, 328, 40, 4] must be the spec fields (mirrors)"
		var _pb13: Dictionary = {"kind": "spring_pad", "x": 474, "y": 424, "w": 40, "h": 4, "bar": [474, 424, 40, 4], "stem": [492, 426, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm13: Dictionary = {"kind": "spring_pad", "x": 766, "y": 424, "w": 40, "h": 4, "bar": [766, 424, 40, 4], "stem": [784, 426, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb13 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(474, 424, 40, 4) and _d23_deep_eq(_qd, _pb13):
					_found_pb13 = true
				if _qr == Rect2(766, 424, 40, 4) and _d23_deep_eq(_qd, _pbm13):
					_found_pb13 = true
		if not _found_pb13:
			return "L115 spring_pad [474, 424, 40, 4] must be the spec fields (mirrors)"
		var _pb14: Dictionary = {"kind": "spring_pad", "x": 762, "y": 424, "w": 40, "h": 4, "bar": [762, 424, 40, 4], "stem": [780, 426, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm14: Dictionary = {"kind": "spring_pad", "x": 478, "y": 424, "w": 40, "h": 4, "bar": [478, 424, 40, 4], "stem": [496, 426, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb14 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(762, 424, 40, 4) and _d23_deep_eq(_qd, _pb14):
					_found_pb14 = true
				if _qr == Rect2(478, 424, 40, 4) and _d23_deep_eq(_qd, _pbm14):
					_found_pb14 = true
		if not _found_pb14:
			return "L115 spring_pad [762, 424, 40, 4] must be the spec fields (mirrors)"
		var _pb15: Dictionary = {"kind": "spring_pad", "x": 234, "y": 474, "w": 40, "h": 4, "bar": [234, 474, 40, 4], "stem": [252, 476, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm15: Dictionary = {"kind": "spring_pad", "x": 1006, "y": 474, "w": 40, "h": 4, "bar": [1006, 474, 40, 4], "stem": [1024, 476, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb15 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(234, 474, 40, 4) and _d23_deep_eq(_qd, _pb15):
					_found_pb15 = true
				if _qr == Rect2(1006, 474, 40, 4) and _d23_deep_eq(_qd, _pbm15):
					_found_pb15 = true
		if not _found_pb15:
			return "L115 spring_pad [234, 474, 40, 4] must be the spec fields (mirrors)"
		var _pb16: Dictionary = {"kind": "spring_pad", "x": 1002, "y": 474, "w": 40, "h": 4, "bar": [1002, 474, 40, 4], "stem": [1020, 476, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm16: Dictionary = {"kind": "spring_pad", "x": 238, "y": 474, "w": 40, "h": 4, "bar": [238, 474, 40, 4], "stem": [256, 476, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb16 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(1002, 474, 40, 4) and _d23_deep_eq(_qd, _pb16):
					_found_pb16 = true
				if _qr == Rect2(238, 474, 40, 4) and _d23_deep_eq(_qd, _pbm16):
					_found_pb16 = true
		if not _found_pb16:
			return "L115 spring_pad [1002, 474, 40, 4] must be the spec fields (mirrors)"
		var _pb17: Dictionary = {"kind": "spring_pad", "x": 78, "y": 570, "w": 40, "h": 4, "bar": [78, 570, 40, 4], "stem": [96, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm17: Dictionary = {"kind": "spring_pad", "x": 1162, "y": 570, "w": 40, "h": 4, "bar": [1162, 570, 40, 4], "stem": [1180, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb17 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(78, 570, 40, 4) and _d23_deep_eq(_qd, _pb17):
					_found_pb17 = true
				if _qr == Rect2(1162, 570, 40, 4) and _d23_deep_eq(_qd, _pbm17):
					_found_pb17 = true
		if not _found_pb17:
			return "L115 spring_pad [78, 570, 40, 4] must be the spec fields (mirrors)"
		var _pb18: Dictionary = {"kind": "spring_pad", "x": 320, "y": 570, "w": 40, "h": 4, "bar": [320, 570, 40, 4], "stem": [338, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm18: Dictionary = {"kind": "spring_pad", "x": 920, "y": 570, "w": 40, "h": 4, "bar": [920, 570, 40, 4], "stem": [938, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb18 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(320, 570, 40, 4) and _d23_deep_eq(_qd, _pb18):
					_found_pb18 = true
				if _qr == Rect2(920, 570, 40, 4) and _d23_deep_eq(_qd, _pbm18):
					_found_pb18 = true
		if not _found_pb18:
			return "L115 spring_pad [320, 570, 40, 4] must be the spec fields (mirrors)"
		var _pb19: Dictionary = {"kind": "spring_pad", "x": 900, "y": 570, "w": 40, "h": 4, "bar": [900, 570, 40, 4], "stem": [918, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm19: Dictionary = {"kind": "spring_pad", "x": 340, "y": 570, "w": 40, "h": 4, "bar": [340, 570, 40, 4], "stem": [358, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb19 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(900, 570, 40, 4) and _d23_deep_eq(_qd, _pb19):
					_found_pb19 = true
				if _qr == Rect2(340, 570, 40, 4) and _d23_deep_eq(_qd, _pbm19):
					_found_pb19 = true
		if not _found_pb19:
			return "L115 spring_pad [900, 570, 40, 4] must be the spec fields (mirrors)"
		var _pb20: Dictionary = {"kind": "spring_pad", "x": 1134, "y": 570, "w": 40, "h": 4, "bar": [1134, 570, 40, 4], "stem": [1152, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm20: Dictionary = {"kind": "spring_pad", "x": 106, "y": 570, "w": 40, "h": 4, "bar": [106, 570, 40, 4], "stem": [124, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb20 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(1134, 570, 40, 4) and _d23_deep_eq(_qd, _pb20):
					_found_pb20 = true
				if _qr == Rect2(106, 570, 40, 4) and _d23_deep_eq(_qd, _pbm20):
					_found_pb20 = true
		if not _found_pb20:
			return "L115 spring_pad [1134, 570, 40, 4] must be the spec fields (mirrors)"
		# Door 23 fix round (10 Dec 2026, DESIGN-SPEC rev. 4,
		# DATA-25): the 15th pad at cx 637 (mirrored 643).
		var _pb21: Dictionary = {"kind": "spring_pad", "x": 617, "y": 570, "w": 40, "h": 4, "bar": [617, 570, 40, 4], "stem": [635, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _pbm21: Dictionary = {"kind": "spring_pad", "x": 623, "y": 570, "w": 40, "h": 4, "bar": [623, 570, 40, 4], "stem": [641, 572, 4, 12], "colour": "#3E6162", "launch_vy_px_s": -1100, "pop_up": false}
		var _found_pb21 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "spring_pad":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(617, 570, 40, 4) and _d23_deep_eq(_qd, _pb21):
					_found_pb21 = true
				if _qr == Rect2(623, 570, 40, 4) and _d23_deep_eq(_qd, _pbm21):
					_found_pb21 = true
		if not _found_pb21:
			return "L115 spring_pad [617, 570, 40, 4] must be the spec fields (mirrors)"
	return ""



# Door 25 D25 (11 Dec 2026, DESIGN-SPEC rev. 3.1 section 10): the
# Updown Mission composition (palette 68 + per-level exact shipped
# rects + new-kind fields). Mirrors tools/check_levels.py

# _check_d26_fields -- the two must never drift. Pins the NORMAL
# form (rects + law fields); the mirror is covered by the
# nightmare twin compare + the G11 probe.
static func _validate_d26_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D26_LEVEL_IDS:
		return ""
	if int(lv.get("palette", -1)) != 69:
		return "Door 26 levels must use palette 69"
	if not bool(lv.get("invert", false)):
		return lid + " must carry invert: true"
	if lv.has("gravity_flip") and bool(lv.get("gravity_flip", false)):
		return lid + " invert must never co-occur with gravity_flip"
	if lid == "L127":
		if not bool(lv.get("invert_palette", false)):
			return "L127 must carry invert_palette: true"
	elif lv.has("invert_palette"):
		return lid + " must not carry invert_palette (L127 only)"
	var exp_plats: Dictionary = {
		"L126": [["solid", 0, 292, 276, 138], ["solid", 326, 292, 334, 138],
			["solid", 758, 292, 94, 138], ["solid", 902, 292, 378, 138]],
		# Door 26 recheck fix round 1 (11 Dec 2026): F9 mass edges
		# 288/340/431/484; F2 block [88,144,44,68]; F5 pill1; S2
		# tops to y0; S1 p1 HOME rect [328,0,42,142].
		"L127": [["visual", 376, 146, 476, 142], ["visual", 902, 146, 46, 142],
			["visual", 852, 192, 50, 96], ["visual", 376, 288, 140, 52],
			["visual", 376, 340, 572, 91], ["visual", 806, 431, 142, 53],
			["visual", 376, 484, 572, 140],
			["solid", 376, 130, 484, 16], ["solid", 896, 130, 52, 16],
			["solid", 376, 320, 572, 16], ["solid", 376, 464, 572, 16]],
		"L128": [["solid", 0, 0, 418, 142], ["visual", 88, 144, 44, 68],
			["visual", 44, 144, 40, 20],
			["solid", 856, 0, 422, 142], ["solid", 184, 242, 956, 92]],
		"L129": [["solid", 0, 292, 1278, 44], ["visual", 0, 336, 34, 44],
			["visual", 1240, 336, 38, 44]],
		"L130": [["solid", 0, 52, 134, 378], ["solid", 328, 0, 42, 142],
			["solid", 616, 0, 42, 142], ["solid", 904, 0, 44, 142],
			["visual", 1192, 0, 86, 190], ["solid", 376, 388, 90, 42],
			["solid", 712, 388, 90, 42], ["solid", 1048, 388, 92, 42]],
	}
	var plats: Array = lv.get("platforms", [])
	var want: Array = exp_plats[lid]
	if plats.size() != want.size():
		return lid + " platform count must be %d" % want.size()
	for i in range(want.size()):
		var p: Dictionary = plats[i]
		var w: Array = want[i]
		if str(p.get("kind", "")) != str(w[0]) or int(p.get("x", -1)) != int(w[1]) \
				or int(p.get("y", -1)) != int(w[2]) or int(p.get("w", -1)) != int(w[3]) \
				or int(p.get("h", -1)) != int(w[4]):
			return lid + " platforms[%d] must be %s %s" % [i, str(w[0]), str(w[1])]
	if lid == "L127":
		for i in [7, 8, 9, 10]:
			if bool((plats[i] as Dictionary).get("draw", true)) != false:
				return "L127 walk band platforms[%d] must carry draw: false" % i
	var exp_spawn: Dictionary = {
		"L126": Vector2(108, 432), "L127": Vector2(442, 480),
		"L128": Vector2(60, 144), "L129": Vector2(1020, 336),
		"L130": Vector2(108, 432),
	}
	var exp_door: Dictionary = {
		"L126": Vector2(1166, 488), "L127": Vector2(878, 200),
		"L128": Vector2(878, 200), "L129": Vector2(880, 392),
		"L130": Vector2(1214, 200),
	}
	var sp: Dictionary = lv.get("spawn", {})
	var dr: Dictionary = lv.get("door", {})
	if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != exp_spawn[lid]:
		return lid + " spawn must be " + str(exp_spawn[lid])
	if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != exp_door[lid]:
		return lid + " door must be " + str(exp_door[lid])
	var hazards: Array = lv.get("hazards", [])
	if lid == "L126":
		if hazards.size() != 1:
			return "L126 must carry exactly one hazard"
		var hz: Dictionary = hazards[0]
		if str(hz.get("type", "")) != "fleeing_door" \
				or Rect2(float(hz.get("x", -1)), float(hz.get("y", -1)), float(hz.get("w", -1)), float(hz.get("h", -1))) != Rect2(1148, 434, 36, 54):
			return "L126 fleeing_door rect must be [1148,434,36,54]"
		var dw: Array = hz.get("dwells", [])
		if dw.size() != 2 or Rect2(float((dw[0] as Dictionary).get("x", -1)), float((dw[0] as Dictionary).get("y", -1)), float((dw[0] as Dictionary).get("w", -1)), float((dw[0] as Dictionary).get("h", -1))) != Rect2(1148, 434, 36, 54) \
				or Rect2(float((dw[1] as Dictionary).get("x", -1)), float((dw[1] as Dictionary).get("y", -1)), float((dw[1] as Dictionary).get("w", -1)), float((dw[1] as Dictionary).get("h", -1))) != Rect2(92, 434, 36, 54):
			return "L126 fleeing_door dwells must be [1148,434] and [92,434]"
		if int(hz.get("flee_trigger_dist_px", -1)) != 103 \
				or int(hz.get("flee_speed_out_px_s", -1)) != 510 \
				or int(hz.get("flee_speed_in_px_s", -1)) != 350 \
				or float(hz.get("hidden_dwell_s", -1.0)) != 0.9 \
				or not bool(hz.get("wrap", false)) or not bool(hz.get("reset_on_death", false)):
			return "L126 fleeing_door law fields must be 103 / 510 / 350 / 0.9 / wrap / reset_on_death"
	elif lid == "L127":
		if hazards.size() != 2:
			return "L127 must carry exactly two hazards"
		var want_teeth: Array = [
			[Rect2(564, 128, 50, 24), "up"], [Rect2(470, 464, 48, 28), "up"]]
		for i in range(2):
			var hz2: Dictionary = hazards[i]
			if str(hz2.get("type", "")) != "spikes" \
					or Rect2(float(hz2.get("x", -1)), float(hz2.get("y", -1)), float(hz2.get("w", -1)), float(hz2.get("h", -1))) != want_teeth[i][0] \
					or str(hz2.get("dir", "")) != str(want_teeth[i][1]) \
					or not bool(hz2.get("teeth_platform_colour", false)):
				return "L127 teeth[%d] must be %s dir %s, platform colour" % [i, str(want_teeth[i][0]), str(want_teeth[i][1])]
			var pop: Dictionary = hz2.get("popup", {})
			if str(pop.get("mode", "")) != "proximity" \
					or int(pop.get("trigger_dist_px", -1)) != 100 \
					or float(pop.get("on_time_s", -1.0)) != 2.0:
				return "L127 teeth[%d] popup must be proximity 100 / 2.0" % i
	elif lid == "L128":
		if hazards.size() != 4:
			return "L128 must carry exactly four hazards"
		var want_h: Array = [
			[Rect2(136, 194, 42, 64), "down", {}],
			[Rect2(596, 190, 82, 26), "down", {}],
			[Rect2(672, 336, 142, 24), "down", {"mode": "periodic", "period_s": 3.75, "on_time_s": 1.5, "phase_s": 0.0}],
			[Rect2(1048, 336, 46, 24), "down", {"mode": "periodic", "period_s": 3.75, "on_time_s": 1.5, "phase_s": 1.9}],
		]
		for i in range(4):
			var hz3: Dictionary = hazards[i]
			if str(hz3.get("type", "")) != "spikes" \
					or Rect2(float(hz3.get("x", -1)), float(hz3.get("y", -1)), float(hz3.get("w", -1)), float(hz3.get("h", -1))) != want_h[i][0] \
					or str(hz3.get("dir", "")) != str(want_h[i][1]) \
					or not bool(hz3.get("teeth_platform_colour", false)):
				return "L128 spikes[%d] must be %s dir down, platform colour" % [i, str(want_h[i][0])]
			var pop3: Dictionary = hz3.get("popup", {})
			var wp: Dictionary = want_h[i][2]
			if wp.is_empty():
				if hz3.has("popup"):
					return "L128 spikes[%d] must not carry popup" % i
			elif str(pop3.get("mode", "")) != "periodic" \
					or float(pop3.get("period_s", -1.0)) != 3.75 \
					or float(pop3.get("on_time_s", -1.0)) != 1.5 \
					or float(pop3.get("phase_s", -1.0)) != float(wp.get("phase_s", -1.0)):
				return "L128 teeth[%d] popup must be periodic 3.75 / 1.5 / phase %s" % [i, str(wp.get("phase_s"))]
	elif lid == "L129":
		if hazards.size() != 1:
			return "L129 must carry exactly one hazard"
		var hz4: Dictionary = hazards[0]
		if str(hz4.get("type", "")) != "slot_door" \
				or Rect2(float(hz4.get("x", -1)), float(hz4.get("y", -1)), float(hz4.get("w", -1)), float(hz4.get("h", -1))) != Rect2(862, 338, 36, 54):
			return "L129 slot_door rect must be [862,338,36,54]"
		var slots: Array = hz4.get("slots", [])
		var want_slots: Array = [Rect2(862, 338, 36, 54), Rect2(718, 338, 36, 54),
			Rect2(574, 338, 36, 54), Rect2(382, 338, 36, 54), Rect2(334, 338, 36, 54)]
		if slots.size() != 5:
			return "L129 slot_door must carry 5 slots"
		for i in range(5):
			var sl: Dictionary = slots[i]
			if Rect2(float(sl.get("x", -1)), float(sl.get("y", -1)), float(sl.get("w", -1)), float(sl.get("h", -1))) != want_slots[i]:
				return "L129 slot_door slots[%d] must be %s" % [i, str(want_slots[i])]
		var st: Dictionary = hz4.get("step_trigger", {})
		if str(st.get("kind", "")) != "hero_cx_near_rect_edge" \
				or str(st.get("edge", "")) != "right" or int(st.get("dist_px", -1)) != 60:
			return "L129 step_trigger must be hero_cx_near_rect_edge right 60"
		if int(hz4.get("slide_speed_px_s", -1)) != 533 or not bool(hz4.get("reset_on_death", false)):
			return "L129 slot_door must slide 533 px/s and reset on death"
	elif lid == "L130":
		if hazards.size() != 2:
			return "L130 must carry exactly two hazards"
		var wz: Dictionary = hazards[0]
		if str(wz.get("type", "")) != "warp_zone" \
				or Rect2(float(wz.get("x", -1)), float(wz.get("y", -1)), float(wz.get("w", -1)), float(wz.get("h", -1))) != Rect2(0, 144, 1280, 1) \
				or int(wz.get("trigger_y", -1)) != 144 \
				or float(wz.get("duration_s", -1.0)) != 0.7 \
				or str(wz.get("marker", "")) != "spiral":
			return "L130 warp_zone must be [0,144,1280,1] trigger_y 144 duration 0.7 spiral"
		var exits: Array = wz.get("exits", [])
		var want_exits: Array = [Vector2(396, 584), Vector2(732, 582), Vector2(1068, 588)]
		if exits.size() != 3:
			return "L130 warp_zone must carry 3 exits"
		for i in range(3):
			var ex: Dictionary = exits[i]
			if Vector2(float(ex.get("x", -1)), float(ex.get("y", -1))) != want_exits[i]:
				return "L130 warp exit[%d] must be %s" % [i, str(want_exits[i])]
		var sd: Dictionary = hazards[1]
		if str(sd.get("type", "")) != "slot_door" \
				or Rect2(float(sd.get("x", -1)), float(sd.get("y", -1)), float(sd.get("w", -1)), float(sd.get("h", -1))) != Rect2(1196, 146, 36, 54):
			return "L130 slot_door rect must be [1196,146,36,54]"
		var slots2: Array = sd.get("slots", [])
		if slots2.size() != 2 \
				or Rect2(float((slots2[0] as Dictionary).get("x", -1)), float((slots2[0] as Dictionary).get("y", -1)), float((slots2[0] as Dictionary).get("w", -1)), float((slots2[0] as Dictionary).get("h", -1))) != Rect2(1196, 146, 36, 54) \
				or Rect2(float((slots2[1] as Dictionary).get("x", -1)), float((slots2[1] as Dictionary).get("y", -1)), float((slots2[1] as Dictionary).get("w", -1)), float((slots2[1] as Dictionary).get("h", -1))) != Rect2(1100, 146, 36, 54):
			return "L130 slot_door slots must be [1196,146] and [1100,146]"
		var st2: Dictionary = sd.get("step_trigger", {})
		if str(st2.get("kind", "")) != "hero_rise_off_bar3" \
				or str(st2.get("edge", "")) != "left" or int(st2.get("dist_px", -1)) != 45:
			return "L130 step_trigger must be hero_rise_off_bar3 left 45"
		if int(sd.get("slide_speed_px_s", -1)) != 320 or not bool(sd.get("reset_on_death", false)):
			return "L130 slot_door must slide 320 px/s and reset on death"
	return ""


# _check_d27_fields -- the two must never drift. Pins the NORMAL
# form (rects + law fields, in order); the mirror is covered by the
# nightmare twin compare + the G11 probe.
static func _validate_d27_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D27_LEVEL_IDS:
		return ""
	if int(lv.get("palette", -1)) != 70:
		return "Door 27 levels must use palette 70"
	if not _is_num(lv.get("jump_velocity", null)) or float(lv.get("jump_velocity", 0.0)) != -650.0:
		return lid + " must carry jump_velocity -650 (D27-12)"
	if lid == "L132":
		if not _is_num(lv.get("run_speed", null)) or float(lv.get("run_speed", 0.0)) != 630.0:
			return "L132 must carry run_speed 630 (D27-12)"
	elif lv.has("run_speed"):
		return lid + " must not carry run_speed (L132 only)"
	if lid == "L131":
		if not bool(lv.get("invert_palette", false)):
			return "L131 must carry invert_palette: true"
	elif lv.has("invert_palette"):
		return lid + " must not carry invert_palette (L131 only)"
	var exp_plats: Dictionary = {
		"L131": [["solid", 232, 188, 94, 4], ["solid", 232, 330, 814, 4],
			["solid", 232, 526, 814, 4], ["visual", 232, 146, 46, 190],
			["visual", 232, 146, 94, 46], ["visual", 232, 242, 814, 78],
			["visual", 232, 320, 290, 16], ["visual", 530, 322, 10, 6],
			["visual", 546, 322, 8, 6], ["visual", 548, 328, 4, 4],
			["visual", 560, 320, 348, 16], ["visual", 914, 322, 10, 6],
			["visual", 930, 322, 8, 6], ["visual", 932, 328, 4, 4],
			["visual", 944, 320, 102, 16], ["visual", 232, 386, 814, 126],
			["visual", 232, 512, 292, 16], ["visual", 530, 514, 10, 6],
			["visual", 544, 514, 12, 6], ["visual", 548, 520, 4, 6],
			["visual", 560, 512, 158, 16], ["visual", 722, 514, 10, 6],
			["visual", 736, 514, 12, 6], ["visual", 740, 520, 4, 6],
			["visual", 752, 512, 294, 16], ["visual", 1000, 242, 46, 286],
			["visual", 278, 148, 46, 44]],
		"L132": [["solid", 0, 144, 1094, 48], ["solid", 1192, 144, 88, 48],
			["solid", 0, 290, 86, 46], ["solid", 184, 290, 1096, 46],
			["solid", 0, 434, 710, 46], ["solid", 808, 434, 286, 46],
			["solid", 1192, 434, 88, 46],
			["solid", 0, 580, 614, 46], ["solid", 808, 580, 472, 46],
			["blink_segment", 710, 434, 98, 46], ["visual", 904, 130, 44, 16]],
		"L133": [["solid", 808, 242, 286, 46], ["solid", 472, 338, 238, 46],
			["solid", 88, 434, 238, 46], ["solid", 1144, 290, 46, 46],
			["solid", 1096, 338, 46, 46], ["solid", 760, 386, 46, 46],
			["solid", 712, 434, 46, 46], ["solid", 376, 484, 46, 44],
			["solid", 1192, 242, 88, 46], ["visual", 1192, 200, 4, 42],
			["visual", 1234, 200, 4, 42], ["beat_row", 808, 338, 332, 46],
			["beat_row", 424, 434, 332, 46], ["beat_row", 0, 532, 372, 46]],
		"L134": [["pulse_bar", 136, 240, 1144, 46], ["solid", 0, 192, 86, 96],
			["solid", 136, 192, 238, 48], ["slide_bump", 520, 192, 46, 48],
			["solid", 712, 192, 46, 48],
			["solid", 904, 192, 46, 48], ["solid", 1096, 192, 184, 48],
			["pulse_bar", 0, 480, 1280, 46], ["solid", 424, 434, 46, 46],
			["solid", 664, 434, 46, 46], ["solid", 904, 434, 46, 46],
			["solid", 1096, 434, 184, 46], ["solid", 0, 436, 230, 44]],
		"L135": [["solid", 0, 386, 182, 94], ["solid", 232, 386, 94, 94],
			["solid", 376, 386, 94, 94], ["solid", 520, 386, 94, 94],
			["solid", 664, 386, 94, 94], ["solid", 808, 386, 94, 94],
			["solid", 952, 386, 94, 94], ["solid", 1096, 386, 184, 94]],
	}
	var plats: Array = lv.get("platforms", [])
	var want: Array = exp_plats[lid]
	if plats.size() != want.size():
		return lid + " platform count must be %d" % want.size()
	for i in range(want.size()):
		var p: Dictionary = plats[i]
		var w: Array = want[i]
		if str(p.get("kind", "")) != str(w[0]) or int(p.get("x", -1)) != int(w[1]) \
				or int(p.get("y", -1)) != int(w[2]) or int(p.get("w", -1)) != int(w[3]) \
				or int(p.get("h", -1)) != int(w[4]):
			return lid + " platforms[%d] must be %s %s" % [i, str(w[0]), str(w[1])]
	if lid == "L131":
		for i in [0, 1, 2]:
			if bool((plats[i] as Dictionary).get("draw", true)) != false:
				return "L131 walk band platforms[%d] must carry draw: false" % i
	var exp_spawn: Dictionary = {
		"L131": Vector2(304, 194), "L132": Vector2(108, 146),
		"L133": Vector2(60, 532), "L134": Vector2(1214, 192),
		"L135": Vector2(60, 386),
	}
	var exp_door: Dictionary = {
		"L131": Vector2(302, 530), "L132": Vector2(110, 580),
		"L133": Vector2(1214, 240), "L134": Vector2(1214, 434),
		"L135": Vector2(1166, 386),
	}
	var sp: Dictionary = lv.get("spawn", {})
	var dr: Dictionary = lv.get("door", {})
	if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != exp_spawn[lid]:
		return lid + " spawn must be " + str(exp_spawn[lid])
	if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != exp_door[lid]:
		return lid + " door must be " + str(exp_door[lid])
	var hazards: Array = lv.get("hazards", [])
	if lid == "L131":
		if hazards.size() != 1:
			return "L131 must carry exactly one hazard"
		var hz: Dictionary = hazards[0]
		if str(hz.get("type", "")) != "rolling_saw" \
				or Rect2(float(hz.get("x", -1)), float(hz.get("y", -1)), float(hz.get("w", -1)), float(hz.get("h", -1))) != Rect2(1032, 365, 186, 186) \
				or int(hz.get("diameter_px", -1)) != 186 \
				or int(hz.get("centre_y", -1)) != 458:
			return "L131 rolling_saw must be [1032,365,186,186] dia 186 centre_y 458"
		var spd: Array = hz.get("speed_px_s", [])
		if spd.size() != 2 or int(spd[0]) != 160 or int(spd[1]) != 116:
			return "L131 rolling_saw speeds must be [160, 116]"
		if float(hz.get("speed_change_lc", -1.0)) != 22.0 or int(hz.get("dir", 0)) != -1:
			return "L131 rolling_saw must change lc 22.0 dir -1"
		var trg: Dictionary = hz.get("trigger", {})
		if str(trg.get("kind", "")) != "hero_cx_on_band" \
				or int(trg.get("band_y", -1)) != 530 or int(trg.get("cx", -1)) != 800 \
				or float(trg.get("arming_lag_s", -1.0)) != 0.95:
			return "L131 rolling_saw trigger must be hero_cx_on_band band_y 530 cx 800 lag 0.95"
		if not bool(hz.get("reset_on_death", false)):
			return "L131 rolling_saw must reset_on_death"
	elif lid == "L132":
		if hazards.size() != 0:
			return "L132 must carry no hazards"
		var seg: Dictionary = plats[9]
		var st: Dictionary = seg.get("trigger", {})
		if str(st.get("kind", "")) != "hero_cx_on_bar" or str(st.get("bar", "")) != "C" \
				or int(st.get("cx", -1)) != 610 or int(st.get("tolerance_px", -1)) != 25:
			return "L132 blink_segment trigger must be hero_cx_on_bar C cx 610 tol 25"
		if not bool(seg.get("reset_on_death", false)):
			return "L132 blink_segment must reset_on_death"
	elif lid == "L133":
		if hazards.size() != 0:
			return "L133 must carry no hazards"
		var want_rows: Array = [
			[[808, 338, 44, 46], [904, 338, 44, 46], [1000, 338, 44, 46], [1096, 338, 44, 46]],
			[[424, 434, 44, 46], [520, 434, 44, 46], [616, 434, 44, 46], [712, 434, 44, 46]],
			[[0, 532, 84, 46], [136, 532, 44, 46], [232, 532, 44, 46], [328, 532, 44, 46]],
		]
		for k in range(3):
			var row: Dictionary = plats[11 + k]
			var dashes: Array = row.get("dashes", [])
			if dashes.size() != 4:
				return "L133 beat_row[%d] must carry 4 dashes" % k
			for j in range(4):
				var dsh: Array = dashes[j]
				var wd: Array = want_rows[k][j]
				if int(dsh[0]) != int(wd[0]) or int(dsh[1]) != int(wd[1]) or int(dsh[2]) != int(wd[2]) or int(dsh[3]) != int(wd[3]):
					return "L133 beat_row[%d] dash[%d] must be %s" % [k, j, str(wd)]
			var onr: Array = row.get("on_rect", [])
			if onr.size() != 4 or int(onr[0]) != int(row.get("x", -1)) or int(onr[1]) != int(row.get("y", -1)) or int(onr[2]) != int(row.get("w", -1)) or int(onr[3]) != int(row.get("h", -1)):
				return "L133 beat_row[%d] on_rect must equal the row rect" % k
			if float(row.get("period_s", -1.0)) != 2.40 or float(row.get("on_s", -1.0)) != 1.20 \
					or float(row.get("off_s", -1.0)) != 1.20 or float(row.get("phase_s", 0.0)) != -0.28 \
					or float(row.get("first_on_partial_s", -1.0)) != 0.90:
				return "L133 beat_row[%d] law must be 2.40 / 1.20 / 1.20 / -0.28 / 0.90" % k
	elif lid == "L134":
		if hazards.size() != 0:
			return "L134 must carry no hazards"
		var bump: Dictionary = plats[3]
		if str(bump.get("kind", "")) != "slide_bump":
			return "L134 platforms[3] must be slide_bump"
		var home: Array = bump.get("home_rect", [])
		var slid: Array = bump.get("slid_rect", [])
		if home.size() != 4 or int(home[0]) != 520 or int(home[1]) != 192 or int(home[2]) != 46 or int(home[3]) != 48:
			return "L134 slide_bump home must be [520,192,46,48]"
		if slid.size() != 4 or int(slid[0]) != 472 or int(slid[1]) != 192 or int(slid[2]) != 46 or int(slid[3]) != 48:
			return "L134 slide_bump slid must be [472,192,46,48]"
		if float(bump.get("slide_s", -1.0)) != 0.13 or int(bump.get("slide_speed_px_s", -1)) != 370:
			return "L134 slide_bump must slide 0.13 s at 370 px/s"
		var btrg: Dictionary = bump.get("trigger", {})
		if str(btrg.get("kind", "")) != "hero_jump_toward" or int(btrg.get("dir", 0)) != -1:
			return "L134 slide_bump trigger must be hero_jump_toward dir -1"
		if not bool(bump.get("reset_on_death", false)):
			return "L134 slide_bump must reset_on_death"
		for bi in [0, 7]:
			var bar: Dictionary = plats[bi]
			var br: Array = bar.get("bar", [])
			if br.size() != 4 or int(br[0]) != int(bar.get("x", -1)) or int(br[1]) != int(bar.get("y", -1)) or int(br[2]) != int(bar.get("w", -1)) or int(br[3]) != int(bar.get("h", -1)):
				return "L134 pulse_bar[%d] bar must equal the bar rect" % bi
			if int(bar.get("teeth_pitch_px", -1)) != 16 or int(bar.get("teeth_depth_px", -1)) != 12 \
					or int(bar.get("teeth_phase_px", -1)) != 14 or bar.has("rise_px") \
					or float(bar.get("period_s", -1.0)) != 2.40 \
					or float(bar.get("hi_s", -1.0)) != 1.20 or float(bar.get("lo_s", -1.0)) != 1.20 \
					or float(bar.get("phase_s", -1.0)) != 0.83:
				return "L134 pulse_bar[%d] law must be teeth 16/12/phase 14, no rise_px / 2.40 / 1.20 / 1.20 / 0.83" % bi
	elif lid == "L135":
		if hazards.size() != 1:
			return "L135 must carry exactly one hazard"
		var rb: Dictionary = hazards[0]
		if str(rb.get("type", "")) != "rain_burst" \
				or Rect2(float(rb.get("x", -1)), float(rb.get("y", -1)), float(rb.get("w", -1)), float(rb.get("h", -1))) != Rect2(0, 0, 1280, 44):
			return "L135 rain_burst must be [0,0,1280,44]"
		if int(rb.get("fall_speed_px_s", -1)) != 116 or int(rb.get("sweep_speed_px_s", -1)) != 180 \
				or int(rb.get("sweep_dir", 0)) != 1 or int(rb.get("drop_w", -1)) != 34 \
				or int(rb.get("drop_h", -1)) != 44 or int(rb.get("drop_spacing_px", -1)) != 48 \
				or float(rb.get("emission_s", -1.0)) != 0.40 or float(rb.get("burst_s", -1.0)) != 4.83:
			return "L135 rain_burst law must be fall 116 sweep 180 dir +1 drop 34x44 spacing 48 emission 0.40 burst 4.83"
		var bl: Array = rb.get("burst_s_long", [])
		var ll: Array = rb.get("long_burst_lc", [])
		if bl.size() != 2 or float(bl[0]) != 4.83 or float(bl[1]) != 4.83:
			return "L135 rain_burst long bursts must be [4.83, 4.83] (emission span; rev. 7)"
		if ll.size() != 2 or float(ll[0]) != 53.17 or float(ll[1]) != 130.47:
			return "L135 rain_burst long lc must be [53.17, 130.47]"
		var rtrg: Dictionary = rb.get("trigger", {})
		var dly: Array = rtrg.get("delay_s", [])
		if str(rtrg.get("kind", "")) != "on_respawn" or dly.size() != 2 \
				or float(dly[0]) != 0.27 or float(dly[1]) != 1.00:
			return "L135 rain_burst trigger must be on_respawn delay [0.27, 1.00]"
	return ""

# _check_d25_fields -- the two must never drift. Pins the NORMAL
# and MIRROR forms (rects); dash-row segments are pinned in the
# normal form only (the mirror is covered by the nightmare twin
# compare + the G11 probe).
# Door 28 (12 Dec 2026, DESIGN-SPEC rev. 4+C1-C4 sections 6/7/10):
# Jetpack composition. Mirrors tools/check_levels.py
# _check_d28_fields -- the two must never drift. Pins NORMAL form.

# Model-round-2 M3: mirror-form pins for new L138/L139 fields
# (serr, tab inset/expand/settle, homing tower/grow/remnant).
static func _validate_d28_mirror_new_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	var hazards: Array = lv.get("hazards", [])
	if lid == "L138":
		if hazards.size() != 2:
			return "L138 must carry 2 hazards"
		var saw: Dictionary = hazards[1]
		for k in saw.keys():
			if str(k) not in ["type", "r", "path_corners",
					"segment_speeds", "dwells", "arm_trigger",
					"arm_delay_s", "dir", "reset_on_death", "serr"]:
				return "L138 circuit_saw unknown field '" + str(k) + "' (hard error)"
		if str(saw.get("type", "")) != "circuit_saw" \
				or int(saw.get("r", -1)) != 116 \
				or float(saw.get("serr", -1)) != 0.96 \
				or float(saw.get("arm_delay_s", -1)) != 0.91 \
				or str(saw.get("arm_trigger", "")) != "door_swap" \
				or str(saw.get("dir", "")) != "clockwise":
			return "L138 circuit_saw mirror law mismatch"
		var corners: Array = saw.get("path_corners", [])
		var want_c := [[66, 528], [66, 144], [1220, 144], [1220, 528]]
		if corners.size() != 4:
			return "L138 circuit_saw path must have 4 corners"
		for i in range(4):
			if not _d28_rect_eq(corners[i], want_c[i]):
				return "L138 circuit_saw mirror corner[%d] mismatch" % i
		var speeds: Array = saw.get("segment_speeds", [])
		var dwells: Array = saw.get("dwells", [])
		if speeds.size() != 4 or dwells.size() != 4 \
				or float(speeds[0]) != 693.0 or float(speeds[1]) != 493.0 \
				or float(speeds[2]) != 693.0 or float(speeds[3]) != 462.0 \
				or float(dwells[0]) != 0.98 or float(dwells[1]) != 1.63 \
				or float(dwells[2]) != 0.0 or float(dwells[3]) != 0.98:
			return "L138 circuit_saw mirror speeds/dwells mismatch"
		return ""
	if lid == "L139":
		if hazards.size() != 1:
			return "L139 must carry 1 hazard"
		var h1: Dictionary = hazards[0]
		for k in h1.keys():
			if str(k) not in ["type", "w", "h", "grow_ac", "grow_s",
					"detach_ac", "detach_pos", "initial_velocity",
					"speed", "turn_deg_s", "accel_px_s2", "remnant_s",
					"remnant_delay_s", "tower_rect", "reset_on_death"]:
				return "L139 homing_block unknown field '" + str(k) + "' (hard error)"
		if str(h1.get("type", "")) != "homing_block" \
				or int(h1.get("w", -1)) != 40 or int(h1.get("h", -1)) != 32 \
				or float(h1.get("grow_ac", -1)) != 2.47 \
				or float(h1.get("grow_s", -1)) != 0.2 \
				or float(h1.get("detach_ac", -1)) != 2.86 \
				or not _d28_rect_eq(h1.get("detach_pos"), [1184, 265]) \
				or not _d28_rect_eq(h1.get("initial_velocity"), [-123, 0]) \
				or float(h1.get("speed", -1)) != 197.0 \
				or float(h1.get("turn_deg_s", -1)) != 139.0 \
				or float(h1.get("accel_px_s2", -1)) != 231.0 \
				or float(h1.get("remnant_s", -1)) != 0.21 \
				or float(h1.get("remnant_delay_s", -1)) != 0.24 \
				or not _d28_rect_eq(h1.get("tower_rect"), [1196, 244, 44, 48]):
			return "L139 homing_block mirror law mismatch"
		var plats: Array = lv.get("platforms", [])
		var tabs: Array = []
		for p in plats:
			if str((p as Dictionary).get("kind", "")) == "tab_square":
				tabs.append(p)
		if tabs.size() != 5:
			return "L139 must carry 5 tab_squares"
		var want_dir := ["up", "left", "right", "down", "left"]
		var want_settled := [8, 8, 16, 4, 8]
		var want_peak := [20, 16, 16, 16, 20]
		var want_trig := [0, 1040, 780, 750, 485]
		var want_settle := [0, 834, 642, 450, 258]
		var want_expand := [4.03, 0.0, 4.03, 0.53, 4.03]
		for i in range(5):
			var sq: Dictionary = tabs[i]
			for k in sq.keys():
				if str(k) not in ["kind", "x", "y", "w", "h", "tab_dir",
						"tab_settled_ext", "tab_peak_ext",
						"tab_peak_hold_s", "tab_anim_in_s",
						"tab_anim_out_s", "tab_trigger_cx",
						"core_inset_right", "core_expand_t",
						"tab_settle_cx", "tab_settle_delay_s",
						"reset_on_death"]:
					return "L139 tab_square unknown field '" + str(k) + "' (hard error)"
			if str(sq.get("tab_dir", "")) != want_dir[i] \
					or int(sq.get("tab_settled_ext", -1)) != want_settled[i] \
					or int(sq.get("tab_peak_ext", -1)) != want_peak[i] \
					or float(sq.get("tab_anim_in_s", -1)) != 0.1 \
					or float(sq.get("tab_anim_out_s", -1)) != 0.07 \
					or int(sq.get("core_inset_right", -1)) != 4 \
					or float(sq.get("core_expand_t", -1)) != float(want_expand[i]):
				return "L139 tab_square[%d] mirror tab law mismatch" % (i + 1)
			if i == 0:
				if sq.has("tab_trigger_cx") or sq.has("tab_settle_cx") \
						or sq.has("tab_settle_delay_s") \
						or float(sq.get("tab_peak_hold_s", -1)) != 1.3:
					return "L139 tab_square[1] mirror must be timed hold 1.3 only"
			elif int(sq.get("tab_trigger_cx", -1)) != want_trig[i] \
					or int(sq.get("tab_settle_cx", -1)) != want_settle[i] \
					or float(sq.get("tab_settle_delay_s", -1)) != 0.13 \
					or sq.has("tab_peak_hold_s"):
				return "L139 tab_square[%d] mirror settle mismatch" % (i + 1)
		return ""
	return ""



# Door 29 (14 Dec 2026, DESIGN-SPEC rev. 2.3 sections 6/10):
# exact shipped Sharp level data (normal form, JSON literal).
# The mirror form is derived by _d29_mirror_expected (section 5
# single-application scaling) and pinned field-by-field, so
# mirror / orientation mutants hard-error. Mirrors
# tools/check_levels.py _check_d29_fields -- never drift.
const D29_EXPECTED := {
 "L141": {
  "id": "L141",
  "palette": 72,
  "template": "sharp",
  "variation": "D29S1V1",
  "spawn": {
   "x": 88,
   "y": 388
  },
  "door": {
   "x": 1214,
   "y": 388
  },
  "platforms": [
   {
    "x": 0,
    "y": 388,
    "w": 1280,
    "h": 332,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "sharp_carrier",
    "mode": "cluster_slide",
    "x": 328,
    "y": 370,
    "w": 44,
    "h": 18,
    "stations": [
     232,
     454
    ],
    "tooth_w": 14,
    "tooth_h": 18,
    "slide_speed": 290,
    "detach1_cx": 180,
    "detach2_cx": 320,
    "detach2_airborne": true,
    "pillar": {
     "rect": [
      662,
      336,
      48,
      52
     ],
     "trigger_cx": 610,
     "rise_s": 0.2,
     "spike_rect": [
      728,
      370,
      14,
      18
     ]
    },
    "passes": [
     {
      "delay_s": 1.4,
      "w": 36,
      "speed": 596
     },
     {
      "delay_s": 3.2,
      "w": 56,
      "speed": 520
     }
    ],
    "occluded_by_pillar": true
   }
  ]
 },
 "L142": {
  "id": "L142",
  "palette": 72,
  "template": "sharp",
  "variation": "D29S2V1",
  "spawn": {
   "x": 1164,
   "y": 388
  },
  "door": {
   "x": 110,
   "y": 388
  },
  "platforms": [
   {
    "x": 0,
    "y": 388,
    "w": 1280,
    "h": 332,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "sharp_carrier",
    "mode": "pyramid",
    "x": 632,
    "y": 370,
    "w": 12,
    "h": 18,
    "spike_rect": [
     632,
     370,
     12,
     18
    ],
    "trigger_cx_le": 820,
    "growth_s": 2.5,
    "tiers_sunk": [
     [
      374,
      326,
      526,
      62
     ],
     [
      422,
      278,
      430,
      110
     ],
     [
      472,
      230,
      330,
      158
     ],
     [
      520,
      182,
      234,
      206
     ],
     [
      568,
      132,
      138,
      256
     ],
     [
      616,
      84,
      44,
      304
     ]
    ],
    "tiers_risen": [
     [
      374,
      242,
      526,
      44
     ],
     [
      422,
      192,
      430,
      94
     ],
     [
      472,
      144,
      330,
      142
     ],
     [
      520,
      96,
      234,
      190
     ],
     [
      568,
      48,
      138,
      238
     ],
     [
      616,
      36,
      44,
      250
     ]
    ],
    "corner_tooth": {
     "w": 12,
     "h": 8
    },
    "boarding_assist": {
     "tier_index": -1,
     "phase": "sunk_rise",
     "band_above_px": 10,
     "band_below_px": 14,
     "horizontal_clamp_px": 32,
      "cx_tolerance_px": 8,
      "edge_left_px": 12,
      "edge_right_px": 20,
      "landing_zero_velocity": true,
      "rising_only": true,
     "tooth_contact_rescue": false
    },
    "bottom_teeth_pitch": 16,
    "bottom_teeth_depth": 16,
    "risen_dwell_min_s": 1.0,
    "risen_dwell_cap_s": 7.0,
    "creep_s": 0.8,
    "sink_s": 0.6,
    "sunk_dwell_s": 5.0,
    "rise_s": 1.4
   }
  ]
 },
 "L143": {
  "id": "L143",
  "palette": 72,
  "template": "sharp",
  "variation": "D29S3V1",
  "spawn": {
   "x": 72,
   "y": 482
  },
  "door": {
   "x": 1214,
   "y": 482
  },
  "platforms": [
   {
    "x": 0,
    "y": 482,
    "w": 1280,
    "h": 46,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "sharp_carrier",
    "mode": "chasing_spike",
    "x": 632,
    "y": 468,
    "w": 12,
    "h": 14,
    "spike_rect": [
     632,
     468,
     12,
     14
    ],
    "chase_activate_cx": 440,
    "chase_turn_back_cx": 360,
    "speed_door_side": 372,
    "speed_away": 152,
    "trail": {
     "arm_cx": 440,
     "arm_rule": "440_before_first_turn_back",
     "grid_x0": 86,
     "grid": 48,
     "y": 386,
     "h": 46,
     "station_line": "left_edge",
     "delay_s": 0.2,
     "rate_s": 0.8,
     "cooldown": "drop_not_queue",
     "width_default": 96,
     "width_exceptions": {
      "3": 48,
      "5": 48,
      "16": 48
     }
    },
    "reversal_delay_s": 1.0,
    "reversal_delay_applies": "existing_motion_only"
   }
  ]
 },
 "L144": {
  "id": "L144",
  "palette": 72,
  "template": "sharp",
  "variation": "D29S4V1",
  "spawn": {
   "x": 220,
   "y": 144
  },
  "door": {
   "x": 110,
   "y": 578
  },
  "platforms": [
   {
    "x": 0,
    "y": 0,
    "w": 36,
    "h": 720,
    "kind": "solid"
   },
   {
    "x": 1240,
    "y": 0,
    "w": 40,
    "h": 720,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 144,
    "w": 902,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 950,
    "y": 144,
    "w": 330,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 242,
    "w": 326,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 372,
    "y": 242,
    "w": 908,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 338,
    "w": 902,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 950,
    "y": 338,
    "w": 330,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 434,
    "w": 326,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 372,
    "y": 434,
    "w": 818,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 1190,
    "y": 434,
    "w": 50,
    "h": 46,
    "kind": "falling",
    "stand_time": 4.0,
    "sharp_trigger_cx": 1150,
    "sharp_corridor": 4
   },
   {
    "x": 0,
    "y": 578,
    "w": 1280,
    "h": 142,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "sharp_carrier",
    "mode": "corridor_saw",
    "x": 0,
    "y": 70,
    "w": 96,
    "h": 96,
    "r_visual": 48,
    "r_lethal": 40,
    "sweep_speed": 600,
    "bottom_sweep_speed": 300,
    "entry_head_start": 620,
    "gap_drop_s": 0.5,
    "corridors": [
     {
      "cy": 118,
      "gap_cx": 926,
      "entry": "left"
     },
     {
      "cy": 216,
      "gap_cx": 349,
      "entry": "right"
     },
     {
      "cy": 312,
      "gap_cx": 926,
      "entry": "left"
     },
     {
      "cy": 408,
      "gap_cx": 1214,
      "entry": "left"
     },
     {
      "cy": 552,
      "gap_cx": null,
      "entry": "right"
     }
    ],
    "bottom_stations": [
     {
      "rect": [
       806,
       530,
       48,
       48
      ]
     },
     {
      "rect": [
       566,
       530,
       48,
       48
      ]
     },
     {
      "rect": [
       326,
       482,
       48,
       46
      ]
     }
    ],
    "bottom_fill_ahead_px": 170,
    "segment_redrop_s": 0.9
   }
  ]
 },
 "L145": {
  "id": "L145",
  "palette": 72,
  "template": "sharp",
  "variation": "D29S5V1",
  "spawn": {
   "x": 876,
   "y": 578
  },
  "door": {
   "x": 110,
   "y": 144
  },
  "platforms": [
   {
    "x": 0,
    "y": 144,
    "w": 132,
    "h": 48,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 578,
    "w": 132,
    "h": 142,
    "kind": "solid"
   },
   {
    "x": 1144,
    "y": 578,
    "w": 136,
    "h": 142,
    "kind": "solid"
   },
   {
    "x": 136,
    "y": 144,
    "w": 280,
    "h": 16,
    "kind": "dashed",
    "sharp_group": "top",
    "sharp_dash_colour": "#325376",
    "sharp_persist_band_px": 12,
    "sharp_activation_latch": true,
    "sharp_latch_transit_feet": "entry_pad",
    "sharp_latch_rearm": "on_activation"
   },
   {
    "x": 120,
    "y": 336,
    "w": 300,
    "h": 16,
    "kind": "dashed",
    "sharp_group": "mid",
    "sharp_dash_colour": "#325376",
    "sharp_persist_band_px": 12,
    "sharp_activation_latch": true,
    "sharp_latch_transit_feet": "entry_pad",
    "sharp_latch_rearm": "on_activation"
   },
   {
    "x": 764,
    "y": 432,
    "w": 262,
    "h": 16,
    "kind": "dashed",
    "sharp_group": "mid",
    "sharp_dash_colour": "#325376",
    "sharp_persist_band_px": 12,
    "sharp_activation_latch": true,
    "sharp_latch_transit_feet": "entry_pad",
    "sharp_latch_rearm": "on_activation"
   },
   {
    "x": 172,
    "y": 578,
    "w": 260,
    "h": 16,
    "kind": "dashed",
    "sharp_group": "bottom",
    "sharp_dash_colour": "#325376",
    "sharp_persist_band_px": 12,
    "sharp_activation_latch": true,
    "sharp_latch_transit_feet": "entry_pad",
    "sharp_latch_rearm": "on_activation"
   },
   {
    "x": 860,
    "y": 578,
    "w": 284,
    "h": 16,
    "kind": "dashed",
    "sharp_group": "bottom",
    "sharp_dash_colour": "#325376",
    "sharp_persist_band_px": 12,
    "sharp_activation_latch": true,
    "sharp_latch_transit_feet": "entry_pad",
    "sharp_latch_rearm": "on_activation"
   },
   {
    "x": 1004,
    "y": 144,
    "w": 88,
    "h": 16,
    "kind": "dashed",
    "sharp_group": "top",
    "sharp_dash_colour": "#325376",
    "sharp_persist_band_px": 12,
    "sharp_activation_latch": true,
    "sharp_latch_transit_feet": "entry_pad",
    "sharp_latch_rearm": "on_activation"
   },
   {
    "x": 88,
    "y": 532,
    "w": 40,
    "h": 40,
    "kind": "warp",
    "subtype": "static",
    "exit_x": 780,
    "exit_y": 184,
    "reset": "on_respawn"
   },
   {
    "x": 376,
    "y": 292,
    "w": 40,
    "h": 40,
    "kind": "warp",
    "subtype": "static",
    "exit_x": 1020,
    "exit_y": 144,
    "reset": "on_respawn"
   },
   {
    "x": 1002,
    "y": 388,
    "w": 40,
    "h": 40,
    "kind": "warp",
    "subtype": "static",
    "exit_x": 108,
    "exit_y": 230,
    "reset": "on_respawn"
   },
   {
    "x": 1050,
    "y": 244,
    "w": 40,
    "h": 40,
    "kind": "warp",
    "subtype": "static",
    "exit_x": 348,
    "exit_y": 144,
    "reset": "on_respawn",
    "sharp_slide_to_x": 974,
    "sharp_slide_trigger": "tr_exit_right"
   },
   {
    "x": 1144,
    "y": 532,
    "w": 40,
    "h": 40,
    "kind": "warp",
    "subtype": "static",
    "exit_x": 396,
    "exit_y": 578,
    "reset": "on_respawn"
   }
  ],
  "hazards": [
   {
    "type": "sharp_carrier",
    "mode": "homing_column",
    "x": 612,
    "y": 0,
    "w": 52,
    "h": 720,
    "w_visual": 52,
    "w_lethal": 44,
    "start_cx": 638,
    "speed": 120,
    "clamp": [
     52,
     1228
    ],
    "teeth_pitch": 16
   }
  ]
 }
}


static func _d29_deep_eq(a: Variant, b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return absf(float(a) - float(b)) < 0.000001
	if typeof(a) != typeof(b):
		return false
	if a is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in (a as Dictionary).keys():
			if not (b as Dictionary).has(k):
				return false
			if not _d29_deep_eq(a[k], b[k]):
				return false
		return true
	if a is Array:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in range((a as Array).size()):
			if not _d29_deep_eq(a[i], b[i]):
				return false
		return true
	return a == b


static func _d29_mr(r: Array) -> Array:
	return [1280.0 - float(r[0]) - float(r[2]), float(r[1]),
		float(r[2]), float(r[3])]


static func _d29_mirror_expected(lv: Dictionary) -> Dictionary:
	var m: Dictionary = lv.duplicate(true)
	var W := 1280.0
	m["spawn"] = {"x": W - float(m["spawn"]["x"]),
		"y": float(m["spawn"]["y"])}
	m["door"] = {"x": W - float(m["door"]["x"]),
		"y": float(m["door"]["y"])}
	for p in m["platforms"]:
		p["x"] = W - float(p["x"]) - float(p["w"])
		if str(p.get("kind", "")) == "warp":
			p["exit_x"] = W - float(p["exit_x"])
			if p.has("sharp_slide_to_x"):
				p["sharp_slide_to_x"] = W - float(p["sharp_slide_to_x"])
				p["sharp_slide_trigger"] = "tr_exit_left"
		if p.has("sharp_trigger_cx"):
			p["sharp_trigger_cx"] = W - float(p["sharp_trigger_cx"])
			p["stand_time"] = float(p["stand_time"]) * 0.6
	for h in m["hazards"]:
		h["x"] = W - float(h["x"]) - float(h["w"])
		match str(h.get("mode", "")):
			"cluster_slide":
				var st: Array = []
				for v in h["stations"]:
					st.append(W - float(v) - 14.0)
				h["stations"] = st
				h["slide_speed"] = 447
				h["detach1_cx"] = W - float(h["detach1_cx"])
				h["detach2_cx"] = W - float(h["detach2_cx"])
				var pil: Dictionary = h["pillar"]
				pil["rect"] = _d29_mr(pil["rect"])
				pil["trigger_cx"] = W - float(pil["trigger_cx"])
				pil["rise_s"] = 0.13
				pil["spike_rect"] = _d29_mr(pil["spike_rect"])
				h["passes"] = [{"delay_s": 0.91, "w": 36, "speed": 918},
					{"delay_s": 2.08, "w": 56, "speed": 801}]
			"pyramid":
				h["spike_rect"] = _d29_mr(h["spike_rect"])
				h["trigger_cx_ge"] = W - float(h["trigger_cx_le"])
				h.erase("trigger_cx_le")
				h["growth_s"] = 1.63
				var ts: Array = []
				for r in h["tiers_sunk"]:
					ts.append(_d29_mr(r))
				h["tiers_sunk"] = ts
				var tr2: Array = []
				for r in h["tiers_risen"]:
					tr2.append(_d29_mr(r))
				h["tiers_risen"] = tr2
				h["risen_dwell_min_s"] = 0.65
				h["risen_dwell_cap_s"] = 4.55
				h["creep_s"] = 0.52
				h["sink_s"] = 0.39
				h["sunk_dwell_s"] = 3.25
				h["rise_s"] = 0.91
			"chasing_spike":
				h["spike_rect"] = _d29_mr(h["spike_rect"])
				h["chase_activate_cx"] = W - float(h["chase_activate_cx"])
				h["chase_turn_back_cx"] = W - float(h["chase_turn_back_cx"])
				h["speed_door_side"] = 265
				h["speed_away"] = 234
				var tr: Dictionary = h["trail"]
				tr["arm_cx"] = W - float(tr["arm_cx"])
				tr["grid_x0"] = 1194
				tr["station_line"] = "right_edge"
				tr["delay_s"] = 0.13
				tr["rate_s"] = 0.52
				h["reversal_delay_s"] = 0.65
			"corridor_saw":
				h["sweep_speed"] = 660  # DATA-8 cap deviation
				h["bottom_sweep_speed"] = 462  # 300 x 1.54, DATA-8
				h["gap_drop_s"] = 0.33
				for c in h["corridors"]:
					c["entry"] = "right" if str(c["entry"]) == "left" else "left"
					if c["gap_cx"] != null:
						c["gap_cx"] = W - float(c["gap_cx"])
				var bs: Array = []
				for st2 in h["bottom_stations"]:
					bs.append({"rect": _d29_mr(st2["rect"])})
				h["bottom_stations"] = bs
				h["bottom_fill_ahead_px"] = -122
				h["segment_redrop_s"] = 0.59
			"homing_column":
				h["start_cx"] = W - float(h["start_cx"])
				h["speed"] = 185
	return m



# Door 30 (15 Dec 2026, DESIGN-SPEC rev. 2.4 sections 6/10):
# exact shipped Escape level data (normal form, JSON literal).
# Mirror derived by _d30_mirror_expected (section 5 single-
# application scaling), pinned field-by-field. Mirrors
# tools/check_levels.py _check_d30_fields -- never drift.
const D30_EXPECTED := {
 "L146": {
  "id": "L146",
  "palette": 73,
  "template": "escape",
  "variation": "D30S1V1",
  "spawn": {
   "x": 184,
   "y": 482
  },
  "door": {
   "x": 1200,
   "y": 530
  },
  "platforms": [
   {
    "x": 0,
    "y": 0,
    "w": 190,
    "h": 384,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 384,
    "w": 46,
    "h": 336,
    "kind": "solid"
   },
   {
    "x": 768,
    "y": 0,
    "w": 46,
    "h": 190,
    "kind": "solid"
   },
   {
    "x": 814,
    "y": 156,
    "w": 20,
    "h": 28,
    "kind": "solid"
   },
   {
    "x": 1056,
    "y": 0,
    "w": 94,
    "h": 480,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 530,
    "w": 1056,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 1152,
    "y": 530,
    "w": 94,
    "h": 46,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 576,
    "w": 190,
    "h": 48,
    "kind": "solid"
   },
   {
    "x": 528,
    "y": 434,
    "w": 48,
    "h": 48,
    "kind": "solid"
   },
   {
    "x": 916,
    "y": 192,
    "w": 136,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   },
   {
    "x": 1012,
    "y": 240,
    "w": 40,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   },
   {
    "x": 1012,
    "y": 288,
    "w": 40,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   },
   {
    "x": 1012,
    "y": 336,
    "w": 40,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   },
   {
    "x": 1012,
    "y": 384,
    "w": 40,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   },
   {
    "x": 1012,
    "y": 432,
    "w": 40,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   },
   {
    "x": 1012,
    "y": 480,
    "w": 40,
    "h": 8,
    "kind": "dashed",
    "escape_prox_feet": 12,
    "escape_dash_colour": "#3B4F78",
    "escape_one_way": true
   }
  ],
  "hazards": [
   {
    "type": "spikes",
    "x": 536,
    "y": 512,
    "w": 30,
    "h": 18,
    "dir": "up",
    "shape": "mound"
   },
   {
    "type": "escape_carrier",
    "mode": "rung_climb",
    "x": 142,
    "y": 482,
    "w": 62,
    "h": 48,
    "block_home": [
     142,
     482,
     62,
     48
    ],
    "push_speed": 206,
    "push_carry": true,
    "push_jumpoff_vx": "input_x_run",
    "platform_rects": [
     [
      916,
      192,
      136,
      8
     ],
     [
      1012,
      240,
      40,
      8
     ],
     [
      1012,
      288,
      40,
      8
     ],
     [
      1012,
      336,
      40,
      8
     ],
     [
      1012,
      384,
      40,
      8
     ],
     [
      1012,
      432,
      40,
      8
     ],
     [
      1012,
      480,
      40,
      8
     ]
    ],
    "prox_feet": 12,
    "dash_colour": "#3B4F78",
    "one_way": true,
    "fill_rect": [
     1056,
     530,
     96,
     46
    ],
    "fill_arm": "grounded_on_top_segment",
    "fill_trigger_feet": 390,
    "fill_slide_s": 0.33,
    "star_collect_r": 13
   }
  ]
 },
 "L147": {
  "id": "L147",
  "palette": 73,
  "template": "escape",
  "variation": "D30S2V1",
  "spawn": {
   "x": 120,
   "y": 530
  },
  "door": {
   "x": 1200,
   "y": 530
  },
  "platforms": [
   {
    "x": 6,
    "y": 0,
    "w": 46,
    "h": 530,
    "kind": "solid"
   },
   {
    "x": 1254,
    "y": 0,
    "w": 26,
    "h": 530,
    "kind": "solid"
   },
   {
    "x": 6,
    "y": 530,
    "w": 286,
    "h": 94,
    "kind": "solid"
   },
   {
    "x": 342,
    "y": 530,
    "w": 622,
    "h": 94,
    "kind": "solid"
   },
   {
    "x": 1014,
    "y": 530,
    "w": 266,
    "h": 94,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "spikes",
    "x": 156,
    "y": 520,
    "w": 38,
    "h": 10,
    "dir": "up",
    "shape": "mound"
   },
   {
    "type": "spikes",
    "x": 832,
    "y": 508,
    "w": 26,
    "h": 22,
    "dir": "up",
    "shape": "mound"
   },
   {
    "type": "escape_carrier",
    "mode": "ball_row",
    "x": 138,
    "y": 200,
    "w": 972,
    "h": 330,
    "ball_cxs": [
     186,
     450,
     654,
     858,
     1062
    ],
    "r": 48,
    "cy_apex": 248,
    "cy_contact": 482,
    "period_s": 2.0,
    "offsets": [
     0.5,
     0,
     0.5,
     0,
     0.5
    ],
    "waveform": "parabola_bounce",
    "star_collect_r": 13
   }
  ]
 },
 "L148": {
  "id": "L148",
  "palette": 73,
  "template": "escape",
  "variation": "D30S3V1",
  "spawn": {
   "x": 660,
   "y": 180
  },
  "door": {
   "x": 1232,
   "y": 530
  },
  "platforms": [
   {
    "x": 0,
    "y": 0,
    "w": 1280,
    "h": 94,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 94,
    "w": 222,
    "h": 338,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 530,
    "w": 462,
    "h": 94,
    "kind": "solid"
   },
   {
    "x": 560,
    "y": 530,
    "w": 526,
    "h": 94,
    "kind": "solid"
   },
   {
    "x": 1184,
    "y": 530,
    "w": 96,
    "h": 94,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "spikes",
    "x": 810,
    "y": 94,
    "w": 28,
    "h": 10,
    "dir": "down",
    "shape": "mound"
   },
   {
    "type": "escape_carrier",
    "mode": "diamond_fall",
    "x": 759,
    "y": 481,
    "w": 48,
    "h": 48,
    "spawn": [
     783,
     505
    ],
    "diag": 48,
    "lethal_r": 20,
    "speed_px_s": 110,
    "turn_deg_s": 180,
    "rotation_deg_s": 180,
    "activation": "ac0",
    "bounce_restitution": 1.0,
    "bounce_offset": 24,
    "initial_heading": "toward_hero_at_ac0",
    "spawn_block_rect": [
     704,
     482,
     46,
     48
    ],
    "spawn_block_sink_ac": 0.13,
    "spawn_block_sink_s": 0.37,
    "spawn_block_solid": false,
    "star_collect_r": 13
   }
  ]
 },
 "L149": {
  "id": "L149",
  "palette": 73,
  "template": "escape",
  "variation": "D30S4V1",
  "spawn": {
   "x": 120,
   "y": 470
  },
  "door": {
   "x": 1064,
   "y": 482
  },
  "platforms": [
   {
    "x": 992,
    "y": 0,
    "w": 288,
    "h": 384,
    "kind": "solid"
   },
   {
    "x": 944,
    "y": 380,
    "w": 22,
    "h": 102,
    "kind": "solid"
   },
   {
    "x": 944,
    "y": 482,
    "w": 336,
    "h": 238,
    "kind": "solid"
   },
   {
    "x": 1136,
    "y": 384,
    "w": 144,
    "h": 98,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "escape_carrier",
    "mode": "dot_face",
    "x": 143,
    "y": 111,
    "w": 690,
    "h": 402,
    "dot_centres": [
     [
      200,
      120
     ],
     [
      776,
      120
     ],
     [
      248,
      168
     ],
     [
      296,
      168
     ],
     [
      344,
      168
     ],
     [
      392,
      168
     ],
     [
      440,
      168
     ],
     [
      536,
      168
     ],
     [
      584,
      168
     ],
     [
      632,
      168
     ],
     [
      680,
      168
     ],
     [
      728,
      168
     ],
     [
      296,
      216
     ],
     [
      344,
      216
     ],
     [
      392,
      216
     ],
     [
      584,
      216
     ],
     [
      632,
      216
     ],
     [
      680,
      216
     ],
     [
      344,
      264
     ],
     [
      392,
      264
     ],
     [
      584,
      264
     ],
     [
      632,
      264
     ],
     [
      152,
      312
     ],
     [
      824,
      312
     ],
     [
      200,
      360
     ],
     [
      776,
      360
     ],
     [
      200,
      408
     ],
     [
      248,
      408
     ],
     [
      296,
      408
     ],
     [
      344,
      408
     ],
     [
      632,
      408
     ],
     [
      680,
      408
     ],
     [
      728,
      408
     ],
     [
      776,
      408
     ],
     [
      248,
      456
     ],
     [
      296,
      456
     ],
     [
      344,
      456
     ],
     [
      392,
      456
     ],
     [
      440,
      456
     ],
     [
      488,
      456
     ],
     [
      536,
      456
     ],
     [
      584,
      456
     ],
     [
      632,
      456
     ],
     [
      680,
      456
     ],
     [
      728,
      456
     ],
     [
      344,
      504
     ],
     [
      392,
      504
     ],
     [
      440,
      504
     ],
     [
      488,
      504
     ],
     [
      536,
      504
     ],
     [
      584,
      504
     ],
     [
      632,
      504
     ]
    ],
    "dot_r": 9,
    "collect_expand": 9,
    "unlock_count": 51,
    "locked_visual": "none",
    "bounds": {
     "cx": [
      20,
      1260
     ],
     "feet_min": 78,
     "death_feet": 760
    },
    "star_collect_r": 13
   }
  ],
  "jetpack": {
   "enabled": true,
   "fly_speed": 180,
   "thrust_accel": 4000,
   "gravity": 2000,
   "max_rise": 320,
   "max_fall": 270
  }
 },
 "L150": {
  "id": "L150",
  "palette": 73,
  "template": "escape",
  "variation": "D30S5V1",
  "keys": [{"x": 200, "y": 462}],  # keys-splice 16 Dec 2026
  "spawn": {
   "x": 120,
   "y": 482
  },
  "door": {
   "x": 1167,
   "y": 482
  },
  "platforms": [
   {
    "x": 0,
    "y": 0,
    "w": 1280,
    "h": 336,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 482,
    "w": 1280,
    "h": 238,
    "kind": "solid"
   },
   {
    "x": 0,
    "y": 336,
    "w": 40,
    "h": 146,
    "kind": "solid"
   },
   {
    "x": 1238,
    "y": 336,
    "w": 42,
    "h": 146,
    "kind": "solid"
   }
  ],
  "hazards": [
   {
    "type": "escape_carrier",
    "mode": "staircase",
    "x": 40,
    "y": 96,
    "w": 1198,
    "h": 386,
    "phase_bases": [
     482,
     384,
     240,
     144,
     192
    ],
    "door_cx": 1167,
    "phase_spawns": [
     [
      120,
      482
     ],
     [
      120,
      482
     ],
     [
      120,
      482
     ],
     [
      120,
      482
     ],
     [
      120,
      482
     ]
    ],
    "corridor_rects": [
     [
      [
       40,
       336,
       1198,
       146
      ]
     ],
     [
      [
       40,
       384,
       384,
       98
      ],
      [
       88,
       336,
       718,
       98
      ],
      [
       184,
       288,
       862,
       98
      ],
      [
       520,
       240,
       526,
       96
      ],
      [
       760,
       192,
       286,
       96
      ],
      [
       1046,
       240,
       48,
       146
      ],
      [
       1094,
       288,
       144,
       98
      ]
     ],
     [
      [
       40,
       434,
       766,
       48
      ],
      [
       134,
       386,
       672,
       48
      ],
      [
       568,
       338,
       238,
       48
      ],
      [
       614,
       288,
       192,
       50
      ],
      [
       616,
       240,
       190,
       48
      ],
      [
       662,
       192,
       144,
       48
      ],
      [
       712,
       144,
       526,
       96
      ],
      [
       760,
       96,
       190,
       48
      ]
     ],
     [
      [
       40,
       434,
       862,
       48
      ],
      [
       854,
       386,
       144,
       48
      ],
      [
       710,
       338,
       288,
       48
      ],
      [
       614,
       288,
       144,
       50
      ],
      [
       662,
       240,
       192,
       48
      ],
      [
       760,
       192,
       192,
       48
      ],
      [
       854,
       144,
       192,
       48
      ],
      [
       950,
       96,
       288,
       48
      ]
     ],
     [
      [
       88,
       434,
       190,
       48
      ],
      [
       230,
       386,
       192,
       48
      ],
      [
       376,
       338,
       192,
       48
      ],
      [
       520,
       290,
       192,
       48
      ],
      [
       662,
       242,
       192,
       48
      ],
      [
       806,
       194,
       192,
       48
      ],
      [
       950,
       146,
       288,
       46
      ]
     ]
    ],
    "ladder_rects": [
     [
      764,
      240,
      40,
      8
     ],
     [
      764,
      288,
      40,
      8
     ],
     [
      764,
      336,
      40,
      8
     ],
     [
      764,
      384,
      40,
      8
     ],
     [
      764,
      432,
      40,
      8
     ]
    ],
    "prox_feet": 12,
    "eye_colour": "#750004",
    "eye_phases": [
     [
      {
       "rect": [
        324,
        82,
        228,
        142
       ],
       "area": 2662,
       "shape": "almond"
      },
      {
       "rect": [
        728,
        82,
        230,
        144
       ],
       "area": 2642,
       "shape": "almond"
      }
     ],
     [
      {
       "rect": [
        32,
        84,
        196,
        64
       ],
       "area": 1440,
       "shape": "claw"
      },
      {
       "rect": [
        432,
        84,
        196,
        64
       ],
       "area": 1472,
       "shape": "claw"
      }
     ],
     [
      {
       "rect": [
        102,
        140,
        154,
        94
       ],
       "area": 1241,
       "shape": "wing"
      },
      {
       "rect": [
        380,
        140,
        154,
        94
       ],
       "area": 1247,
       "shape": "wing"
      }
     ],
     [
      {
       "rect": [
        140,
        180,
        110,
        66
       ],
       "area": 654,
       "shape": "wing"
      },
      {
       "rect": [
        344,
        180,
        108,
        66
       ],
       "area": 646,
       "shape": "wing"
      }
     ],
     [
      {
       "rect": [
        72,
        176,
        58,
        30
       ],
       "area": 212,
       "shape": "almond"
      },
      {
       "rect": [
        188,
        176,
        52,
        26
       ],
       "area": 197,
       "shape": "almond"
      }
     ]
    ],
    "transition_s": 2.6,
    "split_s": 0.53,
    "absent_s": 1.5,
    "flash_s": 0.57,
    "star_persists": true,
    "star_collect_r": 13
   }
  ],
  "invert_palette": true
 }
}


static func _d30_mr(r: Array) -> Array:
	return [1280.0 - float(r[0]) - float(r[2]), float(r[1]),
		float(r[2]), float(r[3])]


static func _d30_mirror_expected(lv: Dictionary) -> Dictionary:
	var m: Dictionary = lv.duplicate(true)
	var W := 1280.0
	m["spawn"] = {"x": W - float(m["spawn"]["x"]),
		"y": float(m["spawn"]["y"])}
	m["door"] = {"x": W - float(m["door"]["x"]),
		"y": float(m["door"]["y"])}
	for p in m["platforms"]:
		p["x"] = W - float(p["x"]) - float(p["w"])
	for h in m["hazards"]:
		h["x"] = W - float(h["x"]) - float(h["w"])
		if str(h.get("type", "")) != "escape_carrier":
			continue
		match str(h.get("mode", "")):
			"rung_climb":
				h["block_home"] = _d30_mr(h["block_home"])
				h["push_speed"] = 317
				var pr: Array = []
				for r in h["platform_rects"]:
					pr.append(_d30_mr(r))
				h["platform_rects"] = pr
				h["fill_rect"] = _d30_mr(h["fill_rect"])
				h["fill_slide_s"] = 0.21
			"ball_row":
				var cxs: Array = []
				for v in h["ball_cxs"]:
					cxs.append(W - float(v))
				cxs.sort()
				h["ball_cxs"] = cxs
				h["period_s"] = 1.3
			"diamond_fall":
				h["spawn"] = [W - float(h["spawn"][0]),
					float(h["spawn"][1])]
				h["speed_px_s"] = 169
				h["turn_deg_s"] = 277
				h["rotation_deg_s"] = -277
				h["spawn_block_rect"] = _d30_mr(h["spawn_block_rect"])
			"dot_face":
				var dots: Array = []
				for c in h["dot_centres"]:
					dots.append([W - float(c[0]), float(c[1])])
				h["dot_centres"] = dots
			"staircase":
				h["door_cx"] = 113
				var spawns: Array = []
				for sp in h["phase_spawns"]:
					spawns.append([W - float(sp[0]), float(sp[1])])
				h["phase_spawns"] = spawns
				var corr: Array = []
				for ph in h["corridor_rects"]:
					var phr: Array = []
					for r in ph:
						phr.append(_d30_mr(r))
					corr.append(phr)
				h["corridor_rects"] = corr
				var lad: Array = []
				for r in h["ladder_rects"]:
					lad.append(_d30_mr(r))
				h["ladder_rects"] = lad
				for ph in h["eye_phases"]:
					for e in ph:
						e["rect"] = _d30_mr(e["rect"])
				h["transition_s"] = 1.69
				h["split_s"] = 0.34
				h["absent_s"] = 0.98
				h["flash_s"] = 0.37
	return m


# Door 31 (15 Dec 2026, DESIGN-SPEC rev. 3.1 sections
# 6/10): exact shipped Startup level data (normal form).
# Mirror derived by _d31_mirror_expected (section 5).
# Mirrors check_levels.py -- never drift.
const D31_EXPECTED := {
 "L151": {
  "door": {
   "x": 1150,
   "y": 530
  },
  "hazards": [
   {
    "dir": "up",
    "h": 13,
    "type": "spikes",
    "w": 44,
    "x": 817,
    "y": 517
   },
   {
    "dir": "up",
    "h": 13,
    "type": "spikes",
    "w": 44,
    "x": 1009,
    "y": 517
   },
   {
    "chunk_rect": [
     480,
     530,
     48,
     190
    ],
    "chunk_sink": 600,
    "chunk_support": "carved_at_fire",
    "chunk_trigger_cx": 446,
    "door_panel_h": 40,
    "door_panel_w": 34,
    "door_slide_s": 0.13,
    "door_standard_frame": "suppressed",
    "door_win_h": 54,
    "door_win_w": 36,
    "dot_colour": "platform",
    "dot_cy": 502,
    "dot_r": 8,
    "dot_restore_on_respawn": true,
    "h": 190,
    "mode": "saw_start",
    "mound_delay_s": 0.43,
    "mound_rise_s": 0.1,
    "popup_delay_s": 0.33,
    "popup_latch": true,
    "popup_pop_s": 0.87,
    "popup_trigger_feet_y": 530,
    "saw_cy": 530,
    "saw_fall_min_gap": 120,
    "saw_hole_r": 13,
    "saw_lethal_r": 92,
    "saw_r": 100,
    "saw_speed": 120,
    "saw_start_cx": 85,
    "saw_trigger_cx": 450,
    "slot_sink": 600,
    "spring_contact": "falling_cross520_or_grounded_overlap",
    "spring_launch_vy": -1100,
    "star_collect_r": 13,
    "type": "startup_carrier",
    "w": 48,
    "x": 480,
    "y": 530
   }
  ],
  "id": "L151",
  "palette": 74,
  "platforms": [
   {
    "h": 190,
    "kind": "solid",
    "w": 336,
    "x": 0,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 896,
    "x": 384,
    "y": 530
   }
  ],
  "spawn": {
   "x": 214,
   "y": 530
  },
  "template": "startup",
  "variation": "D31S1V1"
 },
 "L152": {
  "door": {
   "x": 1200,
   "y": 530
  },
  "hazards": [
   {
    "dir": "up",
    "h": 13,
    "type": "spikes",
    "w": 44,
    "x": 341,
    "y": 517
   },
   {
    "dir": "up",
    "h": 13,
    "type": "spikes",
    "w": 44,
    "x": 437,
    "y": 517
   },
   {
    "chunk_sink": 600,
    "door_panel_h": 40,
    "door_panel_w": 34,
    "door_slide_s": 0.13,
    "door_standard_frame": "suppressed",
    "door_win_h": 54,
    "door_win_w": 36,
    "dot_colour": "platform",
    "dot_cy": 502,
    "dot_r": 8,
    "dot_restore_on_respawn": true,
    "dots": [
     981,
     1029,
     1077,
     1125
    ],
    "h": 50,
    "mode": "popup_dots",
    "mound_delay_s": 0.43,
    "mound_rise_s": 0.1,
    "popup_delay_s": 0.33,
    "popup_latch": true,
    "popup_pop_s": 0.87,
    "popup_rect": [
     673,
     480,
     44,
     50
    ],
    "popup_trigger_feet_y": 530,
    "popup_trigger_zone": [
     641,
     673
    ],
    "saw_cy": 530,
    "saw_fall_min_gap": 120,
    "saw_hole_r": 13,
    "saw_lethal_r": 92,
    "saw_r": 100,
    "saw_speed": 120,
    "saw_start_cx": -450,
    "saw_trigger": "ac0",
    "slot_sink": 600,
    "spring_contact": "falling_cross520_or_grounded_overlap",
    "spring_launch_vy": -1100,
    "star_collect_r": 13,
    "type": "startup_carrier",
    "w": 44,
    "x": 673,
    "y": 480
   }
  ],
  "id": "L152",
  "palette": 74,
  "platforms": [
   {
    "h": 190,
    "kind": "solid",
    "w": 1280,
    "x": 0,
    "y": 530
   }
  ],
  "spawn": {
   "x": 160,
   "y": 530
  },
  "template": "startup",
  "variation": "D31S2V1"
 },
 "L153": {
  "keys": [{"x": 125, "y": 510}],  # keys-splice 16 Dec 2026
  "door": {
   "x": 1200,
   "y": 530
  },
  "hazards": [
   {
    "chunk_sink": 600,
    "door_panel_h": 40,
    "door_panel_w": 34,
    "door_slide_s": 0.13,
    "door_standard_frame": "suppressed",
    "door_win_h": 54,
    "door_win_w": 36,
    "dot_colour": "platform",
    "dot_cy": 502,
    "dot_r": 8,
    "dot_restore_on_respawn": true,
    "dots": [
     694,
     742,
     790,
     838
    ],
    "h": 50,
    "mode": "falling_spring",
    "mound_delay_s": 0.43,
    "mound_rise_s": 0.1,
    "popup_delay_s": 0.33,
    "popup_latch": true,
    "popup_pop_s": 0.87,
    "popup_rect": [
     432,
     480,
     44,
     50
    ],
    "popup_trigger_feet_y": 530,
    "popup_trigger_zone": [
     400,
     432
    ],
    "saw_cy": 530,
    "saw_fall_gap_x": 910,
    "saw_fall_min_gap": 120,
    "saw_hole_r": 13,
    "saw_lethal_r": 92,
    "saw_r": 100,
    "saw_speed": 120,
    "saw_start_cx": -450,
    "saw_trigger": "ac0",
    "slot_sink": 600,
    "spring_contact": "falling_cross520_or_grounded_overlap",
    "spring_launch_vy": -1100,
    "spring_pads": [
     {
      "bar": [
       877,
       520,
       17,
       4
      ],
      "colour": "platform",
      "cx": 885,
      "launch_vy": -1100,
      "pop_up": false,
      "stem": [
       883,
       524,
       4,
       6
      ]
     },
     {
      "bar": [
       1069,
       520,
       17,
       4
      ],
      "colour": "platform",
      "cx": 1077,
      "launch_vy": -1100,
      "pop_up": false,
      "stem": [
       1075,
       524,
       4,
       6
      ]
     }
    ],
    "spring_pads_cx": [
     885,
     1077
    ],
    "star_collect_r": 13,
    "type": "startup_carrier",
    "w": 44,
    "x": 432,
    "y": 480
   }
  ],
  "id": "L153",
  "palette": 74,
  "platforms": [
   {
    "h": 190,
    "kind": "solid",
    "w": 480,
    "x": 0,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 382,
    "x": 528,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 44,
    "x": 1054,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 128,
    "x": 1152,
    "y": 530
   }
  ],
  "spawn": {
   "x": 160,
   "y": 530
  },
  "template": "startup",
  "variation": "D31S3V1"
 },
 "L154": {
  "door": {
   "x": 1200,
   "y": 530
  },
  "hazards": [
   {
    "chunk_sink": 600,
    "door_panel_h": 40,
    "door_panel_w": 34,
    "door_slide_s": 0.13,
    "door_standard_frame": "suppressed",
    "door_win_h": 54,
    "door_win_w": 36,
    "dot_colour": "platform",
    "dot_cy": 502,
    "dot_r": 8,
    "dot_restore_on_respawn": true,
    "dots": [
     515
    ],
    "h": 50,
    "mode": "spring_pillars",
    "mound_delay_s": 0.43,
    "mound_rise_s": 0.1,
    "popup_delay_s": 0.33,
    "popup_latch": true,
    "popup_pop_s": 0.87,
    "popup_rect": [
     205,
     480,
     44,
     50
    ],
    "popup_trigger_feet_y": 530,
    "popup_trigger_zone": [
     173,
     205
    ],
    "saw_cy": 530,
    "saw_fall_gap_x": 684,
    "saw_fall_min_gap": 120,
    "saw_hole_r": 13,
    "saw_lethal_r": 92,
    "saw_r": 100,
    "saw_speed": 120,
    "saw_start_cx": -450,
    "saw_trigger": "ac0",
    "slot_sink": 600,
    "spring_contact": "falling_cross520_or_grounded_overlap",
    "spring_launch_vy": -1100,
    "spring_pads": [
     {
      "bar": [
       656,
       520,
       17,
       4
      ],
      "colour": "platform",
      "cx": 664,
      "launch_vy": -1100,
      "pop_up": false,
      "stem": [
       662,
       524,
       4,
       6
      ]
     },
     {
      "bar": [
       842,
       520,
       17,
       4
      ],
      "colour": "platform",
      "cx": 850,
      "launch_vy": -1100,
      "pop_up": false,
      "stem": [
       848,
       524,
       4,
       6
      ]
     }
    ],
    "spring_pads_cx": [
     664,
     850
    ],
    "star_collect_r": 13,
    "type": "startup_carrier",
    "w": 44,
    "x": 205,
    "y": 480
   }
  ],
  "id": "L154",
  "palette": 74,
  "platforms": [
   {
    "h": 190,
    "kind": "solid",
    "w": 251,
    "x": 0,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 383,
    "x": 301,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 44,
    "x": 830,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 354,
    "x": 926,
    "y": 530
   }
  ],
  "spawn": {
   "x": 110,
   "y": 530
  },
  "template": "startup",
  "variation": "D31S4V1"
 },
 "L155": {
  "door": {
   "x": 1109,
   "y": 530
  },
  "hazards": [
   {
    "chunk_sink": 600,
    "door_frame": [
     1087,
     480,
     48,
     50
    ],
    "door_panel": [
     1092,
     490,
     34,
     40
    ],
    "door_panel_h": 40,
    "door_panel_w": 34,
    "door_retreat_dx": 48,
    "door_slide_s": 0.13,
    "door_standard_frame": "suppressed",
    "door_win_h": 54,
    "door_win_rect": [
     1091,
     476,
     36,
     54
    ],
    "door_win_w": 36,
    "dot_colour": "platform",
    "dot_cy": 502,
    "dot_r": 8,
    "dot_restore_on_respawn": true,
    "h": 23,
    "mode": "door_saw",
    "mound_delay_s": 0.43,
    "mound_rect": [
     847,
     507,
     46,
     23
    ],
    "mound_rise_s": 0.1,
    "mound_trigger_cx": 755,
    "popup_delay_s": 0.33,
    "popup_latch": true,
    "popup_pop_s": 0.87,
    "popup_trigger_feet_y": 530,
    "saw_cy": 530,
    "saw_fall_min_gap": 120,
    "saw_hole_r": 13,
    "saw_lethal_r": 92,
    "saw_r": 100,
    "saw_speed": 120,
    "saw_start_cx": -450,
    "saw_trigger": "ac0",
    "slot_rect": [
     1087,
     530,
     48,
     190
    ],
    "slot_sink": 600,
    "slot_trigger_cx": 1028,
    "spawn": [
     120,
     530
    ],
    "spring_contact": "falling_cross520_or_grounded_overlap",
    "spring_launch_vy": -1100,
    "spring_pads": [
     {
      "bar": [
       145,
       520,
       17,
       4
      ],
      "colour": "platform",
      "cx": 153,
      "launch_vy": -1100,
      "pop_up": false,
      "stem": [
       151,
       524,
       4,
       6
      ]
     },
     {
      "bar": [
       288,
       520,
       17,
       4
      ],
      "colour": "platform",
      "cx": 296,
      "launch_vy": -1100,
      "pop_up": false,
      "stem": [
       294,
       524,
       4,
       6
      ]
     }
    ],
    "spring_pads_cx": [
     153,
     296
    ],
    "star_collect_r": 13,
    "type": "startup_carrier",
    "w": 46,
    "x": 847,
    "y": 507
   }
  ],
  "id": "L155",
  "palette": 74,
  "platforms": [
   {
    "h": 190,
    "kind": "solid",
    "w": 177,
    "x": 0,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 44,
    "x": 275,
    "y": 530
   },
   {
    "h": 190,
    "kind": "solid",
    "w": 861,
    "x": 419,
    "y": 530
   },
   {
    "h": 336,
    "kind": "solid",
    "w": 44,
    "x": 1231,
    "y": 384
   }
  ],
  "spawn": {
   "x": 120,
   "y": 530
  },
  "template": "startup",
  "variation": "D31S5V1"
 }
}


static func _d31_mr(r: Array) -> Array:
	return [1280.0 - float(r[0]) - float(r[2]), float(r[1]),
		float(r[2]), float(r[3])]


static func _d31_mirror_expected(lv: Dictionary) -> Dictionary:
	var m: Dictionary = lv.duplicate(true)
	var W := 1280.0
	m["spawn"] = {"x": W - float(m["spawn"]["x"]),
		"y": float(m["spawn"]["y"])}
	m["door"] = {"x": W - float(m["door"]["x"]),
		"y": float(m["door"]["y"])}
	for p in m["platforms"]:
		p["x"] = W - float(p["x"]) - float(p["w"])
	for h in m["hazards"]:
		h["x"] = W - float(h["x"]) - float(h["w"])
		if str(h.get("type", "")) != "startup_carrier":
			continue
		h["saw_speed"] = 185
		h["chunk_sink"] = 924
		h["slot_sink"] = 924
		h["popup_delay_s"] = 0.21
		h["popup_pop_s"] = 0.57
		h["mound_delay_s"] = 0.28
		h["mound_rise_s"] = 0.07
		h["door_slide_s"] = 0.08
		var mode31 := str(h.get("mode", ""))
		if mode31 == "saw_start":
			h["saw_start_cx"] = 1195
			h["saw_trigger_cx"] = 830
			h["chunk_rect"] = _d31_mr(h["chunk_rect"])
			h["chunk_trigger_cx"] = 834
		else:
			h["saw_start_cx"] = 1730
		if h.has("popup_rect"):
			h["popup_rect"] = _d31_mr(h["popup_rect"])
			var z31: Array = h["popup_trigger_zone"]
			h["popup_trigger_zone"] = [W - float(z31[1]),
				W - float(z31[0])]
		if h.has("dots"):
			var dots31: Array = []
			for v31 in h["dots"]:
				dots31.append(W - float(v31))
			dots31.sort()
			h["dots"] = dots31
		if h.has("spring_pads"):
			for pad31 in h["spring_pads"]:
				pad31["cx"] = W - float(pad31["cx"])
				pad31["bar"] = _d31_mr(pad31["bar"])
				pad31["stem"] = _d31_mr(pad31["stem"])
			var cxs31: Array = []
			for v31b in h["spring_pads_cx"]:
				cxs31.append(W - float(v31b))
			h["spring_pads_cx"] = cxs31
		if h.has("saw_fall_gap_x"):
			h["saw_fall_gap_x"] = W - float(h["saw_fall_gap_x"])
		if mode31 == "door_saw":
			h["spawn"] = [W - float(h["spawn"][0]),
				float(h["spawn"][1])]
			h["mound_rect"] = _d31_mr(h["mound_rect"])
			h["mound_trigger_cx"] = 525
			h["slot_rect"] = _d31_mr(h["slot_rect"])
			h["slot_trigger_cx"] = 252
			h["door_frame"] = _d31_mr(h["door_frame"])
			h["door_panel"] = _d31_mr(h["door_panel"])
			h["door_win_rect"] = _d31_mr(h["door_win_rect"])
	return m


# Door 32 (15 Dec 2026, DESIGN-SPEC rev.4.1 sections
# 6/10): exact shipped Keyrun level data (normal form).
# Mirror derived by _d32_mirror_expected (section 5).
# Mirrors check_levels.py -- never drift.
const D32_EXPECTED := {
 "L156": {
  "door": {
   "x": 984,
   "y": 482
  },
  "hazards": [],
  "id": "L156",
  "palette": 75,
  "platforms": [
   {
    "h": 238,
    "kind": "visual",
    "w": 102,
    "x": 234,
    "y": 244
   },
   {
    "anim": "collapse",
    "h": 238,
    "kind": "visual",
    "sweep_speed": 333,
    "trigger_x": 545,
    "w": 648,
    "x": 336,
    "y": 244
   },
   {
    "h": 238,
    "kind": "visual",
    "w": 66,
    "x": 984,
    "y": 244
   },
   {
    "draw": false,
    "h": 16,
    "kind": "solid",
    "w": 96,
    "x": 240,
    "y": 482
   },
   {
    "draw": false,
    "h": 16,
    "kind": "collapsing",
    "sweep_speed": 333,
    "trigger_x": 545,
    "w": 648,
    "x": 336,
    "y": 482
   },
   {
    "draw": false,
    "h": 16,
    "kind": "solid",
    "w": 68,
    "x": 984,
    "y": 482
   },
   {
    "draw": false,
    "h": 238,
    "kind": "solid",
    "w": 48,
    "x": 240,
    "y": 482
   },
   {
    "draw": false,
    "h": 238,
    "kind": "solid",
    "w": 48,
    "x": 336,
    "y": 482
   },
   {
    "draw": false,
    "h": 238,
    "kind": "solid",
    "w": 48,
    "x": 1000,
    "y": 482
   },
   {
    "anim": "pop",
    "h": 238,
    "kind": "visual",
    "trigger_x": 335,
    "w": 48,
    "x": 336,
    "y": 482
   },
   {
    "collision": "after_latch_disjoint",
    "dx": -96,
    "dy": 0,
    "h": 48,
    "kind": "proximity_slide",
    "latch": true,
    "reset": "on_respawn",
    "return_s": 0.07,
    "travel_s": 0.3,
    "trigger": {
     "kind": "hero_cx_le",
     "x": 270
    },
    "w": 96,
    "x": 234,
    "y": 434
   }
  ],
  "spawn": {
   "x": 280,
   "y": 482
  },
  "template": "keyrun",
  "variation": "D32S1V1",
  "keys": [
   {
    "x": 162,
    "y": 408
   }
  ]
 },
 "L157": {
  "coins": [
   {
    "x": 216,
    "y": 268
   },
   {
    "x": 456,
    "y": 268
   },
   {
    "x": 696,
    "y": 268
   },
   {
    "x": 72,
    "y": 412
   },
   {
    "x": 600,
    "y": 412
   },
   {
    "x": 888,
    "y": 412
   }
  ],
  "door": {
   "x": 1223,
   "y": 436
  },
  "hazards": [],
  "id": "L157",
  "palette": 75,
  "platforms": [
   {
    "h": 242,
    "kind": "solid",
    "w": 712,
    "x": 4,
    "y": 436
   },
   {
    "h": 242,
    "kind": "solid",
    "w": 464,
    "x": 810,
    "y": 436
   },
   {
    "h": 198,
    "kind": "solid",
    "w": 94,
    "x": 716,
    "y": 480
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 146,
    "x": 186,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 236,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 284,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 146,
    "x": 426,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 476,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 524,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 98,
    "x": 666,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 716,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 764,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 240,
    "x": 908,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 192,
    "x": 956,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 144,
    "x": 1004,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 1052,
    "y": 244
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 1100,
    "y": 196
   },
   {
    "h": 44,
    "kind": "key_cover",
    "role": "cover",
    "slide": "left",
    "travel_s": 0.13,
    "trigger": {
     "h": 92,
     "kind": "zone",
     "w": 46,
     "x": 764,
     "y": 388
    },
    "w": 94,
    "x": 716,
    "y": 436
   }
  ],
  "spawn": {
   "x": 118,
   "y": 436
  },
  "template": "keyrun",
  "variation": "D32S2V1",
  "win_sweep": {
   "accel": 46,
   "count": 9,
   "spacing": 48,
   "speed": 48,
   "start_x": 10,
   "trigger_x": 900,
   "y0": 27
  },
  "keys": [
   {
    "x": 740,
    "y": 455
   }
  ]
 },
 "L158": {
  "coins": [],
  "door": {
   "x": 1175,
   "y": 440
  },
  "hazards": [],
  "id": "L158",
  "keys": [
   {
    "x": 66,
    "y": 458
   }
  ],
  "palette": 75,
  "platforms": [
   {
    "h": 90,
    "kind": "solid",
    "w": 1272,
    "x": 4,
    "y": 56
   },
   {
    "h": 294,
    "kind": "solid",
    "w": 38,
    "x": 4,
    "y": 146
   },
   {
    "h": 294,
    "kind": "solid",
    "w": 38,
    "x": 1242,
    "y": 146
   },
   {
    "h": 280,
    "kind": "solid",
    "w": 38,
    "x": 4,
    "y": 440
   },
   {
    "h": 280,
    "kind": "solid",
    "w": 240,
    "x": 90,
    "y": 440
   },
   {
    "h": 240,
    "kind": "solid",
    "w": 48,
    "x": 42,
    "y": 480
   },
   {
    "h": 280,
    "kind": "solid",
    "w": 326,
    "x": 954,
    "y": 440
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 384,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 376,
    "y": 524
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 528,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 518,
    "y": 524
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 672,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 662,
    "y": 524
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 816,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 806,
    "y": 524
   },
   {
    "h": 40,
    "kind": "key_cover",
    "role": "cover",
    "slide": "right",
    "travel_s": 0.17,
    "trigger": {
     "dir": "left",
     "kind": "crossing",
     "seen_opposite": true,
     "x": 338
    },
    "w": 48,
    "x": 42,
    "y": 440
   }
  ],
  "spawn": {
   "x": 166,
   "y": 436
  },
  "template": "keyrun",
  "variation": "D32S3V1"
 },
 "L159": {
  "door": {
   "x": 1174,
   "y": 484
  },
  "gravity_flip": {
   "enabled": true,
   "rise_speed_px_s": 900
  },
  "hazards": [],
  "id": "L159",
  "palette": 75,
  "platforms": [
   {
    "h": 46,
    "kind": "solid",
    "w": 184,
    "x": 2,
    "y": 486
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 142,
    "x": 282,
    "y": 486
   },
   {
    "h": 46,
    "kind": "falling",
    "stand_time": 0.0,
    "trigger_above_px": 20,
    "w": 144,
    "x": 570,
    "y": 486
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 144,
    "x": 858,
    "y": 486
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 182,
    "x": 1098,
    "y": 486
   },
   {
    "h": 720,
    "kind": "solid",
    "w": 42,
    "x": 0,
    "y": 0
   },
   {
    "h": 432,
    "kind": "solid",
    "w": 38,
    "x": 1242,
    "y": 0
   },
   {
    "h": 188,
    "kind": "solid",
    "w": 38,
    "x": 1242,
    "y": 532
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 144,
    "x": 186,
    "y": 0
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 240,
    "x": 378,
    "y": 0
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 240,
    "x": 666,
    "y": 0
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 326,
    "x": 954,
    "y": 0
   },
   {
    "h": 44,
    "kind": "key_cover",
    "role": "pendant",
    "slide": "left",
    "travel_s": 0.13,
    "trigger": {
     "h": 96,
     "kind": "zone",
     "w": 96,
     "x": 906,
     "y": 0
    },
    "w": 48,
    "x": 954,
    "y": 48
   },
   {
    "h": 54,
    "kind": "key_cover",
    "role": "cover",
    "slide": "down",
    "travel_s": 0.13,
    "trigger": {
     "kind": "wall_rise",
     "top_max": 260,
     "x_min": 1200
    },
    "w": 38,
    "x": 1242,
    "y": 432
   }
  ],
  "spawn": {
   "x": 71,
   "y": 486
  },
  "template": "keyrun",
  "variation": "D32S4V1",
  "keys": [
   {
    "x": 1266,
    "y": 457
   }
  ]
 },
 "L160": {
  "door": {
   "x": 308,
   "y": 144
  },
  "hazards": [
   {
    "approach_trigger": {
     "dir": "right",
     "feet_y_max": 545,
     "feet_y_min": 500,
     "x": 790
    },
    "dir": "up",
    "h": 30,
    "lethal_ramp_s": 0.167,
    "type": "spikes",
    "w": 48,
    "x": 816,
    "y": 500
   },
   {
    "dir": "up",
    "h": 34,
    "lethal_ramp_s": 0.167,
    "stand_trigger": {
     "dwell_s": 0.2,
     "feet_y": 434,
     "x_max": 260,
     "x_min": 190
    },
    "type": "spikes",
    "w": 48,
    "x": 206,
    "y": 400
   },
   {
    "cy": -32,
    "despawn_cx": 1450,
    "inert_undrawn_off_pass": true,
    "passes": 1,
    "r": 170,
    "speed": 480,
    "star_collect_r": 13,
    "start_cx": 80,
    "trigger": {
     "cross_cx": 800,
     "dir": "left",
     "feet_y": 144,
     "prev_frame_any_feet": true,
     "step_max": 16
    },
    "type": "keyrun_saw"
   }
  ],
  "id": "L160",
  "palette": 75,
  "platforms": [
   {
    "h": 48,
    "kind": "solid",
    "w": 618,
    "x": 0,
    "y": 144
   },
   {
    "arm": "after_saw_despawn",
    "dx": 0,
    "dy": 48,
    "h": 48,
    "kind": "proximity_slide",
    "latch": true,
    "reentry": "seen_opposite_side_since_arm",
    "reset": "on_respawn",
    "return_s": 0.07,
    "travel_s": 0.3,
    "trigger": {
     "feet_y": 144,
     "kind": "hero_cx_le",
     "x": 1010
    },
    "w": 48,
    "x": 618,
    "y": 144
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 288,
    "x": 666,
    "y": 144
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 182,
    "x": 1098,
    "y": 144
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 574,
    "x": 0,
    "y": 240
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 560,
    "x": 720,
    "y": 240
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 286,
    "x": 0,
    "y": 336
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 850,
    "x": 430,
    "y": 336
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 864,
    "x": 0,
    "y": 434
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 272,
    "x": 1008,
    "y": 434
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 574,
    "x": 0,
    "y": 530
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 560,
    "x": 720,
    "y": 530
   },
   {
    "h": 92,
    "kind": "solid",
    "w": 146,
    "x": 574,
    "y": 580
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 144,
    "x": 954,
    "y": 144
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 146,
    "x": 574,
    "y": 240
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 144,
    "x": 286,
    "y": 336
   },
   {
    "frame_ledges": true,
    "h": 46,
    "kind": "dashed",
    "w": 144,
    "x": 864,
    "y": 434
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 146,
    "x": 574,
    "y": 530
   }
  ],
  "spawn": {
   "x": 644,
   "y": 580
  },
  "template": "keyrun",
  "variation": "D32S5V1",
  "keys": [
   {
    "x": 642,
    "y": 167
   }
  ]
 }
}

# Door 33 (15 Dec 2026, DESIGN-SPEC rev.2 sections
# 6/10): exact shipped Keyloc level data (normal form).
# Mirror derived by _d32_mirror_expected (section 5).
# Mirrors check_levels.py -- never drift.
const D33_EXPECTED := {
 "L161": {
  "door": {
   "x": 984,
   "y": 482
  },
  "hazards": [],
  "id": "L161",
  "palette": 76,
  "platforms": [
   {
    "h": 238,
    "kind": "visual",
    "w": 102,
    "x": 234,
    "y": 244
   },
   {
    "anim": "collapse",
    "h": 238,
    "kind": "visual",
    "sweep_speed": 333,
    "trigger_x": 545,
    "w": 648,
    "x": 336,
    "y": 244
   },
   {
    "h": 238,
    "kind": "visual",
    "w": 66,
    "x": 984,
    "y": 244
   },
   {
    "draw": false,
    "h": 16,
    "kind": "solid",
    "w": 96,
    "x": 240,
    "y": 482
   },
   {
    "draw": false,
    "h": 16,
    "kind": "collapsing",
    "sweep_speed": 333,
    "trigger_x": 545,
    "w": 648,
    "x": 336,
    "y": 482
   },
   {
    "draw": false,
    "h": 16,
    "kind": "solid",
    "w": 68,
    "x": 984,
    "y": 482
   },
   {
    "draw": false,
    "h": 238,
    "kind": "solid",
    "w": 48,
    "x": 240,
    "y": 482
   },
   {
    "draw": false,
    "h": 238,
    "kind": "solid",
    "w": 48,
    "x": 336,
    "y": 482
   },
   {
    "draw": false,
    "h": 238,
    "kind": "solid",
    "w": 48,
    "x": 1000,
    "y": 482
   },
   {
    "anim": "pop",
    "h": 238,
    "kind": "visual",
    "trigger_x": 335,
    "w": 48,
    "x": 336,
    "y": 482
   },
   {
    "collision": "after_latch_disjoint",
    "dx": -96,
    "dy": 0,
    "h": 48,
    "kind": "proximity_slide",
    "latch": true,
    "reset": "on_respawn",
    "return_s": 0.07,
    "travel_s": 0.3,
    "trigger": {
     "kind": "hero_cx_le",
     "x": 270
    },
    "w": 96,
    "x": 234,
    "y": 434
   }
  ],
  "spawn": {
   "x": 280,
   "y": 482
  },
  "template": "keyloc",
  "variation": "D33S1V1",
  "keys": [
   {
    "x": 162,
    "y": 408
   }
  ]
 },
 "L162": {
  "coins": [
   {
    "x": 216,
    "y": 268
   },
   {
    "x": 456,
    "y": 268
   },
   {
    "x": 696,
    "y": 268
   },
   {
    "x": 72,
    "y": 412
   },
   {
    "x": 600,
    "y": 412
   },
   {
    "x": 888,
    "y": 412
   }
  ],
  "door": {
   "x": 1223,
   "y": 436
  },
  "hazards": [],
  "id": "L162",
  "palette": 76,
  "platforms": [
   {
    "h": 242,
    "kind": "solid",
    "w": 712,
    "x": 4,
    "y": 436
   },
   {
    "h": 242,
    "kind": "solid",
    "w": 464,
    "x": 810,
    "y": 436
   },
   {
    "h": 198,
    "kind": "solid",
    "w": 94,
    "x": 716,
    "y": 480
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 146,
    "x": 186,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 236,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 284,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 146,
    "x": 426,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 476,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 524,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 98,
    "x": 666,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 716,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 764,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 240,
    "x": 908,
    "y": 388
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 192,
    "x": 956,
    "y": 340
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 144,
    "x": 1004,
    "y": 292
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 96,
    "x": 1052,
    "y": 244
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 48,
    "x": 1100,
    "y": 196
   },
   {
    "h": 44,
    "kind": "key_cover",
    "role": "cover",
    "slide": "left",
    "travel_s": 0.13,
    "trigger": {
     "h": 92,
     "kind": "zone",
     "w": 46,
     "x": 764,
     "y": 388
    },
    "w": 94,
    "x": 716,
    "y": 436
   }
  ],
  "spawn": {
   "x": 118,
   "y": 436
  },
  "template": "keyloc",
  "variation": "D33S2V1",
  "win_sweep": {
   "accel": 46,
   "count": 9,
   "spacing": 48,
   "speed": 48,
   "start_x": 10,
   "trigger_x": 900,
   "y0": 27
  },
  "keys": [
   {
    "x": 740,
    "y": 455
   }
  ]
 },
 "L163": {
  "coins": [],
  "door": {
   "x": 1175,
   "y": 440
  },
  "hazards": [],
  "id": "L163",
  "keys": [
   {
    "x": 66,
    "y": 458
   }
  ],
  "palette": 76,
  "platforms": [
   {
    "h": 90,
    "kind": "solid",
    "w": 1272,
    "x": 4,
    "y": 56
   },
   {
    "h": 294,
    "kind": "solid",
    "w": 38,
    "x": 4,
    "y": 146
   },
   {
    "h": 294,
    "kind": "solid",
    "w": 38,
    "x": 1242,
    "y": 146
   },
   {
    "h": 280,
    "kind": "solid",
    "w": 38,
    "x": 4,
    "y": 440
   },
   {
    "h": 280,
    "kind": "solid",
    "w": 240,
    "x": 90,
    "y": 440
   },
   {
    "h": 240,
    "kind": "solid",
    "w": 48,
    "x": 42,
    "y": 480
   },
   {
    "h": 280,
    "kind": "solid",
    "w": 326,
    "x": 954,
    "y": 440
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 384,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 376,
    "y": 524
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 528,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 518,
    "y": 524
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 672,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 662,
    "y": 524
   },
   {
    "block_bottom": 578,
    "block_w": 48,
    "block_x": 816,
    "extension": 24,
    "h": 8,
    "kind": "spring",
    "launch_velocity": 1093,
    "rack": "shared",
    "rack_speed": 240,
    "rack_step": 48,
    "subtype": "hanging",
    "w": 70,
    "x": 806,
    "y": 524
   },
   {
    "h": 40,
    "kind": "key_cover",
    "role": "cover",
    "slide": "right",
    "travel_s": 0.17,
    "trigger": {
     "dir": "left",
     "kind": "crossing",
     "seen_opposite": true,
     "x": 338
    },
    "w": 48,
    "x": 42,
    "y": 440
   }
  ],
  "spawn": {
   "x": 166,
   "y": 436
  },
  "template": "keyloc",
  "variation": "D33S3V1"
 },
 "L164": {
  "door": {
   "x": 1174,
   "y": 484
  },
  "gravity_flip": {
   "enabled": true,
   "rise_speed_px_s": 900
  },
  "hazards": [],
  "id": "L164",
  "palette": 76,
  "platforms": [
   {
    "h": 46,
    "kind": "solid",
    "w": 184,
    "x": 2,
    "y": 486
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 142,
    "x": 282,
    "y": 486
   },
   {
    "h": 46,
    "kind": "falling",
    "stand_time": 0.0,
    "trigger_above_px": 20,
    "w": 144,
    "x": 570,
    "y": 486
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 144,
    "x": 858,
    "y": 486
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 182,
    "x": 1098,
    "y": 486
   },
   {
    "h": 720,
    "kind": "solid",
    "w": 42,
    "x": 0,
    "y": 0
   },
   {
    "h": 432,
    "kind": "solid",
    "w": 38,
    "x": 1242,
    "y": 0
   },
   {
    "h": 188,
    "kind": "solid",
    "w": 38,
    "x": 1242,
    "y": 532
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 144,
    "x": 186,
    "y": 0
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 240,
    "x": 378,
    "y": 0
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 240,
    "x": 666,
    "y": 0
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 326,
    "x": 954,
    "y": 0
   },
   {
    "h": 44,
    "kind": "key_cover",
    "role": "pendant",
    "slide": "left",
    "travel_s": 0.13,
    "trigger": {
     "h": 96,
     "kind": "zone",
     "w": 96,
     "x": 906,
     "y": 0
    },
    "w": 48,
    "x": 954,
    "y": 48
   },
   {
    "h": 54,
    "kind": "key_cover",
    "role": "cover",
    "slide": "down",
    "travel_s": 0.13,
    "trigger": {
     "kind": "wall_rise",
     "top_max": 260,
     "x_min": 1200
    },
    "w": 38,
    "x": 1242,
    "y": 432
   }
  ],
  "spawn": {
   "x": 71,
   "y": 486
  },
  "template": "keyloc",
  "variation": "D33S4V1",
  "keys": [
   {
    "x": 1266,
    "y": 457
   }
  ]
 },
 "L165": {
  "door": {
   "x": 308,
   "y": 144
  },
  "hazards": [
   {
    "approach_trigger": {
     "dir": "right",
     "feet_y_max": 545,
     "feet_y_min": 500,
     "x": 790
    },
    "dir": "up",
    "h": 30,
    "lethal_ramp_s": 0.167,
    "type": "spikes",
    "w": 48,
    "x": 816,
    "y": 500
   },
   {
    "dir": "up",
    "h": 34,
    "lethal_ramp_s": 0.167,
    "stand_trigger": {
     "dwell_s": 0.2,
     "feet_y": 434,
     "x_max": 260,
     "x_min": 190
    },
    "type": "spikes",
    "w": 48,
    "x": 206,
    "y": 400
   },
   {
    "cy": -32,
    "despawn_cx": 1450,
    "inert_undrawn_off_pass": true,
    "passes": 1,
    "r": 170,
    "speed": 480,
    "star_collect_r": 13,
    "start_cx": 80,
    "trigger": {
     "cross_cx": 800,
     "dir": "left",
     "feet_y": 144,
     "prev_frame_any_feet": true,
     "step_max": 16
    },
    "type": "keyrun_saw"
   }
  ],
  "id": "L165",
  "palette": 76,
  "platforms": [
   {
    "h": 48,
    "kind": "solid",
    "w": 618,
    "x": 0,
    "y": 144
   },
   {
    "arm": "after_saw_despawn",
    "dx": 0,
    "dy": 48,
    "h": 48,
    "kind": "proximity_slide",
    "latch": true,
    "reentry": "seen_opposite_side_since_arm",
    "reset": "on_respawn",
    "return_s": 0.07,
    "travel_s": 0.3,
    "trigger": {
     "feet_y": 144,
     "kind": "hero_cx_le",
     "x": 1010
    },
    "w": 48,
    "x": 618,
    "y": 144
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 288,
    "x": 666,
    "y": 144
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 182,
    "x": 1098,
    "y": 144
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 574,
    "x": 0,
    "y": 240
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 560,
    "x": 720,
    "y": 240
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 286,
    "x": 0,
    "y": 336
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 850,
    "x": 430,
    "y": 336
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 864,
    "x": 0,
    "y": 434
   },
   {
    "h": 46,
    "kind": "solid",
    "w": 272,
    "x": 1008,
    "y": 434
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 574,
    "x": 0,
    "y": 530
   },
   {
    "h": 48,
    "kind": "solid",
    "w": 560,
    "x": 720,
    "y": 530
   },
   {
    "h": 92,
    "kind": "solid",
    "w": 146,
    "x": 574,
    "y": 580
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 144,
    "x": 954,
    "y": 144
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 146,
    "x": 574,
    "y": 240
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 144,
    "x": 286,
    "y": 336
   },
   {
    "frame_ledges": true,
    "h": 46,
    "kind": "dashed",
    "w": 144,
    "x": 864,
    "y": 434
   },
   {
    "frame_ledges": true,
    "h": 48,
    "kind": "dashed",
    "w": 146,
    "x": 574,
    "y": 530
   }
  ],
  "spawn": {
   "x": 644,
   "y": 580
  },
  "template": "keyloc",
  "variation": "D33S5V1",
  "keys": [
   {
    "x": 642,
    "y": 167
   }
  ]
 }
}


static func _d32_mirror_expected(lv: Dictionary) -> Dictionary:
	var m: Dictionary = lv.duplicate(true)
	var W := 1280.0
	m["spawn"] = {"x": W - float(m["spawn"]["x"]),
		"y": float(m["spawn"]["y"])}
	m["door"] = {"x": W - float(m["door"]["x"]),
		"y": float(m["door"]["y"])}
	for p in m["platforms"]:
		p["x"] = W - float(p["x"]) - float(p["w"])
		if p.has("trigger_x"):
			p["trigger_x"] = W - float(p["trigger_x"])
		if str(p.get("kind", "")) == "collapsing" or (str(p.get("kind", "")) == "visual" and str(p.get("anim", "")) != ""):
			p["sweep_dir"] = -float(p.get("sweep_dir", 1.0))
		if str(p.get("kind", "")) == "spring":
			if p.has("block_x"):
				p["block_x"] = W - float(p["block_x"]) - float(p["block_w"])
			p["sweep_dir"] = -float(p.get("sweep_dir", 1.0))
		if str(p.get("kind", "")) == "proximity_slide":
			var trg: Dictionary = p["trigger"]
			trg["kind"] = "hero_cx_ge" if str(trg.get("kind", "")) == "hero_cx_le" else "hero_cx_le"
			trg["x"] = W - float(trg["x"])
			p["dx"] = -float(p.get("dx", 0.0))
			p["travel_s"] = float(p.get("travel_s", 0.0)) * 0.65
			p["return_s"] = float(p.get("return_s", 0.0)) * 0.65
		if str(p.get("kind", "")) == "key_cover":
			# Door 32 fix round 1 (DATA-11): slide flips
			# left<->right (down stays), travel x0.65, trigger
			# mirrors. Mirrors check_levels.py.
			var _sl := str(p.get("slide", ""))
			p["slide"] = "right" if _sl == "left" else ("left" if _sl == "right" else _sl)
			p["travel_s"] = float(p.get("travel_s", 0.0)) * 0.65
			var ktrg: Dictionary = p["trigger"]
			if str(ktrg.get("kind", "")) == "zone":
				ktrg["x"] = W - float(ktrg["x"]) - float(ktrg["w"])
			elif str(ktrg.get("kind", "")) == "crossing":
				ktrg["x"] = W - float(ktrg["x"])
				ktrg["dir"] = "right" if str(ktrg.get("dir", "")) == "left" else "left"
			elif str(ktrg.get("kind", "")) == "wall_rise":
				if ktrg.has("x_min"):
					ktrg["x_max"] = W - float(ktrg["x_min"])
					ktrg.erase("x_min")
				elif ktrg.has("x_max"):
					ktrg["x_min"] = W - float(ktrg["x_max"])
					ktrg.erase("x_max")
	for h in m["hazards"]:
		if str(h.get("type", "")) == "keyrun_saw":
			h["start_cx"] = W - float(h["start_cx"])
			h["despawn_cx"] = W - float(h["despawn_cx"])
			var trg2: Dictionary = h["trigger"]
			trg2["cross_cx"] = W - float(trg2["cross_cx"])
			trg2["dir"] = "right" if str(trg2.get("dir", "")) == "left" else "left"
			continue
		h["x"] = W - float(h["x"]) - float(h["w"])
		if h.has("approach_trigger"):
			var at: Dictionary = h["approach_trigger"]
			at["x"] = W - float(at["x"])
			at["dir"] = "left" if str(at.get("dir", "")) == "right" else "right"
		if h.has("stand_trigger"):
			var st: Dictionary = h["stand_trigger"]
			var nxmin := W - float(st["x_max"])
			st["x_max"] = W - float(st["x_min"])
			st["x_min"] = nxmin
	if str(m.get("id", "")) in ["L157", "L162"]:
		for c in m.get("coins", []):
			c["x"] = W - float(c["x"])
		var ws: Dictionary = m["win_sweep"]
		ws["trigger_x"] = W - float(ws["trigger_x"])
		ws["start_x"] = W - float(ws["start_x"])
		ws["speed"] = -float(ws["speed"])
		ws["accel"] = -float(ws["accel"])
	if m.has("gravity_flip"):
		var gf: Dictionary = m["gravity_flip"]
		gf["rise_speed_px_s"] = float(gf["rise_speed_px_s"]) / 0.65
	return m


static func _validate_d32_fields(lv: Dictionary, orientation: String = "normal") -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D32_LEVEL_IDS:
		return ""
	if orientation not in ["normal", "mirror"]:
		return lid + " orientation unknown (hard error)"
	var want: Dictionary = D32_EXPECTED[lid]
	if orientation == "mirror":
		want = _d32_mirror_expected(want)
	if not _d29_deep_eq(lv, want):
		var diff: Array = []
		for k in lv.keys():
			if not want.has(k) or not _d29_deep_eq(lv[k], want[k]):
				diff.append(str(k))
		for k in want.keys():
			if not lv.has(k):
				diff.append(str(k))
		return lid + " Door 32 " + orientation + " data mismatch in " + str(diff) + " (hard error; DESIGN-SPEC rev.4.1 sections 6/10)"
	return ""


static func _validate_d33_fields(lv: Dictionary, orientation: String = "normal") -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D33_LEVEL_IDS:
		return ""
	if orientation not in ["normal", "mirror"]:
		return lid + " orientation unknown (hard error)"
	var want: Dictionary = D33_EXPECTED[lid]
	if orientation == "mirror":
		want = _d32_mirror_expected(want)
	if not _d29_deep_eq(lv, want):
		var diff: Array = []
		for k in lv.keys():
			if not want.has(k) or not _d29_deep_eq(lv[k], want[k]):
				diff.append(str(k))
		for k in want.keys():
			if not lv.has(k):
				diff.append(str(k))
		return lid + " Door 33 " + orientation + " data mismatch in " + str(diff) + " (hard error; DESIGN-SPEC rev.2 sections 6/10)"
	return ""



static func _validate_d31_fields(lv: Dictionary, orientation: String = "normal") -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D31_LEVEL_IDS:
		return ""
	if orientation not in ["normal", "mirror"]:
		return lid + " orientation unknown (hard error)"
	var want: Dictionary = D31_EXPECTED[lid]
	if orientation == "mirror":
		want = _d31_mirror_expected(want)
	if not _d29_deep_eq(lv, want):
		var diff: Array = []
		for k in lv.keys():
			if not want.has(k) or not _d29_deep_eq(lv[k], want[k]):
				diff.append(str(k))
		for k in want.keys():
			if not lv.has(k):
				diff.append(str(k))
		return lid + " Door 31 " + orientation + " data mismatch in " + str(diff) + " (hard error; DESIGN-SPEC rev. 3.1 sections 6/10)"
	return ""


static func _validate_d30_fields(lv: Dictionary, orientation: String = "normal") -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D30_LEVEL_IDS:
		return ""
	if orientation not in ["normal", "mirror"]:
		return lid + " orientation unknown (hard error)"
	var want: Dictionary = D30_EXPECTED[lid]
	if orientation == "mirror":
		want = _d30_mirror_expected(want)
	if not _d29_deep_eq(lv, want):
		var diff: Array = []
		for k in lv.keys():
			if not want.has(k) or not _d29_deep_eq(lv[k], want[k]):
				diff.append(str(k))
		for k in want.keys():
			if not lv.has(k):
				diff.append(str(k))
		return lid + " Door 30 " + orientation + " data mismatch in " + str(diff) + " (hard error; DESIGN-SPEC rev. 2.4 sections 6/10)"
	return ""


static func _validate_d29_fields(lv: Dictionary, orientation: String = "normal") -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D29_LEVEL_IDS:
		return ""
	if orientation not in ["normal", "mirror"]:
		return lid + " orientation unknown (hard error)"
	var want: Dictionary = D29_EXPECTED[lid]
	if orientation == "mirror":
		want = _d29_mirror_expected(want)
	if not _d29_deep_eq(lv, want):
		var diff: Array = []
		for k in lv.keys():
			if not want.has(k) or not _d29_deep_eq(lv[k], want[k]):
				diff.append(str(k))
		for k in want.keys():
			if not lv.has(k):
				diff.append(str(k))
		return lid + " Door 29 " + orientation + " data mismatch in " + str(diff) + " (hard error; DESIGN-SPEC rev. 2.3 sections 6/10)"
	return ""


static func _validate_d28_fields(lv: Dictionary, orientation: String = "normal") -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D28_LEVEL_IDS:
		return ""
	if int(lv.get("palette", -1)) != 71:
		return "Door 28 levels must use palette 71"
	if str(lv.get("template", "")) != "jetpack":
		return lid + " template must be 'jetpack'"
	var want_var := {"L136": "D28S1V1", "L137": "D28S2V1",
		"L138": "D28S3V1", "L139": "D28S4V1", "L140": "D28S5V1"}
	if str(lv.get("variation", "")) != str(want_var[lid]):
		return lid + " variation must be " + str(want_var[lid])
	for f in ["flap", "invert", "gravity_flip", "controls_inverted",
			"invert_palette"]:
		if lv.has(f):
			return lid + " must not carry '" + f + "' with jetpack"
	var jp: Variant = lv.get("jetpack", null)
	if typeof(jp) != TYPE_DICTIONARY:
		return lid + " must carry a jetpack object"
	var jpd := jp as Dictionary
	if not bool(jpd.get("enabled", false)):
		return lid + " jetpack.enabled must be true"
	for spec in [["fly_speed", 100.0, 300.0, 180.0],
			["thrust_accel", 1000.0, 6000.0, 4000.0],
			["gravity", 500.0, 4000.0, 2000.0],
			["max_rise", 100.0, 600.0, 320.0],
			["max_fall", 100.0, 600.0, 270.0]]:
		var v: Variant = jpd.get(spec[0], null)
		if not _is_num(v) or float(v) < float(spec[1]) \
				or float(v) > float(spec[2]):
			return lid + " jetpack." + str(spec[0]) + " out of range"
		if float(v) != float(spec[3]):
			return lid + " jetpack." + str(spec[0]) + " must be " \
				+ str(spec[3]) + " (D28-12)"
	for k in jpd.keys():
		if str(k) not in ["enabled", "fly_speed", "thrust_accel",
				"gravity", "max_rise", "max_fall"]:
			return lid + " jetpack unknown field '" + str(k) \
				+ "' (hard error)"
	var exp_spawn := {"L136": Vector2(108, 436), "L137": Vector2(108, 244),
		"L138": Vector2(544, 532), "L139": Vector2(62, 292),
		"L140": Vector2(56, 412)}
	var exp_door := {"L136": Vector2(1166, 436), "L137": Vector2(1214, 240),
		"L138": Vector2(734, 528), "L139": Vector2(62, 288),
		"L140": Vector2(542, 142)}
	var sp: Dictionary = lv.get("spawn", {})
	var dr: Dictionary = lv.get("door", {})
	if orientation == "mirror":
		# Nightmare entry only: pin mirrored spawn/door and
		# validate phase_room under the explicit mirror pin;
		# normal composition pins do not apply to the
		# deterministic mirror (NM twin-compare covers it).
		var es: Vector2 = exp_spawn[lid]
		var ed: Vector2 = exp_door[lid]
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1280.0 - es.x, es.y):
			return lid + " nightmare spawn must mirror " + str(es)
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1280.0 - ed.x, ed.y):
			return lid + " nightmare door must mirror " + str(ed)
		if lid == "L140":
			if not (lv.get("hazards", []) as Array).is_empty():
				return "L140 top-level hazards must be empty (phase_room)"
			return _validate_phase_room(lv.get("phase_room", null), "mirror")
		# Recheck fix round 1 (S2): NM door slide law pinned
		# (start mirrored, speed x1.54 / slide_s x0.65).
		var dmm: Dictionary = lv.get("door_motion", {})
		var tgm: Dictionary = dmm.get("trigger", {})
		if lid == "L136":
			if str(dmm.get("kind", "")) != "slide_in" \
					or str(dmm.get("from", "")) != "left" \
					or float(dmm.get("start_cx", 0)) != -17.0 \
					or float(dmm.get("speed_px_s", -1)) != 237.0 \
					or dmm.has("slide_s") or dmm.has("easing") \
					or str(tgm.get("kind", "")) != "hero_cx_ge" \
					or float(tgm.get("cx", -1)) != 640.0 \
					or str(tgm.get("requires_touch", "")) != "left_block_top":
				return "L136 nightmare door_motion law mismatch"
		if lid == "L139":
			if str(dmm.get("kind", "")) != "slide_in" \
					or str(dmm.get("from", "")) != "right" \
					or float(dmm.get("start_cx", 0)) != 1297.0 \
					or float(dmm.get("slide_s", -1)) != 0.21 \
					or str(dmm.get("easing", "")) != "ease_in_out" \
					or dmm.has("speed_px_s") \
					or str(tgm.get("kind", "")) != "hero_cx_le" \
					or float(tgm.get("cx", -1)) != 260.0:
				return "L139 nightmare door_motion law mismatch"
		if lid in ["L138", "L139"]:
			return _validate_d28_mirror_new_fields(lv)
		return ""
	if orientation != "normal":
		return lid + " orientation unknown (hard error)"
	if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != exp_spawn[lid]:
		return lid + " spawn must be " + str(exp_spawn[lid])
	if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != exp_door[lid]:
		return lid + " door must be " + str(exp_door[lid])
	# Model round (rev. 6 + C1-C6): L137 spawn_block/grille,
	# pillar x616 w44; L139 tab cores 44x44 at 232/424/616/
	# 808/1000. spawn_block/grille/tab_square are scoped to
	# their levels by this exact composition pin.
	var exp_plats: Dictionary = {
		"L136": [["solid", 0, 0, 1280, 96], ["solid", 0, 436, 132, 284],
			["solid", 1144, 436, 136, 284]],
		"L137": [["spawn_block", 92, 244, 40, 44],
			["solid", 1096, 148, 184, 140],
			["grille", 1096, 192, 144, 50],
			["solid", 0, 576, 1280, 144],
			["descending_pillar", 616, 0, 44, 134]],
		"L138": [["solid", 184, 240, 908, 192],
			["solid", 568, 432, 140, 288], ["solid", 524, 532, 232, 44]],
		"L139": [["solid", 0, 292, 84, 44], ["tab_square", 232, 292, 44, 44],
			["tab_square", 424, 292, 44, 44],
			["tab_square", 616, 292, 44, 44],
			["tab_square", 808, 292, 44, 44],
			["tab_square", 1000, 292, 44, 44],
			["solid", 1196, 292, 84, 44]],
		"L140": [["solid", 0, 0, 36, 720], ["solid", 1244, 0, 36, 720],
			["solid", 0, 172, 612, 92], ["solid", 664, 172, 616, 92],
			["solid", 36, 412, 48, 44]],
	}
	var plats: Array = lv.get("platforms", [])
	var want: Array = exp_plats[lid]
	if plats.size() != want.size():
		return lid + " platform count must be %d" % want.size()
	for i in range(want.size()):
		var p: Dictionary = plats[i]
		var w: Array = want[i]
		if str(p.get("kind", "")) != str(w[0]) \
				or int(p.get("x", -1)) != int(w[1]) \
				or int(p.get("y", -1)) != int(w[2]) \
				or int(p.get("w", -1)) != int(w[3]) \
				or int(p.get("h", -1)) != int(w[4]):
			return lid + " platforms[%d] must be %s" % [i, str(w)]
	var hazards: Array = lv.get("hazards", [])
	if lid == "L136":
		if hazards.size() != 3:
			return "L136 must carry 3 stations"
		var want_st := [[[964, 96, 20, 16], 0.0, 6.0],
			[[628, 96, 20, 16], 21.2, 25.3],
			[[292, 96, 20, 16], 26.6, 28.2]]
		for i in range(3):
			var h: Dictionary = hazards[i]
			if str(h.get("type", "")) != "jetpack_teeth_station" \
					or not _d28_rect_eq(h.get("nub_rect"), want_st[i][0]) \
					or float(h.get("pop_ac", -1)) != float(want_st[i][1]) \
					or float(h.get("retract_ac", -1)) != float(want_st[i][2]):
				return "L136 station[%d] law mismatch" % i
			if i == 1:
				if not _d28_rect_eq(h.get("teeth_rect"), [620, 96, 38, 12]) \
						or float(h.get("teeth_ac", -1)) != 25.6 \
						or str(h.get("teeth_dir", "")) != "down" \
						or int(h.get("pitch_px", -1)) != 16:
					return "L136 station B teeth law mismatch"
			elif h.has("teeth_rect"):
				return "L136 station[%d] must not carry teeth" % i
	elif lid == "L137":
		if hazards.size() != 1:
			return "L137 must carry 1 hazard"
		var h0: Dictionary = hazards[0]
		if str(h0.get("type", "")) != "spikes" \
				or Rect2(float(h0.get("x", -1)), float(h0.get("y", -1)),
					float(h0.get("w", -1)), float(h0.get("h", -1))) \
					!= Rect2(0, 568, 1280, 8) \
				or str(h0.get("dir", "")) != "up" \
				or int(h0.get("pitch_px", -1)) != 16 \
				or int(h0.get("teeth_phase_px", -1)) != 6:
			return "L137 hazard must be floor teeth [0,568,1280,8] up pitch 16 phase 6"
		var pil: Dictionary = plats[4]
		for spec in [["home_bottom_y", 134.0], ["extend_start_lc", 1.0],
				["extend_s", 0.25], ["extend_to_y", 142.0],
				["delay_s", 1.25], ["speed_px_s", 24.0],
				["stop_y", 526.0], ["bump_protrude", 4.0]]:
			if float(pil.get(spec[0], -999)) != float(spec[1]):
				return "L137 pillar " + str(spec[0]) + " mismatch"
		if not _d28_rect_eq((plats[1] as Dictionary).get("pocket_rect"),
				[1096, 192, 144, 50]):
			return "L137 door block pocket must be [1096,192,144,50]"
		var sb: Dictionary = plats[0]
		if not _d28_rect_eq(sb.get("rect"), [92, 244, 40, 44]) \
				or float(sb.get("shrink_s", -1)) != 0.33:
			return "L137 spawn_block must be rect [92,244,40,44] shrink_s 0.33"
		for k in sb.keys():
			if str(k) not in ["kind", "x", "y", "w", "h", "rect", "shrink_s"]:
				return "L137 spawn_block unknown field '" + str(k) + "' (hard error)"
		var gr: Dictionary = plats[2]
		for k in gr.keys():
			if str(k) not in ["kind", "x", "y", "w", "h", "bars",
					"vanish_lc", "shrink_s"]:
				return "L137 grille unknown field '" + str(k) + "' (hard error)"
		var want_bars := [[1096, 192, 8, 50], [1120, 192, 8, 50],
			[1140, 192, 8, 50], [1160, 192, 8, 50], [1180, 192, 12, 50]]
		var bars: Array = gr.get("bars", [])
		var vanish: Array = gr.get("vanish_lc", [])
		if bars.size() != 5 or vanish.size() != 5 \
				or float(gr.get("shrink_s", -1)) != 0.15:
			return "L137 grille must carry 5 bars + vanish_lc, shrink_s 0.15"
		var want_vanish := [15.47, 11.47, 8.97, 6.17, 4.57]
		for i in range(5):
			if not _d28_rect_eq(bars[i], want_bars[i]) \
					or float(vanish[i]) != float(want_vanish[i]):
				return "L137 grille bar[%d] mismatch" % i
	elif lid == "L138":
		if hazards.size() != 2:
			return "L138 must carry 2 hazards"
		var t: Dictionary = hazards[0]
		var saw: Dictionary = hazards[1]
		if str(t.get("type", "")) != "spikes" \
				or Rect2(float(t.get("x", -1)), float(t.get("y", -1)),
					float(t.get("w", -1)), float(t.get("h", -1))) \
					!= Rect2(184, 228, 908, 12) \
				or int(t.get("pitch_px", -1)) != 16:
			return "L138 teeth must be [184,228,908,12] pitch 16"
		for k in saw.keys():
			if str(k) not in ["type", "r", "path_corners",
					"segment_speeds", "dwells", "arm_trigger",
					"arm_delay_s", "dir", "reset_on_death", "serr"]:
				return "L138 circuit_saw unknown field '" + str(k) + "' (hard error)"
		if str(saw.get("type", "")) != "circuit_saw" \
				or int(saw.get("r", -1)) != 116 \
				or float(saw.get("serr", -1)) != 0.96 \
				or float(saw.get("arm_delay_s", -1)) != 1.4 \
				or str(saw.get("arm_trigger", "")) != "door_swap" \
				or str(saw.get("dir", "")) != "counterclockwise":
			return "L138 circuit_saw law mismatch"
		var corners: Array = saw.get("path_corners", [])
		var want_c := [[1214, 528], [1214, 144], [60, 144], [60, 528]]
		if corners.size() != 4:
			return "L138 circuit_saw path must have 4 corners"
		for i in range(4):
			if not _d28_rect_eq(corners[i], want_c[i]):
				return "L138 circuit_saw corner[%d] mismatch" % i
		var speeds: Array = saw.get("segment_speeds", [])
		var dwells: Array = saw.get("dwells", [])
		if speeds.size() != 4 or dwells.size() != 4 \
				or int(speeds[0]) != 450 or int(speeds[1]) != 320 \
				or int(speeds[2]) != 450 or int(speeds[3]) != 300 \
				or float(dwells[0]) != 1.5 or float(dwells[1]) != 2.5 \
				or float(dwells[2]) != 0.0 or float(dwells[3]) != 1.5:
			return "L138 circuit_saw speeds/dwells mismatch"
	elif lid == "L139":
		if hazards.size() != 1:
			return "L139 must carry 1 hazard"
		var h1: Dictionary = hazards[0]
		for k in h1.keys():
			if str(k) not in ["type", "w", "h", "grow_ac", "grow_s",
					"detach_ac", "detach_pos", "initial_velocity",
					"speed", "turn_deg_s", "accel_px_s2", "remnant_s",
					"remnant_delay_s", "tower_rect", "reset_on_death"]:
				return "L139 homing_block unknown field '" + str(k) + "' (hard error)"
		if str(h1.get("type", "")) != "homing_block" \
				or int(h1.get("w", -1)) != 40 or int(h1.get("h", -1)) != 32 \
				or float(h1.get("grow_ac", -1)) != 3.8 \
				or float(h1.get("grow_s", -1)) != 0.3 \
				or float(h1.get("detach_ac", -1)) != 4.4 \
				or not _d28_rect_eq(h1.get("detach_pos"), [96, 265]) \
				or not _d28_rect_eq(h1.get("initial_velocity"), [80, 0]) \
				or int(h1.get("speed", -1)) != 128 \
				or int(h1.get("turn_deg_s", -1)) != 90 \
				or int(h1.get("accel_px_s2", -1)) != 150 \
				or float(h1.get("remnant_s", -1)) != 0.33 \
				or float(h1.get("remnant_delay_s", -1)) != 0.37 \
				or not _d28_rect_eq(h1.get("tower_rect"), [40, 244, 44, 48]):
			return "L139 homing_block law mismatch"
		# Model round tab law: dirs up/right/left/down/right,
		# settled [8,8,20,4,8], peak [20,16,16,16,20],
		# triggers sq2-5 cx 240/500/530/795 (sq1 none).
		var want_dir := ["up", "right", "left", "down", "right"]
		var want_settled := [8, 8, 16, 4, 8]
		var want_peak := [20, 16, 16, 16, 20]
		var want_trig := [0, 240, 500, 530, 795]
		var want_settle := [0, 446, 638, 830, 1022]
		var want_expand := [4.03, 0.0, 4.03, 0.53, 4.03]
		for i in range(5):
			var sq: Dictionary = plats[i + 1]
			for k in sq.keys():
				if str(k) not in ["kind", "x", "y", "w", "h", "tab_dir",
						"tab_settled_ext", "tab_peak_ext",
						"tab_peak_hold_s", "tab_anim_in_s",
						"tab_anim_out_s", "tab_trigger_cx",
						"core_inset_left", "core_expand_t",
						"tab_settle_cx", "tab_settle_delay_s",
						"reset_on_death"]:
					return "L139 tab_square unknown field '" + str(k) + "' (hard error)"
			if str(sq.get("tab_dir", "")) != want_dir[i] \
					or int(sq.get("tab_settled_ext", -1)) != want_settled[i] \
					or int(sq.get("tab_peak_ext", -1)) != want_peak[i] \
					or float(sq.get("tab_anim_in_s", -1)) != 0.15 \
					or float(sq.get("tab_anim_out_s", -1)) != 0.1 \
					or int(sq.get("core_inset_left", -1)) != 4 \
					or float(sq.get("core_expand_t", -1)) != float(want_expand[i]):
				return "L139 tab_square[%d] tab law mismatch" % (i + 1)
			if i == 0:
				if sq.has("tab_trigger_cx") or sq.has("tab_settle_cx") \
						or sq.has("tab_settle_delay_s") \
						or float(sq.get("tab_peak_hold_s", -1)) != 2.0:
					return "L139 tab_square[1] must be timed hold 2.0 only (MODEL)"
			elif int(sq.get("tab_trigger_cx", -1)) != want_trig[i] \
					or int(sq.get("tab_settle_cx", -1)) != want_settle[i] \
					or float(sq.get("tab_settle_delay_s", -1)) != 0.2 \
					or sq.has("tab_peak_hold_s"):
				return "L139 tab_square[%d] settle mismatch" % (i + 1)
	elif lid == "L140":
		if not hazards.is_empty():
			return "L140 top-level hazards must be empty (phase_room)"
		var e_pr := _validate_phase_room(lv.get("phase_room", null))
		if e_pr != "":
			return e_pr
	var dm: Variant = lv.get("door_motion", null)
	if lid == "L137":
		if dm != null:
			return "L137 must not carry door_motion"
		return ""
	if typeof(dm) != TYPE_DICTIONARY:
		return lid + " must carry door_motion"
	var dmd := dm as Dictionary
	if lid == "L136":
		var trg: Dictionary = dmd.get("trigger", {})
		if str(dmd.get("kind", "")) != "slide_in" \
				or str(dmd.get("from", "")) != "right" \
				or int(dmd.get("start_cx", 0)) != 1297 \
				or int(dmd.get("speed_px_s", -1)) != 154 \
				or dmd.has("slide_s") or dmd.has("easing") \
				or str(trg.get("kind", "")) != "hero_cx_le" \
				or int(trg.get("cx", -1)) != 640 \
				or str(trg.get("requires_touch", "")) != "right_block_top":
			return "L136 door_motion law mismatch"
	elif lid == "L138":
		var trg2: Dictionary = dmd.get("trigger", {})
		var to: Dictionary = dmd.get("to", {})
		if str(dmd.get("kind", "")) != "swap" \
				or int(to.get("x", -1)) != 542 \
				or int(to.get("y", -1)) != 528 \
				or float(dmd.get("slide_s", -1)) != 0.4 \
				or str(trg2.get("kind", "")) != "hero_cx_ge" \
				or int(trg2.get("cx", -1)) != 1090:
			return "L138 door_motion law mismatch"
	elif lid == "L139":
		var trg3: Dictionary = dmd.get("trigger", {})
		if str(dmd.get("kind", "")) != "slide_in" \
				or str(dmd.get("from", "")) != "left" \
				or int(dmd.get("start_cx", 0)) != -17 \
				or float(dmd.get("slide_s", -1)) != 0.33 \
				or str(dmd.get("easing", "")) != "ease_in_out" \
				or dmd.has("speed_px_s") \
				or str(trg3.get("kind", "")) != "hero_cx_ge" \
				or int(trg3.get("cx", -1)) != 1020:
			return "L139 door_motion law mismatch"
	elif lid == "L140":
		if str(dmd.get("kind", "")) != "reveal_descend" \
				or int(dmd.get("speed_px_s", -1)) != 75 \
				or str(dmd.get("trigger_state", "")) != "T8":
			return "L140 door_motion law mismatch"
	return ""


static func _d28_rect_eq(v: Variant, want: Array) -> bool:
	if typeof(v) != TYPE_ARRAY or (v as Array).size() != want.size():
		return false
	for i in range(want.size()):
		if not _is_num(v[i]) or float(v[i]) != float(want[i]):
			return false
	return true


# Door 28 phase_room (L140 only, model round rev. 6 + C1-C6).
# Mirrors tools/check_levels.py _check_phase_room -- never drift.
static func _validate_phase_room(pr: Variant, orientation: String = "normal") -> String:
	if typeof(pr) != TYPE_DICTIONARY:
		return "phase_room must be {pan, states} (hard error)"
	var prd := pr as Dictionary
	for k in prd.keys():
		if str(k) not in ["pan", "states"]:
			return "phase_room unknown field '" + str(k) + "' (hard error)"
	var pan: Variant = prd.get("pan", null)
	if typeof(pan) != TYPE_DICTIONARY:
		return "phase_room.pan must be an object (hard error)"
	var pand := pan as Dictionary
	for k in pand.keys():
		if str(k) not in ["centre_cy", "k_per_s", "vmax_px_s",
				"clamp_min", "clamp_max", "freeze_until"]:
			return "phase_room.pan unknown field '" + str(k) + "' (hard error)"
	var nm := orientation == "mirror"
	if float(pand.get("centre_cy", -1)) != 364.0 \
			or float(pand.get("clamp_min", 1)) != -300.0 \
			or float(pand.get("clamp_max", -1)) != 180.0 \
			or float(pand.get("k_per_s", -1)) != (5.39 if nm else 3.5) \
			or float(pand.get("vmax_px_s", -1)) != (339.0 if nm else 220.0) \
			or str(pand.get("freeze_until", "")) != "T1":
		return "phase_room.pan must be centre 364, k 3.5 (NM 5.39), vmax 220 (NM 339), clamp [-300,180] (hard error)"
	var states: Variant = prd.get("states", null)
	if typeof(states) != TYPE_ARRAY or (states as Array).size() != 8:
		return "phase_room must carry exactly 8 states"
	# Orientation pinned EXTERNALLY: normal column x88 / T3
	# left zone / T5 cx_ge1180 => T6 cx_le128; mirror column
	# x1148 / T3 right / T5 cx_le100 => T6 cx_ge1152.
	var _votes: Array = []
	for _s in states:
		if typeof(_s) == TYPE_DICTIONARY:
			for _sp in ((_s as Dictionary).get("spawners", []) as Array):
				if typeof(_sp) == TYPE_DICTIONARY \
						and str((_sp as Dictionary).get("kind", "")) \
							== "column_spawner" \
						and _is_num((_sp as Dictionary).get("x", null)):
					_votes.append(
						float((_sp as Dictionary)["x"]) == 88.0)
	var _t3v: Variant = (states[2] as Dictionary).get("trigger", {}) \
		if typeof(states[2]) == TYPE_DICTIONARY else {}
	if typeof(_t3v) == TYPE_DICTIONARY:
		var _t3 := _t3v as Dictionary
		if _is_num(_t3.get("cx_max", null)) \
				and _is_num(_t3.get("cx_min", null)):
			_votes.append(float(_t3["cx_max"]) <= 640.0)
	var _t5v: Variant = (states[4] as Dictionary).get("trigger", {}) \
		if typeof(states[4]) == TYPE_DICTIONARY else {}
	if typeof(_t5v) == TYPE_DICTIONARY:
		var _t5 := _t5v as Dictionary
		if _is_num(_t5.get("cx_ge", null)):
			_votes.append(float(_t5["cx_ge"]) == 1180.0)
		elif _is_num(_t5.get("cx_le", null)):
			_votes.append(not (float(_t5["cx_le"]) == 100.0))
	var _normal_ctx := not _votes.is_empty()
	var _mirror_ctx := not _votes.is_empty()
	for _v in _votes:
		if not bool(_v):
			_normal_ctx = false
		if bool(_v):
			_mirror_ctx = false
	if orientation != "normal" and orientation != "mirror":
		return "phase_room orientation unknown (hard error)"
	if orientation == "normal" and not _normal_ctx:
		return "phase_room orientation must be normal (external pin: column x88/T3 left/T5 cx_ge1180 => T6 cx_le=128; mirror only via explicit mirror entry) (hard error)"
	if orientation == "mirror" and not _mirror_ctx:
		return "phase_room orientation must be mirror (external pin: column x1148/T3 right/T5 cx_le100 => T6 cx_ge=1152) (hard error)"
	var spawner_fields := {
		"saw_row": ["kind", "centres", "converge_centres",
			"converge_trigger", "converge_s", "converge_easing", "r",
			"visual_r", "serr", "hole_r",
			"spawn_state", "spawn_delay_s", "spawn_cy", "dwell_cy",
			"descent_tau_s", "drop_state", "drop_timeout_s",
			"drop_accel", "drop_cap", "rest_cy", "rest_sink_from_cy",
			"rest_sink_tau_s", "remove_state", "remove_sink_speed"],
		"shaft_saw": ["kind", "r", "visual_r", "serr", "hole_r", "cx",
			"start_cy", "rise_speed", "stop_cy", "start_state",
			"start_delay_s"],
		"door_block_spawner": ["kind", "rect", "centres", "drop_in_s",
			"until_state", "solid", "lethal", "ride_to_rect"],
		"column_spawner": ["kind", "x", "block_w", "block_h",
			"period", "waist_h", "core_w", "phase_top",
			"below_trigger", "between_trigger", "slide_s",
			"slide_start_left", "dwell_s", "start_state",
			"until_state", "solid", "teeth_lethal"],
		"spike_bar_pair": ["kind", "bar1_rect", "bar2_rect",
			"teeth_depth", "pitch_px", "shade_depth", "slide_in_s",
			"exit_speed"],
		"trio_spawner": ["kind", "speed", "between_speed",
			"spawn_cx", "trigger_cx",
			"block_w", "block_h", "spacing", "below_cys",
			"between_cys", "despawn_cx"],
	}
	for idx in range(8):
		var sid := "T%d" % (idx + 1)
		var sw := "phase_room." + sid
		var st: Variant = states[idx]
		if typeof(st) != TYPE_DICTIONARY:
			return sw + " is not an object"
		var std := st as Dictionary
		for k in std.keys():
			if str(k) not in ["id", "trigger", "slide", "platforms",
					"hazards", "spawners"]:
				return sw + " unknown field '" + str(k) + "' (hard error)"
		if str(std.get("id", "")) != sid:
			return sw + " id must be " + sid + " (strict T1-T8 order)"
		var trg: Variant = std.get("trigger", null)
		if typeof(trg) != TYPE_DICTIONARY:
			return sw + " trigger must be an object"
		var trgd := trg as Dictionary
		for k in trgd.keys():
			if str(k) not in ["kind", "cx_min", "cx_max", "cy_max",
					"cx_le", "cx_ge", "dwell_s", "requires_state",
					"hysteresis", "timeout_s", "combine", "floor_s",
					"alt_trigger", "sub_triggers",
					"requires_slide_complete"]:
				return sw + " trigger unknown field '" + str(k) \
					+ "' (hard error)"
		if trgd.has("requires_subtrigger"):
			return sw + " requires_subtrigger deleted in model round (hard error)"
		if str(trgd.get("kind", "")) not in ["hero_zone", "cross",
				"timer_floor"]:
			return sw + " trigger kind unknown (hard error)"
		var want_req := "S0" if idx == 0 else "T%d" % idx
		if str(trgd.get("requires_state", "")) != want_req:
			return sw + " requires_state must be " + want_req
		if str(trgd.get("kind", "")) == "hero_zone":
			for f in ["cx_min", "cx_max", "cy_max"]:
				if not _is_num(trgd.get(f, null)):
					return sw + " trigger " + f + " must be a number"
			if float(trgd["cx_min"]) < 0.0 \
					or float(trgd["cx_min"]) > float(trgd["cx_max"]) \
					or float(trgd["cx_max"]) > 1280.0:
				return sw + " trigger zone outside playfield"
			if float(trgd["cy_max"]) < 0.0 or float(trgd["cy_max"]) > 720.0:
				return sw + " trigger cy_max outside playfield"
		if str(trgd.get("kind", "")) == "cross":
			if trgd.has("cx_le") == trgd.has("cx_ge"):
				return sw + " cross trigger needs exactly one of cx_le/cx_ge"
			for f in ["cx_le", "cx_ge"]:
				if trgd.has(f) and (not _is_num(trgd[f]) \
						or float(trgd[f]) < 0.0 or float(trgd[f]) > 1280.0):
					return sw + " trigger " + f + " outside 0..1280"
			if trgd.has("cy_max") and (not _is_num(trgd["cy_max"]) \
					or float(trgd["cy_max"]) < 0.0 \
					or float(trgd["cy_max"]) > 720.0):
				return sw + " trigger cy_max outside 0..720"
			if sid == "T6" and float(trgd.get("cy_max", -1.0)) != 470.0:
				return sw + " T6 cy_max must be 470 (hard error)"
			if sid == "T6":
				var le128 := trgd.has("cx_le") and not trgd.has("cx_ge") \
					and _is_num(trgd.get("cx_le", null)) \
					and float(trgd["cx_le"]) == 128.0
				var ge1152 := trgd.has("cx_ge") and not trgd.has("cx_le") \
					and _is_num(trgd.get("cx_ge", null)) \
					and float(trgd["cx_ge"]) == 1152.0
				var t6_ok := (orientation == "normal" \
						and _normal_ctx and le128) \
					or (orientation == "mirror" \
						and _mirror_ctx and ge1152)
				if not t6_ok:
					return sw + " T6 cx must match orientation context (normal column x88/T3 left/T5 cx_ge1180 => cx_le=128; mirror column x1148/T3 right/T5 cx_le100 => cx_ge=1152) (hard error)"
		if trgd.has("hysteresis"):
			var hys: Variant = trgd["hysteresis"]
			if typeof(hys) != TYPE_DICTIONARY \
					or str((hys as Dictionary).get("kind", "")) \
						not in ["hero_cx_ge", "hero_cx_le"] \
					or not _is_num((hys as Dictionary).get("cx", null)) \
					or float((hys as Dictionary)["cx"]) < 0.0 \
					or float((hys as Dictionary)["cx"]) > 1280.0:
				return sw + " hysteresis invalid (hard error)"
		if trgd.has("combine"):
			if sid != "T4" or str(trgd.get("combine", "")) != "max" \
					or not _is_num(trgd.get("floor_s", null)) \
					or typeof(trgd.get("alt_trigger", null)) != TYPE_DICTIONARY:
				return sw + " combine max is T4-only (hard error)"
		for sub in trgd.get("sub_triggers", []):
			if typeof(sub) != TYPE_DICTIONARY \
					or str((sub as Dictionary).get("id", "")) \
						not in ["converge"] \
					or str((sub as Dictionary).get("kind", "")) \
						not in ["hero_cx_ge", "hero_cx_le"] \
					or not _is_num((sub as Dictionary).get("cx", null)):
				return sw + " sub_trigger invalid (hard error)"
		if std.has("slide"):
			var slide: Variant = std["slide"]
			if typeof(slide) != TYPE_DICTIONARY:
				return sw + " slide must be an object"
			var sld := slide as Dictionary
			for k in sld.keys():
				if str(k) not in ["duration_s", "easing", "speed_px_s",
						"from_rects", "to_rects", "delay_s",
						"floor_duration_s"]:
					return sw + " slide unknown field '" + str(k) \
						+ "' (hard error)"
			if str(sld.get("easing", "")) not in ["ease_out", "linear"]:
				return sw + " slide easing unknown (hard error)"
			if not _is_num(sld.get("duration_s", null)) \
					or float(sld["duration_s"]) <= 0.0:
				return sw + " slide duration_s must be > 0"
			if sld.has("delay_s") and (sid != "T6" \
					or float(sld["delay_s"]) != (0.455 if nm else 0.7)):
				return sw + " slide delay_s is T6-only 0.7 (NM 0.455) (hard error)"
			if sid == "T6" and float(sld.get("duration_s", -1)) != (0.312 if nm else 0.48):
				return sw + " slide duration_s is T6 0.48 (NM 0.312) (hard error)"
			if sld.has("floor_duration_s") and (sid != "T6" \
					or float(sld["floor_duration_s"]) != (0.2275 if nm else 0.35)):
				return sw + " slide floor_duration_s is T6-only 0.35 (NM 0.2275) (hard error)"
			for key in ["from_rects", "to_rects"]:
				var rects: Variant = sld.get(key, null)
				if typeof(rects) != TYPE_ARRAY or (rects as Array).is_empty():
					return sw + " slide " + key + " must be a non-empty list"
				for r in rects:
					if typeof(r) != TYPE_ARRAY or (r as Array).size() != 4:
						return sw + " slide rect invalid"
					for v in r:
						if not _is_num(v):
							return sw + " slide rect invalid"
					var fr := Rect2(float(r[0]), float(r[1]),
						float(r[2]), float(r[3]))
					var inb := fr.position.x >= 0.0 and fr.position.y >= 0.0 \
						and fr.end.x <= 1280.0 and fr.end.y <= 720.0 \
						and fr.size.x > 0.0 and fr.size.y > 0.0
					if not inb and not D28_SLIDE_OOB_RECTS.has(fr):
						return sw + " slide rect " + str(fr) \
							+ " outside bounds and not D28-1 enumerated (hard error)"
		for key in ["platforms", "hazards", "spawners"]:
			if typeof(std.get(key, null)) != TYPE_ARRAY:
				return sw + " " + key + " must be a list"
		for p in std["platforms"]:
			if typeof(p) != TYPE_DICTIONARY \
					or not PLATFORM_KINDS.has(str((p as Dictionary).get("kind", ""))):
				return sw + " platform invalid"
			var pd := p as Dictionary
			for f in ["x", "y", "w", "h"]:
				if not _is_num(pd.get(f, null)):
					return sw + " platform invalid"
			var fr2 := Rect2(float(pd["x"]), float(pd["y"]),
				float(pd["w"]), float(pd["h"]))
			if fr2.position.x < 0.0 or fr2.position.y < 0.0 \
					or fr2.end.x > 1280.0 or fr2.end.y > 720.0:
				return sw + " platform rect at rest outside bounds (hard error)"
		for h in std["hazards"]:
			if typeof(h) != TYPE_DICTIONARY \
					or not HAZARD_TYPES.has(str((h as Dictionary).get("type", ""))):
				return sw + " hazard invalid"
			var hd := h as Dictionary
			for f in ["x", "y", "w", "h"]:
				if not _is_num(hd.get(f, null)):
					return sw + " hazard invalid"
			if hd.has("pitch_px") and str(hd.get("type", "")) != "spikes":
				return sw + " pitch_px on non-spikes (hard error)"
		if sid == "T6":
			# Rev. 9 correction 1: order [left, right, fill,
			# floor] slide, platforms + doorblock; exact rects.
			var want_from: Array = [[716, -144, 564, 144],
				[0, -144, 570, 144], [570, -44, 146, 44],
				[0, 720, 1144, 48]] if nm else \
				[[0, -144, 564, 144], [710, -144, 570, 144],
				[564, -44, 146, 44], [136, 720, 1144, 48]]
			var want_to: Array = [[716, 0, 564, 144],
				[0, 0, 570, 144], [570, 100, 146, 44],
				[0, 576, 1144, 48]] if nm else \
				[[0, 0, 564, 144], [710, 0, 570, 144],
				[564, 100, 146, 44], [136, 576, 1144, 48]]
			var want_plat: Array = [[716, 0, 564, 144],
				[0, 0, 570, 144], [570, 100, 146, 44],
				[0, 576, 1144, 48], [620, 420, 44, 60]] if nm else \
				[[0, 0, 564, 144], [710, 0, 570, 144],
				[564, 100, 146, 44], [136, 576, 1144, 48],
				[616, 420, 44, 60]]
			var sld6: Dictionary = std.get("slide", {})
			var from6: Array = sld6.get("from_rects", [])
			var to6: Array = sld6.get("to_rects", [])
			var plat6: Array = std.get("platforms", [])
			var t6_ok := from6.size() == 4 and to6.size() == 4 \
				and plat6.size() == 5
			if t6_ok:
				for i6 in range(4):
					t6_ok = t6_ok and _d28_rect_eq(from6[i6], want_from[i6]) \
						and _d28_rect_eq(to6[i6], want_to[i6])
				for i6 in range(5):
					var pd6: Dictionary = plat6[i6]
					t6_ok = t6_ok and str(pd6.get("kind", "")) == "solid" \
						and _d28_rect_eq([pd6.get("x"), pd6.get("y"),
							pd6.get("w"), pd6.get("h")], want_plat[i6])
			if not t6_ok:
				return sw + " T6 slide/platform rects must be rev9 [left,right,fill,floor]+doorblock exact (hard error)"
		for spn in std["spawners"]:
			if typeof(spn) != TYPE_DICTIONARY:
				return sw + " spawner invalid (hard error)"
			var spd := spn as Dictionary
			var skind := str(spd.get("kind", ""))
			if not spawner_fields.has(skind):
				return sw + " spawner kind unknown (hard error)"
			var fields: Array = spawner_fields[skind]
			for k in spd.keys():
				if str(k) not in fields:
					return sw + " spawner unknown field '" + str(k) \
						+ "' (hard error)"
			for f in fields:
				if f in ["converge_centres", "converge_trigger",
						"converge_s", "converge_easing"]:
					continue
				if not spd.has(f):
					return sw + " spawner missing field '" + str(f) \
						+ "' (hard error)"
			if skind == "saw_row":
				if float(spd.get("r", -1)) != 45.0 \
						or float(spd.get("visual_r", -1)) != 45.0 \
						or float(spd.get("serr", -1)) != 0.98 \
						or float(spd.get("hole_r", -1)) != 9.0 \
						or float(spd.get("dwell_cy", -1)) != 210.0:
					return sw + " saw_row must be r45 visual45 hole9 dwell210 (hard error)"
				var want_rest := 548.0 if sid == "T1" else 956.0
				if float(spd.get("rest_cy", -1)) != want_rest:
					return sw + " saw_row rest_cy must be " + str(want_rest) + " (hard error)"
				# Rev. 9 disc law: exact centres (+2) normal+mirror
				# (centre sets are mirror-symmetric; converge not).
				var want_centres: Array = [256, 352, 448, 544, 640,
					736, 832, 928, 1024] if sid == "T1" else \
					[88, 184, 280, 376, 904, 1000, 1096, 1192]
				if not _d28_rect_eq(spd.get("centres"), want_centres):
					return sw + " saw_row centres must be rev9 exact (hard error)"
				if sid == "T2":
					var want_conv: Array = [305, 401, 497, 593, 689,
						785, 881, 977] if nm else \
						[303, 399, 495, 591, 687, 783, 879, 975]
					if not _d28_rect_eq(spd.get("converge_centres"),
							want_conv):
						return sw + " saw_row converge_centres must be rev9 exact (hard error)"
			if skind == "shaft_saw":
				if float(spd.get("r", -1)) != 90.0 \
						or float(spd.get("visual_r", -1)) != 65.0 \
						or float(spd.get("serr", -1)) != 0.96 \
						or float(spd.get("hole_r", -1)) != 17.0 \
						or float(spd.get("cx", -1)) != (642.0 if nm else 638.0) \
						or float(spd.get("start_cy", -1)) != 652.0 \
						or float(spd.get("stop_cy", -1)) != 492.0 \
						or float(spd.get("rise_speed", -1)) != (231.0 if nm else 150.0):
					return sw + " shaft_saw law mismatch (hard error)"
			if skind == "column_spawner":
				var bt: Variant = spd.get("below_trigger", null)
				var mt: Variant = spd.get("between_trigger", null)
				var trig_ok := false
				if typeof(bt) == TYPE_DICTIONARY and typeof(mt) == TYPE_DICTIONARY:
					var btd := bt as Dictionary
					var mtd := mt as Dictionary
					if nm:
						trig_ok = str(btd.get("kind", "")) == "hero_cx_le" \
							and float(btd.get("cx", -1)) == 440.0 \
							and str(btd.get("lane", "")) == "below" \
							and str(mtd.get("kind", "")) == "hero_cx_ge" \
							and float(mtd.get("cx", -1)) == 200.0 \
							and str(mtd.get("lane", "")) == "between"
					else:
						trig_ok = str(btd.get("kind", "")) == "hero_cx_ge" \
							and float(btd.get("cx", -1)) == 840.0 \
							and str(btd.get("lane", "")) == "below" \
							and str(mtd.get("kind", "")) == "hero_cx_le" \
							and float(mtd.get("cx", -1)) == 1080.0 \
							and str(mtd.get("lane", "")) == "between"
				var col_ok := trig_ok \
					and float(spd.get("x", -1)) == (1148.0 if nm else 88.0) \
					and float(spd.get("block_w", -1)) == 44.0 \
					and float(spd.get("block_h", -1)) == 32.0 \
					and float(spd.get("period", -1)) == 48.0 \
					and float(spd.get("waist_h", -1)) == 16.0 \
					and float(spd.get("core_w", -1)) == 10.0 \
					and float(spd.get("phase_top", -1)) == 352.0 \
					and float(spd.get("slide_s", -1)) == (0.23 if nm else 0.35) \
					and float(spd.get("slide_start_left", 0)) == (1280.0 if nm else -44.0) \
					and float(spd.get("dwell_s", -1)) == (1.64 if nm else 2.53) \
					and str(spd.get("start_state", "")) == "T3" \
					and str(spd.get("until_state", "")) == "T6" \
					and bool(spd.get("solid", false)) \
					and bool(spd.get("teeth_lethal", false))
				if not col_ok:
					return sw + " column_spawner must be the model-round zigzag column (hard error)"
			if skind == "spike_bar_pair":
				var b1: Variant = spd.get("bar1_rect", null)
				var b2: Variant = spd.get("bar2_rect", null)
				var bars_ok := _d28_rect_eq(b1, [0, 304, 1144, 44] if nm else [136, 304, 1144, 44]) \
					and _d28_rect_eq(b2, [140, 496, 1140, 44] if nm else [0, 496, 1140, 44]) \
					and float(spd.get("teeth_depth", -1)) == 12.0 \
					and float(spd.get("pitch_px", -1)) == 16.0 \
					and float(spd.get("shade_depth", -1)) == 4.0 \
					and float(spd.get("slide_in_s", -1)) == (0.33 if nm else 0.5) \
					and float(spd.get("exit_speed", -1)) == (357.0 if nm else 232.0)
				if not bars_ok:
					return sw + " spike_bar_pair must be C1 profile teeth12+core44+shade4 (hard error)"
			if skind == "door_block_spawner":
				var rr_ok := _d28_rect_eq(spd.get("rect"), [620, 142, 44, 60] if nm else [616, 142, 44, 60]) \
					and _d28_rect_eq(spd.get("centres"), [172, 704]) \
					and float(spd.get("drop_in_s", -1)) == (1.3 if nm else 2.0) \
					and str(spd.get("until_state", "")) == "T6" \
					and bool(spd.get("solid", false)) \
					and not bool(spd.get("lethal", true)) \
					and _d28_rect_eq(spd.get("ride_to_rect"), [620, 420, 44, 60] if nm else [616, 420, 44, 60])
				if not rr_ok:
					return sw + " door_block_spawner must be static centres 172/704 (hard error)"
			if skind == "trio_spawner":
				var trio_ok := float(spd.get("speed", -1)) == (554.0 if nm else 360.0) \
					and float(spd.get("between_speed", -1)) == (693.0 if nm else 450.0) \
					and float(spd.get("spawn_cx", -1)) == (1120.0 if nm else 160.0) \
					and float(spd.get("trigger_cx", -1)) == (240.0 if nm else 1040.0) \
					and float(spd.get("block_w", -1)) == 40.0 \
					and float(spd.get("block_h", -1)) == 28.0 \
					and float(spd.get("spacing", -1)) == 48.0 \
					and _d28_rect_eq(spd.get("below_cys"), [564, 612, 660]) \
					and _d28_rect_eq(spd.get("between_cys"), [374, 422]) \
					and float(spd.get("despawn_cx", -1)) == (16.0 if nm else 1264.0)
				if not trio_ok:
					return sw + " trio_spawner law mismatch (hard error)"
	return ""


static func _validate_d25_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D25_LEVEL_IDS:
		return ""
	if int(lv.get("palette", -1)) != 68:
		return "Door 25 levels must use palette 68"
	# Door 25 fix round (11 Dec 2026, D25-DATA-17): L123/L125 carry
	# `launch_rise` 104 -- the frozen 57 px tap cannot climb the
	# L123 right ledge (96 px, band 482 -> ledge 386) or the L125
	# door block (96 px, row 192 -> block top 96); the 104 px
	# launch is the exact rise the driver charges for (H=11).
	# L121/L122/L124 must NOT carry it (frozen climbs).
	if lid in ["L123", "L125"]:
		if not lv.has("launch_rise") or float(lv.get("launch_rise", -1.0)) != 104.0:
			return lid + " must carry launch_rise 104"
		if lv.has("variable_jump") or lv.has("jump_velocity"):
			return lid + " launch_rise must not co-occur with variable_jump / jump_velocity"
	elif lv.has("launch_rise"):
		return lid + " must not carry launch_rise (L123/L125 only)"
	var solids: Array = []
	var visuals: Array = []
	var rows: Array = []
	var movings: Array = []
	var hazards: Array = []
	var others: Dictionary = {}
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "solid":
			solids.append(p)
		elif k == "visual":
			visuals.append(p)
		elif k == "dash_row":
			rows.append(p)
		elif k == "moving":
			movings.append(p)
		else:
			others[k] = p
	for h in (lv.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		hazards.append(h)
	var dr: Dictionary = lv.get("door", {})
	var sp: Dictionary = lv.get("spawn", {})
	var door_v := Vector2(float(dr.get("x", -1)), float(dr.get("y", -1)))
	var spawn_v := Vector2(float(sp.get("x", -1)), float(sp.get("y", -1)))
	# Dash rows (all five levels): one entry per segment, the
	# segment IS the entry bbox, #3C6892, one_way, 8/8/8 dashes.
	# Normal form only (the mirror is covered by the nightmare
	# twin compare + the G11 probe).
	if lid in D25_LEVEL_IDS:
		for q in rows:
			var qd: Dictionary = q
			var segs: Array = qd.get("segments", [])
			if segs.size() != 1:
				return lid + " dash rows must carry exactly one segment each"
			var sg: Dictionary = segs[0]
			if int(sg.get("x0", -1)) != int(qd.get("x", -1)) or int(sg.get("x1", -1)) != int(qd.get("x", -1)) + int(qd.get("w", -1)):
				return lid + " dash row segments must equal the row bbox"
			if str(qd.get("dash_colour", "")) != "#3C6892" or not bool(qd.get("one_way", false)):
				return lid + " dash rows must be #3C6892 one_way"
			if int(qd.get("dash_h", -1)) != 8 or int(qd.get("dash_w", -1)) != 8 or int(qd.get("dash_gap", -1)) != 8:
				return lid + " dash rows must be dash_h/dash_w/dash_gap 8"
	if lid == "L121":
		if _d23_sorted_rects(solids) != [Rect2(0, 96, 180, 286), Rect2(0, 482, 258, 92), Rect2(328, 96, 284, 46), Rect2(664, 96, 284, 46), Rect2(1000, 482, 278, 94), Rect2(1096, 96, 182, 286)] and _d23_sorted_rects(solids) != [Rect2(2, 96, 182, 286), Rect2(2, 482, 278, 94), Rect2(332, 96, 284, 46), Rect2(668, 96, 284, 46), Rect2(1022, 482, 258, 92), Rect2(1100, 96, 180, 286)]:
			return "L121 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(rows) != [Rect2(188, 144, 86, 8), Rect2(188, 240, 86, 8), Rect2(188, 336, 86, 8), Rect2(284, 192, 86, 8), Rect2(284, 288, 86, 8), Rect2(284, 384, 86, 8), Rect2(908, 192, 86, 8), Rect2(908, 288, 86, 8), Rect2(908, 384, 86, 8), Rect2(1004, 144, 86, 8), Rect2(1004, 240, 86, 8), Rect2(1004, 336, 86, 8), Rect2(1004, 432, 86, 8)] and _d23_sorted_rects(rows) != [Rect2(190, 144, 86, 8), Rect2(190, 240, 86, 8), Rect2(190, 336, 86, 8), Rect2(190, 432, 86, 8), Rect2(286, 192, 86, 8), Rect2(286, 288, 86, 8), Rect2(286, 384, 86, 8), Rect2(910, 192, 86, 8), Rect2(910, 288, 86, 8), Rect2(910, 384, 86, 8), Rect2(1006, 144, 86, 8), Rect2(1006, 240, 86, 8), Rect2(1006, 336, 86, 8)]:
			return "L121 dash rows must be the exact shipped rects (mirrors)"
		if movings.size() != 1:
			return "L121 needs exactly 1 moving segment"
		var mv: Dictionary = movings[0]
		var mv_r := Rect2(float(mv.get("x", -1)), float(mv.get("y", -1)), float(mv.get("w", -1)), float(mv.get("h", -1)))
		if mv_r != Rect2(614, 96, 48, 46) and mv_r != Rect2(618, 96, 48, 46):
			return "L121 moving segment must be [614, 96, 48, 46] (618 mirrored)"
		var _m := 1.0 if mv_r == Rect2(614, 96, 48, 46) else -1.0
		if float(mv.get("trigger_x", -1)) != (700.0 if _m > 0.0 else 580.0):
			return "L121 segment trigger_x must be 700 (580 mirrored)"
		if float(mv.get("sweep_dir", 0)) != -1.0 * _m:
			return "L121 segment sweep_dir must be -1 (+1 mirrored)"
		# The generic nightmare `moving` branch scales the period
		# x0.65 (0.4 -> 0.26) -- the mirrored form pins 0.26.
		var _per := 0.4 if _m > 0.0 else 0.26
		if float(mv.get("dx", 0)) != -48.0 * _m or float(mv.get("dy", 0)) != 0.0 or float(mv.get("period", -1)) != _per:
			return "L121 segment must be dx -48 (+48 mirrored), dy 0, period 0.4 (0.26 mirrored)"
		if hazards.size() != 1:
			return "L121 needs exactly 1 hazard"
		var hz: Dictionary = hazards[0]
		var hz_r := Rect2(float(hz.get("x", -1)), float(hz.get("y", -1)), float(hz.get("w", -1)), float(hz.get("h", -1)))
		if str(hz.get("type", "")) != "spikes" or str(hz.get("dir", "")) != "right":
			return "L121 hazard must be spikes dir right"
		if hz_r != Rect2(180, 96, 14, 286) and hz_r != Rect2(1086, 96, 14, 286):
			return "L121 teeth must be [180, 96, 14, 286] (1086 mirrored)"
		if float(hz.get("trigger_x", -1)) != (350.0 if hz_r.position.x == 180.0 else 930.0) or int(hz.get("teeth_n", -1)) != 10:
			return "L121 teeth must be trigger_x 350 (930 mirrored), teeth_n 10"
		if door_v != Vector2(110, 480) and door_v != Vector2(1170, 480):
			return "L121 door must be (110, 480) (1170, 480 mirrored)"
		if spawn_v != Vector2(1165, 484) and spawn_v != Vector2(115, 484):
			return "L121 spawn must be (1165, 484) (115, 484 mirrored)"
	if lid == "L122":
		if not bool(lv.get("invert_palette", false)):
			return "L122 must carry invert_palette true"
		if _d23_sorted_rects(solids) != [Rect2(0, 580, 1280, 16), Rect2(86, 192, 48, 16), Rect2(86, 240, 48, 16), Rect2(86, 288, 48, 16), Rect2(86, 336, 48, 16), Rect2(86, 384, 48, 16), Rect2(86, 432, 48, 16), Rect2(86, 480, 48, 16), Rect2(86, 528, 48, 16), Rect2(88, 144, 158, 16), Rect2(276, 144, 256, 16), Rect2(374, 192, 48, 16), Rect2(374, 240, 48, 16), Rect2(374, 288, 48, 16), Rect2(374, 336, 48, 16), Rect2(374, 384, 48, 16), Rect2(374, 432, 48, 16), Rect2(374, 480, 48, 16), Rect2(374, 528, 48, 16), Rect2(608, 144, 210, 16), Rect2(662, 192, 48, 16), Rect2(662, 240, 48, 16), Rect2(662, 288, 48, 16), Rect2(662, 336, 48, 16), Rect2(662, 384, 48, 16), Rect2(662, 432, 48, 16), Rect2(662, 480, 48, 16), Rect2(662, 528, 48, 16), Rect2(852, 144, 256, 16), Rect2(950, 192, 48, 16), Rect2(950, 240, 48, 16), Rect2(950, 288, 48, 16), Rect2(950, 336, 48, 16), Rect2(950, 384, 48, 16), Rect2(950, 432, 48, 16), Rect2(950, 480, 48, 16), Rect2(950, 528, 48, 16), Rect2(1184, 484, 50, 90)] and _d23_sorted_rects(solids) != [Rect2(0, 580, 1280, 16), Rect2(46, 484, 50, 90), Rect2(172, 144, 256, 16), Rect2(282, 192, 48, 16), Rect2(282, 240, 48, 16), Rect2(282, 288, 48, 16), Rect2(282, 336, 48, 16), Rect2(282, 384, 48, 16), Rect2(282, 432, 48, 16), Rect2(282, 480, 48, 16), Rect2(282, 528, 48, 16), Rect2(462, 144, 210, 16), Rect2(570, 192, 48, 16), Rect2(570, 240, 48, 16), Rect2(570, 288, 48, 16), Rect2(570, 336, 48, 16), Rect2(570, 384, 48, 16), Rect2(570, 432, 48, 16), Rect2(570, 480, 48, 16), Rect2(570, 528, 48, 16), Rect2(748, 144, 256, 16), Rect2(858, 192, 48, 16), Rect2(858, 240, 48, 16), Rect2(858, 288, 48, 16), Rect2(858, 336, 48, 16), Rect2(858, 384, 48, 16), Rect2(858, 432, 48, 16), Rect2(858, 480, 48, 16), Rect2(858, 528, 48, 16), Rect2(1034, 144, 158, 16), Rect2(1146, 192, 48, 16), Rect2(1146, 240, 48, 16), Rect2(1146, 288, 48, 16), Rect2(1146, 336, 48, 16), Rect2(1146, 384, 48, 16), Rect2(1146, 432, 48, 16), Rect2(1146, 480, 48, 16), Rect2(1146, 528, 48, 16)]:
			return "L122 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(visuals) != [Rect2(40, 532, 1098, 42), Rect2(88, 0, 1052, 142), Rect2(88, 152, 44, 40), Rect2(88, 200, 44, 40), Rect2(88, 248, 44, 40), Rect2(88, 296, 44, 40), Rect2(88, 344, 44, 40), Rect2(88, 392, 44, 40), Rect2(88, 440, 44, 40), Rect2(88, 488, 44, 40), Rect2(232, 0, 44, 574), Rect2(376, 152, 44, 40), Rect2(376, 200, 44, 40), Rect2(376, 248, 44, 40), Rect2(376, 296, 44, 40), Rect2(376, 344, 44, 40), Rect2(376, 392, 44, 40), Rect2(376, 440, 44, 40), Rect2(376, 488, 44, 40), Rect2(520, 0, 44, 574), Rect2(664, 152, 44, 40), Rect2(664, 200, 44, 40), Rect2(664, 248, 44, 40), Rect2(664, 296, 44, 40), Rect2(664, 344, 44, 40), Rect2(664, 392, 44, 40), Rect2(664, 440, 44, 40), Rect2(664, 488, 44, 40), Rect2(808, 0, 44, 574), Rect2(952, 152, 44, 40), Rect2(952, 200, 44, 40), Rect2(952, 248, 44, 40), Rect2(952, 296, 44, 40), Rect2(952, 344, 44, 40), Rect2(952, 392, 44, 40), Rect2(952, 440, 44, 40), Rect2(952, 488, 44, 40), Rect2(1096, 0, 44, 574), Rect2(1142, 484, 6, 90)] and _d23_sorted_rects(visuals) != [Rect2(132, 484, 6, 90), Rect2(140, 0, 44, 574), Rect2(140, 0, 1052, 142), Rect2(142, 532, 1098, 42), Rect2(284, 152, 44, 40), Rect2(284, 200, 44, 40), Rect2(284, 248, 44, 40), Rect2(284, 296, 44, 40), Rect2(284, 344, 44, 40), Rect2(284, 392, 44, 40), Rect2(284, 440, 44, 40), Rect2(284, 488, 44, 40), Rect2(428, 0, 44, 574), Rect2(572, 152, 44, 40), Rect2(572, 200, 44, 40), Rect2(572, 248, 44, 40), Rect2(572, 296, 44, 40), Rect2(572, 344, 44, 40), Rect2(572, 392, 44, 40), Rect2(572, 440, 44, 40), Rect2(572, 488, 44, 40), Rect2(716, 0, 44, 574), Rect2(860, 152, 44, 40), Rect2(860, 200, 44, 40), Rect2(860, 248, 44, 40), Rect2(860, 296, 44, 40), Rect2(860, 344, 44, 40), Rect2(860, 392, 44, 40), Rect2(860, 440, 44, 40), Rect2(860, 488, 44, 40), Rect2(1004, 0, 44, 574), Rect2(1148, 152, 44, 40), Rect2(1148, 200, 44, 40), Rect2(1148, 248, 44, 40), Rect2(1148, 296, 44, 40), Rect2(1148, 344, 44, 40), Rect2(1148, 392, 44, 40), Rect2(1148, 440, 44, 40), Rect2(1148, 488, 44, 40)]:
			return "L122 visuals must be the exact shipped rects (mirrors)"
		# Walk bands: every solid except the right block is a
		# collision-only one-way band (one_way true, draw false).
		for p in solids:
			var pr := Rect2(float((p as Dictionary).get("x", -1)), float((p as Dictionary).get("y", -1)), float((p as Dictionary).get("w", -1)), float((p as Dictionary).get("h", -1)))
			if pr == Rect2(1184, 484, 50, 90) or pr == Rect2(46, 484, 50, 90):
				if (p as Dictionary).has("one_way") or (p as Dictionary).has("draw"):
					return "L122 right block must be a plain solid"
			else:
				if not bool((p as Dictionary).get("one_way", false)) or (p as Dictionary).get("draw", true) != false:
					return "L122 walk bands must be one_way true, draw false"
		if _d23_sorted_rects(hazards) != [Rect2(140, 548, 32, 36), Rect2(280, 132, 90, 10), Rect2(532, 548, 34, 36), Rect2(856, 132, 90, 10), Rect2(936, 296, 24, 40)] and _d23_sorted_rects(hazards) != [Rect2(320, 296, 24, 40), Rect2(334, 132, 90, 10), Rect2(714, 548, 34, 36), Rect2(910, 132, 90, 10), Rect2(1108, 548, 32, 36)]:
			return "L122 hazards must be the exact shipped rects (mirrors)"
		for h in hazards:
			var hr := Rect2(float((h as Dictionary).get("x", -1)), float((h as Dictionary).get("y", -1)), float((h as Dictionary).get("w", -1)), float((h as Dictionary).get("h", -1)))
			if str((h as Dictionary).get("type", "")) != "spikes":
				return "L122 hazards must be spikes"
			if hr == Rect2(140, 548, 32, 36) or hr == Rect2(1108, 548, 32, 36):
				if str((h as Dictionary).get("dir", "")) != "up" or float((h as Dictionary).get("trigger_x", -1)) != (130.0 if hr.position.x == 140.0 else 1150.0):
					return "L122 F1 must be spikes dir up trigger_x 130 (1150 mirrored)"
			elif hr == Rect2(532, 548, 34, 36) or hr == Rect2(714, 548, 34, 36):
				if str((h as Dictionary).get("dir", "")) != "up" or float((h as Dictionary).get("trigger_x", -1)) != (500.0 if hr.position.x == 532.0 else 780.0):
					return "L122 F2 must be spikes dir up trigger_x 500 (780 mirrored)"
			elif hr == Rect2(280, 132, 90, 10) or hr == Rect2(910, 132, 90, 10) or hr == Rect2(856, 132, 90, 10) or hr == Rect2(334, 132, 90, 10):
				if str((h as Dictionary).get("dir", "")) != "up" or (h as Dictionary).has("trigger_x"):
					return "L122 T1/T2 must be always-up spikes dir up, no trigger_x"
			elif hr == Rect2(936, 296, 24, 40) or hr == Rect2(320, 296, 24, 40):
				var _mir := hr.position.x == 320.0
				if str((h as Dictionary).get("dir", "")) != ("right" if _mir else "left"):
					return "L122 S7 must be spikes dir left (right mirrored)"
				var at: Dictionary = (h as Dictionary).get("approach_trigger", {})
				if not _d22_deep_eq(at, {"x": 900, "dir": "right", "feet_y_min": 280, "feet_y_max": 340}) and not _d22_deep_eq(at, {"x": 380, "dir": "left", "feet_y_min": 280, "feet_y_max": 340}):
					return "L122 S7 approach_trigger must be {x 900, dir right} (380 / left mirrored), feet 280-340"
			else:
				return "L122 hazard rect is not a shipped rect"
		if door_v != Vector2(1166, 576) and door_v != Vector2(114, 576):
			return "L122 door must be (1166, 576) (114, 576 mirrored)"
		if spawn_v != Vector2(109, 580) and spawn_v != Vector2(1171, 580):
			return "L122 spawn must be (109, 580) (1171, 580 mirrored)"
	if lid == "L123":
		if _d23_sorted_rects(solids) != [Rect2(0, 386, 84, 44), Rect2(1192, 386, 86, 44)] and _d23_sorted_rects(solids) != [Rect2(2, 386, 86, 44), Rect2(1196, 386, 84, 44)]:
			return "L123 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(rows) != [Rect2(92, 384, 134, 8), Rect2(140, 240, 86, 8), Rect2(188, 192, 86, 8), Rect2(188, 288, 86, 8), Rect2(188, 336, 86, 8), Rect2(236, 144, 134, 8), Rect2(428, 144, 86, 8), Rect2(476, 240, 134, 8), Rect2(572, 192, 36, 8), Rect2(620, 144, 88, 8), Rect2(764, 144, 134, 8), Rect2(908, 192, 86, 8)] and _d23_sorted_rects(rows) != [Rect2(286, 192, 86, 8), Rect2(382, 144, 134, 8), Rect2(572, 144, 88, 8), Rect2(670, 240, 134, 8), Rect2(672, 192, 36, 8), Rect2(766, 144, 86, 8), Rect2(910, 144, 134, 8), Rect2(1006, 192, 86, 8), Rect2(1006, 288, 86, 8), Rect2(1006, 336, 86, 8), Rect2(1054, 240, 86, 8), Rect2(1054, 384, 134, 8)]:
			return "L123 dash rows must be the exact shipped rects (mirrors)"
		if not others.has("moving_gap"):
			return "L123 needs a moving_gap band"
		var mg: Dictionary = others["moving_gap"]
		if Rect2(float(mg.get("x", -1)), float(mg.get("y", -1)), float(mg.get("w", -1)), float(mg.get("h", -1))) != Rect2(0, 482, 1280, 238):
			return "L123 moving_gap must be [0, 482, 1280, 238]"
		# The gap mirrors as a left edge (gap_x0 40 -> 1192)
		# and the speed negates x1.54 (84 -> -129.4 via _d23_r1).
		var _gx := float(mg.get("gap_x0", -1))
		var _gs := float(mg.get("speed", -1))
		if float(mg.get("gap_w", -1)) != 48.0 or not ((_gx == 40.0 and _gs == 84.0) or (_gx == 1192.0 and _gs == -129.4)) or not bool(mg.get("reset_on_death", false)):
			return "L123 moving_gap must be gap_w 48, gap_x0 40, speed 84 (1192 / -129.4 mirrored), reset_on_death true"
		if hazards.size() != 0:
			return "L123 must carry no hazards (pit is a platform kind)"
		if door_v != Vector2(1214, 382) and door_v != Vector2(66, 382):
			return "L123 door must be (1214, 382) (66, 382 mirrored)"
		if spawn_v != Vector2(61, 386) and spawn_v != Vector2(1219, 386):
			return "L123 spawn must be (61, 386) (1219, 386 mirrored)"
	if lid == "L124":
		if _d23_sorted_rects(solids) != [Rect2(40, 532, 44, 44), Rect2(280, 136, 284, 54), Rect2(568, 532, 92, 42), Rect2(616, 0, 44, 430), Rect2(904, 144, 284, 46), Rect2(1280, 0, 580, 576)] and _d23_sorted_rects(solids) != [Rect2(-580, 0, 580, 576), Rect2(92, 144, 284, 46), Rect2(620, 0, 44, 430), Rect2(620, 532, 92, 42), Rect2(716, 136, 284, 54), Rect2(1196, 532, 44, 44)]:
			return "L124 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(rows) != [Rect2(140, 144, 86, 8), Rect2(140, 192, 86, 8), Rect2(140, 240, 86, 8), Rect2(140, 288, 86, 8), Rect2(140, 336, 86, 8), Rect2(140, 384, 86, 8), Rect2(140, 432, 86, 8), Rect2(140, 484, 86, 8), Rect2(764, 144, 86, 8), Rect2(764, 192, 86, 8), Rect2(764, 240, 86, 8), Rect2(764, 288, 86, 8), Rect2(764, 336, 86, 8), Rect2(764, 384, 86, 8), Rect2(764, 432, 86, 8), Rect2(764, 484, 86, 8)] and _d23_sorted_rects(rows) != [Rect2(430, 144, 86, 8), Rect2(430, 192, 86, 8), Rect2(430, 240, 86, 8), Rect2(430, 288, 86, 8), Rect2(430, 336, 86, 8), Rect2(430, 384, 86, 8), Rect2(430, 432, 86, 8), Rect2(430, 484, 86, 8), Rect2(1054, 144, 86, 8), Rect2(1054, 192, 86, 8), Rect2(1054, 240, 86, 8), Rect2(1054, 288, 86, 8), Rect2(1054, 336, 86, 8), Rect2(1054, 384, 86, 8), Rect2(1054, 432, 86, 8), Rect2(1054, 484, 86, 8)]:
			return "L124 dash rows must be the exact shipped rects (mirrors)"
		if movings.size() != 1:
			return "L124 needs exactly 1 moving wall"
		var lw: Dictionary = movings[0]
		var lw_r := Rect2(float(lw.get("x", -1)), float(lw.get("y", -1)), float(lw.get("w", -1)), float(lw.get("h", -1)))
		if lw_r != Rect2(-574, 0, 574, 576) and lw_r != Rect2(1280, 0, 574, 576):
			return "L124 left wall must be [-574, 0, 574, 576] (1280 mirrored)"
		var _lm := 1.0 if lw_r == Rect2(-574, 0, 574, 576) else -1.0
		# The generic nightmare oneway branch scales the durations
		# x0.65 (travel 4.147, rest_b 6499.35 -- both exact); the
		# period is the float product 10005.38*0.65 =
		# 6503.496999999999, so it is checked via the
		# durations-sum invariant (0.001, the same tolerance the
		# oneway validator uses) instead of a literal.
		var _ok := false
		if _lm > 0.0:
			_ok = float(lw.get("rest_a", -1)) == 0.0 and float(lw.get("travel", -1)) == 6.38 and float(lw.get("rest_b", -1)) == 9999.0 and float(lw.get("return", -1)) == 0.0 and float(lw.get("period", -1)) == 10005.38
		else:
			var _sum := float(lw.get("rest_a", 0.0)) + float(lw.get("travel", 0.0)) + float(lw.get("rest_b", 0.0)) + float(lw.get("return", 0.0))
			_ok = float(lw.get("rest_a", -1)) == 0.0 and float(lw.get("travel", -1)) == 4.147 and float(lw.get("rest_b", -1)) == 6499.35 and float(lw.get("return", -1)) == 0.0 and absf(_sum - float(lw.get("period", -1))) <= 0.001
		if str(lw.get("move_mode", "")) != "oneway" or float(lw.get("start_delay", -1)) != 3.1 or not _ok or float(lw.get("dx", 0)) != 574.0 * _lm or float(lw.get("dy", 0)) != 0.0:
			return "L124 left wall must be oneway start_delay 3.1, 0/6.38/9999/0, period 10005.38, dx +574 (-574 mirrored; durations x0.65)"
		if int(lw.get("teeth_pitch", -1)) != 16 or int(lw.get("teeth_depth", -1)) != 10 or str(lw.get("teeth_edge", "")) != ("right" if _lm > 0.0 else "left"):
			return "L124 left wall teeth must be pitch 16, depth 10, edge right (left mirrored)"
		# Right wall: the solid whose rect is the out-of-frame rest.
		var rw: Dictionary = {}
		for p in solids:
			var pr := Rect2(float((p as Dictionary).get("x", -1)), float((p as Dictionary).get("y", -1)), float((p as Dictionary).get("w", -1)), float((p as Dictionary).get("h", -1)))
			if pr == Rect2(1280, 0, 580, 576) or pr == Rect2(-580, 0, 580, 576):
				rw = p
		if rw.is_empty():
			return "L124 needs the right-wall solid"
		var _rm := 1.0 if float(rw.get("x", -1)) == 1280.0 else -1.0
		# The right-wall speed scales x1.54 in nightmare
		# (120 -> 184.8 via _d23_r1); trigger_delay is unscaled.
		if float(rw.get("trigger_x", -1)) != (1100.0 if _rm > 0.0 else 180.0) or float(rw.get("trigger_delay", -1)) != 2.0 or float(rw.get("speed", -1)) != (120.0 if _rm > 0.0 else 184.8) or float(rw.get("stop_x", -1)) != (700.0 if _rm > 0.0 else 0.0):
			return "L124 right wall must be trigger_x 1100 (180 mirrored), delay 2.0, speed 120 (184.8 mirrored), stop_x 700 (0 mirrored)"
		if int(rw.get("teeth_pitch", -1)) != 16 or int(rw.get("teeth_depth", -1)) != 10 or str(rw.get("teeth_edge", "")) != ("left" if _rm > 0.0 else "right"):
			return "L124 right wall teeth must be pitch 16, depth 10, edge left (right mirrored)"
		if not others.has("pit_segment"):
			return "L124 needs a pit_segment"
		var ps: Dictionary = others["pit_segment"]
		if Rect2(float(ps.get("x", -1)), float(ps.get("y", -1)), float(ps.get("w", -1)), float(ps.get("h", -1))) != Rect2(660, 532, 48, 42) and Rect2(float(ps.get("x", -1)), float(ps.get("y", -1)), float(ps.get("w", -1)), float(ps.get("h", -1))) != Rect2(572, 532, 48, 42):
			return "L124 pit_segment must be [660, 532, 48, 42] (572 mirrored)"
		var _pm := 1.0 if float(ps.get("x", -1)) == 660.0 else -1.0
		if float(ps.get("slide_dx", 0)) != 48.0 * _pm or float(ps.get("slide_out_s", -1)) != 0.13 or float(ps.get("return_s", -1)) != 1.15:
			return "L124 pit_segment must be slide_dx +48 (-48 mirrored), slide_out_s 0.13, return_s 1.15"
		var ptr: Dictionary = ps.get("trigger", {})
		if not _d22_deep_eq(ptr, {"kind": "hero_falling_in_shaft", "shaft_x": [660, 708], "feet_min": 430}) and not _d22_deep_eq(ptr, {"kind": "hero_falling_in_shaft", "shaft_x": [572, 620], "feet_min": 430}):
			return "L124 pit trigger must be hero_falling_in_shaft shaft_x [660, 708] ([572, 620] mirrored), feet_min 430"
		if not others.has("sliding_door"):
			return "L124 needs a sliding_door"
		var sd: Dictionary = others["sliding_door"]
		if Rect2(float(sd.get("x", -1)), float(sd.get("y", -1)), float(sd.get("w", -1)), float(sd.get("h", -1))) != Rect2(1196, 474, 36, 54) and Rect2(float(sd.get("x", -1)), float(sd.get("y", -1)), float(sd.get("w", -1)), float(sd.get("h", -1))) != Rect2(48, 474, 36, 54):
			return "L124 sliding_door must be [1196, 474, 36, 54] (48 mirrored)"
		var _sm := 1.0 if float(sd.get("x", -1)) == 1196.0 else -1.0
		var mvr: Array = sd.get("moved_rect", [])
		if mvr.size() != 4 or int(mvr[0]) != 622 or int(mvr[1]) != 474 or int(mvr[2]) != 36 or int(mvr[3]) != 54:
			return "L124 sliding_door moved_rect must be [622, 474, 36, 54]"
		if float(sd.get("speed", -1)) != 240.0 or float(sd.get("trigger_x", -1)) != (1100.0 if _sm > 0.0 else 180.0) or float(sd.get("trigger_delay", -1)) != 0.44 or not bool(sd.get("reset_on_death", false)):
			return "L124 sliding_door must be speed 240, trigger_x 1100 (180 mirrored), delay 0.44, reset_on_death true"
		if hazards.size() != 0:
			return "L124 must carry no hazards (walls / door / pit are platform kinds)"
		if door_v != Vector2(1214, 528) and door_v != Vector2(66, 528):
			return "L124 door must be (1214, 528) (66, 528 mirrored)"
		if spawn_v != Vector2(61, 532) and spawn_v != Vector2(1219, 532):
			return "L124 spawn must be (61, 532) (1219, 532 mirrored)"
	if lid == "L125":
		if _d23_sorted_rects(solids) != [Rect2(568, 338, 92, 44), Rect2(616, 96, 44, 94), Rect2(616, 532, 44, 44), Rect2(760, 484, 44, 42)] and _d23_sorted_rects(solids) != [Rect2(476, 484, 44, 42), Rect2(620, 96, 44, 94), Rect2(620, 338, 92, 44), Rect2(620, 532, 44, 44)]:
			return "L125 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(rows) != [Rect2(380, 240, 86, 8), Rect2(380, 288, 86, 8), Rect2(428, 336, 86, 8), Rect2(428, 384, 86, 8), Rect2(432, 432, 82, 8), Rect2(476, 192, 134, 8), Rect2(572, 484, 38, 8), Rect2(668, 192, 36, 8), Rect2(668, 484, 86, 8), Rect2(764, 192, 38, 8), Rect2(764, 336, 86, 8), Rect2(764, 384, 86, 8), Rect2(768, 432, 82, 8), Rect2(812, 240, 86, 8), Rect2(812, 288, 86, 8)] and _d23_sorted_rects(rows) != [Rect2(382, 240, 86, 8), Rect2(382, 288, 86, 8), Rect2(430, 336, 86, 8), Rect2(430, 384, 86, 8), Rect2(430, 432, 82, 8), Rect2(478, 192, 38, 8), Rect2(526, 484, 86, 8), Rect2(576, 192, 36, 8), Rect2(670, 192, 134, 8), Rect2(670, 484, 38, 8), Rect2(766, 336, 86, 8), Rect2(766, 384, 86, 8), Rect2(766, 432, 82, 8), Rect2(814, 240, 86, 8), Rect2(814, 288, 86, 8)]:
			return "L125 dash rows must be the exact shipped rects (mirrors)"
		if not others.has("popup_block"):
			return "L125 needs a popup_block"
		var pb: Dictionary = others["popup_block"]
		if Rect2(float(pb.get("x", -1)), float(pb.get("y", -1)), float(pb.get("w", -1)), float(pb.get("h", -1))) != Rect2(660, 338, 48, 44) and Rect2(float(pb.get("x", -1)), float(pb.get("y", -1)), float(pb.get("w", -1)), float(pb.get("h", -1))) != Rect2(572, 338, 48, 44):
			return "L125 popup_block must be [660, 338, 48, 44] (572 mirrored)"
		var _bm := 1.0 if float(pb.get("x", -1)) == 660.0 else -1.0
		if float(pb.get("pop_h", -1)) != 48.0 or float(pb.get("hold_time", -1)) != 0.2 or float(pb.get("sink_time", -1)) != 0.17 or float(pb.get("trigger_delay", -1)) != 0.44:
			return "L125 popup_block must be pop_h 48, hold_time 0.2, sink_time 0.17, trigger_delay 0.44"
		var btr: Dictionary = pb.get("trigger", {})
		if not _d22_deep_eq(btr, {"kind": "hero_on_platform", "platform": "centre_bar", "cx_min": 700}) and not _d22_deep_eq(btr, {"kind": "hero_on_platform", "platform": "centre_bar", "cx_min": 580}):
			return "L125 popup trigger must be hero_on_platform centre_bar cx_min 700 (580 mirrored)"
		if not others.has("dashed"):
			return "L125 needs a dashed square"
		var ds: Dictionary = others["dashed"]
		if Rect2(float(ds.get("x", -1)), float(ds.get("y", -1)), float(ds.get("w", -1)), float(ds.get("h", -1))) != Rect2(472, 484, 44, 42) and Rect2(float(ds.get("x", -1)), float(ds.get("y", -1)), float(ds.get("w", -1)), float(ds.get("h", -1))) != Rect2(764, 484, 44, 42):
			return "L125 dashed square must be [472, 484, 44, 42] (764 mirrored)"
		if float(ds.get("period", -1)) != 13.0 or float(ds.get("on_time", -1)) != 2.67 or float(ds.get("first_on_time", -1)) != 6.5 or float(ds.get("phase", -1)) != 0.0 or not bool(ds.get("reset_on_respawn", false)):
			return "L125 dashed must be period 13.0, on_time 2.67, first_on_time 6.5, phase 0, reset_on_respawn true"
		if hazards.size() != 0:
			return "L125 must carry no hazards (block / square are platform kinds)"
		if door_v != Vector2(638, 142) and door_v != Vector2(642, 142):
			return "L125 door must be (638, 142) (642, 142 mirrored)"
		if spawn_v != Vector2(637, 532) and spawn_v != Vector2(643, 532):
			return "L125 spawn must be (637, 532) (643, 532 mirrored)"
	return ""

# Door 24 D24 (10 Dec 2026, DESIGN-SPEC rev. 3 section 10): the
# Jumping Mission composition (palette 67 + variable_jump +
# per-level exact shipped rects + ceiling/band fields). Mirrors
# tools/check_levels.py _check_d24_fields -- the two must never
# drift. Pins the NORMAL and MIRROR forms (rects); dash-row
# segments are pinned in the normal form only (the mirror is
# covered by the nightmare twin compare + the G11 probe).
static func _validate_d24_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in D24_LEVEL_IDS:
		return ""
	if int(lv.get("palette", -1)) != 67:
		return "Door 24 levels must use palette 67"
	# variable_jump (level-level, all five levels): the exact
	# shipped law fields; must NOT co-occur with jump_velocity /
	# launch_rise (the variable jump governs entirely).
	if not lv.has("variable_jump"):
		return lid + " must carry variable_jump"
	if lv.has("jump_velocity") or lv.has("launch_rise"):
		return lid + " variable_jump must not co-occur with jump_velocity / launch_rise"
	var vj: Dictionary = lv.get("variable_jump", {})
	if float(vj.get("g_px_s2", -1.0)) != 2400.0:
		return lid + " variable_jump g_px_s2 must be 2400"
	if float(vj.get("vy0_tap_px_s", 0.0)) != -310.0:
		return lid + " variable_jump vy0_tap_px_s must be -310"
	if float(vj.get("vy0_max_px_s", 0.0)) != -1750.0:
		return lid + " variable_jump vy0_max_px_s must be -1750"
	if float(vj.get("tap_rise_px", -1.0)) != 20.0:
		return lid + " variable_jump tap_rise_px must be 20"
	if float(vj.get("max_rise_px", -1.0)) != 638.0:
		return lid + " variable_jump max_rise_px must be 638"
	var solids: Array = []
	var visuals: Array = []
	var rows: Array = []
	var hazards: Array = []
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "solid":
			solids.append(p)
		elif k == "visual":
			visuals.append(p)
		elif k == "dash_row":
			rows.append(p)
	for h in (lv.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		hazards.append(h)
	var dr: Dictionary = lv.get("door", {})
	var sp: Dictionary = lv.get("spawn", {})
	var door_v := Vector2(float(dr.get("x", -1)), float(dr.get("y", -1)))
	var spawn_v := Vector2(float(sp.get("x", -1)), float(sp.get("y", -1)))
	if lid == "L116":
		if _d23_sorted_rects(solids) != [Rect2(0, 478, 1280, 42)]:
			return "L116 solids must be the exact shipped rects"
		if _d23_sorted_rects(visuals) != [Rect2(0, 0, 1280, 478), Rect2(280, 0, 42, 230), Rect2(520, 0, 42, 230), Rect2(760, 0, 42, 230), Rect2(1000, 0, 42, 230)] and _d23_sorted_rects(visuals) != [Rect2(0, 0, 1280, 478), Rect2(238, 0, 42, 230), Rect2(478, 0, 42, 230), Rect2(718, 0, 42, 230), Rect2(958, 0, 42, 230)]:
			return "L116 visuals must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(hazards) != [Rect2(280, 230, 42, 24), Rect2(520, 230, 42, 24), Rect2(760, 230, 42, 24), Rect2(1000, 230, 42, 24)] and _d23_sorted_rects(hazards) != [Rect2(238, 230, 42, 24), Rect2(478, 230, 42, 24), Rect2(718, 230, 42, 24), Rect2(958, 230, 42, 24)]:
			return "L116 hazards must be the exact shipped rects (mirrors)"
		for h in hazards:
			if str((h as Dictionary).get("type", "")) != "spikes" or str((h as Dictionary).get("dir", "")) != "down":
				return "L116 hazards must be spikes dir down"
		if door_v != Vector2(1166, 480) and door_v != Vector2(114, 480):
			return "L116 door must be (1166, 480) (114, 480 mirrored)"
		if spawn_v != Vector2(108, 480) and spawn_v != Vector2(1172, 480):
			return "L116 spawn must be (108, 480) (1172, 480 mirrored)"
	if lid == "L117":
		if _d23_sorted_rects(solids) != [Rect2(0, 622, 1280, 98), Rect2(184, 436, 144, 16), Rect2(328, 242, 240, 16), Rect2(568, 48, 140, 16), Rect2(708, 146, 240, 16), Rect2(708, 338, 480, 16)] and _d23_sorted_rects(solids) != [Rect2(0, 622, 1280, 98), Rect2(92, 338, 480, 16), Rect2(332, 146, 240, 16), Rect2(572, 48, 140, 16), Rect2(712, 242, 240, 16), Rect2(952, 436, 144, 16)]:
			return "L117 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(visuals) != [Rect2(184, 436, 1054, 188), Rect2(240, 436, 26, 12), Rect2(328, 242, 622, 96), Rect2(328, 338, 860, 98), Rect2(432, 242, 26, 18), Rect2(568, 48, 140, 98), Rect2(568, 146, 380, 96), Rect2(816, 146, 26, 18), Rect2(1056, 338, 26, 18)] and _d23_sorted_rects(visuals) != [Rect2(42, 436, 1054, 188), Rect2(92, 338, 860, 98), Rect2(198, 338, 26, 18), Rect2(330, 242, 622, 96), Rect2(332, 146, 380, 96), Rect2(438, 146, 26, 18), Rect2(572, 48, 140, 98), Rect2(822, 242, 26, 18), Rect2(1014, 436, 26, 12)]:
			return "L117 visuals must be the exact shipped rects (mirrors)"
		if hazards.size() != 0:
			return "L117 must carry no hazards (pure climb)"
		if door_v != Vector2(638, 102) and door_v != Vector2(642, 102):
			return "L117 door must be (638, 102) (642, 102 mirrored)"
		if spawn_v != Vector2(636, 626) and spawn_v != Vector2(644, 626):
			return "L117 spawn must be (636, 626) (644, 626 mirrored)"
	if lid == "L118":
		if _d23_sorted_rects(solids) != [Rect2(0, 526, 1280, 194)]:
			return "L118 solids must be the exact shipped rects"
		if _d23_sorted_rects(visuals) != [Rect2(0, 352, 36, 174), Rect2(36, 352, 50, 130), Rect2(86, 352, 138, 174), Rect2(224, 304, 144, 222), Rect2(232, 514, 16, 12), Rect2(368, 256, 144, 270), Rect2(376, 514, 16, 12), Rect2(512, 208, 144, 318), Rect2(520, 514, 16, 12), Rect2(656, 160, 144, 366), Rect2(664, 514, 16, 12), Rect2(800, 112, 144, 414), Rect2(808, 514, 16, 12), Rect2(944, 64, 144, 462), Rect2(952, 514, 16, 12), Rect2(1088, 16, 176, 510), Rect2(1096, 514, 16, 12)] and _d23_sorted_rects(visuals) != [Rect2(16, 16, 176, 510), Rect2(168, 514, 16, 12), Rect2(192, 64, 144, 462), Rect2(312, 514, 16, 12), Rect2(336, 112, 144, 414), Rect2(456, 514, 16, 12), Rect2(480, 160, 144, 366), Rect2(600, 514, 16, 12), Rect2(624, 208, 144, 318), Rect2(744, 514, 16, 12), Rect2(768, 256, 144, 270), Rect2(888, 514, 16, 12), Rect2(912, 304, 144, 222), Rect2(1032, 514, 16, 12), Rect2(1056, 352, 138, 174), Rect2(1194, 352, 50, 130), Rect2(1244, 352, 36, 174)]:
			return "L118 visuals must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(hazards) != [Rect2(0, 344, 224, 12), Rect2(240, 296, 128, 12), Rect2(384, 244, 128, 12), Rect2(528, 196, 128, 12), Rect2(672, 148, 128, 12), Rect2(816, 100, 128, 12), Rect2(960, 52, 128, 12), Rect2(1104, 4, 160, 12)] and _d23_sorted_rects(hazards) != [Rect2(16, 4, 160, 12), Rect2(192, 52, 128, 12), Rect2(336, 100, 128, 12), Rect2(480, 148, 128, 12), Rect2(624, 196, 128, 12), Rect2(768, 244, 128, 12), Rect2(912, 296, 128, 12), Rect2(1056, 344, 224, 12)]:
			return "L118 hazards must be the exact shipped rects (mirrors)"
		for h in hazards:
			if str((h as Dictionary).get("type", "")) != "spikes" or str((h as Dictionary).get("dir", "")) != "up" or not bool((h as Dictionary).get("teeth_platform_colour", false)):
				return "L118 hazards must be gold spikes dir up"
		if door_v != Vector2(62, 528) and door_v != Vector2(1218, 528):
			return "L118 door must be (62, 528) (1218, 528 mirrored)"
		if spawn_v != Vector2(1260, 526) and spawn_v != Vector2(20, 526):
			return "L118 spawn must be (1260, 526) (20, 526 mirrored)"
	if lid == "L119":
		if _d23_sorted_rects(rows) != [Rect2(332, 144, 612, 4), Rect2(332, 192, 612, 4), Rect2(332, 288, 612, 4), Rect2(332, 432, 564, 4), Rect2(332, 528, 612, 4), Rect2(380, 240, 372, 4), Rect2(380, 336, 564, 4), Rect2(428, 384, 468, 4)] and _d23_sorted_rects(rows) != [Rect2(336, 144, 612, 4), Rect2(336, 192, 612, 4), Rect2(336, 288, 612, 4), Rect2(336, 336, 564, 4), Rect2(336, 528, 612, 4), Rect2(384, 384, 468, 4), Rect2(384, 432, 564, 4), Rect2(528, 240, 372, 4)]:
			return "L119 dash rows must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(visuals) != [Rect2(616, 580, 44, 138)] and _d23_sorted_rects(visuals) != [Rect2(620, 580, 44, 138)]:
			return "L119 visuals must be the exact shipped rects (mirrors)"
		if hazards.size() != 1:
			return "L119 needs exactly 1 hazard"
		var hz: Dictionary = hazards[0]
		if str(hz.get("type", "")) != "descending_ceiling":
			return "L119 hazard must be descending_ceiling"
		if Rect2(float(hz.get("x", -1)), float(hz.get("y", -1)), float(hz.get("w", -1)), float(hz.get("h", -1))) != Rect2(328, 0, 618, 528) and Rect2(float(hz.get("x", -1)), float(hz.get("y", -1)), float(hz.get("w", -1)), float(hz.get("h", -1))) != Rect2(334, 0, 618, 528):
			return "L119 ceiling must be [328, 0, 618, 528] (334 mirrored)"
		if float(hz.get("rest_y", -1.0)) != 0.0:
			return "L119 ceiling rest_y must be 0"
		if float(hz.get("rate_px_s", -1.0)) != 24.0 and float(hz.get("rate_px_s", -1.0)) != 37.0:
			return "L119 ceiling rate_px_s must be 24 (37 nightmare)"
		if not bool(hz.get("reset_on_death", false)):
			return "L119 ceiling reset_on_death must be true"
		if float(hz.get("edge_serration_px", -1.0)) != 8.0:
			return "L119 ceiling edge_serration_px must be 8"
		var trg: Dictionary = hz.get("trigger", {})
		if str(trg.get("kind", "")) != "hero_x_after_drop":
			return "L119 ceiling trigger kind must be hero_x_after_drop"
		if float(trg.get("cx", -1.0)) != 820.0 and float(trg.get("cx", -1.0)) != 460.0:
			return "L119 ceiling trigger cx must be 820 (460 mirrored)"
		if float(trg.get("drop_feet_y", -1.0)) != 192.0:
			return "L119 ceiling trigger drop_feet_y must be 192"
		var lag: Array = trg.get("arming_lag_s", [])
		if lag.size() != 2 or float(lag[0]) != 0.2 or float(lag[1]) != 0.7:
			return "L119 ceiling trigger arming_lag_s must be [0.2, 0.7]"
		if door_v != Vector2(638, 576) and door_v != Vector2(642, 576):
			return "L119 door must be (638, 576) (642, 576 mirrored)"
		if spawn_v != Vector2(636, 142) and spawn_v != Vector2(644, 142):
			return "L119 spawn must be (636, 142) (644, 142 mirrored)"
		# Dash-row segments, normal form only (the mirror is covered
		# by the nightmare twin compare + the G11 probe).
		if door_v == Vector2(638, 576):
			var want_segs := {
				144: [[332, 368], [476, 800], [908, 944]],
				192: [[332, 512], [764, 944]],
				240: [[380, 752]],
				288: [[332, 368], [428, 464], [524, 560], [620, 656], [716, 752], [812, 846], [908, 944]],
				336: [[380, 944]],
				384: [[428, 464], [572, 608], [716, 752], [860, 896]],
				432: [[332, 896]],
				528: [[332, 416], [476, 560], [716, 800], [860, 944]],
			}
			for q in rows:
				var qd: Dictionary = q
				var ry := int(qd.get("row_y", -1))
				if not want_segs.has(ry):
					return "L119 dash row y must be a shipped row"
				var got: Array = []
				for sg in (qd.get("segments", []) as Array):
					got.append([int((sg as Dictionary).get("x0", -1)), int((sg as Dictionary).get("x1", -1))])
				if got != want_segs[ry]:
					return "L119 dash row y%d segments must be the shipped segments" % ry
				if str(qd.get("dash_colour", "")) != "#274869" or not bool(qd.get("one_way", false)):
					return "L119 dash rows must be #274869 one_way"
				# Recheck fix round 1 (10 Dec 2026, V-4): the dash
				# subdivision is 8 px dashes / 8 px gaps (the
				# official period is ~16 px, spec §2.4 "~8 wide");
				# the renderer default (10/9) is D23-only.
				if float(qd.get("dash_w", 10.0)) != 8.0 or float(qd.get("dash_gap", 9.0)) != 8.0:
					return "L119 dash rows must be dash_w 8 / dash_gap 8"
	if lid == "L120":
		if _d23_sorted_rects(solids) != [Rect2(0, 574, 182, 44), Rect2(202, 574, 432, 44), Rect2(654, 574, 370, 44), Rect2(1044, 574, 236, 44)] and _d23_sorted_rects(solids) != [Rect2(0, 574, 236, 44), Rect2(256, 574, 370, 44), Rect2(646, 574, 432, 44), Rect2(1098, 574, 182, 44)]:
			return "L120 solids must be the exact shipped rects (mirrors)"
		if _d23_sorted_rects(visuals) != [Rect2(0, 0, 1280, 574), Rect2(184, 580, 40, 138), Rect2(328, 580, 40, 138), Rect2(472, 580, 40, 138), Rect2(760, 580, 40, 138), Rect2(904, 580, 40, 138), Rect2(1048, 580, 40, 138)] and _d23_sorted_rects(visuals) != [Rect2(0, 0, 1280, 574), Rect2(192, 580, 40, 138), Rect2(336, 580, 40, 138), Rect2(480, 580, 40, 138), Rect2(768, 580, 40, 138), Rect2(912, 580, 40, 138), Rect2(1056, 580, 40, 138)]:
			return "L120 visuals must be the exact shipped rects (mirrors)"
		if hazards.size() != 1:
			return "L120 needs exactly 1 hazard"
		var hz2: Dictionary = hazards[0]
		if str(hz2.get("type", "")) != "ceiling_band":
			return "L120 hazard must be ceiling_band"
		if Rect2(float(hz2.get("x", -1)), float(hz2.get("y", -1)), float(hz2.get("w", -1)), float(hz2.get("h", -1))) != Rect2(0, 100, 1280, 42):
			return "L120 band must be [0, 100, 1280, 42]"
		var blocks: Array = hz2.get("blocks", [])
		var want_blocks := [[0, 34], [136, 226], [328, 466], [616, 658], [760, 850], [904, 994], [1048, 1138], [1240, 1278]]
		var want_blocks_m := [[2, 40], [142, 232], [286, 376], [430, 520], [622, 664], [814, 952], [1054, 1144], [1246, 1280]]
		var got_blocks: Array = []
		for b in blocks:
			got_blocks.append([int((b as Array)[0]), int((b as Array)[1])])
		if got_blocks != want_blocks and got_blocks != want_blocks_m:
			return "L120 band blocks must be the shipped spans (mirrors)"
		# Pit-gap derivation: the interior floor gaps must be
		# exactly the three shipped pits (normal or mirrored).
		var fl: Array = []
		for p in solids:
			fl.append(Rect2(float((p as Dictionary).get("x", 0)), 574.0, float((p as Dictionary).get("w", 0)), 44.0))
		fl.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
		var gaps: Array = []
		for i in range(fl.size() - 1):
			gaps.append([int((fl[i] as Rect2).end.x), int((fl[i + 1] as Rect2).position.x)])
		if gaps != [[182, 202], [634, 654], [1024, 1044]] and gaps != [[236, 256], [626, 646], [1078, 1098]]:
			return "L120 floor gaps must be the three shipped pits (mirrors)"
		if door_v != Vector2(1166, 578) and door_v != Vector2(114, 578):
			return "L120 door must be (1166, 578) (114, 578 mirrored)"
		if spawn_v != Vector2(60, 578) and spawn_v != Vector2(1220, 578):
			return "L120 spawn must be (60, 578) (1220, 578 mirrored)"
	return ""


static func _validate_d22_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L106", "L107", "L108", "L109", "L110"]:
		return ""
	if int(lv.get("palette", -1)) != 65:
		return "Door 22 levels must use palette 65"
	var solids: Array = []
	var products: Array = []
	var bars: Array = []
	var crumbles: Array = []
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "solid":
			solids.append(p)
		elif k == "bomb_product":
			products.append(p)
		elif k == "bomb_bar":
			bars.append(p)
		elif k == "crumble_bar":
			crumbles.append(p)
	if lid == "L106":
		var want_solids := [Rect2(0.0, 484.0, 1280.0, 236.0)]
		var want_solids_m := [Rect2(0.0, 484.0, 1280.0, 236.0)]
		if _d22_sorted_rects(solids) != want_solids and _d22_sorted_rects(solids) != want_solids_m:
			return "L106 solids must be the exact shipped rects (mirrors)"
		var want_bars := [Rect2(304.0, 352.0, 92.0, 18.0)]
		var want_bars_m := [Rect2(884.0, 352.0, 92.0, 18.0)]
		if _d22_sorted_rects(bars) != want_bars and _d22_sorted_rects(bars) != want_bars_m:
			return "L106 bars must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1165, 484) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(115, 484):
			return "L106 door must be (1165, 484) (115, 484 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(106, 484) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1174, 484):
			return "L106 spawn must be (106, 484) (1174, 484 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 2:
			return "L106 needs exactly 2 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 144, "y": 0, "w": 992, "h": 44, "count": 11, "cx": [160, 256, 352, 448, 544, 640, 736, 832, 928, 1024, 1120], "size": [32, 44], "fall_speed_first": 169, "fall_speed_steady": 210, "wave_period": 6.8, "waves": 2, "wave_start_t": [3.1, 9.9], "lethal": true}) and not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 144, "y": 0, "w": 992, "h": 44, "count": 11, "cx": [160.0, 256.0, 352.0, 448.0, 544.0, 640.0, 736.0, 832.0, 928.0, 1024.0, 1120.0], "size": [32, 44], "fall_speed_first": 260.3, "fall_speed_steady": 323.4, "wave_period": 4.4, "waves": 2, "wave_start_t": [2.0, 6.4], "lethal": true}):
			return "L106 hazards[0] bomb_row must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d22_deep_eq(hz1, {"type": "bomb_block", "x": 0, "y": 0, "w": [54, 100], "h": [40, 62], "lifetime": 0.4, "lethal_side": true, "lethal_top": false}) and not _d22_deep_eq(hz1, {"type": "bomb_block", "x": 0, "y": 0, "w": [54, 100], "h": [40, 62], "lifetime": 0.4, "lethal_side": true, "lethal_top": false}):
			return "L106 hazards[1] bomb_block must be the spec fields (mirrors)"
		var _pb1: Dictionary = {"kind": "bomb_bar", "x": 304, "y": 352, "w": 92, "h": 18, "rect": [304, 352, 92, 18], "rise_duration": 0.6, "rise_t": [3.4, 10.0], "explode_on_hit": true, "explosion_size": [94, 92], "explosion_duration": 0.3, "split_trigger": "hero_under_centre", "split_half_centres": [254, 446], "split_t": [11.4]}
		var _pbm1: Dictionary = {"kind": "bomb_bar", "x": 884, "y": 352, "w": 92, "h": 18, "rect": [304, 352, 92, 18], "rise_duration": 0.6, "rise_t": [2.2, 6.5], "explode_on_hit": true, "explosion_size": [94, 92], "explosion_duration": 0.3, "split_trigger": "hero_under_centre", "split_half_centres": [834.0, 1026.0], "split_t": [7.4]}
		var _found_pb1 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "bomb_bar":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(304, 352, 92, 18) and _d22_deep_eq(_qd, _pb1):
					_found_pb1 = true
				if _qr == Rect2(884, 352, 92, 18) and _d22_deep_eq(_qd, _pbm1):
					_found_pb1 = true
		if not _found_pb1:
			return "L106 bomb_bar [304, 352, 92, 18] must be the spec fields (mirrors)"
	if lid == "L107":
		var want_solids := [Rect2(0.0, 196.0, 222.0, 524.0), Rect2(222.0, 292.0, 10.0, 428.0), Rect2(232.0, 292.0, 186.0, 428.0), Rect2(418.0, 388.0, 6.0, 332.0), Rect2(424.0, 388.0, 234.0, 332.0), Rect2(658.0, 480.0, 2.0, 240.0), Rect2(660.0, 480.0, 146.0, 240.0), Rect2(806.0, 480.0, 2.0, 240.0), Rect2(808.0, 388.0, 186.0, 332.0), Rect2(994.0, 484.0, 46.0, 236.0), Rect2(1040.0, 484.0, 150.0, 236.0), Rect2(1190.0, 484.0, 2.0, 236.0), Rect2(1192.0, 388.0, 86.0, 332.0)]
		var want_solids_m := [Rect2(2.0, 388.0, 86.0, 332.0), Rect2(88.0, 484.0, 2.0, 236.0), Rect2(90.0, 484.0, 150.0, 236.0), Rect2(240.0, 484.0, 46.0, 236.0), Rect2(286.0, 388.0, 186.0, 332.0), Rect2(472.0, 480.0, 2.0, 240.0), Rect2(474.0, 480.0, 146.0, 240.0), Rect2(620.0, 480.0, 2.0, 240.0), Rect2(622.0, 388.0, 234.0, 332.0), Rect2(856.0, 388.0, 6.0, 332.0), Rect2(862.0, 292.0, 186.0, 428.0), Rect2(1048.0, 292.0, 10.0, 428.0), Rect2(1058.0, 196.0, 222.0, 524.0)]
		if _d22_sorted_rects(solids) != want_solids and _d22_sorted_rects(solids) != want_solids_m:
			return "L107 solids must be the exact shipped rects (mirrors)"
		var want_products := [Rect2(240.0, 240.0, 32.0, 52.0), Rect2(432.0, 338.0, 32.0, 50.0), Rect2(720.0, 434.0, 32.0, 46.0), Rect2(1008.0, 440.0, 32.0, 44.0)]
		var want_products_m := [Rect2(240.0, 440.0, 32.0, 44.0), Rect2(528.0, 434.0, 32.0, 46.0), Rect2(816.0, 338.0, 32.0, 50.0), Rect2(1008.0, 240.0, 32.0, 52.0)]
		if _d22_sorted_rects(products) != want_products and _d22_sorted_rects(products) != want_products_m:
			return "L107 products must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(61, 196) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1219, 196):
			return "L107 door must be (61, 196) (1219, 196 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1164, 482) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(116, 482):
			return "L107 spawn must be (1164, 482) (116, 482 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 2:
			return "L107 needs exactly 2 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 96, "y": 0, "w": 1088, "h": 44, "waves": [{"t": 0.8, "cx": [1024, 1168]}, {"t": 5.5, "cx": [1024, 1168]}, {"t": 10.7, "cx": [736, 920]}, {"t": 16.8, "cx": [448, 640]}, {"t": 20.8, "cx": [256]}, {"t": 25.7, "cx": [112]}], "size": [32, 44], "fall_speed_first": 135, "fall_speed_steady": 202, "wave_period": null, "rest_as_bomb": true, "lethal": true}) and not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 96, "y": 0, "w": 1088, "h": 44, "waves": [{"t": 0.5, "cx": [112.0, 256.0]}, {"t": 3.6, "cx": [112.0, 256.0]}, {"t": 7.0, "cx": [360.0, 544.0]}, {"t": 10.9, "cx": [640.0, 832.0]}, {"t": 13.5, "cx": [1024.0]}, {"t": 16.7, "cx": [1168.0]}], "size": [32, 44], "fall_speed_first": 207.9, "fall_speed_steady": 311.1, "wave_period": null, "rest_as_bomb": true, "lethal": true}):
			return "L107 hazards[0] bomb_row must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d22_deep_eq(hz1, {"type": "spikes", "x": 660, "y": 472, "w": 146, "h": 8, "dir": "up"}) and not _d22_deep_eq(hz1, {"type": "spikes", "x": 474, "y": 472, "w": 146, "h": 8, "dir": "up"}):
			return "L107 hazards[1] spikes must be the spec fields (mirrors)"
		var _pb7: Dictionary = {"kind": "bomb_product", "x": 1008, "y": 440, "w": 32, "h": 44, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 1024, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 736, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 448, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 256, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _pbm7: Dictionary = {"kind": "bomb_product", "x": 240, "y": 440, "w": 32, "h": 44, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 256, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 544, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 832, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 1024, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _found_pb7 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "bomb_product":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(1008, 440, 32, 44) and _d22_deep_eq(_qd, _pb7):
					_found_pb7 = true
				if _qr == Rect2(240, 440, 32, 44) and _d22_deep_eq(_qd, _pbm7):
					_found_pb7 = true
		if not _found_pb7:
			return "L107 bomb_product [1008, 440, 32, 44] must be the spec fields (mirrors)"
		var _pb8: Dictionary = {"kind": "bomb_product", "x": 720, "y": 434, "w": 32, "h": 46, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 1024, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 736, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 448, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 256, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _pbm8: Dictionary = {"kind": "bomb_product", "x": 528, "y": 434, "w": 32, "h": 46, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 256, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 544, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 832, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 1024, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _found_pb8 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "bomb_product":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(720, 434, 32, 46) and _d22_deep_eq(_qd, _pb8):
					_found_pb8 = true
				if _qr == Rect2(528, 434, 32, 46) and _d22_deep_eq(_qd, _pbm8):
					_found_pb8 = true
		if not _found_pb8:
			return "L107 bomb_product [720, 434, 32, 46] must be the spec fields (mirrors)"
		var _pb9: Dictionary = {"kind": "bomb_product", "x": 432, "y": 338, "w": 32, "h": 50, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 1024, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 736, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 448, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 256, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _pbm9: Dictionary = {"kind": "bomb_product", "x": 816, "y": 338, "w": 32, "h": 50, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 256, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 544, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 832, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 1024, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _found_pb9 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "bomb_product":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(432, 338, 32, 50) and _d22_deep_eq(_qd, _pb9):
					_found_pb9 = true
				if _qr == Rect2(816, 338, 32, 50) and _d22_deep_eq(_qd, _pbm9):
					_found_pb9 = true
		if not _found_pb9:
			return "L107 bomb_product [432, 338, 32, 50] must be the spec fields (mirrors)"
		var _pb10: Dictionary = {"kind": "bomb_product", "x": 240, "y": 240, "w": 32, "h": 52, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 1024, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 736, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 448, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 256, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _pbm10: Dictionary = {"kind": "bomb_product", "x": 1008, "y": 240, "w": 32, "h": 52, "one_way": true, "persist_until": "touched_or_reset", "reset_on_death": false, "top_safe": true, "side_lethal": true, "size": [32, 44], "products": [{"wave": "A", "cx": 256, "top_y": 440, "stand": "ledge_bomb"}, {"wave": "C", "cx": 544, "top_y": 434, "stand": "pit_product"}, {"wave": "D", "cx": 832, "top_y": 338, "stand": "step3_product"}, {"wave": "E", "cx": 1024, "top_y": 240, "stand": "step2_product"}], "no_product_cx": [640]}
		var _found_pb10 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "bomb_product":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(240, 240, 32, 52) and _d22_deep_eq(_qd, _pb10):
					_found_pb10 = true
				if _qr == Rect2(1008, 240, 32, 52) and _d22_deep_eq(_qd, _pbm10):
					_found_pb10 = true
		if not _found_pb10:
			return "L107 bomb_product [240, 240, 32, 52] must be the spec fields (mirrors)"
	if lid == "L108":
		var want_solids := [Rect2(0.0, 436.0, 1280.0, 42.0)]
		var want_solids_m := [Rect2(0.0, 436.0, 1280.0, 42.0)]
		if _d22_sorted_rects(solids) != want_solids and _d22_sorted_rects(solids) != want_solids_m:
			return "L108 solids must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1214, 436) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(66, 436):
			return "L108 door must be (1214, 436) (66, 436 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(60, 434) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1220, 434):
			return "L108 spawn must be (60, 434) (1220, 434 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 3:
			return "L108 needs exactly 3 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 0, "y": 0, "w": 1184, "h": 44, "size": [32, 44], "fall_speed_first": 153, "fall_speed_steady": 182, "wave_period": null, "waves": 8, "wave_start_t": [0.7, 3.3, 5.5, 7.6, 13.2, 15.9, 18.0, 20.1], "left_phase": ["cx32", "cx8", "cx8", "cx32", "cx32", "cx8", "cx8", "cx32"], "spawn_cx_per_wave": [[63, 159, 255, 351, 591, 687, 783, 879, 975, 1071, 1167], [15, 111, 207, 303, 399, 495, 591, 831, 927, 1023, 1119], [15, 111, 207, 303, 399, 495, 591, 831, 927, 1023, 1119], [63, 159, 255, 351, 447, 543, 639, 735, 831, 1071, 1167], [63, 159, 255, 351, 591, 687, 783, 879, 975, 1071, 1167], [15, 111, 207, 303, 399, 495, 591, 831, 927, 1023, 1119], [15, 111, 207, 303, 399, 495, 591, 831, 927, 1023, 1119], [63, 159, 255, 351, 447, 543, 639, 735, 831, 1071, 1167]], "gaps_per_wave": [[447, 543], [639, 783], [639, 783], [927, 1023], [447, 543], [639, 783], [639, 783], [927, 1023]], "landing_cx_per_wave": [[63, 159, 255, 351, 591, 687, 783, 879, 975, 1071, 1167], [15, 111, 207, 303, 399, 639, 735, 831, 927, 1023, 1119], [15, 111, 207, 303, 399, 639, 735, 831, 927, 1023, 1119], [63, 159, 255, 351, 447, 543, 639, 735, 831, 1071, 1167], [63, 159, 255, 351, 591, 687, 783, 879, 975, 1071, 1167], [15, 111, 207, 303, 399, 639, 735, 831, 927, 1023, 1119], [15, 111, 207, 303, 399, 639, 735, 831, 927, 1023, 1119], [63, 159, 255, 351, 447, 543, 639, 735, 831, 1071, 1167]], "drift_pair": {"waves": [2, 3, 6, 7], "spawn_cx": [495, 591], "drift_onset_s": 0.9, "drift_onset_cy": 163, "vx": 230, "vy": 175, "drift_duration": 0.63, "land_cx": [639, 735]}, "lethal": true}) and not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 96, "y": 0, "w": 1184, "h": 44, "size": [32, 44], "fall_speed_first": 235.6, "fall_speed_steady": 280.3, "wave_period": null, "waves": 8, "wave_start_t": [0.5, 2.1, 3.6, 4.9, 8.6, 10.3, 11.7, 13.1], "left_phase": ["cx32", "cx8", "cx8", "cx32", "cx32", "cx8", "cx8", "cx32"], "spawn_cx_per_wave": [[113.0, 209.0, 305.0, 401.0, 497.0, 593.0, 689.0, 929.0, 1025.0, 1121.0, 1217.0], [161.0, 257.0, 353.0, 449.0, 689.0, 785.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [161.0, 257.0, 353.0, 449.0, 689.0, 785.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [113.0, 209.0, 449.0, 545.0, 641.0, 737.0, 833.0, 929.0, 1025.0, 1121.0, 1217.0], [113.0, 209.0, 305.0, 401.0, 497.0, 593.0, 689.0, 929.0, 1025.0, 1121.0, 1217.0], [161.0, 257.0, 353.0, 449.0, 689.0, 785.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [161.0, 257.0, 353.0, 449.0, 689.0, 785.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [113.0, 209.0, 449.0, 545.0, 641.0, 737.0, 833.0, 929.0, 1025.0, 1121.0, 1217.0]], "gaps_per_wave": [[737.0, 833.0], [497.0, 641.0], [497.0, 641.0], [257.0, 353.0], [737.0, 833.0], [497.0, 641.0], [497.0, 641.0], [257.0, 353.0]], "landing_cx_per_wave": [[113.0, 209.0, 305.0, 401.0, 497.0, 593.0, 689.0, 929.0, 1025.0, 1121.0, 1217.0], [161.0, 257.0, 353.0, 449.0, 545.0, 641.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [161.0, 257.0, 353.0, 449.0, 545.0, 641.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [113.0, 209.0, 449.0, 545.0, 641.0, 737.0, 833.0, 929.0, 1025.0, 1121.0, 1217.0], [113.0, 209.0, 305.0, 401.0, 497.0, 593.0, 689.0, 929.0, 1025.0, 1121.0, 1217.0], [161.0, 257.0, 353.0, 449.0, 545.0, 641.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [161.0, 257.0, 353.0, 449.0, 545.0, 641.0, 881.0, 977.0, 1073.0, 1169.0, 1265.0], [113.0, 209.0, 449.0, 545.0, 641.0, 737.0, 833.0, 929.0, 1025.0, 1121.0, 1217.0]], "drift_pair": {"waves": [2, 3, 6, 7], "spawn_cx": [689.0, 785.0], "drift_onset_s": 0.6, "drift_onset_cy": 163, "vx": -354.2, "vy": 269.5, "drift_duration": 0.4, "land_cx": [545.0, 641.0]}, "lethal": true}):
			return "L108 hazards[0] bomb_row must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d22_deep_eq(hz1, {"type": "bomb_block", "x": 0, "y": 0, "w": [54, 100], "h": [40, 62], "lifetime": 0.4, "lethal_side": true, "lethal_top": false}) and not _d22_deep_eq(hz1, {"type": "bomb_block", "x": 0, "y": 0, "w": [54, 100], "h": [40, 62], "lifetime": 0.4, "lethal_side": true, "lethal_top": false}):
			return "L108 hazards[1] bomb_block must be the spec fields (mirrors)"
		var hz2: Dictionary = (lv.get("hazards", []) as Array)[2]
		if not _d22_deep_eq(hz2, {"type": "bomb_roller", "x": 148, "y": 392, "w": 1036, "h": 44, "start_t": 22.6, "start_cx": 1168, "roll_start_cx": 1060, "roll_start_t": 23.0, "end_cx": 164, "end_t": 26.0, "speed": 300, "direction": "left", "size": [32, 44], "lethal": true, "origin": "last_wave_bomb"}) and not _d22_deep_eq(hz2, {"type": "bomb_roller", "x": 96, "y": 392, "w": 1036, "h": 44, "start_t": 14.7, "start_cx": 112, "roll_start_cx": 220, "roll_start_t": 15.0, "end_cx": 1116, "end_t": 16.9, "speed": 462.0, "direction": "right", "size": [32, 44], "lethal": true, "origin": "last_wave_bomb"}):
			return "L108 hazards[2] bomb_roller must be the spec fields (mirrors)"
	if lid == "L109":
		var want_solids := [Rect2(40.0, 532.0, 1196.0, 188.0)]
		var want_solids_m := [Rect2(44.0, 532.0, 1196.0, 188.0)]
		if _d22_sorted_rects(solids) != want_solids and _d22_sorted_rects(solids) != want_solids_m:
			return "L109 solids must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(61, 532) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1219, 532):
			return "L109 door must be (61, 532) (1219, 532 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(1212, 530) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(68, 530):
			return "L109 spawn must be (1212, 530) (68, 530 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 2:
			return "L109 needs exactly 2 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 96, "y": 0, "w": 1136, "h": 44, "size": [32, 44], "fall_speed_first": 119, "fall_speed_steady": 120, "wave_period": null, "lower_cx": [256, 352, 448, 544, 640, 880, 976, 1072, 1168], "upper_cx_pattern_x": [112, 208, 304, 400, 640, 736, 832, 928, 1024, 1120, 1216], "upper_cx_pattern_y": [112, 208, 304, 400, 496, 592, 832, 928, 1024, 1120, 1216], "upper_pattern_by_wave": {"4.7": "X", "11.3": "X", "14.4": "Y", "20.3": "X", "28.1": "X", "36.7": "X", "39.8": "Y"}, "lower_start_t": [1.7, 8.3, 17.3, 25.2, 33.7, 43.0], "upper_start_t": [4.7, 11.3, 14.4, 20.3, 28.1, 36.7, 39.8], "alternation": "loose", "finale_cascade_t": 45.5, "cascade_delay_per_bomb": 0.18, "cascade_direction": "left", "cascade_pattern": "unresolved", "lethal": true}) and not _d22_deep_eq(hz0, {"type": "bomb_row", "x": 48, "y": 0, "w": 1136, "h": 44, "size": [32, 44], "fall_speed_first": 183.3, "fall_speed_steady": 184.8, "wave_period": null, "lower_cx": [112.0, 208.0, 304.0, 400.0, 640.0, 736.0, 832.0, 928.0, 1024.0], "upper_cx_pattern_x": [64.0, 160.0, 256.0, 352.0, 448.0, 544.0, 640.0, 880.0, 976.0, 1072.0, 1168.0], "upper_cx_pattern_y": [64.0, 160.0, 256.0, 352.0, 448.0, 688.0, 784.0, 880.0, 976.0, 1072.0, 1168.0], "upper_pattern_by_wave": {"3.1": "X", "7.3": "X", "9.4": "Y", "13.2": "X", "18.3": "X", "23.9": "X", "25.9": "Y"}, "lower_start_t": [1.1, 5.4, 11.2, 16.4, 21.9, 28.0], "upper_start_t": [3.1, 7.3, 9.4, 13.2, 18.3, 23.9, 25.9], "alternation": "loose", "finale_cascade_t": 29.6, "cascade_delay_per_bomb": 0.18, "cascade_direction": "right", "cascade_pattern": "unresolved", "lethal": true}):
			return "L109 hazards[0] bomb_row must be the spec fields (mirrors)"
		var hz1: Dictionary = (lv.get("hazards", []) as Array)[1]
		if not _d22_deep_eq(hz1, {"type": "bomb_block", "x": 0, "y": 0, "w": [54, 100], "h": [40, 62], "lifetime": 0.4, "lethal_side": true, "lethal_top": false}) and not _d22_deep_eq(hz1, {"type": "bomb_block", "x": 0, "y": 0, "w": [54, 100], "h": [40, 62], "lifetime": 0.4, "lethal_side": true, "lethal_top": false}):
			return "L109 hazards[1] bomb_block must be the spec fields (mirrors)"
	if lid == "L110":
		var want_solids := [Rect2(0.0, 0.0, 178.0, 720.0), Rect2(0.0, 532.0, 1280.0, 44.0), Rect2(1096.0, 0.0, 182.0, 720.0)]
		var want_solids_m := [Rect2(0.0, 532.0, 1280.0, 44.0), Rect2(2.0, 0.0, 182.0, 720.0), Rect2(1102.0, 0.0, 178.0, 720.0)]
		if _d22_sorted_rects(solids) != want_solids and _d22_sorted_rects(solids) != want_solids_m:
			return "L110 solids must be the exact shipped rects (mirrors)"
		var want_crumbles := [Rect2(0.0, 48.0, 1280.0, 46.0), Rect2(178.0, 244.0, 866.0, 44.0), Rect2(178.0, 436.0, 866.0, 44.0), Rect2(230.0, 146.0, 866.0, 44.0), Rect2(230.0, 340.0, 866.0, 44.0)]
		var want_crumbles_m := [Rect2(0.0, 48.0, 1280.0, 46.0), Rect2(184.0, 146.0, 866.0, 44.0), Rect2(184.0, 340.0, 866.0, 44.0), Rect2(236.0, 244.0, 866.0, 44.0), Rect2(236.0, 436.0, 866.0, 44.0)]
		if _d22_sorted_rects(crumbles) != want_crumbles and _d22_sorted_rects(crumbles) != want_crumbles_m:
			return "L110 crumbles must be the exact shipped rects (mirrors)"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(158, 532) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(1122, 532):
			return "L110 door must be (158, 532) (1122, 532 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(636, 144) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(644, 144):
			return "L110 spawn must be (636, 144) (644, 144 mirrored)"
		if (lv.get("hazards", []) as Array).size() != 1:
			return "L110 needs exactly 1 hazards"
		var hz0: Dictionary = (lv.get("hazards", []) as Array)[0]
		if not _d22_deep_eq(hz0, {"type": "bomb_single", "x": 511, "y": 0, "w": 500, "h": 44, "events": [{"t": 11.4, "cx": 683, "vy": 103, "vx": -86, "vx_runtime": -86, "lifetime": 1.4}, {"t": 18.1, "cx": 596, "vy": 120, "vx": -24, "vx_runtime": -24, "lifetime": 1.7}, {"t": 24.6, "cx": 747, "vy": 135, "vx": -97, "vx_runtime": -97, "lifetime": 2.2}, {"t": 32.0, "cx": 835, "vy": 180, "vx": -160, "vx_runtime": -144, "lifetime": 2.6}, {"t": 42.9, "cx": 747, "vy": 100, "vx": -27, "vx_runtime": -27, "lifetime": 1.0}, {"t": 48.8, "cx": 527, "vy": 118, "vx": -9, "vx_runtime": -9, "lifetime": 1.7}, {"t": 55.8, "cx": 747, "vy": 135, "vx": -119, "vx_runtime": -119, "lifetime": 2.2}, {"t": 63.5, "cx": 831, "vy": 180, "vx": -79, "vx_runtime": -111, "lifetime": 2.6}, {"t": 68.6, "cx": 995, "vy": 100, "vx": -176, "vx_runtime": -176, "lifetime": 0.9}, {"t": 79.4, "cx": 726, "vy": 100, "vx": -38, "vx_runtime": -38, "lifetime": 1.1}, {"t": 85.3, "cx": 583, "vy": 118, "vx": -32, "vx_runtime": -32, "lifetime": 1.7}, {"t": 92.8, "cx": 724, "vy": 134, "vx": -95, "vx_runtime": -95, "lifetime": 2.2}, {"t": 99.5, "cx": 823, "vy": 181, "vx": 24, "vx_runtime": 24, "lifetime": 2.1}], "size": [32, 44], "landing": "flash_and_vanish", "flash_duration": 0.3, "flash_max_w": 78, "spawn_trigger": "hero_on_bar_k_plus_1"}) and not _d22_deep_eq(hz0, {"type": "bomb_single", "x": 269, "y": 0, "w": 500, "h": 44, "events": [{"t": 7.4, "cx": 597, "vy": 158.6, "vx": 132.4, "vx_runtime": 132.4, "lifetime": 0.9}, {"t": 11.8, "cx": 684, "vy": 184.8, "vx": 37.0, "vx_runtime": 37.0, "lifetime": 1.1}, {"t": 16.0, "cx": 533, "vy": 207.9, "vx": 149.4, "vx_runtime": 149.4, "lifetime": 1.4}, {"t": 20.8, "cx": 445, "vy": 277.2, "vx": 246.4, "vx_runtime": 221.8, "lifetime": 1.7}, {"t": 27.9, "cx": 533, "vy": 154.0, "vx": 41.6, "vx_runtime": 41.6, "lifetime": 0.6}, {"t": 31.7, "cx": 753, "vy": 181.7, "vx": 13.9, "vx_runtime": 13.9, "lifetime": 1.1}, {"t": 36.3, "cx": 533, "vy": 207.9, "vx": 183.3, "vx_runtime": 183.3, "lifetime": 1.4}, {"t": 41.3, "cx": 449, "vy": 277.2, "vx": 121.7, "vx_runtime": 170.9, "lifetime": 1.7}, {"t": 44.6, "cx": 285, "vy": 154.0, "vx": 271.0, "vx_runtime": 271.0, "lifetime": 0.6}, {"t": 51.6, "cx": 554, "vy": 154.0, "vx": 58.5, "vx_runtime": 58.5, "lifetime": 0.7}, {"t": 55.4, "cx": 697, "vy": 181.7, "vx": 49.3, "vx_runtime": 49.3, "lifetime": 1.1}, {"t": 60.3, "cx": 556, "vy": 206.4, "vx": 146.3, "vx_runtime": 146.3, "lifetime": 1.4}, {"t": 64.7, "cx": 457, "vy": 278.7, "vx": -37.0, "vx_runtime": -37.0, "lifetime": 1.4}], "size": [32, 44], "landing": "flash_and_vanish", "flash_duration": 0.3, "flash_max_w": 78, "spawn_trigger": "hero_on_bar_k_plus_1"}):
			return "L110 hazards[0] bomb_single must be the spec fields (mirrors)"
		var _pb0: Dictionary = {"kind": "crumble_bar", "x": 0, "y": 48, "w": 1280, "h": 46, "ceiling_bar": {"timer_start": 4.0, "shrink_duration": 3.0, "gone_at": 7.0, "reset_on_death": true}}
		var _pbm0: Dictionary = {"kind": "crumble_bar", "x": 0, "y": 48, "w": 1280, "h": 46, "ceiling_bar": {"timer_start": 4.0, "shrink_duration": 3.0, "gone_at": 7.0, "reset_on_death": true}}
		var _found_pb0 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "crumble_bar":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(0, 48, 1280, 46) and _d22_deep_eq(_qd, _pb0):
					_found_pb0 = true
				if _qr == Rect2(0, 48, 1280, 46) and _d22_deep_eq(_qd, _pbm0):
					_found_pb0 = true
		if not _found_pb0:
			return "L110 crumble_bar [0, 48, 1280, 46] must be the spec fields (mirrors)"
		var _pb3: Dictionary = {"kind": "crumble_bar", "x": 230, "y": 146, "w": 866, "h": 44, "bar": 1, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _pbm3: Dictionary = {"kind": "crumble_bar", "x": 184, "y": 146, "w": 866, "h": 44, "bar": 1, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _found_pb3 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "crumble_bar":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(230, 146, 866, 44) and _d22_deep_eq(_qd, _pb3):
					_found_pb3 = true
				if _qr == Rect2(184, 146, 866, 44) and _d22_deep_eq(_qd, _pbm3):
					_found_pb3 = true
		if not _found_pb3:
			return "L110 crumble_bar [230, 146, 866, 44] must be the spec fields (mirrors)"
		var _pb4: Dictionary = {"kind": "crumble_bar", "x": 178, "y": 244, "w": 866, "h": 44, "bar": 2, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _pbm4: Dictionary = {"kind": "crumble_bar", "x": 236, "y": 244, "w": 866, "h": 44, "bar": 2, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _found_pb4 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "crumble_bar":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(178, 244, 866, 44) and _d22_deep_eq(_qd, _pb4):
					_found_pb4 = true
				if _qr == Rect2(236, 244, 866, 44) and _d22_deep_eq(_qd, _pbm4):
					_found_pb4 = true
		if not _found_pb4:
			return "L110 crumble_bar [178, 244, 866, 44] must be the spec fields (mirrors)"
		var _pb5: Dictionary = {"kind": "crumble_bar", "x": 230, "y": 340, "w": 866, "h": 44, "bar": 3, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _pbm5: Dictionary = {"kind": "crumble_bar", "x": 184, "y": 146, "w": 866, "h": 44, "bar": 1, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _found_pb5 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "crumble_bar":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(230, 340, 866, 44) and _d22_deep_eq(_qd, _pb5):
					_found_pb5 = true
				if _qr == Rect2(184, 146, 866, 44) and _d22_deep_eq(_qd, _pbm5):
					_found_pb5 = true
		if not _found_pb5:
			return "L110 crumble_bar [230, 340, 866, 44] must be the spec fields (mirrors)"
		var _pb6: Dictionary = {"kind": "crumble_bar", "x": 178, "y": 436, "w": 866, "h": 44, "bar": 4, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _pbm6: Dictionary = {"kind": "crumble_bar", "x": 236, "y": 244, "w": 866, "h": 44, "bar": 2, "crumble_on": "hero_leaves", "leave_to_gone": [6.1, 6.2, 6.8, 3.0], "shrink_duration": [2.4, 2.3, 3.9, 2.1], "remnant_px": 140, "remnant_linger": [3.3, 3.8, 2.9, 1.0], "crumble_from": "both_ends", "crumble_to": "centre", "reset_on_death": true}
		var _found_pb6 := false
		for _q in (lv.get("platforms", []) as Array):
			var _qd: Dictionary = _q
			if str(_qd.get("kind", "")) == "crumble_bar":
				var _qr := Rect2(float(_qd.get("x", -1)), float(_qd.get("y", -1)), float(_qd.get("w", -1)), float(_qd.get("h", -1)))
				if _qr == Rect2(178, 436, 866, 44) and _d22_deep_eq(_qd, _pb6):
					_found_pb6 = true
				if _qr == Rect2(236, 244, 866, 44) and _d22_deep_eq(_qd, _pbm6):
					_found_pb6 = true
		if not _found_pb6:
			return "L110 crumble_bar [178, 436, 866, 44] must be the spec fields (mirrors)"
		var sd: Dictionary = lv.get("sliding_door", {})
		if not _d22_deep_eq(sd, {"rest_centre_x": 254, "slid_centre_x": 158, "base_y": 532, "rest_white": [238, 488, 32, 38], "slid_white": [142, 488, 32, 38], "frame_slid": [136, 478, 44, 54], "frame_rest": [232, 478, 44, 54], "slide_duration": 0.6, "slide_speed": 160, "slide_t": [33.8, 65.3, 101.3], "slide_trigger": "last_bomb_plus_1.8s", "reset_on_death": true}) and not _d22_deep_eq(sd, {"rest_centre_x": 1026, "slid_centre_x": 1122, "base_y": 532, "rest_white": [1010, 488, 32, 38], "slid_white": [1106, 488, 32, 38], "frame_slid": [1100, 478, 44, 54], "frame_rest": [1004, 478, 44, 54], "slide_duration": 0.6, "slide_speed": 160, "slide_t": [22.6, 43.1, 66.5], "slide_trigger": "last_bomb_plus_1.8s", "reset_on_death": true}):
			return "L110 sliding_door must be the spec door (rest 254 -> slid 158, base_y 532, slides at 33.8/65.3/101.3; mirrors 1026/1122, 22.6/43.1/66.5)"
	return ""


static func _validate_d21_fields(lv: Dictionary) -> String:
	var lid := str(lv.get("id", ""))
	if lid not in ["L101", "L102", "L103", "L104", "L105"]:
		return ""
	if int(lv.get("palette", -1)) != 64:
		return "Door 21 levels must use palette 64"
	var solids: Array = []
	var boxes: Array = []
	var discs: Array = []
	var sweeps: Array = []
	var lifts: Array = []
	var panels: Array = []
	var shafts: Array = []
	var visuals: Array = []
	for p in (lv.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var k := str((p as Dictionary).get("kind", ""))
		if k == "solid":
			solids.append(p)
		elif k == "soko_box":
			boxes.append(p)
		elif k == "soko_disc":
			discs.append(p)
		elif k == "soko_sweep":
			sweeps.append(p)
		elif k == "soko_lift":
			lifts.append(p)
		elif k == "reveal_panel":
			panels.append(p)
		elif k == "climb_shaft":
			shafts.append(p)
		elif k == "visual":
			visuals.append(p)
	if lid == "L101":
		var want_sol := [Rect2(272, 142, 736, 48), Rect2(272, 624, 736, 96), Rect2(424, 578, 212, 46), Rect2(636, 528, 284, 48), Rect2(696, 0, 218, 60), Rect2(696, 586, 218, 38), Rect2(704, 382, 216, 48), Rect2(732, 286, 188, 48), Rect2(732, 334, 188, 48), Rect2(816, 190, 104, 48), Rect2(816, 238, 104, 48), Rect2(816, 432, 104, 50), Rect2(816, 480, 104, 48)]
		var want_sol_m := [Rect2(272, 142, 736, 48), Rect2(272, 624, 736, 96), Rect2(360, 190, 104, 48), Rect2(360, 238, 104, 48), Rect2(360, 286, 188, 48), Rect2(360, 334, 188, 48), Rect2(360, 382, 216, 48), Rect2(360, 432, 104, 50), Rect2(360, 480, 104, 48), Rect2(360, 528, 284, 48), Rect2(366, 0, 218, 60), Rect2(366, 586, 218, 38), Rect2(644, 578, 212, 46)]
		if _d21_sorted_rects(solids) != want_sol and _d21_sorted_rects(solids) != want_sol_m:
			return "L101 solids must be the exact shipped rects (mirrors)"
		var want_boxes := [Rect2(424, 578, 44, 46)]
		var want_boxes_m := [Rect2(812, 578, 44, 46)]
		if _d21_sorted_rects(boxes) != want_boxes and _d21_sorted_rects(boxes) != want_boxes_m:
			return "L101 boxes must be the exact shipped rects (mirrors)"
		var want_vis := [Rect2(0, 0, 278, 720), Rect2(276, 146, 434, 334), Rect2(710, 146, 102, 46), Rect2(710, 434, 102, 46), Rect2(804, 290, 100, 46), Rect2(904, 146, 96, 334), Rect2(1000, 0, 280, 720)]  # recheck fix round 1, F-R1-3: wall 276->278; recheck fix round 2, F-SK5: mass E 98->102
		var want_vis_m := [Rect2(0, 0, 280, 720), Rect2(280, 146, 96, 334), Rect2(376, 290, 100, 46), Rect2(468, 146, 102, 46), Rect2(468, 434, 102, 46), Rect2(570, 146, 434, 334), Rect2(1002, 0, 278, 720)]
		if _d21_sorted_rects(visuals) != want_vis and _d21_sorted_rects(visuals) != want_vis_m:
			return "L101 visuals must be the 7 hand-cleaned dark-mass rects (D21-DATA-12, mirrors)"
		if not discs.is_empty() or not sweeps.is_empty() or not lifts.is_empty() or not panels.is_empty() or not shafts.is_empty():
			return "L101 carries no discs/sweeps/lifts/panels/shafts"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(350, 142) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(930, 142):
			return "L101 door must be (350, 142) (930 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(444, 578) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(836, 578):
			return "L101 spawn must be (444, 578) (836 mirrored)"
		var hz: Array = lv.get("hazards", [])
		# Fix round 1 (Verifier F-4 / Skeptic F3): four hazards --
		# two periodic up-spikes (D21-16) + two bottom-saw teeth
		# (D21-21/D21-22; static, no period -- NM forms identical
		# except the mirrored x).
		if hz.size() != 4:
			return "L101 needs exactly four spikes hazards (two periodic up-spikes D21-16 + two bottom-saw teeth D21-21/D21-22)"
		var _periodic: Array = []
		var _teeth: Array = []
		for _h in hz:
			if (_h as Dictionary).has("period"):
				_periodic.append(_h)
			else:
				_teeth.append(_h)
		if _periodic.size() != 2 or _teeth.size() != 2:
			return "L101 needs exactly two periodic spikes + two teeth"
		for _h in _periodic:
			# NM scales period/on_time x0.8 (13.648 / 0.32); accept
			# both forms (the generated check only accepted normal).
			var _ot := float((_h as Dictionary).get("on_time", -1))
			var _per := float((_h as Dictionary).get("period", -1))
			var _ok_timing := (is_equal_approx(_ot, 0.4) and is_equal_approx(_per, 17.06)) or (is_equal_approx(_ot, 0.32) and is_equal_approx(_per, 13.648))
			if str((_h as Dictionary).get("type", "")) != "spikes" or str((_h as Dictionary).get("dir", "")) != "up" or not _ok_timing:
				return "L101 spikes must be up-spikes (on_time 0.4 / NM 0.32, period 17.06 / NM 13.648, D21-16)"
		var _teeth_rects: Array = []
		for _h in _teeth:
			_teeth_rects.append(Rect2(float((_h as Dictionary).get("x", -1)), float((_h as Dictionary).get("y", -1)), float((_h as Dictionary).get("w", -1)), float((_h as Dictionary).get("h", -1))))
		_teeth_rects.sort()
		var _teeth_ok := _teeth_rects == [Rect2(696, 572, 218, 14), Rect2(696, 624, 218, 14)] or _teeth_rects == [Rect2(366, 572, 218, 14), Rect2(366, 624, 218, 14)]
		var _teeth_dirs: Array = []
		for _h in _teeth:
			_teeth_dirs.append(str((_h as Dictionary).get("dir", "")))
		_teeth_dirs.sort()
		if not _teeth_ok or _teeth_dirs != ["down", "up"]:
			return "L101 bottom-saw teeth must be [696, 572, 218, 14] dir-up (D21-21) and [696, 624, 218, 14] dir-down (D21-22) (366 mirrored)"
	if lid == "L102":
		var want_sol := [Rect2(88, 528, 764, 48), Rect2(376, 432, 380, 4), Rect2(520, 142, 236, 48), Rect2(520, 238, 236, 48), Rect2(520, 336, 236, 48), Rect2(616, 624, 236, 96), Rect2(808, 624, 44, 48)]
		var want_sol_m := [Rect2(428, 528, 764, 48), Rect2(428, 624, 44, 48), Rect2(428, 624, 236, 96), Rect2(524, 142, 236, 48), Rect2(524, 238, 236, 48), Rect2(524, 336, 236, 48), Rect2(524, 432, 380, 4)]
		if _d21_sorted_rects(solids) != want_sol and _d21_sorted_rects(solids) != want_sol_m:
			return "L102 solids must be the exact shipped rects (mirrors)"
		var want_discs := [Rect2(100, 480, 48, 48), Rect2(492, 576, 48, 48), Rect2(804, 480, 48, 48)]
		var want_discs_m := [Rect2(428, 480, 48, 48), Rect2(740, 576, 48, 48), Rect2(1132, 480, 48, 48)]
		if _d21_sorted_rects(discs) != want_discs and _d21_sorted_rects(discs) != want_discs_m:
			return "L102 discs must be the exact shipped rects (mirrors)"
		var want_panels := [Rect2(88, 480, 764, 48), Rect2(376, 384, 380, 48), Rect2(520, 96, 93, 48), Rect2(520, 144, 44, 192), Rect2(520, 288, 236, 48), Rect2(712, 194, 44, 238), Rect2(756, 576, 52, 48), Rect2(808, 190, 44, 434)]  # recheck fix round 1: top 96->93, pocket panel ADDED
		var want_panels_m := [Rect2(428, 190, 44, 434), Rect2(428, 480, 764, 48), Rect2(472, 576, 52, 48), Rect2(524, 194, 44, 238), Rect2(524, 288, 236, 48), Rect2(524, 384, 380, 48), Rect2(667, 96, 93, 48), Rect2(716, 144, 44, 192)]
		if _d21_sorted_rects(panels) != want_panels and _d21_sorted_rects(panels) != want_panels_m:
			return "L102 panels must be the exact shipped rects (mirrors)"
		var want_shafts := [Rect2(520, 144, 44, 192), Rect2(712, 194, 44, 238), Rect2(808, 528, 44, 96)]
		var want_shafts_m := [Rect2(428, 528, 44, 96), Rect2(524, 194, 44, 238), Rect2(716, 144, 44, 192)]
		if _d21_sorted_rects(shafts) != want_shafts and _d21_sorted_rects(shafts) != want_shafts_m:
			return "L102 shafts must be the exact shipped rects (mirrors)"
		if visuals.size() != 35:
			return "L102 visuals must be the 28 dark-mass rects (D21-DATA-12) + middle-corridor mass (D21-DATA-19) + 3 seam rects (D21-DATA-23) + 2 pocket dip visuals (D21-DATA-26, recheck fix round 1) + pocket lip (D21-DATA-31, recheck fix round 2)"
		if not boxes.is_empty() or not sweeps.is_empty() or not lifts.is_empty():
			return "L102 carries no boxes/sweeps/lifts"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(686, 142) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(594, 142):
			return "L102 door must be (686, 142) (594 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(684, 624) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(596, 624):
			return "L102 spawn must be (684, 624) (596 mirrored)"
		var hz: Array = lv.get("hazards", [])
		if hz.size() != 1 or str((hz[0] as Dictionary).get("type", "")) != "spikes" or str((hz[0] as Dictionary).get("dir", "")) != "down" or (Rect2(float((hz[0] as Dictionary).get("x", -1)), float((hz[0] as Dictionary).get("y", -1)), float((hz[0] as Dictionary).get("w", -1)), float((hz[0] as Dictionary).get("h", -1))) != Rect2(568, 288, 140, 50) and Rect2(float((hz[0] as Dictionary).get("x", -1)), float((hz[0] as Dictionary).get("y", -1)), float((hz[0] as Dictionary).get("w", -1)), float((hz[0] as Dictionary).get("h", -1))) != Rect2(572, 288, 140, 50)) or str((hz[0] as Dictionary).get("reset", "")) != "never" or not (hz[0] as Dictionary).has("approach_trigger"):
			return "L102 needs exactly one drop-panel spikes hazard [568, 288, 140, 50] dir-down with reset 'never' (D21-20) and an approach_trigger"
		var at: Dictionary = (hz[0] as Dictionary).get("approach_trigger", {})
		var _at_ok := (int(at.get("x", -1)) == 588 and str(at.get("dir", "")) == "left") or (int(at.get("x", -1)) == 692 and str(at.get("dir", "")) == "right")
		if not _at_ok or int(at.get("feet_y_min", -1)) != 330 or int(at.get("feet_y_max", -1)) != 346:
			return "L102 drop-panel approach_trigger must be {x: 588, dir: 'left'} (692 / 'right' mirrored), feet_y_min 330, feet_y_max 346"
	if lid == "L103":
		if solids.size() != 27:
			return "L103 needs exactly 27 solids (8 walk lines + 12 shaft landings + door block + 5 maze-gate plugs + H6 floor; recheck fix round 1, R1-A1: the 2 pillars REMOVED -- D21-DATA-23 WITHDRAWN)"
		var want_boxes := [Rect2(616, 626, 44, 46)]
		var want_boxes_m := [Rect2(620, 626, 44, 46)]
		if _d21_sorted_rects(boxes) != want_boxes and _d21_sorted_rects(boxes) != want_boxes_m:
			return "L103 boxes must be the exact shipped rects (mirrors)"
		var want_sweeps := [Rect2(38, 784, 192, 192), Rect2(182, 736, 192, 192), Rect2(326, 784, 192, 192), Rect2(470, 736, 192, 192), Rect2(614, 784, 192, 192), Rect2(758, 736, 192, 192), Rect2(902, 784, 192, 192), Rect2(1046, 736, 192, 192)]
		var want_sweeps_m := [Rect2(42, 736, 192, 192), Rect2(186, 784, 192, 192), Rect2(330, 736, 192, 192), Rect2(474, 784, 192, 192), Rect2(618, 736, 192, 192), Rect2(762, 784, 192, 192), Rect2(906, 736, 192, 192), Rect2(1050, 784, 192, 192)]
		if _d21_sorted_rects(sweeps) != want_sweeps and _d21_sorted_rects(sweeps) != want_sweeps_m:
			return "L103 sweeps must be the exact shipped rects (mirrors)"
		if visuals.size() != 30:
			return "L103 visuals must be the 30 dark-mass rects (D21-DATA-12)"
		if not discs.is_empty() or not lifts.is_empty() or not panels.is_empty() or not shafts.is_empty():
			return "L103 carries no discs/lifts/panels/shafts"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(638, 94) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(642, 94):
			return "L103 door must be (638, 94) (642 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(636, 626) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(644, 626):
			return "L103 spawn must be (636, 626) (644 mirrored)"
		if not (lv.get("hazards", []) as Array).is_empty():
			return "L103 carries no hazards (D21-9)"
		var mg: Dictionary = lv.get("maze_gate", {})
		if str(mg.get("h4_trigger", "")) != "hero_on_h4_corridor" or str(mg.get("stage2_trigger", "")) != "hero_at_feet_286_in_stage2_shaft" or str(mg.get("off_trigger", "")) != "fade_reset" or float(mg.get("transition_s", -1)) != 0.4:
			return "L103 maze_gate must be the rev. 5 field (h4_trigger / stage2_trigger / off_trigger / transition_s 0.4)"
	if lid == "L104":
		var want_sol := [Rect2(136, 532, 140, 44), Rect2(280, 190, 574, 48), Rect2(324, 286, 864, 48), Rect2(328, 384, 622, 48), Rect2(612, 624, 480, 96)]
		var want_sol_m := [Rect2(92, 286, 864, 48), Rect2(188, 624, 480, 96), Rect2(330, 384, 622, 48), Rect2(426, 190, 574, 48), Rect2(1004, 532, 140, 44)]
		if _d21_sorted_rects(solids) != want_sol and _d21_sorted_rects(solids) != want_sol_m:
			return "L104 solids must be the exact shipped rects (mirrors)"
		if visuals.size() != 43:
			return "L104 visuals must be the 43 rects (D21-DATA-12 + 7 spiral glyphs D21-DATA-15 rewritten + D21-DATA-21 bottom visual mass + D21-DATA-26 offset visuals, recheck fix round 1 + D21-DATA-30 ceiling hole fill, recheck fix round 2 + D21-DATA-37 slit patch [1092,530,4,2], recheck fix round 3 cycle 2)"
		if not boxes.is_empty() or not discs.is_empty() or not sweeps.is_empty() or not lifts.is_empty() or not panels.is_empty() or not shafts.is_empty():
			return "L104 carries no boxes/discs/sweeps/lifts/panels/shafts"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(688, 286) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(592, 286):
			return "L104 door must be (688, 286) (592 mirrored)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(588, 286) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(692, 286):
			return "L104 spawn must be (588, 286) (692 mirrored)"
		var hz: Array = lv.get("hazards", [])
		if hz.size() != 2:
			return "L104 needs exactly two spikes hazards (teeth)"
		var sd: Dictionary = lv.get("sliding_door", {})
		var _sd_ok := (int(sd.get("start_x", -1)) == 670 and is_equal_approx(float(sd.get("slide_speed_px_s", -1)), 15.0) and int(sd.get("slide_dir", 0)) == 1 and is_equal_approx(float(sd.get("start_delay_s", -1)), 5.2)) or (int(sd.get("start_x", -1)) == 574 and is_equal_approx(float(sd.get("slide_speed_px_s", -1)), 23.1) and int(sd.get("slide_dir", 0)) == -1 and is_equal_approx(float(sd.get("start_delay_s", -1)), 3.4))
		if not _sd_ok or bool(sd.get("reset_on_death", true)) != false or str(sd.get("end_stop", "")) != "clamp_at_teeth":
			return "L104 sliding_door must be the D21-7 field (start_x 670 / NM 574, 15 / NM 23.1 px/s, dir +1 / NM -1, delay 5.2 / NM 3.4, no reset, clamp_at_teeth)"
	if lid == "L105":
		var want_sol := []
		var want_sol_m := []
		if _d21_sorted_rects(solids) != want_sol and _d21_sorted_rects(solids) != want_sol_m:
			return "L105 solids must be the exact shipped rects (mirrors)"
		var want_lifts := [Rect2(568, 434, 44, 46)]
		var want_lifts_m := [Rect2(668, 434, 44, 46)]
		if _d21_sorted_rects(lifts) != want_lifts and _d21_sorted_rects(lifts) != want_lifts_m:
			return "L105 lifts must be the exact shipped rects (mirrors)"
		if visuals.size() != 8:
			return "L105 visuals must be the 8 dark-mass rects (D21-DATA-12)"
		if not solids.is_empty() or not boxes.is_empty() or not discs.is_empty() or not sweeps.is_empty() or not panels.is_empty() or not shafts.is_empty():
			return "L105 carries no solids/boxes/discs/sweeps/panels/shafts"
		var dr: Dictionary = lv.get("door", {})
		if Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(830, 526) and Vector2(float(dr.get("x", -1)), float(dr.get("y", -1))) != Vector2(450, 526):
			return "L105 door must be (830, 526) (450 mirrored) (fix round 1, Verifier F-1)"
		var sp: Dictionary = lv.get("spawn", {})
		if Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(588, 434) and Vector2(float(sp.get("x", -1)), float(sp.get("y", -1))) != Vector2(692, 434):
			return "L105 spawn must be (588, 434) (692 mirrored)"
		if not (lv.get("hazards", []) as Array).is_empty():
			return "L105 carries no hazards (D21-12)"
	return ""

# Door 12 D12 (01 Dec 2026): `corridor_close` validation (L058
# only). The bands must be the exact C band rects; the teeth
# record must match the teeth hazards; open gap > closed gap;
# dwell / close times >= 0; reset 'on_respawn'.
static func _validate_corridor_close(lv: Dictionary) -> String:
	var where := "corridor_close"
	if str(lv.get("id", "")) != "L058":
		return "'corridor_close' is scoped to L058 only"
	var cc: Variant = lv.get("corridor_close")
	if typeof(cc) != TYPE_DICTIONARY:
		return where + " must be an object"
	for f in ["ceiling_band", "floor_band"]:
		var b: Variant = (cc as Dictionary).get(f, null)
		if typeof(b) != TYPE_ARRAY or (b as Array).size() != 4:
			return where + ": '" + f + "' must be [x, y, w, h]"
		for v in (b as Array):
			if not _is_num(v):
				return where + ": '" + f + "' entries must be numbers"
	# NOTE: compare as Rect2, not raw arrays -- JSON numbers
	# arrive as float, and Array == is type-strict (a float array
	# != an int-literal array even with identical values).
	var _cb: Array = (cc as Dictionary)["ceiling_band"]
	var _fb: Array = (cc as Dictionary)["floor_band"]
	if Rect2(float(_cb[0]), float(_cb[1]), float(_cb[2]), float(_cb[3])) != Rect2(4, 52, 1272, 62) \
			or Rect2(float(_fb[0]), float(_fb[1]), float(_fb[2]), float(_fb[3])) != Rect2(4, 612, 1272, 108):
		return where + ": bands must be the C ceiling/floor band rects"
	for f in ["open_gap_px", "closed_gap_px", "close_speed_px_s", "open_dwell_s", "close_s"]:
		var e := _req_num(cc, f, where, 0.0, true)
		if e != "":
			return e
		if float((cc as Dictionary)[f]) < 0.0:
			return where + ": '" + f + "' must be >= 0"
	if float((cc as Dictionary)["open_gap_px"]) <= float((cc as Dictionary)["closed_gap_px"]):
		return where + ": 'open_gap_px' must be > 'closed_gap_px'"
	if float((cc as Dictionary)["close_speed_px_s"]) <= 0.0:
		return where + ": 'close_speed_px_s' must be > 0"
	var th: Variant = (cc as Dictionary).get("teeth", null)
	if typeof(th) != TYPE_DICTIONARY:
		return where + ": 'teeth' must be an object"
	if int((th as Dictionary).get("depth", 0)) != 12 or int((th as Dictionary).get("pitch", 0)) != 16:
		return where + ": 'teeth' must be depth 12 / pitch 16"
	if str((th as Dictionary).get("ceiling_dir", "")) != "down" \
			or str((th as Dictionary).get("floor_dir", "")) != "up":
		return where + ": 'teeth' dirs must be down / up"
	if str((cc as Dictionary).get("reset", "")) != "on_respawn":
		return where + ": 'reset' must be 'on_respawn'"
	return ""


# Door 12 D12 (01 Dec 2026): `attempt_timers` validation (L057
# only). Each entry is {at_s >= 0, target in [mid_tab, pillar,
# bottom_square], action in [retract, sink_then_vanish,
# slide_off]}; entries must be in increasing at_s order.
static func _validate_attempt_timers(lv: Dictionary) -> String:
	var where := "attempt_timers"
	if str(lv.get("id", "")) != "L057":
		return "'attempt_timers' is scoped to L057 only"
	var ats: Variant = lv.get("attempt_timers")
	if typeof(ats) != TYPE_ARRAY or (ats as Array).is_empty():
		return where + " must be a non-empty array"
	var prev := -1.0
	for t in (ats as Array):
		if typeof(t) != TYPE_DICTIONARY:
			return where + ": entries must be objects"
		var e := _req_num(t, "at_s", where, 0.0, true)
		if e != "":
			return e
		if float((t as Dictionary)["at_s"]) < 0.0:
			return where + ": 'at_s' must be >= 0"
		if float((t as Dictionary)["at_s"]) <= prev:
			return where + ": 'at_s' values must increase"
		prev = float((t as Dictionary)["at_s"])
		if not ["mid_tab", "pillar", "bottom_square"].has(str((t as Dictionary).get("target", ""))):
			return where + ": unknown target '" + str((t as Dictionary).get("target", "")) + "' (hard error)"
		if not ["retract", "sink_then_vanish", "slide_off"].has(str((t as Dictionary).get("action", ""))):
			return where + ": unknown action '" + str((t as Dictionary).get("action", "")) + "' (hard error)"
	return ""


static func validate_level(lv: Dictionary, index: int, tuning: Dictionary, orientation: String = "normal") -> String:
	for f in ["id", "palette", "spawn", "door", "platforms", "hazards", "template", "variation"]:
		var e := _req(lv, f, "level")
		if e != "":
			return e
	if not (lv["id"] is String) or str(lv["id"]) == "":
		return "id must be a non-empty string"
	var pals: Array = tuning.get("palettes", [])
	if not _is_int_num(lv["palette"]) or int(lv["palette"]) < 0 or int(lv["palette"]) >= pals.size():
		return "palette out of range"
	# Door 8 D8-12 (29 Nov 2026): optional `fall_gravity` (px/s^2) --
	# the door-wide fall gravity for D08 levels only (1700..2200,
	# shipped value 1950). Absent = frozen gravity (3110). Scoped
	# to L036-L040 by id: any other level carrying it fails, so
	# D01-D07 behaviour cannot change by data accident. Mirrors
	# tools/check_levels.py (fall_gravity is data-only there; the
	# checker graph envelope is unchanged because the jump RISE is
	# unaffected).
	if lv.has("fall_gravity"):
		if str(lv.get("id", "")) not in ["L036", "L037", "L038", "L039", "L040"]:
			return "'fall_gravity' is scoped to L036-L040 only"
		if not _is_num(lv["fall_gravity"]) or float(lv["fall_gravity"]) < 1700.0 or float(lv["fall_gravity"]) > 2200.0:
			return "'fall_gravity' must be a number in 1700..2200"
	# Door 10 (30 Nov 2026): optional `door_motion` -- the door
	# itself moves (flee / train / slide / roam). Scoped to
	# L046-L050 by id: any other level carrying it fails, so
	# D01-D09 behaviour cannot change by data accident. Mirrors
	# tools/check_levels.py _check_door_motion -- the two must
	# never drift.
	if lv.has("door_motion"):
		var e_dm := _validate_door_motion(lv)
		if e_dm != "":
			return e_dm
	# Door 12 D12 (01 Dec 2026): optional `flap` (L056-L060 only,
	# like `fall_gravity` on L036-L040), `corridor_close` (L058
	# only) and `attempt_timers` (L057 only). Scoped by id: any
	# other level carrying one fails. Mirrors
	# tools/check_levels.py -- the two must never drift.
	if lv.has("flap"):
		var e_fl := _validate_flap(lv)
		if e_fl != "":
			return e_fl
	# Door 13 D13 (01 Dec 2026): optional `gravity_flip`
	# (L061-L065 only, like `flap` on L056-L060). Scoped by id: any
	# other level carrying it fails. Mirrors
	# tools/check_levels.py -- the two must never drift.
	if lv.has("gravity_flip"):
		var e_gf := _validate_gravity_flip(lv)
		if e_gf != "":
			return e_gf
	# Door 15 D15-2 (02 Dec 2026): optional `door_slide`
	# (L071 only). Scoped by id: any other level carrying it
	# fails. Mirrors tools/check_levels.py -- the two must never
	# drift.
	if lv.has("door_slide"):
		var e_ds := _validate_door_slide(lv)
		if e_ds != "":
			return e_ds
	# Door 16 D16-10 (02 Dec 2026): the D16 level fields
	# (invert_palette / pit / launch_zone / vertical_wrap /
	# reveal / underbar_hang / door_teleport / sweep /
	# jump_velocity). Mirrors tools/check_levels.py
	# _check_d16_fields -- the two must never drift.
	var e_d16 := _validate_d16_fields(lv)
	if e_d16 != "":
		return e_d16
	# Door 17 D17-1 (03 Dec 2026): the Ball Mission composition
	# (palette 60 + per-stage ball / thinning / spike counts).
	# Mirrors tools/check_levels.py _check_d17_fields -- the two
	# must never drift.
	var e_d17 := _validate_d17_fields(lv)
	if e_d17 != "":
		return e_d17
	# Door 18 D18-1 (03 Dec 2026): the Crates Mission composition
	# (palette 61 + per-stage crate / slab / spike / saw counts).
	# Mirrors tools/check_levels.py _check_d18_fields -- the two
	# must never drift.
	var e_d18 := _validate_d18_fields(lv)
	if e_d18 != "":
		return e_d18
	# Door 19 D19 (04 Dec 2026): the Push B Mission composition
	# (palette 62 + per-stage lift / popup / rise_slide / pit_fill
	# / spike counts + exact shipped values). Mirrors
	# tools/check_levels.py _check_d19_fields -- the two must
	# never drift.
	var e_d19 := _validate_d19_fields(lv)
	if e_d19 != "":
		return e_d19
	# Door 20 D20 (05 Dec 2026): the Levers Mission composition
	# (palette 63 + per-stage lever / solid / visual counts +
	# exact shipped values). Mirrors tools/check_levels.py
	# _check_d20_fields -- the two must never drift.
	var e_d20 := _validate_d20_fields(lv)
	if e_d20 != "":
		return e_d20
	# Door 21 D21 (06 Dec 2026): the Soko Mission composition
	# (palette 64 + per-stage Soko / solid / visual counts +
	# exact shipped values). Mirrors tools/check_levels.py
	# _check_d21_fields -- the two must never drift.
	var e_d21 := _validate_d21_fields(lv)
	if e_d21 != "":
		return e_d21
	# Door 22 D22 (09 Dec 2026): the Bomb Mission composition
	# (palette 65 + per-level bomb / product / bar / crumble
	# / sliding-door exact shipped values). Mirrors
	# tools/check_levels.py _check_d22_fields -- the two must
	# never drift.
	var e_d22 := _validate_d22_fields(lv)
	if e_d22 != "":
		return e_d22
	# Door 23 D23 (10 Dec 2026): the Bullets Mission composition
	# (palette 66 + per-level bullet / pad / dash-row / gate /
	# mirror_state exact shipped values). Mirrors
	# tools/check_levels.py _check_d23_fields -- the two must
	# never drift.
	var e_d23 := _validate_d23_fields(lv)
	if e_d23 != "":
		return e_d23
	# Door 24 D24 (10 Dec 2026): the Jumping Mission composition
	# (palette 67 + variable_jump + exact shipped rects + ceiling
	# / band fields). Mirrors tools/check_levels.py
	# _check_d24_fields -- the two must never drift.
	var e_d24 := _validate_d24_fields(lv)
	if e_d24 != "":
		return e_d24
	# Door 25 D25 (11 Dec 2026): the Updown Mission composition
	# (palette 68 + exact shipped rects + new-kind fields).
	# Mirrors tools/check_levels.py _check_d25_fields -- the two
	# must never drift.
	var e_d25 := _validate_d25_fields(lv)
	if e_d25 != "":
		return e_d25
	# Door 26 D26 (11 Dec 2026): the Invert Mission composition
	# (palette 69 + invert + exact shipped rects + new-kind fields).
	# Mirrors tools/check_levels.py _check_d26_fields -- the two
	# must never drift.
	var e_d26 := _validate_d26_fields(lv)
	if e_d26 != "":
		return e_d26
	# Door 27 D27 (12 Dec 2026): the Rhythm Mission composition
	# (palette 70 + jump/run exception + exact shipped rects +
	# new-kind fields). Mirrors tools/check_levels.py
	# _check_d27_fields -- the two must never drift.
	var e_d27 := _validate_d27_fields(lv)
	if e_d27 != "":
		return e_d27
	# Door 28 (12 Dec 2026): jetpack / phase_room scope +
	# composition. Mirrors tools/check_levels.py -- never drift.
	if lv.has("jetpack") and str(lv.get("id", "")) not in D28_LEVEL_IDS and str(lv.get("id", "")) != "L149":
		return "'jetpack' is scoped to L136-L140 + L149 only (hard error)"
	if lv.has("phase_room") and str(lv.get("id", "")) != "L140":
		return "'phase_room' is scoped to L140 only (hard error)"
	if str(lv.get("template", "")) == "jetpack" \
			and str(lv.get("id", "")) not in D28_LEVEL_IDS:
		return "template 'jetpack' is scoped to L136-L140 only"
	var e_d28 := _validate_d28_fields(lv, orientation)
	if e_d28 != "":
		return e_d28
	# Door 29 (14 Dec 2026): sharp_carrier / sharp_* scope +
	# composition. Mirrors tools/check_levels.py -- never drift.
	if str(lv.get("template", "")) == "sharp" \
			and str(lv.get("id", "")) not in D29_LEVEL_IDS:
		return "template 'sharp' is scoped to L141-L145 only"
	if str(lv.get("id", "")) not in D29_LEVEL_IDS:
		for h in lv.get("hazards", []):
			if typeof(h) == TYPE_DICTIONARY and str(h.get("type", "")) == "sharp_carrier":
				return "'sharp_carrier' is scoped to L141-L145 only (hard error)"
		for p in lv.get("platforms", []):
			if typeof(p) == TYPE_DICTIONARY:
				for k in p.keys():
					if str(k).begins_with("sharp_"):
						return "sharp_* platform fields are scoped to L141-L145 only (hard error)"
	var e_d29 := _validate_d29_fields(lv, orientation)
	if e_d29 != "":
		return e_d29
	# Door 30 (15 Dec 2026): escape_carrier / escape_* scope +
	# composition. Mirrors tools/check_levels.py -- never drift.
	if str(lv.get("template", "")) == "escape" \
			and str(lv.get("id", "")) not in D30_LEVEL_IDS:
		return "template 'escape' is scoped to L146-L150 only"
	if str(lv.get("id", "")) not in D30_LEVEL_IDS:
		for h in lv.get("hazards", []):
			if typeof(h) == TYPE_DICTIONARY and str(h.get("type", "")) == "escape_carrier":
				return "'escape_carrier' is scoped to L146-L150 only (hard error)"
		for p in lv.get("platforms", []):
			if typeof(p) == TYPE_DICTIONARY:
				for k in p.keys():
					if str(k).begins_with("escape_"):
						return "escape_* platform fields are scoped to L146-L150 only (hard error)"
	var e_d30 := _validate_d30_fields(lv, orientation)
	if e_d30 != "":
		return e_d30
	# Door 31 (15 Dec 2026): startup_carrier scope +
	# composition. Mirrors tools/check_levels.py.
	if str(lv.get("template", "")) == "startup" \
			and str(lv.get("id", "")) not in D31_LEVEL_IDS:
		return "template 'startup' is scoped to L151-L155 only"
	if str(lv.get("id", "")) not in D31_LEVEL_IDS:
		for h in lv.get("hazards", []):
			if typeof(h) == TYPE_DICTIONARY and str(h.get("type", "")) == "startup_carrier":
				return "'startup_carrier' is scoped to L151-L155 only (hard error)"
	var e_d31 := _validate_d31_fields(lv, orientation)
	if e_d31 != "":
		return e_d31
	# Door 32/33: keyrun/keyloc scope D32-7/8/9/10, D33-7..11.
	# Mirrors tools/check_levels.py.
	if str(lv.get("template", "")) == "keyrun" \
			and str(lv.get("id", "")) not in D32_LEVEL_IDS:
		return "template 'keyrun' is scoped to L156-L160 only"
	if str(lv.get("template", "")) == "keyloc" \
			and str(lv.get("id", "")) not in D33_LEVEL_IDS:
		return "template 'keyloc' is scoped to L161-L165 only"
	if str(lv.get("id", "")) not in ["L160", "L165"]:
		for h in lv.get("hazards", []):
			if typeof(h) == TYPE_DICTIONARY and str(h.get("type", "")) == "keyrun_saw":
				return "'keyrun_saw' is scoped to L160+L165 only (hard error)"
	for p in lv.get("platforms", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var amend: Array = []
		for f in ["latch", "arm", "reentry", "collision"]:
			if p.has(f):
				amend.append(f)
		if typeof(p.get("trigger")) == TYPE_DICTIONARY and (p["trigger"] as Dictionary).has("feet_y"):
			amend.append("trigger.feet_y")
		if not amend.is_empty() and str(lv.get("id", "")) not in ["L156", "L160", "L161", "L165"]:
			return "proximity_slide amendment fields scoped to L156/L160/L161/L165 only (D32-10/D33-10 hard error)"
		if not amend.is_empty() and str(lv.get("id", "")) in ["L156", "L161"]:
			for f in amend:
				if f not in ["latch", "collision"]:
					return "tab amendment field invalid (D32-10)"
		if not amend.is_empty() and str(lv.get("id", "")) in ["L160", "L165"]:
			for f in amend:
				if f not in ["latch", "arm", "reentry", "trigger.feet_y"]:
					return "segment amendment field invalid (D32-10)"
	var e_d32 := _validate_d32_fields(lv, orientation)
	if e_d32 != "":
		return e_d32
	var e_d33 := _validate_d33_fields(lv, orientation)
	if e_d33 != "":
		return e_d33
	# Door 24 D24: variable_jump is a D24-only field (any level
	# carrying it outside L116-L120 is a data error).
	if lv.has("variable_jump") and str(lv.get("id", "")) not in D24_LEVEL_IDS:
		return "variable_jump is Door 24 only"
	if lv.has("corridor_close"):
		var e_cc := _validate_corridor_close(lv)
		if e_cc != "":
			return e_cc
	if lv.has("attempt_timers"):
		var e_at := _validate_attempt_timers(lv)
		if e_at != "":
			return e_at
	for key in ["template", "variation"]:
		if not (lv[key] is String) or str(lv[key]) == "":
			return key + " must be a non-empty string"
	for key in ["spawn", "door"]:
		var pt: Variant = lv[key]
		if typeof(pt) != TYPE_DICTIONARY or not _is_num(pt.get("x")) or not _is_num(pt.get("y")):
			return key + " must be {x, y} numbers"
	if typeof(lv["platforms"]) != TYPE_ARRAY or (lv["platforms"] as Array).is_empty():
		return "platforms must be a non-empty array"
	if typeof(lv["hazards"]) != TYPE_ARRAY:
		return "hazards must be an array"
	if (lv["hazards"] as Array).is_empty() and index >= 3 \
			and not _no_hazard_kind_exception(lv) \
			and str(lv.get("id", "")) not in D27_NO_HAZARD_LEVELS \
			and not (str(lv.get("id", "")) == "L140" \
				and typeof(lv.get("phase_room", null)) == TYPE_DICTIONARY):
		return "hazards may be empty only for the first 3 teaching levels"
	# `decorations` is optional (missing = []); when present it must
	# be an array of {x, y, w, h} rects with an OPTIONAL `shape`
	# ("rect" | "cloud" | "tree" | "hill" | "palm", default "rect").
	# Unknown shape = hard error (Gate Amendment B5(i)). Bounds,
	# attachment and overlap are rule 10, harness-only
	# (tools/check_levels.py) — the runtime never warns on them.
	if lv.has("decorations"):
		var decos: Variant = lv["decorations"]
		if typeof(decos) != TYPE_ARRAY:
			return "decorations must be an array"
		var di := 0
		for d in decos:
			var dwhere := "decorations[%d]" % di
			if typeof(d) != TYPE_DICTIONARY:
				return dwhere + " is not an object"
			for f in ["x", "y", "w", "h"]:
				var de := _req_num(d, f, dwhere, 0.0, false)
				if de != "":
					return de
			if d.has("shape"):
				var shp := str(d["shape"])
				if not ["rect", "cloud", "tree", "hill", "palm"].has(shp):
					return dwhere + ": unknown shape '" + shp + "' (hard error)"
			di += 1
	# Lane U1 (M1): `coins` is optional (missing = []): each entry
	# must be {x, y} numbers inside the viewport — unknown entry shape
	# is a hard error. Rule 8 keep-out (drawn extent y >= 90),
	# hazard/spawn/door overlap and reachability are harness-only,
	# enforced by tools/check_levels.py (same split as decorations).
	if lv.has("coins"):
		var coins: Variant = lv["coins"]
		if typeof(coins) != TYPE_ARRAY:
			return "coins must be an array"
		var vp2: Dictionary = tuning.get("viewport", {"width": 1280, "height": 720})
		var w2 := float(vp2.get("width", 1280))
		var h2 := float(vp2.get("height", 720))
		var ci := 0
		for c in coins:
			if typeof(c) != TYPE_DICTIONARY or not _is_num(c.get("x")) or not _is_num(c.get("y")):
				return "coins[%d] must be {x, y} numbers" % ci
			if float(c["x"]) < 0.0 or float(c["x"]) > w2 or float(c["y"]) < 0.0 or float(c["y"]) > h2:
				return "coins[%d] outside viewport bounds" % ci
			# R-6 (Door-4 recheck-fix, 27 Nov 2026): optional per-coin
			# `trigger_x` (hero-centre x at onset, 0..1280) — the coin
			# stays hidden until the hero approaches. Reachability is
			# still evaluated at the coin's position (harness-only).
			if c.has("trigger_x"):
				if not _is_num(c["trigger_x"]) or float(c["trigger_x"]) < 0.0 \
						or float(c["trigger_x"]) > 1280.0:
					return "coins[%d] 'trigger_x' must be a number in 0..1280" % ci
			ci += 1
	# R-1 (Door-4 recheck-fix, 27 Nov 2026): optional `win_sweep` — the
	# decorative win-sweep coin column. Scoped to L020 ONLY; any other
	# level carrying it fails. Shape validated here; the motion itself
	# is runtime-only (level_builder.gd WinSweep) and harness-ignored.
	if lv.has("win_sweep"):
		if str(lv.get("id", "")) not in ["L020", "L157", "L162"]:
			return "'win_sweep' is scoped to L020 + L157 + L162 only"
		var ws: Variant = lv["win_sweep"]
		if typeof(ws) != TYPE_DICTIONARY:
			return "win_sweep must be an object"
		for f in ["trigger_x", "start_x", "speed", "accel", "y0", "spacing"]:
			var ews := _req_num(ws, f, "win_sweep", 0.0, false)
			if ews != "":
				return ews
		if float(ws["trigger_x"]) < 0.0 or float(ws["trigger_x"]) > 1280.0:
			return "win_sweep: 'trigger_x' outside 0..1280"
		if float(ws["start_x"]) < -100.0 or float(ws["start_x"]) > 1380.0:
			return "win_sweep: 'start_x' outside -100..1280"
		if float(ws["speed"]) < -1000.0 or float(ws["speed"]) > 1000.0 \
				or float(ws["accel"]) < -500.0 or float(ws["accel"]) > 500.0:
			return "win_sweep: 'speed'/'accel' out of range"
		if float(ws["y0"]) < 0.0 or float(ws["y0"]) > 720.0 \
				or float(ws["spacing"]) <= 0.0 or float(ws["spacing"]) > 200.0:
			return "win_sweep: 'y0'/'spacing' out of range"
		if not _is_int_num(ws.get("count")) or int(ws["count"]) < 1 \
				or int(ws["count"]) > 12:
			return "win_sweep: 'count' must be an integer 1..12"
	# Lane U4 (M2): `keys` is optional (missing = []): each entry
	# must be {x, y} numbers inside the viewport — unknown entry shape
	# is a hard error. Rule 8 keep-out (drawn extent y >= 90),
	# hazard/spawn/door overlap and reachability are harness-only,
	# enforced by tools/check_levels.py (same split as coins).
	# Fix cycle 2 (skeptic MED-1): KEY_PINS exact-pins all 12
	# chapter spots + the 9 door-local keys -- a pinned level
	# must carry exactly one key, {x, y} only, at the pinned
	# centre (both orientations: `keys` is not mirrored); any
	# other level must carry none (missing/[] ok); and in normal
	# orientation no key rect (28x28) may overlap a `solid`
	# platform (key_cover / proximity_slide / visual exempt).
	var key_lid := str(lv.get("id", ""))
	var keys: Variant = lv.get("keys", [])
	if typeof(keys) != TYPE_ARRAY:
		return "keys must be an array"
	if KEY_PINS.has(key_lid):
		var pin: Array = KEY_PINS[key_lid]
		var pin_ok: bool = keys.size() == 1 \
			and typeof(keys[0]) == TYPE_DICTIONARY \
			and keys[0].size() == 2 \
			and _is_num(keys[0].get("x")) \
			and _is_num(keys[0].get("y")) \
			and float(keys[0]["x"]) == float(pin[0]) \
			and float(keys[0]["y"]) == float(pin[1])
		if not pin_ok:
			return "key: %s must carry exactly one key at the pinned centre (%s,%s) (chapter/door-local key pin)" % [key_lid, pin[0], pin[1]]
	elif not keys.is_empty():
		return "key: %s is not a chapter/door-local key level; keys are scoped to the 21 pinned levels" % key_lid
	var vp3: Dictionary = tuning.get("viewport", {"width": 1280, "height": 720})
	var w3 := float(vp3.get("width", 1280))
	var h3 := float(vp3.get("height", 720))
	var ki := 0
	for k in keys:
		if typeof(k) != TYPE_DICTIONARY or not _is_num(k.get("x")) or not _is_num(k.get("y")):
			return "keys[%d] must be {x, y} numbers" % ki
		if float(k["x"]) < 0.0 or float(k["x"]) > w3 or float(k["y"]) < 0.0 or float(k["y"]) > h3:
			return "keys[%d] outside viewport bounds" % ki
		if orientation == "normal":
			var kr := Rect2(float(k["x"]) - 14.0, float(k["y"]) - 14.0, 28.0, 28.0)
			var plats: Variant = lv.get("platforms", [])
			if typeof(plats) == TYPE_ARRAY:
				var pj := 0
				for p in plats:
					if typeof(p) == TYPE_DICTIONARY \
							and str(p.get("kind", "")) == "solid" \
							and _is_num(p.get("x")) and _is_num(p.get("y")) \
							and _is_num(p.get("w")) and _is_num(p.get("h")) \
							and kr.intersects(Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"]))):
						return "key: keys[%d] overlaps solid platforms[%d]" % [ki, pj]
					pj += 1
		ki += 1
	var i := 0
	for p in lv["platforms"]:
		var e := _validate_platform(p, i, tuning, lv)
		if e != "":
			return e
		i += 1
	i = 0
	for h in lv["hazards"]:
		var e2 := _validate_hazard(h, i, lv)
		if e2 != "":
			return e2
		i += 1
	return _validate_geometry(lv, tuning)


# Door 16 D16-10 (02 Dec 2026): `lv` is passed so the D16
# kind branches can scope by level id (piston -> L077,
# gap_filler / elevator / sweeper / static -> L078), mirroring
# tools/check_levels.py _check_platform -- the two must never
# drift.
static func _validate_platform(p: Variant, i: int, _tuning: Dictionary, lv: Dictionary) -> String:
	var where := "platforms[%d]" % i
	if typeof(p) != TYPE_DICTIONARY:
		return where + " is not an object"
	for f in ["x", "y", "w", "h", "kind"]:
		var e := _req(p, f, where)
		if e != "":
			return e
	var kind := str(p["kind"])
	if not PLATFORM_KINDS.has(kind):
		return "%s: unknown kind '%s' (hard error)" % [where, kind]
	# Door 28: new kinds scoped; pocket_rect solid L137/L140 only.
	if kind == "descending_pillar" and str(lv.get("id", "")) != "L137":
		return where + ": 'descending_pillar' scoped to L137 only (hard error)"
	if kind == "tab_square" and str(lv.get("id", "")) != "L139":
		return where + ": 'tab_square' scoped to L139 only (hard error)"
	if kind == "key_cover" and str(lv.get("id", "")) not in ["L157", "L158", "L159", "L162", "L163", "L164"]:
		return where + ": 'key_cover' scoped to L157-L159 + L162-L164 only (hard error)"
	if kind in ["spawn_block", "grille"] and str(lv.get("id", "")) != "L137":
		return where + ": '" + kind + "' scoped to L137 only (hard error)"
	if p.has("pocket_rect"):
		if kind != "solid" or str(lv.get("id", "")) not in ["L137", "L140"]:
			return where + ": 'pocket_rect' scoped to solid L137/L140 (hard error)"
		var pr: Variant = p["pocket_rect"]
		if typeof(pr) != TYPE_ARRAY or (pr as Array).size() != 4:
			return where + ": 'pocket_rect' must be [x, y, w, h]"
		for v in pr:
			if not _is_num(v):
				return where + ": 'pocket_rect' must be [x, y, w, h]"
		if _is_num(p.get("x", null)) and _is_num(p.get("y", null)) \
				and _is_num(p.get("w", null)) and _is_num(p.get("h", null)):
			if float(pr[0]) < float(p["x"]) or float(pr[1]) < float(p["y"]) \
					or float(pr[0]) + float(pr[2]) > float(p["x"]) + float(p["w"]) \
					or float(pr[1]) + float(pr[3]) > float(p["y"]) + float(p["h"]) \
					or float(pr[2]) <= 0.0 or float(pr[3]) <= 0.0:
				return where + ": 'pocket_rect' must lie inside platform rect" 
	for f in ["x", "y", "w", "h"]:
		var e2 := _req_num(p, f, where, 0.0, false)
		if e2 != "":
			return e2
	# Fix 1 (audit-built-levels, 25 Nov 2026), moved ABOVE the
	# kind-specific branches by fix cycle 2 (25 Nov 2026): optional
	# `shade` ("#RRGGBB") — a contrasting fill for a `moving`
	# platform only. This check MUST run before the kind branches:
	# the `falling`/`tilting` and `moving` branches return early,
	# so a shade check placed after the chain is dead code for
	# exactly the kind on which a shade is legal (Skeptic re-check:
	# bad hex/format on a moving platform loaded clean). A typo
	# must hard-error here, never silently draw plat_col (a
	# silently-ignored shade re-creates the invisible-step defect).
	if p.has("shade"):
		# Door 24 D24 (10 Dec 2026): `shade` is legal on `moving`
		# AND on `visual` (the blue L116 shafts, L117/L118
		# notches and L119 bar are shaded visuals). Mirrors
		# tools/check_levels.py _validate_platform.
		if kind != "moving" and kind != "visual":
			return where + ": 'shade' on non-moving/non-visual kind '" + kind + "' (hard error)"
		var sh = p["shade"]
		if not (sh is String) or (sh as String).length() != 7 \
				or not (sh as String).begins_with("#"):
			return where + ": 'shade' must be '#RRGGBB'"
		for ci in range(1, 7):
			if not "0123456789abcdefABCDEF".contains((sh as String).substr(ci, 1)):
				return where + ": 'shade' must be '#RRGGBB'"
	# F-2 (Door-9 corrections, 29 Nov 2026), placed with the `shade`
	# check above the kind branches (same positional reason):
	# optional `serrated_top` (bool) — a draw-only sawtooth on a
	# `solid` floor's top edge (L044 floor, DESIGN-SPEC §1 Stage D
	# / §8: non-lethal, not a hazard). A typo must hard-error here,
	# never silently draw a flat floor.
	if p.has("serrated_top"):
		if kind != "solid":
			return where + ": 'serrated_top' on non-solid kind '" + kind + "' (hard error)"
		if not (p["serrated_top"] is bool):
			return where + ": 'serrated_top' must be a bool (hard error)"
	# R2-5 (Door-9 recheck fix 2, 29 Nov 2026), placed with the
	# `serrated_top` check above the kind branches (same positional
	# reason): optional `draw_hanging` (Array of [x, y, w, h]
	# level-coord rects) — draw-only hanging detail on a `solid`
	# platform's underside (L045 pocket serrations + shaft drip,
	# DESIGN-SPEC §1 Stage E / §8, D9-35: non-lethal, not a
	# hazard). A typo must hard-error here, never silently draw a
	# flat underside. Mirrors tools/check_levels.py
	# _validate_platform — the two must never drift.
	if p.has("draw_hanging"):
		if kind != "solid":
			return where + ": 'draw_hanging' on non-solid kind '" + kind + "' (hard error)"
		var dh: Variant = p["draw_hanging"]
		if typeof(dh) != TYPE_ARRAY:
			return where + ": 'draw_hanging' must be a list of [x, y, w, h] (hard error)"
		for r in (dh as Array):
			if typeof(r) != TYPE_ARRAY or (r as Array).size() != 4:
				return where + ": 'draw_hanging' entries must be [x, y, w, h] (hard error)"
			for rv in (r as Array):
				if not (rv is float or rv is int):
					return where + ": 'draw_hanging' entries must be numbers (hard error)"
			if float(r[0]) < 0.0 or float(r[1]) < 0.0 or float(r[2]) <= 0.0 or float(r[3]) <= 0.0 or float(r[0]) + float(r[2]) > 1280.0 or float(r[1]) + float(r[3]) > 720.0:
				return where + ": 'draw_hanging' outside 0..1280 / 0..720 or non-positive size (hard error)"
	# Door 26 recheck fix round 1 (11 Dec 2026, F8/F5, D26-14),
	# placed with the `draw_hanging` check above the kind
	# branches (same positional reason): optional `draw_poly`
	# (Array of [x, y] level-coord points, solid|visual only)
	# — the node draws that polygon INSTEAD of its rect fill
	# (L128 long bar's cut corner, pill1's tapered bump).
	# Draw-only: collision is the rect. Every point must lie
	# inside the platform's rect (inclusive) and the polygon
	# area must be >= 50% of the rect area. Mirrors
	# tools/check_levels.py _validate_platform — the two must
	# never drift.
	if p.has("draw_poly"):
		if kind != "solid" and kind != "visual":
			return where + ": 'draw_poly' on non-solid/visual kind '" + kind + "' (hard error)"
		var dp: Variant = p["draw_poly"]
		if typeof(dp) != TYPE_ARRAY or (dp as Array).size() < 3:
			return where + ": 'draw_poly' must be >= 3 [x, y] points (hard error)"
		var dp_area := 0.0
		for pt in (dp as Array):
			if typeof(pt) != TYPE_ARRAY or (pt as Array).size() != 2:
				return where + ": 'draw_poly' entries must be [x, y] (hard error)"
			for pv in (pt as Array):
				if not (pv is float or pv is int):
					return where + ": 'draw_poly' entries must be numbers (hard error)"
			if float(pt[0]) < float(p["x"]) or float(pt[0]) > float(p["x"]) + float(p["w"]) or float(pt[1]) < float(p["y"]) or float(pt[1]) > float(p["y"]) + float(p["h"]):
				return where + ": 'draw_poly' point outside the platform rect (hard error)"
		for di in range((dp as Array).size()):
			var a1: Array = (dp as Array)[di]
			var a2: Array = (dp as Array)[(di + 1) % (dp as Array).size()]
			dp_area += float(a1[0]) * float(a2[1]) - float(a2[0]) * float(a1[1])
		if absf(dp_area) * 0.5 < 0.5 * float(p["w"]) * float(p["h"]):
			return where + ": 'draw_poly' polygon area < 50% of the rect area (hard error)"
	# Door 26 recheck fix round 1 (11 Dec 2026, S1, D26-13),
	# placed with the checks above the kind branches (same
	# positional reason): optional `pillar_motion` (Dictionary,
	# solid only) — the L130 pillars slide (p1 latch home<->slid,
	# p2 out-and-back excursion). The data rect IS the home rect,
	# so home_x must equal the platform's x and the checker
	# applies its geometry rules to the home rect. Mirrors
	# tools/check_levels.py _validate_platform — the two must
	# never drift.
	if p.has("pillar_motion"):
		if kind != "solid":
			return where + ": 'pillar_motion' on non-solid kind '" + kind + "' (hard error)"
		var pm: Variant = p["pillar_motion"]
		if typeof(pm) != TYPE_DICTIONARY:
			return where + ": 'pillar_motion' must be an object (hard error)"
		var pmk := str((pm as Dictionary).get("kind", ""))
		if pmk != "latch" and pmk != "excursion":
			return where + ": 'pillar_motion.kind' must be latch|excursion (hard error)"
		for f in ["home_x", "slid_x", "speed_px_s"]:
			if not _is_num((pm as Dictionary).get(f)):
				return where + ": 'pillar_motion." + f + "' must be a number (hard error)"
		if float((pm as Dictionary).get("home_x")) != float(p["x"]):
			return where + ": 'pillar_motion.home_x' must equal the platform x (the data rect is the home rect) (hard error)"
		if float((pm as Dictionary).get("slid_x")) < 0.0 or float((pm as Dictionary).get("slid_x")) > 1280.0 - float(p["w"]):
			return where + ": 'pillar_motion.slid_x' outside 0..1280-w (hard error)"
		if float((pm as Dictionary).get("speed_px_s")) <= 0.0:
			return where + ": 'pillar_motion.speed_px_s' must be > 0 (hard error)"
		if pmk == "latch":
			if not _is_num((pm as Dictionary).get("trigger_cx")) or float((pm as Dictionary).get("trigger_cx")) < 0.0 or float((pm as Dictionary).get("trigger_cx")) > 1280.0:
				return where + ": 'pillar_motion.trigger_cx' must be 0..1280 (hard error)"
		if pmk == "excursion":
			for f2 in ["trigger_feet_y", "trigger_cx_halfwidth", "dwell_s"]:
				if not _is_num((pm as Dictionary).get(f2)):
					return where + ": 'pillar_motion." + f2 + "' must be a number (hard error)"
			if float((pm as Dictionary).get("trigger_feet_y")) < 0.0 or float((pm as Dictionary).get("trigger_feet_y")) > 720.0 or float((pm as Dictionary).get("trigger_cx_halfwidth")) <= 0.0 or float((pm as Dictionary).get("dwell_s")) < 0.0:
				return where + ": 'pillar_motion' excursion trigger/dwell out of range (hard error)"
	# D11-RUNG-1 (fix round 1, 30 Nov 2026), placed with the
	# `shade`/`serrated_top` checks above the kind branches (same
	# positional reason): optional `one_way` (bool) — a jump-through
	# platform (hero passes up through it from below, lands on it
	# from above). Only `solid` may carry it (the L054 ladder rungs),
	# plus `soko_disc` under Door 21 D21-DATA-20.
	# A typo must hard-error here, never silently build a solid rung.
	if p.has("one_way"):
		if kind != "solid" and kind != "soko_disc" and kind != "bomb_product" and kind != "dash_row":
			return where + ": 'one_way' on non-solid kind '" + kind + "' (hard error)"
		if not (p["one_way"] is bool):
			return where + ": 'one_way' must be a bool (hard error)"
	# Door 13 fix1 (01 Dec 2026), placed with the `shade` /
	# `one_way` checks above the kind branches (same positional
	# reason): optional `vanish_on_flip` (object) — an episodic
	# solid that fades out in place fade_delay_s after a
	# floor->ceiling flip-up at/after the trigger x, and snaps
	# back on level restart (L061 notch2 only, recheck F-1).
	# {trigger: {kind: hero_cx_ge|hero_cx_le, x 0..1280},
	# fade_delay_s > 0, fade_s > 0}. A typo must hard-error
	# here, never silently ship a static notch. Mirrors
	# tools/check_levels.py _validate_platform -- the two must
	# never drift.
	if p.has("vanish_on_flip"):
		if kind != "solid":
			return where + ": 'vanish_on_flip' on non-solid kind '" + kind + "' (hard error)"
		var vf: Variant = p["vanish_on_flip"]
		if typeof(vf) != TYPE_DICTIONARY:
			return where + ": 'vanish_on_flip' must be an object"
		var vtrg: Variant = (vf as Dictionary).get("trigger", null)
		if typeof(vtrg) != TYPE_DICTIONARY:
			return where + ": 'vanish_on_flip.trigger' must be an object"
		if not ["hero_cx_ge", "hero_cx_le"].has(str((vtrg as Dictionary).get("kind", ""))):
			return where + ": unknown vanish trigger kind '" + str((vtrg as Dictionary).get("kind", "")) + "' (hard error)"
		if not _is_num((vtrg as Dictionary).get("x")) or float((vtrg as Dictionary).get("x")) < 0.0 \
				or float((vtrg as Dictionary).get("x")) > 1280.0:
			return where + ": 'vanish_on_flip.trigger.x' must be a number in 0..1280"
		if not _is_num((vf as Dictionary).get("fade_delay_s")) or float((vf as Dictionary).get("fade_delay_s")) <= 0.0:
			return where + ": 'vanish_on_flip.fade_delay_s' must be a number > 0"
		if not _is_num((vf as Dictionary).get("fade_s")) or float((vf as Dictionary).get("fade_s")) <= 0.0:
			return where + ": 'vanish_on_flip.fade_s' must be a number > 0"
	# Door 12 D12 (01 Dec 2026), placed with the `shade` checks
	# above the kind branches (same positional reason):
	# `proximity_slide` (L060 only) -- a solid block that slides by
	# (dx, dy) while its hero-position trigger holds and snaps back
	# when it releases. `trigger` is an object {kind in
	# [hero_cx_le, hero_cx_ge], x 0..1280}; travel_s > 0, return_s
	# >= 0; dx/dy numbers; reset 'on_respawn'. The left trigger is
	# a PLACEHOLDER (§8 #17 counterexample) and the right-top
	# trigger a HYPOTHESIS (§8 #26) -- validated as data, never
	# trusted as measured. Mirrors tools/check_levels.py
	# _validate_platform -- the two must never drift.
	if kind == "proximity_slide":
		for f in ["dx", "dy"]:
			var e_ps := _req_num(p, f, where, 0.0, false)
			if e_ps != "":
				return e_ps
		var e_tr := _req_num(p, "travel_s", where, 0.0, true)
		if e_tr != "":
			return e_tr
		if float(p["travel_s"]) <= 0.0:
			return where + ": 'travel_s' must be > 0"
		var e_rt2 := _req_num(p, "return_s", where, 0.0, true)
		if e_rt2 != "":
			return e_rt2
		if float(p["return_s"]) < 0.0:
			return where + ": 'return_s' must be >= 0"
		var trg: Variant = p.get("trigger", null)
		if typeof(trg) != TYPE_DICTIONARY:
			return where + ": proximity_slide needs 'trigger' (object)"
		if not ["hero_cx_le", "hero_cx_ge"].has(str((trg as Dictionary).get("kind", ""))):
			return where + ": unknown trigger kind '" + str((trg as Dictionary).get("kind", "")) + "' (hard error)"
		if not _is_num((trg as Dictionary).get("x")) or float((trg as Dictionary).get("x")) < 0.0 \
				or float((trg as Dictionary).get("x")) > 1280.0:
			return where + ": 'trigger.x' must be a number in 0..1280"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": proximity_slide needs reset 'on_respawn'"
	# Door 12 D12 (01 Dec 2026): optional `tab` (draw-only solid
	# extension on the B squares, L057 only) -- {full: [x, y, w, h],
	# half: [x, y, w, h], side: "left"}. The `half` rect is the
	# unmodelled mid-way state (§8 #27); the runtime draws `full`
	# until the mid tab retracts. A typo must hard-error here,
	# never silently draw no tab.
	if p.has("tab"):
		if kind != "solid":
			return where + ": 'tab' on non-solid kind '" + kind + "' (hard error)"
		var tb: Variant = p["tab"]
		if typeof(tb) != TYPE_DICTIONARY:
			return where + ": 'tab' must be an object"
		for f in ["full", "half"]:
			var tr: Variant = (tb as Dictionary).get(f, null)
			if typeof(tr) != TYPE_ARRAY or (tr as Array).size() != 4:
				return where + ": 'tab." + f + "' must be [x, y, w, h]"
			for rv in (tr as Array):
				if not (rv is float or rv is int):
					return where + ": 'tab." + f + "' entries must be numbers"
			if float(tr[0]) < 0.0 or float(tr[1]) < 0.0 or float(tr[2]) <= 0.0 or float(tr[3]) <= 0.0 \
					or float(tr[0]) + float(tr[2]) > 1280.0 or float(tr[1]) + float(tr[3]) > 720.0:
				return where + ": 'tab." + f + "' outside 0..1280 / 0..720 or non-positive size"
		if str((tb as Dictionary).get("side", "")) != "left":
			return where + ": 'tab.side' must be 'left' (hard error)"
	# Fix 3 (audit-built-levels, 25 Nov 2026), moved ABOVE the
	# kind-specific branches (Skeptic re-check 2): the `anim` and
	# `sweep_dir` checks MUST run before the kind branches — the
	# `falling`/`tilting` and `moving` branches return early, so
	# checks placed after the chain are dead code for exactly
	# those kinds (same positional hole the shade check had in
	# cycle 2; a misplaced `anim`/`sweep_dir` loaded clean).
	# Animation fields are display-only: only `visual` may carry
	# `anim` (schema v5, Door 1 Option B). A colliding kind must
	# never animate.
	if p.has("anim"):
		if kind != "visual":
			return where + ": 'anim' on non-visual kind '" + kind + "' (hard error)"
		var anim := str(p["anim"])
		if not ["extend", "pop", "slide", "collapse"].has(anim):
			return where + ": unknown anim '" + anim + "' (hard error)"
		# D7-D2 (Door-6 recheck-fix pass 2): a clock-driven slide
		# (L028 bridge — `slide_period` present) has NO hero trigger;
		# it extends/retracts on C's clock. `trigger_x` is required
		# for every other anim (the trigger is the onset), and the
		# slide-clock fields are validated here: period > 0, phase in
		# [0, period), hold >= 0, and phase + extend + hold + retract
		# must fit inside the period (extend = retract =
		# |dx|/anim_rate). `slide_solid` (bool) gives the visual
		# slide its collision shape.
		if p.has("slide_solid") and not (p["slide_solid"] is bool):
			return where + ": 'slide_solid' must be a bool (hard error)"
		# D7-D2 FIX (recheck-fix pass 3): `slide_anchor` (bool) reads
		# the slide phase from the stretch platform's frozen clock
		# (elapsed - rise_wait_accum) instead of the wall clock —
		# clock-driven slide only (anim slide + slide_period).
		if p.has("slide_anchor") and not (p["slide_anchor"] is bool):
			return where + ": 'slide_anchor' must be a bool (hard error)"
		if p.has("slide_anchor") and not (anim == "slide" and p.has("slide_period")):
			return where + ": 'slide_anchor' needs anim 'slide' + 'slide_period' (hard error)"
		if anim == "slide" and p.has("slide_period"):
			for f in ["slide_period", "slide_phase", "slide_hold"]:
				var es := _req_num(p, f, where, 0.0, true)
				if es != "":
					return es
			if float(p["slide_period"]) <= 0.0:
				return where + ": 'slide_period' must be > 0"
			if float(p["slide_phase"]) < 0.0 or float(p["slide_phase"]) >= float(p["slide_period"]):
				return where + ": 'slide_phase' must be in [0, slide_period)"
			if float(p["slide_hold"]) < 0.0:
				return where + ": 'slide_hold' must be >= 0"
			if p.has("trigger_x"):
				return where + ": clock-driven slide must not carry 'trigger_x' (hard error)"
		else:
			var e7 := _req_num(p, "trigger_x", where, 0.0, false)
			if e7 != "":
				return e7
			if float(p["trigger_x"]) < 0.0 or float(p["trigger_x"]) > 1280.0:
				return where + ": 'trigger_x' outside 0..1280"
		if anim == "extend" or anim == "slide":
			var e8 := _req_num(p, "anim_rate", where, 0.0, true)
			if e8 != "":
				return e8
		if anim == "extend":
			if p.has("anim_extent"):
				var e9 := _req_num(p, "anim_extent", where, 0.0, true)
				if e9 != "":
					return e9
		if anim == "slide":
			var e10 := _req_num(p, "dx", where, 0.0, false)
			if e10 != "":
				return e10
			if float(p["dx"]) == 0.0:
				return where + ": slide 'dx' must be non-zero"
			if p.has("slide_period"):
				var ext := absf(float(p["dx"])) / float(p["anim_rate"])
				if float(p["slide_phase"]) + 2.0 * ext + float(p["slide_hold"]) > float(p["slide_period"]) + 0.001:
					return where + ": slide_phase + extend + slide_hold + retract must fit inside slide_period"
		if anim == "collapse":
			var e11 := _req_num(p, "sweep_speed", where, 0.0, true)
			if e11 != "":
				return e11
	# C1 fix (Option-B §14): `sweep_dir` is the runtime mirror flag,
	# set only by TTNightmare.apply() (never in shipped files).
	# Optional; +1 (default, sweep/trigger left-to-right) or -1
	# (mirrored, right-to-left). Allowed only where a direction
	# exists: `collapsing`, or `visual`+`anim`, or `spring` (Door 7:
	# the appear trigger fires right-to-left and the shared E-rack
	# slides left instead of right in nightmare). Transformed dicts
	# are validated normally (game.gd:197), so this rule is
	# load-bearing for nightmare play. `sweep_dir` is NOT `dx`/`dy`,
	# so the `collapsing` must-not-carry rule in the kind chain
	# below is unaffected.
	if p.has("sweep_dir"):
		# Door 25 D25 (11 Dec 2026): `sweep_dir` is legal on the
		# L121 `moving` bar segment -- it fires on a LEFTWARD
		# crossing of trigger_x 700 (sweep_dir -1); nightmare
		# negates it (the generic moving branch in nightmare.gd
		# does NOT negate sweep_dir -- see edit_nightmare_d25.py).
		# Scoped to that exact rect only, normal + mirror forms.
		var _d25_sweep := kind == "moving" and str(lv.get("id", "")) == "L121" and (Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(614, 96, 48, 46) or Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(618, 96, 48, 46))
		if kind != "collapsing" and not (kind == "visual" and p.has("anim")) and kind != "spring" and not _d25_sweep:
			return where + ": 'sweep_dir' on kind '" + kind + "' (only collapsing / visual+anim / spring / L121 moving)"
		if not _is_num(p["sweep_dir"]) or absf(float(p["sweep_dir"])) != 1.0:
			return where + ": 'sweep_dir' must be +1 or -1"
	# R-5 (Door-4 recheck-fix, 27 Nov 2026), placed ABOVE the
	# kind-specific branches: optional `sink_rate` (px/s) — a
	# per-platform falling speed; default 160 everywhere else. This
	# check MUST run before the kind branches: the `falling`/`tilting`
	# branch returns early with only the stand_time check, so a
	# sink_rate check placed after the chain is dead code for exactly
	# the kinds on which sink_rate is legal (same positional hole the
	# shade/anim checks had before fix cycles 2/3). Range 160..800,
	# falling/tilting only; L018's dropping floor sets 600.
	# D14: `sink_rate` is ALSO legal on `moving` + `sink_on_board`
	# (the E staircase / pillar 2 sink at 150 px/s, below the
	# falling/tilting floor of 160 -- its minimum is > 0, enforced
	# in the oneway sink block below).
	# Door 18 D18-1 (03 Dec 2026): `sink_rate` is ALSO legal on
	# `rise_slab` (the L089 slabs sink at 12 px/s) -- its exact
	# value is validated in the rise_slab branch below (shape-only
	# here: 12 shipped, 18.46 mirrored).
	# Door 18 D18-11 (03 Dec 2026): the L086 P2 falling platform
	# sinks at 30 px/s (46.15 mirrored) -- below the 160 floor;
	# the exemption is scoped to that exact rect only, in either
	# form. The range is NOT lowered globally. Mirrors
	# tools/check_levels.py _check_platform -- the two must never
	# drift.
	if p.has("sink_rate"):
		if kind != "falling" and kind != "tilting" and kind != "rise_slab" \
				and not (kind == "moving" and bool(p.get("sink_on_board", false))):
			return where + ": 'sink_rate' on non-falling kind '" + kind + "' (hard error)"
		var d18_p2 := str(lv.get("id", "")) == "L086" and (Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(566, 336, 288, 46) or Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(426, 336, 288, 46))
		var sr_min := 0.0 if (kind == "moving" and bool(p.get("sink_on_board", false))) or kind == "rise_slab" or d18_p2 else 160.0
		var e_sr := _req_num(p, "sink_rate", where, sr_min, true)
		if e_sr != "":
			return e_sr
		if d18_p2 and absf(float(p["sink_rate"]) - 30.0) > 0.01 and absf(float(p["sink_rate"]) - 30.0 / 0.65) > 0.01:
			return where + ": L086 P2 'sink_rate' must be 30 (46.15 mirrored)"
		if float(p["sink_rate"]) > 800.0:
			return where + ": 'sink_rate' must be <= 800"
	# Door 18 D18-DATA-7 (03 Dec 2026), placed ABOVE the
	# kind-specific branches (same positional reason as
	# sink_rate): optional `sink_stop_y` (px) -- a falling
	# platform stops sinking at this top y (the L086 P2 stops at
	# y376, 6 px above the playfield bottom). Falling only,
	# scoped to the exact L086 P2 rect in either form. Mirrors
	# tools/check_levels.py _check_platform -- the two must never
	# drift.
	if p.has("sink_stop_y"):
		if kind != "falling":
			return where + ": 'sink_stop_y' on non-falling kind '" + kind + "' (hard error)"
		var d18_ss := str(lv.get("id", "")) == "L086" and (Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(566, 336, 288, 46) or Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(426, 336, 288, 46))
		if not d18_ss:
			return where + ": 'sink_stop_y' is scoped to the L086 P2 rect only"
		var e_ss := _req_num(p, "sink_stop_y", where, 0.0, false)
		if e_ss != "":
			return e_ss
		if absf(float(p["sink_stop_y"]) - 376.0) > 0.01:
			return where + ": L086 P2 'sink_stop_y' must be 376"
	# Door 13 D13-3 (01 Dec 2026), placed ABOVE the kind-specific
	# branches (same positional reason as sink_rate): optional
	# `trigger_above_px` (px) -- a falling platform that fires on
	# APPROACH (hero falling toward it, feet within this distance
	# above the top, centre-x over the span) instead of on standing.
	# Falling only. When present, `stand_time` may be 0.0 (the
	# platform never stands -- it fires on approach and falls with
	# frozen gravity, no respawn until reset); without it the
	# FALL_MIN_STAND floor (0.45) applies as before. Mirrors
	# tools/check_levels.py _check_platform -- the two must never
	# drift.
	if p.has("trigger_above_px"):
		if kind != "falling":
			return where + ": 'trigger_above_px' on non-falling kind '" + kind + "' (hard error)"
		var e_ta := _req_num(p, "trigger_above_px", where, 0.0, true)
		if e_ta != "":
			return e_ta
		if float(p["trigger_above_px"]) < 0.0:
			return where + ": 'trigger_above_px' must be >= 0"
	# D7-D1 (Door 6, 28 Nov 2026), placed ABOVE the kind-specific
	# branches: optional one-way `move_mode` on `moving` only. This
	# check MUST run before the kind branches: the `moving` branch
	# returns early with only the dx/dy/period checks, so a
	# move_mode check placed after the chain is dead code for
	# exactly the kind on which it is legal (same positional hole
	# the shade/anim/sink_rate checks had before their fix cycles).
	# Rules: `move_mode` must be "oneway" or "conveyor"; the four
	# duration fields (`rest_a`, `travel`, `rest_b`, `return`,
	# seconds) are required with "oneway", all >= 0, `travel` > 0,
	# and their sum MUST equal `period` (tolerance 0.001 s);
	# duration fields without `move_mode` are a hard error (a sine
	# mover carries no rests). D7-D2 (pass 2): "conveyor" (L027 —
	# five movers, shared latched direction, wrap at lo/hi) takes
	# the conveyor_* fields instead of the durations, and
	# `return_mode` gains "sink" (visible retract, needs
	# `return_sink` 0 < sink < return); `start_delay` (>= 0, oneway
	# + conveyor) freezes the mover at rest after load;
	# `first_rest_a` + `first_period` (oneway only) stretch only
	# the first cycle. `carry_snap` IS in this block's trigger list
	# (cycle 3, S7 residual): the GDScript validator must catch it on a
	# non-moving kind exactly as the Python checker does -- before this
	# the GDScript side silently passed it. `first_period` is ALSO a
	# dashed field (E steps) — it is deliberately NOT in this block's
	# trigger list
	# (a dashed platform carrying it must not trip the moving-only
	# rule); the dashed branch validates it, and a sine mover
	# carrying it is caught by the standalone check below.
	if p.has("move_mode") or p.has("rest_a") or p.has("travel") or p.has("rest_b") or p.has("return") \
			or p.has("move_profile") or p.has("steps") or p.has("return_mode") or p.has("shed") \
			or p.has("conveyor_speed") or p.has("conveyor_lo") or p.has("conveyor_hi") \
			or p.has("conveyor_dir") or p.has("conveyor_reverse_cx") or p.has("conveyor_start_delay") \
			or p.has("start_delay") or p.has("return_sink") or p.has("return_sink_end") \
			or p.has("first_rest_a") \
			or p.has("rise_on_board") or p.has("rise_delay") or p.has("rise_mode") \
			or p.has("sink_on_board") or p.has("sink_max") or p.has("sink_group") \
			or p.has("carry_snap"):
		if kind != "moving":
			return where + ": 'move_mode'/'rest_a'/'travel'/'rest_b'/'return'/'move_profile'/'steps'/'return_mode'/'shed'/'conveyor_*'/'start_delay'/'return_sink'/'first_rest_a'/'rise_*'/'sink_*'/'carry_snap' on non-moving kind '" + kind + "' (hard error)"
		if not p.has("move_mode"):
			return where + ": one-way duration fields without 'move_mode' (hard error)"
		var mm := str(p["move_mode"])
		if mm == "conveyor":
			for f in ["conveyor_speed", "conveyor_lo", "conveyor_hi", "conveyor_reverse_cx"]:
				var e_c := _req_num(p, f, where, 0.0, false)
				if e_c != "":
					return e_c
			if float(p["conveyor_speed"]) <= 0.0:
				return where + ": 'conveyor_speed' must be > 0"
			if float(p["conveyor_hi"]) <= float(p["conveyor_lo"]):
				return where + ": 'conveyor_hi' must be > 'conveyor_lo'"
			if not (float(p["conveyor_dir"]) == 1.0 or float(p["conveyor_dir"]) == -1.0):
				return where + ": 'conveyor_dir' must be +1 or -1"
			if float(p["conveyor_reverse_cx"]) < float(p["conveyor_lo"]) or float(p["conveyor_reverse_cx"]) > float(p["conveyor_hi"]):
				return where + ": 'conveyor_reverse_cx' must be inside [conveyor_lo, conveyor_hi]"
			if p.has("conveyor_start_delay"):
				var e_sd := _req_num(p, "conveyor_start_delay", where, 0.0, true)
				if e_sd != "":
					return e_sd
			for f in ["rest_a", "travel", "rest_b", "return", "move_profile", "steps", "return_mode", "shed", "first_rest_a", "first_period", "return_sink", "rise_on_board", "rise_delay", "rise_mode"]:
				if p.has(f):
					return where + ": '" + f + "' must not be on a conveyor mover (hard error)"
			if float(p.get("dx", 0.0)) != 0.0 or float(p.get("dy", 0.0)) != 0.0:
				return where + ": conveyor mover 'dx'/'dy' must be 0"
			if absf(float(p.get("period", 0.0)) - (float(p["conveyor_hi"]) - float(p["conveyor_lo"])) / float(p["conveyor_speed"])) > 0.05:
				return where + ": conveyor 'period' must equal (conveyor_hi-conveyor_lo)/conveyor_speed"
		elif mm == "oneway":
			for f in ["rest_a", "travel", "rest_b", "return"]:
				var e_m := _req_num(p, f, where, 0.0, true)
				if e_m != "":
					return e_m
			if float(p["travel"]) <= 0.0:
				return where + ": 'travel' must be > 0"
			var dur_sum := float(p["rest_a"]) + float(p["travel"]) + float(p["rest_b"]) + float(p["return"])
			if absf(dur_sum - float(p.get("period", 0.0))) > 0.001:
				return where + ": one-way durations rest_a+travel+rest_b+return must equal 'period'"
			if p.has("start_delay"):
				var e_s := _req_num(p, "start_delay", where, 0.0, true)
				if e_s != "":
					return e_s
			if p.has("first_rest_a") or p.has("first_period"):
				if not (p.has("first_rest_a") and p.has("first_period")):
					return where + ": 'first_rest_a' and 'first_period' must come together (hard error)"
				var e_f1 := _req_num(p, "first_rest_a", where, 0.0, true)
				if e_f1 != "":
					return e_f1
				var e_f2 := _req_num(p, "first_period", where, 0.0, true)
				if e_f2 != "":
					return e_f2
				if float(p["first_period"]) <= float(p.get("period", 0.0)):
					return where + ": 'first_period' must be > 'period'"
				if float(p["first_rest_a"]) <= 0.0:
					return where + ": 'first_rest_a' must be > 0"
				if float(p["first_period"]) - float(p["first_rest_a"]) - float(p["travel"]) - float(p["return"]) <= 0.0:
					return where + ": first-cycle rest_b' (first_period-first_rest_a-travel-return) must be > 0"
			# D7-D2 FIX (recheck-fix pass 3): hero-triggered rise
			# (oneway only). `rise_on_board` (bool) + `rise_delay`
			# (0.05..2.0 s) + `rise_mode` ("stretch" | "fixed") come
			# together; a mode without the flag (or vice versa) is a
			# hard error. "stretch" freezes the phase clock at the
			# bottom rest, so it forbids first_period/first_rest_a/
			# start_delay (two freeze mechanisms would fight, and
			# the frozen clock has no first cycle to stretch).
			# "fixed" keeps the phase clock running and needs
			# return == 0.0 (the return IS the phase wrap). Both
			# modes forbid start_delay (the trigger IS the freeze).
			if p.has("rise_on_board") or p.has("rise_delay") or p.has("rise_mode"):
				if not (p.has("rise_on_board") and p.has("rise_delay") and p.has("rise_mode")):
					return where + ": 'rise_on_board'/'rise_delay'/'rise_mode' must come together (hard error)"
				if not (p["rise_on_board"] is bool):
					return where + ": 'rise_on_board' must be a bool (hard error)"
				var e_rd := _req_num(p, "rise_delay", where, 0.0, true)
				if e_rd != "":
					return e_rd
				if float(p["rise_delay"]) < 0.05 or float(p["rise_delay"]) > 2.0:
					return where + ": 'rise_delay' must be in [0.05, 2.0]"
				if not (str(p["rise_mode"]) == "stretch" or str(p["rise_mode"]) == "fixed"):
					return where + ": unknown rise_mode '" + str(p["rise_mode"]) + "' (hard error)"
				if p.has("start_delay"):
					return where + ": 'rise_on_board' forbids 'start_delay' (hard error)"
				if str(p["rise_mode"]) == "stretch":
					if p.has("first_rest_a") or p.has("first_period"):
						return where + ": rise_mode 'stretch' forbids 'first_rest_a'/'first_period' (hard error)"
				else:
					if float(p["return"]) != 0.0:
						return where + ": rise_mode 'fixed' needs 'return' == 0.0 (hard error)"
			# D14 (Door 14, 01 Dec 2026): sink-on-board (oneway
			# only). `sink_on_board` (bool) + `sink_rate` (> 0) +
			# `sink_max` (> 0) come together; `sink_group` (string,
			# optional) links the staircase blocks into one shared
			# sink state. The oneway durations are NOMINAL for a
			# sink platform (dx/dy are 0 -- the sink drives the
			# motion, not the clock), but they must still sum to
			# `period` (enforced above). `return` must be 0.0 (the
			# sink resets by instant teleport up).
			if p.has("sink_on_board") or p.has("sink_max") or p.has("sink_group"):
				if not (p.has("sink_on_board") and p.has("sink_rate") and p.has("sink_max")):
					return where + ": 'sink_on_board'/'sink_rate'/'sink_max' must come together (hard error)"
				if not (p["sink_on_board"] is bool):
					return where + ": 'sink_on_board' must be a bool (hard error)"
				if not bool(p["sink_on_board"]):
					return where + ": 'sink_on_board' must be true (hard error)"
				var e_skr := _req_num(p, "sink_rate", where, 0.0, true)
				if e_skr != "":
					return e_skr
				if float(p["sink_rate"]) <= 0.0:
					return where + ": 'sink_rate' must be > 0"
				var e_skm := _req_num(p, "sink_max", where, 0.0, true)
				if e_skm != "":
					return e_skm
				if float(p["sink_max"]) <= 0.0:
					return where + ": 'sink_max' must be > 0"
				if p.has("sink_group") and not (p["sink_group"] is String):
					return where + ": 'sink_group' must be a string (hard error)"
				if float(p["return"]) != 0.0:
					return where + ": 'sink_on_board' needs 'return' == 0.0 (hard error)"
		else:
			return where + ": unknown move_mode '" + mm + "' (hard error)"
		# R-5/R-6/R-1 (Door-6 recheck-fix pass 1, 28 Nov 2026):
		# one-way options. `move_profile` "linear" (default) or
		# "stepped" (needs integer `steps` 2..12); `return_mode`
		# "slide" (default), "hide" (full retract) or "sink" (D7-D2:
		# visible retract, needs `return_sink` in (0, return));
		# `shed` bool (3x48 shedding, one-way movers only).
		if p.has("move_profile") and not (str(p["move_profile"]) == "linear" or str(p["move_profile"]) == "stepped"):
			return where + ": unknown move_profile '" + str(p["move_profile"]) + "' (hard error)"
		if str(p.get("move_profile", "linear")) == "stepped":
			if not p.has("steps"):
				return where + ": 'move_profile' stepped needs 'steps' (hard error)"
			if not (p["steps"] is int or p["steps"] is float) or int(p["steps"]) != float(p["steps"]):
				return where + ": 'steps' must be an integer (hard error)"
			if int(p["steps"]) < 2 or int(p["steps"]) > 12:
				return where + ": 'steps' must be 2..12 (hard error)"
		elif p.has("steps"):
			return where + ": 'steps' without 'move_profile' stepped (hard error)"
		# D14 fix round (cycle 2, S7; relaxed cycle 1, rev. 3.5):
		# `carry_snap` (bool) is valid on a oneway platform with
		# move_profile stepped OR linear -- the per-tick snap in
		# _oneway_step is profile-agnostic (it bounds the rider's
		# feet to the top every tick, whatever the profile), and
		# it is the LOAD-BEARER for a rising oneway: the engine's
		# floor carry alone moves a rider at ~50 px/s on a 90 px/s
		# linear rise (measured L070 E lift, cycle 1), so the
		# rider falls behind and drops off without the snap. A
		# typo setting it on a sine/conveyor platform is a hard
		# error, not a silent no-op.
		if p.has("carry_snap"):
			if not (p["carry_snap"] is bool):
				return where + ": 'carry_snap' must be a bool (hard error)"
			if str(p.get("move_profile", "linear")) != "stepped" and str(p.get("move_profile", "linear")) != "linear":
				return where + ": 'carry_snap' needs 'move_profile' stepped or linear (hard error)"
		if p.has("return_mode") and not (str(p["return_mode"]) == "slide" or str(p["return_mode"]) == "hide" or str(p["return_mode"]) == "sink"):
			return where + ": unknown return_mode '" + str(p["return_mode"]) + "' (hard error)"
		if str(p.get("return_mode", "slide")) == "sink":
			if not p.has("return_sink"):
				return where + ": 'return_mode' sink needs 'return_sink' (hard error)"
			var e_rs := _req_num(p, "return_sink", where, 0.0, true)
			if e_rs != "":
				return e_rs
			if float(p["return_sink"]) <= 0.0 or float(p["return_sink"]) >= float(p["return"]):
				return where + ": 'return_sink' must be in (0, return)"
			# D-28-3 (Door-6 recheck-fix pass 4): optional
			# `return_sink_end` (f at the end of the visible sink,
			# held hidden for the rest of the return leg), in
			# [-1.0, 0.0]; default -0.1 (old behaviour). L028 C sets
			# -0.567 (top 340 -> ~716).
			if p.has("return_sink_end"):
				var e_rse := _req_num(p, "return_sink_end", where, -1.0, true)
				if e_rse != "":
					return e_rse
				if float(p["return_sink_end"]) < -1.0 or float(p["return_sink_end"]) > 0.0:
					return where + ": 'return_sink_end' must be in [-1.0, 0.0]"
		elif p.has("return_sink") or p.has("return_sink_end"):
			return where + ": 'return_sink'/'return_sink_end' without 'return_mode' sink (hard error)"
		if p.has("shed") and not (p["shed"] is bool):
			return where + ": 'shed' must be a bool (hard error)"
	# D7-D2: a sine mover (no move_mode) carrying 'first_period'
	# slips past the block above ('first_period' is not in its
	# trigger list — it is also a dashed field). It would load clean
	# and do nothing. Hard error.
	if kind == "moving" and p.has("first_period") and not p.has("move_mode"):
		return where + ": 'first_period' on a sine mover (needs move_mode oneway) (hard error)"
	# R-5 (Door-6 recheck-fix pass 1): `pillar_to` (level y of the
	# shaft floor) draws the mover's column — `moving` only, same
	# positional rule as `shade` above (before the kind branches).
	if p.has("pillar_to"):
		if kind != "moving":
			return where + ": 'pillar_to' on non-moving kind '" + kind + "' (hard error)"
		var e_pt := _req_num(p, "pillar_to", where, 0.0, true)
		if e_pt != "":
			return e_pt
		if float(p["pillar_to"]) > 720.0:
			return where + ": 'pillar_to' must be <= 720 (hard error)"
	# Door 8 (29 Nov 2026), placed ABOVE the kind-specific branches:
	# optional `collapse_on_pass` (bool) -- a `solid` segment that
	# drops after the hero's centre first passes its right edge
	# (L039 corridor: ~1.3 s lag, then sinks 300 px/s). Solid only.
	# This check MUST run before the kind branches: `solid` has no
	# branch of its own, but the placement keeps the rule with the
	# other cross-kind field checks (shade/anim/sink_rate above).
	if p.has("collapse_on_pass"):
		if kind != "solid":
			return where + ": 'collapse_on_pass' on non-solid kind '" + kind + "' (hard error)"
		if not (p["collapse_on_pass"] is bool):
			return where + ": 'collapse_on_pass' must be a bool (hard error)"
	# Door 8 (29 Nov 2026), placed ABOVE the kind-specific branches:
	# optional `appears_when` -- a `solid` or `warp` that starts
	# hidden and appears after a trigger: "w2_used" (L036 W3 warp)
	# or "hero_falls_below_corridor" (L039 lower warp + lower block).
	if p.has("appears_when"):
		if kind != "solid" and kind != "warp":
			return where + ": 'appears_when' on kind '" + kind + "' (only solid / warp) (hard error)"
		if not ["w2_used", "hero_falls_below_corridor"].has(str(p["appears_when"])):
			return where + ": unknown appears_when '" + str(p["appears_when"]) + "' (hard error)"
	# Door 8 fix round 1 (29 Nov 2026): optional `appear_delay` (s)
	# -- per-node appear delay for hero_falls_below_corridor, timed
	# from the stepper's final slot (L039 lower block 1.86, lower
	# warp 2.68). Only with appears_when; must be > 0.
	if p.has("appear_delay"):
		if not p.has("appears_when"):
			return where + ": 'appear_delay' without 'appears_when' (hard error)"
		var e_ad := _req_num(p, "appear_delay", where, 0.0, true)
		if e_ad != "":
			return e_ad
		if float(p["appear_delay"]) <= 0.0:
			return where + ": 'appear_delay' must be > 0 (hard error)"
	# Door 8 (29 Nov 2026), placed ABOVE the kind-specific branches:
	# optional `retracts_with` -- a `solid` (the hazard twin lives
	# in _validate_hazard) that retracts when the named group opens.
	# Only value "shaft" (L036 shaft piece). Solid only.
	if p.has("retracts_with"):
		if kind != "solid":
			return where + ": 'retracts_with' on non-solid kind '" + kind + "' (hard error)"
		if str(p["retracts_with"]) != "shaft":
			return where + ": unknown retracts_with '" + str(p["retracts_with"]) + "' (hard error)"
	if kind == "dashed":
		# Door 15 D15 (02 Dec 2026, fix round): a `dashed` entry
		# with NO cycle fields is cycle-less -- permanently
		# OFF-frame with frame ledges only (L075, DESIGN-SPEC
		# rev. 4.1 §6 E). It MUST carry frame_ledges: true and
		# MUST NOT carry any startup / first-cycle fields (those
		# belong to cycled dashed). With any cycle field present,
		# all three are required with the usual minima, and
		# frame_ledges is forbidden (the two representations are
		# disjoint). Mirrors tools/check_levels.py _check_platform
		# -- the two must never drift.
		var has_cycle: bool = p.has("period") or p.has("phase") or p.has("on_time")
		if p.has("escape_prox_feet"):
			# Door 30: feet-only proximity dashed (L146, pinned
			# in _validate_d30_fields). Cycle-less;
			# frame_ledges forbidden (disjoint forms).
			if has_cycle:
				return where + ": escape dashed must not carry cycle fields (hard error)"
			if p.has("frame_ledges"):
				return where + ": escape dashed must not carry 'frame_ledges' (hard error)"
			return ""
		if p.has("sharp_group"):
			# Door 29 D29-9: group-activated dashed (L145 only,
			# pinned in _validate_d29_fields). Cycle-less;
			# frame_ledges forbidden (disjoint Door-15 form).
			if has_cycle:
				return where + ": sharp dashed must not carry cycle fields (hard error)"
			if p.has("frame_ledges"):
				return where + ": sharp dashed must not carry 'frame_ledges' (hard error)"
			return ""
		if not has_cycle:
			if not (p.has("frame_ledges") and p["frame_ledges"] is bool and bool(p["frame_ledges"])):
				return where + ": cycle-less 'dashed' needs 'frame_ledges': true (hard error)"
			for f in ["startup_on1", "startup_on2", "cycle0_on1", "cycle0_on2", "startup_end", "first_period", "first_on_bonus", "off_invisible"]:
				if p.has(f):
					return where + ": cycle-less 'dashed' must not carry '" + f + "'"
			return ""
		if p.has("frame_ledges"):
			return where + ": cycled 'dashed' must not carry 'frame_ledges' (hard error)"
		for f in ["period", "phase", "on_time"]:
			var e3 := _req_num(p, f, where, 0.0, true)
			if e3 != "":
				return e3
		if float(p["on_time"]) < DASHED_MIN_ON:
			return where + ": on_time < 0.9"
		if float(p["period"]) - float(p["on_time"]) < DASHED_MIN_OFF:
			return where + ": off-time < 0.5"
		# D7-D2 (Door-6 recheck-fix pass 2): dashed startup + first
		# cycle (L029 D, L030 E steps). `startup_on1/startup_on2` =
		# first on-window, `cycle0_on1/cycle0_on2` = second on-window,
		# `startup_end` = when the steady phase formula takes over;
		# all five come together, windows ordered with all-off gaps
		# between them. `first_period` + `first_on_bonus` (E steps)
		# stretch only cycle 1: first_period > period, bonus > 0,
		# and the lengthened on-window must leave an off-gap inside
		# the first cycle. `off_invisible` (bool) draws nothing when
		# off — L029+L030 only by data, the rule itself is generic.
		if p.has("startup_on1") or p.has("startup_on2") or p.has("cycle0_on1") or p.has("cycle0_on2") or p.has("startup_end"):
			for f in ["startup_on1", "startup_on2", "cycle0_on1", "cycle0_on2", "startup_end"]:
				if not p.has(f):
					return where + ": startup fields must come together (missing '" + f + "') (hard error)"
				var e_st := _req_num(p, f, where, 0.0, true)
				if e_st != "":
					return e_st
			if not (float(p["startup_on1"]) < float(p["startup_on2"])):
				return where + ": 'startup_on1' must be < 'startup_on2'"
			if not (float(p["startup_on2"]) < float(p["cycle0_on1"])):
				return where + ": 'startup_on2' must be < 'cycle0_on1' (all-off gap)"
			if not (float(p["cycle0_on1"]) < float(p["cycle0_on2"])):
				return where + ": 'cycle0_on1' must be < 'cycle0_on2'"
			# Pass 3: the last cycle-0 off IS the windows->plain
			# transition point (L029 D: c3/c4 turn off at 20.7 =
			# startup_end), so <=, not <.
			if not (float(p["cycle0_on2"]) <= float(p["startup_end"])):
				return where + ": 'cycle0_on2' must be <= 'startup_end' (transition point)"
		if p.has("first_period") or p.has("first_on_bonus"):
			if not (p.has("first_period") and p.has("first_on_bonus")):
				return where + ": 'first_period' and 'first_on_bonus' must come together (hard error)"
			var e_fp := _req_num(p, "first_period", where, 0.0, true)
			if e_fp != "":
				return e_fp
			var e_fb := _req_num(p, "first_on_bonus", where, 0.0, true)
			if e_fb != "":
				return e_fb
			if float(p["first_period"]) <= float(p["period"]):
				return where + ": 'first_period' must be > 'period'"
			if float(p["first_on_bonus"]) <= 0.0:
				return where + ": 'first_on_bonus' must be > 0"
			if float(p["on_time"]) + float(p["first_on_bonus"]) >= float(p["first_period"]):
				return where + ": first-cycle on-window (on_time+first_on_bonus) must leave an off-gap inside first_period"
		if p.has("off_invisible") and not (p["off_invisible"] is bool):
			return where + ": 'off_invisible' must be a bool (hard error)"
	elif kind == "falling" or kind == "tilting":
		# Door 13 D13-3: a falling platform carrying
		# `trigger_above_px` fires on approach and never stands, so
		# `stand_time` 0.0 is legal for it (L061 middle platform,
		# MODEL 20 px); without the trigger the 0.45 floor applies.
		if kind == "falling" and p.has("trigger_above_px"):
			return _req_num(p, "stand_time", where, 0.0, true)
		return _req_num(p, "stand_time", where, FALL_MIN_STAND, true)
	elif kind == "drop_bar":
		# Door 13 D13-2 (01 Dec 2026): the L064 hanging toothed
		# bar -- periodic drop/retract cycle. All four times are
		# seconds and must be > 0 (shipped: drop_s/retract_s 0.13,
		# on_s 1.6, off_s 3.0). Mirrors tools/check_levels.py
		# _check_platform -- the two must never drift.
		for f in ["drop_s", "retract_s", "on_s", "off_s"]:
			var e_db := _req_num(p, f, where, 0.0, true)
			if e_db != "":
				return e_db
			if float(p[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		return ""
	elif kind == "pillar_retract":
		# Door 15 D15 (02 Dec 2026, fix round): the L074
		# retractable pillar segment -- a hanging [x,52,48,380]
		# above and a stump [x,578,48,142] below are separate
		# `solid` entries; this entry is the middle segment
		# [x,432,48,146], which telescopes up in 0.47 s when the
		# hero-position trigger fires, latched until death reset.
		# The trigger is a dict under the `pillar_retract` key:
		# trigger_x (hero centre-x, 0..1280) + dir ("<=" / ">=") +
		# EXACTLY ONE of feet_max (P1 form: feet <= feet_max) or
		# feet_y (standing form: feet within 6 px of feet_y).
		# feet_span (optional, [x_min, x_max]) scopes the standing
		# form to the named bar. duration_s (0.47 s, > 0);
		# wave_master (bool, P2 only) arms the floor wave. Mirrors
		# tools/check_levels.py _check_platform -- the two must
		# never drift.
		if not p.has("pillar_retract"):
			return where + ": 'pillar_retract' needs its 'pillar_retract' dict (hard error)"
		var tr = p["pillar_retract"]
		if not (tr is Dictionary):
			return where + ": 'pillar_retract' must be a dict (hard error)"
		var e_trx := _req_num(tr, "trigger_x", where, 0.0, false)
		if e_trx != "":
			return e_trx
		if float(tr["trigger_x"]) < 0.0 or float(tr["trigger_x"]) > 1280.0:
			return where + ": 'trigger_x' outside 0..1280"
		if str(tr.get("dir", "")) not in ["<=", ">="]:
			return where + ": 'pillar_retract.dir' must be '<=' or '>=' (hard error)"
		var has_fm: bool = tr.has("feet_max")
		var has_fy: bool = tr.has("feet_y")
		if has_fm == has_fy:
			return where + ": 'pillar_retract' needs exactly one of 'feet_max' / 'feet_y' (hard error)"
		if has_fm:
			var e_fm := _req_num(tr, "feet_max", where, 0.0, false)
			if e_fm != "":
				return e_fm
			if float(tr["feet_max"]) < 0.0 or float(tr["feet_max"]) > 720.0:
				return where + ": 'feet_max' outside 0..720"
		else:
			var e_fy := _req_num(tr, "feet_y", where, 0.0, false)
			if e_fy != "":
				return e_fy
			if float(tr["feet_y"]) < 0.0 or float(tr["feet_y"]) > 720.0:
				return where + ": 'feet_y' outside 0..720"
		if tr.has("feet_span"):
			var fs = tr["feet_span"]
			if not (fs is Array) or fs.size() != 2:
				return where + ": 'feet_span' must be [x_min, x_max] (hard error)"
			if not _is_num(fs[0]) or not _is_num(fs[1]):
				return where + ": 'feet_span' entries must be numbers (hard error)"
			if float(fs[0]) < 0.0 or float(fs[1]) > 1280.0 or float(fs[0]) > float(fs[1]):
				return where + ": 'feet_span' outside 0..1280 or min > max"
		var e_du := _req_num(tr, "duration_s", where, 0.0, true)
		if e_du != "":
			return e_du
		if float(tr["duration_s"]) <= 0.0:
			return where + ": 'duration_s' must be > 0"
		if tr.has("wave_master") and not (tr["wave_master"] is bool):
			return where + ": 'wave_master' must be a bool (hard error)"
		return ""
	elif kind == "piston":
		# Door 16 D16-10 (02 Dec 2026): L077 piston pillars -- a
		# column inside the main-floor bar that drops (dir "down",
		# opening a slot) or rises (dir "up", P4, blocking the
		# walk). Fields: rect + `dir` + `period_s` + `phase_s` +
		# `open_s` + `rise_px` (P4) + `drop_px` (down pistons,
		# D16-DATA-1). Scoped to L077 only. Mirrors
		# tools/check_levels.py _check_platform -- the two must
		# never drift.
		if str(lv.get("id", "")) != "L077":
			return where + ": 'piston' is scoped to L077 only"
		if str(p.get("dir", "")) != "down" and str(p.get("dir", "")) != "up":
			return where + ": unknown piston dir '" + str(p.get("dir", "")) + "' (hard error)"
		var e_ps := _req_num(p, "period_s", where, 0.0, true)
		if e_ps != "":
			return e_ps
		if float(p["period_s"]) <= 0.0:
			return where + ": 'period_s' must be > 0"
		var e_ph := _req_num(p, "phase_s", where, 0.0, false)
		if e_ph != "":
			return e_ph
		var e_po := _req_num(p, "open_s", where, 0.0, true)
		if e_po != "":
			return e_po
		if float(p["open_s"]) <= 0.0:
			return where + ": 'open_s' must be > 0"
		if str(p.get("dir", "")) == "up":
			var e_rp := _req_num(p, "rise_px", where, 0.0, true)
			if e_rp != "":
				return e_rp
			if float(p["rise_px"]) <= 0.0:
				return where + ": 'rise_px' must be > 0"
		if str(p.get("dir", "")) == "down":
			var e_dp := _req_num(p, "drop_px", where, 0.0, true)
			if e_dp != "":
				return e_dp
			if float(p["drop_px"]) <= 0.0:
				return where + ": 'drop_px' must be > 0"
		# Rev. 4.4 (recheck fix round 1): hero-triggered / latch /
		# no-cycle / tint piston fields (L077 S3/S3a/P5). All optional;
		# validated here + tools/check_levels.py _check_platform.
		if p.has("trigger_x"):
			var e_tx := _req_num(p, "trigger_x", where, 0.0, false)
			if e_tx != "":
				return e_tx
			if float(p["trigger_x"]) < 0.0:
				return where + ": 'trigger_x' must be >= 0"
		if p.has("trigger_delay_s"):
			var e_td := _req_num(p, "trigger_delay_s", where, 0.0, false)
			if e_td != "":
				return e_td
			if float(p["trigger_delay_s"]) < 0.0:
				return where + ": 'trigger_delay_s' must be >= 0"
		if p.has("latch_open") and not (p.get("latch_open") is bool):
			return where + ": 'latch_open' must be a bool (hard error)"
		if p.has("cycle") and not (p.get("cycle") is bool):
			return where + ": 'cycle' must be a bool (hard error)"
		if p.has("tint") and not (str(p.get("tint", "")).begins_with("#")):
			return where + ": 'tint' must be a hex colour string (hard error)"
		return ""
	elif kind == "gap_filler":
		# Door 16 D16-10 (02 Dec 2026): L078 sliding gap filler --
		# the segment between the two bars, present at load,
		# retracts right on the hero landing on the left bar and
		# snaps back on death/respawn (MODEL M-F). Fields: rect +
		# `retract_dx` + `retract_speed_px_s` (D16-DATA-5). Scoped
		# to L078 only. Mirrors tools/check_levels.py
		# _check_platform -- the two must never drift.
		if str(lv.get("id", "")) != "L078":
			return where + ": 'gap_filler' is scoped to L078 only"
		var e_rd := _req_num(p, "retract_dx", where, 0.0, true)
		if e_rd != "":
			return e_rd
		if float(p["retract_dx"]) <= 0.0:
			return where + ": 'retract_dx' must be > 0"
		var e_rs := _req_num(p, "retract_speed_px_s", where, 0.0, true)
		if e_rs != "":
			return e_rs
		if float(p["retract_speed_px_s"]) <= 0.0:
			return where + ": 'retract_speed_px_s' must be > 0"
		return ""
	elif kind == "elevator":
		# Door 16 D16-10 (02 Dec 2026): L078 elevator -- the data
		# rect is the TOP position (top y230); it rises from
		# `bottom_top_y` at `rise_speed_px_s`, holds `hold_s`,
		# then snaps (resets) to the bottom. Fields:
		# `bottom_top_y` + `rise_speed_px_s` + `hold_s`
		# (D16-DATA-4). Scoped to L078 only. Mirrors
		# tools/check_levels.py _check_platform -- the two must
		# never drift.
		if str(lv.get("id", "")) != "L078":
			return where + ": 'elevator' is scoped to L078 only"
		var e_bt := _req_num(p, "bottom_top_y", where, 0.0, false)
		if e_bt != "":
			return e_bt
		if float(p["bottom_top_y"]) < 0.0 or float(p["bottom_top_y"]) > 720.0:
			return where + ": 'bottom_top_y' outside 0..720"
		var e_rs2 := _req_num(p, "rise_speed_px_s", where, 0.0, true)
		if e_rs2 != "":
			return e_rs2
		if float(p["rise_speed_px_s"]) <= 0.0:
			return where + ": 'rise_speed_px_s' must be > 0"
		var e_hs := _req_num(p, "hold_s", where, 0.0, false)
		if e_hs != "":
			return e_hs
		# Rev. 4.4 (R-B6): park_at_top (optional bool) — parks at the
		# top until death/reset instead of the hold/reset cycle.
		if p.has("park_at_top") and not (p.get("park_at_top") is bool):
			return where + ": 'park_at_top' must be a bool (hard error)"
		# Rev. 4.4 cycle 1 (R-B6): start_on_board (optional bool) —
		# waits at the bottom until the hero boards it, then rises.
		if p.has("start_on_board") and not (p.get("start_on_board") is bool):
			return where + ": 'start_on_board' must be a bool (hard error)"
		return ""
	elif kind == "moving":
		for f in ["dx", "dy"]:
			var e4 := _req_num(p, f, where, 0.0, false)
			if e4 != "":
				return e4
		# Door 25 D25 (11 Dec 2026): the L121 bar segment is a
		# trigger-latched sine mover with period 0.4 (travel 0.2 s,
		# mean 240 px/s) -- below the 1.6 floor by design. Scoped
		# to that exact rect only, normal + mirror forms; the exact
		# value is pinned by _validate_d25_fields.
		if str(lv.get("id", "")) == "L121" and (Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(614, 96, 48, 46) or Rect2(float(p["x"]), float(p["y"]), float(p["w"]), float(p["h"])) == Rect2(618, 96, 48, 46)):
			return _req_num(p, "period", where, 0.0, true)
		return _req_num(p, "period", where, MOVING_MIN_PERIOD, true)
	elif kind == "collapsing":
		# Schema v5 (Door 1 Option B): x-triggered left-to-right
		# dropping-floor sweep. trigger_x = hero-centre x at onset;
		# sweep_speed = front speed px/s. No stand_time / period /
		# dx / dy: those belong to other kinds.
		var e5 := _req_num(p, "trigger_x", where, 0.0, false)
		if e5 != "":
			return e5
		if float(p["trigger_x"]) < 0.0 or float(p["trigger_x"]) > 1280.0:
			return where + ": 'trigger_x' outside 0..1280"
		var e6 := _req_num(p, "sweep_speed", where, 0.0, true)
		if e6 != "":
			return e6
		for f in ["stand_time", "period", "dx", "dy"]:
			if p.has(f):
				return where + ": collapsing must not carry '" + f + "'"
	elif kind == "thinning":
		# Door 17 D17-1 (03 Dec 2026, L081 only): a platform that
		# thins symmetrically about its centreline on the
		# ball-trough trigger. `thin_trigger` must be
		# "ball_trough_after_activation"; `thin_steps` is a
		# non-empty list of {h, at_s} with strictly increasing
		# at_s >= 0, h in 0..rest height, ending at h 0 (gone).
		# Mirrors tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L081":
			return where + ": 'thinning' is scoped to L081 only"
		if str(p.get("thin_trigger", "")) != "ball_trough_after_activation":
			return where + ": 'thin_trigger' must be 'ball_trough_after_activation' (hard error)"
		var steps: Variant = p.get("thin_steps", null)
		if typeof(steps) != TYPE_ARRAY or (steps as Array).is_empty():
			return where + ": 'thin_steps' must be a non-empty list (hard error)"
		var prev_at := -1.0
		var rest_h := float(p["h"])
		for si in range((steps as Array).size()):
			var st: Variant = (steps as Array)[si]
			if typeof(st) != TYPE_DICTIONARY or not _is_num((st as Dictionary).get("h")) or not _is_num((st as Dictionary).get("at_s")):
				return where + ": thin_steps[%d] must be {h, at_s} numbers" % si
			if float((st as Dictionary)["h"]) < 0.0 or float((st as Dictionary)["h"]) > rest_h:
				return where + ": thin_steps[%d].h outside 0..%g" % [si, rest_h]
			if float((st as Dictionary)["at_s"]) < 0.0:
				return where + ": thin_steps[%d].at_s must be >= 0" % si
			if float((st as Dictionary)["at_s"]) <= prev_at:
				return where + ": thin_steps at_s must be strictly increasing"
			prev_at = float((st as Dictionary)["at_s"])
		var last: Variant = (steps as Array)[(steps as Array).size() - 1]
		if typeof(last) == TYPE_DICTIONARY and _is_num((last as Dictionary).get("h")) and float((last as Dictionary)["h"]) != 0.0:
			return where + ": the last thin_step must have h 0 (gone)"
	elif kind == "crate":
		# Door 18 D18-1 (03 Dec 2026): a pushable crate -- the
		# hero's contact couples it at hero speed (no crate-owned
		# speed), clamped to push_min/max; at the limit with
		# `falls` it drops with frozen gravity 3110. `crumble`
		# shrinks it symmetrically about its current centre;
		# `timed_slide` slides the notch crate once on the stage
		# timer. Shape-only validation (values scale/mirror in
		# nightmare mode -- the checker pins the exact shipped
		# values). A lethal flag on a crate is a hard error
		# (D18-3). Mirrors tools/check_levels.py _check_platform
		# and platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) not in ["L086", "L087", "L088", "L089", "L090"]:
			return where + ": 'crate' is scoped to L086-L090 only"
		if p.has("lethal"):
			return where + ": a crate is never lethal (D18-3 hard error)"
		if p.has("pushable") and not (p["pushable"] is bool):
			return where + ": 'pushable' must be a bool"
		if p.get("pushable", false) == true:
			if not ["left", "right", "both"].has(str(p.get("push_dir", ""))):
				return where + ": unknown push_dir '" + str(p.get("push_dir", "")) + "' (hard error)"
			for f in ["push_min_x", "push_max_x"]:
				var e_pm := _req_num(p, f, where, 0.0, false)
				if e_pm != "":
					return e_pm
			if float(p["push_min_x"]) > float(p["push_max_x"]):
				return where + ": 'push_min_x' must be <= 'push_max_x'"
			var rest_x := float(p["x"])
			if str(p.get("push_dir", "")) == "right" and absf(rest_x - float(p["push_min_x"])) > 0.01:
				return where + ": push right: rest x must equal 'push_min_x'"
			if str(p.get("push_dir", "")) == "left" and absf(rest_x - float(p["push_max_x"])) > 0.01:
				return where + ": push left: rest x must equal 'push_max_x'"
			if rest_x < float(p["push_min_x"]) - 0.01 or rest_x > float(p["push_max_x"]) + 0.01:
				return where + ": rest x outside [push_min_x, push_max_x]"
		if p.has("falls") and not (p["falls"] is bool):
			return where + ": 'falls' must be a bool"
		if bool(p.get("falls", false)):
			var e_fg := _req_num(p, "fall_g", where, 0.0, true)
			if e_fg != "":
				return e_fg
			if absf(float(p["fall_g"]) - 3110.0) > 0.01:
				return where + ": 'fall_g' must be 3110"
		if p.has("fall_rest_y"):
			var e_fr := _req_num(p, "fall_rest_y", where, 0.0, false)
			if e_fr != "":
				return e_fr
		if p.has("crumble"):
			var cr: Variant = p.get("crumble")
			if typeof(cr) != TYPE_DICTIONARY:
				return where + ": 'crumble' must be an object"
			var e_cr := _req_num(cr as Dictionary, "rate_px_s", where + ".crumble", 0.0, true)
			if e_cr != "":
				return e_cr
			if float((cr as Dictionary)["rate_px_s"]) <= 0.0:
				return where + ": crumble 'rate_px_s' must be > 0"
			var trg: Variant = (cr as Dictionary).get("trigger", null)
			if typeof(trg) != TYPE_DICTIONARY:
				return where + ": 'crumble.trigger' must be an object"
			if str((trg as Dictionary).get("kind", "")) != "top_push":
				return where + ": crumble trigger kind must be 'top_push'"
			if str((trg as Dictionary).get("source", "")) != "K2":
				return where + ": crumble trigger source must be 'K2'"
			var e_cd := _req_num(trg as Dictionary, "delay_s", where + ".crumble.trigger", 0.0, true)
			if e_cd != "":
				return e_cd
			if float((trg as Dictionary)["delay_s"]) < 0.0:
				return where + ": crumble trigger 'delay_s' must be >= 0"
		if p.has("timed_slide"):
			var ts: Variant = p.get("timed_slide")
			if typeof(ts) != TYPE_DICTIONARY:
				return where + ": 'timed_slide' must be an object"
			var e_ts1 := _req_num(ts as Dictionary, "at_s", where + ".timed_slide", 0.0, true)
			if e_ts1 != "":
				return e_ts1
			if float((ts as Dictionary)["at_s"]) < 0.0:
				return where + ": timed_slide 'at_s' must be >= 0"
			var e_ts2 := _req_num(ts as Dictionary, "speed_px_s", where + ".timed_slide", 0.0, true)
			if e_ts2 != "":
				return e_ts2
			if float((ts as Dictionary)["speed_px_s"]) <= 0.0:
				return where + ": timed_slide 'speed_px_s' must be > 0"
			if not ["left", "right"].has(str((ts as Dictionary).get("dir", ""))):
				return where + ": unknown timed_slide dir '" + str((ts as Dictionary).get("dir", "")) + "' (hard error)"
			var e_ts3 := _req_num(ts as Dictionary, "max_x", where + ".timed_slide", 0.0, false)
			if e_ts3 != "":
				return e_ts3
		# Rev. 3.4 D18-17 (F-R1): `rise_cycle` (L087 N1 only) -- a
		# stage-timer rise / slide / sink / re-emerge cycle. The crate
		# is NEVER pushable (the cycle is timer-driven, not
		# contact-driven), always `falls` (it drops off the
		# platform end after the slide), and always carries a
		# `timed_slide`. Shape + implication validation here;
		# the checker pins the exact shipped values.
		if p.has("rise_cycle"):
			if str(lv.get("id", "")) != "L087":
				return where + ": 'rise_cycle' is scoped to L087 only"
			if Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)), float(p.get("w", 0.0)), float(p.get("h", 0.0))) != Rect2(710, 290, 48, 48) and Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)), float(p.get("w", 0.0)), float(p.get("h", 0.0))) != Rect2(522, 290, 48, 48):
				# Mirror form (1280 - 710 - 48 = 522): nightmare
				# load validates the mirrored dict, and the L015
				# slide-end precedent holds -- without the mirror
				# form the mirrored L087 fails validation.
				return where + ": 'rise_cycle' is scoped to the L087 crate at [710, 290, 48, 48] only"
			if bool(p.get("pushable", true)):
				return where + ": a 'rise_cycle' crate must have 'pushable' false"
			if not bool(p.get("falls", false)):
				return where + ": a 'rise_cycle' crate must have 'falls' true"
			if not p.has("timed_slide"):
				return where + ": a 'rise_cycle' crate must carry a 'timed_slide'"
			var rc: Variant = p.get("rise_cycle")
			if typeof(rc) != TYPE_DICTIONARY:
				return where + ": 'rise_cycle' must be an object"
			var e_rc1 := _req_num(rc as Dictionary, "rise_at_s", where + ".rise_cycle", 0.0, true)
			if e_rc1 != "":
				return e_rc1
			if float((rc as Dictionary)["rise_at_s"]) < 0.0:
				return where + ": rise_cycle 'rise_at_s' must be >= 0"
			var e_rc2 := _req_num(rc as Dictionary, "rise_s", where + ".rise_cycle", 0.0, true)
			if e_rc2 != "":
				return e_rc2
			if float((rc as Dictionary)["rise_s"]) <= 0.0:
				return where + ": rise_cycle 'rise_s' must be > 0"
			var e_rc3 := _req_num(rc as Dictionary, "slide_at_s", where + ".rise_cycle", 0.0, true)
			if e_rc3 != "":
				return e_rc3
			if float((rc as Dictionary)["slide_at_s"]) <= float((rc as Dictionary)["rise_at_s"]):
				return where + ": rise_cycle 'slide_at_s' must be > 'rise_at_s'"
			var e_rc4 := _req_num(rc as Dictionary, "slide_s", where + ".rise_cycle", 0.0, true)
			if e_rc4 != "":
				return e_rc4
			if float((rc as Dictionary)["slide_s"]) <= 0.0:
				return where + ": rise_cycle 'slide_s' must be > 0"
			var e_rc5 := _req_num(rc as Dictionary, "slide_dx", where + ".rise_cycle", 0.0, false)
			if e_rc5 != "":
				return e_rc5
			var e_rc6 := _req_num(rc as Dictionary, "sink_at_s", where + ".rise_cycle", 0.0, true)
			if e_rc6 != "":
				return e_rc6
			if float((rc as Dictionary)["sink_at_s"]) <= float((rc as Dictionary)["slide_at_s"]):
				return where + ": rise_cycle 'sink_at_s' must be > 'slide_at_s'"
			var e_rc7 := _req_num(rc as Dictionary, "sink_s", where + ".rise_cycle", 0.0, true)
			if e_rc7 != "":
				return e_rc7
			if float((rc as Dictionary)["sink_s"]) <= 0.0:
				return where + ": rise_cycle 'sink_s' must be > 0"
			var e_rc8 := _req_num(rc as Dictionary, "reappear_at_s", where + ".rise_cycle", 0.0, true)
			if e_rc8 != "":
				return e_rc8
			if float((rc as Dictionary)["reappear_at_s"]) <= float((rc as Dictionary)["sink_at_s"]):
				return where + ": rise_cycle 'reappear_at_s' must be > 'sink_at_s'"
			var e_rc9 := _req_num(rc as Dictionary, "reappear_s", where + ".rise_cycle", 0.0, true)
			if e_rc9 != "":
				return e_rc9
			if float((rc as Dictionary)["reappear_s"]) <= 0.0:
				return where + ": rise_cycle 'reappear_s' must be > 0"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": crate needs reset 'on_respawn'"
	elif kind == "rise_slab":
		# Door 18 D18-1 (03 Dec 2026, L089 only): a slab that
		# rises from a stub on the hero-cx trigger, expands to
		# full width on the hero-descend trigger, then sinks with
		# the other two (no floor -- it sinks through the win).
		# Shape-only validation (values scale/mirror in nightmare
		# mode -- the checker pins the exact shipped values).
		# Mirrors tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L089":
			return where + ": 'rise_slab' is scoped to L089 only"
		var e_sw := _req_num(p, "stub_w", where, 0.0, true)
		if e_sw != "":
			return e_sw
		if absf(float(p["stub_w"]) - 38.0) > 0.01:
			return where + ": 'stub_w' must be 38"
		var st2: Variant = p.get("stub_trigger", null)
		if typeof(st2) != TYPE_DICTIONARY:
			return where + ": 'stub_trigger' must be an object"
		if str((st2 as Dictionary).get("kind", "")) != "hero_cx":
			return where + ": stub_trigger kind must be 'hero_cx'"
		var e_sx := _req_num(st2 as Dictionary, "x", where + ".stub_trigger", 0.0, true)
		if e_sx != "":
			return e_sx
		if float((st2 as Dictionary)["x"]) < 0.0 or float((st2 as Dictionary)["x"]) > 1280.0:
			return where + ": stub_trigger 'x' outside 0..1280"
		var et: Variant = p.get("expand_trigger", null)
		if typeof(et) != TYPE_DICTIONARY:
			return where + ": 'expand_trigger' must be an object"
		if str((et as Dictionary).get("kind", "")) != "hero_descend":
			return where + ": expand_trigger kind must be 'hero_descend'"
		var e_ef := _req_num(et as Dictionary, "feet_y", where + ".expand_trigger", 0.0, false)
		if e_ef != "":
			return e_ef
		if float((et as Dictionary)["feet_y"]) < 0.0 or float((et as Dictionary)["feet_y"]) > 720.0:
			return where + ": expand_trigger 'feet_y' outside 0..720"
		for f in ["expand_s", "sink_delay_s", "sink_rate"]:
			var e_rs := _req_num(p, f, where, 0.0, true)
			if e_rs != "":
				return e_rs
			if float(p[f]) < 0.0:
				return where + ": '" + f + "' must be >= 0"
		if float(p["expand_s"]) <= 0.0:
			return where + ": 'expand_s' must be > 0"
		if float(p["sink_rate"]) <= 0.0:
			return where + ": 'sink_rate' must be > 0"
		if p.has("sink_floor_y"):
			return where + ": 'sink_floor_y' is deleted in rev. 3 (hard error)"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": rise_slab needs reset 'on_respawn'"
	elif kind == "slide_slab":
		# Door 18 D18-1 (03 Dec 2026, L087 only): a one-shot slab
		# that slides out on the stage timer (at_s), holds, then
		# slides back. Shape-only validation (values scale in
		# nightmare mode -- the checker pins the exact shipped
		# values). Mirrors tools/check_levels.py _check_platform
		# and platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L087":
			return where + ": 'slide_slab' is scoped to L087 only"
		var e_at := _req_num(p, "at_s", where, 0.0, true)
		if e_at != "":
			return e_at
		if float(p["at_s"]) < 0.0:
			return where + ": 'at_s' must be >= 0"
		var e_dx := _req_num(p, "dx", where, 0.0, false)
		if e_dx != "":
			return e_dx
		if float(p["dx"]) == 0.0:
			return where + ": 'dx' must be != 0"
		for f in ["out_s", "hold_s", "back_s"]:
			var e_ss2 := _req_num(p, f, where, 0.0, true)
			if e_ss2 != "":
				return e_ss2
			if float(p[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": slide_slab needs reset 'on_respawn'"
	elif kind == "rise_bridge":
		# Door 18 D18-DATA-9 (03 Dec 2026, L090 only): the pit
		# bridge -- ABSENT at load, rises from down_top_y to its
		# rest top on a hero-cx trigger, stays up. Shape-only
		# validation (values scale/mirror in nightmare mode --
		# the checker pins the exact shipped values). Mirrors
		# tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L090":
			return where + ": 'rise_bridge' is scoped to L090 only"
		var tr2: Variant = p.get("trigger", null)
		if typeof(tr2) != TYPE_DICTIONARY:
			return where + ": 'trigger' must be an object"
		if str((tr2 as Dictionary).get("kind", "")) != "hero_cx":
			return where + ": trigger kind must be 'hero_cx'"
		var e_tx2 := _req_num(tr2 as Dictionary, "x", where + ".trigger", 0.0, true)
		if e_tx2 != "":
			return e_tx2
		if float((tr2 as Dictionary)["x"]) < 0.0 or float((tr2 as Dictionary)["x"]) > 1280.0:
			return where + ": trigger 'x' outside 0..1280"
		# Rev. 3.3 D18-15: direction + floor-run gate. Only the
		# crossing in `dir` while feet_y >= `feet_min_y` fires.
		# `feet_min_y` / `trigger_delay_s` are optional in the
		# runtime (defaults: no gate / 0.0); when present they
		# must be numbers in range.
		if not ["left", "right"].has(str((tr2 as Dictionary).get("dir", ""))):
			return where + ": unknown trigger dir '" + str((tr2 as Dictionary).get("dir", "")) + "' (hard error)"
		if (tr2 as Dictionary).has("feet_min_y"):
			var e_tf := _req_num(tr2 as Dictionary, "feet_min_y", where + ".trigger", 0.0, false)
			if e_tf != "":
				return e_tf
			if float((tr2 as Dictionary)["feet_min_y"]) < 0.0 or float((tr2 as Dictionary)["feet_min_y"]) > 720.0:
				return where + ": trigger 'feet_min_y' outside 0..720"
		if p.has("trigger_delay_s"):
			var e_td := _req_num(p, "trigger_delay_s", where, 0.0, true)
			if e_td != "":
				return e_td
			if float(p["trigger_delay_s"]) < 0.0:
				return where + ": 'trigger_delay_s' must be >= 0"
		var e_rs2 := _req_num(p, "rise_s", where, 0.0, true)
		if e_rs2 != "":
			return e_rs2
		if float(p["rise_s"]) <= 0.0:
			return where + ": 'rise_s' must be > 0"
		var e_dt := _req_num(p, "down_top_y", where, 0.0, false)
		if e_dt != "":
			return e_dt
		if float(p["down_top_y"]) <= float(p.get("y", 0.0)):
			return where + ": 'down_top_y' must be below the rest top"
		if float(p["down_top_y"]) > 720.0:
			return where + ": 'down_top_y' outside 0..720"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": rise_bridge needs reset 'on_respawn'"
	elif kind == "lift":
		# Door 19 D19-1 (04 Dec 2026): a vertical lift -- the
		# hero rides it to a destination top. Profiles: accel
		# (v0 + accel, B pistons), const (fixed speed, E lifts),
		# latch (fixed speed, D lifts; lift 5 adds pause_y /
		# pause_s / speed2 for the two-phase rise; lift 6 adds
		# plateaus / burst_gaps + carries_door). `top_y` is the
		# DESTINATION top (for the downward E lift 2 it is the
		# lowest top). Shape + enum validation here (values
		# scale/mirror in nightmare mode -- the checker pins the
		# exact shipped values, and _validate_d19_fields pins
		# them too). Mirrors tools/check_levels.py
		# _check_platform and platform_node.gd -- the three must
		# never drift.
		if str(lv.get("id", "")) not in ["L092", "L094", "L095"]:
			return where + ": 'lift' is scoped to L092/L094/L095 only"
		var prof := str(p.get("profile", ""))
		if not ["accel", "const", "latch"].has(prof):
			return where + ": unknown lift profile '" + prof + "' (hard error)"
		if not ["stand", "proximity", "near"].has(str(p.get("trigger", ""))):
			return where + ": unknown lift trigger '" + str(p.get("trigger", "")) + "' (hard error)"
		if str(p.get("trigger", "")) == "near":
			# Door 19 fix round 1 (D19-FIX1): the E ledge only
			# -- trigger_zone is [x0,y0,x1,y1] in 720-space.
			var tz: Variant = p.get("trigger_zone", null)
			if typeof(tz) != TYPE_ARRAY or (tz as Array).size() != 4:
				return where + ": 'near' trigger needs trigger_zone [x0,y0,x1,y1]"
			for _v in (tz as Array):
				if not _is_num(_v):
					return where + ": trigger_zone entries must be numbers"
		if not ["on_retry", "on_death"].has(str(p.get("reset", ""))):
			return where + ": unknown lift reset '" + str(p.get("reset", "")) + "' (hard error)"
		var e_ty := _req_num(p, "top_y", where, 0.0, false)
		if e_ty != "":
			return e_ty
		# Door 19 rev. 3.5: two lifts EXIT the frame, so top_y
		# may be negative -- the L092 G1 block (-194, D19-11)
		# and L094 lift 5 (-480, D19-10). The lower bound is
		# lift 5's -480; the exact values are pinned in
		# _validate_d19_fields (and the checker).
		if float(p["top_y"]) < -480.0 or float(p["top_y"]) > 720.0:
			return where + ": lift 'top_y' outside -480..720"
		if prof == "accel":
			var e_ac := _req_num(p, "accel", where, 0.0, true)
			if e_ac != "":
				return e_ac
			if float(p["accel"]) <= 0.0:
				return where + ": lift 'accel' must be > 0"
			var e_v0 := _req_num(p, "v0", where, 0.0, true)
			if e_v0 != "":
				return e_v0
			if float(p["v0"]) < 0.0:
				return where + ": lift 'v0' must be >= 0"
		else:
			var e_sp := _req_num(p, "speed", where, 0.0, true)
			if e_sp != "":
				return e_sp
			if float(p["speed"]) <= 0.0:
				return where + ": lift 'speed' must be > 0"
		if p.has("pause_y"):
			var e_py := _req_num(p, "pause_y", where, 0.0, false)
			if e_py != "":
				return e_py
			if float(p["pause_y"]) < 0.0 or float(p["pause_y"]) > 720.0:
				return where + ": lift 'pause_y' outside 0..720"
		if p.has("pause_s"):
			var e_ps := _req_num(p, "pause_s", where, 0.0, true)
			if e_ps != "":
				return e_ps
			if float(p["pause_s"]) < 0.0:
				return where + ": lift 'pause_s' must be >= 0"
		if p.has("speed2"):
			var e_s2 := _req_num(p, "speed2", where, 0.0, true)
			if e_s2 != "":
				return e_s2
			if float(p["speed2"]) <= 0.0:
				return where + ": lift 'speed2' must be > 0"
		if p.has("carries_door") and not (p["carries_door"] is bool):
			return where + ": 'carries_door' must be a bool"
		if p.has("plateaus") and typeof(p["plateaus"]) != TYPE_ARRAY:
			return where + ": 'plateaus' must be an array"
		if p.has("burst_gaps") and typeof(p["burst_gaps"]) != TYPE_ARRAY:
			return where + ": 'burst_gaps' must be an array"
	elif kind == "popup":
		# Door 19 D19-1 (04 Dec 2026, L093 only): a block that
		# pops out of its floor block on proximity, holds, then
		# retracts. The data rect is the SWEPT rect (risen
		# position); at rest it is parked rise_h lower, hidden
		# inside its block. Shape + enum validation here (the
		# checker pins the exact shipped values, and
		# _validate_d19_fields pins them too). Mirrors
		# tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L093":
			return where + ": 'popup' is scoped to L093 only"
		for f in ["rise_h", "rise_v", "retract_v"]:
			var e_pp := _req_num(p, f, where, 0.0, true)
			if e_pp != "":
				return e_pp
			if float(p[f]) <= 0.0:
				return where + ": popup '" + f + "' must be > 0"
		var e_ph := _req_num(p, "hold_s", where, 0.0, true)
		if e_ph != "":
			return e_ph
		if float(p["hold_s"]) < 0.0:
			return where + ": popup 'hold_s' must be >= 0"
		var trg2: Variant = p.get("trigger", null)
		if typeof(trg2) != TYPE_DICTIONARY:
			return where + ": popup 'trigger' must be an object"
		if str((trg2 as Dictionary).get("kind", "")) != "proximity":
			return where + ": popup trigger kind must be 'proximity'"
		var e_dp := _req_num(trg2 as Dictionary, "dist_px", where + ".trigger", 0.0, true)
		if e_dp != "":
			return e_dp
		if float((trg2 as Dictionary)["dist_px"]) <= 0.0:
			return where + ": popup trigger 'dist_px' must be > 0"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": popup needs reset 'on_respawn'"
	elif kind == "rise_slide":
		# Door 19 D19-1 (04 Dec 2026, L091 only): a block that
		# rises on the hero-cx trigger, holds, then slides off
		# the frame in slide_dir and snaps back to rest (the
		# cycle repeats). Shape + enum validation here (the
		# checker pins the exact shipped values, and
		# _validate_d19_fields pins them too). Mirrors
		# tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L091":
			return where + ": 'rise_slide' is scoped to L091 only"
		for f in ["rise_h", "rise_v", "slide_v"]:
			var e_rs3 := _req_num(p, f, where, 0.0, true)
			if e_rs3 != "":
				return e_rs3
			if float(p[f]) <= 0.0:
				return where + ": rise_slide '" + f + "' must be > 0"
		var e_rh := _req_num(p, "hold_s", where, 0.0, true)
		if e_rh != "":
			return e_rh
		if float(p["hold_s"]) < 0.0:
			return where + ": rise_slide 'hold_s' must be >= 0"
		# Door 19 rev. 3.5 D19-12: slow-fill fields -- the block
		# rests hidden below the walkway and fills up to it
		# (fill_h at fill_v) on the fill trigger, then dwells
		# fill_dwell_s before the fast rise. Shape validation
		# here; the exact shipped values are pinned in
		# _validate_d19_fields (and the checker).
		for f in ["fill_h", "fill_v"]:
			var e_rs4 := _req_num(p, f, where, 0.0, true)
			if e_rs4 != "":
				return e_rs4
			if float(p[f]) <= 0.0:
				return where + ": rise_slide '" + f + "' must be > 0"
		var e_fd := _req_num(p, "fill_dwell_s", where, 0.0, true)
		if e_fd != "":
			return e_fd
		if float(p["fill_dwell_s"]) < 0.0:
			return where + ": rise_slide 'fill_dwell_s' must be >= 0"
		var ftrs: Variant = p.get("fill_trigger", null)
		if typeof(ftrs) != TYPE_DICTIONARY:
			return where + ": rise_slide 'fill_trigger' must be an object"
		if str((ftrs as Dictionary).get("kind", "")) != "hero_cx":
			return where + ": rise_slide fill_trigger kind must be 'hero_cx'"
		var e_ftx := _req_num(ftrs as Dictionary, "x", where + ".fill_trigger", 0.0, true)
		if e_ftx != "":
			return e_ftx
		if float((ftrs as Dictionary)["x"]) < 0.0 or float((ftrs as Dictionary)["x"]) > 1280.0:
			return where + ": rise_slide fill_trigger 'x' outside 0..1280"
		if not ["left", "right"].has(str((ftrs as Dictionary).get("dir", ""))):
			return where + ": unknown rise_slide fill_trigger dir '" + str((ftrs as Dictionary).get("dir", "")) + "' (hard error)"
		var e_ffm := _req_num(ftrs as Dictionary, "feet_max", where + ".fill_trigger", 0.0, false)
		if e_ffm != "":
			return e_ffm
		if float((ftrs as Dictionary)["feet_max"]) < 0.0 or float((ftrs as Dictionary)["feet_max"]) > 720.0:
			return where + ": rise_slide fill_trigger 'feet_max' outside 0..720"
		if not ["left", "right"].has(str(p.get("slide_dir", ""))):
			return where + ": unknown rise_slide slide_dir '" + str(p.get("slide_dir", "")) + "' (hard error)"
		var trs: Variant = p.get("trigger", null)
		if typeof(trs) != TYPE_DICTIONARY:
			return where + ": rise_slide 'trigger' must be an object"
		if str((trs as Dictionary).get("kind", "")) != "hero_cx":
			return where + ": rise_slide trigger kind must be 'hero_cx'"
		var e_tx3 := _req_num(trs as Dictionary, "x", where + ".trigger", 0.0, true)
		if e_tx3 != "":
			return e_tx3
		if float((trs as Dictionary)["x"]) < 0.0 or float((trs as Dictionary)["x"]) > 1280.0:
			return where + ": rise_slide trigger 'x' outside 0..1280"
		if not ["left", "right"].has(str((trs as Dictionary).get("dir", ""))):
			return where + ": unknown rise_slide trigger dir '" + str((trs as Dictionary).get("dir", "")) + "' (hard error)"
		var e_fm := _req_num(trs as Dictionary, "feet_max", where + ".trigger", 0.0, false)
		if e_fm != "":
			return e_fm
		if float((trs as Dictionary)["feet_max"]) < 0.0 or float((trs as Dictionary)["feet_max"]) > 720.0:
			return where + ": rise_slide trigger 'feet_max' outside 0..720"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": rise_slide needs reset 'on_respawn'"
	elif kind == "pit_fill":
		# Door 19 D19-1 (04 Dec 2026, L091 only): a block that
		# is PARKED at rest (visible, solid — it is the walkway
		# surface over the slot), descends rigidly into the pit
		# on the hero-drop trigger, holds, then sinks away on the
		# hero-cx retract trigger. The data rect is the REST
		# block; pit_rect is the pit it fills. Shape + enum
		# validation here (the checker pins the exact shipped
		# values, and _validate_d19_fields pins them too).
		# Mirrors tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L091":
			return where + ": 'pit_fill' is scoped to L091 only"
		var pr: Variant = p.get("pit_rect", null)
		if typeof(pr) != TYPE_ARRAY or (pr as Array).size() != 4:
			return where + ": 'pit_rect' must be [x, y, w, h]"
		for v in (pr as Array):
			if not _is_num(v):
				return where + ": 'pit_rect' entries must be numbers"
		if float((pr as Array)[0]) < 0.0 or float((pr as Array)[1]) < 0.0 \
				or float((pr as Array)[0]) + float((pr as Array)[2]) > 1280.0 \
				or float((pr as Array)[1]) + float((pr as Array)[3]) > 720.0:
			return where + ": 'pit_rect' outside bounds"
		for f in ["fill_v", "sink_v"]:
			var e_pf2 := _req_num(p, f, where, 0.0, true)
			if e_pf2 != "":
				return e_pf2
			if float(p[f]) <= 0.0:
				return where + ": pit_fill '" + f + "' must be > 0"
		var e_ph2 := _req_num(p, "hold_s", where, 0.0, true)
		if e_ph2 != "":
			return e_ph2
		if float(p["hold_s"]) < 0.0:
			return where + ": pit_fill 'hold_s' must be >= 0"
		var ft: Variant = p.get("fill_trigger", null)
		if typeof(ft) != TYPE_DICTIONARY:
			return where + ": pit_fill 'fill_trigger' must be an object"
		if str((ft as Dictionary).get("kind", "")) != "hero_land_floor":
			return where + ": pit_fill fill_trigger kind must be 'hero_land_floor'"
		var e_dl := _req_num(ft as Dictionary, "delay_s", where + ".fill_trigger", 0.0, true)
		if e_dl != "":
			return e_dl
		if float((ft as Dictionary)["delay_s"]) < 0.0:
			return where + ": pit_fill fill_trigger 'delay_s' must be >= 0"
		var e_fy := _req_num(ft as Dictionary, "feet_y", where + ".fill_trigger", 0.0, false)
		if e_fy != "":
			return e_fy
		if float((ft as Dictionary)["feet_y"]) < 0.0 or float((ft as Dictionary)["feet_y"]) > 720.0:
			return where + ": pit_fill fill_trigger 'feet_y' outside 0..720"
		var rt: Variant = p.get("retract_trigger", null)
		if typeof(rt) != TYPE_DICTIONARY:
			return where + ": pit_fill 'retract_trigger' must be an object"
		if str((rt as Dictionary).get("kind", "")) != "hero_cx":
			return where + ": pit_fill retract_trigger kind must be 'hero_cx'"
		var e_rx := _req_num(rt as Dictionary, "x", where + ".retract_trigger", 0.0, true)
		if e_rx != "":
			return e_rx
		if float((rt as Dictionary)["x"]) < 0.0 or float((rt as Dictionary)["x"]) > 1280.0:
			return where + ": pit_fill retract_trigger 'x' outside 0..1280"
		var e_rf := _req_num(rt as Dictionary, "feet_max", where + ".retract_trigger", 0.0, false)
		if e_rf != "":
			return e_rf
		if float((rt as Dictionary)["feet_max"]) < 0.0 or float((rt as Dictionary)["feet_max"]) > 720.0:
			return where + ": pit_fill retract_trigger 'feet_max' outside 0..720"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": pit_fill needs reset 'on_respawn'"
	elif kind == "lever_slab":
		# Door 20 D20-1 (05 Dec 2026, L096 only): the sweeping
		# slab -- a 1484x334 bar rotating about `pivot` from
		# rest_angle_deg through sweep_deg at omega_deg_s.
		# Shape + range validation here (the exact shipped
		# values + mirror forms are pinned in
		# _validate_d20_fields and the checker). Mirrors
		# tools/check_levels.py _check_platform and
		# platform_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L096":
			return where + ": 'lever_slab' is scoped to L096 only"
		var pv: Variant = p.get("pivot", null)
		if typeof(pv) != TYPE_ARRAY or (pv as Array).size() != 2:
			return where + ": slab 'pivot' must be [x, y]"
		for _v in (pv as Array):
			if not _is_num(_v):
				return where + ": slab pivot entries must be numbers"
		for f in ["length", "tail_px", "thickness", "sweep_deg", "omega_deg_s", "rest_s", "first_rest_s", "hold_s"]:
			var e_sl := _req_num(p, f, where, 0.0, false)
			if e_sl != "":
				return e_sl
		if float(p["length"]) <= 0.0 or float(p["tail_px"]) < 0.0 or float(p["thickness"]) <= 0.0:
			return where + ": slab length/tail/thickness must be > 0"
		if float(p["sweep_deg"]) <= 0.0 or float(p["sweep_deg"]) > 180.0:
			return where + ": slab 'sweep_deg' outside 0..180"
		if absf(float(p["omega_deg_s"])) <= 0.0 or absf(float(p["omega_deg_s"])) > 60.0:
			return where + ": slab 'omega_deg_s' outside 0..60 (either sign)"
		if float(p["rest_s"]) < 0.0 or float(p["first_rest_s"]) < 0.0 or float(p["hold_s"]) < 0.0:
			return where + ": slab rest/first_rest/hold must be >= 0"
		if str(p.get("trigger", "")) != "load":
			return where + ": slab trigger must be 'load'"
		if str(p.get("crush", "")) != "leading":
			return where + ": slab crush must be 'leading'"
		if p.has("swept_rect"):
			var sr: Variant = p.get("swept_rect", null)
			if typeof(sr) != TYPE_ARRAY or (sr as Array).size() != 4:
				return where + ": slab 'swept_rect' must be [x, y, w, h]"
			for _v2 in (sr as Array):
				if not _is_num(_v2):
					return where + ": slab swept_rect entries must be numbers"
	elif kind == "lever_rotor":
		# Door 20 D20-1 (05 Dec 2026, L097 only): a rotating
		# bar (bar_len x bar_w) about `pivot` at omega_deg_s,
		# step-on triggered with a delay + ramp. Shape + range
		# validation here (exact values + mirror forms pinned
		# in _validate_d20_fields and the checker).
		if str(lv.get("id", "")) != "L097":
			return where + ": 'lever_rotor' is scoped to L097 only"
		var pv2: Variant = p.get("pivot", null)
		if typeof(pv2) != TYPE_ARRAY or (pv2 as Array).size() != 2:
			return where + ": rotor 'pivot' must be [x, y]"
		for _v in (pv2 as Array):
			if not _is_num(_v):
				return where + ": rotor pivot entries must be numbers"
		for f in ["omega_deg_s", "bar_len", "bar_w", "disc_r", "delay_s", "ramp_s"]:
			var e_ro := _req_num(p, f, where, 0.0, false)
			if e_ro != "":
				return e_ro
		if absf(float(p["omega_deg_s"])) <= 0.0 or absf(float(p["omega_deg_s"])) > 60.0:
			return where + ": rotor 'omega_deg_s' outside 0..60 (either sign)"
		if float(p["bar_len"]) <= 0.0 or float(p["bar_w"]) <= 0.0 or float(p["disc_r"]) <= 0.0:
			return where + ": rotor bar_len/bar_w/disc_r must be > 0"
		if float(p["delay_s"]) < 0.0 or float(p["ramp_s"]) < 0.0:
			return where + ": rotor delay_s/ramp_s must be >= 0"
		if str(p.get("trigger", "")) != "step_on":
			return where + ": rotor trigger must be 'step_on'"
	elif kind == "lever_square":
		# Door 20 D20-1 (05 Dec 2026, L098 only): three entries,
		# one per moving part, distinguished by `part`. Shape +
		# range validation here (exact values + mirror forms
		# pinned in _validate_d20_fields and the checker).
		if str(lv.get("id", "")) != "L098":
			return where + ": 'lever_square' is scoped to L098 only"
		var part := str(p.get("part", ""))
		if part == "square":
			var ct: Variant = p.get("centre", null)
			if typeof(ct) != TYPE_ARRAY or (ct as Array).size() != 2:
				return where + ": square 'centre' must be [x, y]"
			for _v in (ct as Array):
				if not _is_num(_v):
					return where + ": square centre entries must be numbers"
			for f in ["side", "corner_r", "period_s", "final_spin_deg_s", "delay_s", "reset_speed_deg_s"]:
				var e_sq := _req_num(p, f, where, 0.0, false)
				if e_sq != "":
					return e_sq
			if float(p["side"]) <= 0.0 or float(p["corner_r"]) < 0.0 or float(p["period_s"]) <= 0.0:
				return where + ": square side/corner_r/period_s must be > 0"
			if absf(float(p["final_spin_deg_s"])) <= 0.0 or absf(float(p["final_spin_deg_s"])) > 90.0:
				return where + ": square 'final_spin_deg_s' outside 0..90 (either sign)"
			if float(p["delay_s"]) < 0.0 or float(p["reset_speed_deg_s"]) <= 0.0:
				return where + ": square delay_s/reset_speed_deg_s must be >= 0 / > 0"
			var ex: Variant = p.get("extrema", null)
			if typeof(ex) != TYPE_ARRAY or (ex as Array).is_empty():
				return where + ": square 'extrema' must be a non-empty array"
			for pair in (ex as Array):
				if typeof(pair) != TYPE_ARRAY or (pair as Array).size() != 2:
					return where + ": square extrema entries must be [angle_deg, t_rel_s]"
				for _v in (pair as Array):
					if not _is_num(_v):
						return where + ": square extrema entries must be numbers"
			if str(p.get("trigger", "")) != "step_on":
				return where + ": square trigger must be 'step_on'"
			if str(p.get("reset", "")) != "respawn_rotate_back":
				return where + ": square reset must be 'respawn_rotate_back'"
		elif part == "shelf":
			for f in ["extend_v", "max_left", "start_delay_s"]:
				var e_sh := _req_num(p, f, where, 0.0, false)
				if e_sh != "":
					return e_sh
			if float(p["extend_v"]) <= 0.0:
				return where + ": shelf 'extend_v' must be > 0"
			if float(p["max_left"]) < 0.0 or float(p["max_left"]) > 1280.0:
				return where + ": shelf 'max_left' outside 0..1280"
			if float(p["start_delay_s"]) < 0.0:
				return where + ": shelf 'start_delay_s' must be >= 0"
		elif part == "ramp":
			var rf: Variant = p.get("from", null)
			var rt3: Variant = p.get("to", null)
			if typeof(rf) != TYPE_ARRAY or (rf as Array).size() != 2:
				return where + ": ramp 'from' must be [x, y]"
			if typeof(rt3) != TYPE_ARRAY or (rt3 as Array).size() != 2:
				return where + ": ramp 'to' must be [x, y]"
			for _v in (rf as Array):
				if not _is_num(_v):
					return where + ": ramp 'from' entries must be numbers"
			for _v in (rt3 as Array):
				if not _is_num(_v):
					return where + ": ramp 'to' entries must be numbers"
			# Door 20 fix round 1 (F-LA2): rotation fields replace
			# the telescoping extend_s / retract_s.
			for f in ["thickness", "trigger_cx", "rotate_to_deg", "rotate_speed_deg_s", "retract_delay_s"]:
				var e_ra := _req_num(p, f, where, 0.0, false)
				if e_ra != "":
					return e_ra
			if float(p["thickness"]) <= 0.0:
				return where + ": ramp 'thickness' must be > 0"
			if float(p["trigger_cx"]) < 0.0 or float(p["trigger_cx"]) > 1280.0:
				return where + ": ramp 'trigger_cx' outside 0..1280"
			if absf(float(p["rotate_to_deg"])) <= 0.0 or absf(float(p["rotate_to_deg"])) > 90.0:
				return where + ": ramp 'rotate_to_deg' outside 0..90 (either sign)"
			if float(p["rotate_speed_deg_s"]) <= 0.0 or float(p["retract_delay_s"]) < 0.0:
				return where + ": ramp rotate_speed_deg_s/retract_delay_s must be > 0 / >= 0"
		else:
			return where + ": lever_square part must be 'square' / 'shelf' / 'ramp' (hard error)"
	elif kind == "lever_bridge":
		# Door 20 D20-1 (05 Dec 2026, L099 only): the sliding +
		# dropping bar. Shape + range validation here (exact
		# values + mirror forms pinned in _validate_d20_fields
		# and the checker).
		if str(lv.get("id", "")) != "L099":
			return where + ": 'lever_bridge' is scoped to L099 only"
		for f in ["rest_cx", "slide_target_cx", "slide_v", "pause_s", "drop_px", "drop_s", "hold_s", "hold_min_s", "hero_bottom_min_s", "retract_s"]:
			var e_br := _req_num(p, f, where, 0.0, false)
			if e_br != "":
				return e_br
		if float(p["rest_cx"]) < 0.0 or float(p["rest_cx"]) > 1280.0:
			return where + ": bridge 'rest_cx' outside 0..1280"
		if float(p["slide_target_cx"]) < 0.0 or float(p["slide_target_cx"]) > 1280.0:
			return where + ": bridge 'slide_target_cx' outside 0..1280"
		if float(p["slide_v"]) <= 0.0 or float(p["pause_s"]) < 0.0:
			return where + ": bridge slide_v/pause_s must be > 0 / >= 0"
		if float(p["drop_px"]) <= 0.0 or float(p["drop_s"]) <= 0.0:
			return where + ": bridge drop_px/drop_s must be > 0"
		if float(p["hold_s"]) <= 0.0 or float(p["hold_min_s"]) < 0.0 or float(p["hero_bottom_min_s"]) < 0.0 or float(p["retract_s"]) <= 0.0:
			return where + ": bridge hold_s/hold_min_s/hero_bottom_min_s/retract_s must be > 0 / >= 0 / >= 0 / > 0"
		if float(p["hold_min_s"]) > float(p["hold_s"]):
			return where + ": bridge hold_min_s must be <= hold_s"
		var trg2: Variant = p.get("trigger", null)
		if typeof(trg2) != TYPE_DICTIONARY:
			return where + ": bridge trigger must be an object"
		if str((trg2 as Dictionary).get("kind", "")) != "hero_cx":
			return where + ": bridge trigger kind must be 'hero_cx'"
		var e_tx := _req_num(trg2 as Dictionary, "x", where + ".trigger", 0.0, true)
		if e_tx != "":
			return e_tx
		if float((trg2 as Dictionary)["x"]) < 0.0 or float((trg2 as Dictionary)["x"]) > 1280.0:
			return where + ": bridge trigger 'x' outside 0..1280"
		if str((trg2 as Dictionary).get("dir", "")) != "left" and str((trg2 as Dictionary).get("dir", "")) != "right":
			return where + ": bridge trigger dir must be 'left' / 'right'"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": bridge reset must be 'on_respawn'"
		if p.has("swept_rect"):
			var sr2: Variant = p.get("swept_rect", null)
			if typeof(sr2) != TYPE_ARRAY or (sr2 as Array).size() != 4:
				return where + ": bridge 'swept_rect' must be [x, y, w, h]"
			for _v2 in (sr2 as Array):
				if not _is_num(_v2):
					return where + ": bridge swept_rect entries must be numbers"
	elif kind == "lever_swing":
		# Door 20 D20-1 (05 Dec 2026, L100 only): the
		# formation-follow bars + the hubs-only entry. Shape +
		# range validation here (exact values + mirror forms
		# pinned in _validate_d20_fields and the checker).
		if str(lv.get("id", "")) != "L100":
			return where + ": 'lever_swing' is scoped to L100 only"
		var bi := int(p.get("bar_index", -99))
		if bi < -1 or bi > 5:
			return where + ": swing 'bar_index' outside -1..5"
		if int(p.get("bar_count", 0)) != 6:
			return where + ": swing 'bar_count' must be 6"
		var hubs: Variant = p.get("hubs", null)
		if typeof(hubs) != TYPE_ARRAY or (hubs as Array).size() != 6:
			return where + ": swing 'hubs' must be six [x, y] points"
		for hp in (hubs as Array):
			if typeof(hp) != TYPE_ARRAY or (hp as Array).size() != 2:
				return where + ": swing hub entries must be [x, y]"
			for _v in (hp as Array):
				if not _is_num(_v):
					return where + ": swing hub entries must be numbers"
		for f in ["bar_len", "bar_w", "disc_r", "tilt_max_deg", "track_speed_max", "delay_s"]:
			var e_sw := _req_num(p, f, where, 0.0, false)
			if e_sw != "":
				return e_sw
		if float(p["bar_len"]) <= 0.0 or float(p["bar_w"]) <= 0.0 or float(p["disc_r"]) <= 0.0:
			return where + ": swing bar_len/bar_w/disc_r must be > 0"
		if float(p["tilt_max_deg"]) < 0.0 or float(p["tilt_max_deg"]) > 60.0:
			return where + ": swing 'tilt_max_deg' outside 0..60"
		if float(p["track_speed_max"]) <= 0.0:
			return where + ": swing 'track_speed_max' must be > 0"
		if float(p["delay_s"]) < 0.0:
			return where + ": swing 'delay_s' must be >= 0"
		if str(p.get("trigger", "")) != "step_on":
			return where + ": swing trigger must be 'step_on'"
		if str(p.get("reset", "")) != "on_respawn":
			return where + ": swing reset must be 'on_respawn'"
		if p.has("hubs_only") and not (p["hubs_only"] is bool):
			return where + ": swing 'hubs_only' must be a bool"
		if bool(p.get("hubs_only", false)) != (bi == -1):
			return where + ": swing 'hubs_only' must be true exactly when bar_index is -1"

	elif kind == "soko_box":
		# Door 21 (06 Dec 2026, L101/L103): a static 44x46 push
		# box -- the staircase step / H6 spawn platform. No extra
		# fields (the exact rects are pinned in
		# _validate_d21_fields and the checker).
		if str(lv.get("id", "")) != "L101" and str(lv.get("id", "")) != "L103":
			return where + ": 'soko_box' is scoped to L101/L103 only"
	elif kind == "soko_disc":
		# Door 21 (06 Dec 2026, L102 only): a 48x48 rolling disc
		# -- the corridor-merge step (top safe, sides lethal).
		# No extra fields (exact rects pinned in
		# _validate_d21_fields and the checker).
		if str(lv.get("id", "")) != "L102":
			return where + ": 'soko_disc' is scoped to L102 only"
	elif kind == "soko_sweep":
		# Door 21 (06 Dec 2026, L103 only): a 192-diameter rising
		# disc -- two rows, two-phase rise, rest rects breach
		# y720 by design (D21-19). No extra fields (exact rects
		# pinned in _validate_d21_fields and the checker).
		if str(lv.get("id", "")) != "L103":
			return where + ": 'soko_sweep' is scoped to L103 only"
	elif kind == "soko_lift":
		# Door 21 (06 Dec 2026, L105 only): the 44x46 lift box --
		# 48-px steps at 160 px/s, push bursts at 150 px/s. No
		# extra fields (exact rect pinned in _validate_d21_fields
		# and the checker).
		if str(lv.get("id", "")) != "L105":
			return where + ": 'soko_lift' is scoped to L105 only"
	elif kind == "reveal_panel":
		# Door 21 (06 Dec 2026, L102 only): a dark cover that
		# retracts on hero proximity -- no collision shape. No
		# extra fields (exact rects pinned in _validate_d21_fields
		# and the checker).
		if str(lv.get("id", "")) != "L102":
			return where + ": 'reveal_panel' is scoped to L102 only"
	elif kind == "climb_shaft":
		# Door 21 (06 Dec 2026, L102 only): a ladder-like climb
		# zone (48-px constant-speed rises) -- no shape, no draw.
		# No extra fields (exact rects pinned in
		# _validate_d21_fields and the checker).
		if str(lv.get("id", "")) != "L102":
			return where + ": 'climb_shaft' is scoped to L102 only"

	# Door 22 (09 Dec 2026): the Bomb-door platform branches
	# (bomb_product / bomb_bar / crumble_bar). Inserted after the
	# soko branches, before spring. Mirrors
	# tools/check_levels.py _check_platform -- the two must
	# never drift.
	elif kind == "bomb_product":
		# Door 22 (09 Dec 2026, L107 only): a bomb that lands and
		# persists as a standable pot (safe top, lethal side). The
		# runtime enables it only after its wave lands. Exact
		# rects + law fields pinned in _validate_d22_fields and
		# the checker.
		if str(lv.get("id", "")) != "L107":
			return where + ": 'bomb_product' is scoped to L107 only"
		if str(p.get("persist_until", "")) != "touched_or_reset":
			return where + ": bomb_product persist_until must be 'touched_or_reset'"
		if p.has("reset_on_death") and not (p["reset_on_death"] is bool):
			return where + ": bomb_product reset_on_death must be a boolean"
		if not bool(p.get("top_safe", false)):
			return where + ": bomb_product top_safe must be true"
		if not bool(p.get("side_lethal", false)):
			return where + ": bomb_product side_lethal must be true"
		if not bool(p.get("one_way", false)):
			return where + ": bomb_product must be one_way"
		if p.has("size"):
			var sz: Variant = p["size"]
			if typeof(sz) != TYPE_ARRAY or (sz as Array).size() != 2 or not _is_num((sz as Array)[0]) or not _is_num((sz as Array)[1]) or not (float((sz as Array)[0]) > 0.0 and float((sz as Array)[1]) > 0.0):
				return where + ": bomb_product size must be [w, h] of positive numbers"
		# The wave spawn cx set (from this level's bomb_row waves).
		var _spawn_cx: Array = []
		for _h in (lv.get("hazards", []) as Array):
			if typeof(_h) == TYPE_DICTIONARY and str((_h as Dictionary).get("type", "")) == "bomb_row":
				for _w in ((_h as Dictionary).get("waves", []) as Array):
					if typeof(_w) == TYPE_DICTIONARY:
						for _c in ((_w as Dictionary).get("cx", []) as Array):
							_spawn_cx.append(_c)
		var prods: Variant = p.get("products")
		if typeof(prods) != TYPE_ARRAY or (prods as Array).is_empty():
			return where + ": bomb_product needs a non-empty 'products' list"
		for pr in (prods as Array):
			if typeof(pr) != TYPE_DICTIONARY or not (pr as Dictionary).has("cx") or not (pr as Dictionary).has("top_y"):
				return where + ": each product needs {wave, cx, top_y, stand}"
			var prd: Dictionary = pr
			if not _spawn_cx.has(prd["cx"]):
				return where + ": product cx %s is not a bomb_row wave spawn cx" % str(prd["cx"])
			if not _is_num(prd.get("top_y")):
				return where + ": product top_y must be numeric"
		if p.has("no_product_cx"):
			var npc: Variant = p["no_product_cx"]
			if typeof(npc) != TYPE_ARRAY:
				return where + ": 'no_product_cx' must be a list of cx values"
			for c in (npc as Array):
				if not _is_num(c):
					return where + ": 'no_product_cx' must be a list of cx values"
				if not _spawn_cx.has(c):
					return where + ": no_product_cx %s is not a bomb_row wave spawn cx" % str(c)

	elif kind == "bomb_bar":
		# Door 22 (09 Dec 2026, L106 only): the bar the hero
		# triggers to split (half-centres 254/446). Rises at
		# each rise_t from y428 to y352 over 0.6 s; bombs that
		# hit it become 94x92 explosion squares (0.3 s,
		# lethal). The rest rect is the RISEN position
		# (D22-DATA-50) -- the runtime hides it at load and
		# rises it per wave. Exact rect + law fields pinned in
		# _validate_d22_fields and the checker.
		if str(lv.get("id", "")) != "L106":
			return where + ": 'bomb_bar' is scoped to L106 only"
		var e_bb := _req_num(p, "rise_duration", where, 0.0, true)
		if e_bb != "":
			return e_bb
		var rt: Variant = p.get("rise_t")
		if typeof(rt) != TYPE_ARRAY or (rt as Array).is_empty():
			return where + ": bomb_bar rise_t must be a non-empty list of times >= 0"
		for k in range((rt as Array).size()):
			if not _is_num((rt as Array)[k]) or float((rt as Array)[k]) < 0.0:
				return where + ": bomb_bar rise_t must be a non-empty list of times >= 0"
			if k > 0 and not float((rt as Array)[k]) > float((rt as Array)[k - 1]):
				return where + ": bomb_bar rise_t must be strictly increasing"
		if p.has("explode_on_hit") and not (p["explode_on_hit"] is bool):
			return where + ": bomb_bar explode_on_hit must be a boolean"
		if p.has("explosion_size"):
			var ex: Variant = p["explosion_size"]
			if typeof(ex) != TYPE_ARRAY or (ex as Array).size() != 2 or not _is_num((ex as Array)[0]) or not _is_num((ex as Array)[1]) or not (float((ex as Array)[0]) > 0.0 and float((ex as Array)[1]) > 0.0):
				return where + ": bomb_bar explosion_size must be [w, h] of positive numbers"
		var e_ed := _req_num(p, "explosion_duration", where, 0.0, true)
		if e_ed != "":
			return e_ed
		if str(p.get("split_trigger", "")) != "hero_under_centre" and str(p.get("split_trigger", "")) != "wave_number":
			return where + ": bomb_bar split_trigger must be 'hero_under_centre' or 'wave_number'"
		if p.has("split_half_centres"):
			var shc: Variant = p["split_half_centres"]
			if typeof(shc) != TYPE_ARRAY or (shc as Array).size() != 2 or not _is_num((shc as Array)[0]) or not _is_num((shc as Array)[1]):
				return where + ": bomb_bar split_half_centres must be [a, b]"
			elif _is_num(p.get("x")) and _is_num(p.get("w")) and absf((float((shc as Array)[0]) + float((shc as Array)[1])) / 2.0 - (float(p["x"]) + float(p["w"]) / 2.0)) > 4.0:
				return where + ": bomb_bar split_half_centres must be symmetric about the bar centre"
		if p.has("split_t"):
			var st: Variant = p["split_t"]
			if typeof(st) != TYPE_ARRAY or (st as Array).is_empty():
				return where + ": bomb_bar split_t must be a non-empty list of times >= 0"
			for t in (st as Array):
				if not _is_num(t) or float(t) < 0.0:
					return where + ": bomb_bar split_t must be a non-empty list of times >= 0"

	elif kind == "crumble_bar":
		# Door 22 (09 Dec 2026, L110 only): a bar that crumbles
		# from both ends toward its centre after the hero leaves
		# (leave_to_gone / shrink_duration / remnant_linger per
		# bar), or the ceiling bar (a visual timer bar, no
		# collision, gone at 7.0 s). The rest rects are pinned
		# in _validate_d22_fields and the checker.
		if str(lv.get("id", "")) != "L110":
			return where + ": 'crumble_bar' is scoped to L110 only"
		if str(p.get("crumble_on", "")) != "hero_leaves" and not p.has("ceiling_bar"):
			return where + ": crumble_bar crumble_on must be 'hero_leaves'"
		if p.has("ceiling_bar"):
			var cb: Variant = p["ceiling_bar"]
			if typeof(cb) != TYPE_DICTIONARY:
				return where + ": 'ceiling_bar' must be an object"
			var cbd: Dictionary = cb
			for f in ["timer_start", "shrink_duration", "gone_at"]:
				var e_cb := _req_num(cbd, f, where, 0.0, true)
				if e_cb != "":
					return e_cb
			if _is_num(cbd.get("timer_start")) and _is_num(cbd.get("gone_at")) and not float(cbd["gone_at"]) > float(cbd["timer_start"]):
				return where + ": ceiling_bar gone_at must be > timer_start"
			if _is_num(cbd.get("timer_start")) and _is_num(cbd.get("shrink_duration")) and _is_num(cbd.get("gone_at")) and absf(float(cbd["timer_start"]) + float(cbd["shrink_duration"]) - float(cbd["gone_at"])) > 0.05:
				return where + ": ceiling_bar timer_start + shrink_duration must equal gone_at"
			if cbd.has("reset_on_death") and not (cbd["reset_on_death"] is bool):
				return where + ": ceiling_bar reset_on_death must be a boolean"
			if p.has("bar") or p.has("leave_to_gone") or p.has("shrink_duration") or p.has("remnant_linger"):
				return where + ": the ceiling crumble_bar carries no leave arrays or bar number"
			return ""
		elif p.has("bar"):
			var n_bars := 0
			for _q in (lv.get("platforms", []) as Array):
				if typeof(_q) == TYPE_DICTIONARY and str((_q as Dictionary).get("kind", "")) == "crumble_bar" and (_q as Dictionary).has("bar"):
					n_bars += 1
			if not _is_num(p.get("bar")) or not (1 <= int(p["bar"]) and int(p["bar"]) <= 4):
				return where + ": crumble_bar bar must be 1..4"
			for f in ["leave_to_gone", "shrink_duration", "remnant_linger"]:
				var v: Variant = p.get(f)
				if typeof(v) != TYPE_ARRAY or (v as Array).size() != n_bars:
					return where + ": crumble_bar '%s' must be a list of %d positive numbers" % [f, n_bars]
				for x in (v as Array):
					if not _is_num(x) or float(x) <= 0.0:
						return where + ": crumble_bar '%s' must be a list of %d positive numbers" % [f, n_bars]
			var ltg: Array = p["leave_to_gone"]
			var shd: Array = p["shrink_duration"]
			var rml: Array = p["remnant_linger"]
			if ltg.size() == shd.size() and shd.size() == rml.size() and rml.size() == n_bars:
				for k in range(n_bars):
					if not float(shd[k]) < float(ltg[k]):
						return where + ": crumble_bar shrink_duration[%d] must be < leave_to_gone[%d]" % [k, k]
					if absf(float(shd[k]) + float(rml[k]) - float(ltg[k])) > 0.5:
						return where + ": crumble_bar shrink_duration[%d] + remnant_linger[%d] must equal leave_to_gone[%d] (+-0.5)" % [k, k, k]
			var e_r := _req_num(p, "remnant_px", where, 0.0, true)
			if e_r != "":
				return e_r
			if str(p.get("crumble_from", "")) != "both_ends":
				return where + ": crumble_bar crumble_from must be 'both_ends'"
			if str(p.get("crumble_to", "")) != "centre":
				return where + ": crumble_bar crumble_to must be 'centre'"
			if p.has("reset_on_death") and not (p["reset_on_death"] is bool):
				return where + ": crumble_bar reset_on_death must be a boolean"
		else:
			return where + ": crumble_bar needs either 'bar' (a crumbling bar) or 'ceiling_bar' (the ceiling bar)"

	# Door 23 (10 Dec 2026): the Bullets-door platform branches
	# (spring_pad / dash_row / proximity_gate). Inserted after the
	# bomb branches, before spring. Mirrors
	# tools/check_levels.py _check_platform -- the two must
	# never drift.
	elif kind == "spring_pad":
		# Door 23 D23-4 (10 Dec 2026): the T-spring launch trigger
		# -- NOT the Door-7 `spring` kind. The hero falls THROUGH
		# the bar (no collision shape) and the launch fires on the
		# downward crossing of the bar-top plane (DESIGN-SPEC rev. 3
		# section 4). Exact rects + law fields pinned in
		# _validate_d23_fields and the checker.
		if str(lv.get("id", "")) != "L114" and str(lv.get("id", "")) != "L115":
			return where + ": 'spring_pad' is scoped to L114/L115 only"
		for f in ["bar", "stem", "colour", "launch_vy_px_s", "pop_up"]:
			if not p.has(f):
				return where + ": spring_pad missing '" + f + "' (hard error)"
		for f in ["bar", "stem"]:
			var v: Variant = p[f]
			if typeof(v) != TYPE_ARRAY or (v as Array).size() != 4 or not _is_num((v as Array)[0]) or not _is_num((v as Array)[1]) or not _is_num((v as Array)[2]) or not _is_num((v as Array)[3]):
				return where + ": spring_pad '" + f + "' must be [x, y, w, h]"
		var e_lv := _req_num(p, "launch_vy_px_s", where, 0.0, false)
		if e_lv != "":
			return e_lv
		if not (-1150.0 <= float(p["launch_vy_px_s"]) and float(p["launch_vy_px_s"]) <= -1000.0):
			return where + ": spring_pad 'launch_vy_px_s' must be in [-1150, -1000] (D23-4: -1020 L114, -1100 L115)"
		if not (p["pop_up"] is bool):
			return where + ": spring_pad 'pop_up' must be a boolean"
		# The bar rect must equal the platform rect (the platform
		# rect IS the bar; the stem hangs below it).
		if _is_num(p.get("x")) and _is_num(p.get("y")) and _is_num(p.get("w")) and _is_num(p.get("h")):
			var bar: Array = p["bar"]
			if not (is_equal_approx(float(bar[0]), float(p["x"])) and is_equal_approx(float(bar[1]), float(p["y"])) and is_equal_approx(float(bar[2]), float(p["w"])) and is_equal_approx(float(bar[3]), float(p["h"]))):
				return where + ": spring_pad bar must equal the platform rect"

	elif kind == "dash_row":
		# Door 23 D23-3 (10 Dec 2026): a standable one-way dash row
		# -- the data rect is the row bounding box, the segments are
		# the standable dashes (15 px hero always spans >= 1 dash).
		# Exact rects + law fields pinned in _validate_d23_fields
		# and the checker. Door 24 D24 (10 Dec 2026): REUSED
		# field-for-field by L119 (the dash-row tower); the
		# L119 rects + law fields are pinned in
		# _validate_d24_fields and the checker. Door 25 D25
		# (11 Dec 2026, fix cycle 1): REUSED by L121-L125, one
		# entry PER SEGMENT (D25-DATA-8: the D23/D24 bounding-box
		# form would make the L124 shafts solid and catch L121's
		# death-1 fall on an invisible middle span); the per-segment
		# rects + law fields are pinned in _validate_d25_fields
		# and the checker. The runtime dropped every D25 row until
		# this scope extension (autopilot run 1: 0/5).
		if str(lv.get("id", "")) != "L114" and str(lv.get("id", "")) != "L119" and str(lv.get("id", "")) not in ["L121", "L122", "L123", "L124", "L125"]:
			return where + ": 'dash_row' is scoped to L114/L119/L121-L125 only"
		for f in ["row_y", "segments", "dash_colour", "dash_h"]:
			if not p.has(f):
				return where + ": dash_row missing '" + f + "' (hard error)"
		if not bool(p.get("one_way", false)):
			return where + ": dash_row must be one_way"
		var e_ry := _req_num(p, "row_y", where, 0.0, false)
		if e_ry != "":
			return e_ry
		if _is_num(p.get("y")) and _is_num(p.get("row_y")) and not is_equal_approx(float(p["row_y"]), float(p["y"])):
			return where + ": dash_row row_y must equal the platform rect y"
		var segs: Variant = p["segments"]
		if typeof(segs) != TYPE_ARRAY or (segs as Array).is_empty():
			return where + ": dash_row segments must be non-empty"
		for seg in (segs as Array):
			if typeof(seg) != TYPE_DICTIONARY or not _is_num((seg as Dictionary).get("x0")) or not _is_num((seg as Dictionary).get("x1")) or not (0.0 <= float((seg as Dictionary)["x0"]) and float((seg as Dictionary)["x0"]) < float((seg as Dictionary)["x1"]) and float((seg as Dictionary)["x1"]) <= 1280.0):
				return where + ": dash_row segments need {x0, x1} with 0 <= x0 < x1 <= 1280 (hard error)"
		var e_dh := _req_num(p, "dash_h", where, 1.0, false)
		if e_dh != "":
			return e_dh

	elif kind == "proximity_gate":
		# Door 23 (10 Dec 2026): the L114 proximity gate -- NOT
		# solid, NOT a gun; it fades out as the hero cx crosses
		# vanish_cx (fade midpoint 930, D23 rev. 3 N5) and reappears
		# on respawn. Exact rect + law fields pinned in
		# _validate_d23_fields and the checker.
		if str(lv.get("id", "")) != "L114":
			return where + ": 'proximity_gate' is scoped to L114 only"
		for f in ["vanish_cx", "reappear_on_respawn", "solid_while_present"]:
			if not p.has(f):
				return where + ": proximity_gate missing '" + f + "' (hard error)"
		var e_vc := _req_num(p, "vanish_cx", where, 0.0, false)
		if e_vc != "":
			return e_vc
		if not (p["reappear_on_respawn"] is bool):
			return where + ": proximity_gate 'reappear_on_respawn' must be a boolean"
		if str(p.get("solid_while_present", "")) != "unproven":
			return where + ": proximity_gate 'solid_while_present' must be 'unproven'"


	elif kind == "spring":
		# Door-7 spring (28 Nov 2026, DESIGN-SPEC rev. 2 §2/§8,
		# decisions D7-1/D7-2). Mirrors tools/check_levels.py
		# _check_platform spring branch -- the two must never drift.
		# `travel` on a spring is rejected ABOVE by the move_mode
		# block (C-6: `travel` collides with the moving field, so a
		# spring carrying it is a hard error, never silently
		# accepted) -- no travel check here (it would be dead code).
		var st := str(p.get("subtype", ""))
		if not ["static", "piston", "ferry", "glider", "column", "hanging"].has(st):
			return where + ": unknown spring subtype '" + st + "' (hard error)"
		var e_lv := _req_num(p, "launch_velocity", where, 0.0, true)
		if e_lv != "":
			return e_lv
		if float(p["launch_velocity"]) <= 0.0:
			return where + ": 'launch_velocity' must be > 0"
		var e_ex := _req_num(p, "extension", where, 0.0, true)
		if e_ex != "":
			return e_ex
		for f in ["stem_x", "stem_w", "stem_bottom"]:
			if p.has(f):
				var e_sf := _req_num(p, f, where, 0.0, false)
				if e_sf != "":
					return e_sf
		if p.has("hidden") and not (p["hidden"] is bool):
			return where + ": 'hidden' must be a bool (hard error)"
		if p.has("trigger_x"):
			var e_tx := _req_num(p, "trigger_x", where, 0.0, false)
			if e_tx != "":
				return e_tx
			if float(p["trigger_x"]) < 0.0 or float(p["trigger_x"]) > 1280.0:
				return where + ": 'trigger_x' outside 0..1280"
		if st == "static":
			for f in ["stem_x", "stem_w", "stem_bottom"]:
				if not p.has(f):
					return where + ": static spring needs '" + f + "' (hard error)"
		elif st == "piston":
			for f in ["column_x", "column_w", "column_top"]:
				var e_pf := _req_num(p, f, where, 0.0, false)
				if e_pf != "":
					return e_pf
			if not p.has("trigger_x"):
				return where + ": piston spring needs 'trigger_x' (hard error)"
		elif st == "ferry":
			for f in ["stem_x", "stem_w", "stem_bottom", "rest_x", "far_x"]:
				var e_ff := _req_num(p, f, where, 0.0, false)
				if e_ff != "":
					return e_ff
			for f in ["speed_right", "speed_left"]:
				var e_fs := _req_num(p, f, where, 0.0, true)
				if e_fs != "":
					return e_fs
				if float(p[f]) <= 0.0:
					return where + ": '" + f + "' must be > 0"
			if float(p["far_x"]) <= float(p["rest_x"]):
				return where + ": 'far_x' must be > 'rest_x'"
		elif st == "glider":
			for f in ["dock_x", "appear_x"]:
				var e_gf := _req_num(p, f, where, 0.0, false)
				if e_gf != "":
					return e_gf
			var e_gs := _req_num(p, "glide_speed", where, 0.0, true)
			if e_gs != "":
				return e_gs
			if float(p["glide_speed"]) <= 0.0:
				return where + ": 'glide_speed' must be > 0"
			if p.has("appear_when") and str(p["appear_when"]) != "ferry_at_far_end":
				return where + ": unknown appear_when '" + str(p["appear_when"]) + "' (hard error)"
		elif st == "column":
			for f in ["column_x", "column_w", "column_top", "left_x"]:
				var e_cf := _req_num(p, f, where, 0.0, false)
				if e_cf != "":
					return e_cf
			var e_cs := _req_num(p, "slide_speed", where, 0.0, true)
			if e_cs != "":
				return e_cs
			if float(p["slide_speed"]) <= 0.0:
				return where + ": 'slide_speed' must be > 0"
			if p.has("slide_trigger") and str(p["slide_trigger"]) != "hero_enters_shaft":
				return where + ": unknown slide_trigger '" + str(p["slide_trigger"]) + "' (hard error)"
			if p.has("reset") and str(p["reset"]) != "on_respawn":
				return where + ": unknown reset '" + str(p["reset"]) + "' (hard error)"
		elif st == "hanging":
			for f in ["block_x", "block_w", "block_bottom"]:
				var e_hf := _req_num(p, f, where, 0.0, false)
				if e_hf != "":
					return e_hf
			if p.has("rack") and str(p["rack"]) != "shared":
				return where + ": unknown rack '" + str(p["rack"]) + "' (hard error)"
			for f in ["rack_step", "rack_speed"]:
				var e_hs := _req_num(p, f, where, 0.0, true)
				if e_hs != "":
					return e_hs
				if float(p[f]) <= 0.0:
					return where + ": '" + f + "' must be > 0"
	elif kind == "warp":
		# Door-8 warp (29 Nov 2026, DESIGN-SPEC rev. 2.1 §2/§8,
		# decisions D8-1/D8-13). Mirrors tools/check_levels.py
		# _check_platform warp branch -- the two must never drift.
		# A warp is a non-solid teleport pad: no collision shape,
		# drawn as a concentric-square spiral in platform colour.
		var wst := str(p.get("subtype", ""))
		if not ["static", "dropper", "slider", "stepper", "consumer", "roamer", "sweeper"].has(wst):
			return where + ": unknown warp subtype '" + wst + "' (hard error)"
		if p.has("reset") and str(p["reset"]) != "on_respawn":
			return where + ": unknown reset '" + str(p["reset"]) + "' (hard error)"
		if p.has("opens_shaft") and not (p["opens_shaft"] is bool):
			return where + ": 'opens_shaft' must be a bool (hard error)"
		# Exits: a dropper has NO exit (pure decoy, D8-13(a));
		# a stepper uses exit_offset_x + exit_y instead of an
		# exit point; every other subtype needs exit_x/exit_y.
		if wst == "dropper":
			# Null counts as absent: the B dropper transcribes
			# exit_x/exit_y as null (DESIGN-SPEC §6), and
			# Dictionary.has() is true for a null-valued key.
			if p.get("exit_x") != null or p.get("exit_y") != null or p.get("exit_x_far") != null or p.get("exit_y_far") != null:
				return where + ": dropper warp must not carry an exit (hard error)"
			var e_dd := _req_num(p, "drop_speed", where, 0.0, true)
			if e_dd != "":
				return e_dd
			if float(p["drop_speed"]) <= 0.0:
				return where + ": 'drop_speed' must be > 0"
			if p.has("drop_trigger") and str(p["drop_trigger"]) != "hero_falling_near":
				return where + ": unknown drop_trigger '" + str(p["drop_trigger"]) + "' (hard error)"
		elif wst == "stepper":
			if p.has("exit_x") or p.has("exit_x_far"):
				return where + ": stepper warp must not carry 'exit_x' (uses exit_offset_x) (hard error)"
			var e_so := _req_num(p, "exit_offset_x", where, 0.0, false)
			if e_so != "":
				return e_so
			var e_sy := _req_num(p, "exit_y", where, 0.0, false)
			if e_sy != "":
				return e_sy
			if float(p["exit_y"]) < 0.0 or float(p["exit_y"]) > 720.0:
				return where + ": 'exit_y' outside 0..720"
			var e_ss := _req_num(p, "step", where, 0.0, true)
			if e_ss != "":
				return e_ss
			if float(p["step"]) <= 0.0:
				return where + ": 'step' must be > 0"
			var slots: Variant = p.get("slots", null)
			if typeof(slots) != TYPE_ARRAY or (slots as Array).size() < 2:
				return where + ": stepper needs 'slots' (array, >= 2)"
			for s in slots:
				if not _is_num(s):
					return where + ": 'slots' entries must be numbers"
		elif wst == "sweeper":
			# Door 16 D16-11 (02 Dec 2026): the L078 SPB moving
			# warp -- validates LIKE `stepper` (exit_offset_x +
			# exit_y required, exit_x / exit_x_far absent) PLUS its
			# movement fields; a stepper also requires `step` +
			# `slots` (>= 2) and SPB has no slots (one-way mover,
			# never returns). Null counts as absent (the SPB
			# transcribes exit_x/exit_y as null). Scoped to L078
			# only. Mirrors tools/check_levels.py _check_platform
			# -- the two must never drift.
			if str(lv.get("id", "")) != "L078":
				return where + ": 'sweeper' is scoped to L078 only"
			if p.get("exit_x") != null or p.get("exit_x_far") != null:
				return where + ": sweeper warp must not carry 'exit_x' (uses exit_offset_x) (hard error)"
			var e_so2 := _req_num(p, "exit_offset_x", where, 0.0, false)
			if e_so2 != "":
				return e_so2
			var e_sy2 := _req_num(p, "exit_y", where, 0.0, false)
			if e_sy2 != "":
				return e_sy2
			if float(p["exit_y"]) < 0.0 or float(p["exit_y"]) > 720.0:
				return where + ": 'exit_y' outside 0..720"
			var path: Variant = p.get("path", null)
			if typeof(path) != TYPE_DICTIONARY:
				return where + ": sweeper needs 'path' {x_from, x_to} (hard error)"
			for f in ["x_from", "x_to"]:
				var e_pf := _req_num(path, f, where + ".path", 0.0, false)
				if e_pf != "":
					return e_pf
				if float((path as Dictionary)[f]) < 0.0 or float((path as Dictionary)[f]) > 1280.0:
					return where + ": 'path." + f + "' outside 0..1280"
			if float((path as Dictionary)["x_from"]) > float((path as Dictionary)["x_to"]):
				return where + ": 'path.x_from' must be <= 'path.x_to'"
			var e_sp2 := _req_num(p, "speed_px_s", where, 0.0, true)
			if e_sp2 != "":
				return e_sp2
			if float(p["speed_px_s"]) <= 0.0:
				return where + ": 'speed_px_s' must be > 0"
		elif wst == "static" and p.get("exit_x") == null and p.get("exit_y") == null and p.get("exit_unmeasured") == true:
			# Door 16 D16-12 (02 Dec 2026): the L078 SPT static
			# warp -- null exits + exit_unmeasured: true (no numeric
			# exit was ever observed; none is invented). The `else`
			# branch below would hard-error on the null exits, so
			# the carve-out is a named branch here (D08-dropper
			# manner). Scoped to L078 only. Mirrors
			# tools/check_levels.py _check_platform -- the two must
			# never drift.
			if str(lv.get("id", "")) != "L078":
				return where + ": static null-exit warp is scoped to L078 only"
		else:
			var e_ex := _req_num(p, "exit_x", where, 0.0, false)
			if e_ex != "":
				return e_ex
			if float(p["exit_x"]) < 0.0 or float(p["exit_x"]) > 1280.0:
				return where + ": 'exit_x' outside 0..1280"
			var e_ey := _req_num(p, "exit_y", where, 0.0, false)
			if e_ey != "":
				return e_ey
			if float(p["exit_y"]) < 0.0 or float(p["exit_y"]) > 720.0:
				return where + ": 'exit_y' outside 0..720"
			if p.has("exit_x_far") or p.has("exit_y_far"):
				var e_xf := _req_num(p, "exit_x_far", where, 0.0, false)
				if e_xf != "":
					return e_xf
				if float(p["exit_x_far"]) < 0.0 or float(p["exit_x_far"]) > 1280.0:
					return where + ": 'exit_x_far' outside 0..1280"
				var e_yf := _req_num(p, "exit_y_far", where, 0.0, false)
				if e_yf != "":
					return e_yf
				if float(p["exit_y_far"]) < 0.0 or float(p["exit_y_far"]) > 720.0:
					return where + ": 'exit_y_far' outside 0..720"
		if wst == "slider":
			for f in ["slide_from", "slide_to"]:
				var e_sf2 := _req_num(p, f, where, 0.0, false)
				if e_sf2 != "":
					return e_sf2
				if float(p[f]) < 0.0 or float(p[f]) > 1280.0:
					return where + ": '" + f + "' outside 0..1280"
			var e_ss2 := _req_num(p, "slide_speed", where, 0.0, true)
			if e_ss2 != "":
				return e_ss2
			if float(p["slide_speed"]) <= 0.0:
				return where + ": 'slide_speed' must be > 0"
			if not ["left", "right"].has(str(p.get("slide_dir", ""))):
				return where + ": unknown slide_dir '" + str(p.get("slide_dir", "")) + "' (hard error)"
			if not ["hero_falls_from_left_ledge", "hero_falling_right_region", "hero_on_upper_slab_walking_left", "hero_falling_right_side"].has(str(p.get("slide_trigger", ""))):
				return where + ": unknown slide_trigger '" + str(p.get("slide_trigger", "")) + "' (hard error)"
		if wst == "roamer":
			var rslots: Variant = p.get("slots", null)
			if typeof(rslots) != TYPE_ARRAY or (rslots as Array).size() < 2:
				return where + ": roamer needs 'slots' (array, >= 2)"
			for s in rslots:
				if not _is_num(s):
					return where + ": 'slots' entries must be numbers"
			var e_rs2 := _req_num(p, "slide_speed", where, 0.0, true)
			if e_rs2 != "":
				return e_rs2
			if float(p["slide_speed"]) <= 0.0:
				return where + ": 'slide_speed' must be > 0"
			if p.has("advance_trigger") and str(p["advance_trigger"]) == "":
				return where + ": 'advance_trigger' must be a non-empty string"
	elif kind == "scale":
		# Door-9 scale (29 Nov 2026, DESIGN-SPEC rev. 3 §2/§8,
		# decisions D9-1/D9-21/D9-24). Mirrors
		# tools/check_levels.py _check_platform scale branch --
		# the two must never drift. A scale record is a non-solid
		# trigger (a platform-coloured floor block, or an invisible
		# zone when `zone: true`): no collision shape, never ground.
		# Rates/caps are 360-space px/frame @30 fps (spec §2); the
		# runtime converts (rate x60 = px/s in 720-space, cap x2).
		var smode := str(p.get("mode", ""))
		if not ["stretch_vertical", "grow_uniform", "stretch_horizontal", "shrink", "grow"].has(smode):
			return where + ": unknown scale mode '" + smode + "' (hard error)"
		if p.has("reset") and str(p["reset"]) != "on_respawn":
			return where + ": unknown reset '" + str(p["reset"]) + "' (hard error)"
		if p.has("zone") and not (p["zone"] is bool):
			return where + ": 'zone' must be a bool (hard error)"
		if p.has("shrink_on_jump") and not (p["shrink_on_jump"] is bool):
			return where + ": 'shrink_on_jump' must be a bool (hard error)"
		# Per-mode rate/cap fields. `rate` (grow_uniform + E upper
		# grow) is the height rate; `rate_h` / `rate_w` are the
		# axis rates; a null cap means uncapped (A big-room pad).
		if smode == "stretch_vertical":
			var e_rh := _req_num(p, "rate_h", where, 0.0, true)
			if e_rh != "":
				return e_rh
			if float(p["rate_h"]) <= 0.0:
				return where + ": 'rate_h' must be > 0"
			if p.get("cap_h") != null:
				var e_ch := _req_num(p, "cap_h", where, 0.0, true)
				if e_ch != "":
					return e_ch
				if float(p["cap_h"]) <= 0.0:
					return where + ": 'cap_h' must be > 0"
		elif smode == "grow_uniform":
			var e_ru := _req_num(p, "rate", where, 0.0, true)
			if e_ru != "":
				return e_ru
			if float(p["rate"]) <= 0.0:
				return where + ": 'rate' must be > 0"
			var e_cu := _req_num(p, "cap_h", where, 0.0, true)
			if e_cu != "":
				return e_cu
			if float(p["cap_h"]) <= 0.0:
				return where + ": 'cap_h' must be > 0"
		elif smode == "stretch_horizontal":
			var e_rw := _req_num(p, "rate_w", where, 0.0, true)
			if e_rw != "":
				return e_rw
			if float(p["rate_w"]) <= 0.0:
				return where + ": 'rate_w' must be > 0"
			var e_cw := _req_num(p, "cap_w", where, 0.0, true)
			if e_cw != "":
				return e_cw
			if float(p["cap_w"]) <= 0.0:
				return where + ": 'cap_w' must be > 0"
		elif smode == "shrink":
			var e_rs := _req_num(p, "rate_h", where, 0.0, false)
			if e_rs != "":
				return e_rs
			if float(p["rate_h"]) >= 0.0:
				return where + ": shrink 'rate_h' must be < 0"
			var e_cs := _req_num(p, "cap_h", where, 0.0, true)
			if e_cs != "":
				return e_cs
			if float(p["cap_h"]) <= 0.0:
				return where + ": 'cap_h' must be > 0"
		elif smode == "grow":
			# E zones: height-led (cap_h) on the upper floor,
			# width-led (cap_w) on the lower floor -- the axis is
			# read from which cap is present (exactly one).
			var has_ch := p.get("cap_h") != null
			var has_cw := p.get("cap_w") != null
			if has_ch == has_cw:
				return where + ": 'grow' needs exactly one of 'cap_h' / 'cap_w' (hard error)"
			if has_ch:
				var e_gr := _req_num(p, "rate", where, 0.0, true)
				if e_gr != "":
					return e_gr
				if float(p["rate"]) <= 0.0:
					return where + ": 'rate' must be > 0"
				var e_gc := _req_num(p, "cap_h", where, 0.0, true)
				if e_gc != "":
					return e_gc
				if float(p["cap_h"]) <= 0.0:
					return where + ": 'cap_h' must be > 0"
			else:
				var e_gw := _req_num(p, "rate_w", where, 0.0, true)
				if e_gw != "":
					return e_gw
				if float(p["rate_w"]) <= 0.0:
					return where + ": 'rate_w' must be > 0"
				var e_gwc := _req_num(p, "cap_w", where, 0.0, true)
				if e_gwc != "":
					return e_gwc
				if float(p["cap_w"]) <= 0.0:
					return where + ": 'cap_w' must be > 0"
		# Shrink rate: required when shrink_on_jump is true; the
		# record's rate (26 = 1560 px/s in 720-space). D9-22: a
		# false flag means "no record-level rate -- the global
		# shrink-on-jump rule still applies at the same rate".
		if bool(p.get("shrink_on_jump", false)):
			var e_sr := _req_num(p, "shrink_rate_h", where, 0.0, false)
			if e_sr == "":
				if float(p["shrink_rate_h"]) <= 0.0:
					return where + ": 'shrink_rate_h' must be > 0"
			else:
				var e_srw := _req_num(p, "shrink_rate_w", where, 0.0, false)
				if e_srw != "":
					return e_srw
				if float(p["shrink_rate_w"]) <= 0.0:
					return where + ": 'shrink_rate_w' must be > 0"
		# D9-21 (E upper trigger): the upper growth zone grows on
		# jump while the hero is in the upper pocket -- the
		# leading-edge overlap decision was withdrawn in rev. 3.
		if p.has("trigger") and str(p["trigger"]) != "jump_in_pocket":
			return where + ": unknown trigger '" + str(p["trigger"]) + "' (hard error)"
		if smode == "grow" and p.get("cap_h") != null and not p.has("trigger"):
			return where + ": height-led 'grow' needs 'trigger' (hard error)"
		# Anchor ("left"|"centre") is meaningful only on
		# stretch_horizontal (C grows from the left wall, D/E-lower
		# from the centre); validated whenever present.
		if p.has("anchor") and str(p["anchor"]) not in ["left", "centre"]:
			return where + ": 'anchor' must be 'left' or 'centre' (hard error)"
		# D9-21: the upper pocket rect [x, y, w, h] (720-space) is
		# required on a jump-triggered zone -- the trigger fires
		# when the hero jumps with his centre inside it.
		if p.has("pocket"):
			var pk: Variant = p.get("pocket", null)
			if typeof(pk) != TYPE_ARRAY or (pk as Array).size() != 4:
				return where + ": 'pocket' must be [x, y, w, h] (hard error)"
			for v in pk:
				if not _is_num(v) or float(v) < 0.0:
					return where + ": 'pocket' entries must be non-negative numbers"
			if float(pk[2]) <= 0.0 or float(pk[3]) <= 0.0:
				return where + ": 'pocket' must have w > 0 and h > 0"
		if p.has("trigger") and str(p["trigger"]) == "jump_in_pocket" and not p.has("pocket"):
			return where + ": 'jump_in_pocket' needs 'pocket' (hard error)"
		# D9-24 (E climb launch): optional launch_velocity (px/s,
		# 720-space) + launch_x [x0, x1] on the lower growth zone
		# only -- jumping from the floor inside launch_x launches
		# at -launch_velocity instead of the frozen jump.
		if p.has("launch_velocity") or p.has("launch_x"):
			if not (smode == "grow" and p.get("cap_w") != null):
				return where + ": 'launch_velocity'/'launch_x' only on width-led 'grow' (hard error)"
			var e_lv := _req_num(p, "launch_velocity", where, 0.0, true)
			if e_lv != "":
				return e_lv
			if float(p["launch_velocity"]) <= 0.0:
				return where + ": 'launch_velocity' must be > 0"
			var lx: Variant = p.get("launch_x", null)
			if typeof(lx) != TYPE_ARRAY or (lx as Array).size() != 2:
				return where + ": 'launch_x' must be [x0, x1] (hard error)"
			for v in lx:
				if not _is_num(v) or float(v) < 0.0 or float(v) > 1280.0:
					return where + ": 'launch_x' entries must be numbers in 0..1280"
			if float(lx[0]) >= float(lx[1]):
				return where + ": 'launch_x' must satisfy x0 < x1"
	elif kind == "train":
		# Door-10 train door (30 Nov 2026, DESIGN-SPEC rev. 3.1 §6
		# L047). A train door is a solid 48x48 door assembly whose
		# position is runtime-driven (level_runtime.gd): the data
		# rect is its load position only. No extra fields -- the
		# stepping/sink behaviour lives on the level's door_motion.
		# Mirrors tools/check_levels.py _check_platform train
		# branch -- the two must never drift.
		pass
	return ""


# Door 11 D11 (30 Nov 2026): validate the new OPTIONAL saw fields.
# Returns "" when valid, else an error string. Mirrors
# tools/check_levels.py _check_hazard (saw branch) and the runtime
# (hazard_node.gd setup) -- the three must never drift.
static func _validate_saw_d11(h: Dictionary, where: String, has_path: bool, has_swing: bool, max_r: float) -> String:
	# `wave` + leg speeds (path saws only).
	if h.has("wave"):
		if not has_path:
			return where + ": 'wave' needs a path"
		if str(h["wave"]) != "sine" and str(h["wave"]) != "triangle":
			return where + ": unknown wave '" + str(h["wave"]) + "'"
	for f in ["speed_out", "speed_back"]:
		if h.has(f):
			if not has_path or str(h.get("wave", "sine")) != "triangle":
				return where + ": '" + f + "' needs wave triangle"
			var e := _req_num(h, f, where, 0.0, false)
			if e != "":
				return e
			if float(h[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
	# radius_keys lists: non-empty, [{t>=0, r>=0}], t non-decreasing,
	# every r <= the C1 max for this saw. `radius_keys` and the
	# opening/crossing pair are mutually exclusive.
	var has_keys: bool = h.has("radius_keys")
	var has_open: bool = h.has("radius_keys_opening")
	var has_cross: bool = h.has("radius_keys_crossing")
	if has_keys and (has_open or has_cross):
		return where + ": saw has both radius_keys and opening/crossing keys"
	if has_open != has_cross:
		return where + ": radius_keys_opening needs radius_keys_crossing"
	for key in ["radius_keys", "radius_keys_opening", "radius_keys_crossing"]:
		if not h.has(key):
			continue
		var keys: Variant = h[key]
		if typeof(keys) != TYPE_ARRAY or (keys as Array).is_empty():
			return where + ": '" + key + "' must be a non-empty list"
		var prev_t := -1.0
		for k in (keys as Array):
			if typeof(k) != TYPE_DICTIONARY:
				return where + ": '" + key + "' entries must be objects"
			var kd: Dictionary = k
			if not _is_num(kd.get("t")) or not _is_num(kd.get("r")):
				return where + ": '" + key + "' entries need numeric t/r"
			if float(kd["t"]) < 0.0 or float(kd["t"]) < prev_t:
				return where + ": '" + key + "' t must be >= 0 and non-decreasing"
			if float(kd["r"]) < 0.0 or float(kd["r"]) > max_r:
				return where + ": '" + key + "' r outside 0..%s" % str(max_r)
			prev_t = float(kd["t"])
	# `roll`: one-way roll while enlarged. from_x is a number or the
	# string "trigger cx". Requires a radius_keys list.
	# D14: a PURE roll (no path, no radius_keys -- L068 C) is
	# allowed only with `return: "hide"` + `reentry_s` (the
	# re-entering roll). A roll WITH a path still needs
	# radius_keys (D11 pattern).
	if h.has("roll"):
		var roll: Variant = h["roll"]
		if typeof(roll) != TYPE_DICTIONARY:
			return where + ": roll must be an object"
		var rd: Dictionary = roll
		var pure_roll := not has_path and not has_keys and not has_cross
		if not (has_keys or has_cross or pure_roll):
			return where + ": 'roll' needs radius_keys"
		var fx: Variant = rd.get("from_x")
		if not (_is_num(fx) or str(fx) == "trigger cx"):
			return where + ": roll.from_x must be a number or 'trigger cx'"
		for f2 in ["to_x", "y", "speed"]:
			var e2 := _req_num(rd, f2, where + ".roll", 0.0, false)
			if e2 != "":
				return e2
		if float(rd["speed"]) <= 0.0:
			return where + ": roll.speed must be > 0"
		if rd.has("speed_late"):
			var e3 := _req_num(rd, "speed_late", where + ".roll", 0.0, false)
			if e3 != "":
				return e3
			if float(rd["speed_late"]) <= 0.0:
				return where + ": roll.speed_late must be > 0"
		if rd.has("late_after_s"):
			var e4 := _req_num(rd, "late_after_s", where + ".roll", 0.0, false)
			if e4 != "":
				return e4
		# D14: roll `return` ("hide" only) + `reentry_s` (> 0),
		# pure rolls only (L068 C).
		if rd.has("return"):
			if str(rd["return"]) != "hide":
				return where + ": roll.return must be 'hide'"
			if not rd.has("reentry_s"):
				return where + ": roll.return 'hide' needs 'reentry_s'"
		if rd.has("reentry_s"):
			if not pure_roll:
				return where + ": roll.reentry_s needs a pure roll (no path/radius_keys)"
			var e_re := _req_num(rd, "reentry_s", where + ".roll", 0.0, false)
			if e_re != "":
				return e_re
			if float(rd["reentry_s"]) <= 0.0:
				return where + ": roll.reentry_s must be > 0"
	# `snap`: wall-alternating mounts. No path/swing/roll/shuttle.
	if h.has("snap"):
		if has_path or has_swing or h.has("roll") or h.has("shuttle_vanish"):
			return where + ": 'snap' is incompatible with path/swing/roll/shuttle_vanish"
		var snap: Variant = h["snap"]
		if typeof(snap) != TYPE_DICTIONARY:
			return where + ": snap must be an object"
		var sd: Dictionary = snap
		for side in ["a", "b"]:
			var pt: Variant = sd.get(side)
			if typeof(pt) != TYPE_ARRAY or (pt as Array).size() != 2:
				return where + ": snap." + side + " must be [x, y]"
			for v in (pt as Array):
				if not _is_num(v):
					return where + ": snap." + side + " must be numbers"
		var e5 := _req_num(sd, "dwell", where + ".snap", 0.0, false)
		if e5 != "":
			return e5
		if float(sd["dwell"]) <= 0.0:
			return where + ": snap.dwell must be > 0"
		var e6 := _req_num(sd, "switch", where + ".snap", 0.0, false)
		if e6 != "":
			return e6
		if float(sd["switch"]) < 0.0:
			return where + ": snap.switch must be >= 0"
		if sd.has("start") and str(sd["start"]) != "a" and str(sd["start"]) != "b":
			return where + ": snap.start must be 'a' or 'b'"
	# `retract_trigger` + `retract_delay_s` (snap saws only).
	if h.has("retract_trigger"):
		if not h.has("snap"):
			return where + ": 'retract_trigger' needs snap"
		var rt: Variant = h["retract_trigger"]
		if typeof(rt) != TYPE_DICTIONARY:
			return where + ": retract_trigger must be an object"
		var e7 := _req_num(rt, "feet_y", where + ".retract_trigger", 0.0, false)
		if e7 != "":
			return e7
	if h.has("retract_delay_s"):
		if not h.has("retract_trigger"):
			return where + ": 'retract_delay_s' needs retract_trigger"
		var e8 := _req_num(h, "retract_delay_s", where, 0.0, false)
		if e8 != "":
			return e8
	# `pop_trigger` (drop saw): hero cx range + feet-y floor.
	if h.has("pop_trigger"):
		if h.has("snap"):
			return where + ": 'pop_trigger' is incompatible with snap"
		var pt2: Variant = h["pop_trigger"]
		if typeof(pt2) != TYPE_DICTIONARY:
			return where + ": pop_trigger must be an object"
		var pd: Dictionary = pt2
		for f3 in ["x_min", "x_max", "feet_y_min"]:
			var e9 := _req_num(pd, f3, where + ".pop_trigger", 0.0, false)
			if e9 != "":
				return e9
		if float(pd["x_min"]) >= float(pd["x_max"]):
			return where + ": pop_trigger needs x_min < x_max"
	# `shuttle_vanish` (E2): two horizontal legs + handover + spawn.
	if h.has("shuttle_vanish"):
		if has_path or has_swing or h.has("snap"):
			return where + ": 'shuttle_vanish' is incompatible with path/swing/snap"
		var sv: Variant = h["shuttle_vanish"]
		if typeof(sv) != TYPE_DICTIONARY:
			return where + ": shuttle_vanish must be an object"
		var svd: Dictionary = sv
		for leg in ["top", "bottom"]:
			var lg: Variant = svd.get(leg)
			if typeof(lg) != TYPE_DICTIONARY:
				return where + ": shuttle_vanish." + leg + " must be an object"
			var lgd: Dictionary = lg
			for side in ["from", "to"]:
				var pt3: Variant = lgd.get(side)
				if typeof(pt3) != TYPE_ARRAY or (pt3 as Array).size() != 2:
					return where + ": shuttle_vanish." + leg + "." + side + " must be [x, y]"
				for v in (pt3 as Array):
					if not _is_num(v):
						return where + ": shuttle_vanish." + leg + "." + side + " must be numbers"
			var e10 := _req_num(lgd, "speed", where + ".shuttle_vanish." + leg, 0.0, false)
			if e10 != "":
				return e10
			if float(lgd["speed"]) <= 0.0:
				return where + ": shuttle_vanish." + leg + ".speed must be > 0"
		var e11 := _req_num(svd, "handover_frames", where + ".shuttle_vanish", 0.0, false)
		if e11 != "":
			return e11
		if float(svd["handover_frames"]) < 1.0:
			return where + ": shuttle_vanish.handover_frames must be >= 1"
		var sp: Variant = svd.get("spawn")
		if typeof(sp) != TYPE_ARRAY or (sp as Array).size() != 2:
			return where + ": shuttle_vanish.spawn must be [x, y]"
		var st: Variant = svd.get("spawn_trigger")
		if typeof(st) != TYPE_DICTIONARY:
			return where + ": shuttle_vanish.spawn_trigger must be an object"
		var std: Dictionary = st
		for f4 in ["hero_cx_min", "delay_s", "respawn_delay_s"]:
			var e12 := _req_num(std, f4, where + ".shuttle_vanish.spawn_trigger", 0.0, false)
			if e12 != "":
				return e12
	# `rideable`: the hero may stand on the disc top. Needs a path
	# or a shuttle (E1/E2 only).
	if h.has("rideable"):
		if typeof(h["rideable"]) != TYPE_BOOL:
			return where + ": 'rideable' must be a bool"
		if not (has_path or h.has("shuttle_vanish")):
			return where + ": 'rideable' needs a path or shuttle_vanish"
	# `spawn_delay_s`: hidden until t (E1 reset). `growth_trigger_dist`:
	# hero-centre proximity that fires an A/B growth (radius_keys).
	if h.has("spawn_delay_s"):
		var e13 := _req_num(h, "spawn_delay_s", where, 0.0, false)
		if e13 != "":
			return e13
	if h.has("growth_trigger_dist"):
		if not has_keys:
			return where + ": 'growth_trigger_dist' needs radius_keys"
		var e14 := _req_num(h, "growth_trigger_dist", where, 0.0, false)
		if e14 != "":
			return e14
		if float(h["growth_trigger_dist"]) <= 0.0:
			return where + ": 'growth_trigger_dist' must be > 0"
	# D14 (Door 14, 01 Dec 2026): `pulse` (L069 D disc) -- radius
	# waveform in frames at 30 fps. All seven frame counts are
	# required, >= 0, and the radii satisfy 0 <= r_min < r_max.
	# `pulse` is incompatible with radius_keys / opening /
	# crossing keys and with path / swing / roll / snap /
	# shuttle_vanish (the disc is FIXED at its centre).
	if h.has("pulse"):
		if has_keys or has_open or has_cross:
			return where + ": 'pulse' is incompatible with radius_keys"
		if has_path or has_swing or h.has("roll") or h.has("snap") or h.has("shuttle_vanish"):
			return where + ": 'pulse' is incompatible with path/swing/roll/snap/shuttle_vanish"
		var pu: Variant = h["pulse"]
		if typeof(pu) != TYPE_DICTIONARY:
			return where + ": pulse must be an object"
		var pud: Dictionary = pu
		for f5 in ["r_min", "r_max", "grow_fr", "hold_max_fr", "shrink_fr", "hold_min_fr", "decay_fr", "hold_small_fr"]:
			var e15 := _req_num(pud, f5, where + ".pulse", 0.0, true)
			if e15 != "":
				return e15
		if float(pud["r_min"]) < 0.0 or float(pud["r_max"]) <= float(pud["r_min"]):
			return where + ": pulse needs 0 <= r_min < r_max"
		for f6 in ["grow_fr", "hold_max_fr", "shrink_fr", "hold_min_fr", "decay_fr", "hold_small_fr"]:
			if float(pud[f6]) < 0.0:
				return where + ": pulse." + f6 + " must be >= 0"
	# D14: `lethal_r` -- the disc is lethal only while its current
	# radius exceeds lethal_r. Requires `pulse` (L069 D only).
	if h.has("lethal_r"):
		if not h.has("pulse"):
			return where + ": 'lethal_r' needs 'pulse'"
		var e16 := _req_num(h, "lethal_r", where, 0.0, true)
		if e16 != "":
			return e16
		if float(h["lethal_r"]) < 0.0:
			return where + ": 'lethal_r' must be >= 0"
	# D14: `burst` (L067 B saws) -- periodic visibility. period
	# (> 0) + on (0 < on <= period) + phase (>= 0). Incompatible
	# with radius_keys / path / swing / roll / snap / shuttle
	# (the burst saws are FIXED discs that blink on/off).
	if h.has("burst"):
		if has_keys or has_open or has_cross:
			return where + ": 'burst' is incompatible with radius_keys"
		if has_path or has_swing or h.has("roll") or h.has("snap") or h.has("shuttle_vanish"):
			return where + ": 'burst' is incompatible with path/swing/roll/snap/shuttle_vanish"
		var bu: Variant = h["burst"]
		if typeof(bu) != TYPE_DICTIONARY:
			return where + ": burst must be an object"
		var bud: Dictionary = bu
		for f7 in ["period", "on", "phase"]:
			var e17 := _req_num(bud, f7, where + ".burst", 0.0, true)
			if e17 != "":
				return e17
		if float(bud["period"]) <= 0.0:
			return where + ": burst.period must be > 0"
		if float(bud["on"]) <= 0.0 or float(bud["on"]) > float(bud["period"]):
			return where + ": burst.on must be in (0, period]"
		if float(bud["phase"]) < 0.0:
			return where + ": burst.phase must be >= 0"
	return ""


# Door 22 bomb hazard validators (09 Dec 2026, DESIGN-SPEC rev. 4
# section 10). Mirrors tools/check_levels.py _check_bomb_hazard /
# _check_bomb_row / _check_bomb_single / _check_bomb_roller -- the
# two must never drift. Called from _validate_hazard BEFORE the
# generic numeric x/y/w/h checks (bomb_block carries w/h as
# [min, max] ranges, D22-DATA-48, not a numeric rect).
# Door 22 bomb hazard validators (09 Dec 2026, DESIGN-SPEC rev. 4
# section 10). Mirrors tools/check_levels.py _check_bomb_hazard /
# _check_bomb_row / _check_bomb_single / _check_bomb_roller -- the
# two must never drift. Called from _validate_hazard BEFORE the
# generic numeric x/y/w/h checks (bomb_block carries w/h as
# [min, max] ranges, D22-DATA-48, not a numeric rect).
static func _validate_bomb_hazard(h: Dictionary, i: int, lv: Dictionary) -> String:
	var where := "hazards[%d]" % i
	var htype := str(h["type"])
	if htype == "bomb_block":
		# D22-DATA-48: w/h ARE the block-size ranges.
		for f in ["w", "h"]:
			var v: Variant = h.get(f)
			if typeof(v) != TYPE_ARRAY or (v as Array).size() != 2 or not _is_num((v as Array)[0]) or not _is_num((v as Array)[1]) or not (float((v as Array)[0]) > 0.0 and float((v as Array)[0]) <= float((v as Array)[1])):
				return where + ": bomb_block '" + f + "' must be [min, max] with 0 < min <= max"
		if not _is_num(h.get("x")) or not _is_num(h.get("y")):
			return where + ": bomb_block x/y must be numeric (0, 0)"
		var e := _req_num(h, "lifetime", where, 0.0, true)
		if e != "":
			return e
		for f in ["lethal_side", "lethal_top"]:
			if h.has(f) and not (h[f] is bool):
				return where + ": bomb_block '" + f + "' must be a boolean"
		return ""
	# bomb_row / bomb_single / bomb_roller: a NOMINAL rect (the
	# entry band at the top of the screen / the roll path).
	for f in ["x", "y", "w", "h"]:
		var e2 := _req_num(h, f, where, 0.0, false)
		if e2 != "":
			return e2
	if h.has("size"):
		var sz: Variant = h["size"]
		if typeof(sz) != TYPE_ARRAY or (sz as Array).size() != 2 or not _is_num((sz as Array)[0]) or not _is_num((sz as Array)[1]) or not (float((sz as Array)[0]) > 0.0 and float((sz as Array)[1]) > 0.0):
			return where + ": 'size' must be [w, h] of positive numbers"
	if htype == "bomb_row":
		return _validate_bomb_row(h, i)
	if htype == "bomb_single":
		return _validate_bomb_single(h, i)
	if htype == "bomb_roller":
		return _validate_bomb_roller(h, i)
	return ""


static func _validate_bomb_row(h: Dictionary, i: int) -> String:
	var where := "hazards[%d] bomb_row" % i
	if not bool(h.get("lethal", false)):
		return where + ": 'lethal' must be true"
	var e := _req_num(h, "fall_speed_first", where, 0.0, true)
	if e != "":
		return e
	e = _req_num(h, "fall_speed_steady", where, 0.0, true)
	if e != "":
		return e
	if _is_num(h.get("fall_speed_first")) and _is_num(h.get("fall_speed_steady")) and not float(h["fall_speed_steady"]) >= float(h["fall_speed_first"]):
		return where + ": fall_speed_steady must be >= fall_speed_first"
	if h.has("rest_as_bomb") and not (h["rest_as_bomb"] is bool):
		return where + ": 'rest_as_bomb' must be a boolean"
	var markers: Array = []
	if h.has("cx"):
		markers.append("cx")
	if h.has("waves") and typeof(h["waves"]) == TYPE_ARRAY:
		markers.append("waves")
	if h.has("spawn_cx_per_wave"):
		markers.append("spawn_cx_per_wave")
	if h.has("lower_cx"):
		markers.append("lower_cx")
	if markers.size() != 1:
		return where + ": exactly one of cx / waves / spawn_cx_per_wave / lower_cx must be present"
	var shape := str(markers[0])
	var wps: Variant = h.get("wave_period")
	if shape == "cx" or shape == "spawn_cx_per_wave":
		var wst: Variant = h.get("wave_start_t")
		if typeof(wst) != TYPE_ARRAY or (wst as Array).is_empty():
			return where + ": 'wave_start_t' must be a non-empty list of times >= 0"
		for k in range((wst as Array).size()):
			if not _is_num((wst as Array)[k]) or float((wst as Array)[k]) < 0.0:
				return where + ": 'wave_start_t' must be a non-empty list of times >= 0"
			if k > 0 and not float((wst as Array)[k]) > float((wst as Array)[k - 1]):
				return where + ": 'wave_start_t' must be strictly increasing"
		if _is_num(h.get("waves")) and int(h["waves"]) != (wst as Array).size():
			# L106/L108 carry `waves` as the wave COUNT (an int);
			# the list shape is L107 only. The count must equal
			# the number of wave_start_t entries.
			return where + ": 'waves' (count) must equal len(wave_start_t)"
		if wps != null and (wst as Array).size() >= 2:
			var mean := 0.0
			for k in range(1, (wst as Array).size()):
				mean += float((wst as Array)[k]) - float((wst as Array)[k - 1])
			mean /= float((wst as Array).size() - 1)
			if absf(float(wps) - mean) > 0.1:
				return where + ": 'wave_period' must equal the mean wave_start_t interval (+-0.1)"
	if shape == "cx":
		if h.has("count") and (not _is_num(h["count"]) or int(h["count"]) != (h["cx"] as Array).size()):
			return where + ": 'count' must equal len(cx)"
		var cxs: Variant = h.get("cx")
		if typeof(cxs) != TYPE_ARRAY or (cxs as Array).is_empty():
			return where + ": 'cx' must be a list of spawn centres in [0, 1280]"
		for k in range((cxs as Array).size()):
			if not _is_num((cxs as Array)[k]) or not (0.0 <= float((cxs as Array)[k]) and float((cxs as Array)[k]) <= 1280.0):
				return where + ": 'cx' must be a list of spawn centres in [0, 1280]"
			if k > 0 and not is_equal_approx(float((cxs as Array)[k]) - float((cxs as Array)[k - 1]), 96.0):
				return where + ": 'cx' spacing must be 96 px"
	elif shape == "waves":
		if wps != null:
			return where + ": 'wave_period' must be null for the waves shape (irregular intervals)"
		var ws: Variant = h.get("waves")
		if typeof(ws) != TYPE_ARRAY or (ws as Array).is_empty():
			return where + ": 'waves' must be a non-empty list"
		var prev := -1.0
		for w in (ws as Array):
			if typeof(w) != TYPE_DICTIONARY or not (w as Dictionary).has("t") or not (w as Dictionary).has("cx"):
				return where + ": each wave must be {t, cx}"
			var wd: Dictionary = w
			if not _is_num(wd["t"]) or float(wd["t"]) < 0.0:
				return where + ": wave t must be >= 0"
			if prev >= 0.0 and not float(wd["t"]) > prev:
				return where + ": wave times must be strictly increasing"
			prev = float(wd["t"])
			var wc: Variant = wd["cx"]
			if typeof(wc) != TYPE_ARRAY or (wc as Array).is_empty():
				return where + ": wave cx must be a non-empty list in [0, 1280]"
			for c in (wc as Array):
				if not _is_num(c) or not (0.0 <= float(c) and float(c) <= 1280.0):
					return where + ": wave cx must be a non-empty list in [0, 1280]"
	elif shape == "spawn_cx_per_wave":
		if wps != null:
			return where + ": 'wave_period' must be null for the spawn_cx_per_wave shape (irregular intervals)"
		if _is_num(h.get("waves")) and int(h["waves"]) != (h["spawn_cx_per_wave"] as Array).size():
			return where + ": 'waves' must equal len(spawn_cx_per_wave)"
		var spw: Variant = h.get("spawn_cx_per_wave")
		if typeof(spw) != TYPE_ARRAY or (spw as Array).is_empty():
			return where + ": 'spawn_cx_per_wave' must be a list of non-empty cx lists in [0, 1280]"
		var n := -1
		for w in (spw as Array):
			if typeof(w) != TYPE_ARRAY or (w as Array).is_empty():
				return where + ": 'spawn_cx_per_wave' must be a list of non-empty cx lists in [0, 1280]"
			for c in (w as Array):
				if not _is_num(c) or not (0.0 <= float(c) and float(c) <= 1280.0):
					return where + ": 'spawn_cx_per_wave' must be a list of non-empty cx lists in [0, 1280]"
			if n < 0:
				n = (w as Array).size()
			elif (w as Array).size() != n:
				return where + ": every spawn_cx_per_wave entry must have the same length"
		if h.has("gaps_per_wave"):
			var gp: Variant = h["gaps_per_wave"]
			if typeof(gp) != TYPE_ARRAY or (gp as Array).size() != (spw as Array).size():
				return where + ": 'gaps_per_wave' must have one [a, b] (a <= b) per wave"
			for g in (gp as Array):
				if typeof(g) != TYPE_ARRAY or (g as Array).size() != 2 or not _is_num((g as Array)[0]) or not _is_num((g as Array)[1]) or not float((g as Array)[0]) <= float((g as Array)[1]):
					return where + ": 'gaps_per_wave' must have one [a, b] (a <= b) per wave"
		if h.has("landing_cx_per_wave"):
			var lp: Variant = h["landing_cx_per_wave"]
			if typeof(lp) != TYPE_ARRAY or (lp as Array).size() != (spw as Array).size():
				return where + ": 'landing_cx_per_wave' must have one cx list per wave, same length as the spawn lists"
			for w in (lp as Array):
				if typeof(w) != TYPE_ARRAY or (w as Array).size() != n:
					return where + ": 'landing_cx_per_wave' must have one cx list per wave, same length as the spawn lists"
				for c in (w as Array):
					if not _is_num(c) or not (0.0 <= float(c) and float(c) <= 1280.0):
						return where + ": 'landing_cx_per_wave' must have one cx list per wave, same length as the spawn lists"
		if h.has("left_phase"):
			var lp2: Variant = h["left_phase"]
			if typeof(lp2) != TYPE_ARRAY or (lp2 as Array).size() != (spw as Array).size():
				return where + ": 'left_phase' must have one of 'cx32'/'cx8' per wave"
			for v in (lp2 as Array):
				if str(v) != "cx32" and str(v) != "cx8":
					return where + ": 'left_phase' must have one of 'cx32'/'cx8' per wave"
		if h.has("drift_pair"):
			var dp: Variant = h["drift_pair"]
			if typeof(dp) != TYPE_DICTIONARY:
				return where + ": 'drift_pair' must be an object"
			var dpd: Dictionary = dp
			for f in ["waves", "spawn_cx", "drift_onset_s", "drift_onset_cy", "vx", "vy", "drift_duration", "land_cx"]:
				if not dpd.has(f):
					return where + ": drift_pair misses '" + f + "'"
			if typeof(dpd.get("waves")) == TYPE_ARRAY and not (dpd["waves"] as Array).is_empty():
				for wno in (dpd["waves"] as Array):
					if not _is_num(wno) or not (1 <= int(wno) and int(wno) <= (spw as Array).size()):
						return where + ": drift_pair waves must be 1-based wave numbers"
					for c in (dpd["spawn_cx"] as Array):
						if not (spw as Array)[int(wno) - 1].has(c):
							return where + ": drift_pair spawn_cx is not in the spawn list of its wave"
			if _is_num(dpd.get("vx")) and _is_num(dpd.get("drift_duration")) and typeof(dpd.get("spawn_cx")) == TYPE_ARRAY and typeof(dpd.get("land_cx")) == TYPE_ARRAY and (dpd["spawn_cx"] as Array).size() == (dpd["land_cx"] as Array).size():
				for k in range((dpd["spawn_cx"] as Array).size()):
					var want := float((dpd["spawn_cx"] as Array)[k]) + float(dpd["vx"]) * float(dpd["drift_duration"])
					if absf(float((dpd["land_cx"] as Array)[k]) - want) > 8.0:
						return where + ": drift_pair land_cx must equal spawn_cx + vx*drift_duration (+-8)"
	else:  # lower_cx (L109 shape)
		for f in ["upper_cx_pattern_x", "upper_cx_pattern_y", "upper_pattern_by_wave", "lower_start_t", "upper_start_t"]:
			if not h.has(f):
				return where + ": the L109 shape needs '" + f + "'"
		if wps != null:
			return where + ": 'wave_period' must be null for the L109 shape (irregular intervals)"
		var lc: Variant = h.get("lower_cx")
		if typeof(lc) != TYPE_ARRAY or (lc as Array).is_empty():
			return where + ": 'lower_cx' must be a non-empty list in [0, 1280]"
		for c in (lc as Array):
			if not _is_num(c) or not (0.0 <= float(c) and float(c) <= 1280.0):
				return where + ": 'lower_cx' must be a non-empty list in [0, 1280]"
		for f in ["upper_cx_pattern_x", "upper_cx_pattern_y"]:
			var v: Variant = h.get(f)
			if typeof(v) != TYPE_ARRAY or (v as Array).is_empty():
				return where + ": '" + f + "' must be a non-empty list in [0, 1280]"
			for c in (v as Array):
				if not _is_num(c) or not (0.0 <= float(c) and float(c) <= 1280.0):
					return where + ": '" + f + "' must be a non-empty list in [0, 1280]"
		for f in ["lower_start_t", "upper_start_t"]:
			var v2: Variant = h.get(f)
			if typeof(v2) != TYPE_ARRAY or (v2 as Array).is_empty():
				return where + ": '" + f + "' must be a non-empty list of times >= 0"
			for k in range((v2 as Array).size()):
				if not _is_num((v2 as Array)[k]) or float((v2 as Array)[k]) < 0.0:
					return where + ": '" + f + "' must be a non-empty list of times >= 0"
				if k > 0 and not float((v2 as Array)[k]) > float((v2 as Array)[k - 1]):
					return where + ": '" + f + "' must be strictly increasing"
		var upb: Variant = h.get("upper_pattern_by_wave")
		if typeof(upb) == TYPE_DICTIONARY:
			var upbd: Dictionary = upb
			for v in upbd.values():
				if str(v) != "X" and str(v) != "Y":
					return where + ": upper_pattern_by_wave values must be 'X' or 'Y'"
			var keys: Array = []
			for k in upbd.keys():
				if not str(k).is_valid_float():
					return where + ": upper_pattern_by_wave keys must be numbers"
				keys.append(float(str(k)))
			keys.sort()
			var ust: Array = []
			for t in (h["upper_start_t"] as Array):
				ust.append(float(t))
			ust.sort()
			if keys != ust:
				return where + ": upper_pattern_by_wave keys must match upper_start_t"
		if str(h.get("alternation", "")) != "loose" and str(h.get("alternation", "")) != "strict":
			return where + ": 'alternation' must be 'loose' or 'strict'"
		var e2 := _req_num(h, "finale_cascade_t", where, 0.0, true)
		if e2 != "":
			return e2
		e2 = _req_num(h, "cascade_delay_per_bomb", where, 0.0, true)
		if e2 != "":
			return e2
		if str(h.get("cascade_direction", "")) != "left" and str(h.get("cascade_direction", "")) != "right":
			return where + ": 'cascade_direction' must be 'left' or 'right'"
		if str(h.get("cascade_pattern", "")) != "unresolved" and str(h.get("cascade_pattern", "")) != "X" and str(h.get("cascade_pattern", "")) != "Y":
			return where + ": 'cascade_pattern' must be 'unresolved', 'X' or 'Y'"
	return ""


static func _validate_bomb_single(h: Dictionary, i: int) -> String:
	var where := "hazards[%d] bomb_single" % i
	var evs: Variant = h.get("events")
	if typeof(evs) != TYPE_ARRAY or (evs as Array).is_empty():
		return where + ": 'events' must be a non-empty list"
	var prev := -1.0
	for ev in (evs as Array):
		if typeof(ev) != TYPE_DICTIONARY:
			return where + ": each event must be an object"
		var evd: Dictionary = ev
		for f in ["t", "cx", "vy", "vx", "vx_runtime", "lifetime"]:
			if not evd.has(f):
				return where + ": event misses '" + f + "'"
		if _is_num(evd.get("t")):
			if float(evd["t"]) < 0.0:
				return where + ": event t must be >= 0"
			if prev >= 0.0 and not float(evd["t"]) > prev:
				return where + ": event times must be strictly increasing"
			prev = float(evd["t"])
		if _is_num(evd.get("cx")) and not (0.0 <= float(evd["cx"]) and float(evd["cx"]) <= 1280.0):
			return where + ": event cx must be in [0, 1280]"
		var e := _req_num(evd, "vy", where, 0.0, true)
		if e != "":
			return e
		# D22 (09 Dec 2026): the bound is an invariant, not an absolute:
		# NM scales vx and vx_runtime by 1.54, so the absolute gap
		# scales too (normal ev8: 32 on |vx| 79; NM ev8: 49.2 on
		# |vx| 121.7 -- ratio 0.404 in both forms). Allow the
		# absolute 40 OR a 0.45 relative gap, which accepts both
		# forms and still rejects gross vx_runtime errors.
		if _is_num(evd.get("vx")) and _is_num(evd.get("vx_runtime")):
			var _vd := absf(float(evd["vx_runtime"]) - float(evd["vx"]))
			if _vd > 40.0 and _vd > 0.45 * absf(float(evd["vx"])):
				return where + ": vx_runtime must be within 40 of vx (or 45% of |vx|)"
		e = _req_num(evd, "lifetime", where, 0.0, true)
		if e != "":
			return e
		if _is_num(evd.get("lifetime")) and float(evd["lifetime"]) > 3.0:
			return where + ": event lifetime must be <= 3 s"
	if str(h.get("landing", "")) != "flash_and_vanish" and str(h.get("landing", "")) != "becomes_block":
		return where + ": 'landing' must be 'flash_and_vanish' or 'becomes_block'"
	var e2 := _req_num(h, "flash_duration", where, 0.0, true)
	if e2 != "":
		return e2
	e2 = _req_num(h, "flash_max_w", where, 0.0, true)
	if e2 != "":
		return e2
	if str(h.get("spawn_trigger", "")) != "hero_on_bar" and str(h.get("spawn_trigger", "")) != "hero_on_bar_k_plus_1" and str(h.get("spawn_trigger", "")) != "timer":
		return where + ": 'spawn_trigger' must be 'hero_on_bar', 'hero_on_bar_k_plus_1' or 'timer'"
	return ""


static func _validate_bomb_roller(h: Dictionary, i: int) -> String:
	var where := "hazards[%d] bomb_roller" % i
	if not bool(h.get("lethal", false)):
		return where + ": 'lethal' must be true"
	var e := _req_num(h, "start_t", where, 0.0, true)
	if e != "":
		return e
	e = _req_num(h, "roll_start_t", where, 0.0, true)
	if e != "":
		return e
	e = _req_num(h, "end_t", where, 0.0, true)
	if e != "":
		return e
	if _is_num(h.get("start_t")) and _is_num(h.get("roll_start_t")) and not float(h["roll_start_t"]) >= float(h["start_t"]):
		return where + ": roll_start_t must be >= start_t"
	if _is_num(h.get("roll_start_t")) and _is_num(h.get("end_t")) and not float(h["end_t"]) > float(h["roll_start_t"]):
		return where + ": end_t must be > roll_start_t"
	for f in ["start_cx", "roll_start_cx", "end_cx"]:
		e = _req_num(h, f, where, 0.0, true)
		if e != "":
			return e
		if float(h[f]) > 1280.0:
			return where + ": '" + f + "' must be <= 1280"
	e = _req_num(h, "speed", where, 0.0, true)
	if e != "":
		return e
	if str(h.get("direction", "")) != "left" and str(h.get("direction", "")) != "right":
		return where + ": 'direction' must be 'left' or 'right'"
	if str(h.get("origin", "")) != "last_wave_bomb" and str(h.get("origin", "")) != "door_bomb_triggered":
		return where + ": 'origin' must be 'last_wave_bomb' or 'door_bomb_triggered'"
	return ""


# Door 23 bullet hazard validator (10 Dec 2026, DESIGN-SPEC rev. 3
# section 10). Mirrors tools/check_levels.py _check_bullet_hazard --
# the two must never drift. Called from _validate_hazard BEFORE the
# generic numeric x/y/w/h checks -- the nominal rect is an entry
# band / spawn band (D23-DATA-7), not a placed hazard.
static func _validate_bullet_hazard(h: Dictionary, i: int, lv: Dictionary) -> String:
	var where := "hazards[%d]" % i
	var htype := str(h["type"])
	for f in ["x", "y", "w", "h"]:
		var e := _req_num(h, f, where, 0.0, false)
		if e != "":
			return e
	if h.has("direction"):
		if str(h.get("direction", "")) != "left" and str(h.get("direction", "")) != "right":
			return where + ": 'direction' must be left|right"
	if h.has("lane_cy"):
		var e_lc := _req_num(h, "lane_cy", where, 0.0, false)
		if e_lc != "":
			return e_lc
	if h.has("bullet_size"):
		var bs: Variant = h["bullet_size"]
		if typeof(bs) != TYPE_ARRAY or (bs as Array).size() != 2 or not _is_num((bs as Array)[0]) or not _is_num((bs as Array)[1]) or not is_equal_approx(float((bs as Array)[0]), 44.0) or not is_equal_approx(float((bs as Array)[1]), 32.0):
			return where + ": 'bullet_size' must be [44, 32] (DESIGN-SPEC section 4: bullets are 44x32)"
	if h.has("speed_px_s"):
		var e_sp := _req_num(h, "speed_px_s", where, 0.0, true)
		if e_sp != "":
			return e_sp
	if h.has("speed_px_s_fast"):
		var e_sf := _req_num(h, "speed_px_s_fast", where, 0.0, true)
		if e_sf != "":
			return e_sf
	if h.has("speed_px_s_slow"):
		var e_ss := _req_num(h, "speed_px_s_slow", where, 0.0, true)
		if e_ss != "":
			return e_ss
	if h.has("speed_out_px_s"):
		var e_so := _req_num(h, "speed_out_px_s", where, 0.0, true)
		if e_so != "":
			return e_so
	if h.has("vy_out_px_s"):
		var e_vo := _req_num(h, "vy_out_px_s", where, 0.0, true)
		if e_vo != "":
			return e_vo
	if h.has("speed_return_px_s"):
		var e_sr := _req_num(h, "speed_return_px_s", where, 0.0, true)
		if e_sr != "":
			return e_sr
	# Rev. 5 seeker fields (DESIGN-SPEC rev. 5 §10).
	if h.has("muzzle_speed_px_s"):
		var e_ms := _req_num(h, "muzzle_speed_px_s", where, 0.0, true)
		if e_ms != "":
			return e_ms
	if h.has("muzzle_duration_s"):
		var e_md := _req_num(h, "muzzle_duration_s", where, 0.0, true)
		if e_md != "":
			return e_md
	if h.has("seeker_speed_px_s"):
		var e_ss := _req_num(h, "seeker_speed_px_s", where, 0.0, true)
		if e_ss != "":
			return e_ss
	if h.has("cadence_s") and h.get("cadence_s") != null:
		var e_ca := _req_num(h, "cadence_s", where, 0.0, false)
		if e_ca != "":
			return e_ca
	if h.has("spawn_cx"):
		var e_sc := _req_num(h, "spawn_cx", where, 0.0, false)
		if e_sc != "":
			return e_sc
	if h.has("despawn"):
		if str(h.get("despawn", "")) != "left_edge" and str(h.get("despawn", "")) != "right_edge" and str(h.get("despawn", "")) != "lane_end" and str(h.get("despawn", "")) != "return_to_gun_22px":
			return where + ": 'despawn' must be left_edge|right_edge|lane_end|return_to_gun_22px"
	if h.has("despawn_cx"):
		var e_dc := _req_num(h, "despawn_cx", where, 0.0, false)
		if e_dc != "":
			return e_dc
		if float(h["despawn_cx"]) > 1280.0:
			return where + ": 'despawn_cx' must be <= 1280"
	if h.has("reset_on_death"):
		var rod: Variant = h.get("reset_on_death")
		if not (rod is bool) and str(rod) != "pause_or_reset":
			return where + ": 'reset_on_death' must be True or 'pause_or_reset' (section 10; the L115 gun ships boolean true per section 6)"
	if h.has("tab"):
		var tab: Variant = h["tab"]
		if typeof(tab) != TYPE_ARRAY or (tab as Array).size() != 4 or not _is_num((tab as Array)[0]) or not _is_num((tab as Array)[1]) or not _is_num((tab as Array)[2]) or not _is_num((tab as Array)[3]):
			return where + ": 'tab' must be [x, y, w, h]"
	if h.has("telegraph"):
		var tg: Variant = h["telegraph"]
		if typeof(tg) != TYPE_DICTIONARY:
			return where + ": 'telegraph' must be an object"
		var tgd: Dictionary = tg
		for f in ["dash_y", "dash_w", "dash_gap", "dash_colour", "dash_x0", "dash_x1", "dash_h"]:
			if not tgd.has(f):
				return where + ": telegraph missing '" + f + "'"
		if _is_num(tgd.get("dash_x0")) and _is_num(tgd.get("dash_x1")) and not float(tgd["dash_x1"]) > float(tgd["dash_x0"]):
			return where + ": telegraph dash_x1 must be > dash_x0"
	for f in ["shot_times", "volley_times", "spawn_times"]:
		if h.has(f):
			var tl: Variant = h.get(f)
			if typeof(tl) != TYPE_ARRAY or (tl as Array).is_empty():
				return where + ": '" + f + "' must be a non-empty list"
			var prev := -1.0
			for k in range((tl as Array).size()):
				if not _is_num((tl as Array)[k]) or float((tl as Array)[k]) < 0.0:
					return where + ": '" + f + "' must be a non-empty list of times >= 0"
				if k > 0 and not float((tl as Array)[k]) > float((tl as Array)[k - 1]):
					return where + ": '" + f + "' must be strictly increasing"
				prev = float((tl as Array)[k])
	if h.has("lanes"):
		var lanes: Variant = h.get("lanes")
		if typeof(lanes) != TYPE_ARRAY or (lanes as Array).is_empty():
			return where + ": 'lanes' must be a non-empty list"
		for lane in (lanes as Array):
			if typeof(lane) != TYPE_DICTIONARY or not _is_num((lane as Dictionary).get("cy")):
				return where + ": lanes need {cy, dir left|right|by_arrangement}"
			var ld: Dictionary = lane
			if str(ld.get("dir", "")) != "left" and str(ld.get("dir", "")) != "right" and str(ld.get("dir", "")) != "by_arrangement":
				return where + ": lanes need {cy, dir left|right|by_arrangement}"
			if ld.has("spawn_cx"):
				var scx: Variant = ld.get("spawn_cx")
				if not _is_num(scx) and str(scx) != "by_arrangement":
					return where + ": lane spawn_cx must be numeric or 'by_arrangement'"
	if h.has("spawn"):
		var sp: Variant = h.get("spawn")
		if typeof(sp) == TYPE_DICTIONARY:
			var spd: Dictionary = sp
			for f in ["x", "y"]:
				var e_sp2 := _req_num(spd, f, where, 0.0, false)
				if e_sp2 != "":
					return e_sp2
		elif str(sp) != "unresolved":
			return where + ": 'spawn' must be {x, y} or 'unresolved'"
	if htype == "bullet_gun" and h.has("bullet_kind"):
		if str(h.get("bullet_kind", "")) != "boomerang":
			return where + ": 'bullet_kind' must be 'boomerang'"
	if h.has("vy_range_px_s"):
		var vr: Variant = h["vy_range_px_s"]
		if typeof(vr) != TYPE_ARRAY or (vr as Array).size() != 2 or not _is_num((vr as Array)[0]) or not _is_num((vr as Array)[1]):
			return where + ": 'vy_range_px_s' must be [vy_min, vy_max]"
	if h.has("interval_s"):
		var e_iv := _req_num(h, "interval_s", where, 0.0, false)
		if e_iv != "":
			return e_iv
	if h.has("first_shot_t"):
		var e_fs := _req_num(h, "first_shot_t", where, 0.0, false)
		if e_fs != "":
			return e_fs
	if h.has("start_t"):
		var e_st := _req_num(h, "start_t", where, 0.0, false)
		if e_st != "":
			return e_st
	if h.has("active_from_t"):
		var e_af := _req_num(h, "active_from_t", where, 0.0, false)
		if e_af != "":
			return e_af
	if h.has("origin"):
		if str(h.get("origin", "")) != "left_wall" and str(h.get("origin", "")) != "right_wall" and str(h.get("origin", "")) != "off_screen_left" and str(h.get("origin", "")) != "off_screen_right":
			return where + ": 'origin' must be left_wall|right_wall|off_screen_left|off_screen_right"
	if h.has("slow_rule"):
		if str(h.get("slow_rule", "")) != "hero_cx_ge_900_at_fire" and str(h.get("slow_rule", "")) != "hero_cx_le_380_at_fire":
			return where + ": 'slow_rule' must be the normal (ge_900) or mirrored (le_380) rule"
	if h.has("one_at_a_time") and not (h["one_at_a_time"] is bool):
		return where + ": 'one_at_a_time' must be a boolean"
	return ""


static func _validate_hazard(h: Variant, i: int, lv: Dictionary) -> String:
	var where := "hazards[%d]" % i
	if typeof(h) != TYPE_DICTIONARY:
		return where + " is not an object"
	var htype := str(h.get("type", ""))
	# Door 28: rect-less types carry own fields (d28 fields pin).
	var _req_fields: Array = ["type"] if htype in \
			["jetpack_teeth_station", "circuit_saw", "homing_block", "keyrun_saw"] \
			else ["type", "x", "y", "w", "h"]
	for f in _req_fields:
		var e := _req(h, f, where)
		if e != "":
			return e
	if not HAZARD_TYPES.has(htype):
		return "%s: unknown type '%s' (hard error)" % [where, htype]
	if htype == "keyrun_saw":
		if str(lv.get("id", "")) not in ["L160", "L165"]:
			return where + ": keyrun_saw scoped to L160+L165 only (hard error)"
		return ""
	if htype == "startup_carrier":
		var hscope31: String = str({"saw_start": "L151",
			"popup_dots": "L152", "falling_spring": "L153",
			"spring_pillars": "L154",
			"door_saw": "L155"}.get(str(h.get("mode", "")), ""))
		if hscope31 == "":
			return where + ": unknown startup_carrier mode '" + str(h.get("mode", "")) + "' (hard error)"
		if str(lv.get("id", "")) != hscope31:
			return where + ": startup_carrier mode '" + str(h.get("mode", "")) + "' scoped to " + hscope31 + " only (hard error)"
		return ""
	if htype == "escape_carrier":
		var hscope30: String = str({"rung_climb": "L146",
			"ball_row": "L147", "diamond_fall": "L148",
			"dot_face": "L149", "staircase": "L150"}.get(str(h.get("mode", "")), ""))
		if hscope30 == "":
			return where + ": unknown escape_carrier mode '" + str(h.get("mode", "")) + "' (hard error)"
		if str(lv.get("id", "")) != hscope30:
			return where + ": escape_carrier mode '" + str(h.get("mode", "")) + "' scoped to " + hscope30 + " only (hard error)"
		return ""
	if htype == "sharp_carrier":
		var hscope29: String = str({"cluster_slide": "L141",
			"pyramid": "L142", "chasing_spike": "L143",
			"corridor_saw": "L144", "homing_column": "L145"}.get(str(h.get("mode", "")), ""))
		if hscope29 == "":
			return where + ": unknown sharp_carrier mode '" + str(h.get("mode", "")) + "' (hard error)"
		if str(lv.get("id", "")) != hscope29:
			return where + ": sharp_carrier mode '" + str(h.get("mode", "")) + "' scoped to " + hscope29 + " only (hard error)"
		return ""
	if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
		var hscope: String = str({"jetpack_teeth_station": "L136",
			"circuit_saw": "L138", "homing_block": "L139"}[htype])
		if str(lv.get("id", "")) != str(hscope):
			return where + ": '" + htype + "' scoped to " \
				+ str(hscope) + " only (hard error)"
		return ""
	if h.has("pitch_px"):
		if htype != "spikes":
			return where + ": 'pitch_px' on non-spikes (hard error)"
		if not _is_num(h["pitch_px"]) or float(h["pitch_px"]) < 8.0 \
				or float(h["pitch_px"]) > 32.0:
			return where + ": 'pitch_px' must be 8..32" 
	# Door 22 (09 Dec 2026): bomb hazards are validated by
	# _validate_bomb_hazard BEFORE the generic numeric x/y/w/h
	# checks -- bomb_block carries w/h as [min, max] ranges
	# (D22-DATA-48), not a numeric rect.
	if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
		return _validate_bomb_hazard(h, i, lv)
	# Door 23 (10 Dec 2026): bullet hazards are validated by
	# _validate_bullet_hazard BEFORE the generic numeric x/y/w/h
	# checks -- the nominal rect is an entry band / spawn band
	# (D23-DATA-7), not a placed hazard.
	if htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
		return _validate_bullet_hazard(h, i, lv)
	for f in ["x", "y", "w", "h"]:
		var e2 := _req_num(h, f, where, 0.0, false)
		if e2 != "":
			return e2
	if h.has("delay"):
		var e3 := _req_num(h, "delay", where, MIN_DELAY, true)
		if e3 != "":
			return e3
	if h.has("trigger_x"):
		var e4 := _req_num(h, "trigger_x", where, 0.0, false)
		if e4 != "":
			return e4
	# Rev. 4.4 (R-A2): spike `shape` — "mound" draws a blunt trapezoid
	# (L080 bumps); Door 26 recheck fix round 1: "pill" draws a
	# solid stadium (L128 capsule, F3), "taper" draws one trapezoid
	# (L128 tooth, F4); spikes only; any other value is a hard error.
	# Mirrors tools/check_levels.py _check_hazard.
	if h.has("shape"):
		if htype != "spikes":
			return where + ": 'shape' on non-spikes type '" + htype + "' (hard error)"
		if not ["mound", "pill", "taper"].has(str(h.get("shape", ""))):
			return where + ": unknown spike shape '" + str(h.get("shape", "")) + "' (hard error)"
	# Door 21 D21-20 (06 Dec 2026, rev. 5.1): new OPTIONAL
	# hazard field `reset` -- spikes only; if present it must be
	# "on_respawn" (default) or "never" -- any other value is a
	# hard error. Shipped ONLY on the exact L102 drop-panel rect
	# [568, 288, 140, 50] dir-down with its approach_trigger.
	# Mirrors tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd -- the three must never drift.
	if h.has("reset"):
		if htype != "spikes":
			return where + ": 'reset' on non-spikes type '" + htype + "' (hard error)"
		if str(h.get("reset", "")) != "on_respawn" and str(h.get("reset", "")) != "never":
			return where + ": unknown reset '" + str(h.get("reset", "")) + "' (hard error)"
		var _drop_rect := Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"]))
		if str(h.get("reset", "")) == "never" and not (str(lv.get("id", "")) == "L102" and (_drop_rect == Rect2(568, 288, 140, 50) or _drop_rect == Rect2(572, 288, 140, 50)) and str(h.get("dir", "")) == "down"):
			return where + ": 'reset: never' is scoped to the exact L102 drop-panel rect [568, 288, 140, 50] dir-down (hard error)"
	# Door 15 D15-2 (02 Dec 2026): new hazard field `exit_bottom`
	# -- spikes only; the hazard is DOWN at spawn and fires (pops
	# up) when the hero exits the bottom edge of the room. Two
	# forms: a WINDOW {trigger: "exit_bottom", x_min, x_max,
	# delay_s} (the exit centre-x must fall inside the window;
	# L071 slide + spikes) or a WRAP-COUNT {trigger:
	# "exit_bottom", wrap_count, delay_s} (fires on the Nth bottom
	# wrap; L073 teeth). `delay_s` lives INSIDE `exit_bottom`
	# (0.05/0.18/0.034/0.93 s) and is NOT the schema `delay` field
	# (MIN_DELAY 0.25 s does not apply). Incompatible with
	# `trigger_x` / `period` / `delay` (hard error if co-present).
	# Mirrors tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd -- the three must never drift.
	if h.has("exit_bottom"):
		if htype != "spikes":
			return where + ": 'exit_bottom' on non-spikes type '" + htype + "' (hard error)"
		for f in ["trigger_x", "period", "delay"]:
			if h.has(f):
				return where + ": 'exit_bottom' is incompatible with '" + f + "' (hard error)"
		var eb: Variant = h["exit_bottom"]
		if typeof(eb) != TYPE_DICTIONARY:
			return where + ": 'exit_bottom' must be an object"
		if str((eb as Dictionary).get("trigger", "")) != "exit_bottom":
			return where + ": 'exit_bottom.trigger' must be 'exit_bottom'"
		var e_eb := _req_num(eb, "delay_s", where + ".exit_bottom", 0.0, false)
		if e_eb != "":
			return e_eb
		var has_window: bool = (eb as Dictionary).has("x_min") or (eb as Dictionary).has("x_max")
		var has_count: bool = (eb as Dictionary).has("wrap_count")
		if has_window == has_count:
			return where + ": 'exit_bottom' needs exactly one of the window form (x_min/x_max) or the wrap-count form (wrap_count)"
		if has_window:
			for f in ["x_min", "x_max"]:
				var e_w := _req_num(eb, f, where + ".exit_bottom", 0.0, false)
				if e_w != "":
					return e_w
				if float((eb as Dictionary)[f]) > 1280.0:
					return where + ": 'exit_bottom." + f + "' outside 0..1280"
			if float((eb as Dictionary)["x_min"]) > float((eb as Dictionary)["x_max"]):
				return where + ": 'exit_bottom.x_min' must be <= 'x_max'"
		if has_count:
			var wc: Variant = (eb as Dictionary)["wrap_count"]
			if not (wc is int or wc is float) or int(wc) < 1 or float(wc) != float(int(wc)):
				return where + ": 'exit_bottom.wrap_count' must be an int >= 1"
	# Door 15 D15 (02 Dec 2026, fix round): new hazard fields
	# `floor_wave` / `approach_trigger` / `stand_trigger` -- spikes
	# only (L074 floor segments / L075 strips). `floor_wave`
	# {delay_s, duration_s}: the segment starts DOWN (non-lethal)
	# at load and rises when armed by the runtime (slaved to P2's
	# retract + delay_s); delay_s >= 0, duration_s > 0. Both
	# UNSCALED in nightmare (one-shot trigger-slaved cascade).
	# `approach_trigger` {x, dir, feet_y_min, feet_y_max}: the
	# strip fires on an approach crossing of x in dir ("right" /
	# "left") with feet inside the band (bar-5 MODEL law).
	# `stand_trigger` {x_min, x_max, feet_y, dwell_s}: the strip
	# fires after dwell_s seconds standing (|vx| ~ 0, on floor)
	# with cx inside the zone and feet on the bar (bar-4 MODEL
	# law). Incompatible with `trigger_x` / `period` / `delay` /
	# `exit_bottom` (hard error if co-present). Mirrors
	# tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd -- the three must never drift.
	if h.has("floor_wave") or h.has("approach_trigger") or h.has("stand_trigger"):
		if htype != "spikes":
			return where + ": 'floor_wave'/'approach_trigger'/'stand_trigger' on non-spikes type '" + htype + "' (hard error)"
		for f in ["trigger_x", "period", "delay", "exit_bottom"]:
			if h.has(f):
				return where + ": 'floor_wave'/'approach_trigger'/'stand_trigger' is incompatible with '" + f + "' (hard error)"
	if h.has("floor_wave"):
		var fw: Variant = h["floor_wave"]
		if typeof(fw) != TYPE_DICTIONARY:
			return where + ": 'floor_wave' must be an object"
		var e_fw1 := _req_num(fw, "delay_s", where + ".floor_wave", 0.0, true)
		if e_fw1 != "":
			return e_fw1
		var e_fw2 := _req_num(fw, "duration_s", where + ".floor_wave", 0.0, true)
		if e_fw2 != "":
			return e_fw2
		if float((fw as Dictionary)["duration_s"]) <= 0.0:
			return where + ": 'floor_wave.duration_s' must be > 0"
	if h.has("approach_trigger"):
		var at: Variant = h["approach_trigger"]
		if typeof(at) != TYPE_DICTIONARY:
			return where + ": 'approach_trigger' must be an object"
		var e_at := _req_num(at, "x", where + ".approach_trigger", 0.0, false)
		if e_at != "":
			return e_at
		if float((at as Dictionary)["x"]) > 1280.0:
			return where + ": 'approach_trigger.x' outside 0..1280"
		if str((at as Dictionary).get("dir", "")) not in ["right", "left"]:
			return where + ": 'approach_trigger.dir' must be 'right' or 'left' (hard error)"
		for f in ["feet_y_min", "feet_y_max"]:
			var e_atf := _req_num(at, f, where + ".approach_trigger", 0.0, false)
			if e_atf != "":
				return e_atf
			if float((at as Dictionary)[f]) > 720.0:
				return where + ": 'approach_trigger." + f + "' outside 0..720"
		if float((at as Dictionary)["feet_y_min"]) > float((at as Dictionary)["feet_y_max"]):
			return where + ": 'approach_trigger.feet_y_min' must be <= 'feet_y_max'"
	if h.has("stand_trigger"):
		var st: Variant = h["stand_trigger"]
		if typeof(st) != TYPE_DICTIONARY:
			return where + ": 'stand_trigger' must be an object"
		for f in ["x_min", "x_max"]:
			var e_stf := _req_num(st, f, where + ".stand_trigger", 0.0, false)
			if e_stf != "":
				return e_stf
			if float((st as Dictionary)[f]) > 1280.0:
				return where + ": 'stand_trigger." + f + "' outside 0..1280"
		if float((st as Dictionary)["x_min"]) > float((st as Dictionary)["x_max"]):
			return where + ": 'stand_trigger.x_min' must be <= 'x_max'"
		var e_sty := _req_num(st, "feet_y", where + ".stand_trigger", 0.0, false)
		if e_sty != "":
			return e_sty
		if float((st as Dictionary)["feet_y"]) > 720.0:
			return where + ": 'stand_trigger.feet_y' outside 0..720"
		var e_std := _req_num(st, "dwell_s", where + ".stand_trigger", 0.0, true)
		if e_std != "":
			return e_std
		if float((st as Dictionary)["dwell_s"]) <= 0.0:
			return where + ": 'stand_trigger.dwell_s' must be > 0"
	# Door 18 D18-1 (03 Dec 2026): optional `appear_trigger` --
	# spikes only (the L089 pit teeth appear with the hero's
	# descent, rising to full height within ~0.2 s). {kind:
	# "hero_descend", feet_y}: the strip is hidden until the
	# hero's feet cross feet_y downward. Shape-only validation
	# (feet_y is unscaled in nightmare mode). Mirrors
	# tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd -- the three must never drift.
	if h.has("appear_trigger"):
		if htype != "spikes":
			return where + ": 'appear_trigger' on non-spikes type '" + htype + "' (hard error)"
		var apt: Variant = h["appear_trigger"]
		if typeof(apt) != TYPE_DICTIONARY:
			return where + ": 'appear_trigger' must be an object"
		if str((apt as Dictionary).get("kind", "")) != "hero_descend":
			return where + ": appear_trigger kind must be 'hero_descend'"
		var e_ap := _req_num(apt as Dictionary, "feet_y", where + ".appear_trigger", 0.0, false)
		if e_ap != "":
			return e_ap
		if float((apt as Dictionary)["feet_y"]) < 0.0 or float((apt as Dictionary)["feet_y"]) > 720.0:
			return where + ": appear_trigger 'feet_y' outside 0..720"
	# Door-9 recheck fix 1 (29 Nov 2026, F-3/F-2): optional
	# `teeth_platform_colour` (bool) + `draw_block` ([x, y, w, h]) —
	# spikes only. Mirrors tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd — the three must never drift.
	if h.has("teeth_platform_colour"):
		if htype != "spikes":
			return where + ": 'teeth_platform_colour' on non-spikes type '" + htype + "' (hard error)"
		if not (h["teeth_platform_colour"] is bool):
			return where + ": 'teeth_platform_colour' must be a bool (hard error)"
	# Door-12 recheck fix round 2 (01 Dec 2026, R2-F2): optional
	# `teeth_n` (int >= 1) — explicit tooth count, spikes only,
	# overriding the shared w/14 (or h/14) divisor for THIS hazard
	# only. Scoped to the 7 L059 side spikes (teeth_n 3) and the
	# L072 top-bar teeth (teeth_n 12, Door 15 recheck fix round 1,
	# G-2). Mirrors tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd — the three must never drift.
	if h.has("teeth_n"):
		if htype != "spikes":
			return where + ": 'teeth_n' on non-spikes type '" + htype + "' (hard error)"
		# Godot's JSON parser loads every number as float, so an
		# int-valued float (3.0) is the JSON int 3 — accept int or
		# integral float, reject non-integral / < 1.
		var tn: Variant = h["teeth_n"]
		if not (tn is int or tn is float) or int(tn) < 1 or float(tn) != float(int(tn)):
			return where + ": 'teeth_n' must be an int >= 1 (hard error)"
	# Door-15 recheck fix round 2 (02 Dec 2026, D-L075-3):
	# optional `lethal_ramp_s` (number > 0) — lethality-ramp
	# duration in seconds from the pop start, spikes only.
	# Scoped to the 4 L073 exit_bottom strips + the 2 L075
	# approach/stand strips (0.167 s: the official E1 pop->death,
	# first-visible anchor, both bars). Mirrors
	# tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd — the three must never drift.
	if h.has("lethal_ramp_s"):
		if htype != "spikes":
			return where + ": 'lethal_ramp_s' on non-spikes type '" + htype + "' (hard error)"
		var lr: Variant = h["lethal_ramp_s"]
		if not (lr is int or lr is float) or float(lr) <= 0.0:
			return where + ": 'lethal_ramp_s' must be a number > 0 (hard error)"
	# Door-12 recheck fix round 2, cycle 2 (01 Dec 2026, R2-F2):
	# optional `teeth_valley_px` (number >= 0) — valley floor of
	# the tooth profile in px (720-space), spikes only. Scoped to
	# the 7 L059 side spikes (4 px). Mirrors
	# tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd — the three must never drift.
	if h.has("teeth_valley_px"):
		if htype != "spikes":
			return where + ": 'teeth_valley_px' on non-spikes type '" + htype + "' (hard error)"
		var tv: Variant = h["teeth_valley_px"]
		if not (tv is int or tv is float) or float(tv) < 0.0:
			return where + ": 'teeth_valley_px' must be a number >= 0 (hard error)"
	# Door 24 recheck fix round 1 (10 Dec 2026, V-5): optional
	# `teeth_w_frac` (number 0..1) — the fraction of each tooth
	# pitch the tooth triangle spans, centred in its pitch,
	# spikes only (up/down). Scoped to the 8 L118 step-top spikes
	# (0.35). Mirrors tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd — the three must never drift.
	if h.has("teeth_w_frac"):
		if htype != "spikes":
			return where + ": 'teeth_w_frac' on non-spikes type '" + htype + "' (hard error)"
		var twf: Variant = h["teeth_w_frac"]
		if not (twf is int or twf is float) or float(twf) < 0.0 or float(twf) > 1.0:
			return where + ": 'teeth_w_frac' must be a number 0..1 (hard error)"
	# Door-11 recheck fix 3 (30 Nov 2026, saw-disc colour): optional
	# `disc_platform_colour` (bool) — saw OR ball. The saw disc
	# draws in platform colour when the field is true, trap colour
	# otherwise (Door-9 F-3 pattern). A ball ALWAYS draws in
	# platform colour (DESIGN-SPEC rev. 3.1 §2), so a ball must
	# carry it as true. Mirrors tools/check_levels.py
	# _check_hazard and godot/scripts/hazard_node.gd — the three
	# must never drift.
	if h.has("disc_platform_colour"):
		if htype != "saw" and htype != "ball":
			return where + ": 'disc_platform_colour' on non-saw/ball type '" + htype + "' (hard error)"
		if not (h["disc_platform_colour"] is bool):
			return where + ": 'disc_platform_colour' must be a bool (hard error)"
		if htype == "ball" and h["disc_platform_colour"] != true:
			return where + ": a ball must carry 'disc_platform_colour' true (hard error)"
	# Door 15 recheck fix round 1 (02 Dec 2026, G-1): optional
	# `saw_shift` {x_max, shift_px, duration_s} — saw only,
	# L072 row: the discs slide +shift_px right over duration_s
	# when a bottom-wrap exit falls left of x_max. Event-driven
	# (not clocked): this validates the field shape only.
	# Incompatible with `path` / `swing` / `roll` / `snap` /
	# `shuttle_vanish` / `radius_keys*` (hard error if
	# co-present). Mirrors tools/check_levels.py _check_hazard
	# and godot/scripts/hazard_node.gd — the three must never
	# drift.
	if h.has("saw_shift"):
		if htype != "saw":
			return where + ": 'saw_shift' on non-saw type '" + htype + "' (hard error)"
		var ss: Variant = h["saw_shift"]
		if typeof(ss) != TYPE_DICTIONARY:
			return where + ": 'saw_shift' must be an object"
		var e_ss := _req_num(ss, "x_max", where + ".saw_shift", 0.0, false)
		if e_ss != "":
			return e_ss
		if float((ss as Dictionary)["x_max"]) > 1280.0:
			return where + ": 'saw_shift.x_max' outside 0..1280"
		var e_ss2 := _req_num(ss, "shift_px", where + ".saw_shift", 0.0, false)
		if e_ss2 != "":
			return e_ss2
		var e_ss3 := _req_num(ss, "duration_s", where + ".saw_shift", 0.0, false)
		if e_ss3 != "":
			return e_ss3
		if float((ss as Dictionary)["duration_s"]) <= 0.0:
			return where + ": 'saw_shift.duration_s' must be > 0"
		# Cycle 2: optional `dir` ("left" / "right") -- the
		# one-sided threshold's sense (default "left"; nightmare
		# mirrors it to "right").
		if (ss as Dictionary).has("dir"):
			var sdir := str((ss as Dictionary)["dir"])
			if sdir != "left" and sdir != "right":
				return where + ": 'saw_shift.dir' must be 'left' or 'right'"
		for f in ["path", "swing", "roll", "snap", "shuttle_vanish",
				"radius_keys", "radius_keys_opening",
				"radius_keys_crossing"]:
			if h.has(f):
				return where + ": 'saw_shift' is incompatible with '" + f + "' (hard error)"
	# Door 12 D12 (01 Dec 2026): optional `pop_blocks_s` (spikes
	# only, L059) — stage-clock windows [[t0, t1], ...] during
	# which the spike is lethal and drawn. Each window is [t0, t1]
	# with 0 <= t0 < t1. Fix round 1 (F1): the windows are
	# evaluated against the runtime's stage clock (starts at level
	# load, never reset on death/respawn). Mirrors
	# tools/check_levels.py _check_hazard and
	# godot/scripts/hazard_node.gd — the three must never drift.
	if h.has("pop_blocks_s"):
		if htype != "spikes":
			return where + ": 'pop_blocks_s' on non-spikes type '" + htype + "' (hard error)"
		var pb: Variant = h["pop_blocks_s"]
		if typeof(pb) != TYPE_ARRAY or (pb as Array).is_empty():
			return where + ": 'pop_blocks_s' must be a non-empty array of [t0, t1]"
		for w in (pb as Array):
			if typeof(w) != TYPE_ARRAY or (w as Array).size() != 2:
				return where + ": 'pop_blocks_s' entries must be [t0, t1]"
			for v in (w as Array):
				if not (v is float or v is int):
					return where + ": 'pop_blocks_s' entries must be numbers"
			if float(w[0]) < 0.0 or float(w[1]) <= float(w[0]):
				return where + ": 'pop_blocks_s' entries must satisfy 0 <= t0 < t1"
	if h.has("draw_block"):
		if htype != "spikes":
			return where + ": 'draw_block' on non-spikes type '" + htype + "' (hard error)"
		var b: Variant = h["draw_block"]
		if typeof(b) != TYPE_ARRAY or (b as Array).size() != 4:
			return where + ": 'draw_block' must be [x, y, w, h] (hard error)"
		for bi in range(4):
			var bv: Variant = (b as Array)[bi]
			if not (bv is float or bv is int):
				return where + ": 'draw_block' entries must be numbers (hard error)"
		if float(b[0]) < 0.0 or float(b[0]) > 1280.0 or float(b[1]) < 0.0 or float(b[1]) > 720.0 or float(b[2]) <= 0.0 or float(b[3]) <= 0.0:
			return where + ": 'draw_block' outside 0..1280 / 0..720 or non-positive size (hard error)"
	if htype == "spikes":
		var d := str(h.get("dir", "up"))
		if not SPIKE_DIRS.has(d):
			return where + ": unknown dir '" + d + "'"
		# D7-8 (Door 7, 28 Nov 2026): optional `retract_trigger_x`
		# (hero-centre x at onset, 0..1280) -- the teeth are ON at
		# spawn/respawn and retract latched OFF when the hero
		# centre-x first reaches it. Spikes only. Mirrors
		# tools/check_levels.py _check_hazard.
		if h.has("retract_trigger_x"):
			var e_rt := _req_num(h, "retract_trigger_x", where, 0.0, false)
			if e_rt != "":
				return e_rt
			if float(h["retract_trigger_x"]) < 0.0 or float(h["retract_trigger_x"]) > 1280.0:
				return where + ": 'retract_trigger_x' outside 0..1280"
		# Door 8 D8-9 (29 Nov 2026): optional `retracts_with`
		# ("shaft") -- the teeth retract when the W2 warp opens the
		# shaft (L036). Spikes only. Mirrors
		# tools/check_levels.py _check_hazard.
		if h.has("retracts_with"):
			if str(h["retracts_with"]) != "shaft":
				return where + ": unknown retracts_with '" + str(h["retracts_with"]) + "' (hard error)"
		if h.has("period"):
			for f in ["period", "phase", "on_time"]:
				var e5 := _req_num(h, f, where, 0.0, true)
				if e5 != "":
					return e5
			# CARVE-OUT (d), F-AUDIT-3, 26 Nov 2026: L010's L / M strips
			# (measured on_time 0.5 s / 0.7 s) are accepted below the
			# 0.90 s floor; scoped to those two exact rects (see
			# _l010_on_time_exempt). Mirrors the checker.
			if float(h["on_time"]) < DASHED_MIN_ON \
					and not _l010_on_time_exempt(str(lv.get("id", "")), h) \
					and not _l008_on_time_exempt(str(lv.get("id", "")), h) \
					and not _d21_on_time_exempt(str(lv.get("id", "")), h):
				return where + ": on_time < 0.9"
			if float(h["period"]) - float(h["on_time"]) < DASHED_MIN_OFF:
				return where + ": off-time < 0.5"
	elif htype == "saw":
		var e6 := _req_num(h, "r", where, 0.0, false)
		if e6 != "":
			return e6
		var r := float(h["r"])
		# Door 11 D11 C1 (30 Nov 2026): the five D11 saws carry a
		# radius carve-out (exact level + centre); their base `r`
		# may run to the carved max. Every other saw keeps 18..40.
		# Door 15 D15-4 (02 Dec 2026): the five L072 saws carry a
		# MIN radius carve-out (r16, measured); their base `r` may
		# run DOWN to the carved min. Every other saw keeps 18..40.
		var lv_id := str(lv.get("id", ""))
		var max_r := maxf(_d11_saw_max_r(lv_id, float(h.get("x", 0)), float(h.get("y", 0))), _d16_saw_max_r(lv_id, float(h.get("x", 0)), float(h.get("y", 0))))
		var min_r := _d15_saw_min_r(lv_id, float(h.get("x", 0)), float(h.get("y", 0)))
		if r < min_r or r > max_r:
			return where + ": r outside %s..%s" % [str(min_r), str(max_r)]
		var has_path: bool = h.has("path")
		var has_swing: bool = h.has("swing")
		if has_path and has_swing:
			return where + ": saw has both path and swing"
		# Door 11 D11 (30 Nov 2026): new OPTIONAL saw fields.
		# Validated here; the runtime (hazard_node.gd), the checker
		# (check_levels.py) and the autopilot (autopilot.gd) mirror
		# this field set -- the four must never drift.
		var e_d11 := _validate_saw_d11(h, where, has_path, has_swing, max_r)
		if e_d11 != "":
			return e_d11
		if has_path:
			var path: Variant = h["path"]
			if typeof(path) != TYPE_DICTIONARY:
				return where + ": path must be an object"
			for f in ["x2", "y2"]:
				var e7 := _req_num(path, f, where + ".path", 0.0, false)
				if e7 != "":
					return e7
			return _req_num(h, "period", where, MOVING_MIN_PERIOD, true)
		if has_swing:
			var sw: Variant = h["swing"]
			if typeof(sw) != TYPE_DICTIONARY:
				return where + ": swing must be an object"
			for f in ["pivot_x", "pivot_y", "arc_deg"]:
				var e8 := _req_num(sw, f, where + ".swing", 0.0, false)
				if e8 != "":
					return e8
			return _req_num(sw, "period", where + ".swing", MOVING_MIN_PERIOD, true)
	elif htype == "hanging_pillar":
		var has_trig: bool = h.has("drop_trigger_x")
		var has_per: bool = h.has("period")
		if has_trig == has_per:
			return where + ": hanging_pillar needs exactly one of drop_trigger_x / period"
		if has_trig:
			var e9 := _req_num(h, "drop_trigger_x", where, 0.0, false)
			if e9 != "":
				return e9
		if has_per:
			var e10 := _req_num(h, "period", where, 0.0, true)
			if e10 != "":
				return e10
			var e11 := _req_num(h, "phase", where, 0.0, true)
			if e11 != "":
				return e11
		if h.has("drop_speed"):
			return _req_num(h, "drop_speed", where, 1.0, true)
	elif htype == "teeth_wave":
		# Door 16 D16-8/D16-10 (02 Dec 2026): the L076 teeth wave --
		# a full-height row of teeth that sweeps LEFT->RIGHT across
		# the walk bar at `sweep_speed_px_s` (range ~445 px/s),
		# firing when the hero crosses `trigger_x` moving right AND
		# >= 1 death has occurred AND >= `cooldown_s` has passed
		# since the last death, holding `hold_s` at the far edge
		# (rev. 4.5: 0.10 s, teeth up + lethal), then retracting
		# in `retract_s`. Scoped to L076 only. Mirrors
		# tools/check_levels.py _check_hazard -- the two must
		# never drift.
		if str(lv.get("id", "")) != "L076":
			return where + ": 'teeth_wave' is scoped to L076 only"
		var e_tw1 := _req_num(h, "sweep_speed_px_s", where, 0.0, true)
		if e_tw1 != "":
			return e_tw1
		if float(h["sweep_speed_px_s"]) <= 0.0:
			return where + ": 'sweep_speed_px_s' must be > 0"
		var e_tw2 := _req_num(h, "trigger_x", where, 0.0, false)
		if e_tw2 != "":
			return e_tw2
		if float(h["trigger_x"]) < 0.0 or float(h["trigger_x"]) > 1280.0:
			return where + ": 'trigger_x' outside 0..1280"
		var e_tw3 := _req_num(h, "cooldown_s", where, 0.0, false)
		if e_tw3 != "":
			return e_tw3
		var e_tw4 := _req_num(h, "retract_s", where, 0.0, false)
		if e_tw4 != "":
			return e_tw4
		# Rev. 4.5 cycle 2 (F-1): optional `hold_s` — the front
		# holds at the far edge (teeth up + lethal) before the
		# all-at-once retract. A duration, so it mirrors x0.65
		# in nightmare (see nightmare.gd).
		var e_tw5 := _req_num(h, "hold_s", where, 0.0, false)
		if e_tw5 != "":
			return e_tw5
	elif htype == "spiral_trap":
		# Door 16 D16-8/D16-10 (02 Dec 2026): the L076 spiral trap
		# -- materialises at the rect when the hero crosses
		# `trigger_x` moving right, lives `materialise_s`, then
		# disappears; lethal on touch. Scoped to L076 only. Mirrors
		# tools/check_levels.py _check_hazard -- the two must never
		# drift.
		if str(lv.get("id", "")) != "L076":
			return where + ": 'spiral_trap' is scoped to L076 only"
		var e_st1 := _req_num(h, "trigger_x", where, 0.0, false)
		if e_st1 != "":
			return e_st1
		if float(h["trigger_x"]) < 0.0 or float(h["trigger_x"]) > 1280.0:
			return where + ": 'trigger_x' outside 0..1280"
		var e_st2 := _req_num(h, "materialise_s", where, 0.0, true)
		if e_st2 != "":
			return e_st2
		if float(h["materialise_s"]) <= 0.0:
			return where + ": 'materialise_s' must be > 0"
	elif htype == "ball":
		# Door 17 D17-1 (03 Dec 2026): the ball hazard
		# (DESIGN-SPEC rev. 3.1 §2/§6). x/y is the CENTRE (not a
		# top-left rect); w == h == 2r (r 47, or 580 for the L082
		# giant disc). Modes: track (A), plunge (B), bounce (C/E),
		# drift (D). Scoped to L081-L085 only. Mirrors
		# tools/check_levels.py _check_hazard and hazard_node.gd
		# -- the three must never drift.
		if str(lv.get("id", "")) not in ["L081", "L082", "L083", "L084", "L085"]:
			return where + ": 'ball' is scoped to L081-L085 only"
		if float(h["w"]) != float(h["h"]):
			return where + ": ball w must equal h (2r)"
		if float(h["w"]) < 90.0 or float(h["w"]) > 1200.0:
			return where + ": ball diameter outside 90..1200"
		if h.has("r") and float(h["r"]) != float(h["w"]) / 2.0:
			return where + ": ball r must be w / 2"
		var mode := str(h.get("mode", ""))
		if not ["track", "plunge", "bounce", "drift"].has(mode):
			return where + ": unknown ball mode '" + mode + "' (hard error)"
		if h.has("lethal") and not (h["lethal"] is bool):
			return where + ": 'lethal' must be a bool (hard error)"
		if h.has("rideable") and not (h["rideable"] is bool):
			return where + ": 'rideable' must be a bool (hard error)"
		if h.has("collapsible") and not (h["collapsible"] is bool):
			return where + ": 'collapsible' must be a bool (hard error)"
		if h.get("collapsible", false) == true and h.get("rideable", false) != true:
			return where + ": 'collapsible' needs 'rideable' true (hard error)"
		if mode == "track":
			for f in ["period", "rolling_period"]:
				var e_tr := _req_num(h, f, where, 0.0, true)
				if e_tr != "":
					return e_tr
				if float(h[f]) <= 0.0:
					return where + ": '" + f + "' must be > 0"
			for f in ["apex_y", "trough_y", "rolling_apex_y"]:
				var e_tr2 := _req_num(h, f, where, 0.0, false)
				if e_tr2 != "":
					return e_tr2
				if float(h[f]) < 0.0 or float(h[f]) > 720.0:
					return where + ": '" + f + "' outside 0..720"
			var e_tr3 := _req_num(h, "amplitude", where, 0.0, true)
			if e_tr3 != "":
				return e_tr3
			if float(h["amplitude"]) <= 0.0:
				return where + ": 'amplitude' must be > 0"
			var e_tr4 := _req_num(h, "trigger_cx", where, 0.0, true)
			if e_tr4 != "":
				return e_tr4
			if float(h["trigger_cx"]) < 0.0 or float(h["trigger_cx"]) > 1280.0:
				return where + ": 'trigger_cx' outside 0..1280"
			var e_tr5 := _req_num(h, "fall_delay_s", where, 0.0, false)
			if e_tr5 != "":
				return e_tr5
			var e_tr6 := _req_num(h, "fall_vy0", where, 0.0, false)
			if e_tr6 != "":
				return e_tr6
			var e_tr7 := _req_num(h, "fall_g", where, 0.0, true)
			if e_tr7 != "":
				return e_tr7
			if float(h["fall_g"]) <= 0.0:
				return where + ": 'fall_g' must be > 0"
		elif mode == "plunge":
			var e_pl := _req_num(h, "period", where, 0.0, true)
			if e_pl != "":
				return e_pl
			if float(h["period"]) <= 0.0:
				return where + ": 'period' must be > 0"
			for f in ["centre_y_up", "centre_y_down"]:
				var e_pl2 := _req_num(h, f, where, 0.0, false)
				if e_pl2 != "":
					return e_pl2
			if float(h["centre_y_up"]) >= float(h["centre_y_down"]):
				return where + ": 'centre_y_up' must be < 'centre_y_down'"
			var wf: Variant = h.get("waveform", null)
			if typeof(wf) != TYPE_DICTIONARY:
				return where + ": 'waveform' must be an object"
			for f in ["dwell_top", "plunge", "dwell_bottom", "return"]:
				var e_wf := _req_num(wf, f, where + ".waveform", 0.0, false)
				if e_wf != "":
					return e_wf
			if float((wf as Dictionary)["plunge"]) <= 0.0:
				return where + ": 'waveform.plunge' must be > 0"
			# Rev. 3.5 (F-C2/F-L082): both moving segments are
			# gravity parabolas, so the return must be > 0 too.
			if float((wf as Dictionary)["return"]) <= 0.0:
				return where + ": 'waveform.return' must be > 0"
			var wsum := 0.0
			for f in ["dwell_top", "plunge", "dwell_bottom", "return"]:
				wsum += float((wf as Dictionary)[f])
			if absf(wsum - float(h["period"])) > 0.01:
				return where + ": 'waveform' parts must sum to 'period'"
		elif mode == "bounce" or mode == "drift":
			for f in ["apex_y", "trough_y"]:
				var e_bo := _req_num(h, f, where, 0.0, false)
				if e_bo != "":
					return e_bo
				if float(h[f]) < 0.0 or float(h[f]) > 720.0:
					return where + ": '" + f + "' outside 0..720"
			if float(h["apex_y"]) >= float(h["trough_y"]):
				return where + ": 'apex_y' must be < 'trough_y'"
			var e_bo2 := _req_num(h, "g", where, 0.0, true)
			if e_bo2 != "":
				return e_bo2
			if float(h["g"]) <= 0.0:
				return where + ": 'g' must be > 0"
			var e_bo3 := _req_num(h, "period", where, 0.0, true)
			if e_bo3 != "":
				return e_bo3
			if float(h["period"]) <= 0.0:
				return where + ": 'period' must be > 0"
			var an: Variant = h.get("anchor", null)
			if typeof(an) != TYPE_DICTIONARY:
				return where + ": 'anchor' must be an object"
			if not ["trough", "apex"].has(str((an as Dictionary).get("event", ""))):
				return where + ": 'anchor.event' must be 'trough' or 'apex' (hard error)"
			var e_an := _req_num(an, "at_s", where + ".anchor", 0.0, false)
			if e_an != "":
				return e_an
		if mode == "bounce" and h.get("collapsible", false) == true:
			for f in ["shrink_s", "respawn_s"]:
				var e_co := _req_num(h, f, where, 0.0, true)
				if e_co != "":
					return e_co
				if float(h[f]) <= 0.0:
					return where + ": '" + f + "' must be > 0"
		if mode == "drift":
			var e_dr := _req_num(h, "vx", where, 0.0, false)
			if e_dr != "":
				return e_dr
			var e_dr2 := _req_num(h, "vx_ramp_s", where, 0.0, false)
			if e_dr2 != "":
				return e_dr2
			# F1 fix-round (DESIGN-SPEC rev. 3.3 §3 D, D17-D4):
			# horizontal start delay. Mirrors check_levels.py.
			var e_dr4 := _req_num(h, "vx_delay_s", where, 0.0, false)
			if e_dr4 != "":
				return e_dr4
			for f in ["wall_cx_min", "wall_cx_max"]:
				var e_dr3 := _req_num(h, f, where, 0.0, true)
				if e_dr3 != "":
					return e_dr3
				if float(h[f]) < 0.0 or float(h[f]) > 1280.0:
					return where + ": '" + f + "' outside 0..1280"
			if float(h["wall_cx_min"]) >= float(h["wall_cx_max"]):
				return where + ": 'wall_cx_min' must be < 'wall_cx_max'"
		var ent: Variant = h.get("entry", null)
		if ent != null:
			if typeof(ent) != TYPE_DICTIONARY:
				return where + ": 'entry' must be an object or null"
			var ek := str((ent as Dictionary).get("kind", ""))
			if ek == "constant_speed":
				var e_en := _req_num(ent, "v", where + ".entry", 0.0, true)
				if e_en != "":
					return e_en
				if float((ent as Dictionary)["v"]) <= 0.0:
					return where + ": 'entry.v' must be > 0"
				if not ["up", "down"].has(str((ent as Dictionary).get("dir", ""))):
					return where + ": 'entry.dir' must be 'up' or 'down' (hard error)"
				if str((ent as Dictionary).get("until", "")) != "first_trough":
					return where + ": 'entry.until' must be 'first_trough'"
				if (ent as Dictionary).has("apex_y"):
					var e_en2 := _req_num(ent, "apex_y", where + ".entry", 0.0, false)
					if e_en2 != "":
						return e_en2
					if float((ent as Dictionary)["apex_y"]) < 0.0 or float((ent as Dictionary)["apex_y"]) > 720.0:
						return where + ": 'entry.apex_y' outside 0..720"
			elif ek == "hold_then_gravity":
				var e_en3 := _req_num(ent, "hold_until_s", where + ".entry", 0.0, false)
				if e_en3 != "":
					return e_en3
				for f in ["first_apex_y", "first_trough_y"]:
					var e_en4 := _req_num(ent, f, where + ".entry", 0.0, false)
					if e_en4 != "":
						return e_en4
					if float((ent as Dictionary)[f]) < 0.0 or float((ent as Dictionary)[f]) > 720.0:
						return where + ": 'entry." + f + "' outside 0..720"
				var e_en5 := _req_num(ent, "first_trough_s", where + ".entry", 0.0, false)
				if e_en5 != "":
					return e_en5
			elif ek == "descend":
				var e_en6 := _req_num(ent, "from_y", where + ".entry", 0.0, false)
				if e_en6 != "":
					return e_en6
				var e_en7 := _req_num(ent, "speed", where + ".entry", 0.0, true)
				if e_en7 != "":
					return e_en7
				if float((ent as Dictionary)["speed"]) <= 0.0:
					return where + ": 'entry.speed' must be > 0"
				var e_en8 := _req_num(ent, "until_s", where + ".entry", 0.0, false)
				if e_en8 != "":
					return e_en8
			else:
				return where + ": unknown entry kind '" + ek + "' (hard error)"
	elif htype == "dotted_line":
		var linked: Variant = h.get("linked", null)
		if not _is_int_num(linked) or int(linked) < 0 or int(linked) >= (lv["hazards"] as Array).size():
			return where + ": linked is not a valid hazard index"
		if int(linked) == i:
			return where + ": linked to itself"
	elif htype == "saw_column":
		# Door 18 D18-1 (03 Dec 2026, L090 only): a rigid
		# translating column of 5 saw discs. x/y is the bbox
		# CENTRE (x0, midpoint of y_centres); w == 2r, h == span
		# + 2r. It enters at enter_at_s, sweeps at `speed` until
		# accel_at_s, then at speed2, and NEVER despawns (a
		# `despawn_at_s` field is a hard error). Shape-only
		# validation (times scale x0.65, speeds x1.54 in
		# nightmare mode -- the checker pins the exact shipped
		# values). Mirrors tools/check_levels.py _check_hazard
		# and hazard_node.gd -- the three must never drift.
		if str(lv.get("id", "")) != "L090":
			return where + ": 'saw_column' is scoped to L090 only"
		if h.has("lethal") and not (h["lethal"] is bool):
			return where + ": 'lethal' must be a bool (hard error)"
		var yc: Variant = h.get("y_centres", null)
		if typeof(yc) != TYPE_ARRAY or (yc as Array).size() != 5:
			return where + ": 'y_centres' must be a list of exactly 5 numbers"
		for v in yc:
			if not _is_num(v):
				return where + ": 'y_centres' entries must be numbers"
		var ycs: Array = yc as Array
		var ymin := float(ycs[0])
		var ymax := float(ycs[0])
		for v in ycs:
			ymin = minf(ymin, float(v))
			ymax = maxf(ymax, float(v))
		for f in ["x0", "r"]:
			var e_sc := _req_num(h, f, where, 0.0, true)
			if e_sc != "":
				return e_sc
			if float(h[f]) <= 0.0:
				return where + ": '" + f + "' must be > 0"
		if absf(float(h["w"]) - 2.0 * float(h["r"])) > 0.01:
			return where + ": saw_column w must be 2r"
		if absf(float(h["h"]) - (ymax - ymin + 2.0 * float(h["r"]))) > 0.01:
			return where + ": saw_column h must be span + 2r"
		if absf(float(h["y"]) - (ymin + ymax) / 2.0) > 0.01:
			return where + ": saw_column y must be the y_centres midpoint"
		if absf(float(h["x"]) - float(h["x0"])) > 0.01:
			return where + ": saw_column x must be x0"
		for f in ["enter_at_s", "speed", "speed2", "accel_at_s"]:
			var e_sc2 := _req_num(h, f, where, 0.0, false)
			if e_sc2 != "":
				return e_sc2
			if float(h[f]) < 0.0:
				return where + ": '" + f + "' must be >= 0"
		if float(h["accel_at_s"]) <= float(h["enter_at_s"]):
			return where + ": 'accel_at_s' must be > 'enter_at_s'"
		if h.has("despawn_at_s"):
			return where + ": the saw_column never despawns (hard error)"
	elif htype == "square_saw":
		# Door 18 D18-1 (03 Dec 2026, L090 only): a rotating
		# square saw -- x/y is the CENTRE, w == h == size. It is
		# hidden outside [appear_at_s, disappear_at_s] and spins
		# with `period`. Shape-only validation (times scale
		# x0.65 in nightmare mode -- the checker pins the exact
		# shipped values). Mirrors tools/check_levels.py
		# _check_hazard and hazard_node.gd -- the three must never
		# drift.
		if str(lv.get("id", "")) != "L090":
			return where + ": 'square_saw' is scoped to L090 only"
		if h.has("lethal") and not (h["lethal"] is bool):
			return where + ": 'lethal' must be a bool (hard error)"
		var e_sq1 := _req_num(h, "size", where, 0.0, true)
		if e_sq1 != "":
			return e_sq1
		if float(h["size"]) <= 0.0:
			return where + ": 'size' must be > 0"
		if absf(float(h["w"]) - float(h["size"])) > 0.01 or absf(float(h["h"]) - float(h["size"])) > 0.01:
			return where + ": square_saw w and h must equal 'size'"
		# (size is read after its _req_num above, so a missing
		# size errors there first.)
		var e_sq2 := _req_num(h, "period", where, 0.0, true)
		if e_sq2 != "":
			return e_sq2
		if float(h["period"]) <= 0.0:
			return where + ": 'period' must be > 0"
		for f in ["appear_at_s", "disappear_at_s"]:
			var e_sq3 := _req_num(h, f, where, 0.0, false)
			if e_sq3 != "":
				return e_sq3
			if float(h[f]) < 0.0:
				return where + ": '" + f + "' must be >= 0"
		if float(h["disappear_at_s"]) <= float(h["appear_at_s"]):
			return where + ": 'disappear_at_s' must be > 'appear_at_s'"
	# Door 17 D17-1/D17-8 (03 Dec 2026): generic hazard fields.
	# `spawn_delay_s` (attempt-clock delay before the hazard is
	# lethal/drawn) is legal on any type -- the D spikes (3.3 s)
	# and the D11 saws both carry it. `teeth_h` / `teeth_n`
	# (spikes only): the drawn tooth height / count -- the L085
	# pit spikes draw 12-px teeth, 80 of them, on a 108-px kill
	# rect. `lethal` (bool) is legal on any type -- false means
	# the hazard never kills (the B disc, the E balls).
	if h.has("spawn_delay_s") and htype != "saw":
		var e_sd := _req_num(h, "spawn_delay_s", where, 0.0, false)
		if e_sd != "":
			return e_sd
	if h.has("teeth_h") or h.has("teeth_n"):
		if htype != "spikes":
			return where + ": 'teeth_h'/'teeth_n' on non-spikes type '" + htype + "' (hard error)"
		if h.has("teeth_h"):
			var e_th := _req_num(h, "teeth_h", where, 0.0, true)
			if e_th != "":
				return e_th
			if float(h["teeth_h"]) <= 0.0:
				return where + ": 'teeth_h' must be > 0"
			if float(h["teeth_h"]) > float(h["h"]):
				return where + ": 'teeth_h' must be <= h"
		if h.has("teeth_n"):
			var tn: Variant = h["teeth_n"]
			if not _is_int_num(tn) or int(tn) < 1:
				return where + ": 'teeth_n' must be an int >= 1"
	if h.has("lethal") and htype != "ball":
		if not (h["lethal"] is bool):
			return where + ": 'lethal' must be a bool (hard error)"
	return ""


static func _validate_geometry(lv: Dictionary, tuning: Dictionary) -> String:
	var vp: Dictionary = tuning.get("viewport", {"width": 1280, "height": 720})
	var W := float(vp.get("width", 1280))
	var floor_y := TTuning.FLOOR_Y
	var env: Dictionary = tuning.get("harness_envelope", {})
	var min_landing := float(env.get("min_landing_width", 48))
	var door_w := TTuning.DOOR_W
	var door_h := TTuning.DOOR_H
	var plats: Array = lv["platforms"]
	for idx in range(plats.size()):
		var p: Dictionary = plats[idx]
		var x := float(p["x"])
		var y := float(p["y"])
		var w := float(p["w"])
		var h := float(p["h"])
		if x < 0 or y < 0 or x + w > W or y + h > floor_y:
			# D14 fix-round 1 (M-4/M-7): the L067 pistons / platR2
			# rest below the frame (see D14_BELOW_FRAME_RECTS) --
			# scoped to those exact rects on L067 only. Door 19
			# rev. 3.5 D19-10: L094 lift 5's 480-tall rest rect
			# likewise extends below the frame (see
			# D19_BELOW_FRAME_RECTS). Mirrors
			# tools/check_levels.py check_bounds.
			if not _d14_below_frame(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					and not _d19_below_frame(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					and not _d21_below_frame(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					and not _d20_above_frame(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					# Door 25 D25 (11 Dec 2026): the L124 walls rest
					# OUTSIDE the frame by design (left [-574, 0,
					# 574, 576], right [1280, 0, 580, 576]) -- they
					# slide into the frame at runtime. Scoped to
					# those two exact rects on L124 only. Mirrors
					# tools/check_levels.py check_bounds.
					and not _d25_side_frame(str(lv.get("id", "")), Rect2(x, y, w, h)):
				return "platforms[%d] outside bounds" % idx
		# D7-2 (Door 7, 28 Nov 2026): spring pads use minima w >= 32
		# / h >= 8 (kind `spring` only); every other kind keeps the
		# 48 / 16 floors. Mirrors tools/check_levels.py check_bounds.
		# Door 8 D8-3 (29 Nov 2026): warp pads use minima w >= 40 /
		# h >= 16 (kind `warp` only -- the pads are 40/42 px wide).
		# Mirrors tools/check_levels.py check_bounds.
		var min_w := 32.0 if str(p["kind"]) == "spring" else (40.0 if str(p["kind"]) == "warp" else min_landing)
		var min_h := 8.0 if str(p["kind"]) == "spring" else MIN_PLATFORM_H
		if w < min_w:
			# Door 14 fix-round 1 (01 Dec 2026, rev. 3.5): kind
			# `visual` platforms are decorative, never landing
			# surfaces -- the L068 bar nubs (w20-22) are visual
			# bumps the hero walks through. Skip the landing
			# minimum for visual entirely (no exact-rect list).
			# Mirrors tools/check_levels.py check_bounds.
			if str(p["kind"]) == "visual":
				pass
			# Polish carve-out P-D2-4 (27 Nov 2026): L009's ten step
			# bands are exactly 40 px wide (official 40 px steps).
			# Scoped to those exact rects on L009 only; any other
			# platform under the landing minimum fails as before.
			# Mirrors tools/check_levels.py check_bounds.
			elif str(lv.get("id", "")) == "L009" \
					and L009_STEP_RECTS.has(Rect2(x, y, w, h)):
				pass
			# D7-6 (Door 7, 28 Nov 2026): frame-edge walls (x <= 4
			# or x+w >= 1276) are structural, never landing
			# surfaces. Scoped to D07 levels only. Mirrors
			# tools/check_levels.py check_bounds.
			elif str(lv.get("id", "")) in ["L031", "L032", "L033", "L034", "L035"] \
					and (x <= 4.0 or x + w >= 1276.0):
				pass
			# D7-6 (Door 7, 28 Nov 2026): the L034 hanging column
			# rect [196,56,44,236] is exempt from the landing
			# minimum (exact rect only). Mirrors
			# tools/check_levels.py check_bounds.
			elif str(lv.get("id", "")) == "L034" \
					and Rect2(x, y, w, h) == Rect2(196, 56, 44, 236):
				pass
			# Door 8 D8-5 (29 Nov 2026): frame-edge walls and the
			# three non-wall w46 rects are structural, never landing
			# surfaces. Exact (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d08_wall_min_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 9 D9-5 (29 Nov 2026): side walls, floating
			# blocks, stems and scale pads/zones are structural /
			# triggers, never landing surfaces (D9-3: scale pads are
			# triggers, not landings). Exact (level, rect) pairs
			# only. Mirrors tools/check_levels.py check_bounds.
			elif _d09_wall_min_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 10 D10-9 (30 Nov 2026): the L049 right side wall
			# is structural, never a landing surface (exact rect
			# only). Mirrors tools/check_levels.py check_bounds.
			elif _d10_wall_min_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 11 D11 (30 Nov 2026): the D vertical bars (w46),
			# ladder rungs (40x6) and C step (16x10) are structural
			# / triggers, never landing surfaces. Exact (level,
			# rect) pairs only. Mirrors tools/check_levels.py
			# check_bounds.
			elif _d11_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 12 D12 C5 (01 Dec 2026): the B pillar/squares
			# (w46), D pipe rects (w46), E blocks (w44/w28) and
			# corner pillar (w46) are structural walls, never
			# landing surfaces. Exact (level, rect) pairs only.
			# Mirrors tools/check_levels.py check_bounds.
			elif _d12_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 13 D13-5 (01 Dec 2026): the B pillars (w46), C
			# door block (w46), D drop_bar (w44) + nub318 (w24) +
			# wall nub (w16) and E notches (w46) + nubs (w44-46)
			# are structural / triggers, never landing surfaces.
			# Exact (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d13_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 14 D14-5 (01 Dec 2026): the A floor nub +
			# dropping section, B left ledge, C spines / wall /
			# nubs / right block, D top block + door pillar, and
			# E staircase blocks are structural / triggers /
			# narrow steps, never wide landing surfaces. Exact
			# (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d14_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 15 D15-R2 (02 Dec 2026): the L072 right wall
			# (w30), the L073 walls (w44/w30), and the L074 left
			# wall (w44) + right wall (w30) are structural walls,
			# never wide landing surfaces. Exact (level, rect)
			# pairs only. Mirrors tools/check_levels.py
			# check_bounds.
			elif _d15_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 16 D16-1 (02 Dec 2026): the L078 top-right mass
			# (w30) and the four L079 walls / pillars (w44/w46/w30/
			# w30) are structural walls, never wide landing surfaces.
			# Fix round 2 cycle 1: the L077 P2 piston (w24) is a
			# moving trigger column, not a wide landing surface.
			# Exact (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d16_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 17 D17-1 (03 Dec 2026): the eight 8-px side
			# walls and the L084 wall strip (w42) are structural
			# walls, never wide landing surfaces. Exact (level,
			# rect) pairs only. Mirrors tools/check_levels.py
			# check_bounds.
			elif _d17_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 18 D18-1 (03 Dec 2026): the three D tabs T1/T2/
			# T3 (38-40 px) and the E tab M3 (42 px) are landing
			# surfaces, never wide landings. Exact (level, rect)
			# pairs only. Mirrors tools/check_levels.py
			# check_bounds.
			elif _d18_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 19 D19-5 (04 Dec 2026): the four D lifts (46
			# px, lift 6 is 42 px) and the four C popups (44 px)
			# are landing surfaces, never wide landings. Exact
			# (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d19_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 20 D20 (05 Dec 2026): the L096 door posts (6w),
			# the L099 side walls (36w/38w) and the L100 pedestal
			# + hub node (44w) are structural, never landings.
			# Exact (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d20_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 21 D21-10 (06 Dec 2026, fix round 1): the 44-wide
			# Soko rects (boxes, landings, plugs, pillars, panels /
			# shafts, lift) are 44 px wide by design, never wide
			# landing surfaces. Exact (level, rect) pairs only.
			# Mirrors tools/check_levels.py check_bounds.
			elif _d21_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 22 (09 Dec 2026): the four L107 bomb products
			# are 32 px wide by design (the bomb pot width); they
			# are the win-route steps (E13). Exact (level, rect)
			# only. Mirrors tools/check_levels.py check_bounds.
			elif _d22_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 23 D23-6 (10 Dec 2026): the D23 sub-48-wide
			# rects are structural bumps, trigger bars or dash-row
			# bounding boxes, never landing surfaces. Exact
			# (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d23_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 24 D24 (10 Dec 2026): the D24 sub-48-wide rects
			# are shafts / notches / dash-row boxes / fence
			# columns, never landing surfaces. Exact pairs only.
			elif _d24_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 25 D25 (11 Dec 2026): the D25 dash-row boxes
			# (h8, one entry per segment) and narrow structural
			# rects, never landing surfaces. Exact pairs only.
			elif _d25_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 26 D26-3 (11 Dec 2026): the L130 pillars are
			# 42-44 px wide by design (the official pillars).
			# Exact (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d26_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			# Door 27 D27 (12 Dec 2026): the L131 walk bands are
			# 4 px tall, the L133 risers and L134 bumps 46 px
			# wide, by design (the official geometry). Exact
			# (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			elif _d27_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			elif _d28_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			elif _d29_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)):
				pass
			elif (_d32_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) or _d33_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) or _d31_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) or _d30_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h))):
				pass
			else:
				return "platforms[%d] w < landing minimum" % idx
		if h < min_h:
			if str(p["kind"]) == "spring":
				return "platforms[%d] h < 8" % idx
			# Door 9 D9-5 (29 Nov 2026): the two C floating-block
			# stems are 10 px tall (rev. 7, R4-5) -- stem tops, not
			# landings. The two C caps are 2 px tall (rev. 7,
			# R4-5b) -- flat top bars, same exemption. Exact
			# (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			# Door 11 D11 (30 Nov 2026): the D ladder rungs (h6)
			# and C step (h10) are structural / triggers, never
			# landings. Exact (level, rect) pairs only. Mirrors
			# tools/check_levels.py check_bounds.
			# Door 14 D14-5 (01 Dec 2026): the A floor nub (h8)
			# is a structural nub, never a landing surface.
			# Door 15 D15-R2 (02 Dec 2026): the four L074 nubs
			# (h12/h10, visual) are structural bumps, never
			# landing surfaces. Exact (level, rect) pairs only.
			if _d09_stem_h8_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d11_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d14_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d15_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d16_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d17_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d18_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d19_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d20_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d21_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d23_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d24_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d25_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d26_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d27_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or _d28_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) \
					or (_d32_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) or _d33_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) or _d31_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h)) or _d30_bounds_exempt(str(lv.get("id", "")), Rect2(x, y, w, h))):
				pass
			else:
				return "platforms[%d] h < 16" % idx
		if str(p["kind"]) == "moving":
			var x2 := x + float(p["dx"])
			var y2 := y + float(p["dy"])
			if x2 < 0 or y2 < 0 or x2 + w > W or y2 + h > floor_y:
				if _d14_moving_end_exempt(str(lv.get("id", "")), Rect2(x2, y2, w, h)):
					pass
				else:
					return "platforms[%d] moving end outside bounds" % idx
		if str(p["kind"]) == "visual" and str(p.get("anim", "")) == "slide":
			# Schema v5: bounds-check the slide end rect (rest + dx).
			var x3 := x + float(p.get("dx", 0.0))
			if x3 < 0 or x3 + w > W:
				if _slide_end_d03_exempt(idx, p, str(lv.get("id", ""))):
					continue
				return "platforms[%d] slide end outside bounds" % idx
	var hazards: Array = lv["hazards"]
	for idx in range(hazards.size()):
		var hz: Dictionary = hazards[idx]
		var htype := str(hz["type"])
		if htype == "saw":
			var cx := float(hz["x"])
			var cy := float(hz["y"])
			if cx < 0 or cx > W or cy < 0 or cy > floor_y:
				return "hazards[%d] saw centre outside bounds" % idx
			if hz.has("path"):
				var path: Dictionary = hz["path"]
				if float(path["x2"]) < 0 or float(path["x2"]) > W or float(path["y2"]) < 0 or float(path["y2"]) > floor_y:
					return "hazards[%d] saw path end outside bounds" % idx
			if hz.has("swing"):
				var sw: Dictionary = hz["swing"]
				if float(sw["pivot_x"]) < 0 or float(sw["pivot_x"]) > W or float(sw["pivot_y"]) < 0 or float(sw["pivot_y"]) > floor_y:
					return "hazards[%d] saw pivot outside bounds" % idx
		elif htype == "ball":
			# Door 17 D17-1 (03 Dec 2026): a ball is centre-checked
			# like a saw (its data x/y is the CENTRE, w/h = 2r) --
			# except the L082 giant disc, which enters from above
			# the frame by design (D17-B1, exact rect only).
			# Mirrors tools/check_levels.py check_bounds.
			if _d17_ball_bounds_exempt(str(lv.get("id", "")), Rect2(float(hz["x"]), float(hz["y"]), float(hz["w"]), float(hz["h"]))):
				pass
			elif float(hz["x"]) < 0 or float(hz["x"]) > W or float(hz["y"]) < 0 or float(hz["y"]) > floor_y:
				return "hazards[%d] ball centre outside bounds" % idx
		elif htype == "saw_column":
			# Door 18 D18-1 (03 Dec 2026): the saw column is
			# centre-checked like a ball (its data x/y is the
			# bbox CENTRE, w/h = 2r / span+2r) -- except the L090
			# column, whose top disc reaches y-56 by design
			# (exact rect only). Mirrors tools/check_levels.py
			# check_bounds.
			if _d18_saw_column_bounds_exempt(str(lv.get("id", "")), Rect2(float(hz["x"]), float(hz["y"]), float(hz["w"]), float(hz["h"]))):
				pass
			elif float(hz["x"]) < 0 or float(hz["x"]) > W or float(hz["y"]) < 0 or float(hz["y"]) > floor_y:
				return "hazards[%d] saw_column centre outside bounds" % idx
		elif htype in ["jetpack_teeth_station", "circuit_saw", "homing_block", "keyrun_saw"]:
			pass  # Door 28/32: own geometry, validated in fields
		elif htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
			# Door 22 (09 Dec 2026): bomb hazards are exempt
			# from the hazard-bounds check -- their nominal rect
			# is the entry band at the top of the screen (and
			# bomb_block carries w/h as [min, max] ranges, not
			# a numeric rect). Mirrors tools/check_levels.py
			# check_bounds (which skips hazards whose x/y/w/h
			# are not all numeric).
			pass
		else:
			var hx := float(hz["x"])
			var hy := float(hz["y"])
			var hw := float(hz["w"])
			var hh := float(hz["h"])
			if hx < 0 or hy < 0 or hx + hw > W or hy + hh > floor_y:
				return "hazards[%d] outside bounds" % idx
	var spawn: Dictionary = lv["spawn"]
	var door: Dictionary = lv["door"]
	var sx := float(spawn["x"])
	var sy := float(spawn["y"])
	if sx < 0 or sx > W or sy < 0 or sy > floor_y:
		return "spawn outside bounds"
	var drect := Rect2(float(door["x"]) - door_w * 0.5, float(door["y"]) - door_h, door_w, door_h)
	if drect.position.x < 0 or drect.position.y < 0 or drect.end.x > W or drect.end.y > floor_y:
		return "door rect outside bounds"
	var near := _hazard_near_point(lv, sx, sy)
	if near != "":
		return "spawn safe zone violated by " + near
	if _hazard_near_door(lv, drect):
		return "door safe zone violated"
	for p2 in plats:
		if str(p2.get("kind", "")) in ["visual", "warp", "scale", "reveal_panel", "climb_shaft", "soko_sweep"]:
			continue  # schema v4: visual has no collision; warp is a non-solid pad; scale is a non-solid trigger -- spawn/door may overlap its face; Door 21: reveal_panel is a non-solid cover, climb_shaft is a non-solid zone, soko_sweep is a non-solid disc.
		var pr := Rect2(float(p2["x"]), float(p2["y"]), float(p2["w"]), float(p2["h"]))
		if sx > pr.position.x and sx < pr.end.x and sy > pr.position.y and sy < pr.end.y:
			# Door 21 (06 Dec 2026, fix round 1): the L103 spawn
			# stands on the soko_box embedded in the H6 floor --
			# the point is strictly inside the floor rect but on
			# the box top. Exact (level, rect) only. Mirrors the
			# checker (check_safe_zones_and_ground).
			if _d21_spawn_inside_exempt(str(lv.get("id", "")), pr) or _d24_spawn_inside_exempt(str(lv.get("id", "")), pr) or _d25_spawn_inside_exempt(str(lv.get("id", "")), pr) or _d27_spawn_inside_exempt(str(lv.get("id", "")), pr):
				pass
			else:
				return "spawn is inside a platform"
		if pr.intersects(drect) and not _d09_door_block_exempt(str(lv.get("id", "")), pr) and not _d18_door_block_exempt(str(lv.get("id", "")), pr) and not _d19_door_block_exempt(str(lv.get("id", "")), pr) and not _d20_door_block_exempt(str(lv.get("id", "")), pr) and not _d21_door_block_exempt(str(lv.get("id", "")), pr) and not _d22_door_block_exempt(str(lv.get("id", "")), pr) and not _d23_door_block_exempt(str(lv.get("id", "")), pr) and not _d24_door_block_exempt(str(lv.get("id", "")), pr) and not _d25_door_block_exempt(str(lv.get("id", "")), pr) and not _d26_door_block_exempt(str(lv.get("id", "")), pr) and not _d27_door_block_exempt(str(lv.get("id", "")), pr) \
				and not _d28_door_block_exempt(str(lv.get("id", "")), pr):
			# Door 18 (03 Dec 2026): the L090 door rect overlaps
			# M8 by 6 px only because the checker's 36x54 door is
			# taller than the video door (34x42, top y536; M8
			# bottom y530 -- 6 px clearance in the video). Exact
			# (level, rect) only. Mirrors tools/check_levels.py
			# D18_DOOR_BLOCK_EXEMPT.
			# Door 19 (04 Dec 2026): the L095 door rect overlaps
			# mid mass 3 by 6 px only because the checker's 36x54
			# door is taller than the video door (panel 36 tall,
			# top y540; mass bottom y528 -- 12 px clearance in the
			# video). Exact (level, rect) only. Mirrors
			# tools/check_levels.py D19_DOOR_BLOCK_EXEMPT.
			return "door rect blocked by a platform"
	var spawn_ground := _ground_kinds(lv, sx, sy)
	var door_ground := _ground_kinds(lv, float(door["x"]), float(door["y"]))
	if spawn_ground.is_empty():
		# Door 23 D23-14 (10 Dec 2026, DESIGN-SPEC rev. 3
		# DATA-20): the L113 hero spawns over the Bar-1 left gap
		# (306, 100) -- normal form -- and falls through it to
		# Bar 2; the mirror form is (974, 100). Scoped to that
		# exact spawn only. Mirrors the checker
		# (check_safe_zones_and_ground).
		if str(lv.get("id", "")) == "L113" and (Vector2(sx, sy) == Vector2(306, 100) or Vector2(sx, sy) == Vector2(974, 100)):
			pass
		# Door 27 D27-18 (12 Dec 2026): the L131 hero spawns at
		# (304, 194), 2 px below the lip band bottom (band
		# [232,188,94,4], feet = band bottom + 2); the physics
		# engine settles him onto the band (the D26 L127 spawn
		# pattern). Scoped to that exact spawn only, normal +
		# mirror. Mirrors the checker (check_safe_zones_and_ground).
		elif str(lv.get("id", "")) == "L131" and (Vector2(sx, sy) == Vector2(304, 194) or Vector2(sx, sy) == Vector2(976, 194)):
			pass
		elif str(lv.get("id", "")) in ["L146", "L148", "L149"] and Vector2(sx, sy) in [Vector2(184, 482), Vector2(1096, 482), Vector2(660, 180), Vector2(620, 180), Vector2(120, 470), Vector2(1160, 470)]:
			pass  # Door 30: push-block / falling / jetpack spawn
		else:
			return "spawn does not stand on solid ground"
	# Door 23 D23-14 (10 Dec 2026): the empty-ground L113 spawn
	# must also skip the stable-ground check below -- the two
	# ifs are separate here (the checker uses an elif chain, so
	# its carve-out skips both). For every other level the
	# empty case already returned above, so this guard changes
	# nothing else.
	if not spawn_ground.is_empty() and not _has_stable(spawn_ground):
		# Door 20 D20-1 (05 Dec 2026): L100's spawn stands on
		# the lever_swing stack at rest -- the six bars are
		# stacked and still until the hero steps on them, so the
		# stack top is stable ground at load. Scoped to L100
		# only (normal + mirror), and only when a lever_swing
		# rect is among the spawn-ground platforms. STABLE_KINDS
		# is NOT widened (the bars move once triggered).
		# Mirrors the checker (check_safe_zones_and_ground).
		if str(lv.get("id", "")) == "L100" and spawn_ground.has("lever_swing"):
			pass
		elif str(lv.get("id", "")) in ["L101", "L103"] and spawn_ground.has("soko_box"):
			# Door 21 (06 Dec 2026): L101/L103 spawn stands on the
			# soko_box (rest state is stable ground; the box never
			# moves). Scoped to these two levels only, and only when
			# a soko_box is among the spawn-ground platforms.
			# Mirrors the checker (check_safe_zones_and_ground).
			pass
		elif str(lv.get("id", "")) == "L105" and spawn_ground.has("soko_lift"):
			# Door 21 (06 Dec 2026): L105 spawn stands on the
			# soko_lift box (rest state is stable ground; the box
			# only rises after the hero boards). Scoped to L105
			# only, and only when a soko_lift is among the
			# spawn-ground platforms. Mirrors the checker.
			pass
		elif str(lv.get("id", "")) == "L137" and spawn_ground.has("spawn_block"):
			# Door 28 model round: spawn stands on spawn_block
			# (solid until hero leaves). Mirrors checker.
			pass
		elif str(lv.get("id", "")) == "L119" and spawn_ground.has("dash_row"):
			# Door 24 D24 (10 Dec 2026): L119's spawn stands on
			# the y144 dash row (the dash rows ARE the standing
			# surfaces of L119, stable by design). Scoped to L119
			# only, and only when a dash_row is among the
			# spawn-ground platforms. Mirrors the checker
			# (check_safe_zones_and_ground).
			pass
		elif str(lv.get("id", "")) == "L133" and spawn_ground.has("beat_row"):
			# Door 27 D27 (12 Dec 2026): L133's spawn stands on
			# the y532 beat row (the beat rows ARE the standing
			# surfaces of L133; the row is ON at attempt start
			# and the dashes stay solid when OFF). Scoped to
			# L133 only, and only when a beat_row is among the
			# spawn-ground platforms. Mirrors the checker
			# (check_safe_zones_and_ground).
			pass
		elif str(lv.get("id", "")) == "L145" and spawn_ground.has("dashed"):
			# Door 29 D29: L145 spawn stands on the bottom dashed
			# group (always purple/solid, spec section 3.7).
			pass
		elif str(lv.get("id", "")) == "L110" and spawn_ground.has("crumble_bar"):
			# Door 22 (09 Dec 2026): L110 spawn stands on Bar 1
			# (a crumble_bar in its rest state -- stable ground;
			# the bar only crumbles after the hero leaves it).
			# Scoped to L110 only, and only when a crumble_bar
			# is among the spawn-ground platforms. Mirrors the
			# checker (check_safe_zones_and_ground).
			pass
		else:
			return "spawn stands only on timed/falling ground"
	if door_ground.is_empty():
		# Door 10 D10-4 (30 Nov 2026): L049's door floats over the
		# shaft void by design (it slides across on its dock, which
		# is visual, never ground). The door has no solid ground
		# under it at load. Scoped to L049 only. Mirrors the
		# checker (check_safe_zones_and_ground).
		# Door 12 D12 C12 (01 Dec 2026): L056's door floats in the
		# void by design (home base (1175, 484) and fled base
		# (1175, 340) have no platform top within tolerance; the
		# only A platform is the spawn ledge x4-144). Scoped to
		# L056 only. Mirrors the checker (check_grounding).
		# Door 21 D21-13 (06 Dec 2026): L105's door is
			# wall-mounted on the room's right wall (x900, base
			# y526, void below; fix round 1, Verifier F-1 -- was
			# y576) by design. Scoped to L105 only.
			# Mirrors the checker (check_safe_zones_and_ground).
		# Door 24 D24-5 / D24-10 (10 Dec 2026): the L117 door
		# is embedded in the tower top (base cell = tower top
		# y48) and the L119 door stands on the y528 dash row
		# (base cell = y528 row) -- neither has a solid top
		# within tolerance at the door base. Scoped to these
		# two levels only. Mirrors the checker.
		# Door 25 D25 (11 Dec 2026): the L124 door hangs over
			# the shaft edge (the sliding door's rest rect is the
			# door; no solid top within tolerance at x1214) and
			# the L125 door is embedded in its door block (D25-14)
			# -- neither stands on a solid top by design. Scoped
			# to these two levels only. Mirrors the checker.
		if str(lv.get("id", "")) not in ["L049", "L056", "L105", "L117", "L119", "L124", "L125", "L126", "L127", "L128", "L129", "L130", "L137", "L140"]:
			return "door does not stand on solid ground"
	elif not _has_stable(door_ground):
		# Door 19 D19-3 (04 Dec 2026): L094's door rides lift 6 --
		# it is mounted on the lift (panel base = lift top - 4),
		# so the lift is the door's ground by design. Scoped to
		# L094 only, and only when a carries_door lift is among
		# the door-ground platforms. Mirrors the checker
		# (check_safe_zones_and_ground).
		if str(lv.get("id", "")) == "L094":
			var _d19_carrier := false
			for _gp in (lv.get("platforms", []) as Array):
				if str((_gp as Dictionary).get("kind", "")) != "lift":
					continue
				if not bool((_gp as Dictionary).get("carries_door", false)):
					continue
				if absf(float((_gp as Dictionary).get("y", 0)) - float(door["y"])) <= GROUND_TOL \
						and float((_gp as Dictionary).get("x", 0)) <= float(door["x"]) \
						and float(door["x"]) <= float((_gp as Dictionary).get("x", 0)) + float((_gp as Dictionary).get("w", 0)):
					_d19_carrier = true
			if not _d19_carrier:
				return "door stands only on timed/falling ground"
		else:
			return "door stands only on timed/falling ground"
	return ""


# Warn-and-load visual rules 7 (grounding) and 8 (HUD keep-out) from
# LEVEL_SCHEMA.md v3. Returns one string per violation, each naming the
# level id and the rule. Callers must run validate_level first: this
# function assumes fields exist and geometry is in bounds. It mirrors
# the checker's geometric predicates; deliberate simplifications where
# the schema text leaves a reading open (the verification lane
# cross-checks zero warnings on the shipped file, so drift surfaces):
# - Swing arcs are 13 UNIFORM samples from -half-arc to +half-arc
#   (the motion-time sine sampling in _hazard_near_door covers the
#   same extremes but clusters samples; uniform sampling matches the
#   schema's "13-sample swing arc" wording).
# - Path saws are checked at endpoints only, per the schema wording;
#   the path interior is not sampled (exact for the y-extent, since
#   the path is a straight segment).
# - Hanging (Lane D patch, v1.0.9; mirrors check_levels.py): a solid
#   is grounded if its top touches a grounded solid's bottom with
#   >= 8px x-overlap (gap <= 4). Needed for L127's hanging blocks
#   and the D32 hanging arch.
# - Resting support must be GROUNDED solids, with the checker's
#   combined-overlap rule: one support with >= 48px overlap, or both
#   end regions on supports totalling >= 48px (gap <= 4).
# - Ends-touching has NO shape test (Lead decision, LEVEL_SCHEMA.md
#   v3 rule 7): "vertical" means grounded-via-fixpoint. Any grounded
#   solid counts if the y-overlap is >= 8px.
# - Pillar-connected follows the checker exactly: the pillar must
#   itself be grounded (fixpoint), w >= 48, top touching the
#   platform bottom (gap <= 4), x-span within the platform span.
# - Shaft columns must span the sweep y-range within a 4px slack.
# - Resting for dashed/falling/tilting/moving uses the same
#   combined-overlap rule as solids (checker _resting_on).
# - Hazard supports (spike seats, saw touch, column bottom) may be
#   ANY solid rect, with >= 8px overlap (checker seating rule); a
#   floating support is flagged once by the platform rule instead of
#   once per hazard. Grounded is required only where the schema says
#   so: down-spike beams, column beams, swing pivots, and shaft
#   columns.
# - Moving platforms: shaft-flanking uses the full sweep rect;
#   resting uses the home rect.
# - Rule 7 exception (v1.0.9 Lane A): a qualifying floating
#   main-floor slab (widest solid, tie -> lowest top; w >= 800,
#   h >= 100, top in y 200..500) is seeded grounded, exactly as in
#   the checker (see _vis_main_floor_index / SLAB_* constants).
# - Rule 7 Door-2 carve-out B1(b), 25 Nov 2026 (user decision): L006's
#   upper walk band [672,290,268,16] is seeded grounded iff it is
#   exactly that rect AND a `visual` mass's bottom touches its top
#   with >= 48 px x-overlap -- the visual face carries it. Any other
#   floating solid fails exactly as before. Mirrors
#   tools/check_levels.py RULE7_D02_UPPER_BAND_* -- the two must never
#   drift.
static func validate_visual_rules(lv: Dictionary, tuning: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var id := str(lv.get("id", "?"))
	var floor_y := TTuning.FLOOR_Y
	var plats: Array = lv.get("platforms", [])
	var hazards: Array = lv.get("hazards", [])
	var grounded := _vis_grounded_flags(plats, floor_y, id)
	for i in range(plats.size()):
		var p: Dictionary = plats[i]
		var kind := str(p.get("kind", ""))
		if kind == "visual":
			continue  # schema v4: visual is exempt from grounding and can never be a support
		if kind == "warp":
			continue  # Door 8: warp is a floating non-solid pad, exempt from grounding (D8-6 seeds the solids)
		if kind == "scale":
			continue  # Door 9: scale is a non-solid trigger pad/zone, exempt from grounding (D9-6 seeds the solids)
		if kind == "train":
			continue  # Door 10: train doors are runtime-driven door assemblies, exempt from grounding (they rest on the walk band at load; the runtime moves them)
		if kind == "solid":
			if not grounded[i]:
				out.append("level %s rule 7: platforms[%d] solid is not grounded (floating)" % [id, i])
		elif kind == "proximity_slide":
			# Door 12 D12: a proximity_slide block is solid wall
			# geometry (seeded grounded by D12_GROUNDING_SEED_RECTS
			# like a solid); an unseeded one fails like a solid.
			if not grounded[i]:
				out.append("level %s rule 7: platforms[%d] proximity_slide is not grounded (floating)" % [id, i])
		elif _vis_rule7_d03_step_exempt(i, plats, id):
			continue  # D7-5(a): L014 travelling step, visual-face carried
		elif _vis_rule7_d06_exempt(i, plats, id):
			continue  # D7-D8: D06 dynamic platform, video-proven floating
		elif kind == "spring" and _vis_rule7_d07_exempt(i, plats, id):
			continue  # D7-11: D07 floating spring, video-proven
		elif kind == "spring" and _vis_spring_stem_supported(i, plats, grounded):
			continue  # D7-11: static spring stem rests on a grounded solid
		elif kind in ["falling", "drop_bar"] and _d13_grounding_seed(id, _vis_rect(p)):
			continue  # D13-6: the seeded L061 falling platform and
			# L064 drop_bar are grounded by exact rect (they are
			# floating by design -- the falling platform fires on
			# approach, the bar hangs from the play-area top).
		elif kind in ["falling", "moving"] and _d14_grounding_seed(id, _vis_rect(p)):
			continue  # D14-5: the seeded L066 falling dropping
			# section and the D14 moving platforms (A lift, B
			# pistons / platR2, E staircase / pillar 2 / lift /
			# sliders) are grounded by exact rect (they are
			# runtime-driven movers, floating by design).
		elif kind in ["moving", "dashed"] and _d25_grounding_seed(id, _vis_rect(p)):
			continue  # Door 25 D25 (11 Dec 2026): the seeded
			# L121 moving bar segment and the L124 moving left
			# wall and the L125 dashed square are grounded by
			# exact rect (they are runtime-driven, floating by
			# design). Mirrors tools/check_levels.py
			# check_grounding.
		elif kind == "falling" and _d18_grounding_seed(id, _vis_rect(p)):
			continue  # Door 18 D18-7 (03 Dec 2026): the seeded
			# L086 P2 falling platform is grounded by exact rect
			# (it sinks 30 px/s to y376, floating by design).
			# Mirrors tools/check_levels.py check_grounding.
		elif kind == "piston" and id == "L077" and _vis_rect(p) == Rect2(382, 288, 24, 240):
			continue  # Fix round 2 cycle 1 (R2-A1(b)): the L077 P2
			# piston is 24 px wide (the official S2 slot) -- it can
			# never meet the 48-px resting overlap by construction,
			# and its sweep (drop 460) is never shaft-flanked. It
			# is a runtime-driven column inside the grounded bar;
			# the checker skips piston grounding entirely (D16
			# amendment). Exact rect only.
		elif kind == "thinning":
			# Door 17 D17-4 (03 Dec 2026): the L081 thinning
			# platform floats by design (it thins away under the
			# ball); it passes iff seeded grounded by
			# D17_GROUNDING_SEED_RECTS. Mirrors
			# tools/check_levels.py check_grounding -- the two must
			# never drift.
			if not grounded[i]:
				out.append("level %s rule 7: platforms[%d] thinning is not grounded (floating)" % [id, i])
		elif kind in ["crate", "rise_slab", "slide_slab", "rise_bridge"]:
			# Door 18 D18-7 (03 Dec 2026): crates / rise slabs /
			# slide slabs / the rise bridge are grounded by exact
			# rect (D18_GROUNDING_SEED_RECTS) or by resting on
			# grounded solids (or a seeded crate, e.g. C1b on C1a)
			# or by shaft-flank. A crate that rests on a solid it
			# later slides off (C1b/C2b) is seeded because its
			# support leaves. Any other floating crate / slab fails
			# exactly as before. Mirrors tools/check_levels.py
			# check_grounding -- the two must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["lift", "popup", "rise_slide", "pit_fill"]:
			# Door 19 D19-8 (04 Dec 2026): lifts / popups / the
			# rise_slide / the pit_fill are grounded by exact
			# rect (D19_GROUNDING_SEED_RECTS) or by resting on
			# grounded solids or by shaft-flank. Any other
			# floating lift / popup / slide / fill fails exactly
			# as before. Mirrors tools/check_levels.py
			# check_grounding -- the two must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["lever_slab", "lever_rotor", "lever_square", "lever_bridge", "lever_swing"]:
			# Door 20 D20-8 (05 Dec 2026): levers are grounded by
			# exact rect (D20_GROUNDING_SEED_RECTS) or by resting
			# on grounded solids or by shaft-flank. Any other
			# floating lever fails exactly as before. Mirrors
			# tools/check_levels.py check_grounding -- the two
			# must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["soko_box", "soko_disc", "soko_lift", "reveal_panel", "climb_shaft"]:
			# Door 21 D21-15 (06 Dec 2026): Soko kinds are grounded
			# by exact rect (D21_GROUNDING_SEED_RECTS, load-state
			# only) or by resting on grounded solids or by
			# shaft-flank. Any other floating Soko kind fails
			# exactly as before. Mirrors tools/check_levels.py
			# check_grounding -- the two must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["bomb_product", "bomb_bar", "crumble_bar"]:
			# Door 22 (09 Dec 2026): Bomb kinds are grounded by
			# exact rect (D22_GROUNDING_SEED_RECTS, load-state
			# only) or by resting on grounded solids or by
			# shaft-flank. Any other floating Bomb kind fails
			# exactly as before. Mirrors tools/check_levels.py
			# check_grounding -- the two must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["moving_gap", "pit_segment", "popup_block", "sliding_door"]:
			# Door 25 D25 (11 Dec 2026): the new D25 kinds are
			# grounded by exact rect (D25_GROUNDING_SEED_RECTS,
			# load-state only) or by resting on grounded solids
			# or by shaft-flank. Any other floating new-kind
			# fails exactly as before. Mirrors
			# tools/check_levels.py check_grounding -- the two
			# must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["beat_row", "blink_segment", "slide_bump", "pulse_bar"]:
			# Door 27 D27 (12 Dec 2026): the new D27 kinds are
			# grounded by exact rect (D27_GROUNDING_SEED_RECTS,
			# load-state only) or by resting on grounded solids
			# or by shaft-flank. Any other floating new-kind
			# fails exactly as before. Mirrors
			# tools/check_levels.py check_grounding -- the two
			# must never drift.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind in ["descending_pillar", "tab_square"]:
			# Door 28 D28-3: seeded exact rect or resting/shaft.
			if not grounded[i] and not _vis_resting_on(_vis_rect(p), plats, grounded, id) and not _vis_platform_supported(i, plats, grounded, id):
				out.append("level %s rule 7: platforms[%d] %s is unsupported (needs seed, shaft-flank or resting ends)" % [id, i, kind])
		elif kind == "key_cover":
			# Door 32 fix round 1 (DATA-11): grounding-exempt
			# by kind; exact rects pinned by D32_EXPECTED.
			# Mirrors tools/check_levels.py check_grounding.
			pass
		elif kind in ["spring_pad", "dash_row", "proximity_gate"]:
			# Door 23 (10 Dec 2026): the D23 kinds are
			# grounding-exempt by kind -- spring_pads are floating
			# launch triggers (D23-4), dash rows are floating
			# one-way standables (D23-3) and the proximity gate is
			# a floating fade trigger. Standability is proven by
			# the runtime probes (G8/G10), not by the static graph.
			# Mirrors tools/check_levels.py check_grounding.
			pass
		elif kind == "soko_sweep":
			# Door 21 D21-19 (06 Dec 2026): the sweep discs are
			# grounding-exempt by kind -- their rest rects breach
			# y720 by design and they hang from above the frame.
			# Scoped to the exact rest rects in
			# D21_BELOW_FRAME_RECTS. Mirrors
			# tools/check_levels.py check_grounding.
			if not _d21_below_frame(id, _vis_rect(p)):
				out.append("level %s rule 7: platforms[%d] soko_sweep is unsupported (needs an exact D21-19 rest rect)" % [id, i])

		elif not _vis_platform_supported(i, plats, grounded, id):
			out.append("level %s rule 7: platforms[%d] %s is neither shaft-flanked nor resting" % [id, i, kind])
	for i in range(hazards.size()):
		_vis_check_hazard_grounding(hazards[i], i, plats, grounded, floor_y, id, out)
	# Rule 8: no drawn extent in y < 90; spawn feet >= 134; door >= 174.
	var spawn: Dictionary = lv.get("spawn", {})
	if float(spawn.get("y", 0)) < SPAWN_MIN_Y:
		# Polish carve-out P-D2-13 (27 Nov 2026): L008's cap spawn
		# (646,98) is the official Stage C start (feet y98 < 134).
		# Scoped to that exact spawn on L008 only. Mirrors
		# tools/check_levels.py L008_CAP_SPAWN.
		# Door 7 D7-4 (28 Nov 2026): L034's cap spawn (118,100) is
		# the official Stage D start (feet y100 < 134). Scoped to
		# that exact spawn on L034 only. Mirrors
		# tools/check_levels.py D07_CAP_SPAWN.
		# Door 10 D-1 (coordinator decision, 30 Nov 2026): L048's
		# cap spawn (646,98) is the official Stage C start (feet
		# y98 < 134). Scoped to that exact spawn on L048 only.
		# Mirrors tools/check_levels.py D10_CAP_SPAWN.
		# Door 11 D11 C6 (30 Nov 2026): L054's spawn (154,98) is
		# the official Stage D start (feet y98 < 134). Scoped to
		# that exact spawn on L054 only. Mirrors
		# tools/check_levels.py D11_CAP_SPAWN.
		# Door 14 D14-6 (01 Dec 2026): L069's spawn (644,96) is
		# the official Stage D start (feet y96 < 134). Scoped to
		# that exact spawn on L069 only. Mirrors
		# tools/check_levels.py D14_CAP_SPAWN.
		# Door 18 (03 Dec 2026): L090's cap spawn (1164,94) is
		# the official Stage E start (feet y94 < 134). Scoped to
		# that exact spawn on L090 only, plus its mirror form
		# (116, 94). Mirrors tools/check_levels.py D18_CAP_SPAWN.
		if not (id == "L008" and Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == L008_CAP_SPAWN) \
				and not (id == "L034" and Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == D07_CAP_SPAWN) \
				and not (id == "L048" and Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == D10_CAP_SPAWN) \
				and not (id == "L054" and Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == D11_CAP_SPAWN) \
				and not (id == "L069" and Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == D14_CAP_SPAWN) \
				and not (id == "L090" and _d18_cap_spawn(float(spawn.get("x", 0)), float(spawn.get("y", 0)))) \
				and not (id == "L113" and (Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == Vector2(306, 100) or Vector2(float(spawn.get("x", 0)), float(spawn.get("y", 0))) == Vector2(974, 100))):
			out.append("level %s rule 8: spawn feet y < 134 (hero head enters HUD band)" % id)
	var door: Dictionary = lv.get("door", {})
	if float(door.get("y", 0)) < DOOR_MIN_Y:
		# Door 9 D9-18(d) (29 Nov 2026): L043's door stands on a
		# high ledge (base y148 < 174) -- the official door is high
		# in the room. Scoped to that exact door on L043 only.
		# Mirrors tools/check_levels.py D09_LEDGE_DOOR.
		# Door 12 D12 C3 (01 Dec 2026): L060's door stands on the
		# corner ledge (base y148 < 174). Scoped to that exact
		# door on L060 only. Mirrors tools/check_levels.py
		# D12_LEDGE_DOOR.
		# Door 14 D14-7 (01 Dec 2026): L067's door stands on a
		# high ledge (base y142 < 174). Scoped to that exact
		# door on L067 only. Mirrors tools/check_levels.py
		# D14_LEDGE_DOOR.
		# Door 15 D15-E1 (02 Dec 2026): L075's door stands on
		# bar 1 (base y144 < 174). Scoped to that exact door on
		# L075 only. Mirrors tools/check_levels.py D15_LEDGE_DOOR.
		# Door 21 D21-14 (06 Dec 2026): the L101/L102 doors stand
		# on the top-corridor / top-bar walk lines (base y142) and
		# the L103 door stands on the door block (base y94).
		# Scoped to these three exact doors only. Mirrors
		# tools/check_levels.py D21_LEDGE_DOORS.
		var _d21_ledge := false
		for _pair in D21_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d21_ledge = true
		# Door 23 D23-1 / D23-2 (10 Dec 2026): the L114 door
		# stands on the door ledge and the L115 door on the tower
		# base block (base y146 < 174, above the 144 hard
		# minimum). Scoped to these two exact doors only. Mirrors
		# tools/check_levels.py D23_LEDGE_DOORS.
		var _d23_ledge := false
		for _pair in D23_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d23_ledge = true
		# Door 24 D24-5 / D24-10 (10 Dec 2026): the L117 door is
		# embedded in the tower top (base y102 < 174) and the
		# L119 door stands on the y528 dash row (base y576, no
		# solid top within tolerance). Scoped to these two exact
		# doors only. Mirrors tools/check_levels.py
		# D24_LEDGE_DOORS.
		var _d24_ledge := false
		for _pair in D24_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d24_ledge = true
		# Door 25 D25-14 (11 Dec 2026): the L125 door is embedded
		# in its door block (base y142 < 174, frame top y88 < 90
		# keep-out) by design. Scoped to that one exact door
		# only, plus its mirror form. Mirrors
		# tools/check_levels.py D25_LEDGE_DOORS.
		var _d25_ledge := false
		for _pair in D25_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d25_ledge = true
		var _d28_ledge := false
		for _pair in D28_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d28_ledge = true
		var _d29_ledge := false
		for _pair in D29_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d29_ledge = true
		var _d32_ledge := false
		for _pair in D32_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d32_ledge = true
		var _d33_ledge := false
		for _pair in D33_LEDGE_DOORS:
			if id == str(_pair[0]) and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (_pair[1] as Vector2):
				_d33_ledge = true
		if not (id == "L043" and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == (D09_LEDGE_DOOR[1] as Vector2)) \
				and not (id == "L060" and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == D12_LEDGE_DOOR) \
				and not (id == "L067" and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == D14_LEDGE_DOOR) \
				and not (id == "L075" and Vector2(float(door.get("x", 0)), float(door.get("y", 0))) == D15_LEDGE_DOOR) \
				and not _d21_ledge and not _d23_ledge and not _d24_ledge and not _d25_ledge and not _d28_ledge and not _d29_ledge and not _d32_ledge and not _d33_ledge:
			out.append("level %s rule 8: door base y < 174 (door top enters HUD band)" % id)
	for i in range(plats.size()):
		var sweep := _vis_sweep_rect(plats[i])
		if sweep.position.y < HUD_KEEPOUT_Y:
			# Polish carve-out P-D2-15 (27 Nov 2026): L008's Stage C
			# backdrop visuals have tops at y52 (official). Scoped
			# to those four exact rects on L008 only. Mirrors
			# tools/check_levels.py L008_STAGE_C_EXEMPT_RECTS.
			if id == "L008" and L008_STAGE_C_RECTS.has(sweep):
				continue
			# Door 5 D7-D4 (27 Nov 2026): L022/L023 ceilings top y56
			# (official). Scoped to those two exact rects on L022/L023
			# only. Mirrors tools/check_levels.py
			# D05_KEEPOUT_PLATFORM_RECTS.
			if (id == "L022" or id == "L023") and D05_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 6 D7-D4 (28 Nov 2026): L026-L030 beam/pillar tops
			# y56 (official). Scoped to those exact rects on L026-L030
			# only. Mirrors tools/check_levels.py
			# D06_KEEPOUT_PLATFORM_RECTS.
			if id in ["L026", "L027", "L028", "L029", "L030"] and D06_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 7 D7-4 (28 Nov 2026): L031-L035 ceilings/walls
			# top y56 (official). Scoped to those exact rects on
			# L031-L035 only. Mirrors tools/check_levels.py
			# D07_KEEPOUT_PLATFORM_RECTS.
			if id in ["L031", "L032", "L033", "L034", "L035"] and D07_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 8 D8-4 (29 Nov 2026): L036-L040 top bands / top
			# mass / wall tops y56 (official). Scoped to those exact
			# rects on L036-L040 only. Mirrors tools/check_levels.py
			# D08_KEEPOUT_PLATFORM_RECTS.
			if id in ["L036", "L037", "L038", "L039", "L040"] and D08_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 9 D9-4 (29 Nov 2026): L041-L045 top masses /
			# walls y8 (official). Scoped to those exact rects on
			# L041-L045 only. Mirrors tools/check_levels.py
			# D09_KEEPOUT_PLATFORM_RECTS.
			if id in ["L041", "L042", "L043", "L044", "L045"] and D09_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 10 D10-2 (30 Nov 2026): L046-L050 ceiling
			# masses / walls y0/y52 (official, measured). Scoped
			# to those exact rects on L046-L050 only. Mirrors
			# tools/check_levels.py D10_KEEPOUT_PLATFORM_RECTS.
			if id in ["L046", "L047", "L048", "L049", "L050"] and D10_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 11 D11 C5 (30 Nov 2026): the D top mass and E
			# top blocks sit at y52 (official, measured). Scoped
			# to those exact rects on L054/L055 only. Mirrors
			# tools/check_levels.py D11_KEEPOUT_PLATFORM_RECTS.
			if id in ["L054", "L055"] and D11_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 12 D12 C2 (01 Dec 2026): the C ceiling band, D
			# above-gap pipe rects and E corner pillar sit at y52
			# (official, measured). Scoped to those exact rects
			# on L058/L059/L060 only. Mirrors
			# tools/check_levels.py D12_KEEPOUT_PLATFORM_RECTS.
			if id in ["L058", "L059", "L060"] and D12_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 13 D13-4 (01 Dec 2026): the ceiling notches /
			# top bars (y52), the L064 drop_bar (y52) + nub318
			# (y52) and the L065 ceiling band (y52) sit at y52
			# (official, measured). Scoped to those exact rects
			# on L061-L065 only. Mirrors
			# tools/check_levels.py D13_KEEPOUT_PLATFORM_RECTS.
			if id in ["L061", "L062", "L063", "L064", "L065"] and D13_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 14 D14-4 (01 Dec 2026): the L068 ceiling band
			# (y52) sits at y52 (official, measured). Scoped to
			# that exact rect on L068 only. Mirrors
			# tools/check_levels.py D14_KEEPOUT_PLATFORM_RECTS.
			if id in ["L068"] and D14_KEEPOUT_PLATFORM_RECTS.has(sweep):
				continue
			# Door 15 D15-R8 (02 Dec 2026): the L071 pillar /
			# crossbar tops (y52), the L072 right wall (y52), the
			# L073 walls (y70/y52), and the L074 walls / pillars /
			# top bars (y70/y52/y48) sit at y48-y70 (official,
			# measured). Scoped to those exact rects on L071-L074
			# only. Mirrors tools/check_levels.py
			# D15_KEEPOUT_PLATFORM_RECTS.
			if _d15_keepout_exempt(id, sweep):
				continue
			# Door 16 D16 (02 Dec 2026): the L077 ceiling slab, the
			# L078 top-right mass + SPT, and the L079 walls / pillars
			# sit at y52 (official, measured). Scoped to those exact
			# rects on L077-L079 only. Mirrors tools/check_levels.py
			# D16_KEEPOUT_PLATFORM_RECTS.
			if _d16_keepout_exempt(id, sweep):
				continue
			# Door 17 D17-5 (03 Dec 2026): the L081 top surround
			# band, the L082/L084 side walls + side surrounds, and
			# the L083 top band + side walls + side surrounds sit
			# at y0-y48 (official, measured). Scoped to those exact
			# rects on L081-L084 only. Mirrors tools/check_levels.py
			# D17_KEEPOUT_PLATFORM_RECTS.
			if _d17_keepout_exempt(id, sweep):
				continue
			# Door 18 D18-5 (03 Dec 2026): the top/side surrounds
			# + the E maze bars M1/M3 + the D wall W1 sit at y0-y52
			# (official, measured). Scoped to those exact rects on
			# L086-L090 only. Mirrors tools/check_levels.py
			# D18_KEEPOUT_PLATFORM_RECTS.
			if _d18_keepout_exempt(id, sweep):
				continue
			# Door 19 D19-6 (04 Dec 2026): the A surround + top
			# band, the B ceiling masses + the two piston swept
			# rects (y0 cap is a MODEL choice), the D top band,
			# and the E left top mass sit at y0-y52 (official,
			# measured). Scoped to those exact rects on L091-L095
			# only. Mirrors tools/check_levels.py
			# D19_KEEPOUT_PLATFORM_RECTS.
			if _d19_keepout_exempt(id, sweep):
				continue
			# Door 20 D20 (05 Dec 2026): the L096 right wall +
			# slab rest + slab swept rects, and the L099 side
			# walls + bridge rest + bridge swept rects, sit at
			# y0-y52 (official, measured). Scoped to those exact
			# rects on L096/L099 only. Mirrors
			# tools/check_levels.py D20_KEEPOUT_PLATFORM_RECTS.
			if _d20_keepout_exempt(id, sweep):
				continue
			# Door 21 (06 Dec 2026): the D21 keep-out rects (walls,
			# top bands, pillar tops, ceiling-saw rest, notch) sit
			# at y0-y94 by design. Scoped to those exact rects.
			# Mirrors tools/check_levels.py D21_KEEPOUT_PLATFORM_RECTS.
			if _d21_keepout_exempt(id, sweep):
				continue
			# Door 22 E15 (09 Dec 2026): the L110 ceiling bar +
			# side walls sit at y0-y48 by design. Scoped to
			# those exact rects. Mirrors tools/check_levels.py
			# D22_KEEPOUT_PLATFORM_RECTS.
			if _d22_keepout_exempt(id, sweep):
				continue
			# Door 23 (10 Dec 2026): the L114 side walls and the
			# L115 tower pillars reach y0 by design. Scoped to
			# those exact rects. Mirrors tools/check_levels.py
			# D23_KEEPOUT_PLATFORM_RECTS.
			if _d23_keepout_exempt(id, sweep):
				continue
			# Door 24 D24 (10 Dec 2026): the D24 masses / shafts /
			# tower top / top steps reach y0-y64 by design. Scoped
			# to those exact rects. Mirrors tools/check_levels.py
			# D24_KEEPOUT_PLATFORM_RECTS.
			if _d24_keepout_exempt(id, sweep):
				continue
			# Door 25 D25 (11 Dec 2026): the L122 top mass +
			# even-column slabs and the L124 central bar + both
			# walls (rest + the left wall's closed/swept rect)
			# reach y0 by design. Scoped to those exact rects.
			# Mirrors tools/check_levels.py
			# D25_KEEPOUT_PLATFORM_RECTS.
			if _d25_keepout_exempt(id, sweep):
				continue
			if _d28_keepout_exempt(id, sweep):
				continue
			if _d29_keepout_exempt(id, sweep):
				continue
			if _d30_keepout_exempt(id, sweep):
				continue
			if _d32_keepout_exempt(id, sweep):
				continue
			if _d33_keepout_exempt(id, sweep):
				continue
			out.append("level %s rule 8: platforms[%d] drawn extent enters HUD band (y < 90)" % [id, i])
	for i in range(hazards.size()):
		var h: Dictionary = hazards[i]
		if str(h.get("type", "")) == "saw":
			# Door 11 D11 (30 Nov 2026): rule 8 checks the MAX
			# radius the saw ever reaches (radius_keys envelope),
			# not the rest radius. Mirrors tools/check_levels.py
			# check_hud_keepout -- the two must never drift.
			var r := _saw_max_radius(h)
			for c in _vis_saw_centres(h):
				if c.y - r < HUD_KEEPOUT_Y:
					out.append("level %s rule 8: hazards[%d] saw disc enters HUD band (y < 90)" % [id, i])
					break
		elif str(h.get("type", "")) == "ball":
			# Door 17 D17-B1 (03 Dec 2026): the ball's rest top
			# (cy - r) is checked against the keep-out line --
			# except the L082 giant disc, which enters from above
			# the frame by design (exact rect only). Mirrors
			# tools/check_levels.py check_hud_keepout.
			if _d17_ball_bounds_exempt(id, _vis_rect(h)):
				continue
			if float(h.get("y", 0)) - float(h.get("w", 0)) / 2.0 < HUD_KEEPOUT_Y:
				out.append("level %s rule 8: hazards[%d] ball disc enters HUD band (y < 90)" % [id, i])
		elif str(h.get("type", "")) == "saw_column":
			# Door 18 D18-1 (03 Dec 2026): the column's top disc
			# top (min y_centres - r = -56) enters the HUD band by
			# design -- the column sweeps in from the left edge,
			# its top disc above the frame. Exact rect only.
			# Mirrors tools/check_levels.py check_hud_keepout.
			if _d18_saw_column_bounds_exempt(id, _vis_rect(h)):
				continue
			var _ycs: Array = h.get("y_centres", [])
			var _ymin := 720.0
			for _v in _ycs:
				_ymin = minf(_ymin, float(_v))
			if _ymin - float(h.get("r", 0)) < HUD_KEEPOUT_Y:
				out.append("level %s rule 8: hazards[%d] saw_column disc enters HUD band (y < 90)" % [id, i])
		elif str(h.get("type", "")) in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
			# Door 22 E14 (09 Dec 2026): bomb hazards are exempt
			# from the HUD keep-out -- their nominal rect is the
			# entry band at the top of the screen (y0), not a
			# placed hazard. Mirrors tools/check_levels.py
			# check_hud_keepout.
			continue
		elif str(h.get("type", "")) in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
			# Door 23 D23-5 (10 Dec 2026): bullet hazards are
			# exempt from the HUD keep-out -- their nominal rect
			# is an entry band (the L113 gun at y50, the volley
			# band at y55), not a placed hazard. Mirrors
			# tools/check_levels.py check_hud_keepout.
			continue
		elif str(h.get("type", "")) == "descending_ceiling":
			# Door 24 D24 (10 Dec 2026): the descending ceiling is
			# exempt from the HUD keep-out -- its nominal rect is
			# the full travel zone [328, 0, 618, 528] (the live edge
			# starts at y0 by design). Mirrors tools/check_levels.py
			# check_hud_keepout.
			continue
		elif str(h.get("type", "")) in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
			continue  # Door 28 D28-1 (ceiling stations / circuit disc / runtime homing)
		elif str(h.get("type", "")) == "sharp_carrier":
			continue  # Door 29 D29-1 (saw entry disc / homing column enter HUD band)
		elif str(h.get("type", "")) == "keyrun_saw" and id in ["L160", "L165"]:
			continue  # Door 32/33 D32-1/D33-1 (disc cy-32)
		elif str(h.get("type", "")) == "startup_carrier":
			continue  # Door 31 D31-7 (carrier nominal rect; saw off-screen field)
		elif str(h.get("type", "")) == "escape_carrier":
			continue  # Door 30 D30-1 (carrier nominal rects enter HUD band)
		elif str(h.get("type", "")) == "rain_burst":
			# Door 27 (12 Dec 2026): the rain is exempt from the HUD
			# keep-out -- its nominal rect is the emitter band at the
			# top of the screen (y0), not a placed hazard. Mirrors
			# tools/check_levels.py check_hud_keepout.
			continue
		elif float(h.get("y", 0)) < HUD_KEEPOUT_Y:
			# Door 24 D24 (10 Dec 2026): the L118 top teeth strips
			# sit at y4 / y52 by design (the staircase rises to the
			# top of the frame). Scoped to those two exact rects on
			# L118 only. Mirrors tools/check_levels.py
			# check_hud_keepout.
			if id == "L118" and (_vis_rect(h) == Rect2(1104, 4, 160, 12) or _vis_rect(h) == Rect2(960, 52, 128, 12) or _vis_rect(h) == Rect2(16, 4, 160, 12) or _vis_rect(h) == Rect2(192, 52, 128, 12)):
				continue
			# Door 5 D7-D4 (27 Nov 2026): L024 ceiling teeth top y52
			# (official). NEW exemption hook -- none existed before.
			# Scoped to the three exact teeth rects on L024 only.
			# Canonical const D05_L024_TEETH_RECTS, shared with the
			# D7-D3 seating hook. Mirrors tools/check_levels.py.
			if id == "L024" and D05_L024_TEETH_RECTS.has(_vis_rect(h)):
				continue
			# Door 9 D9-4 (29 Nov 2026): L041 top-right teeth top
			# y80 (official). Scoped to that exact rect on L041
			# only. Mirrors tools/check_levels.py D09_L041_TEETH_RECT.
			if id == "L041" and _vis_rect(h) == D09_L041_TEETH_RECT:
				continue
			out.append("level %s rule 8: hazards[%d] drawn extent enters HUD band (y < 90)" % [id, i])
	return out


static func _vis_rect(p: Dictionary) -> Rect2:
	# Door 22 (09 Dec 2026): bomb_block carries w/h as [min, max]
	# ranges, not numbers -- float() on an Array is a runtime
	# error. Return a zero-size rect at (x, y) for non-numeric
	# w/h; every bomb-aware caller exempts bomb hazards before
	# using the rect, so the zero rect is never acted on.
	var _w: float = float(p.get("w", 0)) if _is_num(p.get("w", 0)) else 0.0
	var _h: float = float(p.get("h", 0)) if _is_num(p.get("h", 0)) else 0.0
	return Rect2(float(p.get("x", 0)), float(p.get("y", 0)), _w, _h)


static func _vis_sweep_rect(p: Dictionary) -> Rect2:
	var r := _vis_rect(p)
	if str(p.get("kind", "")) == "moving":
		var end := Rect2(r.position + Vector2(float(p.get("dx", 0)), float(p.get("dy", 0))), r.size)
		return r.merge(end)
	# Door 19 D19-6 (04 Dec 2026): the new kinds' swept extents,
	# mirroring tools/check_levels.py check_hud_keepout -- the two
	# must never drift. An accel lift sweeps its shaft column
	# [x, 0, w, 720] (it rises out of the frame); a const/latch
	# lift sweeps the rest-to-destination union; a popup / pit_fill
	# sweeps its data rect (the popup's data rect IS the swept
	# rect; the pit_fill's data rect IS the filled block); a
	# rise_slide sweeps the rest-to-risen union (top - rise_h).
	if str(p.get("kind", "")) == "lift":
		if str(p.get("profile", "")) == "accel":
			return Rect2(r.position.x, 0.0, r.size.x, 720.0)
		var dest := Rect2(r.position.x, float(p.get("top_y", r.position.y)), r.size.x, r.size.y)
		return r.merge(dest)
	if str(p.get("kind", "")) == "rise_slide":
		var risen := Rect2(r.position.x, r.position.y - float(p.get("rise_h", 0.0)), r.size.x, r.size.y)
		return r.merge(risen)
	return r


static func _vis_x_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.end.x, b.end.x) - maxf(a.position.x, b.position.x)


static func _vis_y_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.end.y, b.end.y) - maxf(a.position.y, b.position.y)


static func _vis_saw_centres(h: Dictionary) -> Array[Vector2]:
	var rest := Vector2(float(h.get("x", 0)), float(h.get("y", 0)))
	if h.has("swing"):
		var sw: Dictionary = h["swing"]
		var pivot := Vector2(float(sw.get("pivot_x", 0)), float(sw.get("pivot_y", 0)))
		var half := deg_to_rad(float(sw.get("arc_deg", 0))) * 0.5
		var centres: Array[Vector2] = []
		for k in range(SWING_SAMPLES):
			var frac := -1.0 + 2.0 * float(k) / float(SWING_SAMPLES - 1)
			centres.append(pivot + (rest - pivot).rotated(half * frac))
		return centres
	var centres2: Array[Vector2] = [rest]
	if h.has("path"):
		var path: Dictionary = h["path"]
		centres2.append(Vector2(float(path.get("x2", 0)), float(path.get("y2", 0))))
	# Door 11 D11 (30 Nov 2026): snap mounts, shuttle legs and roll
	# endpoints are swept centres too (rule 7 touch / rule 8
	# keep-out use the envelope). Mirrors tools/check_levels.py
	# saw_sweep_centres -- the two must never drift.
	if h.has("snap"):
		var sn: Dictionary = h["snap"]
		for side in ["a", "b"]:
			var pt: Array = sn.get(side, [])
			if pt.size() == 2:
				centres2.append(Vector2(float(pt[0]), float(pt[1])))
	if h.has("shuttle_vanish"):
		var sv: Dictionary = h["shuttle_vanish"]
		for leg in ["top", "bottom"]:
			var lg: Dictionary = sv.get(leg, {})
			for side in ["from", "to"]:
				var pt2: Array = lg.get(side, [])
				if pt2.size() == 2:
					centres2.append(Vector2(float(pt2[0]), float(pt2[1])))
	if h.has("roll"):
		var rl: Dictionary = h["roll"]
		var fx: Variant = rl.get("from_x")
		if _is_num(fx):
			centres2.append(Vector2(float(fx), float(rl.get("y", 0))))
		centres2.append(Vector2(float(rl.get("to_x", 0)), float(rl.get("y", 0))))
	return centres2


# Fixpoint: a solid is grounded if it stands on the floor, rests on a
# grounded solid, is pillar-connected to a grounded solid,
# or has both ends touching grounded solids.
# Rule 7 (v1.0.9 Lane A): a qualifying floating main-floor slab is
# seeded as grounded before the fixpoint runs, exactly as in the
# checker — so platforms resting on it ground normally, and a slab
# that fails any bound is NOT seeded and warns exactly as before.
static func _vis_main_floor_index(plats: Array) -> int:
	var best := -1
	for i in range(plats.size()):
		if str(plats[i].get("kind", "")) != "solid":
			continue
		if best < 0:
			best = i
			continue
		var r := _vis_rect(plats[i])
		var b := _vis_rect(plats[best])
		if r.size.x > b.size.x \
				or (r.size.x == b.size.x and r.position.y > b.position.y):
			best = i
	return best


static func _vis_grounded_flags(plats: Array, floor_y: float,
		level_id: String = "") -> Array:
	var grounded: Array = []
	for i in range(plats.size()):
		grounded.append(false)
	var slab := _vis_main_floor_index(plats)
	if slab >= 0:
		var r := _vis_rect(plats[slab])
		if r.size.x >= SLAB_MIN_W and r.size.y >= SLAB_MIN_H \
				and r.position.y >= SLAB_TOP_MIN_Y \
				and r.position.y <= SLAB_TOP_MAX_Y:
			grounded[slab] = true
	# B1(b) mirror (see validate_visual_rules comment): seed L006's
	# upper band iff it is exactly [672,290,268,16] AND a `visual`
	# mass's bottom touches its top with >= 48 px x-overlap.
	# Polish P-D1-1 (27 Nov 2026): same seed for L003's narrowed walk
	# band [288,482,716,16] (visual [288,340,716,142] bottom y482).
	# Mirrors tools/check_levels.py RULE7_D01_L003_BAND_RECT -- the
	# two must never drift.
	# Polish P-D2-13 (27 Nov 2026): same seed for L008's cap perch
	# [576,98,144,16] (top-band visual [576,52,144,46] bottom y98).
	# Mirrors tools/check_levels.py RULE7_D02_PERCH_RECT -- the two
	# must never drift.
	for _seed_lvl in ["L003", "L008"]:
		var _seed_rect: Rect2 = L003_BAND_RECT if _seed_lvl == "L003" else L008_PERCH_RECT
		if level_id != _seed_lvl:
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			var br := _vis_rect(plats[i])
			if br != _seed_rect:
				continue
			for j in range(plats.size()):
				if str(plats[j].get("kind", "")) != "visual":
					continue
				var vr := _vis_rect(plats[j])
				if absf(vr.end.y - br.position.y) <= GROUND_TOL \
						and _vis_x_overlap(br, vr) >= REST_OVERLAP:
					grounded[i] = true
					break
	# Door 4 D7-4 (27 Nov 2026): NEW unconditional exact-rect seed
	# branch -- the five invisible platforms (L017 x3, L019 x2) are
	# seeded grounded on exact (level id + rect) match with NO
	# visual-carry condition (see RULE7_D04_SEED_RECTS above).
	for _seed in RULE7_D04_SEED_RECTS:
		if level_id != str(_seed[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed[1] as Rect2):
				grounded[i] = true
	# Door 7 D7-5 (28 Nov 2026): NEW unconditional exact-rect seed
	# branch -- the official A/B/C/D/E solid masses are floating
	# slabs (no solid support below them -- the video proves it).
	# Seeded grounded on exact (level id + rect) match with NO
	# visual-carry condition (see D07_GROUNDING_SEED_RECTS above).
	for _seed7 in D07_GROUNDING_SEED_RECTS:
		if level_id != str(_seed7[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed7[1] as Rect2):
				grounded[i] = true
	# Door 28 D28-3 seeds (solid + new kinds, exact rects).
	for _seed28 in D28_GROUNDING_SEED_RECTS:
		if level_id != str(_seed28[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "descending_pillar", "tab_square"]:
				continue
			if _vis_rect(plats[i]) == (_seed28[1] as Rect2):
				grounded[i] = true
	# Door 29 D29-4 seeds (bars / dashed / falling segment).
	for _seed29 in D29_GROUNDING_SEED_RECTS:
		if level_id != str(_seed29[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "dashed", "falling"]:
				continue
			if _vis_rect(plats[i]) == (_seed29[1] as Rect2):
				grounded[i] = true
	# Door 30 D30-3 seeds (section 6 solids/dashed + complement).
	for _seed32 in D32_GROUNDING_SEED_RECTS + D32_EXTRA_GROUNDING_SEED_RECTS + D33_GROUNDING_SEED_RECTS + D33_EXTRA_GROUNDING_SEED_RECTS:
		if level_id != str(_seed32[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "dashed", "proximity_slide", "falling", "spring"]:
				continue
			if _vis_rect(plats[i]) == (_seed32[1] as Rect2):
				grounded[i] = true
	for _seed31 in D31_GROUNDING_SEED_RECTS:
		if level_id != str(_seed31[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "dashed"]:
				continue
			if _vis_rect(plats[i]) == (_seed31[1] as Rect2):
				grounded[i] = true
	for _seed30 in D30_GROUNDING_SEED_RECTS:
		if level_id != str(_seed30[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "dashed"]:
				continue
			if _vis_rect(plats[i]) == (_seed30[1] as Rect2):
				grounded[i] = true
	# Door 8 D8-6 (29 Nov 2026): NEW unconditional exact-rect seed
	# branch -- the official top bands, masses, bars, arches,
	# pillars and slabs are floating (the video proves it). Seeded
	# grounded on exact (level id + rect) match with NO
	# visual-carry condition (see D08_GROUNDING_SEED_RECTS above).
	for _seed8 in D08_GROUNDING_SEED_RECTS:
		if level_id != str(_seed8[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed8[1] as Rect2):
				grounded[i] = true
	# Door 9 D9-6 (29 Nov 2026): NEW unconditional exact-rect seed
	# branch -- the official top masses, hanging ledges, floating
	# blocks, staircase steps, door ledges and scale pads are
	# floating (the video proves it). Seeded grounded on exact
	# (level id + rect) match with NO visual-carry condition (see
	# D09_GROUNDING_SEED_RECTS above).
	for _seed9 in D09_GROUNDING_SEED_RECTS:
		if level_id != str(_seed9[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed9[1] as Rect2):
				grounded[i] = true
	# Door 10 D10-1 (30 Nov 2026): NEW unconditional exact-rect seed
	# branch -- the official ceiling masses, the L048 maze bars and
	# the L049 ledge mass are floating (the video proves it). Seeded
	# grounded on exact (level id + rect) match with NO
	# visual-carry condition (see D10_GROUNDING_SEED_RECTS above).
	for _seed10 in D10_GROUNDING_SEED_RECTS:
		if level_id != str(_seed10[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed10[1] as Rect2):
				grounded[i] = true
	# Door 11 D11-G-1 (30 Nov 2026): same unconditional exact-rect
	# seed branch for the D11 floating masses / rungs (see
	# D11_GROUNDING_SEED_RECTS above). Mirrors
	# tools/check_levels.py _grounded_solids -- the two must never
	# drift.
	for _seed11 in D11_GROUNDING_SEED_RECTS:
		if level_id != str(_seed11[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed11[1] as Rect2):
				grounded[i] = true
	# Door 12 D12-G-1 (01 Dec 2026): same unconditional exact-rect
	# seed branch for the D12 floating ledges / squares / pipes /
	# bars / blocks (see D12_GROUNDING_SEED_RECTS above). The two
	# proximity_slide blocks are seeded too (solid wall geometry).
	# Mirrors tools/check_levels.py _grounded_solids -- the two
	# must never drift.
	for _seed12 in D12_GROUNDING_SEED_RECTS:
		if level_id != str(_seed12[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "proximity_slide"]:
				continue
			if _vis_rect(plats[i]) == (_seed12[1] as Rect2):
				grounded[i] = true
	# Door 13 D13-6 (01 Dec 2026): same unconditional exact-rect
	# seed branch for the D13 floating masses / pillars / bars /
	# notches / nubs (see D13_GROUNDING_SEED_RECTS above). Unlike
	# D07-D12 this list holds NON-solid kinds too: the L061 falling
	# middle platform and the L064 drop_bar are seeded grounded
	# alongside the solids (the seed is what lets
	# validate_visual_rules exempt them from the unsupported check
	# below). Mirrors tools/check_levels.py _grounded_solids --
	# the two must never drift.
	for _seed13 in D13_GROUNDING_SEED_RECTS:
		if level_id != str(_seed13[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "falling", "drop_bar"]:
				continue
			if _vis_rect(plats[i]) == (_seed13[1] as Rect2):
				grounded[i] = true
	# Door 14 D14-5 (01 Dec 2026): same unconditional exact-rect
	# seed branch for the D14 floating masses / bars / nubs /
	# pistons / staircase / sliders (see D14_GROUNDING_SEED_RECTS
	# above). Like D13 this list holds NON-solid kinds too: the
	# L066 falling dropping section AND the moving platforms (A
	# lift, B pistons / platR2, E staircase / pillar 2 / lift /
	# sliders) are seeded grounded alongside the solids.
	# Mirrors tools/check_levels.py _grounded_solids -- the two
	# must never drift.
	for _seed14 in D14_GROUNDING_SEED_RECTS:
		if level_id != str(_seed14[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "falling", "moving"]:
				continue
			if _vis_rect(plats[i]) == (_seed14[1] as Rect2):
				grounded[i] = true
	# Door 15 D15-R7 (02 Dec 2026, fix round): same unconditional
	# exact-rect seed branch for the D15 floating bars / blocks /
	# pillars / ledges (see D15_GROUNDING_SEED_RECTS above). 44
	# seeds: `solid` kind, PLUS the four L074 `pillar_retract`
	# segments (load-state grounding only; the door ledge rests on
	# the P4 segment). Mirrors tools/check_levels.py
	# _grounded_solids -- the two must never drift.
	for _seed15 in D15_GROUNDING_SEED_RECTS:
		if level_id != str(_seed15[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "pillar_retract"]:
				continue
			if _vis_rect(plats[i]) == (_seed15[1] as Rect2):
				grounded[i] = true
	# Door 16 D16 (02 Dec 2026): same unconditional exact-rect
	# seed branch for the D16 floating walk band / ceiling slab /
	# main bar / step / bars / elevator / gap filler / mass / bar /
	# pillars (see D16_GROUNDING_SEED_RECTS above). 12 seeds:
	# `solid` kind, PLUS the L078 `elevator` + `gap_filler`
	# (load-state grounding only). Mirrors tools/check_levels.py
	# _grounded_solids -- the two must never drift.
	for _seed16 in D16_GROUNDING_SEED_RECTS:
		if level_id != str(_seed16[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "elevator", "gap_filler"]:
				continue
			if _vis_rect(plats[i]) == (_seed16[1] as Rect2):
				grounded[i] = true
	# Door 17 D17-4 (03 Dec 2026): same unconditional exact-rect
	# seed branch for the D17 side walls / wall strip / thinning
	# platform / E side platforms (see D17_GROUNDING_SEED_RECTS
	# above). 12 seeds: `solid` kind, PLUS the L081 `thinning`
	# (load-state grounding only -- the fixpoint itself only
	# processes solids, so the thinning seed is a no-op there and
	# is consumed by the thinning branch of the grounding check).
	# Mirrors tools/check_levels.py _grounded_solids -- the two
	# must never drift.
	for _seed17 in D17_GROUNDING_SEED_RECTS:
		if level_id != str(_seed17[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "thinning"]:
				continue
			if _vis_rect(plats[i]) == (_seed17[1] as Rect2):
				grounded[i] = true
	# Door 18 D18-7 (03 Dec 2026): same unconditional exact-rect
	# seed branch for the D18 floating gameplay rects (see
	# D18_GROUNDING_SEED_RECTS above). Kinds (solid, crate,
	# rise_slab, slide_slab, falling) -- the crate seeds are NOT
	# no-ops for the fixpoint: C1a/C2a are the supports C1b/C2b
	# rest on (the crate / rise_slab / slide_slab / rise_bridge /
	# falling branches of the grounding check below consume their
	# own seeds the same way). Mirrors tools/check_levels.py
	# _grounded_solids -- the two must never drift.
	for _seed18 in D18_GROUNDING_SEED_RECTS:
		if level_id != str(_seed18[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "crate", "rise_slab", "slide_slab", "rise_bridge", "falling"]:
				continue
			if _vis_rect(plats[i]) == (_seed18[1] as Rect2):
				grounded[i] = true
	# Door 19 D19-8 (04 Dec 2026): same unconditional exact-rect
	# seed branch for the D19 floating lifts / popups / rise_slide
	# / pit_fill and the floating solids (see
	# D19_GROUNDING_SEED_RECTS above). Kinds (solid, lift, popup,
	# rise_slide, pit_fill) -- the solid seeds enter `grounded`
	# so the fixpoint's solid branch accepts them by exact rect
	# (like the D18 solid seeds). The new-kind seeds are no-ops
	# for the fixpoint itself (only solids enter the while loop)
	# and are consumed by the D19 branch of validate_visual_rules
	# above. Mirrors tools/check_levels.py _grounded_solids --
	# the two must never drift.
	for _seed19 in D19_GROUNDING_SEED_RECTS:
		if level_id != str(_seed19[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "lift", "popup", "rise_slide", "pit_fill"]:
				continue
			if _vis_rect(plats[i]) == (_seed19[1] as Rect2):
				grounded[i] = true
	# Door 20 D20-8 (05 Dec 2026): same unconditional exact-rect
	# seed branch for the D20 floating solids / levers (see
	# D20_GROUNDING_SEED_RECTS above). Kinds (solid, lever_slab,
	# lever_rotor, lever_square, lever_bridge, lever_swing) --
	# the solid seeds enter `grounded` so the fixpoint's solid
	# branch accepts them by exact rect (like the D19 solid
	# seeds). The new-kind seeds are no-ops for the fixpoint
	# itself (only solids enter the while loop) and are consumed
	# by the D20 branch of validate_visual_rules above. Mirrors
	# tools/check_levels.py _grounded_solids -- the two must
	# never drift.
	for _seed20 in D20_GROUNDING_SEED_RECTS:
		if level_id != str(_seed20[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "lever_slab", "lever_rotor", "lever_square", "lever_bridge", "lever_swing"]:
				continue
			if _vis_rect(plats[i]) == (_seed20[1] as Rect2):
				grounded[i] = true
	# Door 21 D21-15 (06 Dec 2026): same unconditional exact-rect
	# seed branch for the D21 floating solids / Soko kinds (see
	# D21_GROUNDING_SEED_RECTS above). Kinds (solid, soko_box,
	# soko_disc, soko_lift, reveal_panel, climb_shaft) -- the solid
	# seeds enter `grounded` so the fixpoint's solid branch accepts
	# them by exact rect (like the D20 solid seeds). The new-kind
	# seeds are no-ops for the fixpoint itself (only solids enter
	# the while loop) and are consumed by the D21 branch of
	# validate_visual_rules above. `soko_sweep` is
	# grounding-exempt by kind (no seed). Mirrors
	# tools/check_levels.py _grounded_solids -- the two must never
	# drift.
	for _seed21 in D21_GROUNDING_SEED_RECTS:
		if level_id != str(_seed21[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "soko_box", "soko_disc", "soko_lift", "reveal_panel", "climb_shaft"]:
				continue
			if _vis_rect(plats[i]) == (_seed21[1] as Rect2):
				grounded[i] = true

	# Door 22 (09 Dec 2026): the Bomb-door grounding seeds
	# (D22_GROUNDING_SEED_RECTS, load-state only) -- the
	# floating L106 bar, the L107 products, the L108 strip,
	# the L110 ceiling + crumble bars. Mirrors
	# tools/check_levels.py _grounded_solids -- the two must
	# never drift.
	for _seed22 in D22_GROUNDING_SEED_RECTS:
		if level_id != str(_seed22[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "bomb_product", "bomb_bar", "crumble_bar"]:
				continue
			if _vis_rect(plats[i]) == (_seed22[1] as Rect2):
				grounded[i] = true

	# Door 23 (10 Dec 2026): the Bullets-door grounding seeds
	# (D23_GROUNDING_SEED_RECTS, load-state only) -- the
	# floating D23 solids + the small rects whose support
	# overlap is < 48. Mirrors tools/check_levels.py
	# _grounded_solids -- the two must never drift.
	for _seed23 in D23_GROUNDING_SEED_RECTS:
		if level_id != str(_seed23[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed23[1] as Rect2):
				grounded[i] = true

	# Door 24 (10 Dec 2026): the Jumping-door grounding seeds
	# (D24_GROUNDING_SEED_RECTS, load-state only) -- the
	# floating D24 floors + the L117 step tops (they rest on the
	# visual pyramid, not on a solid). Mirrors
	# tools/check_levels.py _grounded_solids -- the two must
	# never drift.
	for _seed24 in D24_GROUNDING_SEED_RECTS:
		if level_id != str(_seed24[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			if _vis_rect(plats[i]) == (_seed24[1] as Rect2):
				grounded[i] = true

	# Door 25 D25 (11 Dec 2026): same unconditional exact-rect
	# seed branch for the D25 floating gameplay rects (see
	# D25_GROUNDING_SEED_RECTS above). 63 seeds: EVERY non-visual,
	# non-dash_row D25 platform -- `solid` + `moving` (the L121
	# bar segment, the L124 left wall) + `dashed` (the L125
	# square) + the new kinds `moving_gap` / `pit_segment` /
	# `popup_block` / `sliding_door` (load-state grounding only).
	# Mirrors tools/check_levels.py _grounded_solids -- the two
	# must never drift.
	for _seed25 in D25_GROUNDING_SEED_RECTS:
		if level_id != str(_seed25[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "moving", "dashed", "moving_gap", "pit_segment", "popup_block", "sliding_door"]:
				continue
			if _vis_rect(plats[i]) == (_seed25[1] as Rect2):
				grounded[i] = true

	# Door 27 D27 (12 Dec 2026): same unconditional exact-rect
	# seed branch for the D27 floating gameplay rects (see
	# D27_GROUNDING_SEED_RECTS above). 44 seeds: EVERY non-visual
	# D27 platform -- `solid` + the new kinds `beat_row` /
	# `blink_segment` / `slide_bump` / `pulse_bar` (load-state
	# grounding only). Mirrors tools/check_levels.py
	# _grounded_solids -- the two must never drift.
	for _seed27 in D27_GROUNDING_SEED_RECTS:
		if level_id != str(_seed27[0]):
			continue
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) not in ["solid", "beat_row", "blink_segment", "slide_bump", "pulse_bar"]:
				continue
			if _vis_rect(plats[i]) == (_seed27[1] as Rect2):
				grounded[i] = true

	if level_id == "L006":
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid":
				continue
			var br := _vis_rect(plats[i])
			if br != Rect2(672, 290, 268, 16):
				continue
			for j in range(plats.size()):
				if str(plats[j].get("kind", "")) != "visual":
					continue
				var vr := _vis_rect(plats[j])
				if absf(vr.end.y - br.position.y) <= GROUND_TOL \
						and _vis_x_overlap(br, vr) >= REST_OVERLAP:
					grounded[i] = true
					break
	var changed := true
	var guard := 0
	while changed and guard <= plats.size() + 1:
		changed = false
		guard += 1
		for i in range(plats.size()):
			if str(plats[i].get("kind", "")) != "solid" or grounded[i]:
				continue
			if _vis_solid_grounded(i, plats, grounded, floor_y, level_id):
				grounded[i] = true
				changed = true
	return grounded


# Checker _resting_on exactly: one grounded support with x-overlap
# >= 48, or both end regions (third = max(8, w/3)) on grounded
# supports with >= 8px each and combined overlap >= 48. Gap <= 4.
static func _vis_resting_on(r: Rect2, plats: Array, grounded: Array,
		level_id: String = "") -> bool:
	# Polish carve-out P-D2-4 (27 Nov 2026): L009's ten step bands
	# ground on 40 px pillar overlap (official 40 px steps), not 48.
	# Scoped to those exact rects on L009 only. Mirrors
	# tools/check_levels.py _resting_on.
	var min_ov := REST_OVERLAP
	if level_id == "L009" and L009_STEP_BAND_RECTS.has(r):
		min_ov = L009_STEP_OVERLAP
	var bottom := r.end.y
	var total := 0.0
	var left_ok := false
	var right_ok := false
	var third := maxf(8.0, r.size.x / 3.0)
	var left_region := Rect2(r.position, Vector2(third, r.size.y))
	var right_region := Rect2(Vector2(r.end.x - third, r.position.y), Vector2(third, r.size.y))
	for j in range(plats.size()):
		if not grounded[j]:
			continue
		var s := _vis_rect(plats[j])
		# Pillar-through (schema v4 float fix, 24 Nov 2026): mirrors
		# check_levels.py _resting_on exactly — a grounded pillar whose
		# top edge lies between this platform's top and bottom edges,
		# and whose span reaches below the bottom, supports it
		# (>= 48px x-overlap). The top-edge bound matters: a pillar
		# poking ABOVE the platform top is not a support
		# (negative_floating_slab_low). D01 stems start at the walk
		# line (482) while the walk band bottom is 498.
		if s.position.y >= r.position.y and s.position.y <= bottom \
				and s.end.y >= bottom \
				and _vis_x_overlap(r, s) >= min_ov:
			return true
		if absf(bottom - s.position.y) > GROUND_TOL:
			continue
		var ov := _vis_x_overlap(r, s)
		if ov >= min_ov:
			return true
		total += maxf(0.0, ov)
		if _vis_x_overlap(left_region, s) >= 8.0:
			left_ok = true
		if _vis_x_overlap(right_region, s) >= 8.0:
			right_ok = true
	return left_ok and right_ok and total >= min_ov


static func _vis_solid_grounded(i: int, plats: Array, grounded: Array, floor_y: float,
		level_id: String = "") -> bool:
	var r := _vis_rect(plats[i])
	if absf(r.end.y - floor_y) <= GROUND_TOL:
		return true
	if _vis_resting_on(r, plats, grounded, level_id):
		return true
	for j in range(plats.size()):
		if j == i or not grounded[j]:
			continue
		var q2 := _vis_rect(plats[j])
		if q2.size.x < REST_OVERLAP:
			continue
		if absf(q2.position.y - r.end.y) > GROUND_TOL:
			continue
		if q2.position.x < r.position.x or q2.end.x > r.end.x:
			continue
		return true
	# Hanging (Lane D patch, v1.0.9; mirrors check_levels.py
	# _grounded_solids exactly): a grounded solid whose bottom touches
	# this platform's top with >= 8px x-overlap (the platform hangs
	# from the solid above). Needed for L127's hanging blocks and the
	# D32 hanging arch. A floating support never grounds anything:
	# only grounded[j] solids count.
	for j in range(plats.size()):
		if j == i or not grounded[j]:
			continue
		var q4 := _vis_rect(plats[j])
		if absf(q4.end.y - r.position.y) <= GROUND_TOL \
				and _vis_x_overlap(r, q4) >= 8.0:
			return true
	var left := false
	var right := false
	for j in range(plats.size()):
		if j == i or not grounded[j]:
			continue
		var q3 := _vis_rect(plats[j])
		if _vis_y_overlap(r, q3) < 8.0:
			continue
		if absf(q3.end.x - r.position.x) <= GROUND_TOL:
			left = true
		if absf(q3.position.x - r.end.x) <= GROUND_TOL:
			right = true
	return left and right


# L015 slide-end carve-out (Skeptic §7 R-3, 25 Nov 2026, fix cycle 1):
# the E slide's retracted left edge is -377 (rest [382,244,814,238],
# dx -759; retracted right edge 437 is the measured retract target).
# Polish P-D3-1 (27 Nov 2026): the stem widened 80 -> 94 px, so the
# slide moved right 368 -> 382 and narrowed 828 -> 814; the retracted
# right edge stays 437.
# L015 FLOOR FIX (fix cycle 2, 25 Nov 2026): the slide moved UP from
# y482 to y244 -- it is now the top band's retracting right portion
# (rest [48,244,320,238] + slide [368,244,828,238] = full band), and
# the below-walk-line left mass was deleted. The exemption rects below
# moved with it: 482 -> 244 on BOTH the shipped and mirrored forms.
# Scoped to this ONE platform on this ONE level (exact rect + exact dx).
# FIX-LANE CORRECTION to the Skeptic's "never re-validated" note:
# game.gd _build_from_dict DOES re-validate the level dict it is given
# (game.gd:197 validate_level), and in nightmare mode that dict is the
# TTNightmare.apply() output -- so the mirrored slide (rest x'=84,
# dx'=+759, end right edge 1671) hits this same branch. The exemption
# therefore accepts BOTH exact forms: the shipped rect/dx and its
# deterministic mirror (x' = 1280-368-828 = 84, dx' = +759). Verified
# live 25 Nov: mirrored L015 validates '' only with the mirror form
# included; without it, 'platforms[4] slide end outside bounds'.
# Mirrors tools/check_levels.py _rule7_d03_step_exempt -- the two must
# never drift -- EXCEPT the checker side here is explicitly NOTHING:
# the checker does not validate slide ends, so there is no checker
# mirror to keep in sync; do not "complete" one.
static func _slide_end_d03_exempt(idx: int, p: Dictionary, level_id: String) -> bool:
	if level_id != "L015":
		return false
	if idx != 4:
		return false
	if not ((_vis_rect(p) == Rect2(382, 244, 814, 238) \
			and float(p.get("dx", 0.0)) == -759.0) \
			or (_vis_rect(p) == Rect2(84, 244, 814, 238) \
			and float(p.get("dx", 0.0)) == 759.0)):
		return false
	if p["kind"] != "visual":
		return false
	if p.get("anim") != "slide":
		return false
	return true


# Rule-7 Door-3 carve-out (user decision D7-5(a), 25 Nov 2026, pinned
# to the NEW D level L014 under D7-1(d)): L014's travelling step rides
# on the visual mass's face, which is `visual` and never a support. No
# solid structure can ground it without blocking the hero on the left
# ledge below. Scoped to this ONE rect on this ONE level AND a `visual`
# mass whose face contains it (x-overlap >= REST_OVERLAP and the mass's
# y-span fully contains the step's y-span). Mirrors
# tools/check_levels.py _rule7_d03_step_exempt -- the two must never
# drift. Rect uses the polish P-D3-2 y530 (was D7-4(b) y533; the step
# now sits 48 px above the y578 ledge, 48 px below the y482 door ledge).
static func _vis_rule7_d03_step_exempt(i: int, plats: Array, level_id: String) -> bool:
	if level_id != "L014":
		return false
	if str(plats[i].get("kind", "")) != "moving":
		return false
	var r := _vis_rect(plats[i])
	if r != Rect2(288, 530, 96, 16):
		return false
	for j in range(plats.size()):
		if str(plats[j].get("kind", "")) != "visual":
			continue
		var q := _vis_rect(plats[j])
		if _vis_x_overlap(r, q) >= REST_OVERLAP \
				and q.position.y <= r.position.y and q.end.y >= r.end.y:
			return true
	return false


# Rule-7 Door-6 carve-out (decision D7-D8, 28 Nov 2026): the D06
# dynamic platforms float over pits/shafts with no solid support
# (official video). Scoped to the exact 17 (level, rect) pairs in
# D06_GROUNDING_EXEMPT_RECTS. Mirrors tools/check_levels.py
# _rule7_d06_exempt -- the two must never drift.
static func _vis_rule7_d06_exempt(i: int, plats: Array, level_id: String) -> bool:
	var rects: Array = D06_GROUNDING_EXEMPT_RECTS.get(level_id, [])
	return rects.has(_vis_rect(plats[i]))


# Rule-7 Door-7 carve-out (decision D7-11, 28 Nov 2026): the D07
# floating springs (ferry, glider, piston, column, hanging pads)
# float with no solid support (official video). Scoped to the
# exact (level, rest-rect) pairs in D07_SPRING_FLOATING_RECTS.
# Mirrors tools/check_levels.py _rule7_d07_exempt -- the two must
# never drift.
static func _vis_rule7_d07_exempt(i: int, plats: Array, level_id: String) -> bool:
	var rects: Array = D07_SPRING_FLOATING_RECTS.get(level_id, [])
	return rects.has(_vis_rect(plats[i]))


# Door-7 static-spring stem support (decision D7-11, 28 Nov 2026):
# a static spring's stem rests on a grounded solid top when the
# stem bottom is within GROUND_TOL of the solid top with >= 8 px
# x-overlap (the stem is 10-16 px wide, so the 48 px _resting_on
# threshold can never apply). Mirrors tools/check_levels.py
# _spring_stem_supported -- the two must never drift.
static func _vis_spring_stem_supported(i: int, plats: Array, grounded: Array) -> bool:
	var p: Dictionary = plats[i]
	if not (p.has("stem_x") and p.has("stem_w") and p.has("stem_bottom")):
		return false
	var stem := Rect2(float(p["stem_x"]), float(p["y"]), float(p["stem_w"]),
		float(p["stem_bottom"]) - float(p["y"]))
	var bottom := stem.end.y
	for j in range(plats.size()):
		if not grounded[j]:
			continue
		var s := _vis_rect(plats[j])
		if absf(bottom - s.position.y) <= GROUND_TOL \
				and _vis_x_overlap(stem, s) >= 8.0:
			return true
	return false


static func _vis_platform_supported(i: int, plats: Array, grounded: Array,
		level_id: String = "") -> bool:
	var home := _vis_rect(plats[i])
	var sweep := _vis_sweep_rect(plats[i])
	if _vis_resting_on(home, plats, grounded, level_id):
		return true
	var left := false
	var right := false
	for j in range(plats.size()):
		if j == i or str(plats[j].get("kind", "")) != "solid" or not grounded[j]:
			continue
		var q := _vis_rect(plats[j])
		if q.position.y > sweep.position.y + GROUND_TOL or q.end.y < sweep.end.y - GROUND_TOL:
			continue
		var lgap := sweep.position.x - q.end.x
		var rgap := q.position.x - sweep.end.x
		if lgap >= -GROUND_TOL and lgap <= SHAFT_TOL:
			left = true
		if rgap >= -GROUND_TOL and rgap <= SHAFT_TOL:
			right = true
	return left and right


static func _vis_check_hazard_grounding(h: Dictionary, i: int, plats: Array, grounded: Array, floor_y: float, id: String, out: Array[String]) -> void:
	var htype := str(h.get("type", ""))
	if htype == "hanging_pillar" or htype == "dotted_line":
		return
	# Door 22 E14 (09 Dec 2026): bomb hazards have no placed rect
	# (bomb_block w/h are ranges) and are never seated -- skip.
	if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
		return
	if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
		return  # Door 28: runtime/timed, no seat rect
	var r := _vis_rect(h)
	if htype == "spikes":
		# Door 5 D7-D3 (27 Nov 2026): L024 ceiling teeth hang from the
		# video's top frame band (chrome), not from any transcribed
		# beam -- accepted unseated. NEW exemption hook (none existed
		# before), scoped to the three exact down-spike rects on L024
		# only. Canonical const D05_L024_TEETH_RECTS, shared with the
		# D7-D4 keepout hazard hook. Mirrors tools/check_levels.py.
		if id == "L024" and str(h.get("dir", "up")) == "down" \
				and D05_L024_TEETH_RECTS.has(r):
			return
		# Door 9 D9-4 (29 Nov 2026): L041 top-right teeth top y80
		# (official) -- no solid bottom sits at y80, so the
		# down-seating check can never pass. Accepted unseated,
		# scoped to that exact rect on L041 only. Mirrors
		# tools/check_levels.py D09_L041_TEETH_RECT (and the
		# rule-8 HUD exemption above).
		if id == "L041" and str(h.get("dir", "up")) == "down" \
				and r == D09_L041_TEETH_RECT:
			return
		# Door 13 D13-2 (01 Dec 2026): the L064 drop_bar teeth hang
		# from the bar's underside (a drop_bar, not a solid), so no
		# solid bottom sits at y102 -- accepted unseated, scoped to
		# that exact rect on L064 only. Mirrors
		# tools/check_levels.py D13_TEETH_RECTS.
		if id == "L064" and str(h.get("dir", "up")) == "down" \
				and r == D13_TEETH_RECT:
			return
		# Door 15 D15-R7 (02 Dec 2026): the L073 bottom strip hangs
		# in the wrap zone (no pit-floor solid exists in the
		# official) and the L074 spike-floor segments rise into
		# view with nothing beneath them -- accepted unseated,
		# scoped to those exact rects only. Mirrors
		# tools/check_levels.py D15_TEETH_RECTS.
		for _pair in D15_TEETH_RECTS:
			if id == str(_pair[0]) and r == (_pair[1] as Rect2):
				return
		# Door 17 D17-8 (03 Dec 2026): the L085 pit spikes sit on
		# the frame bottom (y612 + 108 = 720) with no solid under
		# them (the pit is the death plane) -- accepted unseated,
		# scoped to that exact rect on L085 only. Mirrors
		# tools/check_levels.py D17_TEETH_RECTS.
		for _pair in D17_TEETH_RECTS:
			if id == str(_pair[0]) and r == (_pair[1] as Rect2):
				return
		# Door 18 (03 Dec 2026): the pit-floor strips sit with no
		# solid under them (L086 SP0, L089 SG, L090 PT) --
		# accepted unseated, scoped to those exact rects only,
		# plus their mirror forms. Mirrors
		# tools/check_levels.py D18_TEETH_RECTS.
		for _pair in D18_TEETH_RECTS:
			if id == str(_pair[0]) and r == (_pair[1] as Rect2):
				return
		# Door 21 D21-17 (06 Dec 2026): the L104 upper teeth hang
		# with no solid bottom within 4 px of their top -- accepted
		# unseated, scoped to that exact rect only, plus its mirror
		# form. Mirrors tools/check_levels.py D21_TEETH_SEAT_EXEMPT.
		for _pair in D21_TEETH_SEAT_EXEMPT:
			if id == str(_pair[0]) and r == (_pair[1] as Rect2):
				return
		# Door 24 D24 (10 Dec 2026): the L116 hanging spikes and
		# the L118 teeth are unseated by design (their supports
		# are visual), scoped to the exact rects only, plus their
		# mirror forms. Mirrors tools/check_levels.py
		# D24_TEETH_SEAT_EXEMPT.
		for _pair in D24_TEETH_SEAT_EXEMPT:
			if id == str(_pair[0]) and r == (_pair[1] as Rect2):
				return
		# Door 25 D25 (11 Dec 2026): the L122 S7 side teeth mount
		# on the col-7 face -- the nearest solid face is the
		# col-7 walk band at x950, 10 px from the teeth's right
		# edge (the bands are draw:false collision at the visual
		# band's place). Accepted unseated by design, scoped to
		# that exact rect only, plus its mirror form. Mirrors
		# tools/check_levels.py D25_TEETH_SEAT_EXEMPT.
		for _pair in D25_TEETH_SEAT_EXEMPT:
			if id == str(_pair[0]) and r == (_pair[1] as Rect2):
				return
		var dir := str(h.get("dir", "up"))
		var seated := false
		for j in range(plats.size()):
			if str(plats[j].get("kind", "")) != "solid":
				continue
			var q := _vis_rect(plats[j])
			if dir == "up":
				if absf(q.position.y - r.end.y) <= GROUND_TOL and _vis_x_overlap(r, q) >= 8.0:
					seated = true
			elif dir == "down":
				if grounded[j] and absf(q.end.y - r.position.y) <= GROUND_TOL and _vis_x_overlap(r, q) >= 8.0:
					seated = true
			elif dir == "left":
				if absf(q.position.x - r.end.x) <= GROUND_TOL and _vis_y_overlap(r, q) >= 8.0:
					seated = true
			elif dir == "right":
				if absf(q.end.x - r.position.x) <= GROUND_TOL and _vis_y_overlap(r, q) >= 8.0:
					seated = true
		if not seated:
			out.append("level %s rule 7: hazards[%d] spikes (%s) are not seated on a solid surface" % [id, i, dir])
	elif htype == "saw":
		# Door 11 D11 C2 (30 Nov 2026): the L055 rideable saws
		# never touch solid (they are the platforms); rule 7 does
		# not apply to them. Exact (level, saw) only. Mirrors
		# tools/check_levels.py rule 7 -- the two must never drift.
		# Door 14 D14-2 (01 Dec 2026): the L067 B saws float 14 px
		# above P1's top (burst-gated, never seated). Exact
		# (level, saw) only.
		# Door 15 D15-R7 (02 Dec 2026): the five L072 discs float
		# in the open fall zone (nearest solid 74 px), as in the
		# official. Exact (level, saw) only.
		if _d11_rule7_suspended(id, float(h.get("x", 0)), float(h.get("y", 0))) \
				or _d14_rule7_suspended(id, float(h.get("x", 0)), float(h.get("y", 0))) \
				or _d15_rule7_suspended(id, float(h.get("x", 0)), float(h.get("y", 0))):
			return
		# Door 11 D11 (30 Nov 2026): rule 7 checks the MAX radius
		# the saw ever reaches (radius_keys envelope), not the rest
		# radius. Mirrors tools/check_levels.py rule 7.
		var rad := _saw_max_radius(h)
		var centres := _vis_saw_centres(h)
		# Rule 7 (Stage 2 §4.3 R1, mirrors check_levels.py): a MOVING saw
		# (path/swing) is grounded iff AT LEAST ONE swept centre touches
		# solid. A gap-patrol disc inherently cannot touch solid over the
		# gap, so the old per-sample rule warned on every such saw by
		# construction. Static saws have one centre, so the rule is
		# unchanged for them.
		var moving := h.has("path") or h.has("swing")
		var any_touches := false
		for k in range(centres.size()):
			var touches := false
			for j in range(plats.size()):
				if str(plats[j].get("kind", "")) != "solid":
					continue
				if _point_rect_dist(centres[k].x, centres[k].y, _vis_rect(plats[j])) <= rad + GROUND_TOL:
					touches = true
					break
			if touches:
				any_touches = true
				break
			if not moving:
				out.append("level %s rule 7: hazards[%d] saw disc does not touch solid geometry at sweep sample %d" % [id, i, k])
				break
		if moving and not any_touches:
			out.append("level %s rule 7: hazards[%d] saw disc does not touch solid geometry at any sweep sample" % [id, i])
		if h.has("swing"):
			var sw: Dictionary = h["swing"]
			var pivot := Vector2(float(sw.get("pivot_x", 0)), float(sw.get("pivot_y", 0)))
			var inside := false
			for j in range(plats.size()):
				if str(plats[j].get("kind", "")) != "solid" or not grounded[j]:
					continue
				var q2 := _vis_rect(plats[j])
				if pivot.x >= q2.position.x and pivot.x <= q2.end.x and pivot.y >= q2.position.y and pivot.y <= q2.end.y:
					inside = true
					break
			if not inside:
				out.append("level %s rule 7: hazards[%d] swing pivot is not inside a solid beam" % [id, i])
	elif htype == "ball":
		# Door 17 D17-1 (03 Dec 2026): balls are airborne by
		# design (they bounce / track / plunge / drift in the air)
		# -- rule 7 does not apply to them, D11 suspended-saw
		# precedent. Mirrors tools/check_levels.py
		# check_grounding -- the two must never drift.
		return
	elif htype == "spiked_column":
		var ok := absf(r.end.y - floor_y) <= GROUND_TOL
		for j in range(plats.size()):
			if str(plats[j].get("kind", "")) != "solid":
				continue
			var q3 := _vis_rect(plats[j])
			if absf(q3.position.y - r.end.y) <= GROUND_TOL and _vis_x_overlap(r, q3) >= 8.0:
				ok = true
			if grounded[j] and absf(q3.end.y - r.position.y) <= GROUND_TOL and _vis_x_overlap(r, q3) >= 8.0:
				ok = true
		if not ok:
			out.append("level %s rule 7: hazards[%d] spiked_column is neither grounded nor hung from a beam" % [id, i])


static func _hazard_near_point(lv: Dictionary, px: float, py: float) -> String:
	for h in lv["hazards"]:
		var htype := str(h["type"])
		if htype == "dotted_line":
			continue
		# Door 17 D17-7 (03 Dec 2026): a hazard with lethal false
		# never kills, so it cannot poison a safe zone (the B disc,
		# the E balls). Mirrors tools/check_levels.py
		# lethal_hazards -- the two must never drift.
		if h.get("lethal", true) == false:
			continue
		# Door 22 E14 (09 Dec 2026): bomb hazards are exempt
		# from the static safe-zone check -- their nominal rect
		# is the entry band at the top of the screen, not a
		# placed hazard (and bomb_block carries w/h as ranges,
		# not a numeric rect). Mirrors tools/check_levels.py
		# hazard_near_point -- the two must never drift.
		if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
			continue
		# Door 23 D23-5 (10 Dec 2026): bullet hazards are exempt
		# from the static safe-zone check -- their nominal rect
		# is an entry band / spawn band, not a placed hazard.
		# Mirrors tools/check_levels.py hazard_near_point.
		if htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
			continue
		# Door 24 D24 (10 Dec 2026): the descending ceiling is
		# exempt from the static safe-zone check -- its nominal
		# rect is the full travel zone [328, 0, 618, 528], not a
		# placed hazard (it contains the L119 spawn and overlaps
		# the door rect at rest). The live danger is proven by
		# the autopilot + crossing probe. Mirrors
		# tools/check_levels.py hazard_near_point. (D24-8
		# deviation: the spec says rule 3 needs no exemption,
		# but the nominal rect forces one -- see
		# IMPLEMENTATION.md.)
		if htype == "descending_ceiling":
			continue
		# Door 26 D26 (11 Dec 2026): fleeing_door / slot_door are
		# doors, not placed hazards, and warp_zone is a trigger
		# line (its nominal rect [0,144,1280,1] spans the whole
		# level). None of them can poison a safe zone; their live
		# danger is proven by the autopilot + spec probes.
		# Mirrors tools/check_levels.py hazard_near_point.
		if htype in ["fleeing_door", "slot_door", "warp_zone"]:
			continue
		# Door 27 D27 (12 Dec 2026): rolling_saw is a rolling disc
		# (its nominal rect is the onset position, not a placed
		# hazard) and rain_burst is a full-width emitter band
		# [0,0,1280,44] (a trigger zone, not a placed hazard).
		# Neither can poison a safe zone; their live danger is
		# proven by the autopilot + spec probes. Mirrors
		# tools/check_levels.py hazard_near_point.
		if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
			continue  # Door 28 D28-6: timed/runtime, safe at load
		if htype == "keyrun_saw" and str(lv.get("id", "")) in ["L160", "L165"]:
			continue  # Door 32/33: inert disc, crossing law
		if htype == "startup_carrier":
			continue  # Door 31: carrier nominal rect, not placed hazard
		if htype == "escape_carrier":
			continue  # Door 30: carrier nominal rect, not placed hazard
		if str(lv.get("id", "")) == "L147" and htype == "spikes" and Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"])) in [Rect2(156, 520, 38, 10), Rect2(1086, 520, 38, 10)]:
			continue  # Door 30: measured bump beside spawn
		if htype in ["rolling_saw", "rain_burst"]:
			continue
		if htype == "saw":
			# Door 16 D16-7 (02 Dec 2026): the two L079 gate saws
			# are hidden at load and appear only in the reveal, so
			# they are time-gated OUT of the spawn safe zone. Exact
			# (level, saw) only. Mirrors tools/check_levels.py
			# hazard_near_point.
			if _d16_spawn_zone_saw(str(lv.get("id", "")), float(h["x"]), float(h["y"])):
				continue
			var r := float(h["r"])
			var pts: Array[Vector2] = [Vector2(float(h["x"]), float(h["y"]))]
			if h.has("path"):
				var path: Dictionary = h["path"]
				var end := Vector2(float(path["x2"]), float(path["y2"]))
				if _seg_point_dist(px, py, pts[0], end) - r < SAFE_ZONE:
					return "saw"
				pts.append(end)
			if h.has("swing"):
				var sw: Dictionary = h["swing"]
				var pivot := Vector2(float(sw["pivot_x"]), float(sw["pivot_y"]))
				for frac in [-1.0, 0.0, 1.0]:
					var ang: float = deg_to_rad(float(sw["arc_deg"])) * 0.5 * frac
					pts.append(pivot + (pts[0] - pivot).rotated(ang))
			for c in pts:
				if Vector2(px, py).distance_to(c) - r < SAFE_ZONE:
					return "saw"
		elif htype == "ball":
			# Door 17 D17-1 (03 Dec 2026): the ball's rest centre
			# vs the spawn point, disc radius r = w / 2 -- the
			# standing law checks rest positions, not swept paths
			# (the A ball's live danger is proven by autopilot +
			# the crossing probe, not statically). Mirrors
			# tools/check_levels.py hazard_near_point.
			var br := float(h["w"]) / 2.0
			if Vector2(px, py).distance_to(Vector2(float(h["x"]), float(h["y"]))) - br < SAFE_ZONE:
				return "ball"
		elif htype == "saw_column":
			# Door 18 D18-1 (03 Dec 2026): x/y is the bbox CENTRE
			# -- the safe zone checks the TRUE bbox (x0-r,
			# min(y_centres)-r, 2r, span+2r), not the data
			# (x, y, w, h). Mirrors tools/check_levels.py
			# hazard_near_point.
			var ycs: Array = h["y_centres"]
			var ymin := float(ycs[0])
			var ymax := float(ycs[0])
			for v in ycs:
				ymin = minf(ymin, float(v))
				ymax = maxf(ymax, float(v))
			var br2 := Rect2(float(h["x0"]) - float(h["r"]), ymin - float(h["r"]), 2.0 * float(h["r"]), ymax - ymin + 2.0 * float(h["r"]))
			if _point_rect_dist(px, py, br2) < SAFE_ZONE:
				return htype
		elif htype == "square_saw":
			# Door 18 D18-1 (03 Dec 2026): x/y is the CENTRE --
			# the safe zone checks the TRUE square rect
			# (cx-size/2, cy-size/2, size, size). Mirrors
			# tools/check_levels.py hazard_near_point.
			var half := float(h["size"]) / 2.0
			var sr := Rect2(float(h["x"]) - half, float(h["y"]) - half, float(h["size"]), float(h["size"]))
			if _point_rect_dist(px, py, sr) < SAFE_ZONE:
				return htype
		else:
			var rect := Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"]))
			# CARVE-OUT (c), F-AUDIT-3, 26 Nov 2026: this function is
			# called only for the spawn point (see _validate_geometry).
			# L010's R strip [914,420,284,14] ends 8 px from the spawn
			# (x1206) and is accepted inside the 40 px spawn safe zone,
			# scoped to that ONE exact rect on L010 only. Mirrors the
			# checker (hazard_near_point).
			if str(lv.get("id", "")) == "L010" and rect == L010_STRIP_R_RECT:
				continue
			# Polish carve-out P-D2-14 (27 Nov 2026): L009's joined
			# strip [80,420,204,14] sits under the spawn (214,434)
			# and is DOWN at spawn (triggered, trigger_x 780) — the
			# timing-aware spawn exemption. Scoped to that ONE exact
			# rect on L009 only. Mirrors the checker
			# (hazard_near_point).
			if str(lv.get("id", "")) == "L009" and rect == L009_STRIP_RECT:
				continue
			# Door 25 D25 (11 Dec 2026): the L122 F1 floor strip
			# [140, 548, 32, 36] sits 31 px from the spawn
			# (109, 580) -- inside the 40 px spawn safe zone --
			# but it is DOWN at spawn (triggered, trigger_x 130)
			# and the win run climbs col 1 at cx~96-110, never
			# crossing x130. The timing-aware spawn exemption.
			# Scoped to that ONE exact rect on L122 only.
			# Mirrors the checker (hazard_near_point).
			if str(lv.get("id", "")) == "L122" and rect == Rect2(140, 548, 32, 36):
				continue
			# Door 26 D26 (11 Dec 2026): the L127 bottom-notch
			# teeth [470, 464, 48, 28] sit 28 px from the spawn
			# (442, 480) -- inside the 40 px spawn safe zone --
			# but they are RETRACTED at load (the hero starts
			# inside the trigger zone, so no pop at load; the
			# teeth only pop on re-entry). The timing-aware
			# spawn exemption, L122 F1 precedent. Scoped to
			# that ONE exact rect on L127 only. Mirrors the
			# checker (hazard_near_point).
			if str(lv.get("id", "")) == "L127" and rect == Rect2(470, 464, 48, 28):
				continue
			if _point_rect_dist(px, py, rect) < SAFE_ZONE:
				return htype
	return ""


static func _hazard_near_door(lv: Dictionary, drect: Rect2) -> bool:
	var exp := Rect2(drect.position - Vector2(SAFE_ZONE, SAFE_ZONE), drect.size + Vector2(SAFE_ZONE * 2.0, SAFE_ZONE * 2.0))
	for h in lv["hazards"]:
		var htype := str(h["type"])
		if htype == "dotted_line":
			continue
		# Door 17 D17-7 (03 Dec 2026): a hazard with lethal false
		# never kills, so it cannot poison a safe zone (the B disc,
		# the E balls). Mirrors tools/check_levels.py
		# lethal_hazards -- the two must never drift.
		if h.get("lethal", true) == false:
			continue
		# Door 22 E14 (09 Dec 2026): bomb hazards are exempt
		# from the static safe-zone check -- their nominal rect
		# is the entry band at the top of the screen, not a
		# placed hazard (and bomb_block carries w/h as ranges,
		# not a numeric rect). Mirrors tools/check_levels.py
		# hazard_near_door -- the two must never drift.
		if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
			continue
		# Door 23 D23-5 (10 Dec 2026): bullet hazards are exempt
		# from the static safe-zone check -- their nominal rect
		# is an entry band / spawn band, not a placed hazard.
		# Mirrors tools/check_levels.py hazard_near_door.
		if htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
			continue
		# Door 24 D24 (10 Dec 2026): the descending ceiling is
		# exempt from the door safe-zone check for the same
		# reason (its nominal rect overlaps the L119 door rect).
		# Mirrors tools/check_levels.py hazard_near_door.
		if htype == "descending_ceiling":
			continue
		# Door 26 D26 (11 Dec 2026): fleeing_door / slot_door are
		# doors and warp_zone is a trigger line (its nominal rect
		# [0,144,1280,1] runs 1 px above the L130 door rect).
		# Mirrors tools/check_levels.py hazard_near_door.
		if htype in ["fleeing_door", "slot_door", "warp_zone"]:
			continue
		# Door 27 D27 (12 Dec 2026): rolling_saw is a rolling disc
		# and rain_burst is a full-width emitter band (neither a
		# placed hazard at the door). Mirrors
		# tools/check_levels.py hazard_near_door.
		if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
			continue  # Door 28 D28-6: timed/runtime, safe at load
		if htype == "keyrun_saw" and str(lv.get("id", "")) in ["L160", "L165"]:
			continue  # Door 32/33: inert disc, crossing law
		if htype == "startup_carrier":
			continue  # Door 31: carrier nominal rect, not placed hazard
		if htype == "escape_carrier":
			continue  # Door 30: carrier nominal rect, not placed hazard
		if str(lv.get("id", "")) == "L147" and htype == "spikes" and Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"])) in [Rect2(156, 520, 38, 10), Rect2(1086, 520, 38, 10)]:
			continue  # Door 30: measured bump beside spawn
		if htype in ["rolling_saw", "rain_burst"]:
			continue
		if htype == "saw":
			var r := float(h["r"])
			var rest := Vector2(float(h["x"]), float(h["y"]))
			# Door 11 D11 (30 Nov 2026): the A/B patrol saws are
			# exempt from the door safe zone (their patrol reaches
			# it only at the far end; the door is enterable during
			# the left phase). Exact (level, saw) only. Mirrors
			# tools/check_levels.py hazard_near_door.
			# Door 14 D14-3 (01 Dec 2026): the L069 D disc IS the
			# door guardian (centre at the door); the door is
			# enterable only while the disc is small (hold_min
			# window). Exact (level, saw) only.
			if _d11_door_zone_saw(str(lv.get("id", "")), rest.x, rest.y) \
					or _d14_door_zone_saw(str(lv.get("id", "")), rest.x, rest.y) \
					or _d16_door_zone_saw(str(lv.get("id", "")), rest.x, rest.y):
				continue
			var centres: Array[Vector2] = [rest]
			if h.has("path"):
				var path: Dictionary = h["path"]
				var end := Vector2(float(path["x2"]), float(path["y2"]))
				for k in range(13):
					centres.append(rest.lerp(end, float(k) / 12.0))
			if h.has("swing"):
				var sw: Dictionary = h["swing"]
				var pivot := Vector2(float(sw["pivot_x"]), float(sw["pivot_y"]))
				for k in range(13):
					var ang := deg_to_rad(float(sw["arc_deg"])) * 0.5 * sin(TAU * float(k) / 12.0)
					centres.append(pivot + (rest - pivot).rotated(ang))
			for c in centres:
				if _point_rect_dist(c.x, c.y, exp) < r:
					return true
		elif htype == "ball":
			# Door 17 D17-1 (03 Dec 2026): the ball's rest centre
			# vs the expanded door rect, disc radius r = w / 2 --
			# the standing law checks rest positions, not swept
			# paths. Mirrors tools/check_levels.py
			# hazard_near_door.
			var br2 := float(h["w"]) / 2.0
			if _point_rect_dist(float(h["x"]), float(h["y"]), exp) < br2:
				return true
		elif htype == "saw_column":
			# Door 18 D18-1 (03 Dec 2026): the door zone checks
			# the TRUE bbox (x0-r, min(y_centres)-r, 2r, span+2r),
			# not the data (x, y, w, h). Mirrors
			# tools/check_levels.py hazard_near_door.
			var ycs2: Array = h["y_centres"]
			var ymin2 := float(ycs2[0])
			var ymax2 := float(ycs2[0])
			for v in ycs2:
				ymin2 = minf(ymin2, float(v))
				ymax2 = maxf(ymax2, float(v))
			var br3 := Rect2(float(h["x0"]) - float(h["r"]), ymin2 - float(h["r"]), 2.0 * float(h["r"]), ymax2 - ymin2 + 2.0 * float(h["r"]))
			if br3.intersects(exp):
				return true
		elif htype == "square_saw":
			# Door 18 D18-1 (03 Dec 2026): the door zone checks
			# the TRUE square rect (cx-size/2, cy-size/2, size,
			# size). The L090 square saw sits 9 px from the rest
			# door rect, but it is a one-shot that disappears
			# ts 17.3, ~5 s before the hero reaches the door
			# (D18_DOOR_ZONE_SAWS, exact rect only). Mirrors
			# tools/check_levels.py hazard_near_door.
			var half2 := float(h["size"]) / 2.0
			var sr2 := Rect2(float(h["x"]) - half2, float(h["y"]) - half2, float(h["size"]), float(h["size"]))
			if _d18_door_zone_saw(str(lv.get("id", "")), sr2):
				continue
			if sr2.intersects(exp):
				return true
		else:
			var rect := Rect2(float(h["x"]), float(h["y"]), float(h["w"]), float(h["h"]))
			# CARVE-OUT (b), F-AUDIT-3, 26 Nov 2026: L010's L strip
			# [144,420,93,14] sits 7 px from the door rect (right edge
			# x137) and is accepted inside the 40 px door safe zone,
			# scoped to that ONE exact rect on L010 only. Mirrors the
			# checker (hazard_near_door).
			if str(lv.get("id", "")) == "L010" and rect == L010_STRIP_L_RECT:
				continue
			# Polish carve-out P-D2-5 (27 Nov 2026): L008's R2 pop-up
			# [812,516,50,14] sits 1 px from the door rect (left edge
			# x863) and is accepted inside the 40 px door safe zone,
			# scoped to that ONE exact rect on L008 only. Mirrors the
			# checker (hazard_near_door).
			if str(lv.get("id", "")) == "L008" and rect == L008_DOOR_EXEMPT_RECT:
				continue
			# Door 10 D10-3 (30 Nov 2026): L046's fixed popup teeth
			# [624,472,48,12] sit under the door home by design (the
			# door hops away before the hero can enter; the teeth pop
			# at the first hop). Scoped to that ONE exact rect on
			# L046 only. Mirrors the checker (hazard_near_door).
			if str(lv.get("id", "")) == "L046" and rect == D10_L046_TEETH_RECT:
				continue
			# Door 15 D15-A3 (02 Dec 2026): L071's crossbar spikes
			# [574,274,48,14] overlap the rest door rect, but the
			# spikes are DOWN at rest and the door slides away on
			# the same exit_bottom trigger before they pop (0.13 s
			# later; L009 P-D2-14 precedent). The checker evaluates
			# the door safe zone against the DOWN state. Scoped to
			# that ONE exact rect on L071 only. Mirrors the checker
			# (hazard_near_door).
			if _d15_door_zone_spikes(str(lv.get("id", "")), rect):
				continue
			# Door 17 D17-2 (03 Dec 2026): L084's third spike
			# [966,514,14,14] overlaps the rest door rect, but the
			# door teleports away on the hero-cx 456 trigger before
			# the hero can reach it. Scoped to that ONE exact rect
			# on L084 only. Mirrors the checker (hazard_near_door).
			if _d17_door_zone_spikes(str(lv.get("id", "")), rect):
				continue
			# Door 16 D16-2 (02 Dec 2026): L076's spiral trap
			# [1060,336,90,48] sits 8 px from the rest door rect,
			# but it is time-gated OUT of the door approach: it
			# materialises only when the hero crosses x840 moving
			# right, lives 1.0 s, and is gone before the hero
			# reaches the door (the win run touches the door
			# ~1.1-1.3 s after the trigger, at x52-140 after the
			# wrap -- far from the spiral). Scoped to that ONE
			# exact rect on L076 only. Mirrors tools/check_levels.py
			# hazard_near_door.
			if str(lv.get("id", "")) == "L076" and str(h.get("type", "")) == "spiral_trap" and rect == Rect2(1060, 336, 90, 48):
				continue
			if rect.intersects(exp):
				return true
	return false


static func _ground_kinds(lv: Dictionary, px: float, py: float) -> Array:
	var kinds: Array = []
	# Door 26 D26 (11 Dec 2026): on `invert` levels the hero hangs
	# from platform BOTTOMS, so ground is the bottom edge (y+h),
	# not the top edge. Scoped to invert levels only; the frozen
	# top-edge rule is unchanged everywhere else.
	var inv := bool(lv.get("invert", false))
	for p in lv["platforms"]:
		var edge := float(p["y"]) + float(p["h"]) if inv else float(p["y"])
		if str(p["kind"]) != "visual" and str(p["kind"]) != "warp" and absf(edge - py) <= GROUND_TOL and float(p["x"]) <= px and px <= float(p["x"]) + float(p["w"]):
			kinds.append(str(p["kind"]))
	return kinds


static func _has_stable(kinds: Array) -> bool:
	for k in kinds:
		if STABLE_KINDS.has(str(k)):
			return true
	return false


static func _is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


# JSON.parse_string returns floats for JSON numbers, so integer-valued
# fields (palette, linked) must accept integral floats too. A strict
# `is int` check rejects every level loaded from the shipped JSON file.
static func _is_int_num(v: Variant) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) == TYPE_FLOAT:
		return float(v) == floor(float(v))
	return false


static func _req(d: Dictionary, key: String, where: String) -> String:
	if not d.has(key):
		return "%s: missing '%s'" % [where, key]
	return ""


static func _req_num(d: Dictionary, key: String, where: String, min_v: float, check_min: bool) -> String:
	var e := _req(d, key, where)
	if e != "":
		return e
	if not _is_num(d[key]):
		return "%s: '%s' must be a number" % [where, key]
	if check_min and float(d[key]) < min_v:
		return "%s: '%s'=%s below minimum %s" % [where, key, str(d[key]), str(min_v)]
	return ""


static func _point_rect_dist(px: float, py: float, r: Rect2) -> float:
	var dx := maxf(r.position.x - px, 0.0)
	dx = maxf(dx, px - r.end.x)
	var dy := maxf(r.position.y - py, 0.0)
	dy = maxf(dy, py - r.end.y)
	return Vector2(dx, dy).length()


static func _seg_point_dist(px: float, py: float, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var denom := ab.length_squared()
	var t := 0.0
	if denom > 0.0:
		t = clampf((Vector2(px, py) - a).dot(ab) / denom, 0.0, 1.0)
	return Vector2(px, py).distance_to(a + ab * t)
