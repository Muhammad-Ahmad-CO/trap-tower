class_name TTNightmare
extends RefCounted

# Lane F2 (v1.0.5 Part B): Nightmare mode. The same 165 levels, but
# a REAL difficulty step, applied at RUNTIME (levels.json is never
# changed): every level is x-mirrored AND its trap timings are
# tightened. Quantified step (means over all 165 shipped levels;
# the transformed set passes the static checker 164/165 and the
# full nightmare autopilot 161/165 — the same standing L017 /
# L026-L029 fails as normal mode, mirroring preserves passability
# exactly; see the trim-33 verification records):
#   x-mirror: 165/165 levels (the whole route is reversed, so the
#     player re-learns every level; the autopilot passes the mirrored
#     set identically to the normal set, i.e. mirroring preserves
#     passability exactly).
#   dashed / moving / saw periods x0.65 (on_time scales with the
#     period, so the off-time stays >= 0.52s): dashed on_time mean
#     1.96s -> 1.28s (-35%), moving periods 3.02s -> 1.96s (-35%),
#     saw periods 3.00s -> 1.95s (-35%).
#   spike pop-up period/on_time x0.8: on_time 1.20s -> 0.96s.
#   falling/tilting stand_time x0.6: mean 1.09s -> 0.65s (-40%).
#   hanging-pillar period x0.8 (hang window mean 1.83s -> 1.21s,
#     -34%) and drop_speed x1.15. (The first 0.65 pillar scale broke
#     L121 for the autopilot even at 8 wait strategies, so pillars
#     are softened to 0.8 — the honest limit found in testing.)
#   trigger delays are NOT scaled: they already sit at/near the
#     0.25s schema minimum.
# All scaled values stay inside the schema minima, so a nightmare
# level is still a valid v3 level (the Python mirror produces
# byte-equivalent values and passes check_levels.py 164/165, the
# same standing L017 fail as normal mode).
#
# Unlock: ONLY after all 165 levels are complete (the same condition
# as TTFeatures "all_165" / TOWER MASTER: completed.size() >= 165).
# refresh_unlock() sets nightmare_unlocked the first time the
# condition is met; the map calls it on ready and the win path calls
# it after a normal win.
#
# Clearing: "clears Nightmare" = completes all 165 levels in
# nightmare mode. Per-level nightmare progress lives in a SEPARATE
# user://nightmare.cfg (never in best_times/ghosts, so normal-mode
# progress is never corrupted by a nightmare run). When the 165th
# nightmare level is cleared, nightmare_cleared is set in the main
# save (F3's NIGHTMARE SLAYER achievement reads that field).
# Fix cycle 2 (16 Dec 2026, skeptic MED1): nightmare.cfg was
# unversioned/unfiltered, so stale wins on removed L166-L216
# counted toward the 165 clear. load_completed now drops any id
# that is not a shipped L001-L165 level and dedupes (legit
# progress is honoured, never wiped); saves stamp the current
# SAVE_VERSION and a mismatched stamp is ignored, so a future
# renumber cannot resurrect stale ids either.

const PATH := "user://nightmare.cfg"
const WIDTH := 1280.0
const PERIOD_SCALE := 0.65
const POPUP_SCALE := 0.8
const STAND_SCALE := 0.6
const PILLAR_PERIOD_SCALE := 0.8
const DROP_SPEED_SCALE := 1.15


# --- the transform ----------------------------------------------------

# Door 22 D22 (09 Dec 2026): round to 1 decimal the way
# Python's round(v*10)/10 does (round-half-to-EVEN).
static func _d22_r1(v: float) -> float:
	var x: float = v * 10.0
	var fl: float = floor(x)
	var frac: float = x - fl
	if frac > 0.5 or (is_equal_approx(frac, 0.5) and int(fl) % 2 == 1):
		return (fl + 1.0) / 10.0
	return fl / 10.0


# Door 23 D23 (10 Dec 2026): round to 1 decimal the way the
# generator does (floor(p+0.5)/10 for positive values == GDScript
# round() here, half away from zero).
static func _d23_r1(v: float) -> float:
	return round(v * 10.0) / 10.0


static func apply(level: Dictionary) -> Dictionary:
	var lv: Dictionary = (level as Dictionary).duplicate(true)
	# Mirror first: x' = WIDTH - x - w for rects, x' = WIDTH - x
	# for points (spawn/door/saw centres). Moving platforms flip
	# their travel direction; spike dirs swap left/right.
	for p in lv.get("platforms", []):
		var pd: Dictionary = p
		pd["x"] = WIDTH - float(pd.get("x", 0.0)) - float(pd.get("w", 0.0))
		if str(pd.get("kind", "")) == "moving":
			pd["dx"] = -float(pd.get("dx", 0.0))
			# Door 25 D25 (11 Dec 2026): negate sweep_dir on
			# `moving` too -- the L121 bar segment fires on a
			# LEFTWARD crossing of trigger_x 700 (sweep_dir -1);
			# without the negation the mirrored segment
			# (trigger 580) would fire at spawn (mirrored spawn
			# cx115 <= 580) -- the exact C1 bug. The generic
			# collapsing/visual branch below does NOT cover
			# `moving`. Scoped in effect: the validator only
			# allows sweep_dir on moving for the L121 segment.
			# Mirrored in verification/f2/nightmare_transform.py.
			if pd.has("sweep_dir"):
				pd["sweep_dir"] = -float(pd.get("sweep_dir", 1.0))
		# Schema v5 (Door 1 Option B): mirror the animation trigger
		# (hero-x is mirrored too) and negate the slide direction;
		# anim_rate / anim_extent / sweep_speed are display speeds
		# and stay unscaled (same rationale as trigger delays).
		if pd.has("trigger_x"):
			pd["trigger_x"] = WIDTH - float(pd.get("trigger_x", 0.0))
		# Door 26 recheck fix round 1 (11 Dec 2026, F8/F5/S1):
		# mirror `draw_poly` (each point x' = WIDTH - x, y
		# unchanged -- the platform rect mirrors via the generic
		# rule, so the polygon mirrors with it) and
		# `pillar_motion` (home_x/slid_x as left edges, x' =
		# WIDTH - x - w; trigger_cx as a point, x' = WIDTH - x;
		# speed_px_s scales x1.54 via _d23_r1, the §5 moving-speed
		# rule; trigger_feet_y / trigger_cx_halfwidth / dwell_s
		# are a y / a distance / a trigger-slaved dwell, UNSCALED).
		# Mirrored in verification/f2/nightmare_transform.py.
		if pd.has("draw_poly"):
			var _mpoly: Array = []
			for _pt in (pd.get("draw_poly", []) as Array):
				var _pa: Array = _pt
				_mpoly.append([WIDTH - float(_pa[0]), float(_pa[1])])
			pd["draw_poly"] = _mpoly
		if pd.has("pillar_motion"):
			var _pm: Dictionary = pd["pillar_motion"]
			var _pw := float(pd.get("w", 0.0))
			if _pm.has("home_x"):
				_pm["home_x"] = WIDTH - float(_pm.get("home_x", 0.0)) - _pw
			if _pm.has("slid_x"):
				_pm["slid_x"] = WIDTH - float(_pm.get("slid_x", 0.0)) - _pw
			if _pm.has("trigger_cx"):
				_pm["trigger_cx"] = WIDTH - float(_pm.get("trigger_cx", 0.0))
			if _pm.has("speed_px_s"):
				_pm["speed_px_s"] = _d23_r1(float(_pm.get("speed_px_s", 0.0)) * 1.54)
		# Door 7 (28 Nov 2026): mirror every spring x-field as a
		# left edge (x' = WIDTH - x - field_w), the way sweep_dir is
		# mirrored — a non-mirrored spring in nightmare is a defect.
		# Speeds are magnitudes and stay unscaled (same rationale
		# as sweep_speed / anim_rate); the motion legs (rest->far,
		# appear->dock, rest->left) mirror automatically because
		# their endpoints mirror. Direction-sensitive springs run
		# mirrored: the appear trigger fires right-to-left and the
		# shared E-rack slides left instead of right — sweep_dir is
		# the established mirror flag (collapsing / visual+anim).
		if str(pd.get("kind", "")) == "spring":
			var _sw: float = float(pd.get("w", 0.0))
			if pd.has("stem_x"):
				pd["stem_x"] = WIDTH - float(pd.get("stem_x", 0.0)) - float(pd.get("stem_w", 0.0))
			if pd.has("column_x"):
				pd["column_x"] = WIDTH - float(pd.get("column_x", 0.0)) - float(pd.get("column_w", 0.0))
			if pd.has("rest_x"):
				pd["rest_x"] = WIDTH - float(pd.get("rest_x", 0.0)) - _sw
			if pd.has("far_x"):
				pd["far_x"] = WIDTH - float(pd.get("far_x", 0.0)) - _sw
			if pd.has("dock_x"):
				pd["dock_x"] = WIDTH - float(pd.get("dock_x", 0.0)) - _sw
			if pd.has("appear_x"):
				pd["appear_x"] = WIDTH - float(pd.get("appear_x", 0.0)) - _sw
			if pd.has("left_x"):
				pd["left_x"] = WIDTH - float(pd.get("left_x", 0.0)) - _sw
			if pd.has("block_x"):
				pd["block_x"] = WIDTH - float(pd.get("block_x", 0.0)) - float(pd.get("block_w", 0.0))
			pd["sweep_dir"] = -float(pd.get("sweep_dir", 1.0))
		# Door 8 (29 Nov 2026): mirror every warp x-field as a left
		# edge (x' = WIDTH - x - w), exit points as points
		# (x' = WIDTH - x), exit_offset_x negated, slide endpoints
		# as left edges, slots each as a left edge (the list order
		# stays -- mirroring itself reverses the spatial order, so
		# the stepper still advances in the hero's direction of
		# travel), slide_dir flipped. Speeds are magnitudes and stay
		# unscaled (same rationale as sweep_speed / anim_rate);
		# step is a magnitude and stays; appears_when / opens_shaft
		# / retracts_with pass through; fall_gravity is level-level
		# and unscaled (like trigger delays).
		if str(pd.get("kind", "")) == "warp":
			var _ww: float = float(pd.get("w", 0.0))
			# Null counts as absent: the B dropper transcribes
			# exit_x/exit_y as null, and mirroring null would write
			# exit_x = 1280 into the mirrored dict, which then fails
			# the dropper validation on load.
			if pd.get("exit_x") != null:
				pd["exit_x"] = WIDTH - float(pd.get("exit_x", 0.0))
			if pd.get("exit_x_far") != null:
				pd["exit_x_far"] = WIDTH - float(pd.get("exit_x_far", 0.0))
			if pd.has("exit_offset_x"):
				pd["exit_offset_x"] = -float(pd.get("exit_offset_x", 0.0))
			if pd.has("slide_from"):
				pd["slide_from"] = WIDTH - float(pd.get("slide_from", 0.0)) - _ww
			if pd.has("slide_to"):
				pd["slide_to"] = WIDTH - float(pd.get("slide_to", 0.0)) - _ww
			if pd.has("slide_dir"):
				pd["slide_dir"] = "left" if str(pd.get("slide_dir", "")) == "right" else "right"
			if pd.has("slots"):
				var mirrored_slots: Array = []
				for s in (pd.get("slots", []) as Array):
					mirrored_slots.append(WIDTH - float(s) - _ww)
				pd["slots"] = mirrored_slots
		# Door 9 (29 Nov 2026): mirror every scale x-field -- the
		# platform rect itself is mirrored by the generic x rule
		# above (line ~63) and collapsing trigger_x by the point
		# rule (line ~71). Rates/caps/mode/trigger/anchor are
		# magnitudes or enums and pass through; launch_x is a point
		# pair (x' = WIDTH - x, order swapped) and pocket is a rect
		# (x' = WIDTH - x - w). The runtime reads the mirrored dict,
		# so scale behaviour mirrors by construction.
		if str(pd.get("kind", "")) == "scale":
			if pd.has("launch_x"):
				var lx: Array = pd.get("launch_x", [])
				if lx.size() == 2:
					pd["launch_x"] = [WIDTH - float(lx[1]), WIDTH - float(lx[0])]
			if pd.has("pocket"):
				var pk: Array = pd.get("pocket", [])
				if pk.size() == 4:
					pd["pocket"] = [WIDTH - float(pk[0]) - float(pk[2]),
						float(pk[1]), float(pk[2]), float(pk[3])]
		# Door 12 D12 (01 Dec 2026): mirror the proximity_slide
		# trigger (a point, x' = WIDTH - x, kind flips le<->ge --
		# the hero approaches from the other side) and scale the
		# slide times (travel_s / return_s x0.65, i.e. the slide
		# speed x(1/0.65), the standard nightmare rule); dx negates
		# (0 on L060, negated anyway for correctness). The tab
		# rects mirror as rects (x' = WIDTH - x - w).
		if str(pd.get("kind", "")) == "proximity_slide":
			pd["dx"] = -float(pd.get("dx", 0.0))
			pd["travel_s"] = float(pd.get("travel_s", 0.0)) * PERIOD_SCALE
			pd["return_s"] = float(pd.get("return_s", 0.0)) * PERIOD_SCALE
			if pd.has("trigger"):
				var trg: Dictionary = pd["trigger"]
				trg["kind"] = "hero_cx_ge" if str(trg.get("kind", "")) == "hero_cx_le" else "hero_cx_le"
				trg["x"] = WIDTH - float(trg.get("x", 0.0))
		# Door 32 fix round 1 (DATA-11): key_cover mirror --
		# slide flips left<->right (down stays), travel x0.65,
		# trigger mirrors. Mirrored in nightmare_transform.py.
		if str(pd.get("kind", "")) == "key_cover":
			var _ksl := str(pd.get("slide", ""))
			pd["slide"] = "right" if _ksl == "left" else ("left" if _ksl == "right" else _ksl)
			pd["travel_s"] = float(pd.get("travel_s", 0.0)) * PERIOD_SCALE
			if pd.has("trigger"):
				var ktrg: Dictionary = pd["trigger"]
				if str(ktrg.get("kind", "")) == "zone":
					ktrg["x"] = WIDTH - float(ktrg.get("x", 0.0)) - float(ktrg.get("w", 0.0))
				elif str(ktrg.get("kind", "")) == "crossing":
					ktrg["x"] = WIDTH - float(ktrg.get("x", 0.0))
					ktrg["dir"] = "right" if str(ktrg.get("dir", "")) == "left" else "left"
				elif str(ktrg.get("kind", "")) == "wall_rise":
					if ktrg.has("x_min"):
						ktrg["x_max"] = WIDTH - float(ktrg["x_min"])
						ktrg.erase("x_min")
					elif ktrg.has("x_max"):
						ktrg["x_min"] = WIDTH - float(ktrg["x_max"])
						ktrg.erase("x_max")
		# Door 16 D16-10 (02 Dec 2026): Palace Final platforms.
		# The rects mirror via the generic x rule above. piston:
		# period_s / phase_s / open_s are cycle times, so they
		# scale x0.65 (the standard nightmare timing rule -- the
		# pistons cycle faster, as every other periodic platform
		# does); dir / drop_px / rise_px are a direction and
		# distances and stay. gap_filler: retract_speed_px_s is a
		# speed, so it scales x(1/0.65); retract_dx is a distance
		# and stays. elevator: rise_speed_px_s is a speed, so it
		# scales x(1/0.65); hold_s is a duration and scales x0.65;
		# bottom_top_y is a y and stays. warp sweeper: path
		# x_from / x_to mirror as points (the SPB sweeps right in
		# normal play, LEFT in the mirror -- the endpoints mirror,
		# the runtime derives the direction from them); exit_offset_x is
		# negated by the generic warp branch above; exit_y is a y
		# and stays. Door 16 decision D16-15 (coordinator, fix round
		# 2, 02 Dec 2026): speed_px_s is NOT scaled in nightmare --
		# the SPB mirrors at 150 px/s. The SPB is a TRANSPORT (the
		# hero rides it across the chasm), not a hazard to dodge:
		# scaling it x(1/0.65) to 230.77 px/s while the hero's
		# teleport (0.78 s) + fall (0.57 s) + run (243 px/s) cycle
		# stays fixed makes the 3-touch sequence physically
		# infeasible (needs 441 px/s to close touch #2; the sweep
		# lasts 2.61 s vs ~4 s needed) -- unplayable by construction,
		# same class as Door-8 F-3 (fixed by making the mechanic
		# work in the mirror). Nightmare is a mirror, not a
		# difficulty change. All other SPB fields mirror as before;
		# no other nightmare speed scaling changes (D01-D15
		# behaviour untouched). The `static` warp has null exits and needs
		# nothing (the generic warp branch is null-aware). The
		# teeth wave's sweep direction and the L080 sweep's start
		# side are NOT data: the runtime derives both from the
		# (mirrored) door position at runtime -- door right of the
		# wave => sweep right, door left => sweep left; door left
		# of the floor => sweep from the right, door right =>
		# sweep from the left -- so no mirror field is needed.
		# Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "piston":
			for f in ["period_s", "phase_s", "open_s"]:
				if pd.has(f):
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		if str(pd.get("kind", "")) == "gap_filler":
			if pd.has("retract_speed_px_s"):
				pd["retract_speed_px_s"] = float(pd.get("retract_speed_px_s", 0.0)) / PERIOD_SCALE
		if str(pd.get("kind", "")) == "elevator":
			if pd.has("rise_speed_px_s"):
				pd["rise_speed_px_s"] = float(pd.get("rise_speed_px_s", 0.0)) / PERIOD_SCALE
			if pd.has("hold_s"):
				pd["hold_s"] = float(pd.get("hold_s", 0.0)) * PERIOD_SCALE
		if str(pd.get("kind", "")) == "warp" and str(pd.get("subtype", "")) == "sweeper":
			if pd.has("path") and typeof(pd["path"]) == TYPE_DICTIONARY:
				var pw: Dictionary = pd["path"]
				if pw.has("x_from"):
					pw["x_from"] = WIDTH - float(pw.get("x_from", 0.0))
				if pw.has("x_to"):
					pw["x_to"] = WIDTH - float(pw.get("x_to", 0.0))
			# D16-15 (02 Dec 2026): speed_px_s is NOT scaled -- the
			# SPB mirrors at 150 px/s (see the D16-10 comment
			# above). No write: the field passes through unchanged.
		# Door 13 D13 (01 Dec 2026): drop_bar cycle times x0.65
		# (drop_s / retract_s / on_s / off_s are durations, the
		# standard nightmare timing rule -- the bar cycles faster,
		# as every other periodic platform does). The bar rect
		# mirrors via the generic x rule above. falling +
		# trigger_above_px passes through unscaled (a distance, the
		# same rationale as trigger delays / proximity thresholds).
		# The nub318 episodic hide needs no mirror: its rect
		# mirrors via the generic rule and platform_node.gd derives
		# the hide window from the nub's rest x, so the mirrored
		# nub (x620) hides on [604,660]. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "drop_bar":
			for f in ["drop_s", "retract_s", "on_s", "off_s"]:
				if pd.has(f):
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		# Door 27 D27 (12 Dec 2026): the Rhythm Mission new kinds.
		# beat_row (L133): dashes + on_rect mirror as rects
		# (arrays [x, y, w, h]); period_s / on_s / off_s / phase_s
		# scale x0.65 (2.40 -> 1.56, 1.20 -> 0.78, -0.28 ->
		# -0.182); first_on_partial_s is a trigger-slaved partial,
		# UNSCALED. blink_segment (L132): trigger cx mirrors as a
		# point (610 -> 670); tolerance_px is a distance, UNSCALED;
		# bar is a label. slide_bump (L134): home_rect / slid_rect
		# mirror as rects (home stays home -- the NM bump slides
		# RIGHT 714 -> 762); slide_s scales x0.65 (0.13 -> 0.0845);
		# slide_speed_px_s scales x1.54 via _d23_r1 (370 -> 569.8);
		# trigger dir flips (-1 -> +1). pulse_bar (L134): bar
		# mirrors as a rect; period_s / hi_s / lo_s / phase_s scale
		# x0.65 (2.40 -> 1.56, 1.20 -> 0.78, 0.83 -> 0.5395);
		# teeth_pitch_px / teeth_depth_px are distances, UNSCALED;
		# teeth_phase_px (apex x mod pitch) mirrors as
		# (WIDTH - phase) mod pitch (14 -> 2 at pitch 16; rev. 5,
		# S-1). Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "beat_row":
			if pd.has("dashes") and typeof(pd["dashes"]) == TYPE_ARRAY:
				var _md: Array = []
				for _d in (pd["dashes"] as Array):
					var _da: Array = _d
					_md.append([WIDTH - float(_da[0]) - float(_da[2]), float(_da[1]), float(_da[2]), float(_da[3])])
				# Sort ascending by x: mirroring reverses dash
				# order, and the builder/runtime gap-fill law
				# iterates dashes left-to-right.
				_md.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
				pd["dashes"] = _md
			if pd.has("on_rect") and typeof(pd["on_rect"]) == TYPE_ARRAY:
				var _or: Array = pd["on_rect"]
				pd["on_rect"] = [WIDTH - float(_or[0]) - float(_or[2]), float(_or[1]), float(_or[2]), float(_or[3])]
			for f in ["period_s", "on_s", "off_s", "phase_s"]:
				if pd.has(f):
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		if str(pd.get("kind", "")) == "blink_segment":
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var _tr: Dictionary = pd["trigger"]
				if _tr.has("cx"):
					_tr["cx"] = WIDTH - float(_tr.get("cx", 0.0))
		if str(pd.get("kind", "")) == "slide_bump":
			for _rf in ["home_rect", "slid_rect"]:
				if pd.has(_rf) and typeof(pd[_rf]) == TYPE_ARRAY:
					var _rr: Array = pd[_rf]
					pd[_rf] = [WIDTH - float(_rr[0]) - float(_rr[2]), float(_rr[1]), float(_rr[2]), float(_rr[3])]
			if pd.has("slide_s"):
				pd["slide_s"] = float(pd.get("slide_s", 0.0)) * PERIOD_SCALE
			if pd.has("slide_speed_px_s"):
				pd["slide_speed_px_s"] = _d23_r1(float(pd.get("slide_speed_px_s", 0.0)) * 1.54)
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var _tr2: Dictionary = pd["trigger"]
				if _tr2.has("dir"):
					_tr2["dir"] = -int(_tr2.get("dir", -1))
		if str(pd.get("kind", "")) == "pulse_bar":
			if pd.has("bar") and typeof(pd["bar"]) == TYPE_ARRAY:
				var _br: Array = pd["bar"]
				pd["bar"] = [WIDTH - float(_br[0]) - float(_br[2]), float(_br[1]), float(_br[2]), float(_br[3])]
			if pd.has("teeth_phase_px"):
				var _pitch := float(pd.get("teeth_pitch_px", 16.0))
				pd["teeth_phase_px"] = int(round(fposmod(WIDTH - float(pd.get("teeth_phase_px", 0.0)), _pitch)))
			for f in ["period_s", "hi_s", "lo_s", "phase_s"]:
				if pd.has(f):
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		# Door 17 D17-4 (03 Dec 2026): the L081 thinning platform.
		# The rect mirrors via the generic x rule above;
		# thin_steps at_s are durations and scale x0.65 (the
		# platform thins away 35% faster in nightmare, the
		# standard timing rule); h values are heights and stay;
		# thin_trigger is an enum and stays. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "thinning":
			if pd.has("thin_steps") and typeof(pd["thin_steps"]) == TYPE_ARRAY:
				for st in (pd["thin_steps"] as Array):
					var std: Dictionary = st
					std["at_s"] = float(std.get("at_s", 0.0)) * PERIOD_SCALE
		# Door 18 D18-1 (03 Dec 2026): crates. The rect mirrors
		# via the generic x rule above. push_dir flips (both
		# unchanged); push_min_x / push_max_x mirror as a pair
		# (min' = WIDTH - max - w, max' = WIDTH - min - w).
		# fall_rest_y is a y and stays; fall_g is unscaled
		# (frozen 3110); crumble delay_s x0.65, rate_px_s
		# UNSCALED (fix round cycle 3 -- see the crumble block
		# below); timed_slide at_s x0.65, speed_px_s x(1/0.65),
		# dir flips, max_x mirrors as a LEFT EDGE (x' = WIDTH -
		# max_x - w: 904 -> 328, NOT a point mirror, which would
		# give 376). rise_cycle (rev. 3.4 D18-13/D18-17): all *_at_s /
		# *_s durations x0.65; slide_dx negates (-150 -> +150).
		# reset stays. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "crate":
			if pd.has("push_dir"):
				var pdir := str(pd.get("push_dir", ""))
				if pdir == "left":
					pd["push_dir"] = "right"
				elif pdir == "right":
					pd["push_dir"] = "left"
			if pd.has("push_min_x") and pd.has("push_max_x"):
				var w18 := float(pd.get("w", 0.0))
				var nmin := WIDTH - float(pd.get("push_max_x", 0.0)) - w18
				var nmax := WIDTH - float(pd.get("push_min_x", 0.0)) - w18
				pd["push_min_x"] = nmin
				pd["push_max_x"] = nmax
			if pd.has("crumble") and typeof(pd["crumble"]) == TYPE_DICTIONARY:
				var cr: Dictionary = pd["crumble"]
				if cr.has("trigger") and typeof(cr["trigger"]) == TYPE_DICTIONARY:
					var ct: Dictionary = cr["trigger"]
					if ct.has("delay_s"):
						ct["delay_s"] = float(ct.get("delay_s", 0.0)) * PERIOD_SCALE
				# Fix round cycle 3 (03 Dec 2026, L088 NM): the
				# crumble rate_px_s is NOT scaled in nightmare
				# (it used to be / PERIOD_SCALE, x1.54). The
				# rate is a COUNTDOWN (time until the platform
				# is gone), and the hero's crossing time is
				# UNSCALED (frozen run speed 243, frozen jump);
				# scaling the countdown x0.65 while the crossing
				# stays x1.0 breaks feasibility wherever the
				# normal-mode margin is under ~35%. L088's K5
				# crossing has a 0.8 s margin on a 3.0 s countdown
				# (27%): at x1.54 K5 crumble-falls (w 96,
				# support K6 [374,422]) 0.08 s before the hero
				# can reach the K5->P2 jump point (trace cycle 2
				# -- the route's minimum time is forced by the
				# push + two frozen jumps + the runs, and no
				# driver change can recover it). The delay stays
				# x0.65 (a short fuse; the 0.105 s difference is
				# immaterial to feasibility). Mirrored in
				# verification/f2/nightmare_transform.py.
			if pd.has("timed_slide") and typeof(pd["timed_slide"]) == TYPE_DICTIONARY:
				var ts: Dictionary = pd["timed_slide"]
				if ts.has("at_s"):
					ts["at_s"] = float(ts.get("at_s", 0.0)) * PERIOD_SCALE
				if ts.has("speed_px_s"):
					ts["speed_px_s"] = float(ts.get("speed_px_s", 0.0)) / PERIOD_SCALE
				if ts.has("dir"):
					ts["dir"] = "left" if str(ts.get("dir", "")) == "right" else "right"
				if ts.has("max_x"):
					ts["max_x"] = WIDTH - float(ts.get("max_x", 0.0)) - float(pd.get("w", 0.0))
			# Rev. 3.4 D18-17: rise_cycle -- all *_at_s / *_s
			# durations x0.65; slide_dx negates with the rect.
			if pd.has("rise_cycle") and typeof(pd["rise_cycle"]) == TYPE_DICTIONARY:
				var rc: Dictionary = pd["rise_cycle"]
				for f in ["rise_at_s", "rise_s", "slide_at_s", "slide_s", "sink_at_s", "sink_s", "reappear_at_s", "reappear_s"]:
					if rc.has(f):
						rc[f] = float(rc.get(f, 0.0)) * PERIOD_SCALE
				if rc.has("slide_dx"):
					rc["slide_dx"] = -float(rc.get("slide_dx", 0.0))
		# Door 18 D18-1 (03 Dec 2026): rise slabs (L089 only).
		# The rect mirrors via the generic x rule. stub_trigger.x
		# mirrors as a point (446->834, 690->590, 930->350);
		# expand_trigger.feet_y is a y and stays; expand_s /
		# sink_delay_s are durations x0.65; sink_rate is a speed
		# x(1/0.65); stub_w stays. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "rise_slab":
			if pd.has("stub_trigger") and typeof(pd["stub_trigger"]) == TYPE_DICTIONARY:
				var st2: Dictionary = pd["stub_trigger"]
				if st2.has("x"):
					st2["x"] = WIDTH - float(st2.get("x", 0.0))
			if pd.has("expand_s"):
				pd["expand_s"] = float(pd.get("expand_s", 0.0)) * PERIOD_SCALE
			if pd.has("sink_delay_s"):
				pd["sink_delay_s"] = float(pd.get("sink_delay_s", 0.0)) * PERIOD_SCALE
			if pd.has("sink_rate"):
				pd["sink_rate"] = float(pd.get("sink_rate", 0.0)) / PERIOD_SCALE
		# Door 18 D18-1 (03 Dec 2026): slide slabs (L087 only).
		# The rect mirrors via the generic x rule. at_s / out_s /
		# hold_s / back_s are durations x0.65; dx negates
		# (-50 -> +50). Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "slide_slab":
			if pd.has("at_s"):
				pd["at_s"] = float(pd.get("at_s", 0.0)) * PERIOD_SCALE
			if pd.has("dx"):
				pd["dx"] = -float(pd.get("dx", 0.0))
			for f in ["out_s", "hold_s", "back_s"]:
				if pd.has(f):
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		# Door 18 D18-DATA-9 (03 Dec 2026): pit bridge (L090
		# only). The rect mirrors via the generic x rule
		# ([896,578,60,48] -> [324,578,60,48]). trigger.x
		# mirrors as a point (850 -> 430 -- the mirrored hero
		# approaches the pit from the right); trigger.dir flips
		# (right -> left -- the NM floor run crosses leftward
		# in raw coordinates); trigger.feet_min_y is a y and
		# stays; trigger_delay_s is a trigger delay and stays
		# UNSCALED (header rule); rise_s is a duration x0.65
		# (0.15 -> 0.0975); down_top_y is a y and stays.
		# Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "rise_bridge":
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var tr2: Dictionary = pd["trigger"]
				if tr2.has("x"):
					tr2["x"] = WIDTH - float(tr2.get("x", 0.0))
				if tr2.has("dir"):
					tr2["dir"] = "left" if str(tr2.get("dir", "")) == "right" else "right"
			if pd.has("rise_s"):
				pd["rise_s"] = float(pd.get("rise_s", 0.0)) * PERIOD_SCALE
		# Door 19 D19-1 (04 Dec 2026): lifts. The rect mirrors
		# via the generic x rule above. [accel / v0 scaling
		# below is WITHDRAWN for lift[accel] by D19-NM-1, see
		# the note after this paragraph -- accel stays 301 /
		# 302, v0 stays 72.] accel x(1/0.65^2)
		# (301 -> 712, 302 -> 714 -- time compresses x0.65, so
		# an acceleration scales as 1/t^2); v0 is a speed
		# x(1/0.65) (72 -> 111); speed / speed2 are speeds
		# x(1/0.65) (294 -> 452, 300 -> 462, 147 -> 226, 42 ->
		# 65, 160 -> 246); top_y / pause_y are y values and
		# stay; pause_s is a duration x0.65 (0.20 -> 0.13);
		# trigger / profile / reset are enums and stay;
		# carries_door is a bool and stays; plateaus are y
		# values and stay; burst_gaps mirror per-pair,
		# preserving list order ([a,b] -> [WIDTH-b, WIDTH-a]:
		# [230,280] -> [1000,1050], [614,664] -> [616,666],
		# [998,1048] -> [232,282]). Mirrored in
		# verification/f2/nightmare_transform.py.
		# Door 19 fix round 1 (04 Dec 2026, D19-NM-1): the
		# accel / v0 scaling above is WITHDRAWN for
		# lift[accel] -- accel stays 301 / 302, v0 stays 72.
		# The uniform scaling makes the NM piston catch the
		# jumping hero and carry him into the ceiling mass
		# (trace-confirmed, IMPLEMENTATION.md D19-FIX3); the
		# hero's approach speed and airtime are unscaled in
		# NM, so the piston velocity at jump-off must stay at
		# normal values. Only L092 carries accel lifts, so
		# this carve-out is Door-19-scoped in effect.
		# (D19-FIX1 field: trigger_zone mirrors as a rect.)
		if str(pd.get("kind", "")) == "lift":
			if pd.has("trigger_zone") and typeof(pd["trigger_zone"]) == TYPE_ARRAY:
				var tz: Array = pd["trigger_zone"]
				if tz.size() == 4:
					pd["trigger_zone"] = [WIDTH - float(tz[2]), float(tz[1]), WIDTH - float(tz[0]), float(tz[3])]
			if pd.has("speed"):
				pd["speed"] = float(pd.get("speed", 0.0)) / PERIOD_SCALE
			if pd.has("speed2"):
				pd["speed2"] = float(pd.get("speed2", 0.0)) / PERIOD_SCALE
			if pd.has("pause_s"):
				pd["pause_s"] = float(pd.get("pause_s", 0.0)) * PERIOD_SCALE
			if pd.has("burst_gaps") and typeof(pd["burst_gaps"]) == TYPE_ARRAY:
				var bg: Array = pd["burst_gaps"]
				for gi in range(bg.size()):
					var pair: Array = bg[gi]
					if pair.size() == 2:
						bg[gi] = [WIDTH - float(pair[1]), WIDTH - float(pair[0])]
		# Door 19 D19-1 (04 Dec 2026): popups (L093 only). The
		# rect (swept rect) mirrors via the generic x rule.
		# rise_v / retract_v are speeds x(1/0.65) (511 -> 786,
		# 609 -> 937); hold_s is a duration x0.65 (0.315 ->
		# 0.205); rise_h is a height and stays; trigger.dist_px
		# is a distance and stays (the trigger_above_px
		# rationale); reset stays. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "popup":
			if pd.has("rise_v"):
				pd["rise_v"] = float(pd.get("rise_v", 0.0)) / PERIOD_SCALE
			if pd.has("retract_v"):
				pd["retract_v"] = float(pd.get("retract_v", 0.0)) / PERIOD_SCALE
			if pd.has("hold_s"):
				pd["hold_s"] = float(pd.get("hold_s", 0.0)) * PERIOD_SCALE
		# Door 21 D21 (06 Dec 2026): Soko kinds (L101-L105). The
		# rect mirrors via the generic x rule above. Speeds are
		# the spec section 7 nightmare values (x1.54, written
		# literally so the runtime matches the spec exactly --
		# /PERIOD_SCALE would give 184.6/923.1/461.5/46.2/138.5/
		# 246.2/230.8, within 0.5% but not the spec numbers).
		# The builder ships the normal speed fields on the
		# Soko platforms as data (fix round 1, Skeptic F6 --
		# DESIGN-SPEC rev. 5.2 S4), so the transform OVERWRITES
		# them here. restart_delay_s / rise_delay_s /
		# push_pause_s / holds are respawn- or
		# trigger-slaved dwells and stay UNSCALED (spec section
		# 7); transition_hub_y is a y and stays. The corridor
		# discs are the y480 ones (the pocket disc y576 is
		# static and gets no speed). Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "soko_disc":
			if float(pd.get("y", 0.0)) == 480.0:
				pd["speed"] = 184.8
		if str(pd.get("kind", "")) == "reveal_panel":
			pd["reveal_speed_px_s"] = 924.0
		if str(pd.get("kind", "")) == "climb_shaft":
			pd["climb_speed_px_s"] = 462.0
		if str(pd.get("kind", "")) == "soko_sweep":
			pd["rise_speed_px_s"] = 46.2
			pd["rise_speed2_px_s"] = 138.6
		if str(pd.get("kind", "")) == "soko_lift":
			pd["rise_speed_px_s"] = 246.4
			pd["push_burst_speed_px_s"] = 231.0
		# Door 23 D23 (10 Dec 2026): Bullets kinds (L111-L115). The
		# rect mirrors via the generic x rule above. spring_pad:
		# bar/stem mirror as rects (launch_vy_px_s UNSCALED,
		# DESIGN-SPEC section 5); dash_row: segments mirror as
		# intervals, then sort by x0 (the generator sorts);
		# proximity_gate: the nested "rect" array and vanish_cx
		# are PINNED UNMIRRORED (level_data.gd pins /
		# mirrored_d23.json -- the runtime mirrors vanish_cx
		# itself, 1280-930 = 350). Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "spring_pad":
			for _rk in ["bar", "stem"]:
				var _ra2: Array = pd.get(_rk, [])
				if _ra2.size() == 4:
					pd[_rk] = [WIDTH - float(_ra2[0]) - float(_ra2[2]), float(_ra2[1]), float(_ra2[2]), float(_ra2[3])]
		if str(pd.get("kind", "")) == "dash_row":
			if pd.has("segments") and typeof(pd["segments"]) == TYPE_ARRAY:
				var _msegs: Array = []
				for _sg in (pd["segments"] as Array):
					var _sgd: Dictionary = _sg
					_msegs.append({"x0": WIDTH - float(_sgd.get("x1", 0.0)), "x1": WIDTH - float(_sgd.get("x0", 0.0))})
				_msegs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("x0", 0.0)) < float(b.get("x0", 0.0)))
				pd["segments"] = _msegs
		# Door 22 D22 (09 Dec 2026): Bomb kinds (L106-L110). The
		# rect mirrors via the generic x rule above; the nested
		# bomb_bar "rect" array is NOT mirrored (it is pinned
		# unmirrored by _validate_d22_fields, D22-DATA-46 /
		# mirrored_d22.json). bomb_product: products[].cx and
		# no_product_cx mirror as points; top_y / stand stay.
		# bomb_bar: rise_t / split_t are durations x0.65
		# (round 1 dp); split_half_centres mirror as points;
		# rise_duration / explosion_* / split_trigger stay.
		# crumble_bar / ceiling_bar: pass through (leave /
		# shrink / linger / ceiling timer are UNSCALED, spec
		# section 5). Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "bomb_product":
			if pd.has("products") and typeof(pd["products"]) == TYPE_ARRAY:
				for _pr in (pd["products"] as Array):
					var _prd: Dictionary = _pr
					if _prd.has("cx"):
						_prd["cx"] = WIDTH - float(_prd.get("cx", 0.0))
			if pd.has("no_product_cx") and typeof(pd["no_product_cx"]) == TYPE_ARRAY:
				var _npc: Array = []
				for _v in (pd["no_product_cx"] as Array):
					_npc.append(WIDTH - float(_v))
				pd["no_product_cx"] = _npc
		if str(pd.get("kind", "")) == "bomb_bar":
			if pd.has("rise_t") and typeof(pd["rise_t"]) == TYPE_ARRAY:
				var _rt2: Array = []
				for _v2 in (pd["rise_t"] as Array):
					_rt2.append(_d22_r1(float(_v2) * PERIOD_SCALE))
				pd["rise_t"] = _rt2
			if pd.has("split_t") and typeof(pd["split_t"]) == TYPE_ARRAY:
				var _st2: Array = []
				for _v3 in (pd["split_t"] as Array):
					_st2.append(_d22_r1(float(_v3) * PERIOD_SCALE))
				pd["split_t"] = _st2
			if pd.has("split_half_centres") and typeof(pd["split_half_centres"]) == TYPE_ARRAY:
				var _shc: Array = []
				for _v4 in (pd["split_half_centres"] as Array):
					_shc.append(WIDTH - float(_v4))
				_shc.sort()
				pd["split_half_centres"] = _shc
		# Door 19 D19-1 (04 Dec 2026): rise_slide (L091 only).
		# The rect mirrors via the generic x rule. slide_v is
		# a speed x(1/0.65) (750 -> 1154); rise_h is a height
		# and stays; slide_dir flips (right -> left -- the NM
		# block slides left); trigger.x mirrors as a point
		# (790 -> 490); trigger.dir flips (left -> right);
		# trigger.feet_max is a y and stays; reset stays.
		# Door 19 fix round 1 (04 Dec 2026, D19-NM-2): rise_v
		# and hold_s are UNSCALED -- rise_v stays 156, hold_s
		# stays 0.35, so trigger->slide stays 0.991 s. The
		# uniform scaling shrinks it to 0.644 s while the
		# hero's approach + landing stays 0.544 s, leaving a
		# 1-frame margin before the slide shoves him off the
		# edge (IMPLEMENTATION.md D19-FIX2). Mirrored in
		# verification/f2/nightmare_transform.py.
		# Door 19 rev. 3.5 D19-12 (recheck fix round 1,
		# D19-NM-2 extension): the slow fill is pre-slide
		# timing, so fill_v (90) and fill_dwell_s (0.3) are
		# UNSCALED like rise_v / hold_s, and fill_h (90) is a
		# height and stays; fill_trigger mirrors as a point
		# (x 1024 -> 256) and its dir flips (left -> right);
		# fill_trigger.feet_max is a y and stays.
		if str(pd.get("kind", "")) == "rise_slide":
			if pd.has("slide_v"):
				pd["slide_v"] = float(pd.get("slide_v", 0.0)) / PERIOD_SCALE
			if pd.has("slide_dir"):
				pd["slide_dir"] = "left" if str(pd.get("slide_dir", "")) == "right" else "right"
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var trs: Dictionary = pd["trigger"]
				if trs.has("x"):
					trs["x"] = WIDTH - float(trs.get("x", 0.0))
				if trs.has("dir"):
					trs["dir"] = "left" if str(trs.get("dir", "")) == "right" else "right"
			if pd.has("fill_trigger") and typeof(pd["fill_trigger"]) == TYPE_DICTIONARY:
				var ftrs: Dictionary = pd["fill_trigger"]
				if ftrs.has("x"):
					ftrs["x"] = WIDTH - float(ftrs.get("x", 0.0))
				if ftrs.has("dir"):
					ftrs["dir"] = "left" if str(ftrs.get("dir", "")) == "right" else "right"
		# Door 19 D19-1 (04 Dec 2026): pit_fill (L091 only).
		# The rect mirrors via the generic x rule. pit_rect
		# mirrors as a rect ([806,530,146,80] -> [328,530,146,
		# 80]); fill_v / sink_v are speeds x(1/0.65) (150 ->
		# 231, 736 -> 1132); hold_s is a duration x0.65 (2.13
		# -> 1.38); fill_trigger.delay_s is a trigger delay and
		# stays UNSCALED (header rule); fill_trigger.feet_y is
		# a y and stays; retract_trigger.x mirrors as a point
		# (920 -> 360); retract_trigger.feet_max is a y and
		# stays; reset stays. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "pit_fill":
			if pd.has("pit_rect") and typeof(pd["pit_rect"]) == TYPE_ARRAY:
				var pr: Array = pd["pit_rect"]
				if pr.size() == 4:
					pd["pit_rect"] = [WIDTH - float(pr[0]) - float(pr[2]), float(pr[1]), float(pr[2]), float(pr[3])]
			if pd.has("fill_v"):
				pd["fill_v"] = float(pd.get("fill_v", 0.0)) / PERIOD_SCALE
			if pd.has("sink_v"):
				pd["sink_v"] = float(pd.get("sink_v", 0.0)) / PERIOD_SCALE
			if pd.has("hold_s"):
				pd["hold_s"] = float(pd.get("hold_s", 0.0)) * PERIOD_SCALE
			if pd.has("retract_trigger") and typeof(pd["retract_trigger"]) == TYPE_DICTIONARY:
				var rt: Dictionary = pd["retract_trigger"]
				if rt.has("x"):
					rt["x"] = WIDTH - float(rt.get("x", 0.0))
		# Door 20 D20-1 (05 Dec 2026): lever_slab (L096 only).
		# The rect mirrors via the generic x rule above
		# ([0,0,179,482] -> [1101,0,179,482]). pivot mirrors
		# as a point (12 -> 1268); omega_deg_s NEGATES (25.1
		# -> -25.1, the sweep runs the other way, -90 -> -198);
		# sweep_deg stays 108 (the runtime derives the end
		# direction from the pivot). rest_s / first_rest_s /
		# hold_s are UNSCALED -- the hero's run is unscaled in
		# nightmare, so the slab's timing must stay in sync
		# with it (the D19-NM-1 rationale: a scaled slab would
		# reach +18 deg before the hero arrives). Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "lever_slab":
			if pd.has("pivot") and typeof(pd["pivot"]) == TYPE_ARRAY:
				var pv: Array = pd["pivot"]
				if pv.size() == 2:
					pd["pivot"] = [WIDTH - float(pv[0]), float(pv[1])]
			if pd.has("omega_deg_s"):
				pd["omega_deg_s"] = -float(pd.get("omega_deg_s", 0.0))
		# Door 20 D20-1 (05 Dec 2026): lever_rotor (L097 only).
		# The rect mirrors via the generic x rule. pivot
		# mirrors as a point; omega_deg_s NEGATES (-11 -> 11,
		# 13 -> -13, 51 -> -51); delay_s / ramp_s are trigger
		# delays and stay UNSCALED (the header rule: trigger
		# delays are NOT scaled; the hero's ride is unscaled,
		# so the bar's speed must stay in sync with it).
		# Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "lever_rotor":
			if pd.has("pivot") and typeof(pd["pivot"]) == TYPE_ARRAY:
				var pv2: Array = pd["pivot"]
				if pv2.size() == 2:
					pd["pivot"] = [WIDTH - float(pv2[0]), float(pv2[1])]
			if pd.has("omega_deg_s"):
				pd["omega_deg_s"] = -float(pd.get("omega_deg_s", 0.0))
		# Door 20 D20-1 (05 Dec 2026): lever_square (L098 only).
		# The rects mirror via the generic x rule (square
		# [472,242,332,332] -> [476,242,332,332]; shelf
		# [1144,384,134,24] -> [2,384,134,24]; ramp AABB
		# [127,219,303,185] -> [850,219,303,185]). Square:
		# centre mirrors as a point (638 -> 642); the extrema
		# ANGLES negate (the times stay -- the rocking is the
		# hero's ride timing, unscaled); final_spin_deg_s
		# negates (-53 -> 53); delay_s / reset_speed_deg_s
		# stay. Shelf: extend_v / max_left stay (the runtime
		# derives the extend direction from the rest rect, so
		# no new field is needed). Ramp: from / to mirror as
		# points, trigger_cx mirrors as a point (150 -> 1130);
		# rotate_to_deg NEGATES (-30 -> +30, fix round 1 F-LA2);
		# rotate_speed_deg_s / retract_delay_s stay.
		# Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "lever_square":
			var part := str(pd.get("part", ""))
			if part == "square":
				if pd.has("centre") and typeof(pd["centre"]) == TYPE_ARRAY:
					var ct: Array = pd["centre"]
					if ct.size() == 2:
						pd["centre"] = [WIDTH - float(ct[0]), float(ct[1])]
				if pd.has("extrema") and typeof(pd["extrema"]) == TYPE_ARRAY:
					var ex: Array = pd["extrema"]
					var nex: Array = []
					for pair in ex:
						if typeof(pair) == TYPE_ARRAY and (pair as Array).size() == 2:
							nex.append([-float((pair as Array)[0]), float((pair as Array)[1])])
					pd["extrema"] = nex
				if pd.has("final_spin_deg_s"):
					pd["final_spin_deg_s"] = -float(pd.get("final_spin_deg_s", 0.0))
			elif part == "ramp":
				if pd.has("from") and typeof(pd["from"]) == TYPE_ARRAY:
					var rf: Array = pd["from"]
					if rf.size() == 2:
						pd["from"] = [WIDTH - float(rf[0]), float(rf[1])]
				if pd.has("to") and typeof(pd["to"]) == TYPE_ARRAY:
					var rt: Array = pd["to"]
					if rt.size() == 2:
						pd["to"] = [WIDTH - float(rt[0]), float(rt[1])]
				if pd.has("trigger_cx"):
					pd["trigger_cx"] = WIDTH - float(pd.get("trigger_cx", 0.0))
				if pd.has("rotate_to_deg"):
					pd["rotate_to_deg"] = -float(pd.get("rotate_to_deg", 0.0))
		# Door 20 D20-1 (05 Dec 2026): lever_bridge (L099 only).
		# The rect mirrors via the generic x rule
		# ([758,-48,48,288] -> [474,-48,48,288]). rest_cx /
		# slide_target_cx mirror as points (782 -> 498, 634 ->
		# 646); slide_v / pause_s / drop_s / hold_s /
		# hold_min_s / hero_bottom_min_s / retract_s stay
		# UNSCALED (the hero's crossing timing is unscaled);
		# drop_px is a height and stays; trigger.x mirrors as
		# a point (860 -> 420) and trigger.dir flips (left ->
		# right); tol_px stays; swept_rect mirrors as a rect.
		# Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "lever_bridge":
			if pd.has("rest_cx"):
				pd["rest_cx"] = WIDTH - float(pd.get("rest_cx", 0.0))
			if pd.has("slide_target_cx"):
				pd["slide_target_cx"] = WIDTH - float(pd.get("slide_target_cx", 0.0))
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var trb: Dictionary = pd["trigger"]
				if trb.has("x"):
					trb["x"] = WIDTH - float(trb.get("x", 0.0))
				if trb.has("dir"):
					trb["dir"] = "left" if str(trb.get("dir", "")) == "right" else "right"
			if pd.has("swept_rect") and typeof(pd["swept_rect"]) == TYPE_ARRAY:
				var srb: Array = pd["swept_rect"]
				if srb.size() == 4:
					pd["swept_rect"] = [WIDTH - float(srb[0]) - float(srb[2]), float(srb[1]), float(srb[2]), float(srb[3])]
		# Door 20 D20-1 (05 Dec 2026): lever_swing (L100 only).
		# The rects mirror via the generic x rule (bars
		# [0,534,276,30] -> [1004,534,276,30]; hubs entry
		# [616,242,44,44] -> [620,242,44,44]). hubs mirror as
		# points (x -> 1280 - x); rest_stack_rect mirrors as a
		# rect; tilt_max_deg / track_speed_max are magnitudes
		# and stay (the runtime derives the tilt direction from
		# the rest rect); delay_s stays. Mirrored in
		# verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "lever_swing":
			if pd.has("hubs") and typeof(pd["hubs"]) == TYPE_ARRAY:
				var hubs: Array = pd["hubs"]
				var nhubs: Array = []
				for hp in hubs:
					if typeof(hp) == TYPE_ARRAY and (hp as Array).size() == 2:
						nhubs.append([WIDTH - float((hp as Array)[0]), float((hp as Array)[1])])
				pd["hubs"] = nhubs
			if pd.has("rest_stack_rect") and typeof(pd["rest_stack_rect"]) == TYPE_ARRAY:
				var rsr: Array = pd["rest_stack_rect"]
				if rsr.size() == 4:
					pd["rest_stack_rect"] = [WIDTH - float(rsr[0]) - float(rsr[2]), float(rsr[1]), float(rsr[2]), float(rsr[3])]
		# Door 13 fix1 (01 Dec 2026): mirror the vanish_on_flip
		# trigger (a point, x' = WIDTH - x, kind flips ge<->le --
		# the hero approaches from the other side, same as the
		# proximity_slide trigger above). fade_delay_s / fade_s
		# are a trigger delay and a display fade: unscaled (the
		# header rule: trigger delays are NOT scaled). Mirrored in
		# verification/f2/nightmare_transform.py.
		if pd.has("vanish_on_flip"):
			var vf: Dictionary = pd["vanish_on_flip"]
			if vf.has("trigger"):
				var vtrg: Dictionary = vf["trigger"]
				vtrg["kind"] = "hero_cx_ge" if str(vtrg.get("kind", "")) == "hero_cx_le" else "hero_cx_le"
				vtrg["x"] = WIDTH - float(vtrg.get("x", 0.0))
		if pd.has("tab"):
			var tb: Dictionary = pd["tab"]
			for tf in ["full", "half"]:
				var tr: Array = tb.get(tf, [])
				if tr.size() == 4:
					tb[tf] = [WIDTH - float(tr[0]) - float(tr[2]),
						float(tr[1]), float(tr[2]), float(tr[3])]
		if str(pd.get("kind", "")) == "visual" \
				and str(pd.get("anim", "")) == "slide":
			pd["dx"] = -float(pd.get("dx", 0.0))
			# D7-D2 (pass 2): a clock-driven slide (L028 bridge)
			# stays in sync with C by scaling its clock with C's
			# period (x0.65); the extend/retract time (|dx| /
			# anim_rate) is unscaled, like every other display speed.
			# `phase` is NOT scaled here (same as dashed `phase`
			# below — pre-existing rule, untouched).
			if pd.has("slide_period"):
				for f in ["slide_period", "slide_phase", "slide_hold"]:
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		# C1 fix (Option-B §14): mirrored play runs left, so any
		# direction-sensitive platform sweeps/triggers right-to-left.
		# NEGATE the platform's own sweep_dir (do NOT force -1):
		# a shipped sweep_dir of -1 (L015, Door 3 stage E, user
		# decision D7-7(b)) must become +1 in mirrored play, or the
		# slide fires at spawn (mirrored spawn x156 <= mirrored
		# trigger 340). The slide dx negation above already handles
		# travel direction; this only flips the trigger direction.
		# Default +1 when absent (platform_node.gd default), so
		# collapsing / animated visuals without a shipped value
		# still get -1, exactly as before.
		if str(pd.get("kind", "")) == "collapsing" \
				or (str(pd.get("kind", "")) == "visual" \
				and str(pd.get("anim", "")) != ""):
			pd["sweep_dir"] = -float(pd.get("sweep_dir", 1.0))
		if str(pd.get("kind", "")) == "dashed":
			# Door 15 D15 (02 Dec 2026, fix round): a cycle-less
			# `dashed` (L075 frame ledges only) carries no period /
			# on_time -- guard with presence checks so the mirror
			# does not write period 0.0 / on_time 0.0 into it.
			# `frame_ledges` passes through unchanged (a bool; the
			# ledge rects derive from the mirrored gap rect).
			# Door 25 D25 (11 Dec 2026): the L125 dashed square's
			# period / on_time / first_on_time are UNSCALED in
			# nightmare (spec section 10(4) -- the square's timing
			# is respawn-anchored, not a periodic hazard to
			# compress; the runtime validator pins the exact
			# values in both forms). Scoped to platforms carrying
			# `first_on_time` (L125 only). Mirrored in
			# verification/f2/nightmare_transform.py.
			var _d25_dashed := pd.has("first_on_time")
			if pd.has("period") and not _d25_dashed:
				pd["period"] = float(pd.get("period", 0.0)) * PERIOD_SCALE
			if pd.has("on_time") and not _d25_dashed:
				pd["on_time"] = float(pd.get("on_time", 0.0)) * PERIOD_SCALE
			# D7-D2 (pass 2): the startup windows and the first-cycle
			# stretch are absolute times tied to the load, so they
			# scale with the period (x0.65) — the nightmare startup
			# is the 0.65x time-compression of the normal one.
			# `phase` is NOT scaled (pre-existing rule). Consequence,
			# recorded honestly: the unscaled phase leaves a <=0.5 s
			# all-off gap after startup_end in nightmare (D: steady
			# cell0 turns on at 9.98 s vs startup_end 9.49 s); the
			# crossing driver reads the live solid state, so it
			# waits the gap out — not a defect.
			for f in ["startup_on1", "startup_on2", "cycle0_on1", "cycle0_on2", "startup_end", "first_period", "first_on_bonus"]:
				if pd.has(f):
					pd[f] = float(pd.get(f, 0.0)) * PERIOD_SCALE
		elif str(pd.get("kind", "")) == "pillar_retract":
			# Door 15 D15 (02 Dec 2026, fix round): mirror the
			# retract trigger dict. trigger_x mirrors as a point
			# (x' = WIDTH - x), dir flips ("<=" <-> ">="); feet_max
			# / feet_y are y values and pass through unchanged;
			# feet_span mirrors as a window (x_min' = WIDTH - x_max,
			# x_max' = WIDTH - x_min); duration_s is UNSCALED (a
			# one-shot trigger-slaved motion, same family as trigger
			# delays -- scaling it x0.65 would make the mirrored
			# route unwinnable: the hero's speed is frozen but the
			# wave would rise 35% sooner); wave_master passes
			# through unchanged. The rect itself mirrors above
			# (x' = WIDTH - x - w). Mirrored in
			# verification/f2/nightmare_transform.py.
			if pd.has("pillar_retract") and typeof(pd["pillar_retract"]) == TYPE_DICTIONARY:
				var tr: Dictionary = pd["pillar_retract"]
				tr["trigger_x"] = WIDTH - float(tr.get("trigger_x", 0.0))
				var d15_dir := str(tr.get("dir", ""))
				if d15_dir == "<=":
					tr["dir"] = ">="
				elif d15_dir == ">=":
					tr["dir"] = "<="
				if tr.has("feet_span"):
					var fs: Array = tr["feet_span"]
					if fs.size() == 2:
						var nfsmin := WIDTH - float(fs[1])
						var nfsmax := WIDTH - float(fs[0])
						tr["feet_span"] = [nfsmin, nfsmax]
		elif str(pd.get("kind", "")) == "falling" or str(pd.get("kind", "")) == "tilting":
			pd["stand_time"] = float(pd.get("stand_time", 0.0)) * STAND_SCALE
			# Door 18 D18-1 (03 Dec 2026): the L086 P2 carries
			# sink_rate 30 (exemption D18-11); it scales x(1/0.65)
			# like every other sink speed (30 -> 46.15).
			# sink_stop_y is a y and stays. Scoped to L086: L018's
			# falling sink_rate 600 stays unscaled in nightmare,
			# as before (changing it would alter a closed door's
			# NM behaviour). Mirrored in
			# verification/f2/nightmare_transform.py.
			if str(lv.get("id", "")) == "L086" and pd.has("sink_rate"):
				pd["sink_rate"] = float(pd.get("sink_rate", 0.0)) / PERIOD_SCALE
		elif str(pd.get("kind", "")) == "moving":
			var new_period: float = float(pd.get("period", 0.0)) * PERIOD_SCALE
			# D7-D1 (Door 6, 28 Nov 2026): a one-way mover's four
			# durations MUST scale with its period, or the
			# rest_a+travel+rest_b+return == period invariant
			# (validated on the transformed dict by game.gd:197)
			# breaks and the nightmare level fails to load. The
			# scaled period is floored at the schema minimum
			# (TTLevelData.MOVING_MIN_PERIOD, 1.6 s): L027's 2.0 s
			# scales to 1.3 s, so its durations scale by the factor
			# the period actually took (1.6/2.0 = 0.8) and still sum
			# to it. Mirrored in verification/f2/nightmare_transform.py.
			if str(pd.get("move_mode", "")) == "oneway":
				var scale: float = PERIOD_SCALE
				if new_period < TTLevelData.MOVING_MIN_PERIOD:
					scale = TTLevelData.MOVING_MIN_PERIOD / float(pd.get("period", 0.0))
					new_period = TTLevelData.MOVING_MIN_PERIOD
				for f in ["rest_a", "travel", "rest_b", "return"]:
					pd[f] = float(pd.get(f, 0.0)) * scale
				# D7-D2 (pass 2): the first-cycle stretch scales with
				# the durations (same `scale` — the floored scale
				# when the period hit the 1.6 s floor, so the
				# first-cycle invariant survives the floor too).
				if pd.has("first_rest_a"):
					pd["first_rest_a"] = float(pd.get("first_rest_a", 0.0)) * scale
				if pd.has("first_period"):
					pd["first_period"] = float(pd.get("first_period", 0.0)) * scale
				# D14-NM-PULSE (Door 14, 01 Dec 2026, fix round
				# cycle 2): sink-on-board platforms sink FASTER in
				# nightmare — `sink_rate` is a speed (px/s), so it
				# scales INVERSELY (÷0.65, like conveyor_speed):
				# 150 -> 230.77 px/s. `sink_max` is a distance and
				# stays unscaled; `sink_group` is a string and
				# stays. Mirrored in
				# verification/f2/nightmare_transform.py.
				if pd.has("sink_rate"):
					pd["sink_rate"] = float(pd.get("sink_rate", 0.0)) / PERIOD_SCALE
				# D7-NM1 (Door 6, 28 Nov 2026): L030's elevator
				# (the level's only moving platform; dy != 0) needs
				# a longer bottom rest in nightmare than the 0.65x
				# scale gives. The hero must climb five 48 px steps
				# (~2.05 s, fixed by the jump physics) and then
				# board the elevator, which needs a sweet-spot run
				# plus a 0.235 s up-jump (~0.37 s after reaching
				# s5), so the boarding lands at ~2.43 s — past the
				# scaled rest_a of 2.08 s (3.2 x 0.65, recheck-fix
				# pass 1: rest_a 3.6 -> 3.2). The
				# real-runtime crossing probe proved it: 4/4
				# attempts die falling from s5/elevator, the
				# s5->elevator jump clipping the elevator's corner.
				# Floor rest_a at 2.6 s and trim rest_b by the same
				# amount so the durations still sum to the period
				# (4.81 s, synchronised with the steps). The top
				# rest (1.76 s) is still far longer than the ~0.5 s
				# the hero spends on it. Mirrored in
				# verification/f2/nightmare_transform.py.
				if str(lv.get("id", "")) == "L030" and float(pd.get("dy", 0.0)) != 0.0:
					var rest_a_min := 2.6
					if float(pd["rest_a"]) < rest_a_min:
						var extra: float = rest_a_min - float(pd["rest_a"])
						pd["rest_a"] = rest_a_min
						pd["rest_b"] = float(pd["rest_b"]) - extra
					# D7-D2: the same floor on the FIRST cycle's
					# rest — the hero boards on the first cycle, so
					# first_rest_a is the load-bearing rest, not the
					# steady one. The first-cycle rest_b' is derived
					# (first_period - first_rest_a - travel - return),
					# so raising first_rest_a shrinks it without
					# storing anything. (L030: scaled first_rest_a
					# is 2.99 s, already above the floor — this is
					# belt-and-braces, not load-bearing.)
					if pd.has("first_rest_a") and float(pd["first_rest_a"]) < rest_a_min:
						pd["first_rest_a"] = rest_a_min
			# D7-D2 (pass 2): conveyor mirror (L027). The loop
			# [lo,hi] mirrors as a left-edge interval: lo' =
			# WIDTH-hi-w, hi' = WIDTH-lo-w (span unchanged, 1200);
			# the direction negates; the reversal trigger mirrors as
			# a point (WIDTH-cx); the speed scales INVERSELY (x1/0.65)
			# so the loop time matches the scaled period (8.0 ->
			# 5.2); the start delay is a wall-clock load freeze and
			# stays unscaled (same rationale as trigger delays).
			# Mirrored in verification/f2/nightmare_transform.py.
			if str(pd.get("move_mode", "")) == "conveyor":
				var w: float = float(pd.get("w", 0.0))
				var lo: float = float(pd.get("conveyor_lo", 0.0))
				var hi: float = float(pd.get("conveyor_hi", 0.0))
				pd["conveyor_lo"] = WIDTH - hi - w
				pd["conveyor_hi"] = WIDTH - lo - w
				pd["conveyor_dir"] = -float(pd.get("conveyor_dir", -1.0))
				pd["conveyor_reverse_cx"] = WIDTH - float(pd.get("conveyor_reverse_cx", 0.0))
				pd["conveyor_speed"] = float(pd.get("conveyor_speed", 0.0)) / PERIOD_SCALE
			pd["period"] = new_period
		# Door 25 D25 (11 Dec 2026): the Updown Mission new
		# kinds. moving_gap (L123): gap_x0 mirrors as a left edge
		# (1280 - gap_x0 - gap_w) and speed negates x1.54 (84 ->
		# -129.4 via _d23_r1); the band rect mirrors via the
		# generic x rule above (self-mirroring). pit_segment
		# (L124): slide_dx negates; the trigger shaft_x mirrors
		# as an interval; slide_out_s / return_s are UNSCALED
		# (recovery times, not hazard speeds -- spec section 5
		# lists only geometric mirroring for the pit).
		# sliding_door (L124): trigger_x mirrors via the generic
		# point rule above; speed is UNSCALED (spec section 10(2)
		# -- the door slide stays 2.4 s); moved_rect mirrors as
		# a rect (self-mirroring: 622). popup_block (L125): the
		# trigger cx_min mirrors as a point; pop_h / hold_time /
		# sink_time / trigger_delay are UNSCALED (spec section 5:
		# L125 square/block timing unscaled). Right-wall solid
		# (L124): stop_x mirrors as a left edge (1280 - stop_x -
		# w) and speed scales x1.54 (120 -> 184.8 via _d23_r1);
		# trigger_x mirrors via the generic point rule;
		# trigger_delay is UNSCALED. teeth_edge flips on both
		# walls (the teeth face the other way in the mirror).
		# Mirrored in verification/f2/nightmare_transform.py.
		if str(pd.get("kind", "")) == "moving_gap":
			pd["gap_x0"] = WIDTH - float(pd.get("gap_x0", 0.0)) - float(pd.get("gap_w", 0.0))
			pd["speed"] = -_d23_r1(float(pd.get("speed", 0.0)) * 1.54)
		elif str(pd.get("kind", "")) == "pit_segment":
			pd["slide_dx"] = -float(pd.get("slide_dx", 0.0))
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var ptrg: Dictionary = pd["trigger"]
				if ptrg.has("shaft_x") and typeof(ptrg["shaft_x"]) == TYPE_ARRAY:
					var sx: Array = ptrg["shaft_x"]
					if sx.size() == 2:
						ptrg["shaft_x"] = [WIDTH - float(sx[1]), WIDTH - float(sx[0])]
		elif str(pd.get("kind", "")) == "sliding_door":
			if pd.has("moved_rect") and typeof(pd["moved_rect"]) == TYPE_ARRAY:
				var mr: Array = pd["moved_rect"]
				if mr.size() == 4:
					pd["moved_rect"] = [WIDTH - float(mr[0]) - float(mr[2]), float(mr[1]), float(mr[2]), float(mr[3])]
		elif str(pd.get("kind", "")) == "popup_block":
			if pd.has("trigger") and typeof(pd["trigger"]) == TYPE_DICTIONARY:
				var btrg: Dictionary = pd["trigger"]
				if btrg.has("cx_min"):
					btrg["cx_min"] = WIDTH - float(btrg.get("cx_min", 0.0))
		if str(pd.get("kind", "")) == "solid" and pd.has("stop_x"):
			pd["stop_x"] = WIDTH - float(pd.get("stop_x", 0.0)) - float(pd.get("w", 0.0))
			pd["speed"] = _d23_r1(float(pd.get("speed", 0.0)) * 1.54)
		if pd.has("teeth_edge"):
			pd["teeth_edge"] = "right" if str(pd.get("teeth_edge", "")) == "left" else "left"
	for h in lv.get("hazards", []):
		var hd: Dictionary = h
		var htype := str(hd.get("type", ""))
		if htype == "saw":
			hd["x"] = WIDTH - float(hd.get("x", 0.0))
			if hd.has("path"):
				var path: Dictionary = hd["path"]
				path["x2"] = WIDTH - float(path.get("x2", 0.0))
			if hd.has("swing"):
				var sw: Dictionary = hd["swing"]
				sw["pivot_x"] = WIDTH - float(sw.get("pivot_x", 0.0))
			# Door 11 D11 (30 Nov 2026): mirror the new saw x-fields
			# (points x' = WIDTH - x; the pop range flips; roll
			# from_x "trigger cx" is a string and stays; the growth
			# distance and the retract feet-y are magnitudes / y and
			# stay). The E2 spawn threshold mirrors as a point (the
			# runtime arms on a CROSSING, so the mirrored threshold
			# arms the same way moving left). Scaling is below.
			if hd.has("snap"):
				var sn: Dictionary = hd["snap"]
				var sa: Array = sn["a"]
				var sb: Array = sn["b"]
				sn["a"] = [WIDTH - float(sa[0]), float(sa[1])]
				sn["b"] = [WIDTH - float(sb[0]), float(sb[1])]
			if hd.has("roll"):
				var rl: Dictionary = hd["roll"]
				var rfx = rl.get("from_x", 0.0)
				if not (rfx is String):
					rl["from_x"] = WIDTH - float(rfx)
				rl["to_x"] = WIDTH - float(rl.get("to_x", 0.0))
			if hd.has("pop_trigger"):
				var pt: Dictionary = hd["pop_trigger"]
				var px0 := float(pt.get("x_min", 0.0))
				var px1 := float(pt.get("x_max", 0.0))
				pt["x_min"] = WIDTH - px1
				pt["x_max"] = WIDTH - px0
			if hd.has("shuttle_vanish"):
				var sh: Dictionary = hd["shuttle_vanish"]
				for leg in ["top", "bottom"]:
					var lg: Dictionary = sh[leg]
					var lf: Array = lg["from"]
					var lt: Array = lg["to"]
					lg["from"] = [WIDTH - float(lf[0]), float(lf[1])]
					lg["to"] = [WIDTH - float(lt[0]), float(lt[1])]
				var ssp: Array = sh["spawn"]
				sh["spawn"] = [WIDTH - float(ssp[0]), float(ssp[1])]
				var sst: Dictionary = sh["spawn_trigger"]
				sst["hero_cx_min"] = WIDTH - float(sst.get("hero_cx_min", 0.0))
		elif htype == "ball":
			# Door 17 D17-4 (03 Dec 2026): a ball's x is a CENTRE,
			# so it mirrors as a POINT (x' = WIDTH - x), NOT as a
			# rect left edge -- the generic else below would shift
			# it by 2r. trigger_cx mirrors as a point (the A
			# activation crossing; the runtime arms on a CROSSING,
			# so the mirrored threshold arms the same way moving
			# right). The D wall-reversal centres mirror as points
			# and SWAP (min' = WIDTH - max, max' = WIDTH - min).
			# Mirrored in verification/f2/nightmare_transform.py.
			hd["x"] = WIDTH - float(hd.get("x", 0.0))
			if hd.has("trigger_cx"):
				hd["trigger_cx"] = WIDTH - float(hd.get("trigger_cx", 0.0))
			if hd.has("wall_cx_min") and hd.has("wall_cx_max"):
				var nmin := WIDTH - float(hd.get("wall_cx_max", 0.0))
				var nmax := WIDTH - float(hd.get("wall_cx_min", 0.0))
				hd["wall_cx_min"] = nmin
				hd["wall_cx_max"] = nmax
		elif htype == "saw_column":
			# Door 18 D18-1 (03 Dec 2026): the column's x IS its
			# centre (x0), so it mirrors as a POINT (45 -> 1235),
			# NOT as a rect left edge (the generic else would give
			# 1083); x0 mirrors the same way (the validator
			# requires x == x0). The sweep direction flips: the
			# mirrored column starts at the right edge and sweeps
			# left (sweep_dir -1, set here -- the shipped data
			# carries no dir). y_centres / r stay; enter_at_s /
			# accel_at_s are durations x0.65; speed / speed2 are
			# speeds x(1/0.65). No despawn. Mirrored in
			# verification/f2/nightmare_transform.py.
			hd["x"] = WIDTH - float(hd.get("x", 0.0))
			if hd.has("x0"):
				hd["x0"] = WIDTH - float(hd.get("x0", 0.0))
			hd["sweep_dir"] = -1.0
			if hd.has("enter_at_s"):
				hd["enter_at_s"] = float(hd.get("enter_at_s", 0.0)) * PERIOD_SCALE
			if hd.has("accel_at_s"):
				hd["accel_at_s"] = float(hd.get("accel_at_s", 0.0)) * PERIOD_SCALE
			if hd.has("speed"):
				hd["speed"] = float(hd.get("speed", 0.0)) / PERIOD_SCALE
			if hd.has("speed2"):
				hd["speed2"] = float(hd.get("speed2", 0.0)) / PERIOD_SCALE
		elif htype == "square_saw":
			# Door 18 D18-1 (03 Dec 2026): the square saw's x/y
			# IS its centre, so it mirrors as a POINT (1119 ->
			# 161), NOT as a rect left edge (the generic else
			# would give 119). size stays; period / appear_at_s /
			# disappear_at_s are durations x0.65. Mirrored in
			# verification/f2/nightmare_transform.py.
			hd["x"] = WIDTH - float(hd.get("x", 0.0))
			if hd.has("period"):
				hd["period"] = float(hd.get("period", 0.0)) * PERIOD_SCALE
			if hd.has("appear_at_s"):
				hd["appear_at_s"] = float(hd.get("appear_at_s", 0.0)) * PERIOD_SCALE
			if hd.has("disappear_at_s"):
				hd["disappear_at_s"] = float(hd.get("disappear_at_s", 0.0)) * PERIOD_SCALE
		elif htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
			# Door 22 D22 (09 Dec 2026): Bomb hazards (L106-L110).
			# The nominal rect mirrors as a LEFT EDGE -- except
			# bomb_block, which has NO numeric rect (w/h are
			# [min, max] ranges, x=0): it passes through unchanged
			# (the generic else would float() the range lists and
			# crash). Speeds scale x1.54 as round(v*1.54*10)/10
			# (the D21 literal-value precedent -- /PERIOD_SCALE
			# would give 260.0 for 169, not the spec 260.3);
			# times scale x0.65 as round(v*0.65*10)/10. Mirrored
			# in verification/f2/nightmare_transform.py.
			if htype != "bomb_block":
				hd["x"] = WIDTH - float(hd.get("x", 0.0)) - float(hd.get("w", 0.0))
			if htype == "bomb_row":
				if hd.has("fall_speed_first"):
					hd["fall_speed_first"] = _d22_r1(float(hd.get("fall_speed_first", 0.0)) * 1.54)
				if hd.has("fall_speed_steady"):
					hd["fall_speed_steady"] = _d22_r1(float(hd.get("fall_speed_steady", 0.0)) * 1.54)
				if hd.has("wave_period") and hd.get("wave_period") != null:
					hd["wave_period"] = _d22_r1(float(hd.get("wave_period", 0.0)) * PERIOD_SCALE)
				if hd.has("cx") and typeof(hd["cx"]) == TYPE_ARRAY:
					var _mcx: Array = []
					for _c in (hd["cx"] as Array):
						_mcx.append(WIDTH - float(_c))
					_mcx.sort()
					hd["cx"] = _mcx
				if hd.has("waves") and typeof(hd["waves"]) == TYPE_ARRAY:
					var _mw: Array = []
					for _w in (hd["waves"] as Array):
						var _wd: Dictionary = _w
						var _ncx2: Array = []
						for _c2 in (_wd.get("cx", []) as Array):
							_ncx2.append(WIDTH - float(_c2))
						_ncx2.sort()
						_mw.append({"t": _d22_r1(float(_wd.get("t", 0.0)) * PERIOD_SCALE), "cx": _ncx2})
					hd["waves"] = _mw
				if hd.has("wave_start_t") and typeof(hd["wave_start_t"]) == TYPE_ARRAY:
					var _mwt: Array = []
					for _t in (hd["wave_start_t"] as Array):
						_mwt.append(_d22_r1(float(_t) * PERIOD_SCALE))
					hd["wave_start_t"] = _mwt
				if hd.has("spawn_cx_per_wave") and typeof(hd["spawn_cx_per_wave"]) == TYPE_ARRAY:
					var _msp: Array = []
					for _lst in (hd["spawn_cx_per_wave"] as Array):
						var _nl: Array = []
						for _c3 in (_lst as Array):
							_nl.append(WIDTH - float(_c3))
						_nl.sort()
						_msp.append(_nl)
					hd["spawn_cx_per_wave"] = _msp
				if hd.has("landing_cx_per_wave") and typeof(hd["landing_cx_per_wave"]) == TYPE_ARRAY:
					var _mlp: Array = []
					for _lst2 in (hd["landing_cx_per_wave"] as Array):
						var _nl2: Array = []
						for _c4 in (_lst2 as Array):
							_nl2.append(WIDTH - float(_c4))
						_nl2.sort()
						_mlp.append(_nl2)
					hd["landing_cx_per_wave"] = _mlp
				if hd.has("gaps_per_wave") and typeof(hd["gaps_per_wave"]) == TYPE_ARRAY:
					var _mg: Array = []
					for _gap in (hd["gaps_per_wave"] as Array):
						var _ga: Array = _gap
						# Intervals mirror IN PLACE (never sort
						# the list): [a, b] -> [WIDTH-b, WIDTH-a].
						_mg.append([WIDTH - float(_ga[1]), WIDTH - float(_ga[0])])
					hd["gaps_per_wave"] = _mg
				if hd.has("lower_cx") and typeof(hd["lower_cx"]) == TYPE_ARRAY:
					var _mlc: Array = []
					for _c5 in (hd["lower_cx"] as Array):
						_mlc.append(WIDTH - float(_c5))
					_mlc.sort()
					hd["lower_cx"] = _mlc
				if hd.has("upper_cx_pattern_x") and typeof(hd["upper_cx_pattern_x"]) == TYPE_ARRAY:
					var _mpx: Array = []
					for _c6 in (hd["upper_cx_pattern_x"] as Array):
						_mpx.append(WIDTH - float(_c6))
					_mpx.sort()
					hd["upper_cx_pattern_x"] = _mpx
				if hd.has("upper_cx_pattern_y") and typeof(hd["upper_cx_pattern_y"]) == TYPE_ARRAY:
					var _mpy: Array = []
					for _c7 in (hd["upper_cx_pattern_y"] as Array):
						_mpy.append(WIDTH - float(_c7))
					_mpy.sort()
					hd["upper_cx_pattern_y"] = _mpy
				if hd.has("upper_pattern_by_wave") and typeof(hd["upper_pattern_by_wave"]) == TYPE_DICTIONARY:
					var _upb: Dictionary = {}
					for _k in (hd["upper_pattern_by_wave"] as Dictionary).keys():
						var _nk := "%.1f" % (_d22_r1(float(str(_k)) * PERIOD_SCALE))
						_upb[_nk] = (hd["upper_pattern_by_wave"] as Dictionary)[_k]
					hd["upper_pattern_by_wave"] = _upb
				if hd.has("lower_start_t") and typeof(hd["lower_start_t"]) == TYPE_ARRAY:
					var _mlt: Array = []
					for _t2 in (hd["lower_start_t"] as Array):
						_mlt.append(_d22_r1(float(_t2) * PERIOD_SCALE))
					hd["lower_start_t"] = _mlt
				if hd.has("upper_start_t") and typeof(hd["upper_start_t"]) == TYPE_ARRAY:
					var _mut: Array = []
					for _t3 in (hd["upper_start_t"] as Array):
						_mut.append(_d22_r1(float(_t3) * PERIOD_SCALE))
					hd["upper_start_t"] = _mut
				if hd.has("finale_cascade_t"):
					hd["finale_cascade_t"] = _d22_r1(float(hd.get("finale_cascade_t", 0.0)) * PERIOD_SCALE)
				if hd.has("cascade_direction"):
					hd["cascade_direction"] = "right" if str(hd.get("cascade_direction", "")) == "left" else "left"
				if hd.has("drift_pair") and typeof(hd["drift_pair"]) == TYPE_DICTIONARY:
					var _dp: Dictionary = hd["drift_pair"]
					if _dp.has("spawn_cx") and typeof(_dp["spawn_cx"]) == TYPE_ARRAY:
						var _dsc: Array = []
						for _c8 in (_dp["spawn_cx"] as Array):
							_dsc.append(WIDTH - float(_c8))
						_dsc.sort()
						_dp["spawn_cx"] = _dsc
					if _dp.has("land_cx") and typeof(_dp["land_cx"]) == TYPE_ARRAY:
						var _dlc: Array = []
						for _c9 in (_dp["land_cx"] as Array):
							_dlc.append(WIDTH - float(_c9))
						_dlc.sort()
						_dp["land_cx"] = _dlc
					if _dp.has("drift_onset_s"):
						_dp["drift_onset_s"] = _d22_r1(float(_dp.get("drift_onset_s", 0.0)) * PERIOD_SCALE)
					if _dp.has("vx"):
						_dp["vx"] = _d22_r1(float(_dp.get("vx", 0.0)) * -1.54)
					if _dp.has("vy"):
						_dp["vy"] = _d22_r1(float(_dp.get("vy", 0.0)) * 1.54)
					if _dp.has("drift_duration"):
						_dp["drift_duration"] = _d22_r1(float(_dp.get("drift_duration", 0.0)) * PERIOD_SCALE)
					# drift_onset_cy UNCHANGED (x1.54 speed x x0.65
					# time cancel); drift waves pass through.
			elif htype == "bomb_single":
				if hd.has("events") and typeof(hd["events"]) == TYPE_ARRAY:
					var _mev: Array = []
					for _ev in (hd["events"] as Array):
						var _ed: Dictionary = _ev
						_mev.append({
							"t": _d22_r1(float(_ed.get("t", 0.0)) * PERIOD_SCALE),
							"cx": WIDTH - float(_ed.get("cx", 0.0)),
							"vy": _d22_r1(float(_ed.get("vy", 0.0)) * 1.54),
							"vx": _d22_r1(float(_ed.get("vx", 0.0)) * -1.54),
							"vx_runtime": _d22_r1(float(_ed.get("vx_runtime", _ed.get("vx", 0.0))) * -1.54),
							"lifetime": _d22_r1(float(_ed.get("lifetime", 0.0)) * PERIOD_SCALE),
						})
					hd["events"] = _mev
			elif htype == "bomb_roller":
				if hd.has("start_t"):
					hd["start_t"] = _d22_r1(float(hd.get("start_t", 0.0)) * PERIOD_SCALE)
				if hd.has("roll_start_t"):
					hd["roll_start_t"] = _d22_r1(float(hd.get("roll_start_t", 0.0)) * PERIOD_SCALE)
				if hd.has("end_t"):
					hd["end_t"] = _d22_r1(float(hd.get("end_t", 0.0)) * PERIOD_SCALE)
				if hd.has("start_cx"):
					hd["start_cx"] = WIDTH - float(hd.get("start_cx", 0.0))
				if hd.has("roll_start_cx"):
					hd["roll_start_cx"] = WIDTH - float(hd.get("roll_start_cx", 0.0))
				if hd.has("end_cx"):
					hd["end_cx"] = WIDTH - float(hd.get("end_cx", 0.0))
				if hd.has("speed"):
					hd["speed"] = _d22_r1(float(hd.get("speed", 0.0)) * 1.54)
				if hd.has("direction"):
					hd["direction"] = "right" if str(hd.get("direction", "")) == "left" else "left"
		elif htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
			# Door 23 D23 (10 Dec 2026): Bullets hazards (L111-L115).
			# The nominal rect mirrors as a LEFT EDGE. Speeds scale
			# x1.54 and times x0.65 via _d23_r1 (GDScript round(),
			# half away from zero -- the generator's floor(p+0.5)
			# for positive values; exact .5 products occur, e.g.
			# 9.0*0.65*10 = 58.5 -> 5.9). Directions flip;
			# spawn_cx / despawn_cx mirror as points; despawn
			# left_edge <-> right_edge. Mirrored in
			# verification/f2/nightmare_transform.py.
			hd["x"] = WIDTH - float(hd.get("x", 0.0)) - float(hd.get("w", 0.0))
			if hd.has("direction"):
				hd["direction"] = "right" if str(hd.get("direction", "")) == "left" else "left"
			if hd.has("speed_px_s"):
				hd["speed_px_s"] = _d23_r1(float(hd.get("speed_px_s", 0.0)) * 1.54)
			if hd.has("speed_px_s_fast"):
				hd["speed_px_s_fast"] = _d23_r1(float(hd.get("speed_px_s_fast", 0.0)) * 1.54)
			if hd.has("speed_px_s_slow"):
				hd["speed_px_s_slow"] = _d23_r1(float(hd.get("speed_px_s_slow", 0.0)) * 1.54)
			# Rev. 5 seeker fields (the rev. 4 speed_out /
			# vy_out / speed_return fields are DELETED): seeker
			# and muzzle speeds x1.54, muzzle duration x0.65.
			# 0.15*0.65 = 0.098 rounds to 0.1 by the D23
			# 1-decimal transform convention (muzzle travel
			# 477.4*0.1 = 47.7 px, still ~47 px). No vy_out
			# exists in rev. 5 (Skeptic F2 disappears by
			# construction).
			if hd.has("muzzle_speed_px_s"):
				hd["muzzle_speed_px_s"] = _d23_r1(float(hd.get("muzzle_speed_px_s", 0.0)) * 1.54)
			if hd.has("muzzle_duration_s"):
				hd["muzzle_duration_s"] = _d23_r1(float(hd.get("muzzle_duration_s", 0.0)) * PERIOD_SCALE)
			if hd.has("seeker_speed_px_s"):
				hd["seeker_speed_px_s"] = _d23_r1(float(hd.get("seeker_speed_px_s", 0.0)) * 1.54)
			if hd.has("cadence_s") and hd.get("cadence_s") != null:
				hd["cadence_s"] = _d23_r1(float(hd.get("cadence_s", 0.0)) * PERIOD_SCALE)
			if hd.has("first_shot_t"):
				hd["first_shot_t"] = _d23_r1(float(hd.get("first_shot_t", 0.0)) * PERIOD_SCALE)
			if hd.has("start_t"):
				hd["start_t"] = _d23_r1(float(hd.get("start_t", 0.0)) * PERIOD_SCALE)
			if hd.has("interval_s"):
				hd["interval_s"] = _d23_r1(float(hd.get("interval_s", 0.0)) * PERIOD_SCALE)
			if hd.has("active_from_t"):
				hd["active_from_t"] = _d23_r1(float(hd.get("active_from_t", 0.0)) * PERIOD_SCALE)
			if hd.has("spawn_cx") and typeof(hd["spawn_cx"]) in [TYPE_INT, TYPE_FLOAT]:
				hd["spawn_cx"] = WIDTH - float(hd.get("spawn_cx", 0.0))
			if hd.has("despawn_cx"):
				hd["despawn_cx"] = WIDTH - float(hd.get("despawn_cx", 0.0))
			if hd.has("despawn"):
				var _ds := str(hd.get("despawn", ""))
				if _ds == "left_edge":
					hd["despawn"] = "right_edge"
				elif _ds == "right_edge":
					hd["despawn"] = "left_edge"
			if hd.has("tab") and typeof(hd["tab"]) == TYPE_ARRAY:
				var _tb: Array = hd["tab"]
				if _tb.size() == 4:
					hd["tab"] = [WIDTH - float(_tb[0]) - float(_tb[2]), float(_tb[1]), float(_tb[2]), float(_tb[3])]
			if hd.has("spawn") and typeof(hd["spawn"]) == TYPE_DICTIONARY:
				var _sp: Dictionary = hd["spawn"]
				_sp["x"] = WIDTH - float(_sp.get("x", 0.0))
			if hd.has("shot_times") and typeof(hd["shot_times"]) == TYPE_ARRAY:
				var _sht: Array = []
				for _t in (hd["shot_times"] as Array):
					_sht.append(_d23_r1(float(_t) * PERIOD_SCALE))
				hd["shot_times"] = _sht
			if hd.has("volley_times") and typeof(hd["volley_times"]) == TYPE_ARRAY:
				var _vt: Array = []
				for _t2 in (hd["volley_times"] as Array):
					_vt.append(_d23_r1(float(_t2) * PERIOD_SCALE))
				hd["volley_times"] = _vt
			# Rev. 5 (Skeptic F3 fix): the L115 boomerang
			# spawn_times are UNSCALED in nightmare (trigger-
			# slaved, §5/§10) -- only non-boomerang spawn_times
			# lists (none in D23 today) scale x0.65.
			if str(hd.get("bullet_kind", "")) != "boomerang" and hd.has("spawn_times") and typeof(hd["spawn_times"]) == TYPE_ARRAY:
				var _spt: Array = []
				for _t3 in (hd["spawn_times"] as Array):
					_spt.append(_d23_r1(float(_t3) * PERIOD_SCALE))
				hd["spawn_times"] = _spt
			if hd.has("slow_rule"):
				hd["slow_rule"] = "hero_cx_le_380_at_fire"
			if hd.has("start_trigger"):
				hd["start_trigger"] = "unresolved \u2014 timer_or_hero_x_ge_734"
			if hd.has("origin"):
				hd["origin"] = "right_wall" if str(hd.get("origin", "")) == "left_wall" else "off_screen_right"
			if hd.has("telegraph") and typeof(hd["telegraph"]) == TYPE_DICTIONARY:
				var _tg: Dictionary = hd["telegraph"]
				var _tx0 := float(_tg.get("dash_x0", 0.0))
				var _tx1 := float(_tg.get("dash_x1", 0.0))
				_tg["dash_x0"] = WIDTH - _tx1
				_tg["dash_x1"] = WIDTH - _tx0
			if hd.has("lanes") and typeof(hd["lanes"]) == TYPE_ARRAY:
				for _ln in (hd["lanes"] as Array):
					var _lnd: Dictionary = _ln
					if str(_lnd.get("dir", "")) == "left":
						_lnd["dir"] = "right"
					elif str(_lnd.get("dir", "")) == "right":
						_lnd["dir"] = "left"
					if _lnd.get("spawn_cx", "") is String:
						pass
					elif _lnd.has("spawn_cx"):
						_lnd["spawn_cx"] = WIDTH - float(_lnd.get("spawn_cx", 0.0))
			if hd.has("vy_range_px_s") and typeof(hd["vy_range_px_s"]) == TYPE_ARRAY:
				var _vr: Array = hd["vy_range_px_s"]
				if _vr.size() == 2:
					hd["vy_range_px_s"] = [_d23_r1(float(_vr[0]) * 1.54), _d23_r1(float(_vr[1]) * 1.54)]
			if hd.has("spawn_x_range") and typeof(hd["spawn_x_range"]) == TYPE_ARRAY:
				var _sxr: Array = hd["spawn_x_range"]
				if _sxr.size() == 2:
					hd["spawn_x_range"] = [WIDTH - float(_sxr[1]), WIDTH - float(_sxr[0])]
		elif htype in ["descending_ceiling", "ceiling_band"]:
			# Door 24 D24 (10 Dec 2026): Jumping hazards (L119-L120).
			# The rect mirrors as a LEFT EDGE (the generic rule).
			# descending_ceiling: rate_px_s is a speed x1.54
			# (24 -> 37.0 via _d23_r1); trigger.cx mirrors as a
			# point (820 -> 460); drop_feet_y is a y and stays;
			# arming_lag_s is the spec range and stays; rest_y /
			# edge_serration_px / reset_on_death stay.
			# ceiling_band: blocks mirror as intervals, then sort
			# by x0. Mirrored in
			# verification/f2/nightmare_transform.py.
			hd["x"] = WIDTH - float(hd.get("x", 0.0)) - float(hd.get("w", 0.0))
			if htype == "descending_ceiling":
				if hd.has("rate_px_s"):
					hd["rate_px_s"] = _d23_r1(float(hd.get("rate_px_s", 0.0)) * 1.54)
				if hd.has("trigger") and typeof(hd["trigger"]) == TYPE_DICTIONARY:
					var _tr: Dictionary = hd["trigger"]
					if _tr.has("cx"):
						_tr["cx"] = WIDTH - float(_tr.get("cx", 0.0))
			if htype == "ceiling_band":
				if hd.has("blocks") and typeof(hd["blocks"]) == TYPE_ARRAY:
					var _mb: Array = []
					for _bl in (hd["blocks"] as Array):
						var _bl2: Array = _bl
						if _bl2.size() == 2:
							_mb.append([WIDTH - float(_bl2[1]), WIDTH - float(_bl2[0])])
					_mb.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
					hd["blocks"] = _mb
		else:
			hd["x"] = WIDTH - float(hd.get("x", 0.0)) - float(hd.get("w", 0.0))
		if htype == "spikes" and str(hd.get("dir", "up")) == "left":
			hd["dir"] = "right"
		elif htype == "spikes" and str(hd.get("dir", "up")) == "right":
			hd["dir"] = "left"
		# Door 26 D26 (11 Dec 2026): the Invert Mission new kinds.
		# fleeing_door (L126): each dwell rect mirrors as a rect
		# (order preserved: home stays dwells[0]); flee speeds
		# scale x1.54 via _d23_r1 (510 -> 785.4, 350 -> 539.0);
		# hidden_dwell_s is a trigger-slaved dwell, UNSCALED;
		# flee_trigger_dist_px is a distance, UNSCALED.
		# slot_door (L129/L130): each slot rect mirrors as a rect
		# (order preserved: the door steps the other way);
		# step_trigger edge flips (right <-> left); slide speed
		# scales x1.54 via _d23_r1 (533 -> 820.8, 320 -> 492.8).
		# warp_zone (L130): each exit mirrors as a point (x' =
		# 1280 - x, y unchanged; order preserved); trigger_y /
		# duration_s are a y / a trigger-slaved duration, UNSCALED.
		# spikes popup (L127/L128): periodic mode scales period_s
		# / on_time_s / phase_s x0.65 (3.75 -> 2.4375, 1.5 ->
		# 0.975, 1.9 -> 1.235); proximity mode is trigger-slaved,
		# UNSCALED (L127 retract ~2 s). Mirrored in
		# verification/f2/nightmare_transform.py.
		if htype == "fleeing_door":
			if hd.has("dwells") and typeof(hd["dwells"]) == TYPE_ARRAY:
				var _mdw: Array = []
				for _dw in (hd["dwells"] as Array):
					var _dwd: Dictionary = _dw
					_mdw.append({"x": WIDTH - float(_dwd.get("x", 0.0)) - float(_dwd.get("w", 0.0)), "y": float(_dwd.get("y", 0.0)), "w": float(_dwd.get("w", 0.0)), "h": float(_dwd.get("h", 0.0))})
				hd["dwells"] = _mdw
			if hd.has("flee_speed_out_px_s"):
				hd["flee_speed_out_px_s"] = _d23_r1(float(hd.get("flee_speed_out_px_s", 0.0)) * 1.54)
			if hd.has("flee_speed_in_px_s"):
				hd["flee_speed_in_px_s"] = _d23_r1(float(hd.get("flee_speed_in_px_s", 0.0)) * 1.54)
		elif htype == "slot_door":
			if hd.has("slots") and typeof(hd["slots"]) == TYPE_ARRAY:
				var _msl: Array = []
				for _sl in (hd["slots"] as Array):
					var _sld: Dictionary = _sl
					_msl.append({"x": WIDTH - float(_sld.get("x", 0.0)) - float(_sld.get("w", 0.0)), "y": float(_sld.get("y", 0.0)), "w": float(_sld.get("w", 0.0)), "h": float(_sld.get("h", 0.0))})
				hd["slots"] = _msl
			if hd.has("step_trigger") and typeof(hd["step_trigger"]) == TYPE_DICTIONARY:
				var _stg: Dictionary = hd["step_trigger"]
				var _ed := str(_stg.get("edge", ""))
				if _ed == "right":
					_stg["edge"] = "left"
				elif _ed == "left":
					_stg["edge"] = "right"
			if hd.has("slide_speed_px_s"):
				hd["slide_speed_px_s"] = _d23_r1(float(hd.get("slide_speed_px_s", 0.0)) * 1.54)
		elif htype == "warp_zone":
			if hd.has("exits") and typeof(hd["exits"]) == TYPE_ARRAY:
				var _mex: Array = []
				for _ex in (hd["exits"] as Array):
					var _exd: Dictionary = _ex
					_mex.append({"x": WIDTH - float(_exd.get("x", 0.0)), "y": float(_exd.get("y", 0.0))})
				hd["exits"] = _mex
		if htype == "spikes" and hd.has("popup") and typeof(hd["popup"]) == TYPE_DICTIONARY:
			var _pop: Dictionary = hd["popup"]
			if str(_pop.get("mode", "")) == "periodic":
				if _pop.has("period_s"):
					_pop["period_s"] = float(_pop.get("period_s", 0.0)) * PERIOD_SCALE
				if _pop.has("on_time_s"):
					_pop["on_time_s"] = float(_pop.get("on_time_s", 0.0)) * PERIOD_SCALE
				if _pop.has("phase_s"):
					_pop["phase_s"] = float(_pop.get("phase_s", 0.0)) * PERIOD_SCALE
		# Door 27 D27 (12 Dec 2026): the Rhythm Mission new kinds.
		# rolling_saw (L131): speed_px_s scales x1.54 via _d23_r1
		# ([160, 116] -> [246.4, 178.6]); speed_change_lc scales
		# as an INTERVAL from the measured onset lc 20.15 (22.0 ->
		# 20.15 + (22.0 - 20.15) x 0.65 = 21.3525 -- the runtime
		# computes the change delay as speed_change_lc - 20.15,
		# so the NM change lands 1.2025 s after appearance);
		# dir flips (-1 -> +1); trigger cx mirrors as a point
		# (800 -> 480); band_y / arming_lag_s / centre_y /
		# diameter_px are a y / a trigger-slaved lag / a y / a
		# size, UNSCALED. rain_burst (L135): fall_speed_px_s /
		# sweep_speed_px_s scale x1.54 via _d23_r1 (116 -> 178.6,
		# 180 -> 277.2); sweep_dir flips (+1 -> -1); drop_w /
		# drop_h / drop_spacing_px / emission_s / burst_s /
		# burst_s_long / long_burst_lc / delay_s are sizes /
		# trigger-slaved durations / absolute level-clock times,
		# UNSCALED. Mirrored in
		# verification/f2/nightmare_transform.py.
		if htype == "rolling_saw":
			if hd.has("speed_px_s") and typeof(hd["speed_px_s"]) == TYPE_ARRAY:
				var _msp: Array = []
				for _sv in (hd["speed_px_s"] as Array):
					_msp.append(_d23_r1(float(_sv) * 1.54))
				hd["speed_px_s"] = _msp
			if hd.has("speed_change_lc"):
				hd["speed_change_lc"] = 20.15 + (float(hd.get("speed_change_lc", 22.0)) - 20.15) * PERIOD_SCALE
			if hd.has("dir"):
				hd["dir"] = -int(hd.get("dir", -1))
			if hd.has("trigger") and typeof(hd["trigger"]) == TYPE_DICTIONARY:
				var _tr3: Dictionary = hd["trigger"]
				if _tr3.has("cx"):
					_tr3["cx"] = WIDTH - float(_tr3.get("cx", 0.0))
		elif htype == "rain_burst":
			if hd.has("fall_speed_px_s"):
				hd["fall_speed_px_s"] = _d23_r1(float(hd.get("fall_speed_px_s", 0.0)) * 1.54)
			if hd.has("sweep_speed_px_s"):
				hd["sweep_speed_px_s"] = _d23_r1(float(hd.get("sweep_speed_px_s", 0.0)) * 1.54)
			if hd.has("sweep_dir"):
				hd["sweep_dir"] = -int(hd.get("sweep_dir", 1))
		if hd.has("trigger_x"):
			hd["trigger_x"] = WIDTH - float(hd.get("trigger_x", 0.0))
		# Door 7 D7-8 (28 Nov 2026): mirror retract_trigger_x as a
		# point, like trigger_x / drop_trigger_x.
		if hd.has("retract_trigger_x"):
			hd["retract_trigger_x"] = WIDTH - float(hd.get("retract_trigger_x", 0.0))
		# Door 12 D12 (01 Dec 2026): scale the pop_blocks_s windows
		# (stage-clock times x0.65, the standard nightmare rule).
		if hd.has("pop_blocks_s"):
			var pbs: Array = []
			for w in (hd["pop_blocks_s"] as Array):
				var win: Array = w
				pbs.append([float(win[0]) * PERIOD_SCALE,
					float(win[1]) * PERIOD_SCALE])
			hd["pop_blocks_s"] = pbs
		if hd.has("drop_trigger_x"):
			hd["drop_trigger_x"] = WIDTH - float(hd.get("drop_trigger_x", 0.0))
		# Door 15 D15-2/D15-3 (02 Dec 2026): mirror the new
		# `exit_bottom` field. Window form: the x-window mirrors
		# as a window (x_min' = WIDTH - x_max, x_max' = WIDTH -
		# x_min -- the L071 window [480,800] is self-mirroring);
		# wrap-count form: the count passes through unchanged
		# (counts do not mirror); delay_s is a trigger delay and
		# is NOT scaled (the header rule). Mirrored in
		# verification/f2/nightmare_transform.py.
		if hd.has("exit_bottom") and typeof(hd["exit_bottom"]) == TYPE_DICTIONARY:
			var eb: Dictionary = hd["exit_bottom"]
			if eb.has("x_min") and eb.has("x_max"):
				var nxmin := WIDTH - float(eb.get("x_max", 0.0))
				var nxmax := WIDTH - float(eb.get("x_min", 0.0))
				eb["x_min"] = nxmin
				eb["x_max"] = nxmax
		# Door 15 recheck fix round 1 (G-1): mirror `saw_shift`.
		# x_max mirrors as a point (the exit-cx threshold: the
		# mirrored hero exits left of the mirrored disc-4 centre
		# 1280-452=828); the shift direction flips (right in
		# normal play, left in the mirror); duration_s passes
		# through (a time, unscaled). Cycle 2 (self-verification
		# catch): the threshold is ONE-SIDED, so its sense flips
		# too -- normal "exit left of 452" reflects to "exit
		# right of 828" (dir "left" -> "right"). Without the flip
		# the NM row shifted after the FIRST fall (every early
		# exit is < 828) instead of at the mirrored 340-column
		# exit -- winnable by luck, but not the true reflection.
		# Precedent: P1 (cx <= 80 -> cx >= 1200) and the
		# approach_trigger dir flip. Mirrored in
		# verification/f2/nightmare_transform.py.
		if hd.has("saw_shift") and typeof(hd["saw_shift"]) == TYPE_DICTIONARY:
			var ss: Dictionary = hd["saw_shift"]
			ss["x_max"] = WIDTH - float(ss.get("x_max", 0.0))
			ss["shift_px"] = -float(ss.get("shift_px", 0.0))
			var sdir := str(ss.get("dir", "left"))
			ss["dir"] = "right" if sdir == "left" else "left"
		# Door 15 D15 (02 Dec 2026, fix round): mirror the new
		# `floor_wave` / `approach_trigger` / `stand_trigger`
		# fields. floor_wave delay_s/duration_s are UNSCALED
		# (one-shot trigger-slaved cascade, same family as trigger
		# delays -- D15-FIX-2); the hazard rect itself mirrors
		# above, and the wave order reverses right-to-left because
		# the delays travel with their rects. approach_trigger x
		# mirrors as a point and dir flips (right <-> left); the
		# feet band passes through. stand_trigger x_min/x_max
		# mirror as a window; feet_y and dwell_s pass through
		# (dwell is a hero-stand time, not a period). Mirrored in
		# verification/f2/nightmare_transform.py.
		# Door 15 recheck fix round 2 (D-L075-3): `lethal_ramp_s`
		# passes through unchanged -- a trigger-slaved duration,
		# NOT a period (same family as delay_s / dwell_s).
		# Mirrored in verification/f2/nightmare_transform.py.
		if hd.has("approach_trigger") and typeof(hd["approach_trigger"]) == TYPE_DICTIONARY:
			var at: Dictionary = hd["approach_trigger"]
			at["x"] = WIDTH - float(at.get("x", 0.0))
			var at_dir := str(at.get("dir", ""))
			if at_dir == "right":
				at["dir"] = "left"
			elif at_dir == "left":
				at["dir"] = "right"
		if hd.has("stand_trigger") and typeof(hd["stand_trigger"]) == TYPE_DICTIONARY:
			var st: Dictionary = hd["stand_trigger"]
			var nstmin := WIDTH - float(st.get("x_max", 0.0))
			var nstmax := WIDTH - float(st.get("x_min", 0.0))
			st["x_min"] = nstmin
			st["x_max"] = nstmax
		# Door 17 D17-4 (03 Dec 2026): the L084 spike spawn delay
		# (3.3 s) scales x0.65 in nightmare (DESIGN-SPEC rev. 3.1
		# §5 -- an explicit carve-out of the header rule that
		# trigger delays are NOT scaled). Scoped to L084 spikes:
		# the only other spawn_delay_s in the file is the L055
		# saw's (2.4 s), which stays unscaled per D11-NM-2.
		# Mirrored in verification/f2/nightmare_transform.py.
		if htype == "spikes" and str(lv.get("id", "")) == "L084" and hd.has("spawn_delay_s"):
			hd["spawn_delay_s"] = float(hd.get("spawn_delay_s", 0.0)) * PERIOD_SCALE
		if htype == "spikes" and hd.has("period"):
			hd["period"] = float(hd.get("period", 0.0)) * POPUP_SCALE
			hd["on_time"] = float(hd.get("on_time", 0.0)) * POPUP_SCALE
		elif htype == "saw":
			if hd.has("path"):
				hd["period"] = float(hd.get("period", 0.0)) * PERIOD_SCALE
			if hd.has("swing"):
				var sw2: Dictionary = hd["swing"]
				sw2["period"] = float(sw2.get("period", 0.0)) * PERIOD_SCALE
			# Door 11 D11 (30 Nov 2026): scale the new saw timings.
			# Periods x0.65, speeds x(1/0.65) (exact, ~1.54),
			# radius_keys times x0.65, snap dwell/switch x0.65,
			# roll late_after_s x0.65, handover_frames 11->7
			# (D11-NM-1: round(11*0.65)=7). The E2 spawn delay and
			# the D retract delays are trigger delays and stay
			# unscaled (D11-NM-2, same rule as trigger delays);
			# growth/shrink/pop triggers are positions and stay.
			# Mirrors verification/f2/nightmare_transform.py -- the
			# two must never drift.
			var speed_scale := 1.0 / PERIOD_SCALE
			if hd.has("speed_out"):
				hd["speed_out"] = float(hd.get("speed_out", 0.0)) * speed_scale
			if hd.has("speed_back"):
				hd["speed_back"] = float(hd.get("speed_back", 0.0)) * speed_scale
			for key in ["radius_keys", "radius_keys_opening", "radius_keys_crossing"]:
				if hd.has(key):
					for k in (hd[key] as Array):
						var kd: Dictionary = k
						kd["t"] = float(kd.get("t", 0.0)) * PERIOD_SCALE
			if hd.has("roll"):
				var rl2: Dictionary = hd["roll"]
				rl2["speed"] = float(rl2.get("speed", 0.0)) * speed_scale
				if rl2.has("speed_late"):
					rl2["speed_late"] = float(rl2.get("speed_late", 0.0)) * speed_scale
				if rl2.has("late_after_s"):
					rl2["late_after_s"] = float(rl2.get("late_after_s", 0.0)) * PERIOD_SCALE
				# D14-NM-PULSE (Door 14, 01 Dec 2026, fix round
				# cycle 2): roll re-entry delay scales with the
				# period (x0.65): L068 10.3 -> 6.695 s.
				if rl2.has("reentry_s"):
					rl2["reentry_s"] = float(rl2.get("reentry_s", 0.0)) * PERIOD_SCALE
			# D14-NM-PULSE (Door 14, 01 Dec 2026, fix round
			# cycle 2): burst saws (L067) — `period` and `on`
			# scale with the period (x0.65): 10.68 -> 6.942 s,
			# 1.5 -> 0.975 s. `phase` is a phase offset and stays
			# unscaled (same rule as dashed `phase`).
			if hd.has("burst"):
				var bu: Dictionary = hd["burst"]
				bu["period"] = float(bu.get("period", 0.0)) * PERIOD_SCALE
				bu["on"] = float(bu.get("on", 0.0)) * PERIOD_SCALE
			# D14-NM-PULSE (Door 14, 01 Dec 2026, fix round
			# cycle 2): D-disc pulse (L069) — frame counts scale
			# with the period (x0.65) EXCEPT `hold_min_fr`, which
			# stays unscaled (the min plateau is the safe window
			# and must not shrink). Frame counts are integers, so
			# they round to nearest (D14-NM-PULSE-ROUND: round
			# half away from zero, matching GDScript round() and
			# the handover_frames precedent): grow 60->39,
			# hold_max 330->215 (214.5 rounds up), shrink 15->10,
			# decay 135->88, hold_small 165->107. `r_max`/`r_min`
			# are radii (magnitudes) and stay; `lethal_r` stays.
			if hd.has("pulse"):
				var pu: Dictionary = hd["pulse"]
				for fr in ["grow_fr", "hold_max_fr", "shrink_fr", "decay_fr", "hold_small_fr"]:
					if pu.has(fr):
						pu[fr] = maxi(1, int(round(float(pu.get(fr, 0)) * PERIOD_SCALE)))
			if hd.has("snap"):
				var sn2: Dictionary = hd["snap"]
				sn2["dwell"] = float(sn2.get("dwell", 0.0)) * PERIOD_SCALE
				sn2["switch"] = float(sn2.get("switch", 0.0)) * PERIOD_SCALE
			if hd.has("shuttle_vanish"):
				var sh2: Dictionary = hd["shuttle_vanish"]
				for leg2 in ["top", "bottom"]:
					var lg2: Dictionary = sh2[leg2]
					lg2["speed"] = float(lg2.get("speed", 0.0)) * speed_scale
				sh2["handover_frames"] = maxi(1, int(round(float(sh2.get("handover_frames", 11)) * PERIOD_SCALE)))
		elif htype == "hanging_pillar":
			if hd.has("period"):
				hd["period"] = float(hd.get("period", 0.0)) * PILLAR_PERIOD_SCALE
			if hd.has("drop_speed"):
				hd["drop_speed"] = float(hd.get("drop_speed", 0.0)) * DROP_SPEED_SCALE
		# Door 16 D16-10 (02 Dec 2026): Palace Final hazards.
		# teeth_wave: trigger_x mirrors via the generic point rule
		# above (line ~431); sweep_speed_px_s is a speed, so it
		# scales x(1/0.65) (the wave sweeps faster in nightmare);
		# cooldown_s / retract_s / hold_s (rev. 4.5) are durations
		# and scale x0.65. The sweep DIRECTION is not data: the
		# from the (mirrored) door position -- door right of the
		# wave span => sweep right, door left => sweep left -- so
		# the mirrored wave sweeps right->left by construction.
		# spiral_trap: trigger_x mirrors via the generic point
		# rule; materialise_s is a duration and scales x0.65.
		# The L079 saws need nothing new: they are path saws, so
		# the generic saw branch above scales their period x0.65
		# (the nightmare speed rule, spec section 5).
		# Mirrored in verification/f2/nightmare_transform.py.
		elif htype == "teeth_wave":
			if hd.has("sweep_speed_px_s"):
				hd["sweep_speed_px_s"] = float(hd.get("sweep_speed_px_s", 0.0)) / PERIOD_SCALE
			if hd.has("cooldown_s"):
				hd["cooldown_s"] = float(hd.get("cooldown_s", 0.0)) * PERIOD_SCALE
			if hd.has("retract_s"):
				hd["retract_s"] = float(hd.get("retract_s", 0.0)) * PERIOD_SCALE
			if hd.has("hold_s"):
				hd["hold_s"] = float(hd.get("hold_s", 0.0)) * PERIOD_SCALE
		elif htype == "spiral_trap":
			if hd.has("materialise_s"):
				hd["materialise_s"] = float(hd.get("materialise_s", 0.0)) * PERIOD_SCALE
		elif htype == "ball":
			# Door 17 D17-4 (03 Dec 2026): the ball laws in
			# nightmare (DESIGN-SPEC rev. 3.1 §5). Periods and all
			# durations x0.65; speeds x(1/0.65); accelerations g
			# x(1/0.65^2) ~ x2.37; anchors at_s x0.65 (absolute
			# load-tied times; only fractional phase offsets stay
			# unscaled); A tracking unscaled (the ball follows the
			# hero cx, which mirrors by construction). y values
			# (apex_y / trough_y / centre_y_up / centre_y_down /
			# amplitude / from_y / first_apex_y / first_trough_y)
			# and radii stay. The B waveform parts sum to the
			# period, so scaling each x0.65 keeps the sum equal to
			# the scaled period. Mirrored in
			# verification/f2/nightmare_transform.py.
			if hd.has("period"):
				hd["period"] = float(hd.get("period", 0.0)) * PERIOD_SCALE
			if hd.has("rolling_period"):
				hd["rolling_period"] = float(hd.get("rolling_period", 0.0)) * PERIOD_SCALE
			if hd.has("g"):
				hd["g"] = float(hd.get("g", 0.0)) / (PERIOD_SCALE * PERIOD_SCALE)
			if hd.has("fall_g"):
				hd["fall_g"] = float(hd.get("fall_g", 0.0)) / (PERIOD_SCALE * PERIOD_SCALE)
			if hd.has("fall_vy0"):
				hd["fall_vy0"] = float(hd.get("fall_vy0", 0.0)) / PERIOD_SCALE
			if hd.has("fall_delay_s"):
				hd["fall_delay_s"] = float(hd.get("fall_delay_s", 0.0)) * PERIOD_SCALE
			if hd.has("anchor") and typeof(hd["anchor"]) == TYPE_DICTIONARY:
				var an: Dictionary = hd["anchor"]
				an["at_s"] = float(an.get("at_s", 0.0)) * PERIOD_SCALE
			if hd.has("entry") and typeof(hd["entry"]) == TYPE_DICTIONARY:
				var en: Dictionary = hd["entry"]
				var ek := str(en.get("kind", ""))
				if ek == "constant_speed":
					en["v"] = float(en.get("v", 0.0)) / PERIOD_SCALE
				elif ek == "hold_then_gravity":
					en["hold_until_s"] = float(en.get("hold_until_s", 0.0)) * PERIOD_SCALE
					en["first_trough_s"] = float(en.get("first_trough_s", 0.0)) * PERIOD_SCALE
				elif ek == "descend":
					en["speed"] = float(en.get("speed", 0.0)) / PERIOD_SCALE
					en["until_s"] = float(en.get("until_s", 0.0)) * PERIOD_SCALE
			if hd.has("waveform") and typeof(hd["waveform"]) == TYPE_DICTIONARY:
				var wf: Dictionary = hd["waveform"]
				for f in ["dwell_top", "plunge", "dwell_bottom", "return"]:
					if wf.has(f):
						wf[f] = float(wf.get(f, 0.0)) * PERIOD_SCALE
			if hd.has("vx"):
				hd["vx"] = float(hd.get("vx", 0.0)) / PERIOD_SCALE
			if hd.has("vx_ramp_s"):
				hd["vx_ramp_s"] = float(hd.get("vx_ramp_s", 0.0)) * PERIOD_SCALE
			if hd.has("vx_delay_s"):
				# F1 fix-round (DESIGN-SPEC rev. 3.3 §3 D, D17-D4):
				# the horizontal start delay is an absolute
				# load-tied time, so it scales x0.65 like
				# hold_until_s (§5): 0.70 -> 0.455. Mirror of the
				# existing vx_ramp_s scaling directly above
				# (0.0 stays 0.0 -- the step is preserved).
				hd["vx_delay_s"] = float(hd.get("vx_delay_s", 0.0)) * PERIOD_SCALE
			if hd.has("shrink_s"):
				hd["shrink_s"] = float(hd.get("shrink_s", 0.0)) * PERIOD_SCALE
			if hd.has("respawn_s"):
				hd["respawn_s"] = float(hd.get("respawn_s", 0.0)) * PERIOD_SCALE
	var spawn: Dictionary = lv.get("spawn", {})
	spawn["x"] = WIDTH - float(spawn.get("x", 0.0))
	var door: Dictionary = lv.get("door", {})
	door["x"] = WIDTH - float(door.get("x", 0.0))
	# Door 20 D20-1 (05 Dec 2026): mirror the L096 decoy door
	# (a point, x' = WIDTH - x). Mirrored in
	# verification/f2/nightmare_transform.py.
	if lv.has("decoy_door") and typeof(lv["decoy_door"]) == TYPE_DICTIONARY:
		var ddoor: Dictionary = lv["decoy_door"]
		ddoor["x"] = WIDTH - float(ddoor.get("x", 0.0))
	# Door 24 D24 (10 Dec 2026): variable_jump (L116-L120)
	# passes through UNCHANGED -- the jump law is
	# mode-invariant (hero run speed stays frozen 243 px/s;
	# g / vy0_tap / vy0_max are ballistics, not speeds).
	# Mirrored in verification/f2/nightmare_transform.py.
	# Door 12 D12 (01 Dec 2026): mirror + scale the level-level
	# flap / corridor_close / attempt_timers records. flap:
	# fly_speed x(1/0.65) (the nightmare speed rule), apex_interval
	# x0.65 (autopilot cadence only -- descriptive, never a runtime
	# rate limit); flap_velocity / flap_rise / run_speed are frozen
	# jump ballistics and stay. corridor_close: the band rects
	# mirror as rects (they duplicate the platform rects, already
	# mirrored above); the gap sizes and teeth stay; close_speed
	# x(1/0.65), open_dwell_s / close_s x0.65. attempt_timers:
	# at_s x0.65. Mirrored in verification/f2/nightmare_transform.py.
	if lv.has("flap") and typeof(lv["flap"]) == TYPE_DICTIONARY:
		var fl: Dictionary = lv["flap"]
		fl["fly_speed"] = float(fl.get("fly_speed", 0.0)) / PERIOD_SCALE
		fl["apex_interval"] = float(fl.get("apex_interval", 0.0)) * PERIOD_SCALE
	# Door 13 D13 (01 Dec 2026): mirror the level-level
	# gravity_flip record. rise_speed_px_s is a speed, so it
	# scales x(1/0.65) by the nightmare speed rule (the hero rises
	# faster in nightmare, as every other speed does); enabled
	# passes through. The frozen jump/gravity ballistics stay.
	# Mirrored in verification/f2/nightmare_transform.py.
	if lv.has("gravity_flip") and typeof(lv["gravity_flip"]) == TYPE_DICTIONARY:
		var gf: Dictionary = lv["gravity_flip"]
		gf["rise_speed_px_s"] = float(gf.get("rise_speed_px_s", 0.0)) / PERIOD_SCALE
	# Door 15 D15-2 (02 Dec 2026): mirror the level-level
	# door_slide record. dx REVERSES (the door slides left in
	# mirror); the x-window mirrors as a window (the L071 window
	# [480,800] is self-mirroring); delay_s is a trigger delay and
	# is NOT scaled (the header rule); duration_s scales x0.65
	# (D15-NM-1: the slide is a motion -- the nightmare speed rule
	# scales its speed x(1/0.65), so the duration scales x0.65,
	# the same rationale as slide_crossing's slide_speed; the spec
	# names only the dx reversal, the recheck adjudicates the
	# duration). Mirrored in
	# verification/f2/nightmare_transform.py.
	if lv.has("door_slide") and typeof(lv["door_slide"]) == TYPE_DICTIONARY:
		var ds: Dictionary = lv["door_slide"]
		ds["dx"] = -float(ds.get("dx", 0.0))
		if ds.has("x_min") and ds.has("x_max"):
			var dsnxmin := WIDTH - float(ds.get("x_max", 0.0))
			var dsnxmax := WIDTH - float(ds.get("x_min", 0.0))
			ds["x_min"] = dsnxmin
			ds["x_max"] = dsnxmax
		ds["duration_s"] = float(ds.get("duration_s", 0.0)) * PERIOD_SCALE
	# Door 21 D21 (06 Dec 2026): mirror the level-level
	# sliding_door field (L104). start_x mirrors as a LEFT EDGE
	# (670 -> 574, centre 688 -> 592); slide_speed_px_s is a
	# speed and scales x1.54 (15.0 -> 23.1, spec section 7);
	# slide_dir flips (+1 -> -1, the NM door slides left);
	# start_delay_s is a duration and scales x0.65 (5.2 -> 3.4,
	# spec section 7); reset_on_death / end_stop pass through.
	# The clamp centre (1030 normal / 250 NM) is NOT data: the
	# runtime derives it from slide_dir. maze_gate passes
	# through UNCHANGED (transition_s 0.4 is trigger-slaved,
	# spec section 7 line 1014). Mirrored in
	# verification/f2/nightmare_transform.py.
	if lv.has("sliding_door") and typeof(lv["sliding_door"]) == TYPE_DICTIONARY and (lv["sliding_door"] as Dictionary).has("start_x"):
		var sd21: Dictionary = lv["sliding_door"]
		sd21["start_x"] = WIDTH - float(sd21.get("start_x", 0.0)) - 36.0
		sd21["slide_speed_px_s"] = 23.1
		sd21["slide_dir"] = -float(sd21.get("slide_dir", 1.0))
		sd21["start_delay_s"] = 3.4
	# Door 22 D22 (09 Dec 2026): mirror the L110 sliding_door
	# field. rest/slid centres mirror as points (254 -> 1026,
	# 158 -> 1122); rest/slid whites + frames mirror as rects
	# ([x,y,w,h] -> [WIDTH-x-w, y, w, h]); slide_duration 0.6
	# and slide_speed 160 are UNSCALED (spec section 5);
	# slide_t is the mirrored last-bomb + 1.8 s per attempt
	# ([22.6, 43.1, 66.5] = events 4/8/13 NM t 20.8/41.3/64.7
	# + 1.8); slide_trigger / reset_on_death pass through.
	# Mirrored in verification/f2/nightmare_transform.py.
	if lv.has("sliding_door") and typeof(lv["sliding_door"]) == TYPE_DICTIONARY and not (lv["sliding_door"] as Dictionary).has("start_x"):
		var sd22: Dictionary = lv["sliding_door"]
		sd22["rest_centre_x"] = WIDTH - float(sd22.get("rest_centre_x", 0.0))
		sd22["slid_centre_x"] = WIDTH - float(sd22.get("slid_centre_x", 0.0))
		for _rf in ["rest_white", "slid_white", "frame_slid", "frame_rest"]:
			var _ra: Array = sd22.get(_rf, [])
			if _ra.size() == 4:
				sd22[_rf] = [WIDTH - float(_ra[0]) - float(_ra[2]), float(_ra[1]), float(_ra[2]), float(_ra[3])]
		sd22["slide_t"] = [22.6, 43.1, 66.5]
	# Door 23 D23 (10 Dec 2026): mirror the L113 mirror_state
	# field. initial A <-> B; gun_flip_times UNSCALED (the flips
	# are hero-triggered, DESIGN-SPEC section 5); door_flip_times
	# x0.65; gun_flip_trigger leftward/x646 -> rightward/x634;
	# arrangement_a <-> arrangement_b SWAPPED, with every rect
	# mirrored ([x,y,w,h] -> [WIDTH-x-w, y, w, h]) and every side
	# flipped (left <-> right). door_flip_trigger "unresolved"
	# passes through. Mirrored in
	# verification/f2/nightmare_transform.py.
	if lv.has("mirror_state") and typeof(lv["mirror_state"]) == TYPE_DICTIONARY:
		var ms: Dictionary = lv["mirror_state"]
		ms["initial"] = "B" if str(ms.get("initial", "A")) == "A" else "A"
		if ms.has("door_flip_times") and typeof(ms["door_flip_times"]) == TYPE_ARRAY:
			var _dft: Array = []
			for _t4 in (ms["door_flip_times"] as Array):
				_dft.append(_d23_r1(float(_t4) * PERIOD_SCALE))
			ms["door_flip_times"] = _dft
		ms["gun_flip_trigger"] = "hero_rightward_crossing_x634_bar3 + flip_on_death_blank_after_crossing"
		var _ma: Dictionary = ms.get("arrangement_a", {})
		var _mb: Dictionary = ms.get("arrangement_b", {})
		var _na: Dictionary = {}
		var _nb: Dictionary = {}
		for _k in ["gun_bar2", "gun_bar3", "gap_block", "door"]:
			var _ea: Dictionary = _ma.get(_k, {})
			var _eb: Dictionary = _mb.get(_k, {})
			var _ra3: Array = _ea.get("rect", [])
			var _rb3: Array = _eb.get("rect", [])
			if _ra3.size() == 4:
				_nb[_k] = {"side": "left" if str(_ea.get("side", "")) == "right" else "right", "rect": [WIDTH - float(_ra3[0]) - float(_ra3[2]), float(_ra3[1]), float(_ra3[2]), float(_ra3[3])]}
			if _rb3.size() == 4:
				_na[_k] = {"side": "left" if str(_eb.get("side", "")) == "right" else "right", "rect": [WIDTH - float(_rb3[0]) - float(_rb3[2]), float(_rb3[1]), float(_rb3[2]), float(_rb3[3])]}
		ms["arrangement_a"] = _na
		ms["arrangement_b"] = _nb
	# Door 16 D16-10 (02 Dec 2026): mirror the level-level
	# door_slide ARRAY form (L076/L077). Per step: the trigger
	# kind flips (hero_cx_ge <-> hero_cx_le -- the hero
	# approaches from the other side, the proximity_slide
	# precedent); trigger_x mirrors as a point; dx REVERSES
	# (null for wrap steps, negated otherwise -- the slide
	# direction reverses); speed_px_s is a speed and scales
	# x(1/0.65); settle_x mirrors as a LEFT EDGE (the door rect
	# is 32 wide: settle_x' = WIDTH - settle_x - 32 -- the
	# spec section 5 correction, cx 116 -> 1164, rect [1148,
	# 344, 32, 40]); slide_segment mirrors as a rect; opens_pit
	# / wrap pass through. Mirrored in
	# verification/f2/nightmare_transform.py.
	if lv.has("door_slide") and typeof(lv["door_slide"]) == TYPE_ARRAY:
		for step in (lv["door_slide"] as Array):
			var st: Dictionary = step
			var sk := str(st.get("trigger", ""))
			st["trigger"] = "hero_cx_le" if sk == "hero_cx_ge" else "hero_cx_ge"
			if st.has("trigger_x"):
				st["trigger_x"] = WIDTH - float(st.get("trigger_x", 0.0))
			if st.get("dx") != null:
				st["dx"] = -float(st.get("dx", 0.0))
			if st.has("speed_px_s"):
				st["speed_px_s"] = float(st.get("speed_px_s", 0.0)) / PERIOD_SCALE
			if st.get("settle_x") != null:
				st["settle_x"] = WIDTH - float(st.get("settle_x", 0.0)) - 32.0
			if st.has("slide_segment") and typeof(st["slide_segment"]) == TYPE_ARRAY:
				var sg: Array = st["slide_segment"]
				if sg.size() == 4:
					st["slide_segment"] = [WIDTH - float(sg[0]) - float(sg[2]),
						float(sg[1]), float(sg[2]), float(sg[3])]
	# Door 16 D16-10 (02 Dec 2026): mirror the remaining
	# level-level D16 fields (spec section 5 -- all rects mirror
	# by the formula, speeds x(1/0.65), periods x0.65).
	# pit (L076): x_range mirrors as an interval ([92,140] ->
	# [1140,1188] -- the spec's [1140,1186] derives from its
	# x94 measurement; the shipped data is [92,140], so the
	# formula gives 1188). y is a y and stays.
	# launch_zone (L078): x_range mirrors as an interval;
	# launch_rise_px is a distance and stays. vertical_wrap
	# (L079): passes through UNCHANGED (it is x-symmetric).
	# reveal (L079): onset_s / duration_s are times and scale
	# x0.65. underbar_hang (L079): x_range mirrors as an
	# interval. door_teleport (L080): rest mirrors as a rect
	# ([108,344,32,40] -> [1140,344,32,40]); rest_range_x
	# mirrors as an interval; teleport_trigger_cx mirrors as a
	# point; flee_speed_px_s is a speed and scales x(1/0.65);
	# flee_trigger_dist is a distance and stays. sweep (L080):
	# speed_px_s is a speed and scales x(1/0.65); trigger is a
	# string ("teleport+4.7s", a trigger delay) and is NOT
	# scaled. The sweep's start side is NOT data: the runtime
	# derives it from the (mirrored) rest position -- rest left
	# of the floor => sweep from the right, rest right =>
	# sweep from the left -- so the mirrored sweep sweeps
	# right->left by construction. jump_velocity is a frozen
	# jump ballistic and stays (the flap precedent). Mirrored
	# in verification/f2/nightmare_transform.py.
	if lv.has("pit") and typeof(lv["pit"]) == TYPE_DICTIONARY:
		var pt: Dictionary = lv["pit"]
		if pt.has("x_range") and typeof(pt["x_range"]) == TYPE_ARRAY:
			var pr: Array = pt["x_range"]
			if pr.size() == 2:
				pt["x_range"] = [WIDTH - float(pr[1]), WIDTH - float(pr[0])]
	if lv.has("launch_zone") and typeof(lv["launch_zone"]) == TYPE_DICTIONARY:
		var lz: Dictionary = lv["launch_zone"]
		if lz.has("x_range") and typeof(lz["x_range"]) == TYPE_ARRAY:
			var lr: Array = lz["x_range"]
			if lr.size() == 2:
				lz["x_range"] = [WIDTH - float(lr[1]), WIDTH - float(lr[0])]
	if lv.has("reveal") and typeof(lv["reveal"]) == TYPE_DICTIONARY:
		var rv: Dictionary = lv["reveal"]
		if rv.has("onset_s"):
			rv["onset_s"] = float(rv.get("onset_s", 0.0)) * PERIOD_SCALE
		if rv.has("duration_s"):
			rv["duration_s"] = float(rv.get("duration_s", 0.0)) * PERIOD_SCALE
	if lv.has("underbar_hang") and typeof(lv["underbar_hang"]) == TYPE_DICTIONARY:
		var uh: Dictionary = lv["underbar_hang"]
		if uh.has("x_range") and typeof(uh["x_range"]) == TYPE_ARRAY:
			var ur: Array = uh["x_range"]
			if ur.size() == 2:
				uh["x_range"] = [WIDTH - float(ur[1]), WIDTH - float(ur[0])]
	if lv.has("door_teleport") and typeof(lv["door_teleport"]) == TYPE_DICTIONARY:
		var dt: Dictionary = lv["door_teleport"]
		if dt.has("rest") and typeof(dt["rest"]) == TYPE_ARRAY:
			var dr: Array = dt["rest"]
			if dr.size() == 4:
				dt["rest"] = [WIDTH - float(dr[0]) - float(dr[2]),
					float(dr[1]), float(dr[2]), float(dr[3])]
		if dt.has("rest_range_x") and typeof(dt["rest_range_x"]) == TYPE_ARRAY:
			var rr: Array = dt["rest_range_x"]
			if rr.size() == 2:
				dt["rest_range_x"] = [WIDTH - float(rr[1]), WIDTH - float(rr[0])]
		if dt.has("teleport_trigger_cx"):
			dt["teleport_trigger_cx"] = WIDTH - float(dt.get("teleport_trigger_cx", 0.0))
		if dt.has("flee_speed_px_s"):
			dt["flee_speed_px_s"] = float(dt.get("flee_speed_px_s", 0.0)) / PERIOD_SCALE
	if lv.has("sweep") and typeof(lv["sweep"]) == TYPE_DICTIONARY:
		var sw: Dictionary = lv["sweep"]
		if sw.has("speed_px_s"):
			sw["speed_px_s"] = float(sw.get("speed_px_s", 0.0)) / PERIOD_SCALE
	if lv.has("corridor_close") and typeof(lv["corridor_close"]) == TYPE_DICTIONARY:
		var cc: Dictionary = lv["corridor_close"]
		for bf in ["ceiling_band", "floor_band"]:
			var b: Array = cc.get(bf, [])
			if b.size() == 4:
				cc[bf] = [WIDTH - float(b[0]) - float(b[2]),
					float(b[1]), float(b[2]), float(b[3])]
		cc["close_speed_px_s"] = float(cc.get("close_speed_px_s", 0.0)) / PERIOD_SCALE
		cc["open_dwell_s"] = float(cc.get("open_dwell_s", 0.0)) * PERIOD_SCALE
		cc["close_s"] = float(cc.get("close_s", 0.0)) * PERIOD_SCALE
	if lv.has("attempt_timers") and typeof(lv["attempt_timers"]) == TYPE_ARRAY:
		for t in (lv["attempt_timers"] as Array):
			var td: Dictionary = t
			td["at_s"] = float(td.get("at_s", 0.0)) * PERIOD_SCALE
	# Door 10 (30 Nov 2026): mirror the moving-door record -- every
	# x-coordinate mirrors (points cx' = WIDTH - cx; rects
	# x' = WIDTH - x - w; step_px negated; retract.from flipped
	# left<->right); proximity thresholds, speeds, times and the
	# spring trigger feet-y pass through unchanged (magnitudes /
	# times, same rationale as trigger delays). The runtime derives
	# slide directions from (target - current) sign and the
	# approach side from spawn vs door home, so mirrored behaviour
	# follows from mirrored data. Mirrored in
	# verification/f2/nightmare_transform.py.
	if lv.has("door_motion") and typeof(lv["door_motion"]) == TYPE_DICTIONARY:
		var dm: Dictionary = lv["door_motion"]
		var dmk := str(dm.get("kind", ""))
		if dmk == "flee":
			for a in (dm.get("attempts", []) as Array):
				for h in ((a as Dictionary).get("hops", []) as Array):
					(h as Dictionary)["to_cx"] = WIDTH - float((h as Dictionary).get("to_cx", 0.0))
			var ft: Dictionary = dm.get("final_teleport", {})
			ft["to_cx"] = WIDTH - float(ft.get("to_cx", 0.0))
		elif dmk == "train":
			for f in ["pre_placed_cx", "spawn_cx", "exit_door_cx"]:
				dm[f] = WIDTH - float(dm.get(f, 0.0))
			dm["step_px"] = -float(dm.get("step_px", 0.0))
		elif dmk == "slide":
			for w in (dm.get("waypoints", []) as Array):
				(w as Dictionary)["cx"] = WIDTH - float((w as Dictionary).get("cx", 0.0))
			if dm.has("resurface_cx"):
				dm["resurface_cx"] = WIDTH - float(dm.get("resurface_cx", 0.0))
		elif dmk == "rise":
			# Door 12 D12 (01 Dec 2026): the crossing trigger
			# mirrors as a point; rise_px is vertical and stays;
			# rise_speed x(1/0.65); reset stays.
			dm["trigger_cx"] = WIDTH - float(dm.get("trigger_cx", 0.0))
			dm["rise_speed_px_s"] = float(dm.get("rise_speed_px_s", 0.0)) / PERIOD_SCALE
		elif dmk == "slide_crossing":
			# Door 12 D12 (01 Dec 2026): the crossing trigger
			# mirrors as a point; slide_px is a magnitude and stays;
			# slide_speed x(1/0.65); the direction flips (a right
			# slide in normal play is a left slide mirrored).
			dm["trigger_cx"] = WIDTH - float(dm.get("trigger_cx", 0.0))
			dm["slide_speed_px_s"] = float(dm.get("slide_speed_px_s", 0.0)) / PERIOD_SCALE
			dm["direction"] = "left" if str(dm.get("direction", "")) == "right" else "right"
		elif dmk == "flee_slide":
			# Door 12 D12 (01 Dec 2026): the crossing trigger and
			# the slide-in destination mirror as points; both slide
			# speeds x(1/0.65); gone_s x0.65; teleport_home stays.
			# The exit/entry edges need no data: the runtime
			# derives them from the approach direction (_d12_dir),
			# so the mirrored door exits left and re-enters right.
			dm["trigger_cx"] = WIDTH - float(dm.get("trigger_cx", 0.0))
			dm["slide_off_speed_px_s"] = float(dm.get("slide_off_speed_px_s", 0.0)) / PERIOD_SCALE
			dm["gone_s"] = float(dm.get("gone_s", 0.0)) * PERIOD_SCALE
			dm["slide_in_speed_px_s"] = float(dm.get("slide_in_speed_px_s", 0.0)) / PERIOD_SCALE
			dm["slide_in_cx"] = WIDTH - float(dm.get("slide_in_cx", 0.0))
		elif dmk == "flee_teleport":
			# Door 18 D18-1 (03 Dec 2026): the L089 form (dict
			# trigger {kind hero_descend, feet_y}): trigger.feet_y
			# is a y and stays; hide_s is a duration and scales
			# x0.65; second_rect mirrors as a rect (x' = WIDTH -
			# x - w: 1102 -> 144); retract delay_s scales x0.65,
			# rate_px_s scales x(1/0.65). The retract DIRECTION
			# needs no data: the runtime derives it from the
			# pedestal centre vs 640, so the mirrored pedestal
			# (right of centre) retracts its left edge by
			# construction. Mirrored in
			# verification/f2/nightmare_transform.py.
			if dm.get("trigger") is Dictionary:
				if dm.has("hide_s"):
					dm["hide_s"] = float(dm.get("hide_s", 0.0)) * PERIOD_SCALE
				if dm.has("second_rect"):
					var sr2: Array = dm.get("second_rect", [])
					if sr2.size() == 4:
						dm["second_rect"] = [WIDTH - float(sr2[0]) - float(sr2[2]),
							float(sr2[1]), float(sr2[2]), float(sr2[3])]
				if dm.has("retract") and typeof(dm["retract"]) == TYPE_DICTIONARY:
					var rt2: Dictionary = dm["retract"]
					if rt2.has("delay_s"):
						rt2["delay_s"] = float(rt2.get("delay_s", 0.0)) * PERIOD_SCALE
					if rt2.has("rate_px_s"):
						rt2["rate_px_s"] = float(rt2.get("rate_px_s", 0.0)) / PERIOD_SCALE
			else:
					# Door 17 D17-4 (03 Dec 2026): the L081 sunk door.
				# trigger_cx / flee2_trigger_cx / flee2_light_cx /
				# flee2_target_light_cx mirror as points; hidden_s is
				# a duration and scales x0.65; reappear_bump_x /
				# slide_target_bump_x mirror as LEFT EDGES of the
				# 22-px bump (x' = WIDTH - x - 22); slide_speed /
				# flee2_speed are speeds and scale x(1/0.65). The
				# slide DIRECTIONS need no data: the runtime slides
				# toward its target (_slide_door_toward), so the
				# mirrored door slides right-then-left by construction.
				# Mirrored in verification/f2/nightmare_transform.py.
				dm["trigger_cx"] = WIDTH - float(dm.get("trigger_cx", 0.0))
				dm["hidden_s"] = float(dm.get("hidden_s", 0.0)) * PERIOD_SCALE
				dm["reappear_bump_x"] = WIDTH - float(dm.get("reappear_bump_x", 0.0)) - 22.0
				dm["slide_target_bump_x"] = WIDTH - float(dm.get("slide_target_bump_x", 0.0)) - 22.0
				dm["slide_speed"] = float(dm.get("slide_speed", 0.0)) / PERIOD_SCALE
				dm["flee2_trigger_cx"] = WIDTH - float(dm.get("flee2_trigger_cx", 0.0))
				dm["flee2_light_cx"] = WIDTH - float(dm.get("flee2_light_cx", 0.0))
				dm["flee2_target_light_cx"] = WIDTH - float(dm.get("flee2_target_light_cx", 0.0))
				dm["flee2_speed"] = float(dm.get("flee2_speed", 0.0)) / PERIOD_SCALE
		elif dmk == "travel_sine":
			# Door 17 D17-4 (03 Dec 2026, rev. 3.5): the L084 travelling
			# door. trigger_cx mirrors as a point; teleport_rect /
			# rise_target_rect mirror as rects (x' = WIDTH - x -
			# 32); rise_s / rise_top_s are durations and scale x0.65;
			# drift_speed is a speed and scales x(1/0.65);
			# drift_fall_g / drift_rise_g are accelerations and scale
			# x(1/0.65^2); drift_apex_cy / drift_trough_cy are y
			# values and stay. The first apex is trigger-relative
			# (trigger+rise_top_s) in both modes, so no absolute
			# anchor scaling is needed (the old sine_period /
			# sine_top_at_s are gone with the sine law). clamp_x
			# mirrors as a LEFT EDGE (x' = WIDTH - x - 32 -- the
			# clamp is a rect-x bound, 98 -> 1150). The drift
			# DIRECTION needs no data: the runtime drifts toward the
			# clamp centre (move_toward), so the mirrored door drifts
			# right and stops at the mirrored clamp. Mirrored in
			# verification/f2/nightmare_transform.py.
			dm["trigger_cx"] = WIDTH - float(dm.get("trigger_cx", 0.0))
			for rf in ["teleport_rect", "rise_target_rect"]:
				var rr: Array = dm.get(rf, [])
				if rr.size() == 4:
					dm[rf] = [WIDTH - float(rr[0]) - float(rr[2]),
						float(rr[1]), float(rr[2]), float(rr[3])]
			dm["rise_s"] = float(dm.get("rise_s", 0.0)) * PERIOD_SCALE
			dm["rise_top_s"] = float(dm.get("rise_top_s", 0.0)) * PERIOD_SCALE
			dm["drift_speed"] = float(dm.get("drift_speed", 0.0)) / PERIOD_SCALE
			dm["drift_fall_g"] = float(dm.get("drift_fall_g", 0.0)) / (PERIOD_SCALE * PERIOD_SCALE)
			dm["drift_rise_g"] = float(dm.get("drift_rise_g", 0.0)) / (PERIOD_SCALE * PERIOD_SCALE)
			dm["clamp_x"] = WIDTH - float(dm.get("clamp_x", 0.0)) - 32.0
		elif dmk == "roam":
			for s in (dm.get("steps", []) as Array):
				var sd: Dictionary = s
				if sd.has("to_cx"):
					sd["to_cx"] = WIDTH - float(sd.get("to_cx", 0.0))
				if sd.has("sink_at_cx"):
					sd["sink_at_cx"] = WIDTH - float(sd.get("sink_at_cx", 0.0))
				if sd.has("reappear_cx"):
					sd["reappear_cx"] = WIDTH - float(sd.get("reappear_cx", 0.0))
			if dm.has("retract"):
				var rt: Dictionary = dm["retract"]
				var rc: Array = rt.get("rect", [])
				if rc.size() == 4:
					rt["rect"] = [WIDTH - float(rc[0]) - float(rc[2]), float(rc[1]), float(rc[2]), float(rc[3])]
				rt["from"] = "right" if str(rt.get("from", "")) == "left" else "left"
				rt["trigger_door_cx"] = WIDTH - float(rt.get("trigger_door_cx", 0.0))
	# Door 28 D28 (12 Dec 2026): Jetpack mirror + single-application
	# scaling (spec §5). Generic platform/hazard/spawn/door x-mirror
	# already ran above; this block handles the D28 fields: speeds
	# x1.54 rounded to the spec's integers, durations/taus/periods
	# x0.65 rounded to 2 dp, trigger kinds flip, zones/centres
	# mirror. Jetpack envelope frozen verbatim. Mirrored in
	# verification/f2/nightmare_transform.py.
	if str(lv.get("id", "")) in ["L136", "L137", "L138", "L139", "L140"]:
		for p in lv.get("platforms", []):
			var pd28: Dictionary = p
			if pd28.has("pocket_rect"):
				var pk28: Array = pd28["pocket_rect"]
				pd28["pocket_rect"] = [WIDTH - float(pk28[0]) - float(pk28[2]),
					float(pk28[1]), float(pk28[2]), float(pk28[3])]
			if str(pd28.get("kind", "")) == "spawn_block":
				if pd28.has("rect"):
					var sbr28: Array = pd28["rect"]
					pd28["rect"] = [WIDTH - float(sbr28[0]) - float(sbr28[2]),
						float(sbr28[1]), float(sbr28[2]), float(sbr28[3])]
				pd28["shrink_s"] = round(float(pd28.get("shrink_s", 0.33)) * PERIOD_SCALE * 100.0) / 100.0
			if str(pd28.get("kind", "")) == "grille":
				var mb28: Array = []
				var mv28: Array = []
				var bars28: Array = pd28.get("bars", [])
				var van28: Array = pd28.get("vanish_lc", [])
				for bi28 in range(bars28.size() - 1, -1, -1):
					var ba28: Array = bars28[bi28]
					mb28.append([WIDTH - float(ba28[0]) - float(ba28[2]),
						float(ba28[1]), float(ba28[2]), float(ba28[3])])
					mv28.append(round(float(van28[bi28]) * PERIOD_SCALE * 100.0) / 100.0)
				pd28["bars"] = mb28
				pd28["vanish_lc"] = mv28
				pd28["shrink_s"] = round(float(pd28.get("shrink_s", 0.15)) * PERIOD_SCALE * 100.0) / 100.0
			if str(pd28.get("kind", "")) == "tab_square":
				if str(pd28.get("tab_dir", "")) in ["left", "right"]:
					pd28["tab_dir"] = "right" if str(pd28["tab_dir"]) == "left" else "left"
				if pd28.has("tab_trigger_cx"):
					pd28["tab_trigger_cx"] = WIDTH - float(pd28["tab_trigger_cx"])
				# Model-round-2: inset flips side, settle cx
				# mirrors, settle delay 0.20->0.13, expand_t
				# UNSCALED (level-clock rule, METHOD).
				if pd28.has("core_inset_left"):
					pd28["core_inset_right"] = pd28["core_inset_left"]
					pd28.erase("core_inset_left")
				if pd28.has("tab_settle_cx"):
					pd28["tab_settle_cx"] = WIDTH - float(pd28["tab_settle_cx"])
				if pd28.has("tab_settle_delay_s"):
					pd28["tab_settle_delay_s"] = 0.13
				for tf28c in ["tab_peak_hold_s", "tab_anim_in_s", "tab_anim_out_s"]:
					if pd28.has(tf28c):
						pd28[tf28c] = round(float(pd28[tf28c]) * PERIOD_SCALE * 100.0) / 100.0
			if str(pd28.get("kind", "")) == "descending_pillar":
				pd28["extend_start_lc"] = round(float(pd28.get("extend_start_lc", 1.0)) * PERIOD_SCALE * 100.0) / 100.0
				pd28["extend_s"] = round(float(pd28.get("extend_s", 0.25)) * PERIOD_SCALE * 100.0) / 100.0
				pd28["delay_s"] = round(float(pd28.get("delay_s", 1.25)) * PERIOD_SCALE * 100.0) / 100.0
				pd28["speed_px_s"] = round(float(pd28.get("speed_px_s", 24.0)) * 1.54)
		for h in lv.get("hazards", []):
			var hd28: Dictionary = h
			var ht28 := str(hd28.get("type", ""))
			if ht28 in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
				hd28.erase("x")
			if ht28 == "jetpack_teeth_station":
				for rf28 in ["nub_rect", "teeth_rect"]:
					if hd28.has(rf28):
						var rr28: Array = hd28[rf28]
						hd28[rf28] = [WIDTH - float(rr28[0]) - float(rr28[2]),
							float(rr28[1]), float(rr28[2]), float(rr28[3])]
				for tf28 in ["pop_ac", "retract_ac", "teeth_ac"]:
					if hd28.has(tf28):
						hd28[tf28] = round(float(hd28[tf28]) * PERIOD_SCALE * 100.0) / 100.0
			elif ht28 == "circuit_saw":
				var mc28: Array = []
				for c28 in (hd28.get("path_corners", []) as Array):
					var ca28: Array = c28
					mc28.append([WIDTH - float(ca28[0]), float(ca28[1])])
				hd28["path_corners"] = mc28
				var ms28: Array = []
				for s28 in (hd28.get("segment_speeds", []) as Array):
					ms28.append(round(float(s28) * 1.54))
				hd28["segment_speeds"] = ms28
				var md28: Array = []
				for d28v in (hd28.get("dwells", []) as Array):
					md28.append(round(float(d28v) * PERIOD_SCALE * 100.0) / 100.0)
				hd28["dwells"] = md28
				hd28["arm_delay_s"] = round(float(hd28.get("arm_delay_s", 1.4)) * PERIOD_SCALE * 100.0) / 100.0
				hd28["dir"] = "clockwise" if str(hd28.get("dir", "")) == "counterclockwise" else "counterclockwise"
			elif ht28 == "homing_block":
				var dp28: Array = hd28.get("detach_pos", [62, 256])
				hd28["detach_pos"] = [WIDTH - float(dp28[0]), float(dp28[1])]
				var iv28: Array = hd28.get("initial_velocity", [110, 0])
				hd28["initial_velocity"] = [-signf(float(iv28[0])) * round(absf(float(iv28[0])) * 1.54), float(iv28[1])]
				hd28["speed"] = round(float(hd28.get("speed", 128.0)) * 1.54)
				hd28["turn_deg_s"] = round(float(hd28.get("turn_deg_s", 90.0)) * 1.54)
				hd28["accel_px_s2"] = round(float(hd28.get("accel_px_s2", 150.0)) * 1.54)
				hd28["remnant_s"] = round(float(hd28.get("remnant_s", 0.33)) * PERIOD_SCALE * 100.0) / 100.0
				hd28["remnant_delay_s"] = round(float(hd28.get("remnant_delay_s", 0.37)) * PERIOD_SCALE * 100.0) / 100.0
				hd28["grow_ac"] = round(float(hd28.get("grow_ac", 3.8)) * PERIOD_SCALE * 100.0) / 100.0
				hd28["grow_s"] = round(float(hd28.get("grow_s", 0.3)) * PERIOD_SCALE * 100.0) / 100.0
				if hd28.has("tower_rect"):
					var twr28: Array = hd28["tower_rect"]
					hd28["tower_rect"] = [WIDTH - float(twr28[0]) - float(twr28[2]),
						float(twr28[1]), float(twr28[2]), float(twr28[3])]
				hd28["detach_ac"] = round(float(hd28.get("detach_ac", 4.4)) * PERIOD_SCALE * 100.0) / 100.0
		if lv.has("door_motion") and typeof(lv["door_motion"]) == TYPE_DICTIONARY:
			var dm28: Dictionary = lv["door_motion"]
			var dmk28 := str(dm28.get("kind", ""))
			if dmk28 == "slide_in":
				dm28["from"] = "left" if str(dm28.get("from", "")) == "right" else "right"
				# Fix round 1 (S2): start mirrored; speed x1.54
				# (linear) or slide_s x0.65 (ease), single scaling.
				dm28["start_cx"] = WIDTH - float(dm28["start_cx"])
				if dm28.has("speed_px_s"):
					dm28["speed_px_s"] = round(float(dm28["speed_px_s"]) * 1.54)
				if dm28.has("slide_s"):
					dm28["slide_s"] = round(float(dm28["slide_s"]) * PERIOD_SCALE * 100.0) / 100.0
				var tg28: Dictionary = dm28.get("trigger", {}) as Dictionary
				tg28["kind"] = "hero_cx_ge" if str(tg28.get("kind", "")) == "hero_cx_le" else "hero_cx_le"
				tg28["cx"] = WIDTH - float(tg28.get("cx", 0.0))
				if tg28.has("requires_touch"):
					tg28["requires_touch"] = "left_block_top" if str(tg28["requires_touch"]) == "right_block_top" else "right_block_top"
			elif dmk28 == "swap":
				var to28: Dictionary = dm28.get("to", {}) as Dictionary
				to28["x"] = WIDTH - float(to28.get("x", 0.0))
				dm28["slide_s"] = round(float(dm28.get("slide_s", 0.4)) * PERIOD_SCALE * 100.0) / 100.0
				var tg28b: Dictionary = dm28.get("trigger", {}) as Dictionary
				tg28b["kind"] = "hero_cx_le" if str(tg28b.get("kind", "")) == "hero_cx_ge" else "hero_cx_ge"
				tg28b["cx"] = WIDTH - float(tg28b.get("cx", 0.0))
			elif dmk28 == "reveal_descend":
				dm28["speed_px_s"] = round(float(dm28.get("speed_px_s", 75.0)) * 1.54)
		if lv.has("phase_room") and typeof(lv["phase_room"]) == TYPE_DICTIONARY:
			var pr28: Dictionary = lv["phase_room"]
			if pr28.has("pan") and typeof(pr28["pan"]) == TYPE_DICTIONARY:
				var pan28: Dictionary = pr28["pan"]
				pan28["k_per_s"] = round(float(pan28.get("k_per_s", 3.5)) * 1.54 * 100.0) / 100.0
				pan28["vmax_px_s"] = round(float(pan28.get("vmax_px_s", 220.0)) * 1.54)
			for st28 in (pr28.get("states", []) as Array):
				var std28: Dictionary = st28
				var trg28: Dictionary = std28.get("trigger", {}) as Dictionary
				if trg28.has("cx_min") and trg28.has("cx_max"):
					var nmin28 := WIDTH - float(trg28["cx_max"])
					var nmax28 := WIDTH - float(trg28["cx_min"])
					trg28["cx_min"] = nmin28
					trg28["cx_max"] = nmax28
				if trg28.has("cx_le"):
					trg28["cx_ge"] = WIDTH - float(trg28["cx_le"])
					trg28.erase("cx_le")
				elif trg28.has("cx_ge"):
					trg28["cx_le"] = WIDTH - float(trg28["cx_ge"])
					trg28.erase("cx_ge")
				if trg28.has("dwell_s"):
					trg28["dwell_s"] = round(float(trg28["dwell_s"]) * PERIOD_SCALE * 100.0) / 100.0
				if trg28.has("floor_s"):
					trg28["floor_s"] = round(float(trg28["floor_s"]) * PERIOD_SCALE * 100.0) / 100.0
				if trg28.has("hysteresis"):
					var hy28: Dictionary = trg28["hysteresis"]
					hy28["kind"] = "hero_cx_le" if str(hy28.get("kind", "")) == "hero_cx_ge" else "hero_cx_ge"
					hy28["cx"] = WIDTH - float(hy28.get("cx", 0.0))
				if trg28.has("alt_trigger"):
					var alt28: Dictionary = trg28["alt_trigger"]
					alt28["kind"] = "hero_cx_le" if str(alt28.get("kind", "")) == "hero_cx_ge" else "hero_cx_ge"
					alt28["cx"] = WIDTH - float(alt28.get("cx", 0.0))
				for sub28 in (trg28.get("sub_triggers", []) as Array):
					var subd28: Dictionary = sub28
					subd28["kind"] = "hero_cx_le" if str(subd28.get("kind", "")) == "hero_cx_ge" else "hero_cx_ge"
					subd28["cx"] = WIDTH - float(subd28.get("cx", 0.0))
				if std28.has("slide"):
					var sl28: Dictionary = std28["slide"]
					# Cycle 3 LOW: a constant-speed slide (T1:
					# duration+speed both present) scales speed
					# x1.54 once and DERIVES duration from
					# distance/speed (552/169=3.27), not double-
					# scaled duration+speed.
					if sl28.has("speed_px_s") and sl28.has("duration_s"):
						var spd28: float = round(float(sl28["speed_px_s"]) * 1.54)
						sl28["speed_px_s"] = spd28
						var dist28 := 0.0
						var fr28: Array = sl28.get("from_rects", [])
						var to28: Array = sl28.get("to_rects", [])
						for ri28 in range(mini(fr28.size(), to28.size())):
							var fa28: Array = fr28[ri28]
							var ta28: Array = to28[ri28]
							dist28 = maxf(dist28, absf(float(ta28[0]) - float(fa28[0])))
							dist28 = maxf(dist28, absf(float(ta28[1]) - float(fa28[1])))
						sl28["duration_s"] = round(dist28 / spd28 * 100.0) / 100.0
					elif sl28.has("duration_s"):
						# T6 (delay present): exact x0.65 4dp
						# (0.48->0.312); others 2dp.
						if sl28.has("delay_s"):
							sl28["duration_s"] = round(float(sl28["duration_s"]) * PERIOD_SCALE * 10000.0) / 10000.0
						else:
							sl28["duration_s"] = round(float(sl28["duration_s"]) * PERIOD_SCALE * 100.0) / 100.0
					for df28 in ["delay_s", "floor_duration_s"]:
						if sl28.has(df28):
							sl28[df28] = round(float(sl28[df28]) * PERIOD_SCALE * 10000.0) / 10000.0
					for rf28b in ["from_rects", "to_rects"]:
						if sl28.has(rf28b):
							var mr28: Array = []
							for r28 in (sl28[rf28b] as Array):
								var ra28: Array = r28
								mr28.append([WIDTH - float(ra28[0]) - float(ra28[2]),
									float(ra28[1]), float(ra28[2]), float(ra28[3])])
							sl28[rf28b] = mr28
				for p28 in (std28.get("platforms", []) as Array):
					var pp28: Dictionary = p28
					pp28["x"] = WIDTH - float(pp28.get("x", 0.0)) - float(pp28.get("w", 0.0))
					if pp28.has("pocket_rect"):
						var pk28b: Array = pp28["pocket_rect"]
						pp28["pocket_rect"] = [WIDTH - float(pk28b[0]) - float(pk28b[2]),
							float(pk28b[1]), float(pk28b[2]), float(pk28b[3])]
				for h28 in (std28.get("hazards", []) as Array):
					var hh28: Dictionary = h28
					hh28["x"] = WIDTH - float(hh28.get("x", 0.0)) - float(hh28.get("w", 0.0))
				for sp28 in (std28.get("spawners", []) as Array):
					var spd28: Dictionary = sp28
					match str(spd28.get("kind", "")):
						"saw_row":
							for cf28 in ["centres", "converge_centres"]:
								if spd28.has(cf28):
									var mc28b: Array = []
									for cv28 in (spd28[cf28] as Array):
										mc28b.append(WIDTH - float(cv28))
									mc28b.sort()
									spd28[cf28] = mc28b
							if spd28.has("converge_trigger"):
								var ct28: Dictionary = spd28["converge_trigger"]
								ct28["kind"] = "hero_cx_le" if str(ct28.get("kind", "")) == "hero_cx_ge" else "hero_cx_ge"
								ct28["cx"] = WIDTH - float(ct28.get("cx", 0.0))
							for tf28b in ["spawn_delay_s", "descent_tau_s",
									"drop_timeout_s",
									"rest_sink_tau_s", "converge_s"]:
								if spd28.has(tf28b):
									# Cycle 3 LOW: converge_s 0.7x0.65=0.455
									# rounds half-up to spec table 0.46
									# (float 0.454999.. gave 0.45).
									var eps28 := 0.000001 if tf28b == "converge_s" else 0.0
									spd28[tf28b] = round(float(spd28[tf28b]) * PERIOD_SCALE * 100.0 + eps28) / 100.0
							for sf28 in ["drop_accel", "drop_cap", "remove_sink_speed"]:
								if spd28.has(sf28):
									spd28[sf28] = round(float(spd28[sf28]) * 1.54)
						"spike_bar_pair":
							for rf28c in ["bar1_rect", "bar2_rect"]:
								var br28: Array = spd28[rf28c]
								spd28[rf28c] = [WIDTH - float(br28[0]) - float(br28[2]),
									float(br28[1]), float(br28[2]), float(br28[3])]
							spd28["slide_in_s"] = round(float(spd28.get("slide_in_s", 0.5)) * PERIOD_SCALE * 100.0) / 100.0
							spd28["exit_speed"] = round(float(spd28.get("exit_speed", 232.0)) * 1.54)
						"door_block_spawner":
							var dbr28: Array = spd28["rect"]
							spd28["rect"] = [WIDTH - float(dbr28[0]) - float(dbr28[2]),
								float(dbr28[1]), float(dbr28[2]), float(dbr28[3])]
							spd28["drop_in_s"] = round(float(spd28.get("drop_in_s", 2.0)) * PERIOD_SCALE * 100.0) / 100.0
							if spd28.has("ride_to_rect"):
								var rtr28: Array = spd28["ride_to_rect"]
								spd28["ride_to_rect"] = [WIDTH - float(rtr28[0]) - float(rtr28[2]),
									float(rtr28[1]), float(rtr28[2]), float(rtr28[3])]
						"column_spawner":
							# T6 ruling: single column mirrors x88->1148;
							# pop_in flips (cx1040 leftward -> cx240
							# rightward), cy range/pop_out unscaled.
							spd28["x"] = WIDTH - float(spd28.get("x", 88.0)) \
								- float(spd28.get("block_w", 44.0))
							for tk28 in ["below_trigger", "between_trigger"]:
								if spd28.has(tk28):
									var trk28: Dictionary = spd28[tk28]
									trk28["kind"] = "hero_cx_le" if str(trk28.get("kind", "")) == "hero_cx_ge" else "hero_cx_ge"
									trk28["cx"] = WIDTH - float(trk28.get("cx", 0.0))
							spd28["slide_s"] = round(float(spd28.get("slide_s", 0.35)) * PERIOD_SCALE * 100.0) / 100.0
							spd28["dwell_s"] = round(float(spd28.get("dwell_s", 2.53)) * PERIOD_SCALE * 100.0) / 100.0
							spd28["slide_start_left"] = WIDTH - float(spd28.get("slide_start_left", -44.0)) - float(spd28.get("block_w", 44.0))
						"trio_spawner":
							spd28["speed"] = round(float(spd28.get("speed", 360.0)) * 1.54)
							spd28["between_speed"] = round(float(spd28["between_speed"]) * 1.54)
							spd28["spawn_cx"] = WIDTH - float(spd28.get("spawn_cx", 160.0))
							spd28["trigger_cx"] = WIDTH - float(spd28.get("trigger_cx", 1040.0))
							spd28["despawn_cx"] = WIDTH - float(spd28.get("despawn_cx", 1264.0))
						"shaft_saw":
							spd28["cx"] = WIDTH - float(spd28.get("cx", 638.0))
							spd28["rise_speed"] = round(float(spd28.get("rise_speed", 150.0)) * 1.54)
							spd28["start_delay_s"] = round(float(spd28.get("start_delay_s", 0.0)) * PERIOD_SCALE * 100.0) / 100.0
	# Door 29 D29 (14 Dec 2026): Sharp mirror + single-application
	# scaling (spec section 5). Generic platform/hazard/spawn/door
	# x-mirror and warp exit_x mirror already ran above; this
	# block handles the D29 fields: speeds x1.54 (chase door-side
	# capped 265), durations x0.65, triggers mirror, warp transit
	# runtime-fixed UNSCALED. Mirrored in
	# verification/f2/nightmare_transform.py.
	if str(lv.get("id", "")) in ["L141", "L142", "L143", "L144", "L145"]:
		for p in lv.get("platforms", []):
			var pd29: Dictionary = p
			if pd29.has("sharp_slide_to_x"):
				pd29["sharp_slide_to_x"] = WIDTH - float(pd29["sharp_slide_to_x"])
				pd29["sharp_slide_trigger"] = "tr_exit_left"
			if pd29.has("sharp_trigger_cx"):
				pd29["sharp_trigger_cx"] = WIDTH - float(pd29["sharp_trigger_cx"])
		for h in lv.get("hazards", []):
			var hd29: Dictionary = h
			if str(hd29.get("type", "")) != "sharp_carrier":
				continue
			match str(hd29.get("mode", "")):
				"cluster_slide":
					var st29: Array = []
					for v29 in hd29["stations"]:
						st29.append(WIDTH - float(v29) - 14.0)
					hd29["stations"] = st29
					hd29["slide_speed"] = 447
					hd29["detach1_cx"] = WIDTH - float(hd29["detach1_cx"])
					hd29["detach2_cx"] = WIDTH - float(hd29["detach2_cx"])
					var pil29: Dictionary = hd29["pillar"]
					var pr29: Array = pil29["rect"]
					pil29["rect"] = [WIDTH - float(pr29[0]) - float(pr29[2]), float(pr29[1]), float(pr29[2]), float(pr29[3])]
					pil29["trigger_cx"] = WIDTH - float(pil29["trigger_cx"])
					pil29["rise_s"] = 0.13
					var ps29: Array = pil29["spike_rect"]
					pil29["spike_rect"] = [WIDTH - float(ps29[0]) - float(ps29[2]), float(ps29[1]), float(ps29[2]), float(ps29[3])]
					hd29["passes"] = [{"delay_s": 0.91, "w": 36, "speed": 918}, {"delay_s": 2.08, "w": 56, "speed": 801}]
				"pyramid":
					var sp29: Array = hd29["spike_rect"]
					hd29["spike_rect"] = [WIDTH - float(sp29[0]) - float(sp29[2]), float(sp29[1]), float(sp29[2]), float(sp29[3])]
					hd29["trigger_cx_ge"] = WIDTH - float(hd29["trigger_cx_le"])
					hd29.erase("trigger_cx_le")
					hd29["growth_s"] = 1.63
					for tf29 in ["tiers_sunk", "tiers_risen"]:
						var mt29: Array = []
						for r29 in hd29[tf29]:
							mt29.append([WIDTH - float(r29[0]) - float(r29[2]), float(r29[1]), float(r29[2]), float(r29[3])])
						hd29[tf29] = mt29
					hd29["risen_dwell_min_s"] = 0.65
					hd29["risen_dwell_cap_s"] = 4.55
					hd29["creep_s"] = 0.52
					hd29["sink_s"] = 0.39
					hd29["sunk_dwell_s"] = 3.25
					hd29["rise_s"] = 0.91
				"chasing_spike":
					var cs29: Array = hd29["spike_rect"]
					hd29["spike_rect"] = [WIDTH - float(cs29[0]) - float(cs29[2]), float(cs29[1]), float(cs29[2]), float(cs29[3])]
					hd29["chase_activate_cx"] = WIDTH - float(hd29["chase_activate_cx"])
					hd29["chase_turn_back_cx"] = WIDTH - float(hd29["chase_turn_back_cx"])
					hd29["speed_door_side"] = 265
					hd29["speed_away"] = 234
					var tr29: Dictionary = hd29["trail"]
					tr29["arm_cx"] = WIDTH - float(tr29["arm_cx"])
					tr29["grid_x0"] = 1194
					tr29["station_line"] = "right_edge"
					tr29["delay_s"] = 0.13
					tr29["rate_s"] = 0.52
					hd29["reversal_delay_s"] = 0.65
				"corridor_saw":
					hd29["sweep_speed"] = 660  # DATA-8 cap deviation, see REPORT
					hd29["bottom_sweep_speed"] = 462  # 300 x 1.54, DATA-8
					hd29["gap_drop_s"] = 0.33
					for c29 in hd29["corridors"]:
						c29["entry"] = "right" if str(c29["entry"]) == "left" else "left"
						if c29["gap_cx"] != null:
							c29["gap_cx"] = WIDTH - float(c29["gap_cx"])
					var bs29: Array = []
					for st29b in hd29["bottom_stations"]:
						var br29: Array = st29b["rect"]
						bs29.append({"rect": [WIDTH - float(br29[0]) - float(br29[2]), float(br29[1]), float(br29[2]), float(br29[3])]})
					hd29["bottom_stations"] = bs29
					hd29["bottom_fill_ahead_px"] = -122
					hd29["segment_redrop_s"] = 0.59
				"homing_column":
					hd29["start_cx"] = WIDTH - float(hd29["start_cx"])
					hd29["speed"] = 185
	# Door 30 D30 (15 Dec 2026): Escape mirror + single-application
	# scaling (spec section 5). Generic platform/hazard/spawn/door
	# x-mirror already ran above; this block pins the D30 carrier
	# fields to their exact mirrored values (push 317, ball period
	# 1.3, diamond 169/277/-277, fill 0.21, transition 1.69).
	# Jetpack envelope, proximity, unlock, sink timing unscaled.
	# Mirrored in verification/f2/nightmare_transform.py.
	if str(lv.get("id", "")) in ["L146", "L147", "L148", "L149", "L150"]:
		for h in lv.get("hazards", []):
			var hd30: Dictionary = h
			if str(hd30.get("type", "")) != "escape_carrier":
				continue
			match str(hd30.get("mode", "")):
				"rung_climb":
					var bh30: Array = hd30["block_home"]
					hd30["block_home"] = [WIDTH - float(bh30[0]) - float(bh30[2]), float(bh30[1]), float(bh30[2]), float(bh30[3])]
					hd30["push_speed"] = 317
					var pr30: Array = []
					for r30 in hd30["platform_rects"]:
						pr30.append([WIDTH - float(r30[0]) - float(r30[2]), float(r30[1]), float(r30[2]), float(r30[3])])
					hd30["platform_rects"] = pr30
					var fr30: Array = hd30["fill_rect"]
					hd30["fill_rect"] = [WIDTH - float(fr30[0]) - float(fr30[2]), float(fr30[1]), float(fr30[2]), float(fr30[3])]
					hd30["fill_slide_s"] = 0.21
				"ball_row":
					var cxs30: Array = []
					for v30 in hd30["ball_cxs"]:
						cxs30.append(WIDTH - float(v30))
					cxs30.sort()
					hd30["ball_cxs"] = cxs30
					hd30["period_s"] = 1.3
				"diamond_fall":
					hd30["spawn"] = [WIDTH - float(hd30["spawn"][0]), float(hd30["spawn"][1])]
					hd30["speed_px_s"] = 169
					hd30["turn_deg_s"] = 277
					hd30["rotation_deg_s"] = -277
					var sb30: Array = hd30["spawn_block_rect"]
					hd30["spawn_block_rect"] = [WIDTH - float(sb30[0]) - float(sb30[2]), float(sb30[1]), float(sb30[2]), float(sb30[3])]
				"dot_face":
					var dots30: Array = []
					for c30 in hd30["dot_centres"]:
						dots30.append([WIDTH - float(c30[0]), float(c30[1])])
					hd30["dot_centres"] = dots30
				"staircase":
					hd30["door_cx"] = 113
					var spawns30: Array = []
					for sp30 in hd30["phase_spawns"]:
						spawns30.append([WIDTH - float(sp30[0]), float(sp30[1])])
					hd30["phase_spawns"] = spawns30
					var corr30: Array = []
					for ph30 in hd30["corridor_rects"]:
						var phr30: Array = []
						for r30b in ph30:
							phr30.append([WIDTH - float(r30b[0]) - float(r30b[2]), float(r30b[1]), float(r30b[2]), float(r30b[3])])
						corr30.append(phr30)
					hd30["corridor_rects"] = corr30
					var lad30: Array = []
					for r30c in hd30["ladder_rects"]:
						lad30.append([WIDTH - float(r30c[0]) - float(r30c[2]), float(r30c[1]), float(r30c[2]), float(r30c[3])])
					hd30["ladder_rects"] = lad30
					for ph30b in hd30["eye_phases"]:
						for e30 in ph30b:
							var er30: Array = e30["rect"]
							e30["rect"] = [WIDTH - float(er30[0]) - float(er30[2]), float(er30[1]), float(er30[2]), float(er30[3])]
					hd30["transition_s"] = 1.69
					hd30["split_s"] = 0.34
					hd30["absent_s"] = 0.98
					hd30["flash_s"] = 0.37
	# Door 31 D31 (15 Dec 2026): Startup mirror + single-
	# application scaling (spec section 5). Generic platform/
	# hazard/spawn/door x-mirror already ran above; this block
	# pins the D31 carrier fields to exact mirrored values
	# (saw 185, sinks 924/924, popup 0.21/0.57, mound
	# 0.28/0.07, slide 0.08, triggers 830/834/252/525, spawn
	# 1160, saw start 1195/1730). Spring launch unscaled.
	# Mirrored in verification/f2/nightmare_transform.py.
	if str(lv.get("id", "")) in ["L151", "L152", "L153", "L154", "L155"]:
		for h in lv.get("hazards", []):
			var hd31: Dictionary = h
			if str(hd31.get("type", "")) != "startup_carrier":
				continue
			hd31["saw_speed"] = 185
			hd31["chunk_sink"] = 924
			hd31["slot_sink"] = 924
			hd31["popup_delay_s"] = 0.21
			hd31["popup_pop_s"] = 0.57
			hd31["mound_delay_s"] = 0.28
			hd31["mound_rise_s"] = 0.07
			hd31["door_slide_s"] = 0.08
			var mode31 := str(hd31.get("mode", ""))
			if mode31 == "saw_start":
				hd31["saw_start_cx"] = 1195
				hd31["saw_trigger_cx"] = 830
				var cr31: Array = hd31["chunk_rect"]
				hd31["chunk_rect"] = [WIDTH - float(cr31[0]) - float(cr31[2]), float(cr31[1]), float(cr31[2]), float(cr31[3])]
				hd31["chunk_trigger_cx"] = 834
			else:
				hd31["saw_start_cx"] = 1730
			if hd31.has("popup_rect"):
				var pr31: Array = hd31["popup_rect"]
				hd31["popup_rect"] = [WIDTH - float(pr31[0]) - float(pr31[2]), float(pr31[1]), float(pr31[2]), float(pr31[3])]
				var z31: Array = hd31["popup_trigger_zone"]
				hd31["popup_trigger_zone"] = [WIDTH - float(z31[1]), WIDTH - float(z31[0])]
			if hd31.has("dots"):
				var dots31: Array = []
				for v31 in hd31["dots"]:
					dots31.append(WIDTH - float(v31))
				dots31.sort()
				hd31["dots"] = dots31
			if hd31.has("spring_pads"):
				for pad31 in hd31["spring_pads"]:
					pad31["cx"] = WIDTH - float(pad31["cx"])
					var bar31: Array = pad31["bar"]
					pad31["bar"] = [WIDTH - float(bar31[0]) - float(bar31[2]), float(bar31[1]), float(bar31[2]), float(bar31[3])]
					var stem31: Array = pad31["stem"]
					pad31["stem"] = [WIDTH - float(stem31[0]) - float(stem31[2]), float(stem31[1]), float(stem31[2]), float(stem31[3])]
				var cxs31: Array = []
				for v31b in hd31["spring_pads_cx"]:
					cxs31.append(WIDTH - float(v31b))
				hd31["spring_pads_cx"] = cxs31
			if hd31.has("saw_fall_gap_x"):
				hd31["saw_fall_gap_x"] = WIDTH - float(hd31["saw_fall_gap_x"])
			if mode31 == "door_saw":
				hd31["spawn"] = [WIDTH - float(hd31["spawn"][0]), float(hd31["spawn"][1])]
				for f31 in ["mound_rect", "slot_rect", "door_frame", "door_panel", "door_win_rect"]:
					var r31: Array = hd31[f31]
					hd31[f31] = [WIDTH - float(r31[0]) - float(r31[2]), float(r31[1]), float(r31[2]), float(r31[3])]
				hd31["mound_trigger_cx"] = 525
				hd31["slot_trigger_cx"] = 252
	# Door 32 D32 (15 Dec 2026, rev.4.1 section 5): Keyrun
	# mirror additions. Generic platform/hazard/spawn/door
	# mirror + proximity trigger flip/travel scaling + spring/
	# collapsing/gravity/spike rules already ran above; latch/
	# arm/reentry/collision/feet_y pass through unchanged.
	# keyrun_saw: cross 800->480 dir left->right start 80->1200
	# despawn 1450->-170, speed 480 UNSCALED (NEW2-H2: 739
	# catches the hero before the wrap), r/cy/feet_y/step_max/
	# prev_frame_any_feet pass through. L157 coins mirror x;
	# win_sweep trigger 900->380, start 10->1270, speed/accel
	# negate (slides in from the right). Mirrored in
	# verification/f2/nightmare_transform.py.
	if str(lv.get("id", "")) in ["L156", "L157", "L158", "L159", "L160", "L161", "L162", "L163", "L164", "L165"]:
		if str(lv.get("id", "")) in ["L157", "L162"]:
			for c32 in lv.get("coins", []):
				c32["x"] = WIDTH - float(c32.get("x", 0.0))
			if lv.has("win_sweep"):
				var ws32: Dictionary = lv["win_sweep"]
				ws32["trigger_x"] = WIDTH - float(ws32.get("trigger_x", 0.0))
				ws32["start_x"] = WIDTH - float(ws32.get("start_x", 0.0))
				ws32["speed"] = -float(ws32.get("speed", 0.0))
				ws32["accel"] = -float(ws32.get("accel", 0.0))
		for h in lv.get("hazards", []):
			var hd32: Dictionary = h
			if str(hd32.get("type", "")) != "keyrun_saw":
				continue
			hd32.erase("x")
			hd32["start_cx"] = WIDTH - float(hd32.get("start_cx", 0.0))
			hd32["despawn_cx"] = WIDTH - float(hd32.get("despawn_cx", 0.0))
			var trg32: Dictionary = hd32.get("trigger", {})
			trg32["cross_cx"] = WIDTH - float(trg32.get("cross_cx", 0.0))
			trg32["dir"] = "right" if str(trg32.get("dir", "left")) == "left" else "left"
	return lv


# --- unlock ------------------------------------------------------------

static func all_complete(data: Dictionary) -> bool:
	return (data.get("completed", []) as Array).size() >= TTFeatures.TOTAL_LEVELS


static func is_unlocked(data: Dictionary) -> bool:
	return bool(data.get("nightmare_unlocked", false)) or all_complete(data)


# Persist nightmare_unlocked the first time the condition is met.
# Idempotent; safe to call from the map and the win path.
static func refresh_unlock() -> bool:
	var data := TTProgress.load_progress()
	if bool(data.get("nightmare_unlocked", false)):
		return true
	if not all_complete(data):
		return false
	TTProgress.save_features_patch({"nightmare_unlocked": true})
	return true


# --- per-level nightmare progress (separate file) ----------------------

static func load_completed() -> Array:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return []
	# A stamped file from another save generation is ignored
	# whole; an unstamped legacy file is honoured but filtered
	# to shipped ids below, so removed-level wins never count.
	# Exact int stamp only (cycle 3): a float 5.5 truncated
	# through int() and was honoured; bool/string/float stamps
	# are mismatches. Unstamped legacy behaviour is unchanged.
	if cfg.has_section_key("nightmare", "save_version"):
		var ver: Variant = cfg.get_value("nightmare", "save_version", -1)
		if not (ver is int) or ver != TTProgress.SAVE_VERSION:
			return []
	var out: Array = []
	var raw: Variant = cfg.get_value("nightmare", "completed", [])
	if raw is Array:
		for id in raw:
			var s := str(id)
			if TTProgress.is_level_id(s) and not out.has(s):
				out.append(s)
	return out


static func _save_completed(done: Array) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("nightmare", "save_version", TTProgress.SAVE_VERSION)
	cfg.set_value("nightmare", "completed", done)
	cfg.save(PATH)


# Record one nightmare win. Returns {"count": int, "cleared": bool}.
# When the 165th level is cleared, nightmare_cleared is set in the
# main save and the achievement check runs (NIGHTMARE SLAYER).
static func record_win(level_id: String) -> Dictionary:
	var done := load_completed()
	if not TTProgress.is_level_id(level_id):
		return {"count": done.size(), "cleared": false}
	if not done.has(level_id):
		done.append(level_id)
		_save_completed(done)
	var cleared := done.size() >= TTFeatures.TOTAL_LEVELS
	if cleared:
		var data := TTProgress.load_progress()
		if not bool(data.get("nightmare_cleared", false)):
			TTProgress.save_features_patch({"nightmare_cleared": true})
			TTProgress.check_achievements([])
	return {"count": done.size(), "cleared": cleared}
