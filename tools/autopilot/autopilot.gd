# Trap Tower headless autopilot (Lane B).
#
# Plays every level in the SHIPPED godot/data/levels.json through REAL
# CharacterBody2D physics with the SHIPPED godot/data/tuning.json.
# Deterministic: fixed seed, fixed 60 Hz timestep (--fixed-fps 60).
#
# MODES (reported per level, never hidden):
#   game    -- level built through the game's real loader/builder code
#              (scene/script discovery, see _try_game_build). The player
#              is driven via Input actions or the game's own touch/input
#              properties. This is the only mode that counts toward the
#              VERIFIED count.
#   harness -- game builder not found: the level is built here from the
#              shipped JSON + shipped tuning with CharacterBody2D /
#              StaticBody2D / AnimatableBody2D nodes. Real physics, but
#              NOT the game's code paths: diagnostic evidence only.
#   blocked -- --mode game was forced and no game builder was found.
#
# Policy: greedy move-toward-door; jump on hazard/gap/wall/mount; WAIT on
# safe ground when a timed hazard blocks the path; up to 4 wait-offset
# strategies per level (offsets across one trap period). Death/timeout/
# no-progress retries the next strategy. All strategies failing = FAIL.
# On solid-ground approaches with only static hazards ahead, a ballistic
# planner replaces the fixed-lookahead jump trigger: it simulates the
# exact discrete jump trajectory from the frozen tuning constants and
# picks a takeoff whose flight clears the obstacle(s) and lands in a
# stance from which the next obstacle is itself jumpable (chained
# obstacles). Timed moving/dashed crossings are solved as (departure,
# t_dep) timed plans with a ride/exit policy; hanging pillars keep
# the greedy policy. Moving saws are solved by the Stage 1 (Path C)
# run-in planner: the hero departs SAFE ground at t_dep so arrival
# at the takeoff matches the saw phase (see _solve_saw_runin).
# False negatives are acceptable (level simply doesn't ship). False
# positives are not: a PASS requires reaching the door rect through
# physics simulation.
#
# Usage (see run_autopilot.sh):
#   godot --headless --fixed-fps 60 --path <project> -s autopilot.gd --
#       --levels <levels.json> --tuning <tuning.json> --out <report.json>
#       [--mode auto|game|harness] [--steps N] [--strategies N]
#       [--seed N] [--only L001,L002] [--selftest] [--all-strategies]
#   --all-strategies: run ALL strategies in one process even after
#   a door is reached (disables the early return); off by default,
#   flag-off behaviour is unchanged. Per-attempt outcomes are in the
#   JSON report's "attempts" array and in the per-attempt log lines.
extends SceneTree

const LOOKAHEAD := 96.0
const BLOCK_WAIT_MAX := 3.0
const NO_PROGRESS_LIMIT := 480
const BLOCKED_FRAMES_JUMP := 12

# Ballistic planner constants (geometry margins only; all physics comes
# from tuning.json via _player_cfg, never from literals here).
const PLAN_HORIZON := 420.0
const PLAN_MAX_TAKEOFF_AHEAD := 360.0
const PLAN_MARGIN := 4.0
const PLAN_MIN_RUNUP := 24.0
const PLAN_RECHECK_DIST := 24.0
const PLAN_MAX_FRAMES := 90
const PLAN_DT := 1.0 / 60.0
# Game-true flat-ground air distance (Round 4 Phase A, Task 1):
# a jump from a standing start lands 97.2 px out (24 frames at
# 4.05 px/frame), NOT the 93.15 px (23 frames) a nominal-y0 hand
# derivation gives. The 4.05 px difference is exactly one frame:
# the hero stands at feet.y = floor_top - 0.07 (Godot
# move_and_slide contact margin), and the discrete trajectory
# returns to ground level at frame 22 with offs[22] = +0.064 px,
# which is LESS than the 0.07 px gap, so the feet (159.99) are
# still 0.01 px above the floor top and is_on_floor() is false;
# the body penetrates the floor only on frame 23's move and lands
# at 252.0 from a 154.8 takeoff. _plan_flight already lands 97.2
# px out because it receives the REAL feet.y via _feet_pos(), so
# no trajectory change is needed here; chain/column windows below
# MUST use this 97.2 value. The retired 93.15 number assumed
# y0 = floor_top exactly. floor_snap_length is 6.0 (player.gd),
# not 8.0 (corrected in _build_harness_level, Round 4).
const PLAN_AIR_DX := 97.2
# One frame of run (243 px/s / 60 fps). A pass resting on a
# takeoff within one frame of a window edge is knife-edge:
# flagged marginal, never clean.
const PLAN_KNIFE_EDGE := 4.05

# Schema v3 constants (LEVEL_SCHEMA.md): FLOOR_Y = viewport height,
# fall death = FLOOR_Y + 40, door = 36x54 schema constant. The
# DEPRECATED tuning.json `control_bar` / `door` entries are never
# read (this harness is self-contained: it reads tuning/levels from
# CLI paths and must not depend on the game's TTuning class, so the
# constants are restated here with identical values; the cross-check
# asserts identical door rects across all four implementations).
const FLOOR_Y := 720.0
const FALL_DEATH_Y := 760.0
const DOOR_W := 36.0
const DOOR_H := 54.0
# Rule 7 (v1.0.9 Lane A): floating main-floor slab exception — the
# official game's floors ARE floating slabs. Designation + bounds
# are IDENTICAL to tools/check_levels.py (main_floor_index /
# is_floating_slab) and godot/scripts/level_data.gd
# (_vis_main_floor_index / SLAB_*): widest solid rect (tie -> lowest
# top on screen), w >= 800, h >= 100, top in y 200..500. The three
# implementations must never drift. The planner needs no landing
# change for a slab: every solid rect is landable ground, and a slab
# edge is a fall-death edge because a flight whose feet pass
# FALL_DEATH_Y fails in _plan_flight, and the game dies the same way
# in _check_died (both verified, no floor-at-720 assumption anywhere
# in the planner — FLOOR_Y below is used only for pillar drop
# distance and the death threshold itself).
const SLAB_MIN_W := 800.0
const SLAB_MIN_H := 100.0
const SLAB_TOP_MIN_Y := 200.0
const SLAB_TOP_MAX_Y := 500.0
# V3 planning envelope (targets x 0.85): rise 45 / gap 80 / landing
# 48 / run-up 24. Rise gates the greedy mount window (PLAN_MAX_RISE);
# run-up is PLAN_MIN_RUNUP (already 24.0); gap/landing have no
# autopilot literal: gap capability emerges from the planner's exact
# trajectory simulation, and the landing minimum lives in the checker
# and the runtime validator.
const PLAN_MAX_RISE := 45.0


# Polish carve-out P-D3-2 (27 Nov 2026): the mount-window rise is 48 px
# on L009 and L014 only (official 48 px rises; the checker admits rise
# <= 48 there via RISE48_LEVELS), 45 px everywhere else. L014 is the
# DECISIONS.md item (travelling step y533 -> y530, rise 48 from the
# y578 ledge). L009 is included because the checker admits its 48 px
# step climbs and the planner must mount them to climb the staircase
# -- same scoped pattern, exact levels only. An empty level dict
# (callers that pass no level) falls back to the 45.0 const.
# Door 4 user decision D7-2 (27 Nov 2026): L020 added (official 48 px
# tower rises, DESIGN-SPEC §2.5/§7 D7-2). Mirrors the checker's
# RISE48_LEVELS -- the two must never drift. NOTE (pre-existing sync
# gap, NOT Door 4's to fix): the checker list and this list were
# already out of sync from Door 3 (checker 6 levels vs this list's 2);
# after D7-2 the checker holds 7 and this list 3. Do not claim the
# lists are in sync.
# Door 8 (29 Nov 2026): L038 added (official 48 px steps floor ->
# block -> mid bar, DESIGN-SPEC rev. 2.1 §6). The checker holds 9
# after D08; this list holds 5. The sync gap stands.
func _plan_max_rise(level: Dictionary) -> float:
	if str(level.get("id", "")) in ["L009", "L014", "L020", "L030", "L038"]:
		return 48.0
	return PLAN_MAX_RISE

# ---------------------------------------------------------------------------
# Harness physics bodies (fallback mode only; game mode reuses game code).
# ---------------------------------------------------------------------------

class HarnessPlayer extends CharacterBody2D:
	var tun: Dictionary = {}
	var input_dir: float = 0.0
	var jump_just: bool = false
	# Door 5 D7-D2: per-level super-launch (L024 only), mirroring
	# player.gd. Set by _build_harness_level from the level dict:
	# launch_velocity (per-level jump_velocity) + launch_rise.
	var has_launch_velocity: bool = false
	var launch_velocity: float = 0.0
	var launch_rise: float = 0.0
	# Door 27 D27-12 (12 Dec 2026): per-level run speed
	# (630 on L132 only), mirroring player.gd apply_level.
	# 0.0 = tuning run speed (frozen 243).
	var level_run_speed: float = 0.0
	var _launching: bool = false
	var _launch_left: float = 0.0
	var _launch_end: bool = false
	# Door 7 (28 Nov 2026): spring launch. Set by the autopilot when
	# the hero contacts a spring pad (harness mode only; game mode
	# launches in the real runtime). spring_just is consumed on the
	# next physics frame exactly like jump_just; spring_launch_rise
	# (> 0) suspends gravity like the Door-5 super-launch.
	var spring_just: bool = false
	var spring_launch_v: float = 0.0
	var spring_launch_rise: float = 0.0
	# Door 8 D8-12 (29 Nov 2026): per-level fall gravity (L036-L040
	# only, shipped 1950). 0.0 = frozen gravity (3110) for both rise
	# and fall. Mirrors player.gd: the fall gravity applies only
	# while the hero is FALLING (velocity.y > 0); the jump rise
	# always uses the frozen gravity, so the rise stays ~52 px.
	var fall_gravity: float = 0.0
	# Door 12 D12 (01 Dec 2026): per-level flap (L056-L060 only),
	# mirroring player.gd's apply_level. No flap record = frozen
	# jump (flap_enabled false). flap_fly_speed caps the AIRBORNE
	# horizontal speed (205); flap_velocity is the flap/jump
	# velocity (620, a magnitude -- the launch is UP).
	var flap_enabled: bool = false
	# Door 28 D28-12: jetpack mirror (L136-L140).
	var jetpack_enabled: bool = false
	var jetpack_fly_speed: float = 180.0
	var jump_held: bool = false
	var flap_fly_speed: float = 205.0
	var flap_velocity: float = 620.0
	# Door 13 D13 (01 Dec 2026): per-level gravity flip
	# (L061-L065 only), mirroring player.gd's apply_level. No
	# gravity_flip record = frozen jump (gravity_flip_enabled
	# false). gravity_flip_rise_cap caps the flipped rise speed
	# (900). gravity_flipped is the live toggle state; the
	# up_direction flip makes is_on_floor() read ceiling
	# undersides as floor, so the hero stands/runs upside-down
	# on ceilings at the frozen 243 px/s.
	var gravity_flip_enabled: bool = false
	var gravity_flip_rise_cap: float = 900.0
	var gravity_flipped: bool = false
	# Door 9 (29 Nov 2026): dynamic hero size, mirroring
	# player.gd exactly (same formulas, same anchors, same rates
	# in runtime units -- the harness level builder converts the
	# 360-space record rates/caps on apply, like platform_node.gd
	# does). pw/ph are the LIVE size (15x39 normal); the autopilot
	# driver reads them via _hero_pw()/_hero_ph(). _scale_step runs
	# before move_and_slide, like the real player.
	var pw: float = 15.0
	var ph: float = 39.0
	var _base_pw: float = 15.0
	var _base_ph: float = 39.0
	var scale_mode: String = ""
	var scale_anchor: String = "centre"
	var scale_rate_h: float = 0.0
	var scale_rate_w: float = 0.0
	var scale_rate: float = 0.0
	var scale_cap_h: float = -1.0
	var scale_cap_w: float = -1.0
	var scale_shrink_rate: float = 1560.0
	var scale_shrink_on_jump: bool = true
	var scale_launch_velocity: float = 0.0
	var scale_launch_x0: float = 0.0
	var scale_launch_x1: float = 0.0
	var _scale_shrinking: bool = false
	var _scale_grow_w0: float = 0.0
	var _scale_grow_h0: float = 0.0
	var jump_started_this_frame: bool = false

	func apply_scale_dict(d: Dictionary) -> void:
		var mode: String = str(d.get("mode", ""))
		if mode == "":
			return
		# A pad touch never cancels an in-progress shrink (mirror
		# of player.gd: the wide hero's body still overlaps the
		# pad mid-jump and the poll re-applies every frame).
		if scale_mode == mode:
			return
		_scale_shrinking = false
		scale_mode = mode
		scale_rate_h = float(d.get("rate_h", 0.0)) * 60.0
		scale_rate_w = float(d.get("rate_w", 0.0)) * 60.0
		scale_rate = float(d.get("rate", 0.0)) * 60.0
		var ch: Variant = d.get("cap_h", null)
		scale_cap_h = -1.0 if ch == null else float(ch) * 2.0
		var cw: Variant = d.get("cap_w", null)
		scale_cap_w = -1.0 if cw == null else float(cw) * 2.0
		var sr: Variant = d.get("shrink_rate_h", d.get("shrink_rate_w", 26.0))
		scale_shrink_rate = float(sr) * 60.0
		scale_shrink_on_jump = bool(d.get("shrink_on_jump", false))
		scale_launch_velocity = float(d.get("launch_velocity", 0.0))
		var lx: Variant = d.get("launch_x", null)
		if lx is Array and (lx as Array).size() == 2:
			scale_launch_x0 = float((lx as Array)[0])
			scale_launch_x1 = float((lx as Array)[1])
		_scale_grow_w0 = pw
		_scale_grow_h0 = ph
		if mode == "stretch_horizontal":
			scale_anchor = str(d.get("anchor", "centre"))
		elif mode == "grow" and scale_cap_w >= 0.0:
			scale_anchor = "centre"
		else:
			scale_anchor = "feet"

	func scale_is_enlarged() -> bool:
		return pw > _base_pw + 0.5 or ph > _base_ph + 0.5

	func scale_is_normal() -> bool:
		return absf(pw - _base_pw) <= 2.0 and absf(ph - _base_ph) <= 2.0

	func set_scale_launch(v: float, x0: float, x1: float) -> void:
		scale_launch_velocity = v
		scale_launch_x0 = x0
		scale_launch_x1 = x1

	func start_scale_shrink() -> void:
		if scale_is_enlarged():
			_scale_shrinking = true

	func _reset_scale() -> void:
		scale_mode = ""
		scale_anchor = "centre"
		scale_rate_h = 0.0
		scale_rate_w = 0.0
		scale_rate = 0.0
		scale_cap_h = -1.0
		scale_cap_w = -1.0
		_scale_shrinking = false
		scale_shrink_on_jump = true
		scale_launch_velocity = 0.0
		scale_launch_x0 = 0.0
		scale_launch_x1 = 0.0
		_resize_scale(_base_pw, _base_ph)

	func _resize_scale(new_pw: float, new_ph: float) -> void:
		var feet: float = global_position.y + ph * 0.5
		var left: float = global_position.x - pw * 0.5
		var cx: float = global_position.x
		pw = new_pw
		ph = new_ph
		# Door 9 D9-30b: a SHRINK is always centre-anchored
		# (centre-x + feet fixed), regardless of the growth
		# anchor -- the official C ledge shrink (f2167-2172)
		# shows the left edge moving right, not fixed, and a
		# left-anchored shrink on the 220 px ledge would pull
		# the 235 px body off into the pit.
		var a: String = "centre" if _scale_shrinking else scale_anchor
		if a == "feet":
			global_position.y = feet - ph * 0.5
			global_position.x = cx
		elif a == "left":
			global_position.x = left + pw * 0.5
			global_position.y = feet - ph * 0.5
		else:
			global_position.x = cx
			global_position.y = feet - ph * 0.5
		# The harness shape is rebuilt by _sync_scale_shape (the
		# collision shape must match pw/ph, like the real player).
		_sync_scale_shape()

	func _sync_scale_shape() -> void:
		for ch in get_children():
			if ch is CollisionShape2D and (ch as CollisionShape2D).shape is RectangleShape2D:
				((ch as CollisionShape2D).shape as RectangleShape2D).size = Vector2(pw, ph)

	func _scale_step(delta: float) -> void:
		if _scale_shrinking:
			var step: float = scale_shrink_rate * delta
			var npw: float = maxf(pw - step, _base_pw)
			var nph: float = maxf(ph - step, _base_ph)
			_resize_scale(npw, nph)
			if is_equal_approx(pw, _base_pw) and is_equal_approx(ph, _base_ph):
				_scale_shrinking = false
				scale_mode = ""
			return
		if scale_mode == "":
			return
		match scale_mode:
			"stretch_vertical":
				if scale_cap_h < 0.0 or ph < scale_cap_h:
					var nph: float = ph + scale_rate_h * delta
					if scale_cap_h >= 0.0:
						nph = minf(nph, scale_cap_h)
					_resize_scale(pw, nph)
			"grow_uniform":
				if scale_cap_h < 0.0 or ph < scale_cap_h:
					var nph: float = ph + scale_rate * delta
					if scale_cap_h >= 0.0:
						nph = minf(nph, scale_cap_h)
					var npw: float = _base_pw + 0.85 * (nph - _base_ph)
					if scale_cap_w >= 0.0:
						npw = minf(npw, scale_cap_w)
					_resize_scale(npw, nph)
			"stretch_horizontal":
				if scale_cap_w < 0.0 or pw < scale_cap_w:
					var npw2: float = pw + scale_rate_w * delta
					if scale_cap_w >= 0.0:
						npw2 = minf(npw2, scale_cap_w)
					_resize_scale(npw2, ph)
			"shrink":
				if scale_cap_h >= 0.0 and ph > scale_cap_h:
					var nph2: float = ph + scale_rate_h * delta
					nph2 = maxf(nph2, scale_cap_h)
					var npw3: float = _base_pw * nph2 / _base_ph
					_resize_scale(npw3, nph2)
			"grow":
				if scale_cap_h >= 0.0:
					if ph < scale_cap_h:
						var nph3: float = ph + scale_rate * delta
						_resize_scale(pw, minf(nph3, scale_cap_h))
				elif scale_cap_w >= 0.0:
					# Width-led (E lower): height anchored to the
					# NORMAL height -- D9-33 (mirrors player.gd).
					if pw < scale_cap_w:
						var npw4: float = pw + scale_rate_w * delta
						npw4 = minf(npw4, scale_cap_w)
						var nph4: float = _base_ph + (npw4 - _base_pw) * 7.0 / 258.0
						_resize_scale(npw4, nph4)

	func _physics_process(delta: float) -> void:
		# Instant start/stop, matching the game player (player.gd
		# sets velocity.x = dir * run_speed every frame; tuning
		# acceleration / air_control are planner-sim only, never
		# read by the game player).
		# Door 12 D12: airborne on a flap level the horizontal cap
		# is the fly speed (205), not the run speed (243) --
		# mirrors player.gd (243 on a perch, 205 in the air).
		var hspeed: float = float(tun["run_speed"])
		# Door 27 D27-12: per-level run speed overrides the
		# tuning value (L132 runs 630; mirrors player.gd).
		if level_run_speed > 0.0:
			hspeed = level_run_speed
		if flap_enabled and not is_on_floor():
			hspeed = flap_fly_speed
		if jetpack_enabled and (not is_on_floor() or jump_held):
			hspeed = jetpack_fly_speed
		velocity.x = input_dir * hspeed
		if jetpack_enabled:
			# Door 28 D28-12 envelope mirror: g2000 thrust4000
			# caps -320/+270, held jump = thrust, no impulse.
			var acc := 2000.0 - (4000.0 if jump_held else 0.0)
			velocity.y = clampf(velocity.y + acc * delta, -320.0, 270.0)
			jump_just = false
		elif gravity_flipped:
			# Door 13 D13: flipped gravity pulls UP at the frozen
			# 3110, capped at -rise_speed_px_s (900) -- mirrors
			# player.gd exactly (unconditional on groundedness:
			# the upward pull is what holds the hero against a
			# ceiling underside). Runs before the launch/grounded
			# branches, like the real player.
			velocity.y = maxf(velocity.y - float(tun["gravity"]) * delta,
					-gravity_flip_rise_cap)
		elif _launching:
			# D7-D2: gravity suspended during the launch rise
			# (player.gd). The final frame is clamped so the total
			# rise is exactly launch_rise, then velocity.y is
			# released to 0 after the move.
			var step: float = -velocity.y * delta
			if step >= _launch_left:
				velocity.y = -_launch_left / delta
				_launch_left = 0.0
				_launching = false
				_launch_end = true
			else:
				_launch_left -= step
		elif is_on_floor():
			# Grounded: no gravity accumulation (matches docs pattern and
			# avoids instant max-fall-speed when walking off a ledge).
			if velocity.y > 0.0:
				velocity.y = 0.0
		else:
			# Door 8 D8-12: door-wide fall gravity -- a FALLING
			# hero (velocity.y > 0) falls at fall_gravity (1950)
			# instead of the frozen 3110; the rise uses the frozen
			# gravity, so the rise stays ~52 px. Mirrors player.gd
			# exactly (same sign rule: only when falling).
			var g: float = float(tun["gravity"])
			if fall_gravity > 0.0 and velocity.y > 0.0:
				g = fall_gravity
			velocity.y = minf(velocity.y + g * delta,
					float(tun["max_fall_speed"]))
		# Door 13 D13: the gravity-flip toggle is checked FIRST,
		# before the spring/grounded/flap jump branches (mirrors
		# player.gd). On a flip level ANY jump toggles gravity --
		# up-flip velocity.y = jump_velocity (-570), down-flip
		# +570 -- and it is available mid-air (the L061
		# drop-through flip-up at x689 fires while falling).
		# The toggle also flips up_direction, so is_on_floor()
		# reads ceiling undersides as floor.
		if jump_just and gravity_flip_enabled:
			gravity_flipped = not gravity_flipped
			up_direction = Vector2(0, 1) if gravity_flipped \
					else Vector2(0, -1)
			velocity.y = float(tun["jump_velocity"]) if gravity_flipped \
					else -float(tun["jump_velocity"])
			jump_started_this_frame = true
		elif spring_just and is_on_floor():
			# Door 7: a spring launch replaces the jump this frame
			# (the driver never jumps from a contact spring — the
			# pad launches on contact; a rideable-spring jump is
			# translated to spring_just by _set_drive).
			# D7 recheck fix round 1 (M1): spring_launch_v is a
			# MAGNITUDE (|vy|, first-move px/s) — the launch is
			# UP, so negate it. The old positive assignment pushed
			# the hero DOWN into the pad and the harness NEVER
			# launched on a contact spring (harness L031 FAIL:
			# hero waits on the pad forever, launched=false).
			velocity.y = -spring_launch_v
			if spring_launch_rise > 0.0:
				_launching = true
				_launch_left = spring_launch_rise + velocity.y * delta
			spring_just = false
		elif jump_just and is_on_floor():
			# Door 9 D9-22/D9-28a/D9-30: jumping while enlarged
			# shrinks toward normal -- only when the hero is TALL
			# (ph > 41) and the active scale record has
			# shrink_on_jump true. A merely-wide hero (ph 39)
			# does not shrink on a floor jump (C/D climb jumps).
			if scale_is_enlarged() and scale_shrink_on_jump \
					and ph > _base_ph + 2.0:
				_scale_shrinking = true
			jump_started_this_frame = true
			# Door 9 D9-24: the E climb launch -- jumping from
			# the lower floor inside launch_x launches at -1140
			# instead of the frozen jump.
			# Door 12 D12: on a flap level the grounded jump IS a
			# flap (v0 -620, rise 62) -- mirrors player.gd.
			if flap_enabled:
				velocity.y = -flap_velocity
			elif scale_launch_velocity > 0.0 \
					and global_position.x >= scale_launch_x0 \
					and global_position.x <= scale_launch_x1:
				velocity.y = -scale_launch_velocity
			else:
				velocity.y = launch_velocity if has_launch_velocity \
					else float(tun["jump_velocity"])
				if launch_rise > 0.0:
					_launching = true
					# Charge the jump frame's own step (player.gd fix).
					_launch_left = launch_rise + velocity.y * delta
		elif jump_just and not is_on_floor() \
				and scale_mode == "stretch_horizontal" and pw > 100.0:
			# Door 9 D9-25 (C bounce): a wide hero can re-jump
			# mid-air; each re-jump gives the frozen ~57 px rise.
			# A re-jump never shrinks (only floor jumps do).
			velocity.y = float(tun["jump_velocity"])
			jump_started_this_frame = true
		elif jump_just and not is_on_floor() and flap_enabled:
			# Door 12 D12: unlimited mid-air flaps on the frozen
			# jump ballistics -- no ground check, no limit, no
			# rate limit (mirrors player.gd). Each flap resets vy
			# to -620, so chained flaps hold altitude.
			velocity.y = -flap_velocity
			jump_started_this_frame = true
		jump_just = false
		# Door 9: advance growth/shrink before the move (the shape
		# resize must be in place when move_and_slide runs).
		_scale_step(delta)
		move_and_slide()
		# Door 13 D13: level-top clamp -- the top (y52) is not a
		# body, so the clamp holds the flipped hero there (feet
		# 91) and zeroes the upward velocity. Mirrors player.gd.
		if gravity_flipped and global_position.y - ph * 0.5 < 52.0:
			global_position.y = 52.0 + ph * 0.5
			if velocity.y < 0.0:
				velocity.y = 0.0
		if _launch_end:
			velocity.y = 0.0
			_launch_end = false


class MovingPlatform extends AnimatableBody2D:
	var rest: Vector2 = Vector2.ZERO
	var offset: Vector2 = Vector2.ZERO
	var period: float = 2.0
	var elapsed: float = 0.0
	var plat_size: Vector2 = Vector2.ZERO
	# Fix cycle 2 (27 Nov 2026, F3): hero-triggered one-way mover mirror
	# of platform_node.gd P-D3-3/P-D3-10. When has_trigger, the node
	# waits at rest until `triggered` is set (by _update_triggers when
	# the live hero-x crosses trigger_x), then travels one-way over
	# period/2 with the sine-half profile and latches at the far end.
	# The travel profile is the first half of the clock sine, so a
	# triggered mover's position during travel is identical to the old
	# clock-driven step's first half-swing; only the start is gated.
	var trigger_x: float = 0.0
	var has_trigger: bool = false
	var triggered: bool = false
	var move_t: float = 0.0
	var move_done: bool = false
	# D7-D1 (Door 6, 28 Nov 2026): clock-driven one-way mirror of
	# platform_node.gd. Optional fields, carried by
	# _build_harness_level: move_mode "oneway", rest_a, travel,
	# rest_b, return (seconds; sum == period). Absent = sine.
	var move_mode: String = ""
	var rest_a: float = 0.0
	var travel: float = 0.0
	var rest_b: float = 0.0
	var return_dur: float = 0.0

	func _physics_process(delta: float) -> void:
		if has_trigger:
			if not triggered:
				position = rest
				constant_linear_velocity = Vector2.ZERO
				return
			if move_done:
				position = rest + offset
				constant_linear_velocity = Vector2.ZERO
				return
			move_t += delta
			var dur: float = period * 0.5 if period > 0.0 else 4.0
			var u: float = clampf(move_t / dur, 0.0, 1.0)
			var f: float = 0.5 - 0.5 * cos(PI * u)
			var target: Vector2 = rest + offset * f
			constant_linear_velocity = (target - position) / maxf(delta, 0.0001)
			position = target
			if u >= 1.0:
				move_done = true
				position = rest + offset
			return
		if move_mode == "oneway":
			# D7-D1 profile mirror: rest_a (f=0) -> linear travel
			# to f=1 over `travel` -> rest_b (f=1) -> linear return
			# to f=0 over `return_dur`; a 0.0 return is an instant
			# reset (the phase wraps and f jumps 1 -> 0 in one
			# frame). A reset teleports the platform up to 766 px in
			# one frame. The shipped runtime does NOT carry the hero
			# (carry probe, 28 Nov 2026), so the harness must not
			# fling him with the teleport velocity: on a
			# discontinuous jump (> 20 px/frame; smooth one-way
			# motion is at most ~5.3 px/frame) the carry velocity is
			# ZERO and only the position jumps.
			elapsed += delta
			var p2: float = fposmod(elapsed, period)
			var f3: float = 0.0
			if p2 < rest_a:
				f3 = 0.0
			elif travel > 0.0 and p2 < rest_a + travel:
				f3 = (p2 - rest_a) / travel
			elif p2 < rest_a + travel + rest_b:
				f3 = 1.0
			elif return_dur > 0.0:
				f3 = 1.0 - (p2 - rest_a - travel - rest_b) / return_dur
			else:
				f3 = 0.0
			var target3: Vector2 = rest + offset * f3
			if (target3 - position).length() > 20.0:
				constant_linear_velocity = Vector2.ZERO
			else:
				constant_linear_velocity = (target3 - position) / maxf(delta, 0.0001)
			position = target3
			return
		elapsed += delta
		var f2: float = 0.5 - 0.5 * cos(TAU * elapsed / period)
		var target2: Vector2 = rest + offset * f2
		constant_linear_velocity = (target2 - position) / maxf(delta, 0.0001)
		position = target2


# Door 9 D9-26 (29 Nov 2026): harness mirror of the L043 sliding
# panel (platform_node.gd _d9_43_panel_step). Clock-driven from
# level start: EXTENDED 4.5 s -> REST 0.95 s -> retract 250 px/s
# -> RETRACTED until respawn. The shape moves/resizes (no velocity
# -- the real node moves the shape rect only, it does not carry the
# hero). Normal: left edge sweeps 356 -> 530, right edge fixed
# 1054. Mirrored: right edge sweeps 924 -> 750, left edge fixed
# 226. The driver waits for RETRACTED before crossing wide.
class ScalePanel extends AnimatableBody2D:
	var shape: CollisionShape2D = null
	var plat_size: Vector2 = Vector2.ZERO
	var elapsed: float = 0.0
	var state: int = 0  # 0 EXTENDED, 1 REST, 2 RETRACTING, 3 RETRACTED
	var live_left: float = 336.0
	var live_w: float = 718.0
	var top: float = 534.0
	var mirrored: bool = false

	# Respawn reset (mirrors platform_node.gd reset_state):
	# clock to zero, EXTENDED rect (left 336 / 226 mirrored,
	# w 718), shape applied. The panel starts EXTENDED -- the
	# REST rect (left 356, w 698) opens a 20 px gap to the
	# bottom floor (x336-356) that kills the hero walking left.
	func reset_panel() -> void:
		elapsed = 0.0
		state = 0
		if mirrored:
			live_left = 226.0
		else:
			live_left = 336.0
		live_w = 718.0
		_apply_shape()

	func _physics_process(delta: float) -> void:
		elapsed += delta
		if state == 0:
			if elapsed >= 4.5:
				state = 1
				# Snap to the REST rect (the 20 px EXTENDED
				# overhang retracts when the rest starts).
				if mirrored:
					live_left = 226.0
				else:
					live_left = 356.0
				live_w = 698.0
		elif state == 1:
			if elapsed >= 5.45:
				state = 2
		elif state == 2:
			var step: float = 250.0 * delta
			if not mirrored:
				live_left = minf(live_left + step, 530.0)
				live_w = 1054.0 - live_left
				if live_left >= 530.0:
					state = 3
			else:
				var right: float = live_left + live_w
				right = maxf(right - step, 750.0)
				live_w = right - live_left
				if right <= 750.0:
					state = 3
		_apply_shape()
		# state 3 (RETRACTED): static until respawn.

	func _apply_shape() -> void:
		if shape != null and shape.shape is RectangleShape2D:
			(shape.shape as RectangleShape2D).size = Vector2(live_w, plat_size.y)
		position = Vector2(live_left + live_w * 0.5, top + plat_size.y * 0.5)
		constant_linear_velocity = Vector2.ZERO

	func live_rect() -> Rect2:
		return Rect2(live_left, top, live_w, plat_size.y)

	func is_retracted() -> bool:
		return state == 3


class DashedPlatform extends StaticBody2D:
	var period: float = 2.0
	var phase: float = 0.0
	var on_time: float = 1.0
	var elapsed: float = 0.0
	var solid_now: bool = true
	var shape: CollisionShape2D = null
	var plat_size: Vector2 = Vector2.ZERO

	func _physics_process(delta: float) -> void:
		elapsed += delta
		var solid: bool = fposmod(elapsed - phase, period) < on_time
		if solid != solid_now:
			solid_now = solid
			shape.set_deferred("disabled", not solid)
			set_deferred("collision_layer", 2 if solid else 0)


class FallingPlatform extends StaticBody2D:
	var stand_time: float = 0.5
	# R-5 (Door-4 recheck-fix, 27 Nov 2026): per-platform sink rate,
	# read from the level dict's optional `sink_rate` (160..800,
	# falling/tilting only; default 160). Mirror of TTPlatform.
	var sink_speed: float = 160.0
	var stood_time: float = 0.0
	var stood: bool = false
	var falling: bool = false
	var shape: CollisionShape2D = null
	var plat_size: Vector2 = Vector2.ZERO

	func _physics_process(delta: float) -> void:
		if falling:
			# Fix 2 mirror of TTPlatform: constant sink DOWN at
			# sink_speed, no acceleration — same motion as the shipped
			# game code. R-5: sink_speed comes from the level dict's
			# optional `sink_rate` (L018: 600), default 160.
			position.y += sink_speed * delta
			return
		# Stand timer latches: stepping off does not reset it (trap-like).
		if stood:
			stood_time += delta
			if stood_time >= stand_time:
				falling = true
				shape.set_deferred("disabled", true)
				set_deferred("collision_layer", 0)
		stood = false


# Schema v5 (Door 1 Option B): harness mirror of TTPlatform's
# collapsing branch. The collision rect shrinks from the left at
# sweep_speed once `triggered` (set by _update_triggers when the
# hero-x crosses trigger_x); collision is disabled when the front
# reaches the right edge. Do NOT reuse FallingPlatform: the sweep is
# a different motion from a whole-rect sink.
class CollapsingPlatform extends StaticBody2D:
	var trigger_x: float = 0.0
	var sweep_speed: float = 333.0
	var rest_left: float = 0.0
	var rest_right: float = 0.0
	var front: float = 0.0
	var triggered: bool = false
	var stood: bool = false
	var shape: CollisionShape2D = null
	var plat_size: Vector2 = Vector2.ZERO
	var _t: float = 0.0

	func _physics_process(delta: float) -> void:
		if not triggered:
			return
		_t += delta
		front = minf(rest_left + sweep_speed * _t, rest_right)
		var w: float = rest_right - front
		if w <= 0.0:
			if shape != null:
				shape.set_deferred("disabled", true)
			set_deferred("collision_layer", 0)
		else:
			position = Vector2(front + w * 0.5, position.y)
			if shape != null and shape.shape is RectangleShape2D:
				(shape.shape as RectangleShape2D).size = Vector2(w, plat_size.y)
			set_meta("plat_size", Vector2(w, plat_size.y))
		stood = false


class HangingPillar extends AnimatableBody2D:
	var rest_pos: Vector2 = Vector2.ZERO
	var period: float = 0.0  # 0 = triggered, not periodic
	var phase: float = 0.0
	var drop_speed: float = 700.0
	var drop_dist: float = 0.0
	var elapsed: float = 0.0
	var triggered: bool = false
	var landed: bool = false
	var lethal_now: bool = false
	var plat_size: Vector2 = Vector2.ZERO

	func _physics_process(delta: float) -> void:
		elapsed += delta
		if period > 0.0:
			var drop_time: float = drop_dist / maxf(drop_speed, 1.0)
			var hang_time: float = maxf(0.0, period - drop_time - 1.0)
			var cyc: float = fposmod(elapsed - phase, period)
			if cyc < hang_time:
				position.y = rest_pos.y
				lethal_now = false
			elif cyc < hang_time + drop_time:
				position.y = rest_pos.y + drop_speed * (cyc - hang_time)
				lethal_now = true
			else:
				var frac: float = (cyc - hang_time - drop_time) / 1.0
				position.y = rest_pos.y + drop_dist * (1.0 - minf(1.0, frac))
				lethal_now = true
		elif triggered and not landed:
			lethal_now = true
			position.y += drop_speed * delta
			if position.y >= rest_pos.y + drop_dist:
				position.y = rest_pos.y + drop_dist
				landed = true
				# Landed pillar stays down; overlap = crushed (lethal).
				lethal_now = true


# Door 7 (28 Nov 2026): harness mirror of TTPlatform's `spring`
# kind (DESIGN-SPEC rev. 2 §2/§8). A contact spring (static / piston /
# column / hanging) launches on contact — the autopilot sets
# HarnessPlayer.spring_just when the hero lands on it (see
# _update_springs); a rideable spring (ferry / glider) carries the
# hero and a jump from it is translated to spring_just by _set_drive.
# Motion flags (boarded / appeared / slid_trigger / ferry_at_far /
# rack_offset) are set by the autopilot each frame, mirroring
# platform_node.gd's own triggers; this node only integrates the
# motion, so the shared rack state lives in the autopilot, not here.
class SpringPlatform extends AnimatableBody2D:
	var kind: String = "spring"
	var spring_subtype: String = ""
	var launch_velocity: float = 1093.0
	var extension: float = 0.0
	var spring_hidden: bool = false
	var trigger_x: float = 0.0
	var column_x: float = 0.0
	var column_w: float = 0.0
	var column_top: float = 0.0
	var rest_x: float = 0.0
	var far_x: float = 0.0
	var speed_right: float = 150.0
	var speed_left: float = 300.0
	var dock_x: float = 0.0
	var appear_x: float = 0.0
	var glide_speed: float = 150.0
	var left_x: float = 0.0
	var slide_speed: float = 240.0
	var block_x: float = 0.0
	var block_w: float = 0.0
	var block_bottom: float = 0.0
	var rack_step: float = 48.0
	var rack_speed: float = 240.0
	var rest: Vector2 = Vector2.ZERO
	var plat_size: Vector2 = Vector2.ZERO
	var shape: CollisionShape2D = null
	# Autopilot-set flags (reset per attempt in _reset_attempt_state).
	var appeared: bool = false
	var boarded: bool = false
	var slid_trigger: bool = false
	var ferry_at_far: bool = false
	var rack_offset: float = 0.0
	# Runtime mirror flag (nightmare sets -1): the ferry return
	# endpoint mirrors with it (rest - 48*sweep_dir).
	var sweep_dir: float = 1.0
	# Own state.
	var ferry_state: int = 0  # 0 rest-or-merged-left, 1 to far, 2 back past rest to merged-left
	var at_far: bool = false
	var glider_state: int = 0  # 0 hidden, 1 gliding, 2 docked
	var piston_ext: float = 0.0
	var impulsed: bool = false
	var _leave_t: float = -1.0
	var _t: float = 0.0

	func _physics_process(delta: float) -> void:
		_t += delta
		if spring_hidden and not appeared:
			return
		match spring_subtype:
			"piston":
				if boarded:
					_leave_t = -1.0
					if piston_ext < extension:
						var rate: float = extension / 0.6 if extension > 0.0 else 0.0
						piston_ext = minf(extension, piston_ext + rate * delta)
						constant_linear_velocity = Vector2(0.0, -rate)
						position.y = rest.y - piston_ext
					else:
						constant_linear_velocity = Vector2.ZERO
				else:
					# D7 recheck fix round 1 (R-5): the extended
					# column HOLDS until respawn — no retract
					# (the old 0.7 s retract is removed; the pad
					# stays at rest.y - piston_ext).
					constant_linear_velocity = Vector2.ZERO
			"ferry":
				var far_c: Vector2 = Vector2(far_x + plat_size.x * 0.5, rest.y)
				if ferry_state == 0:
					if boarded:
						ferry_state = 1
					constant_linear_velocity = Vector2.ZERO
				elif ferry_state == 1:
					var tgt: Vector2 = far_c
					if (tgt - position).length() > 20.0:
						constant_linear_velocity = Vector2.ZERO
					else:
						constant_linear_velocity = (tgt - position) / maxf(delta, 0.0001)
					position = position.move_toward(tgt, speed_right * delta)
					if position.is_equal_approx(tgt):
						at_far = true
						ferry_state = 2
				elif ferry_state == 2:
					# D7 recheck fix round 3 (M4): the return slides
					# past rest to the merged-left endpoint (rest -
					# 48 px toward the left block, mirrored by
					# sweep_dir) and stays — no snap, no hide.
					# Mirrors platform_node.gd
					# SPRING_FERRY_RETURN_LEFT; the old teleport
					# return (snap to rest within 10 px) was built
					# on the pass-1 misreading. The harness has no
					# draw, so there is no one-frame hide to model;
					# the respawn reset puts the ferry straight back
					# at rest, as before.
					var tgt2: Vector2 = Vector2(rest_x - 48.0 * sweep_dir + plat_size.x * 0.5, rest.y)
					if (tgt2 - position).length() > 20.0:
						constant_linear_velocity = Vector2.ZERO
					else:
						constant_linear_velocity = (tgt2 - position) / maxf(delta, 0.0001)
					position = position.move_toward(tgt2, speed_left * delta)
					if position.is_equal_approx(tgt2):
						at_far = false
						ferry_state = 0
			"glider":
				if glider_state == 0:
					if ferry_at_far:
						glider_state = 1
					constant_linear_velocity = Vector2.ZERO
				elif glider_state == 1:
					var tgt3: Vector2 = Vector2(dock_x + plat_size.x * 0.5, rest.y)
					if (tgt3 - position).length() > 20.0:
						constant_linear_velocity = Vector2.ZERO
					else:
						constant_linear_velocity = (tgt3 - position) / maxf(delta, 0.0001)
					position = position.move_toward(tgt3, glide_speed * delta)
					if position.is_equal_approx(tgt3):
						glider_state = 2
				else:
					constant_linear_velocity = Vector2.ZERO
			"column":
				if slid_trigger:
					var tgt4: Vector2 = Vector2(left_x + plat_size.x * 0.5, rest.y)
					if (tgt4 - position).length() > 20.0:
						constant_linear_velocity = Vector2.ZERO
					else:
						constant_linear_velocity = (tgt4 - position) / maxf(delta, 0.0001)
					position = position.move_toward(tgt4, slide_speed * delta)
				else:
					constant_linear_velocity = Vector2.ZERO
			"hanging":
				constant_linear_velocity = Vector2.ZERO
				position.x = rest.x + rack_offset
			_:
				constant_linear_velocity = Vector2.ZERO


# ---------------------------------------------------------------------------
# Main script
# ---------------------------------------------------------------------------

var _args: Dictionary = {}
var _tun: Dictionary = {}
var _player_cfg: Dictionary = {}

# Per-attempt state.
var _elapsed: float = 0.0
var _prev_feet_x: float = 0.0
var _trig_times: Dictionary = {}
# Fix cycle 2 (27 Nov 2026, F3): triggered-`moving` mirror state.
# _mover_trig: rest-rect key -> _elapsed at which the live hero-x first
# crossed the platform's trigger_x (recorded by _update_triggers, same
# crossing test as hazards/collapsing sections). _mover_nodes:
# platform index -> harness MovingPlatform node (triggered flag set by
# _update_triggers). Both reset per attempt in _reset_attempt_state.
var _mover_trig: Dictionary = {}
var _mover_nodes: Dictionary = {}
var _collapse_trig: Dictionary = {}  # schema v5: platform idx -> trigger elapsed
var _collapse_nodes: Dictionary = {}  # schema v5: platform idx -> CollapsingPlatform
# Door 7 (28 Nov 2026): spring state. _spring_nodes: platform idx ->
# harness SpringPlatform node. _spring_live_nodes: platform idx ->
# live node in EITHER mode (game: TTPlatform nodes found under the
# built level; harness: the _spring_nodes values). _spring_route:
# BFS waypoint list for the level (see _spring_route_for). _spring_wp:
# index of the current waypoint. _spring_launch_pending: set by the
# spring driver when it jumps from a rideable spring; _set_drive
# translates it to HarnessPlayer.spring_just in harness mode.
# _spring_rack_*: shared E-rack state (autopilot-owned, like the
# runtime's platform_node statics). _spring_floor_prev: the spring
# node the hero stood on last frame (contact detection).
var _spring_nodes: Dictionary = {}
var _spring_live_nodes: Dictionary = {}
var _spring_route: Array = []
var _spring_wp: int = 0
var _spring_launch_pending: Dictionary = {}
var _spring_launched: bool = false
var _spring_ride_launched: bool = false  # jumped from a rideable spring
var _spring_wp_since: float = 0.0
var _spring_drop_dir: float = 0.0
var _spring_drop_top: float = 0.0  # _elapsed when _spring_wp last changed
var _spring_approach_wp: int = -1  # waypoint the cached approach point belongs to
var _spring_approach_x: float = 0.0  # cached solid-waypoint entry point
var _spring_launch_pad: int = -1
var _spring_launch_v: float = 1067.0  # launch-time |vy|, FIRST-MOVE magnitude (D7 recheck fix round 1, M1/M3: a nominal 1093 launch moves 1067.08 px/s on its first frame, rise 192.1 px)
var _spring_launch_pos: Vector2 = Vector2.ZERO  # feet at launch (stable sim origin)
var _spring_rack_target: float = 0.0
var _spring_rack_offset: float = 0.0
var _spring_rack_ever_contacted: bool = false  # H-R1: a pad contact latches the rack (no return)
var _spring_rack_return_pending: bool = false  # shift fired with no prior contact; arm the return on completion
var _spring_rack_return_at: float = -1.0  # _elapsed time for the armed return; -1 = none
var _spring_rack_passed: Dictionary = {}  # platform index -> bool: approach shift fired this attempt
var _spring_floor_prev: Object = null
var _spring_air_prev: bool = false
# Door 8 warp state (29 Nov 2026, DESIGN-SPEC rev. 2.1 §2/§8).
# _warp_live_nodes: platform idx -> TTPlatform (game mode only;
# harness mode has no warp bodies, so the driver reads data rects
# and the teleport never fires -- harness D08 is record-only).
# _warp_runtime: the TTRuntime node (game mode), read for the
# public `teleporting` flag. _warp_was_teleporting: previous
# frame's flag, for the teleport-start transition (the warp
# waypoint advances when the teleport starts, so the driver then
# steers the post-exit fall to the landing waypoint).
var _warp_live_nodes: Dictionary = {}
var _warp_route: Array = []
var _warp_wp: int = 0
var _warp_wp_since: float = 0.0
# Door 9 (29 Nov 2026): scale driver state -- a per-level scripted
# state machine (like the warp driver). Reset every attempt in
# _reset_attempt_state.
var _scale_state: int = 0
var _scale_state_since: float = 0.0
var _scale_jump_t: float = -1.0
# Door 10 (30 Nov 2026): door driver state -- a per-level scripted
# state machine (like the scale driver). Reset every attempt in
# _reset_attempt_state. The driver reads the runtime's live door
# state (door_state / door_cx / door_active / door_win_allowed /
# train_count / train_sink_top) through _game_node in game mode;
# harness mode has no moving-door model, so the driver returns {}
# there (harness D10 is record-only, not gated). _door_cycles
# counts the L046 blink-home teleports (the driver's own count --
# the runtime's attempt counter is private). No 15 s timeout
# reset (unlike the scale driver): the L046 route takes ~10 s
# and the L050 wait ~11 s, and a reset would desync the driver's
# cycle count from the runtime's attempt counter; the 60 s
# per-level limit is the safety net.
var _door_state: int = 0
var _door_state_since: float = 0.0
var _door_cycles: int = 0
var _warp_runtime: Object = null
var _warp_was_teleporting: bool = false
# Door 10 (30 Nov 2026): the TTRuntime node (game mode), read for
# the public door_state / door_cx / door_active / door_win_allowed
# / train_count / train_sink_top flags. Collected by
# _collect_door_runtime (same scan pattern as _warp_runtime: the
# game node is the scene root, the runtime is a child of it).
var _door_runtime: Object = null
# Door 11 (30 Nov 2026): saw driver state. The driver owns Door-11
# levels (the triggered saw timelines -- A/B growth+roll, C
# shrink/grow, D snap/retract/pop, E rideable shuttles). It reads
# the runtime's LIVE saw state through the TTHazard nodes'
# live_state() (collected by _collect_saw_nodes, in data order),
# never the analytic model -- the timelines are hero-triggered, so
# the analytic model cannot predict them. Harness mode has no
# runtime, so the driver returns {} there (harness D11 is
# record-only, not gated). _saw_state is the per-level stage
# machine (reset every attempt in _reset_attempt_state); the
# 60 s per-level limit is the safety net.
var _saw_state: int = 0
var _saw_state_since: float = 0.0
# Door 12 D12 (01 Dec 2026): flap driver state -- the waypoint
# index into the level's route (restarts every attempt, like the
# warp/scale/door/saw drivers). The route is a per-level constant
# in _flap_route(); the driver owns L056-L060 completely.
var _flap_wp: int = 0
# Door 12 D12 (01 Dec 2026): the elapsed time of the last flap
# tap (see the pulse rule in _flap_d12_driver). -1 = no tap yet
# this attempt.
var _flap_last_tap: float = -1.0
# Door 13 D13 (01 Dec 2026): gravity driver state -- the waypoint
# index into the level's route (restarts every attempt, like the
# flap driver). The route is a per-level constant in
# _gravity_route(); the driver owns L061-L065 completely (it
# never returns {} on a D13 level -- a generic-planner jump
# would flip gravity, which is never harmless).
var _grav_wp: int = 0
# Door 13 D13 (01 Dec 2026): the elapsed time of the last flip
# tap (see the pulse rule in _gravity_d13_driver). -1 = no tap
# yet this attempt.
var _grav_last_tap: float = -1.0
# Door 14 D14 (01 Dec 2026): movement driver state -- the
# waypoint index into the level's route (restarts every attempt,
# like the gravity driver). The route is a per-level constant in
# _d14_route(); the driver owns L066-L070 completely (it never
# returns {} on a D14 level -- a generic-planner jump would not
# know the mover rides, the disc window, or the sink timing).
var _d14_wp: int = 0
# Door 14 D14 (01 Dec 2026): the elapsed time of the last jump
# tap (see the pulse rule in _d14_driver). -1 = no tap yet this
# attempt.
var _d14_last_tap: float = -1.0
# Door 15 D15 (02 Dec 2026): wraparound driver state -- the
# waypoint index into the level's route (restarts every attempt,
# like the D14 driver). The route is a per-level constant in
# _d15_route(); the driver owns L071-L075 completely in game
# mode (the generic planner cannot model wraps: a fall that
# exits the bottom re-enters at the top, and the win is a
# controlled fall, not a landing). Harness mode has no runtime
# wrap, so the driver returns {} there (record-only).
var _d15_wp: int = 0
# Door 15 D15: wrap-advance arming. A waypoint advances when a
# wrap STARTS -- but the wrap that advanced the previous waypoint
# is still in flight when the next one begins, so the advance
# only fires on a wrap that starts AFTER the driver has seen
# wrapping=false on this waypoint (armed). Reset on every
# waypoint change and every attempt.
var _d15_wp_armed: bool = false
# Door 15 D15: airborne latch. The "fall" landing safety (settled
# near lx) only fires after the hero has been airborne on this
# waypoint -- otherwise a waypoint whose lx is near the spawn
# (L071 wp1: spawn 692, lx 710) would advance before he moves.
var _d15_wp_airborne: bool = false
# Door 15 D15-FIX-18 (02 Dec 2026): "seen settled" -- the hero has
# been on the floor at least once this attempt. The airborne latch
# below must only fire after that: the hero spawns 2 px above his
# platform and is airborne for the first 1-2 frames, and latching
# on that spawn drop lets a "fall" waypoint whose lx is near the
# spawn advance before he moves (the crossing probe did exactly
# this on L071/L074; the autopilot's hero starts settled, so it
# never fired there -- this is hardening, same rule both drivers).
var _d15_seen_settled: bool = false
# Door 15 D15: the elapsed time of the last jump tap (pulse rule,
# same as the flap / gravity / D14 drivers).
var _d15_last_tap: float = -1.0

# Door 16 D16-10 (02 Dec 2026): Palace Final driver state.
# The waypoint index restarts every attempt (the D15 pattern);
# L077/L078/L079 run phase machines on top of it (the D11/D12
# pattern). Game mode only -- harness mode has no runtime, so
# the driver returns {} there (record-only).
var _d16_wp: int = 0
var _d16_wp_armed: bool = false
var _d16_wp_airborne: bool = false
var _d16_seen_settled: bool = false
var _d16_last_tap: float = -1.0
# platform idx -> TTPlatform node for the D16 kinds (piston,
# gap_filler, elevator, sweeper warp), collected per attempt in
# game mode (the D14 mover pattern). Harness mode: empty.
var _d16_nodes: Dictionary = {}
# L077/L078/L079 phase-machine state (restarts every attempt).
var _d16_phase: int = 0
# SPB teleports seen this attempt (L078) + the previous frame's
# teleporting flag (rising-edge detection, the D08 pattern).
var _d16_tp_count: int = 0
var _d16_tp_prev: bool = false
# When the current wait started (L077 S3/P4 waits, L078 elevator
# wait); -1 when not waiting.
var _d16_wait_since: float = -1.0

# Door 17 D17-5 (03 Dec 2026): Ball Mission driver state. The
# phase / departure / target restart every attempt (the D16
# pattern). Game mode only -- harness mode has no runtime, so
# the driver returns {} there (record-only).
var _d17_phase: int = 0
# Door 18 D18-1 (03 Dec 2026): Crates Mission driver state. The
# phase machine restarts every attempt (see the reset block).
var _d18_phase: int = 0
var _d18_last_tap: float = -1.0
var _d18_air_dir: float = 0.0
# Door 19 D19-1 (04 Dec 2026): Push B Mission driver state.
var _d19_last_tap: float = -1.0
var _d19_air_dir: float = 0.0
# Door 20 D20-1 (05 Dec 2026): Levers Mission driver state.
var _d20_last_tap: float = -1.0
var _d20_air_dir: float = 0.0
# L097: the far bar's angle when the hero boarded it
# (-999 until boarded this attempt); the exit jump
# fires once the bar has rotated ~150 deg from it.
var _d20_b2_board_ang: float = -999.0
# Door 21 D21 (06 Dec 2026): Soko Mission driver state. The
# phase machine restarts every attempt (see the reset block in
# _reset_attempt_state).
var _d21_last_tap: float = -1.0
var _d21_air_dir: float = 0.0
var _d21_phase: int = 0
# L101: the latched target step (the solid the hero is jumping
# onto), computed on the floor and held while airborne.
var _d21_l101_target: Rect2 = Rect2()
var _d21_l102_star_done: bool = false
# Door 22 D22 (09 Dec 2026): Bomb Mission driver state + helpers.
# The phase machines restart every attempt (see the reset block in
# _reset_attempt_state). All x targets derive from the (mirrored)
# level dict, so the same code plays the mirrored (nightmare)
# levels: the hero runs toward the data, never a hardcoded
# left/right. Stars are NOT mirrored (game.gd coins comment), so
# no star x is used here.
var _d22_last_tap: float = -1.0
var _d22_air_dir: float = 0.0
# L108/L110 phase index (restarts every attempt).
var _d22_phase: int = 0
# L107: the latched link index (0-8) for this attempt; -1 means
# "derive from live state" (used after a death, when products
# persist across attempts -- reset_on_death false).
var _d22_l107_link: int = -1
# L108: latched dodge (bomb cx + away dir); -1 means no dodge
# latched. A stateless dodge ping-pongs at the column edge
# (seek +1, dodge -1, net zero), so the latch holds the away
# move until 50 px clear or the bomb is gone.
var _d22_l108_dodge_cx: float = -1.0
var _d22_l108_dodge_dir: float = 0.0
# L109: latched dodge while waiting (same ping-pong trap as
# L108 -- a stateless dodge fights the run at every column).
var _d22_l109_dodge_cx: float = -1.0
var _d22_l109_dodge_dir: float = 0.0
# Door 23 D23 (10 Dec 2026): Bullets Mission driver state + helpers.
# All x targets derive from the (mirrored) level dict, so the same
# code plays the mirrored (nightmare) levels: the hero runs toward
# the data, never a hardcoded left/right. Stars are NOT mirrored
# (game.gd coins comment), so no star x is used here.
var _d23_last_tap: float = -1.0
var _d23_air_dir: float = 0.0
# L111: latched stream-turn state (restarts every attempt).
var _d23_l111_turned: bool = false
# L113: latched Bar-3 crossing (restarts every attempt) -- only
# used as a hint; the live gap-block rect is authoritative.
var _d23_l113_flipped: bool = false
# L114/L115: climb phase (restarts every attempt).
var _d23_phase: int = 0
# Previous-frame feet (pad-launch detection: a launch is a
# downward crossing of a pad bar top, the runtime's own law).
var _d23_prev_feet: Vector2 = Vector2.ZERO
var _d23_prev_vy: float = 0.0
# L115: latched target pad for the current flight, and the bar
# top the hero last launched from (580.0 = the floor, no launch
# yet). Both restart every attempt.
var _d23_l115_launch_y: float = 580.0
var _d23_l115_target: Dictionary = {}
# L112: latched once the hero has reached the floor (feet.y >=
# 420) -- the door run, never walk left again. Restarts every
# attempt.
var _d23_l112_dropped: bool = false
# Door 24 D24 (10 Dec 2026): Jumping Mission driver state + helpers.
# All x targets derive from the (mirrored) level dict, so the same
# code plays the mirrored (nightmare) levels: the hero runs toward
# the data, never a hardcoded left/right. Stars are NOT mirrored
# (game.gd coins comment), so no star x is used here.
# Hold-frame charges (the G7-measured law, probes-d24/g7_probe_d24.gd
# run 1): H=5 -> 52.4 px, H=11 -> 104.2, H=19 -> 200.6,
# H=25 -> 293.6, H=30 -> 384.5 (max 652.7 at H>=42). The driver
# NEVER uses the D15-D23 0.15 s pulse guard -- a held jump
# bunny-hops via the runtime auto-bounce, so charges are managed
# explicitly (press H frames, release to launch, do not re-press
# until landed).
var _d24_hold_left: int = 0
var _d24_charging: bool = false
var _d24_launched: bool = false
var _d24_phase: int = 0
var _d24_exit_dir: float = 1.0
var _d24_last_row_y: float = 144.0
# Door 25 D25 (11 Dec 2026): Updown Mission driver state + helpers.
# All targets derive from the (mirrored) level dict, so the same code
# plays the mirrored (nightmare) levels: the hero runs toward the
# data, never a hardcoded left/right. Stars are NOT mirrored
# (game.gd coins comment), so no star x is used here.
# Frozen tap jump (rise 57, air ~93 px level) is the workhorse; the
# L125 finale uses a CHARGED jump (H=11, rise ~104) -- the frozen
# tap (apex head y96) cannot clear the solid door-block top y96 to
# clip the door rect, while the official jump (rise ~68, head y87)
# does (D25-DATA-16). The L123 ending falls back to a charged jump
# onto the right ledge if the tap jump lands on the floor band.
# The driver NEVER uses the D15-D23 0.15 s pulse guard on charges
# (a held charge must survive it); taps go through the guard in
# _d25_driver below.
var _d25_last_tap: float = -1.0
var _d26_last_tap: float = -1.0
var _d26_phase := 0
var _d26_prev_feet := Vector2.ZERO
var _d26_prev_cx := -1.0
var _d26_wait_t := -1.0
var _d26_star_jumped := false
var _d27_last_tap: float = -1.0
var _d27_phase := 0
var _d27_stage := 0
var _d28_phase := 0
var _d28_prev_cy := -999.0
var _d28_prev_bars := 999.0
var _d28_last_state := ""
var _d28_state_t0 := 0.0
var _d25_phase: int = 0
var _d25_charging: bool = false
var _d25_hold_left: int = 0
var _d25_launched: bool = false
var _d25_air_target: Dictionary = {}
var _d18_returned: bool = false
var _d17_last_tap: float = -1.0
# L083: the planned sprint departure (attempt clock), -1 until
# computed for this attempt.
var _d17_dep_t: float = -1.0
# L085: the index of the ball being boarded / ridden (0-4 in
# TRAVEL order: B1/B2/B3/B4/B5 by x in normal mode, reversed in
# nightmare; the data stores them in group order B1/B3/B5/B2/B4,
# so _d17_l085 sorts them and maps back via ord_of[]).
var _d17_target: int = 0
# L085: the previous frame's live cy of the target ball (rising
# detection: cy decreasing == rising, y is down-positive).
var _d17_prev_cy: float = -1.0
# L082/L083: the star jump has been taken this attempt.
var _d17_star_jumped: bool = false
# L085: the attempt time the hero boarded the collapsible B5
# (it vanishes 0.3 s after first touch -- the jump-off must be
# immediate); -1 when not riding B5.
var _d17_b5_board_t: float = -1.0

# Door 14 D14 (01 Dec 2026): platform idx -> TTPlatform for
# `moving` kinds (game mode only), so the driver reads the
# runtime's live_rect() instead of the analytic oneway clock
# (which does NOT model rise_on_board, sink_on_board, or the
# sink arming timer -- see _d14_live_rect). Harness mode has no
# bodies, so the driver reads analytic rects there (record-only).
var _d14_mover_nodes: Dictionary = {}
# Door 13 fix1 (01 Dec 2026): harness-model arm time for the
# L061 notch2 vanish (see _d13_notch2_present): the _elapsed
# time of the driver's flip-up at/after the trigger x. -1 = not
# armed this attempt. Game mode never reads this (it reads the
# live runtime state); the harness has no platform nodes.
var _d13_notch2_arm_t: float = -1.0
var _saw_nodes: Array = []
# Door 11 fix round 1 (30 Nov 2026): _saw_e1_prev_x tracks E1's
# previous centre-x so the L055 driver can tell E1's return leg
# (moving left) from its first pass (moving right). Reset per
# attempt in _reset_attempt_state; -1 means "no sample yet".
var _saw_e1_prev_x: float = -1.0
# Fix round, 29 Nov 2026 (Lane A). _warp_drop_dir/_warp_drop_key:
# the L037 drop-branch latch (item 4) -- the latched walk-off
# direction plus the (waypoint, stood platform) it belongs to.
# _warp_step_touches/_warp_stand_drop: the L039 official ending
# (item 5) -- stepper touches this attempt, and the latched
# stand-and-wait-for-the-collapse-drop state after the final one.
# _live_solid_nodes: platform idx -> TTPlatform for solids
# (game mode only), so the ceiling check reads the runtime's
# live_rect() instead of the data rect (L038 D8-15 bar, item
# L038-autopilot); harness mode has no bodies, so the driver
# reads data rects there (record-only).
var _warp_drop_dir: float = 0.0
var _warp_drop_key: Array = []
var _warp_step_touches: int = 0
var _warp_stand_drop: bool = false
var _live_solid_nodes: Dictionary = {}
var _block_wait: float = 0.0
var _last_dir: float = 1.0
var _blocked_frames: int = 0
var _best_dist: float = 1e9
var _noprogress: int = 0
# Door 12 D12 (01 Dec 2026): the closing-window state for the
# no-progress check (see _play_attempt). _noprogress_win_dist is
# the distance to the goal at the window's start, and
# _noprogress_win_step is the step it was recorded on.
var _noprogress_win_dist: float = 1e9
var _noprogress_win_step: int = 0
var _wait_remaining: float = 0.0
var _plat_nodes: Array = []
var _pillar_nodes: Dictionary = {}
# Door 9 (29 Nov 2026): harness scale state -- the level's scale
# records (no bodies; the harness poll in _check_scale_triggers
# applies them to the HarnessPlayer, mirroring level_runtime.gd)
# and the L043 sliding panel node (null on other levels).
var _scale_records: Array = []
# Door 9 D9-32 (29 Nov 2026): first-trigger latch per scale
# record index (mirrors TTPlatform.scale_used in the real
# runtime) -- reset every attempt in _reset_attempt_state.
var _scale_used: Dictionary = {}
var _scale_panel: ScalePanel = null
var _level_root: Node = null
var _player: CharacterBody2D = null
var _drive_kind: String = "none"  # harness | actions | props
var _action_names: Array = []
var _prop_nodes: Dictionary = {}
var _spawn_pos: Vector2 = Vector2.ZERO
var _has_moved_away: bool = false
var _game_node: Node = null
var _deaths_seen: int = -1
var _plan_x: float = 0.0
var _plan_active: bool = false
var _plan_step_back: bool = false  # Lane P: adopted takeoff is behind the stance; walk back to it
var _plan_brake_x: float = -1.0
var _plan_next_check_x: float = -1e9
var _plan_prev_on_floor: bool = false
var _flight_brake_x: float = -1.0
var _flight_active: bool = false
var _plan_t_dep: float = -1.0
var _plan_timed_kind: String = ""
# Stage 1 (Path C): run-in timing for a moving saw. _plan_t_dep is
# REDEFINED for kind "saw_runin": the absolute time to LEAVE
# _plan_dep_x (safe ground), NOT the time to jump while waiting at
# the takeoff. _plan_x keeps its meaning (takeoff).
var _plan_dep_x: float = 0.0
var _plan_takeoff_time: float = -1.0
var _plan_saw: Dictionary = {}
# Solver re-entrancy guard (see _solve_saw_runin): while a solve is
# in progress, _plan_required_runup uses a direct timed flight scan
# instead of re-entering the solver (which would recurse through
# _plan_followup_ok). Throttle for failed solves (one re-solve per
# 24 px of approach; the plain planner re-checks every 4.05 px when
# engaged, and a full coarse solve every frame would stall the run).
var _saw_solve_depth: int = 0
var _saw_last_solve_x: float = -1e9
var _saw_last_solve_key: String = ""
var _plan_board: bool = false
var _plan_t_exit: float = -1.0  # mover exit time of a timed plan, or -1
var _plan_blocked_by: String = ""  # column/strip no-window reason, or ""
var _plan_marginal: bool = false  # picked takeoff is knife-edge (<1 frame from a window edge)
# Door 5 D7-D2 (27 Nov 2026): per-level super-launch config for the
# planner, set from the level dict in _play_attempt (L024 only:
# jump_velocity -2800, launch_rise 388). _plan_trajectory() reads it.
# Empty = frozen jump (every other level).
var _launch_cfg: Dictionary = {}
var _last_blocked_by: String = ""  # set by _plan_required_runup / _compute_plan
var _ride_since: float = -1.0  # _elapsed when the current ride started, or -1
var _ride_best_t: float = -1.0  # _elapsed when ride progress last improved
var _ride_best: float = -1e9  # best feet.x * dir seen while riding


func _initialize() -> void:
	call_deferred("_run")


func _parse_args() -> void:
	var raw: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < raw.size():
		var a: String = raw[i]
		if a == "--selftest":
			_args["selftest"] = true
			i += 1
		elif a == "--all-strategies":
			_args["all_strategies"] = true
			i += 1
		elif a in ["--levels", "--tuning", "--out", "--mode", "--fixtures-dir",
				"--only"]:
			if i + 1 < raw.size():
				_args[a.trim_prefix("--")] = raw[i + 1]
			i += 2
		elif a in ["--steps", "--strategies", "--seed", "--max-levels"]:
			if i + 1 < raw.size():
				_args[a.trim_prefix("--")] = int(raw[i + 1])
			i += 2
		else:
			i += 1
	_args["mode"] = str(_args.get("mode", "auto"))
	_args["steps"] = int(_args.get("steps", 2700))
	_args["strategies"] = int(_args.get("strategies", 4))
	_args["seed"] = int(_args.get("seed", 12345))


func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text: String = f.get_as_text()
	f.close()
	return JSON.parse_string(text)


func _sha256_file(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var bytes: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _die(msg: String, code: int) -> void:
	push_error("autopilot: " + msg)
	print("AUTOPILOT ERROR: " + msg)
	quit(code)


# ---------------------------------------------------------------------------
# Analytic hazard state (shared sensing for both modes)
# ---------------------------------------------------------------------------

func _triangle_frac(h: Dictionary, t: float) -> float:
	# Door 11 D11 (30 Nov 2026): triangle-wave patrol fraction
	# (0 at rest, 1 at the path end, back to 0). Leg durations come
	# from speed_out/speed_back when present (E1: 200/144), else
	# period/2 (A/B). Mirrors tools/check_levels.py _triangle_frac
	# and godot/scripts/hazard_node.gd (stateful walker, which
	# agrees exactly pre-trigger) -- the three must never drift.
	var length := Vector2(float(h["path"]["x2"]) - float(h["x"]),
			float(h["path"]["y2"]) - float(h["y"])).length()
	var d_out := 0.0
	var d_back := 0.0
	if h.has("speed_out") and h.has("speed_back"):
		d_out = length / float(h["speed_out"])
		d_back = length / float(h["speed_back"])
	else:
		var period := float(h["period"])
		d_out = period / 2.0
		d_back = period / 2.0
	var total := d_out + d_back
	if total <= 0.0:
		return 0.0
	var u := fposmod(t, total)
	if u < d_out:
		return u / d_out if d_out > 0.0 else 0.0
	return 1.0 - (u - d_out) / d_back if d_back > 0.0 else 1.0


func _radius_keys_at(keys: Array, t: float) -> float:
	# Door 11 D11 (30 Nov 2026): linear interpolation between
	# radius keys; clamps to the first / last key outside the
	# range. Mirrors tools/check_levels.py _radius_keys_at and
	# godot/scripts/hazard_node.gd _radius_keys_at.
	if keys.is_empty():
		return 0.0
	if t <= float(keys[0]["t"]):
		return float(keys[0]["r"])
	for i in range(keys.size() - 1):
		var t0 := float(keys[i]["t"])
		var t1 := float(keys[i + 1]["t"])
		if t <= t1:
			var r0 := float(keys[i]["r"])
			var r1 := float(keys[i + 1]["r"])
			if t1 <= t0:
				return r1
			return lerpf(r0, r1, (t - t0) / (t1 - t0))
	return float(keys[keys.size() - 1]["r"])


func _saw_radius_at(h: Dictionary, t: float) -> float:
	# Door 11 D11 (30 Nov 2026): the radius at time t. Opening keys
	# are the stage clock (C); radius_keys are the trigger-at-t=0
	# envelope (A/B, D11-11); otherwise the rest radius. The
	# crossing keys are trigger-based (the driver reads live state);
	# fix round 2 (M1): the runtime's crossing grow is
	# hero-triggered (hero cx >= 800), so the clocked keys are an
	# envelope here, not a time prediction -- the triggered
	# timelines are covered by the saw-measure probe (M4).
	# Mirrors tools/check_levels.py saw_radius_at and
	# godot/scripts/hazard_node.gd saw_radius_now.
	# Door 14 D14-3 (01 Dec 2026): a pulse saw's radius follows
	# the pulse waveform (stage clock from t=0).
	if h.has("radius_keys_opening"):
		return _radius_keys_at(h["radius_keys_opening"], t)
	if h.has("radius_keys"):
		return _radius_keys_at(h["radius_keys"], t)
	if h.has("pulse"):
		return _pulse_radius_at(h["pulse"], t)
	return float(h["r"])


func _pulse_radius_at(pu: Dictionary, t: float) -> float:
	# Door 14 D14-3 (01 Dec 2026): the D-disc pulse waveform
	# (frames @30fps, stage clock from t=0). Mirrors
	# tools/check_levels.py _pulse_radius_at and
	# godot/scripts/hazard_node.gd _pulse_radius_at -- the three
	# must never drift. The decay peak (178) and hold-small
	# radius (46) are MODEL constants (DESIGN-SPEC rev. 3.3 §7
	# D14-3) hardcoded in hazard_node.gd -- same values here.
	var r_min: float = float(pu.get("r_min", 0.0))
	var r_max: float = float(pu.get("r_max", 0.0))
	var grow: float = float(pu.get("grow_fr", 0)) / 30.0
	var hold_max: float = float(pu.get("hold_max_fr", 0)) / 30.0
	var shrink: float = float(pu.get("shrink_fr", 0)) / 30.0
	var hold_min: float = float(pu.get("hold_min_fr", 0)) / 30.0
	var decay: float = float(pu.get("decay_fr", 0)) / 30.0
	var hold_small: float = float(pu.get("hold_small_fr", 0)) / 30.0
	var cyc: float = grow + hold_max + shrink + hold_min + decay + hold_small
	if cyc <= 0.0:
		return r_min
	var u: float = fposmod(t, cyc)
	if u < grow:
		var f: float = u / grow if grow > 0.0 else 1.0
		return r_min + (r_max - r_min) * f
	u -= grow
	if u < hold_max:
		return r_max
	u -= hold_max
	if u < shrink:
		var f2: float = u / shrink if shrink > 0.0 else 1.0
		return r_max + (r_min - r_max) * f2
	u -= shrink
	if u < hold_min:
		return r_min
	u -= hold_min
	if u < decay:
		# MODEL decay (DESIGN-SPEC rev. 3.3 §7 D14-3): r_min->178
		# over the first 40 fr, then 178->46 over the rest of
		# the decay (computed remainder, so a future decay_fr
		# change cannot drift the split).
		var decay_grow: float = 40.0 / 30.0
		if u < decay_grow:
			var f3: float = u / decay_grow if u > 0.0 else 0.0
			return r_min + (178.0 - r_min) * f3
		var f4: float = (u - decay_grow) / maxf(decay - decay_grow, 0.001)
		return 178.0 + (46.0 - 178.0) * f4
	return 46.0


func _snap_centre_at(h: Dictionary, t: float) -> Vector2:
	# Door 11 D11 (30 Nov 2026): D snap centre (one shared clock,
	# dwell at the start side, switch, dwell at the other side,
	# switch back; main centre is the destination during a switch).
	# Mirrors tools/check_levels.py saw_centre_at and
	# godot/scripts/hazard_node.gd _snap_centre_now.
	var sn: Dictionary = h["snap"]
	var a := Vector2(float(sn["a"][0]), float(sn["a"][1]))
	var b := Vector2(float(sn["b"][0]), float(sn["b"][1]))
	var dwell := float(sn["dwell"])
	var switch := float(sn["switch"])
	var start_side := a if str(sn.get("start", "a")) == "a" else b
	var other_side := b if str(sn.get("start", "a")) == "a" else a
	var cycle := 2.0 * (dwell + switch)
	var u := fposmod(t, cycle)
	if u < dwell:
		return start_side
	if u < dwell + switch:
		return other_side
	if u < 2.0 * dwell + switch:
		return other_side
	return start_side


func _shuttle_centre_at(h: Dictionary, t: float) -> Vector2:
	# Door 11 D11 (30 Nov 2026): E2 shuttle centre on the CLOCKED
	# cycle (spawn at t=0; top leg, handover, bottom leg, vanished).
	# The runtime spawns on the hero crossing (D11-1); this analytic
	# model is the envelope (the driver reads live state). Fix round
	# 2 (H1): during the handover the disc is HIDDEN behind the
	# left block -- no vertical traversal (the f7905-7934
	# mid-height zone stays flat) -- so the centre is reported
	# FROZEN at the top leg's end; the runtime agrees and is
	# invisible/non-lethal there. Mirrors
	# tools/check_levels.py saw_centre_at and
	# godot/scripts/hazard_node.gd _shuttle_centre_now.
	var sh: Dictionary = h["shuttle_vanish"]
	var top: Dictionary = sh["top"]
	var bot: Dictionary = sh["bottom"]
	var tf := Vector2(float(top["from"][0]), float(top["from"][1]))
	var tt := Vector2(float(top["to"][0]), float(top["to"][1]))
	var bf := Vector2(float(bot["from"][0]), float(bot["from"][1]))
	var bt := Vector2(float(bot["to"][0]), float(bot["to"][1]))
	var d_top := tf.distance_to(tt) / float(top["speed"]) if float(top["speed"]) > 0.0 else 0.0
	var d_hand := float(sh["handover_frames"]) / 30.0
	var d_bot := bf.distance_to(bt) / float(bot["speed"]) if float(bot["speed"]) > 0.0 else 0.0
	var d_van := float((sh["spawn_trigger"] as Dictionary).get("respawn_delay_s", 1.0))
	var total := d_top + d_hand + d_bot + d_van
	if total <= 0.0:
		return tf
	var u := fposmod(t, total)
	if u < d_top:
		return tf.lerp(tt, clampf(u / d_top, 0.0, 1.0)) if d_top > 0.0 else tt
	if u < d_top + d_hand:
		return tt
	if u < d_top + d_hand + d_bot:
		return bf.lerp(bt, clampf((u - d_top - d_hand) / d_bot, 0.0, 1.0)) if d_bot > 0.0 else bt
	return bt


func _saw_centres_at(h: Dictionary, t: float) -> Array:
	# Door 11 D11-14: during a snap switch the saw is at BOTH
	# mounts; every other saw has exactly one centre. Mirrors
	# tools/check_levels.py saw_centres_at and
	# godot/scripts/hazard_node.gd saw_centres_now.
	if h.has("snap"):
		var sn: Dictionary = h["snap"]
		var dwell := float(sn["dwell"])
		var switch := float(sn["switch"])
		var cycle := 2.0 * (dwell + switch)
		var u := fposmod(t, cycle)
		if (u >= dwell and u < dwell + switch) or (u >= 2.0 * dwell + switch and u < cycle):
			var a := Vector2(float(sn["a"][0]), float(sn["a"][1]))
			var b := Vector2(float(sn["b"][0]), float(sn["b"][1]))
			return [a, b]
		return [_saw_centre(h, t)]
	return [_saw_centre(h, t)]


func _saw_centre(h: Dictionary, t: float) -> Vector2:
	var x: float = float(h["x"])
	var y: float = float(h["y"])
	# Door 11 D11 (30 Nov 2026): snap and shuttle saws (clocked),
	# triangle-wave path saws, and the C opening centre (the
	# crossing roll is trigger-based; the driver reads live state).
	if h.has("snap"):
		return _snap_centre_at(h, t)
	if h.has("shuttle_vanish"):
		return _shuttle_centre_at(h, t)
	if h.has("radius_keys_opening"):
		return Vector2(x, y)
	if h.has("path"):
		var p: Dictionary = h["path"]
		var period: float = float(h["period"])
		# Door 11 fix round 1 (D11-PARITY-1): a path saw with
		# `spawn_delay_s` (L055 E1, 2.4 s) starts its patrol clock
		# at the delay, not at t=0 -- the runtime hides it until
		# then and starts it moving right from the path start.
		# Offset the patrol clock so the checker, autopilot, and
		# runtime agree on the centre once visible.
		var t_patrol: float = maxf(0.0, t - float(h.get("spawn_delay_s", 0.0)))
		if str(h.get("wave", "sine")) == "triangle":
			var f: float = _triangle_frac(h, t_patrol)
			return Vector2(x + (float(p["x2"]) - x) * f,
					y + (float(p["y2"]) - y) * f)
		var f2: float = 0.5 - 0.5 * cos(TAU * t_patrol / period)
		return Vector2(x + (float(p["x2"]) - x) * f2,
				y + (float(p["y2"]) - y) * f2)
	if h.has("swing"):
		var s: Dictionary = h["swing"]
		var period: float = float(s["period"])
		var ang: float = deg_to_rad(float(s["arc_deg"])) * 0.5 \
				* sin(TAU * t / period)
		var off: Vector2 = Vector2(x - float(s["pivot_x"]),
				y - float(s["pivot_y"]))
		return Vector2(float(s["pivot_x"]), float(s["pivot_y"])) \
				+ off.rotated(ang)
	# Door 14 D14-7 (01 Dec 2026): a PURE roll (no path, no
	# radius_keys) is clocked from level load (t=0): roll from
	# from_x to to_x at speed, then hide for reentry_s and
	# re-enter (cycle = roll_dur + reentry_s). During the hide
	# the centre is reported at to_x (the runtime agrees; the
	# disc is invisible/non-lethal there). A roll WITH
	# radius_keys (D11) is trigger-based; the driver reads live
	# state for it. Mirrors godot/scripts/hazard_node.gd
	# _roll_pos_at and tools/check_levels.py saw_centre_at.
	if h.has("roll"):
		var rl: Dictionary = h["roll"]
		if not h.has("path") and not h.has("radius_keys") \
				and not h.has("radius_keys_crossing"):
			var fx2: Variant = rl.get("from_x", 0.0)
			if typeof(fx2) != TYPE_STRING:
				var from2 := Vector2(float(fx2), float(rl.get("y", 0.0)))
				var to2 := Vector2(float(rl.get("to_x", 0.0)),
						float(rl.get("y", 0.0)))
				var total2: float = from2.distance_to(to2)
				var spd2: float = float(rl.get("speed", 0.0))
				if total2 > 0.0 and spd2 > 0.0:
					if str(rl.get("return", "")) == "hide" \
							and float(rl.get("reentry_s", 0.0)) > 0.0:
						var dur2: float = total2 / spd2
						var cyc2: float = dur2 \
								+ float(rl.get("reentry_s", 0.0))
						var u2: float = fposmod(t, cyc2)
						if u2 >= dur2:
							return to2
						return from2.lerp(to2, clampf(
								spd2 * u2 / total2, 0.0, 1.0))
					var u3: float = clampf(spd2 * t / total2, 0.0, 1.0)
					return from2.lerp(to2, u3)
	return Vector2(x, y)


func _popup_up(h: Dictionary, t: float) -> bool:
	# A1 (user decision, 26 Nov 2026, 13:39 PKT — F-AUDIT-3 fix round 2):
	# `phase` is the ABSOLUTE first-pop time, not a modulo offset.
	# First pop at t == phase, then every `period` after.
	# PRE-PHASE BEHAVIOUR (strict A1): the hazard is DOWN until its
	# first pop at `phase` — nothing is up before then. Mirrors
	# godot/scripts/hazard_node.gd popup_up() and
	# tools/check_levels.py popup_up_at() — the three must never
	# drift. This is the harness copy of the popup function; pillars
	# and dashed platforms in this file keep their old modulo
	# semantics; this change is pop-up spikes only.
	if t < float(h.get("phase", 0.0)):
		return false
	return fposmod(t - float(h.get("phase", 0.0)),
			float(h["period"])) < float(h["on_time"])


func _triggered_active(h: Dictionary, idx: int) -> bool:
	# Generic trigger_x / delay gating (spikes etc.).
	# Door 7 D7-8: retract_trigger_x is the INVERSE — the strip is
	# ON at spawn/respawn and latched OFF once the hero centre-x
	# first crosses it (recorded in _trig_times by _update_triggers,
	# same crossing test as trigger_x).
	if h.has("retract_trigger_x"):
		return not _trig_times.has(idx)
	if h.has("trigger_x"):
		if not _trig_times.has(idx):
			return false
		return _elapsed >= float(_trig_times[idx]) + float(h.get("delay", 0.0))
	return true


func _lethal_shapes(level: Dictionary) -> Array:
	"""Currently-lethal shapes: [{shape:Rect2|circle dict, timed:bool}]."""
	var out: Array = []
	var hazards: Array = level["hazards"]
	for idx in range(hazards.size()):
		var h: Dictionary = hazards[idx]
		var typ: String = str(h.get("type", ""))
		if typ == "dotted_line":
			continue
		if typ == "spikes":
			if h.has("period") and not _popup_up(h, _elapsed):
				continue
			if not _triggered_active(h, idx):
				continue
			# Door 13 D13: the L064 teeth hang under the drop_bar
			# and are lethal only while the bar is fully extended
			# (the runtime gates them via set_retracted(not
			# bar.drop_bar_extended())). The bar's cycle starts
			# RETRACTED at load: off_s retracted -> drop_s
			# dropping -> on_s extended -> retract_s retracting,
			# repeating. Analytic model on the attempt clock (the
			# live runtime decides the gates; a clock drift can
			# only understate the windows -- safe: the gravity
			# driver never routes under the extended bar, and the
			# teeth rect [292,102,40,10] does not overlap a
			# ceiling-standing hero at all).
			if str(h.get("dir", "")) == "down":
				# Re-evaluate the window with a flag (a nested
				# for cannot `continue` the outer hazard loop).
				var _d13_lethal := true
				for p in (level.get("platforms", []) as Array):
					if str(p.get("kind", "")) != "drop_bar":
						continue
					var _cyc2: float = float(p.get("off_s", 3.0)) \
							+ float(p.get("drop_s", 0.13)) \
							+ float(p.get("on_s", 1.6)) \
							+ float(p.get("retract_s", 0.13))
					var _lo2: float = float(p.get("off_s", 3.0)) \
							+ float(p.get("drop_s", 0.13))
					var _hi2: float = _lo2 + float(p.get("on_s", 1.6))
					var _t2: float = fmod(_elapsed, _cyc2) \
							if _cyc2 > 0.0 else 0.0
					_d13_lethal = _t2 >= _lo2 and _t2 < _hi2
					break
				if not _d13_lethal:
					continue
			# Door 12 D12: pop_blocks_s -- the spike is lethal
			# only inside its stage-clock windows (fix round 1,
			# F1: the runtime's pop_active() reads the same
			# windows off the STAGE clock, which keeps running
			# across deaths; _elapsed here is the attempt clock,
			# so this analytic model can only UNDERSTATE the
			# live windows. Safe for D12: the §6 routes fly the
			# gap centres and never enter a side-spike rect,
			# and the live runtime (not this model) decides the
			# autopilot/crossing gates).
			if h.has("pop_blocks_s"):
				var _pop_on := false
				for _w in (h["pop_blocks_s"] as Array):
					var _win: Array = _w
					if _elapsed >= float(_win[0]) and _elapsed < float(_win[1]):
						_pop_on = true
						break
				if not _pop_on:
					continue
			out.append({"rect": Rect2(float(h["x"]), float(h["y"]),
					float(h["w"]), float(h["h"])),
					"timed": h.has("period"), "kind": typ})
		elif typ == "saw":
			# Door 11 D11 (30 Nov 2026): a snap saw is lethal at
			# BOTH mounts during a switch (D11-14), and the radius
			# follows the radius_keys timeline (D11-11). The
			# analytic model is the envelope (the D11 driver reads
			# live runtime state in game mode).
			var rnow: float = _saw_radius_at(h, _elapsed)
			# Door 14 D14-3 (01 Dec 2026): a pulse saw with
			# `lethal_r` is non-lethal while its current radius
			# is <= lethal_r (the D disc is safe at r<=28).
			if h.has("lethal_r") and rnow <= float(h["lethal_r"]):
				continue
			# Door 14 D14-2 (01 Dec 2026): a burst saw is lethal
			# only inside its on-window (periodic, attempt clock,
			# phase-locked to P1); outside it the saw is not
			# drawn and not lethal. Mirrors
			# godot/scripts/hazard_node.gd _saw_visible.
			if h.has("burst"):
				var bu: Dictionary = h["burst"]
				var bper: float = float(bu.get("period", 0.0))
				if bper > 0.0:
					var bon: float = float(bu.get("on", 0.0))
					var bph: float = float(bu.get("phase", 0.0))
					if fposmod(_elapsed - bph, bper) >= bon:
						continue
			# Door 14 D14-7 (01 Dec 2026): a re-entering roll
			# saw is hidden (non-lethal) during the re-entry gap
			# (after it reaches to_x, before it re-enters).
			if h.has("roll"):
				var rl: Dictionary = h["roll"]
				if not h.has("path") and not h.has("radius_keys") \
						and not h.has("radius_keys_crossing") \
						and str(rl.get("return", "")) == "hide" \
						and float(rl.get("reentry_s", 0.0)) > 0.0:
					var fx3: Variant = rl.get("from_x", 0.0)
					if typeof(fx3) != TYPE_STRING:
						var from3 := Vector2(float(fx3),
								float(rl.get("y", 0.0)))
						var to3 := Vector2(float(rl.get("to_x", 0.0)),
								float(rl.get("y", 0.0)))
						var tot3: float = from3.distance_to(to3)
						var spd3: float = float(rl.get("speed", 0.0))
						if tot3 > 0.0 and spd3 > 0.0:
							var dur3: float = tot3 / spd3
							var cyc3: float = dur3 \
									+ float(rl.get("reentry_s", 0.0))
							if cyc3 > 0.0 \
									and fposmod(_elapsed, cyc3) >= dur3:
								continue
			for c in _saw_centres_at(h, _elapsed):
				out.append({"centre": c, "radius": rnow,
						"timed": h.has("path") or h.has("swing")
						or h.has("snap") or h.has("shuttle_vanish")
						or h.has("radius_keys")
						or h.has("radius_keys_opening")})
		elif typ == "spiked_column":
			if not _triggered_active(h, idx):
				continue
			out.append({"rect": Rect2(float(h["x"]), float(h["y"]),
					float(h["w"]), float(h["h"])), "timed": false,
					"kind": typ})
		elif typ == "hanging_pillar":
			if _pillar_nodes.has(idx):
				var node: HangingPillar = _pillar_nodes[idx]
				if node.lethal_now:
					var sz: Vector2 = node.plat_size
					out.append({"rect": Rect2(
							node.global_position - sz / 2.0, sz),
							"timed": true, "kind": typ,
							"landed": bool(node.landed)})
			else:
				# Analytic pillar (game mode): periodic cycle or trigger.
				var rect := Rect2(float(h["x"]), float(h["y"]),
						float(h["w"]), float(h["h"]))
				var drop_dist: float = maxf(0.0,
						FLOOR_Y - (rect.position.y + rect.size.y))
				var speed: float = float(h.get("drop_speed", 700.0))
				if h.has("period"):
					var drop_time: float = drop_dist / maxf(speed, 1.0)
					var hang: float = maxf(0.0,
							float(h["period"]) - drop_time - 1.0)
					var cyc: float = fposmod(
							_elapsed - float(h.get("phase", 0.0)),
							float(h["period"]))
					if cyc >= hang:
						var dy: float = 0.0
						if cyc < hang + drop_time:
							dy = speed * (cyc - hang)
						else:
							dy = drop_dist * (1.0 - minf(1.0,
									(cyc - hang - drop_time) / 1.0))
						rect.position.y += dy
						out.append({"rect": rect, "timed": true,
								"kind": typ, "landed": false})
				else:
					if _trig_times.has(idx):
						var dy2: float = minf(drop_dist, speed * maxf(0.0,
								_elapsed - float(_trig_times[idx])))
						rect.position.y += dy2
						# P6: a triggered pillar that finished its
						# drop stays down forever; it is a landed
						# step, not a timed hazard to wait for.
						var landed2: bool = dy2 >= drop_dist - 0.001
						out.append({"rect": rect, "timed": true,
								"kind": typ, "landed": landed2})
	return out


func _shape_hits_rect(shape: Dictionary, rect: Rect2) -> bool:
	if shape.has("rect"):
		return (shape["rect"] as Rect2).intersects(rect)
	var c: Vector2 = shape["centre"]
	var r: float = shape["radius"]
	var closest := Vector2(clampf(c.x, rect.position.x,
			rect.position.x + rect.size.x),
			clampf(c.y, rect.position.y, rect.position.y + rect.size.y))
	return closest.distance_to(c) < r


# Lane P: lowest point of a lethal shape on screen (rect bottom, or
# disc bottom for a saw). Walk-under model: a hazard whose bottom
# clears the hero's head (feet.y - height) is not an obstacle while
# running -- the game kill tests agree (rect edge-touch does not
# intersect; circle distance == r does not kill).
func _shape_bottom(shape: Dictionary) -> float:
	if shape.has("rect"):
		var r: Rect2 = shape["rect"]
		return r.position.y + r.size.y
	var c: Vector2 = shape["centre"]
	return c.y + float(shape["radius"])


# Stage 1 (Path C): time-aware shape test. Shapes carrying a "saw"
# key are timed circles: the centre is _saw_centre(saw, t) (the same
# sine/swing math as the checker) and the test is closest-distance <
# shape["radius"] (the REAL r in flight, or land_radius when the
# caller passes it as "radius" for a landing check). "rect" and
# static "centre" shapes are tested exactly as _shape_hits_rect
# tests them (same arithmetic, same strict <), so static behaviour
# is unchanged; only the centre's time-dependence is new.
func _shape_hits_rect_at(shape: Dictionary, rect: Rect2,
		t: float) -> bool:
	if shape.has("rect"):
		return (shape["rect"] as Rect2).intersects(rect)
	var c: Vector2
	var r: float
	if shape.has("saw"):
		c = _saw_centre(shape["saw"], t)
		r = float(shape["radius"])
	else:
		c = shape["centre"]
		r = float(shape["radius"])
	var closest := Vector2(clampf(c.x, rect.position.x,
			rect.position.x + rect.size.x),
			clampf(c.y, rect.position.y, rect.position.y + rect.size.y))
	return closest.distance_to(c) < r


# Stage 1: the period of a moving saw (path saw: h["period"];
# swing saw: h["swing"]["period"]).
func _saw_period(saw: Dictionary) -> float:
	if saw.has("path"):
		return float(saw.get("period", 0.0))
	if saw.has("swing"):
		return float((saw["swing"] as Dictionary).get("period", 0.0))
	return 0.0


# Stage 1: first timed-saw entry in a planner lethal array, or {}.
func _first_timed_saw(lethal: Array) -> Dictionary:
	for shape in lethal:
		if shape.has("saw"):
			return shape["saw"]
	return {}


func _current_platform_rects(level: Dictionary) -> Array:
	"""Solid-now platform rects (Rect2) for gap/mount sensing."""
	var out: Array = []
	if _drive_kind == "harness" and not _plat_nodes.is_empty():
		for node in _plat_nodes:
			if node is SpringPlatform and not node.appeared:
				continue  # Door 7: a hidden spring is not ground yet
			if node is DashedPlatform and not node.solid_now:
				continue
			if node is FallingPlatform and node.falling:
				continue
			if node is CollapsingPlatform and node.front >= node.rest_right - 48.0:
				continue  # schema v5: < 48 px of section left = no ground
			var sz: Vector2 = node.get_meta("plat_size")
			out.append(Rect2(node.global_position - sz / 2.0, sz))
		return out
	for pi in range(level["platforms"].size()):
		var p: Dictionary = level["platforms"][pi]
		if str(p["kind"]) == "visual":
			continue  # schema v4: visual is not ground-ahead/mount sensing
		if str(p["kind"]) == "warp":
			continue  # Door 8: a warp pad is not ground (no collision shape)
		var r := Rect2(float(p["x"]), float(p["y"]), float(p["w"]),
				float(p["h"]))
		if str(p["kind"]) == "collapsing":
			# Schema v5: ground-ahead sensing sees the CURRENT solid
			# sub-rect [front, x+w], not the rest rect — otherwise the
			# greedy would run onto dropped ground believing it solid.
			if _collapse_trig.has(pi):
				var front: float = float(p["x"]) + float(p["sweep_speed"]) \
						* maxf(0.0, _elapsed - float(_collapse_trig[pi]))
				var right: float = float(p["x"]) + float(p["w"])
				if right - front < 48.0:
					continue  # < 48 px left = no ground
				r.position.x = front
				r.size.x = right - front
		elif str(p["kind"]) == "moving":
			# Fix cycle 2 (F3): use the trigger-aware mirror, not the
			# clock sine — a triggered step waits at rest until the
			# hero crosses trigger_x, then travels one-way and latches.
			r = _mover_rect_at(p, _elapsed)
		elif str(p["kind"]) == "dashed":
			if fposmod(_elapsed - float(p["phase"]),
					float(p["period"])) >= float(p["on_time"]):
				continue
		out.append(r)
	return out


# ---------------------------------------------------------------------------
# Harness level construction (fallback mode)
# ---------------------------------------------------------------------------

func _rect_body(body: CollisionObject2D, cx: float, cy: float,
		w: float, h: float) -> CollisionShape2D:
	body.position = Vector2(cx, cy)
	body.collision_layer = 2
	body.collision_mask = 0
	body.set_meta("plat_size", Vector2(w, h))
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(w, h)
	shape.shape = rect
	body.add_child(shape)
	return shape


func _build_harness_level(level: Dictionary) -> bool:
	_level_root = Node2D.new()
	_level_root.name = "AutopilotLevel"
	root.add_child(_level_root)
	_plat_nodes = []
	_spring_nodes = {}
	_mover_nodes = {}
	_pillar_nodes = {}
	_collapse_nodes = {}
	_scale_records = []
	_scale_panel = null
	for _pi in range(level["platforms"].size()):
		var p: Dictionary = level["platforms"][_pi]
		var kind: String = str(p["kind"])
		var cx: float = float(p["x"]) + float(p["w"]) / 2.0
		var cy: float = float(p["y"]) + float(p["h"]) / 2.0
		var body: CollisionObject2D = null
		var shape: CollisionShape2D = null
		if kind == "moving":
			var m := MovingPlatform.new()
			m.rest = Vector2(cx, cy)
			m.offset = Vector2(float(p["dx"]), float(p["dy"]))
			m.period = float(p["period"])
			m.plat_size = Vector2(float(p["w"]), float(p["h"]))
			# Fix cycle 2 (F3): carry trigger_x into the harness node
			# so it waits at rest like the real platform_node.gd.
			if p.has("trigger_x"):
				m.has_trigger = true
				m.trigger_x = float(p["trigger_x"])
			# D7-D1: carry the one-way motion fields into the harness
			# node so it follows the clock-driven one-way profile
			# like the real platform_node.gd.
			if p.has("move_mode"):
				m.move_mode = str(p["move_mode"])
				m.rest_a = float(p.get("rest_a", 0.0))
				m.travel = float(p.get("travel", 0.0))
				m.rest_b = float(p.get("rest_b", 0.0))
				m.return_dur = float(p.get("return", 0.0))
			_mover_nodes[_pi] = m
			body = m
			shape = _rect_body(body, cx, cy, float(p["w"]), float(p["h"]))
		elif kind == "dashed":
			var d := DashedPlatform.new()
			d.period = float(p["period"])
			d.phase = float(p["phase"])
			d.on_time = float(p["on_time"])
			d.plat_size = Vector2(float(p["w"]), float(p["h"]))
			body = d
			shape = _rect_body(body, cx, cy, float(p["w"]), float(p["h"]))
			d.shape = shape
		elif kind == "falling" or kind == "tilting":
			var f := FallingPlatform.new()
			f.stand_time = float(p["stand_time"])
			# R-5: per-platform sink rate from the level dict
			# (`sink_rate`, default 160) — mirror of TTPlatform.
			f.sink_speed = float(p.get("sink_rate", 160.0))
			f.plat_size = Vector2(float(p["w"]), float(p["h"]))
			body = f
			shape = _rect_body(body, cx, cy, float(p["w"]), float(p["h"]))
			f.shape = shape
		elif kind == "collapsing":
			# Schema v5: a static body would make harness mode pass
			# trivially and prove nothing about the race.
			var c := CollapsingPlatform.new()
			c.trigger_x = float(p["trigger_x"])
			c.sweep_speed = float(p["sweep_speed"])
			c.rest_left = float(p["x"])
			c.rest_right = float(p["x"]) + float(p["w"])
			c.front = float(p["x"])
			c.plat_size = Vector2(float(p["w"]), float(p["h"]))
			body = c
			shape = _rect_body(body, cx, cy, float(p["w"]), float(p["h"]))
			c.shape = shape
		elif kind == "spring":
			# Door 7: harness SpringPlatform node (see the class).
			# The glider starts at appear_x (its dict `x` is the
			# DOCKED rect); every other subtype starts at its rest
			# rect. Hidden springs start with the shape disabled.
			var sp := SpringPlatform.new()
			sp.spring_subtype = str(p.get("subtype", ""))
			sp.launch_velocity = float(p.get("launch_velocity", 1093.0))
			sp.extension = float(p.get("extension", 0.0))
			sp.spring_hidden = bool(p.get("hidden", false)) \
				or sp.spring_subtype == "piston" \
				or sp.spring_subtype == "glider"
			sp.trigger_x = float(p.get("trigger_x", 0.0))
			sp.column_x = float(p.get("column_x", 0.0))
			sp.column_w = float(p.get("column_w", 0.0))
			sp.column_top = float(p.get("column_top", 0.0))
			sp.rest_x = float(p.get("rest_x", cx - float(p["w"]) / 2.0))
			sp.far_x = float(p.get("far_x", 0.0))
			sp.speed_right = float(p.get("speed_right", 150.0))
			sp.speed_left = float(p.get("speed_left", 300.0))
			sp.dock_x = float(p.get("dock_x", 0.0))
			sp.appear_x = float(p.get("appear_x", 0.0))
			sp.glide_speed = float(p.get("glide_speed", 150.0))
			sp.left_x = float(p.get("left_x", 0.0))
			sp.slide_speed = float(p.get("slide_speed", 240.0))
			sp.block_x = float(p.get("block_x", 0.0))
			sp.block_w = float(p.get("block_w", 0.0))
			sp.block_bottom = float(p.get("block_bottom", 0.0))
			sp.rack_step = float(p.get("rack_step", 48.0))
			sp.rack_speed = float(p.get("rack_speed", 240.0))
			sp.sweep_dir = -1.0 if float(p.get("sweep_dir", 1.0)) < 0.0 else 1.0
			sp.rest = Vector2(cx, cy)
			sp.plat_size = Vector2(float(p["w"]), float(p["h"]))
			sp.appeared = not sp.spring_hidden
			if sp.spring_subtype == "glider":
				sp.rest = Vector2(sp.appear_x + float(p["w"]) / 2.0, cy)
				sp.position = sp.rest
			body = sp
			shape = _rect_body(body, sp.rest.x, sp.rest.y,
					float(p["w"]), float(p["h"]))
			sp.shape = shape
			if sp.spring_hidden:
				shape.set_deferred("disabled", true)
				body.set_deferred("collision_layer", 0)
			_spring_nodes[_pi] = sp
		elif kind == "visual":
			continue  # schema v4: visual has no collision body in harness mode
		elif kind == "warp":
			# Door 8: a warp is a teleport pad, not ground -- no
			# collision body in harness mode (like visual). The
			# harness has no teleport runtime, so D08 harness is
			# record-only (expected 0/5); the game-mode driver
			# owns the real teleport. _plat_nodes is iterate-only
			# (never indexed by pi), so skipping the append here
			# is safe.
			continue
		elif kind == "scale":
			# Door 9: a scale pad/zone is a non-solid trigger, not
			# ground -- no collision body in harness mode (like
			# warp). The harness poll (_check_scale_triggers)
			# applies the record to the HarnessPlayer, mirroring
			# level_runtime.gd's _check_scale_triggers.
			_scale_records.append(p)
			continue
		elif kind == "solid" and ((float(p["x"]) == 356.0 \
				or float(p["x"]) == 226.0) \
				and float(p["y"]) == 534.0 and float(p["w"]) == 698.0 \
				and float(p["h"]) == 186.0):
			# Door 9 D9-26: the L043 sliding panel -- the REST rect
			# is the level-data rect; the harness ScalePanel node
			# owns the slide cycle (EXTENDED -> REST -> retract ->
			# RETRACTED), mirroring platform_node.gd. Identified
			# by the exact REST rect (unique to L043). x226 is
			# the mirrored (nightmare) REST rect.
			var sp := ScalePanel.new()
			sp.plat_size = Vector2(float(p["w"]), float(p["h"]))
			sp.top = float(p["y"])
			sp.mirrored = float(p["x"]) == 226.0
			body = sp
			shape = _rect_body(body, cx, cy, float(p["w"]), float(p["h"]))
			sp.shape = shape
			sp.reset_panel()
			_scale_panel = sp
		else:
			body = StaticBody2D.new()
			shape = _rect_body(body, cx, cy, float(p["w"]), float(p["h"]))
		_level_root.add_child(body)
		_plat_nodes.append(body)
		if body is CollapsingPlatform:
			_collapse_nodes[_pi] = body
	# Hanging pillars are solid bodies (harness mode).
	var hazards: Array = level["hazards"]
	for idx in range(hazards.size()):
		var h: Dictionary = hazards[idx]
		if str(h.get("type", "")) != "hanging_pillar":
			continue
		var pil := HangingPillar.new()
		var cx2: float = float(h["x"]) + float(h["w"]) / 2.0
		var cy2: float = float(h["y"]) + float(h["h"]) / 2.0
		pil.rest_pos = Vector2(cx2, cy2)
		pil.drop_speed = float(h.get("drop_speed", 700.0))
		pil.drop_dist = maxf(0.0, FLOOR_Y - (float(h["y"]) + float(h["h"])))
		pil.plat_size = Vector2(float(h["w"]), float(h["h"]))
		if h.has("period"):
			pil.period = float(h["period"])
			pil.phase = float(h.get("phase", 0.0))
		_rect_body(pil, cx2, cy2, float(h["w"]), float(h["h"]))
		_level_root.add_child(pil)
		_pillar_nodes[idx] = pil
	# Player.
	var spawn: Dictionary = level["spawn"]
	_player = HarnessPlayer.new()
	_player.tun = _player_cfg
	# Door 5 D7-D2: per-level super-launch (L024 only), mirroring
	# player.gd's apply_level. No launch fields = frozen jump.
	if level.has("jump_velocity"):
		_player.has_launch_velocity = true
		_player.launch_velocity = float(level["jump_velocity"])
	if level.has("launch_rise"):
		_player.launch_rise = float(level["launch_rise"])
	# Door 27 D27-12 (12 Dec 2026): per-level run speed
	# (630 on L132 only), mirroring player.gd's apply_level.
	# No run_speed field = frozen 243.
	if level.has("run_speed"):
		_player.level_run_speed = float(level["run_speed"])
	# Door 8 D8-12: per-level fall gravity (L036-L040 only),
	# mirroring player.gd's apply_level. No fall_gravity = frozen.
	if level.has("fall_gravity"):
		_player.fall_gravity = float(level["fall_gravity"])
	# Door 12 D12: per-level flap (L056-L060 only), mirroring
	# player.gd's apply_level. No flap record = frozen jump.
	if level.has("flap"):
		var fl: Dictionary = level["flap"]
		if bool(fl.get("enabled", false)):
			_player.flap_enabled = true
			_player.flap_fly_speed = float(fl.get("fly_speed", 205.0))
			_player.flap_velocity = float(fl.get("flap_velocity", 620.0))
	# Door 13 D13: per-level gravity flip (L061-L065 only),
	# mirroring player.gd's apply_level. No gravity_flip record
	# = frozen jump (the harness player starts unflipped).
	if level.has("jetpack"):
		var jp: Dictionary = level["jetpack"]
		if bool(jp.get("enabled", false)):
			_player.jetpack_enabled = true
			_player.jetpack_fly_speed = float(jp.get("fly_speed", 180.0))
	if level.has("gravity_flip"):
		var gf: Dictionary = level["gravity_flip"]
		if bool(gf.get("enabled", false)):
			_player.gravity_flip_enabled = true
			_player.gravity_flip_rise_cap = float(
					gf.get("rise_speed_px_s", 900.0))
	# Door 9 D9-24: hand the E climb launch to the harness player
	# at build (mirroring level_runtime.setup -- the launch range
	# is NOT the zone rect, so the overlap poll cannot set it).
	for _sr in _scale_records:
		var _srd: Dictionary = _sr
		if float(_srd.get("launch_velocity", 0.0)) > 0.0:
			var _lx: Array = _srd.get("launch_x", [0.0, 0.0])
			_player.set_scale_launch(float(_srd["launch_velocity"]),
					float(_lx[0]), float(_lx[1]))
	_player.collision_layer = 1
	_player.collision_mask = 2
	# 6.0, matching player.gd (the 8.0 here was wrong; Round 4).
	_player.floor_snap_length = 6.0
	_player.position = Vector2(float(spawn["x"]),
			float(spawn["y"]) - float(_player_cfg["height"]) / 2.0)
	var pshape := CollisionShape2D.new()
	var prect := RectangleShape2D.new()
	prect.size = Vector2(float(_player_cfg["width"]),
			float(_player_cfg["height"]))
	pshape.shape = prect
	_player.add_child(pshape)
	_level_root.add_child(_player)
	_spawn_pos = _player.position
	_drive_kind = "harness"
	return true


# ---------------------------------------------------------------------------
# Door 7 spring support (28 Nov 2026, DESIGN-SPEC rev. 2 §2/§8)
# ---------------------------------------------------------------------------

func _spring_dicts(level: Dictionary) -> Array:
	var out: Array = []
	for pi in range((level.get("platforms", []) as Array).size()):
		var p: Dictionary = (level["platforms"] as Array)[pi]
		if str(p.get("kind", "")) == "spring":
			out.append({"idx": pi, "dict": p})
	return out


func _collect_spring_nodes(level: Dictionary) -> void:
	# Live spring nodes for this attempt, keyed by platform index.
	# Harness: the _spring_nodes built above. Game: scan the built
	# level tree for nodes carrying a `spring_subtype` property
	# (TTPlatform), matched to their data rect by live centre —
	# the glider's live centre is its appear_x, not its dock rect.
	_spring_live_nodes = {}
	if _drive_kind == "harness":
		for k in _spring_nodes.keys():
			_spring_live_nodes[k] = _spring_nodes[k]
		return
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	var found: Array = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		var st: Variant = n.get("spring_subtype")
		if st != null and str(st) != "":
			found.append(n)
		for c in n.get_children():
			stack.append(c)
	for sd in _spring_dicts(level):
		var p: Dictionary = sd["dict"]
		# Candidate live centres: a pad moves (ferry rest->far,
		# glider appear->dock, column rest->left, rack +step),
		# and later attempts collect AFTER it moved — matching
		# only the rest centre left L033 at live=1 and L035 at
		# live=0 on attempts 2-4.
		var want_xs: Array = [float(p.get("x", 0.0)) + float(p.get("w", 0.0)) * 0.5]
		var sub4: String = str(p.get("subtype", ""))
		if sub4 == "glider":
			want_xs = [float(p.get("appear_x", 0.0)) + float(p.get("w", 0.0)) * 0.5,
					float(p.get("dock_x", 0.0)) + float(p.get("w", 0.0)) * 0.5]
		elif sub4 == "ferry":
			want_xs.append(float(p.get("far_x", 0.0)) + float(p.get("w", 0.0)) * 0.5)
			# D7 recheck fix round 3 (M4): the settled post-return
			# position is merged-left (rest - 48, mirrored by
			# sweep_dir), not rest — a live node sitting there must
			# match too, like the column's left_x below.
			var _fdir: float = -1.0 if float(p.get("sweep_dir", 1.0)) < 0.0 else 1.0
			want_xs.append(float(p.get("rest_x", float(p.get("x", 0.0)))) - 48.0 * _fdir + float(p.get("w", 0.0)) * 0.5)
		elif sub4 == "column":
			want_xs.append(float(p.get("left_x", 0.0)) + float(p.get("w", 0.0)) * 0.5)
		elif sub4 == "hanging":
			want_xs.append(float(p.get("x", 0.0)) + float(p.get("w", 0.0)) * 0.5 + float(p.get("rack_step", 48.0)))
		var want_y: float = float(p.get("y", 0.0)) + float(p.get("h", 0.0)) * 0.5
		for n in found:
			var pos: Vector2 = (n as Node2D).position
			if absf(pos.y - want_y) > 2.0:
				continue
			for wx in want_xs:
				if absf(pos.x - float(wx)) <= 2.0:
					_spring_live_nodes[int(sd["idx"])] = n
					break
			if _spring_live_nodes.has(int(sd["idx"])):
				break


func _reset_game_spring_nodes() -> void:
	# Fix cycle 2 (L033 probe B): a fresh build never runs the
	# game's reset_state(), so TTPlatform's shared statics
	# (ferry_at_far_shared, rack_*) survive from the previous
	# attempt in the same process. On L033 the stale flag made
	# the glider appear on frame 1 of attempts 2-4 and glide to
	# its dock before the hero arrived (measured: docked 978 by
	# t=2.02 while the hero was still at x=446). Run the game's
	# own respawn reset on every spring node right after a fresh
	# build, before the first physics frame, so a fresh build
	# behaves like the first build.
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		var st: Variant = n.get("spring_subtype")
		if st != null and str(st) != "" and n.has_method("reset_state"):
			n.call("reset_state")
		for c in n.get_children():
			stack.append(c)


func _spring_node_pos(idx: int, level: Dictionary) -> Vector2:
	# Live centre of a spring pad (falls back to its data rest centre
	# when no live node was collected, e.g. before the first build).
	if _spring_live_nodes.has(idx):
		var n: Node = _spring_live_nodes[idx]
		if is_instance_valid(n) and n is Node2D:
			return (n as Node2D).position
	var p: Dictionary = (level["platforms"] as Array)[idx]
	return Vector2(float(p.get("x", 0.0)) + float(p.get("w", 0.0)) * 0.5,
			float(p.get("y", 0.0)) + float(p.get("h", 0.0)) * 0.5)


func _spring_is_rideable(p: Dictionary) -> bool:
	return str(p.get("subtype", "")) in ["ferry", "glider"]


func _spring_is_contact(p: Dictionary) -> bool:
	return str(p.get("subtype", "")) in ["static", "piston", "column", "hanging"]


# Per-frame spring update (harness mode only for launches; the
# flags are harmless in game mode where the real runtime owns the
# motion). Called from _play_attempt after _update_triggers, before
# _decide. Sets appeared/boarded/slid/ferry-at-far/rack flags on the
# harness nodes, advances the shared rack, and fires contact-spring
# launches via HarnessPlayer.spring_just.
func _update_springs(level: Dictionary) -> void:
	# Floor/launch tracking runs in BOTH modes (the game-mode
	# driver needs to know the hero just left a spring pad); the
	# harness node flags and spring_just launches below it are
	# harness-only — game mode launches in the real runtime.
	var feet: Vector2 = _feet_pos()
	var floor_body: Object = _floor_body()
	var on_floor: bool = _on_floor()
	# D7 recheck fix round 1: snapshot last frame's floor/air state
	# BEFORE the branches below overwrite it — `landed` (hero just
	# arrived on this pad) is computed from the PREVIOUS frame.
	# The old code read the just-overwritten values, so `landed`
	# was always false on a pad and the harness NEVER launched on
	# a contact spring (harness L031 FAIL).
	var _prev_floor_body: Object = _spring_floor_prev
	var _prev_air: bool = _spring_air_prev
	# Which spring (if any) the hero stands on, in either mode.
	var floor_spring_idx: int = -1
	if floor_body != null:
		for k in _spring_live_nodes.keys():
			if _spring_live_nodes[k] == floor_body:
				floor_spring_idx = int(k)
				break
	if on_floor and floor_spring_idx >= 0:
		_spring_floor_prev = floor_body
		_spring_air_prev = false
		_spring_launched = false
		_spring_ride_launched = false
	elif on_floor:
		# Standing on solid ground: any earlier spring is stale.
		_spring_floor_prev = null
		_spring_air_prev = false
		_spring_launched = false
	elif not on_floor:
		# Left the ground: if the last ground was a spring pad, the
		# hero is in a spring bounce (contact springs launch on
		# contact; a rideable-spring jump is flagged by the driver).
		if _spring_floor_prev != null and not _spring_launched:
			_spring_launched = true
			# The runtime applies the spring impulse a frame
			# AFTER the hero leaves the pad, so reading vy here
			# catches ~0 (clamped to 100) and the arc sim steers
			# a 100 px/s hop (L034 column never reached step 1).
			# Start at 100 and grow to the max |vy| seen while
			# airborne and rising below — the impulse (1093
			# nominal, first move 1067.08) lands in 1-2 frames
			# and the sim then steers from the true v.
			_spring_launch_v = 100.0
			_spring_launch_pad = -1
			for k2 in _spring_live_nodes.keys():
				if _spring_live_nodes[k2] == _spring_floor_prev:
					_spring_launch_pad = int(k2)
					break
			_spring_launch_pos = feet
			# D7 recheck fix round 1 (L035, Cycle 2): the capture
			# above runs a frame AFTER the impulse, so `feet` is
			# already ~18 px above the pad top — the arc sim then
			# re-applies the full launch velocity from the risen
			# position, double-counts the rise, and overshoots the
			# landing (L035's +1 flight scored a pit at 717,765).
			# Snap the launch y to the pad's live top (the surface
			# the spring launched from); the x is the hero's
			# position at launch and stays as captured.
			if _spring_launch_pad >= 0 and _spring_live_nodes.has(_spring_launch_pad):
				var _ln2: Object = _spring_live_nodes[_spring_launch_pad]
				if _ln2 != null and is_instance_valid(_ln2) and _ln2 is Node2D:
					var _lp2: Dictionary = (level.get("platforms", []) as Array)[_spring_launch_pad]
					var _top2: float = (_ln2 as Node2D).position.y - float(_lp2.get("h", 8.0)) * 0.5
					_spring_launch_pos = Vector2(feet.x, _top2)
		_spring_air_prev = true
	# While airborne and rising after a spring launch, grow the
	# captured launch velocity to the max |vy| observed — the
	# impulse applies a frame after the hero leaves the pad.
	if _spring_launched and _player != null and is_instance_valid(_player) \
			and float(_player.velocity.y) < 0.0:
		_spring_launch_v = maxf(_spring_launch_v,
				clampf(absf(float(_player.velocity.y)), 0.0, 1093.0))
	if _drive_kind != "harness":
		return
	# Ferry-at-far is shared: the glider node reads it.
	var ferry_far: bool = false
	for k in _spring_nodes.keys():
		var nd: SpringPlatform = _spring_nodes[k]
		if nd.spring_subtype == "ferry" and nd.at_far:
			ferry_far = true
	# Rack approach direction: the hero's actual horizontal motion
	# this frame (+1 right, -1 left; +1 when still). Mirrors the
	# runtime's sweep_dir without needing a mirror flag.
	var rack_dir: float = 1.0
	if feet.x < _prev_feet_x:
		rack_dir = -1.0
	# Per-node flags + appear/board/rack/contact events.
	var contact_node: SpringPlatform = null
	for k in _spring_nodes.keys():
		var nd2: SpringPlatform = _spring_nodes[k]
		var p2: Dictionary = (level["platforms"] as Array)[int(k)]
		# Appear on approach (hidden gap springs / piston).
		if nd2.spring_hidden and not nd2.appeared:
			var tx2: float = float(p2.get("trigger_x", 0.0))
			if (_prev_feet_x - tx2) * (feet.x - tx2) <= 0.0 \
					and feet.x != _prev_feet_x:
				nd2.appeared = true
				if nd2.shape != null:
					nd2.shape.set_deferred("disabled", false)
				nd2.set_deferred("collision_layer", 2)
		nd2.boarded = on_floor and floor_body == nd2
		if nd2.spring_subtype == "column":
			# D7 recheck fix round 1 (R-8): slide trigger feet ~270.
			if feet.y > 270.0:
				nd2.slid_trigger = true
		if nd2.spring_subtype == "glider":
			nd2.ferry_at_far = ferry_far
			if ferry_far and not nd2.appeared:
				nd2.appeared = true
				if nd2.shape != null:
					nd2.shape.set_deferred("disabled", false)
				nd2.set_deferred("collision_layer", 2)
		if nd2.spring_subtype == "hanging":
			nd2.rack_offset = _spring_rack_offset
			if nd2.boarded:
				_spring_rack_ever_contacted = true
			# Approach trigger (D7 recheck fix, R-1/R-2/R-3): a
			# shift fires when the AIRBORNE hero's leading edge
			# first reaches this pad's base bar — NOT per
			# bounce-contact. Mirrors platform_node.gd (same 24 px
			# step gate, same pad-2 anomaly note there).
			if not bool(_spring_rack_passed.get(int(k), false)) \
					and not on_floor \
					and absf(feet.x - _prev_feet_x) <= 24.0:
				# BASE bar (rest edge), matching the runtime:
				# platform_node.gd fires on rect.position.x and
				# `rect` is the REST rect, assigned once at build
				# and never updated. (Fix round 2 Cycle 1 tried
				# the live edge here; it re-fires every frame as
				# the bar runs away with the rack — reverted.)
				var bar: float = float(p2.get("x", 0.0))
				if rack_dir < 0.0:
					bar += float(p2.get("w", 0.0))
				var lead: float = feet.x + 7.5 * rack_dir
				var prev_lead: float = _prev_feet_x + 7.5 * rack_dir
				if (prev_lead - bar) * rack_dir < 0.0 \
						and (lead - bar) * rack_dir >= 0.0:
					_spring_rack_passed[int(k)] = true
					_spring_rack_target = minf(96.0,
							_spring_rack_target + nd2.rack_step)
					# H-R1 (HYPOTHESIS ONLY): arm the return only
					# if no pad contact preceded this shift, and
					# only if no return is already scheduled.
					if not _spring_rack_ever_contacted \
							and _spring_rack_return_at < 0.0:
						_spring_rack_return_pending = true
		if _spring_is_contact(p2) and nd2.boarded:
			contact_node = nd2
	# Rack (D7 recheck fix, H-R1 HYPOTHESIS ONLY): the return fires
	# 0.60 s after an armed shift completes; once the hero has
	# contacted a pad, the rack latches at its current offset.
	if _spring_rack_return_pending \
			and _spring_rack_offset == _spring_rack_target:
		_spring_rack_return_at = _elapsed + 0.6
		_spring_rack_return_pending = false
	if _spring_rack_return_at >= 0.0 \
			and _elapsed >= _spring_rack_return_at:
		_spring_rack_target = 0.0
		_spring_rack_return_at = -1.0
	if _spring_rack_offset != _spring_rack_target:
		var rs: float = 240.0
		for k2 in _spring_nodes.keys():
			var nd3: SpringPlatform = _spring_nodes[k2]
			if nd3.spring_subtype == "hanging":
				rs = nd3.rack_speed
				break
		_spring_rack_offset = move_toward(_spring_rack_offset,
				_spring_rack_target, rs * (1.0 / 60.0))
	# Contact launch: the hero LANDED on a contact spring this frame
	# (was airborne, or on a different body — from the PREVIOUS
	# frame's snapshot above). D7 recheck fix round 1 (M2): the
	# piston's first launch is a STANDARD 1093 launch from the rest
	# top (no carry, no 610 impulse, no ext>=126 gate); a re-contact
	# launches at 1093 too. spring_launch_v is the FIRST-MOVE
	# magnitude (1093 -> 1067.08); the harness player negates it.
	if contact_node != null and _player is HarnessPlayer:
		var hp: HarnessPlayer = _player as HarnessPlayer
		var landed: bool = _prev_floor_body != contact_node or _prev_air
		if landed:
			hp.spring_launch_v = _spring_first_move_v(contact_node.launch_velocity)
			hp.spring_launch_rise = 0.0
			hp.spring_just = true
			_spring_launched = true
			_spring_launch_pad = -1
			for k3 in _spring_nodes.keys():
				if _spring_nodes[k3] == contact_node:
					_spring_launch_pad = int(k3)
					break
	_spring_floor_prev = floor_body if (floor_body is SpringPlatform) else null
	_spring_air_prev = not on_floor


# --- Door 7 route planner (BFS over landing surfaces) ---
# Nodes are platform indices; the goal is the platform under the
# door. Edges: walk (same top, touching x-ranges), jump (frozen
# envelope rise <= 48 / gap <= 80 — the ballistic planner verifies
# the real jump later), drop (fall + steer), spring launch (per-edge
# airtime x 243 px/s, rise ~192.1 px for the 1093 launch — the same
# edge model as the checker, D7-10; the piston's first launch is a
# standard 1093 launch from the rest top, so it routes like a
# standard launch). Waypoints
# are the BFS path (excluding the start platform) plus the door.
# No level id or template is read: the route comes from geometry.

func _spring_route_for(level: Dictionary) -> Array:
	var plats: Array = level.get("platforms", []) as Array
	if plats.is_empty():
		return []
	var has_spring: bool = false
	for p in plats:
		if str((p as Dictionary).get("kind", "")) == "spring":
			has_spring = true
			break
	if not has_spring:
		return []
	var spawn: Dictionary = level.get("spawn", {})
	var door: Dictionary = level.get("door", {})
	var sx: float = float(spawn.get("x", 0.0))
	var sy: float = float(spawn.get("y", 0.0))
	var dx: float = float(door.get("x", 0.0))
	var dy: float = float(door.get("y", 0.0))
	var start: int = _spring_platform_under(plats, sx, sy)
	var goal: int = _spring_platform_under(plats, dx, dy)
	if start < 0 or goal < 0:
		return []
	# BFS over (node, depth, used_spring): routes revisit platforms
	# (L031's floor four times; L034's step 1/2 on the descent), so
	# `seen` is keyed by state, not by node. Max depth 14. The goal
	# is accepted only on a path that used a spring — the L031
	# right-wall shortcut and the L034 column-top shortcut use none.
	var prev: Dictionary = {}
	var seen: Dictionary = {}
	var queue: Array = [[start, 0, false, sx]]
	seen["%d|0|false|%d" % [start, int(sx)]] = true
	var found_key: String = ""
	var found_used: bool = false
	while not queue.is_empty() and found_key == "":
		var cur_state: Array = queue.pop_front()
		var cur: int = int(cur_state[0])
		var cur_depth: int = int(cur_state[1])
		var cur_used: bool = bool(cur_state[2])
		var cur_entry: float = float(cur_state[3])
		if cur_depth >= 14:
			continue
		for nb in _spring_neighbours(level, cur, cur_entry):
			var nbi: int = int(nb)
			var nb_used: bool = cur_used or str(plats[cur].get("kind", "")) == "spring" or str(plats[nbi].get("kind", "")) == "spring"
			if nbi == goal:
				if nb_used and _spring_goal_entry_ok(level, cur, goal, dx, cur_entry):
					prev["%d|%d|%s|%d" % [goal, cur_depth + 1, str(nb_used), int(cur_entry)]] = [cur, cur_depth, cur_used, cur_entry]
					found_key = "%d|%d|%s|%d" % [goal, cur_depth + 1, str(nb_used), int(cur_entry)]
					found_used = nb_used
					break
				# Not accepted as the goal yet: the goal platform
				# can still be an INTERMEDIATE (L031's floor is
				# both the entry and the goal) — fall through and
				# queue it instead of dropping the edge.
			var nb_land: Array = _spring_edge_landing(level, cur, nbi, cur_entry)
			var nb_entry: float = float((plats[nbi] as Dictionary).get("x", 0.0)) + float((plats[nbi] as Dictionary).get("w", 0.0)) * 0.5
			if not nb_land.is_empty():
				# Entry is the safe landing interval that lets the
				# hero CONTINUE: the interval whose door-nearest
				# point walks clean to the door. The raw midpoint
				# is wrong when a launch crosses an armed strip:
				# fl1->floor lands in [180,538] but the midpoint
				# (359) sits BEFORE S1, and from there the walk
				# to fl2's takeoff crosses S1's trigger — which
				# emptied L031's route. The official hero lands
				# in [487.5,538], past S1.
				var nb_top: float = float((plats[nbi] as Dictionary).get("y", 0.0))
				var nb_from_cx: float = float((plats[cur] as Dictionary).get("x", 0.0)) + float((plats[cur] as Dictionary).get("w", 0.0)) * 0.5
				var nb_safe: Array = _spring_safe_intervals(level,
						float(nb_land[0]), float(nb_land[1]), nb_top, nb_from_cx)
				var nb_best: Array = []
				var nb_best_d: float = 1.0e9
				for s_iv3 in nb_safe:
					if float(s_iv3[1]) - float(s_iv3[0]) < 1.0:
						continue
					var p3: float = clampf(dx, float(s_iv3[0]), float(s_iv3[1]))
					if _spring_span_clear(level, minf(p3, dx), maxf(p3, dx),
							nb_top, p3) and absf(p3 - dx) < nb_best_d:
						nb_best_d = absf(p3 - dx)
						nb_best = s_iv3
				if nb_best.is_empty():
					for s_iv3 in nb_safe:
						if float(s_iv3[1]) - float(s_iv3[0]) < 1.0:
							continue
						var p3b: float = clampf(dx, float(s_iv3[0]), float(s_iv3[1]))
						if absf(p3b - dx) < nb_best_d:
							nb_best_d = absf(p3b - dx)
							nb_best = s_iv3
				if not nb_best.is_empty():
					nb_entry = (float(nb_best[0]) + float(nb_best[1])) * 0.5
				else:
					nb_entry = (float(nb_land[0]) + float(nb_land[1])) * 0.5
			var key: String = "%d|%d|%s|%d" % [nbi, cur_depth + 1, str(nb_used), int(nb_entry)]
			if not seen.has(key):
				seen[key] = true
				prev[key] = [cur, cur_depth, cur_used, cur_entry]
				queue.append([nbi, cur_depth + 1, nb_used, nb_entry])
	if found_key == "":
		return []
	var path: Array = []
	var cur2: Array = [goal, int(found_key.split("|")[1]), found_used, int(found_key.split("|")[3])]
	while not (int(cur2[0]) == start and int(cur2[1]) == 0):
		path.push_front(int(cur2[0]))
		cur2 = prev["%d|%d|%s|%d" % [int(cur2[0]), int(cur2[1]), str(bool(cur2[2])), int(cur2[3])]]
	var out: Array = []
	for pi in path:
		var pd: Dictionary = plats[int(pi)]
		out.append({"pi": int(pi), "kind": str(pd.get("kind", "")),
			"subtype": str(pd.get("subtype", "")),
			"cx": float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) * 0.5,
			"top": float(pd.get("y", 0.0))})
	out.append({"pi": -1, "kind": "door", "subtype": "",
		"cx": dx, "top": dy})
	return out


# Is there a >= 1 px safe centre interval on [l, r] at `top`?
# (1 px: the L032 piston->P4 landing has a 3.5 px safe centre
# interval [993.5,997] — a real landing, rect fully clear of
# the teeth. The BFS check is existence only; the arc sim
# verifies the actual landing with its 8 px rect-overlap rule.
# The P4 teeth sliver stays rejected: its expanded lethal span
# leaves an EMPTY interval, not a small one.)
func _spring_safe_span(level: Dictionary, l: float, r: float,
		top: float, approach_x: float) -> bool:
	if r - l < 1.0:
		return false
	for iv in _spring_safe_intervals(level, l, r, top, approach_x):
		if float(iv[1]) - float(iv[0]) >= 1.0:
			return true
	return false


# Can the hero walk on the goal platform from the landing of the
# `from_pi` edge to the door without crossing a spike strip? The
# walk starts at the safe landing point nearest the door.
# Lethal spike sub-spans seated on `top` for a hero approaching
# from `approach_x`, in CENTRE space: each span is expanded by 7.5
# (half the 15 px hero width), because the hero's RECT must clear
# the teeth, not just his centre. Retract strips: only the part
# before their trigger; trigger strips: lethal only if the
# approach/landing reaches past trigger_x; static: the whole strip.
# Seat tolerance is 8 px: L032's teeth float 4 px above their
# platform top (teeth bottom 436, platform top 440).
func _spring_lethal_spans(level: Dictionary, top: float,
		approach_x: float) -> Array:
	var out: Array = []
	for h in (level.get("hazards", []) as Array):
		var hd: Dictionary = h
		if str(hd.get("type", "")) != "spikes":
			continue
		var hy: float = float(hd.get("y", 0.0))
		var hh: float = float(hd.get("h", 0.0))
		if top < hy - 2.0 or top > hy + hh + 8.0:
			continue
		var hx: float = float(hd.get("x", 0.0)) - 7.5
		var hr: float = hx + float(hd.get("w", 0.0)) + 15.0
		if hd.has("retract_trigger_x"):
			var rt: float = float(hd["retract_trigger_x"])
			if approach_x >= rt:
				continue  # already retracted
			hr = minf(hr, rt)
			if hr <= hx:
				continue
		elif hd.has("trigger_x"):
			var tt: float = float(hd["trigger_x"])
			if approach_x < tt and hr <= tt:
				continue  # never reached, never arms
		out.append([hx, hr])
	return out


# Safe centre intervals on [l, r] at `top` (outside all lethal spans).
func _spring_safe_intervals(level: Dictionary, l: float, r: float,
		top: float, approach_x: float) -> Array:
	var safe: Array = [[l, r]]
	for iv in _spring_lethal_spans(level, top, approach_x):
		var next_safe: Array = []
		for s_iv in safe:
			var a0: float = float(s_iv[0])
			var a1: float = float(s_iv[1])
			if float(iv[1]) <= a0 or float(iv[0]) >= a1:
				next_safe.append(s_iv)
				continue
			if float(iv[0]) > a0:
				next_safe.append([a0, float(iv[0])])
			if float(iv[1]) < a1:
				next_safe.append([float(iv[1]), a1])
		safe = next_safe
		if safe.is_empty():
			return []
	return safe


# True when the span [l, r] at `top` contains no lethal spike part.
func _spring_span_clear(level: Dictionary, l: float, r: float,
		top: float, approach_x: float) -> bool:
	for iv in _spring_lethal_spans(level, top, approach_x):
		if float(iv[1]) > l and float(iv[0]) < r:
			return false
	return true


# Landing interval on `to_pi` for the from_pi -> to_pi edge,
# mirroring _spring_neighbours (walk/jump/drop/launch). Empty
# when no such edge exists. The goal-entry check must use THIS,
# not fx+-200: the L031 ledge->floor drop lands at [48,217] or
# [1159,1248], and only the interval the hero actually lands in
# decides whether the walk to the door is clear.
func _spring_edge_landing(level: Dictionary, from_pi: int,
		to_pi: int, entry_x: float = -1.0) -> Array:
	var plats: Array = level.get("platforms", []) as Array
	var a: Dictionary = plats[from_pi]
	var b: Dictionary = plats[to_pi]
	var a_top: float = float(a.get("y", 0.0))
	var a_l: float = float(a.get("x", 0.0))
	var a_r: float = a_l + float(a.get("w", 0.0))
	var a_cx: float = (a_l + a_r) * 0.5
	# The drop's walk to an edge is measured from the hero's
	# ENTRY point, not the platform centre: the L031 ledge
	# centre (688) sits under the ceiling beam, which made both
	# edge walks "blocked" and returned [] — the BFS then fell
	# back to the floor's centre (648) and took the lethal
	# floor->fl2 shortcut. The hero enters at the spawn (454).
	var walk_from_e: float = entry_x if entry_x >= 0.0 else a_cx
	var b_top: float = float(b.get("y", 0.0))
	var b_l: float = float(b.get("x", 0.0))
	if str(b.get("kind", "")) == "spring" and str(b.get("subtype", "")) == "column":
		b_l = float(b.get("left_x", b_l))
	if str(b.get("kind", "")) == "spring" and str(b.get("subtype", "")) == "glider":
		b_l = float(b.get("appear_x", b_l))
	var b_r: float = b_l + float(b.get("w", 0.0))
	var rise_b: float = a_top - b_top
	var gap: float = 0.0
	if b_r < a_l:
		gap = a_l - b_r
	elif a_r < b_l:
		gap = b_l - a_r
	if absf(rise_b) <= 3.0 and gap <= 0.0:
		return [maxf(a_l, b_l), minf(a_r, b_r)]
	if rise_b >= -3.0 and rise_b <= 48.0 and gap <= 80.0:
		return [maxf(b_l, a_l - 97.0), minf(b_r, a_r + 97.0)]
	# A spring fires on contact: its landing IS a launch, never
	# a plain drop. The drop branch below must not shadow it —
	# fl2->floor returned the drop interval [594,658] (off the
	# pad's left edge) instead of the launch interval [468,826],
	# whose safe part [775.5,826] is the only door-walk entry;
	# that emptied L031's route.
	if str(a.get("kind", "")) == "spring" and rise_b <= 193.0:
		var origin_x: float = a_cx
		if str(a.get("subtype", "")) == "ferry":
			origin_x = float(a.get("far_x", a_l)) + float(a.get("w", 0.0)) * 0.5
		elif str(a.get("subtype", "")) == "glider":
			origin_x = float(a.get("dock_x", a_l)) + float(a.get("w", 0.0)) * 0.5
		elif str(a.get("subtype", "")) == "column":
			origin_x = float(a.get("left_x", a_l)) + float(a.get("w", 0.0)) * 0.5
		var reach: float = _spring_launch_reach(1093.0, -rise_b)
		return [maxf(b_l, origin_x - reach), minf(b_r, origin_x + reach)]
	if rise_b < -3.0:
		var drop: float = -rise_b
		var reach_d: float = 243.0 * sqrt(2.0 * drop / 3110.0) + 15.0
		if gap > reach_d:
			return []
		var l_lo: float = maxf(b_l, a_l - reach_d)
		var l_hi: float = minf(b_r, a_l + reach_d)
		var r_lo: float = maxf(b_l, a_r - reach_d)
		var r_hi: float = minf(b_r, a_r + reach_d)
		if l_hi >= l_lo and _spring_walk_clear(level, from_pi, walk_from_e, a_l):
			return [l_lo, l_hi]
		if r_hi >= r_lo and _spring_walk_clear(level, from_pi, walk_from_e, a_r):
			return [r_lo, r_hi]
		return []
	return []


func _spring_goal_entry_ok(level: Dictionary, from_pi: int,
		goal_pi: int, door_x: float, entry_x: float = -1.0) -> bool:
	var plats: Array = level.get("platforms", []) as Array
	var g: Dictionary = plats[goal_pi]
	var gl: float = float(g.get("x", 0.0))
	var gr: float = gl + float(g.get("w", 0.0))
	var top: float = float(g.get("y", 0.0))
	var f: Dictionary = plats[from_pi]
	var fx: float = float(f.get("x", 0.0)) + float(f.get("w", 0.0)) * 0.5
	var landing: Array = _spring_edge_landing(level, from_pi, goal_pi, entry_x)
	if landing.is_empty():
		return false
	# Candidate landing points on the goal: every safe interval's
	# point nearest the door. The walk from any of them to the door
	# must be entirely clear of lethal spikes.
	var lo: float = float(landing[0])
	var hi: float = float(landing[1])
	var safe: Array = _spring_safe_intervals(level, lo, hi, top, fx)
	for s_iv2 in safe:
		if float(s_iv2[1]) - float(s_iv2[0]) < 1.0:
			continue
		var p: float = clampf(door_x, float(s_iv2[0]), float(s_iv2[1]))
		if _spring_span_clear(level, minf(p, door_x), maxf(p, door_x),
				top, p):
			return true
	return false


func _spring_platform_under(plats: Array, x: float, y: float) -> int:
	var best: int = -1
	var best_d: float = 1e9
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		var top: float = float(p.get("y", 0.0))
		if absf(top - y) > 4.0:
			continue
		var l: float = float(p.get("x", 0.0))
		var r: float = l + float(p.get("w", 0.0))
		if x >= l - 7.5 and x <= r + 7.5:
			var d: float = absf(top - y)
			if d < best_d:
				best_d = d
				best = pi
	return best


func _spring_first_move_v(nominal_v: float) -> float:
	# D7 recheck fix round 1 (M1/M3): the runtime's contact launches
	# pre-compensate (+g*dt/2) and its jump launches compensate the
	# other way, so the FIRST MOVE of a nominal launch is
	# nominal - g*dt/2 (1093 -> 1067.08 px/s at g=3110, rise 192.1).
	# The arc sim and the harness player both take this magnitude.
	return nominal_v - float(_player_cfg.get("gravity", 3110.0)) / 120.0


func _spring_launch_reach(v: float, drop: float) -> float:
	# Per-edge spring reach (checker D7-10 model): rise from the
	# launch, fall time from the drop, reach = airtime x 243.
	var g: float = 3110.0
	var rise: float = v * v / (2.0 * g)
	var t_up: float = v / g
	var fall_dist: float = rise + drop
	var t_down: float = 0.0
	if fall_dist <= 57.9:
		t_down = sqrt(maxf(0.0, 2.0 * fall_dist / g))
	else:
		t_down = 0.193 + (fall_dist - 57.9) / 600.0
	return (t_up + t_down) * 243.0


# True when the hero can walk along platform `a_pi`'s top from
# x0 to x1: no other solid walls the span. A rect walls only
# when its top is > 57 px above the platform top (the frozen
# jump's rise) and it reaches into the hero's body space —
# e.g. the L031 ceiling beam [484,56,792,240] whose bottom
# meets the ledge top at 296 and walls the hero off at x476.5.
# Shorter steps (the 12 px ledge spring sitting ON the ledge)
# are jumpable, not walls — the old rule emptied L031's route.
# `exclude_pi` is the target platform (the hero walks TO it).
func _spring_walk_clear(level: Dictionary, a_pi: int,
		x0: float, x1: float, exclude_pi: int = -1) -> bool:
	var plats: Array = level.get("platforms", []) as Array
	var a_top: float = float((plats[a_pi] as Dictionary).get("y", 0.0))
	var lo: float = minf(x0, x1)
	var hi: float = maxf(x0, x1)
	for ci in range(plats.size()):
		if ci == a_pi or ci == exclude_pi:
			continue
		var cp: Dictionary = plats[ci]
		if str(cp.get("kind", "")) == "visual":
			continue
		var cl: float = float(cp.get("x", 0.0))
		var cr: float = cl + float(cp.get("w", 0.0))
		var ct: float = float(cp.get("y", 0.0))
		var cb: float = ct + float(cp.get("h", 0.0))
		if cr <= lo or cl >= hi:
			continue
		if cb > a_top - 39.0 and ct < a_top - 57.0:
			return false
	return true



# L034 probe (fix round 2): does a fall from platform `from_pi`'s
# edge on `side` (-1 left, +1 right) actually land on platform
# `to_pi`? The interval/reach math alone admits falls that land on
# an intermediate slab or pin on the departure platform's own face
# (column -> floor lands on step 1; step 1 -> floor left departure
# pins on step 1's face at x236.5). The fall is simulated from the
# post-drop centre (edge -/+ 7.5), steering toward the widest safe
# landing interval, with the arc sim's wall clamping (the same
# simulation the airborne driver already uses).
func _spring_drop_fall_ok(level: Dictionary, from_pi: int, to_pi: int,
		side: float, walk_from: float) -> bool:
	var plats: Array = level.get("platforms", []) as Array
	var a: Dictionary = plats[from_pi]
	var b: Dictionary = plats[to_pi]
	var a_top: float = float(a.get("y", 0.0))
	var a_l: float = float(a.get("x", 0.0))
	var a_r: float = a_l + float(a.get("w", 0.0))
	var a_cx: float = (a_l + a_r) * 0.5
	var b_top: float = float(b.get("y", 0.0))
	var b_l: float = float(b.get("x", 0.0))
	if str(b.get("kind", "")) == "spring" and str(b.get("subtype", "")) == "column":
		b_l = float(b.get("left_x", b_l))
	if str(b.get("kind", "")) == "spring" and str(b.get("subtype", "")) == "glider":
		b_l = float(b.get("appear_x", b_l))
	var b_r: float = b_l + float(b.get("w", 0.0))
	var drop: float = b_top - a_top
	if drop <= 3.0:
		return false
	var reach_d: float = 243.0 * sqrt(2.0 * drop / 3110.0) + 15.0
	var dep_edge: float = a_l if side < 0.0 else a_r
	var lo: float = maxf(b_l, dep_edge - reach_d)
	var hi: float = minf(b_r, dep_edge + reach_d)
	if hi < lo:
		return false
	var safe: Array = _spring_safe_intervals(level, lo, hi, b_top, a_cx)
	var best_mid: float = 0.0
	var best_w: float = -1.0
	for s_iv in safe:
		var w_iv: float = float(s_iv[1]) - float(s_iv[0])
		if w_iv > best_w:
			best_w = w_iv
			best_mid = (float(s_iv[0]) + float(s_iv[1])) * 0.5
	if best_w < 1.0:
		return false
	if not _spring_walk_clear(level, from_pi, walk_from, dep_edge, to_pi):
		return false
	if not _spring_span_clear(level, minf(walk_from, dep_edge),
			maxf(walk_from, dep_edge), a_top, walk_from):
		return false
	var post: float = dep_edge - 7.5 if side < 0.0 else dep_edge + 7.5
	var fdir: float = 0.0
	if best_mid > post + 8.0:
		fdir = 1.0
	elif best_mid < post - 8.0:
		fdir = -1.0
	var land: Dictionary = _spring_arc_land(level, Vector2(post, a_top), fdir, 0.0, from_pi)
	return int(land.get("pi", -1)) == to_pi


func _spring_neighbours(level: Dictionary, cur: int, entry_x: float = -1.0) -> Array:
	var plats: Array = level.get("platforms", []) as Array
	var a: Dictionary = plats[cur]
	var a_top: float = float(a.get("y", 0.0))
	var a_l: float = float(a.get("x", 0.0))
	var a_r: float = a_l + float(a.get("w", 0.0))
	var a_cx: float = (a_l + a_r) * 0.5
	var is_spring: bool = str(a.get("kind", "")) == "spring"
	# The hero enters this platform at entry_x (the spawn, or the
	# previous edge's landing midpoint) — the walk to a departure
	# edge is measured from THERE, not from the platform centre:
	# the L031 ledge centre (688) sits under the ceiling beam,
	# which made every walk-clear check fail and emptied the route.
	var walk_from: float = entry_x if entry_x >= 0.0 else a_cx
	var origin_x: float = a_cx
	if is_spring:
		# Launch origin: where the hero actually launches from.
		if str(a.get("subtype", "")) == "ferry":
			origin_x = float(a.get("far_x", a_l)) + float(a.get("w", 0.0)) * 0.5
		elif str(a.get("subtype", "")) == "glider":
			origin_x = float(a.get("dock_x", a_l)) + float(a.get("w", 0.0)) * 0.5
		elif str(a.get("subtype", "")) == "column":
			origin_x = float(a.get("left_x", a_l)) + float(a.get("w", 0.0)) * 0.5
	var out: Array = []
	for bi in range(plats.size()):
		if bi == cur:
			continue
		var b: Dictionary = plats[bi]
		if str(b.get("kind", "")) == "visual":
			continue
		var b_top: float = float(b.get("y", 0.0))
		var b_l: float = float(b.get("x", 0.0))
		# Landing rect: the column's SLID position; the glider's
		# APPEAR position (the hero boards it there, then rides it
		# to the dock — the launch origin above is the dock).
		if str(b.get("kind", "")) == "spring" and str(b.get("subtype", "")) == "column":
			b_l = float(b.get("left_x", b_l))
		if str(b.get("kind", "")) == "spring" and str(b.get("subtype", "")) == "glider":
			b_l = float(b.get("appear_x", b_l))
		var b_r: float = b_l + float(b.get("w", 0.0))
		var gap: float = 0.0
		if b_r < a_l:
			gap = a_l - b_r
		elif a_r < b_l:
			gap = b_l - a_r
		var rise_b: float = a_top - b_top
		# Walk: same top, touching, and the shared span has a safe
		# stance (no spike strip across it).
		if absf(rise_b) <= 3.0 and gap <= 0.0:
			var wl: float = maxf(a_l, b_l)
			var wr: float = minf(a_r, b_r)
			if _spring_safe_span(level, wl, wr, a_top, a_cx):
				out.append(bi)
			continue
		# Frozen jump: rise <= 48, gap <= 80, safe landing span,
		# and the hero can walk to the takeoff point. Onto a
		# HIGHER platform the takeoff is from under it (not the
		# platform edge); across a gap it is the edge. The walk
		# must be clear of walls (the L031 beam) AND of lethal
		# spikes — without the hazard check the BFS walked the
		# L031 floor straight across armed strip S1 to fl2.
		if rise_b >= -3.0 and rise_b <= 48.0 and gap <= 80.0:
			var jl: float = maxf(b_l, a_l - 97.0)
			var jr: float = minf(b_r, a_r + 97.0)
			var takeoff: float = a_r if b_l >= a_cx else a_l
			if rise_b > 3.0:
				takeoff = clampf((b_l + b_r) * 0.5, a_l, a_r)
			if _spring_safe_span(level, jl, jr, b_top, a_cx) \
					and _spring_walk_clear(level, cur, walk_from, takeoff, bi) \
					and _spring_span_clear(level, minf(walk_from, takeoff),
						maxf(walk_from, takeoff), a_top, walk_from):
				out.append(bi)
			continue
		# Drop: B below within fall-steer reach, safe landing span,
		# and the fall corridor crosses no other solid (the L034
		# hanging column blocks the direct floor shortcut).
		if rise_b < -3.0:
			var drop: float = -rise_b
			var t_fall: float = sqrt(2.0 * drop / 3110.0)
			var reach_d: float = 243.0 * t_fall + 15.0
			if gap <= reach_d:
				# L034 probe (fix round 2): admit the drop only
				# if EITHER departure's simulated fall actually
				# lands on B (see _spring_drop_fall_ok). The old
				# corridor rect missed faces whose top is AT the
				# departure/landing top (step 1's own left face)
				# and let a bad left departure veto a good right
				# one (platform 5 -> floor).
				if _spring_drop_fall_ok(level, cur, bi, -1.0, walk_from) \
					or _spring_drop_fall_ok(level, cur, bi, 1.0, walk_from):
					out.append(bi)
				continue
		# Spring launch: B at most 193 px above the pad (the old
		# `rise_b >= -182` gate was backwards and admitted 468 px
		# launches to the ceiling beam; 191.0 in fix round 1,
		# 193.0 in Cycle 2 for the 1093 nominal, rise 192.1).
		# Reach is per-edge with the
		# SIGNED drop (a landing above the pad falls only
		# rise - height). Landing needs a safe span.
		if is_spring and rise_b <= 193.0:
			var drop2: float = -rise_b
			var reach: float = _spring_launch_reach(1093.0, drop2)
			var ll: float = maxf(b_l, origin_x - reach)
			var lr: float = minf(b_r, origin_x + reach)
			if ll <= lr and _spring_safe_span(level, ll, lr, b_top, origin_x):
				# L034 probe (fix round 2): the reach interval
				# admits launches whose arc lands on an
				# INTERMEDIATE platform first (column -> floor
				# lands on step 1 at x261, never the floor).
				# Admit only if the simulated arc from the
				# launch origin actually lands on B for some
				# steering dir.
				var arc_ok: bool = false
				for cand_dir in [-1.0, 0.0, 1.0]:
					var land: Dictionary = _spring_arc_land(level,
						Vector2(origin_x, a_top), cand_dir,
						_spring_first_move_v(1093.0), cur)
					if int(land.get("pi", -1)) == bi:
						arc_ok = true
						break
				if arc_ok:
					out.append(bi)
				continue
	return out


# Effective rack offset/target for the sim (D7 recheck fix round 1,
# L035, Cycle 2; fix round 2): in GAME mode the harness mirror
# (_spring_rack_*) is stale — it only runs in harness mode, where
# _spring_nodes exist — so derive the offset from the LIVE hanging
# nodes' positions (the runtime's true rack state) and the target
# from the runtime's TRUE shared target (TTPlatform.
# rack_target_shared). Fix round 2: the old target inference
# (next multiple of 48 >= the offset) is WRONG after the H-R1
# return — with off=60 it read tgt=96 when the real target had
# already returned to 0, so the sim held pad 3 at +96 while the
# real pad had slid back (L035 PAD3-MISS, died 886.8,763.2). The
# target must be allowed BELOW the offset.
# In harness/planner mode there are no live nodes, so fall back
# to the mirror (which maintains its own target, return included).
# Returns Vector2(offset, target).
func _spring_rack_live_state(level: Dictionary) -> Vector2:
	var off: float = _spring_rack_offset
	var tgt: float = _spring_rack_target
	var plats: Array = level.get("platforms", []) as Array
	var _live_found: bool = false
	for pi in range(plats.size()):
		var pd: Dictionary = plats[pi]
		if str(pd.get("kind", "")) == "spring" and str(pd.get("subtype", "")) == "hanging" \
				and _spring_live_nodes.has(pi):
			var ln: Object = _spring_live_nodes[pi]
			if ln != null and is_instance_valid(ln) and ln is Node2D:
				var base_cx: float = float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) * 0.5
				off = (ln as Node2D).position.x - base_cx
				_live_found = true
				break
	off = maxf(off, 0.0)
	if _live_found:
		tgt = float(TTPlatform.rack_target_shared)
	else:
		tgt = _spring_rack_target
	tgt = clampf(tgt, 0.0, 96.0)
	return Vector2(off, tgt)


# Simulate a spring bounce arc (discrete 60 Hz, gravity-first like
# the runtime/checker: for a launch, vy starts at -v - g*dt, so
# gravity's first step leaves the first move at -v; for a drop
# (v == 0) vy starts at 0, so the first move is the gravity step
# down — the launch formula would hover the hero at the departure
# top and fake-land him back on it. vx = dir * 243). `v` is the
# FIRST-MOVE magnitude (1067.08 for a nominal 1093 launch, D7
# recheck fix round 1 M1/M3), not the nominal launch velocity.
# Returns {x, y, pi} of the first top landing, or {x, y, pi: -1}
# at the lowest point reached (pit fall). Wall faces clamp
# horizontal motion like the engine (feet inside a solid's
# y-span block x until the feet clear its top).
func _spring_arc_land(level: Dictionary, feet: Vector2, dir: float,
		v: float, launch_pi: int, cur_lead: float = 1e18, waypoint_pi: int = -1) -> Dictionary:
	var plats: Array = level.get("platforms", []) as Array
	# Live rects: a spring's data rect is its REST position, but
	# the flight meets the LIVE one — the rack shifts pads +48
	# (L035 pad2 live [566,632] vs rest [518,584]), the ferry
	# slides rest->far, the glider appear->dock, the column
	# slides to left_x. Using rest rects made the sim call good
	# flights "pit" (L033 544.8/625.8, L035 469.8).
	var sim_plats: Array = []
	for pi in range(plats.size()):
		var pd: Dictionary = plats[pi]
		var r: Rect2 = Rect2(float(pd.get("x", 0.0)), float(pd.get("y", 0.0)),
				float(pd.get("w", 0.0)), float(pd.get("h", 0.0)))
		if str(pd.get("kind", "")) == "spring":
			if str(pd.get("subtype", "")) == "column":
				r.position.x = float(pd.get("left_x", r.position.x))
			elif str(pd.get("subtype", "")) == "glider":
				# Boarding happens at appear_x (the glider waits there);
				# the data x is the dock. Using the dock rect made the
				# ferry->glider arc unverifiable (L033).
				r.position.x = float(pd.get("appear_x", r.position.x))
			elif _spring_live_nodes.has(pi):
				var ln: Node = _spring_live_nodes[pi]
				if is_instance_valid(ln) and ln is Node2D:
					var c: Vector2 = (ln as Node2D).position
					r.position.x = c.x - float(pd.get("w", 0.0)) * 0.5
					r.position.y = c.y - float(pd.get("h", 0.0)) * 0.5
		sim_plats.append(r)
	var dt: float = 1.0 / 60.0
	var g: float = float(_player_cfg.get("gravity", 3110.0))
	var vx: float = dir * float(_player_cfg.get("run_speed", 243.0))
	# D7 recheck fix round 1 (M1/M3): `v` is the first-move
	# magnitude, so start one gravity step ABOVE it — the loop's
	# gravity step then leaves the first move at exactly -v.
	# Cycle 2 (L031 regression): for a DROP (v == 0) the same
	# formula gave vy = -g*dt, a spurious upward hop — the first
	# move was 0, so the hero hovered at the departure platform's
	# top while drifting right into an 8 px overlap and "landed"
	# back on the platform he was leaving (the 2->4 drop edge
	# vanished and L031's route emptied). A drop starts at vy 0,
	# so the first move is the gravity step down (+g*dt).
	var vy: float = -v - g * dt if v > 0.0 else 0.0
	var x: float = feet.x
	var y: float = feet.y
	var prev_y: float = y
	var lowest: Dictionary = {"x": x, "y": y, "pi": -1}
	var graze: bool = false
	# D7 recheck fix round 1 (L035, Cycle 2): the rack shifts
	# MID-FLIGHT — the hero's approach to the next pad's bar fires
	# a +48 shift while he is airborne, so a sim that holds the
	# pads at their launch-time rects predicts a pit where the
	# real hero lands on the shifted pad (L035 +1 scored a pit
	# at 717,765). Model the shift inside the flight: the sim
	# rack target starts at the autopilot's mirrored target and
	# grows by rack_step (48, cap +96) each time the hero's lead
	# (feet + 7.5 * dir, the runtime's bar test) crosses a hanging
	# pad's bar — base left edge flying right, base right edge
	# flying left. The offset slides toward the target at rack
	# speed (240 px/s, the runtime's rate) — NOT an instant snap:
	# a shift that fires 0.07 s before landing has only moved the
	# pad ~17 px, and snapping the full +48 made the sim call the
	# spawn->pad-1 drop a miss. SPRING LAUNCHES ONLY (v > 0):
	# a drop (v == 0) onto a pad is too short for a shift to
	# matter, and modelling it there rejects landings the real
	# hero makes (the spawn->pad-1 drop crosses pad 1's bar, and
	# the sim then slides pad 1 out from under the falling hero).
	# Scoped to hanging pads — L035 only.
	# Fix round 2: the sim ALSO models the H-R1 return (target
	# -> 0 at rack_return_at, read from the runtime statics in
	# game mode) — without the return the sim held pad 3 at +96
	# while the real pad slid back toward +48, predicting a
	# landing at 797.7 the real hero misses by ~15-20 px
	# (PAD3-MISS, died 886.8,763.2). Bar shifts stay on the
	# BASE bar (see below): the runtime's rect is the rest rect.
	var _rack_pads: Array = []
	var _rack_step: float = 48.0
	var _rack_speed: float = 240.0
	for _pi in range(plats.size()):
		var _pd: Dictionary = plats[_pi]
		if str(_pd.get("kind", "")) == "spring" and str(_pd.get("subtype", "")) == "hanging":
			_rack_pads.append(_pi)
			_rack_step = float(_pd.get("rack_step", 48.0))
			_rack_speed = float(_pd.get("rack_speed", 240.0))
	# Rack state from the live nodes (game mode) or the mirror
	# (harness/planner) — see _spring_rack_live_state. The sim
	# rects above already start at the live positions; the offset
	# here is the value the slide integrates from.
	var _rack_live: Vector2 = _spring_rack_live_state(level)
	var _sim_rack_target: float = _rack_live.y
	var _sim_rack_offset: float = _rack_live.x
	# Fix round 2 (L035 PAD3-MISS): the H-R1 rack RETURN, read
	# from the same authoritative source as the target above —
	# the runtime's shared statics in game mode (a return armed
	# before the launch, e.g. pad 1's pre-contact shift, fires
	# mid-flight and pulls the target to 0 while the offset is
	# still high), the mirror in harness/planner mode. The sim
	# clock anchors at _elapsed (the attempt clock, reset at attempt
	# start — NOT the same counter as the runtime's `elapsed`, which
	# runs from scene build; the skew between them is an unmeasured
	# estimate, ~0.07 s — fix round 2, Skeptic C-3) and advances one
	# dt per integrated frame.
	var _sim_return_at: float = -1.0
	var _sim_return_pending: bool = false
	var _sim_ever_contacted: bool = false
	var _rack_has_live: bool = false
	for _pi0 in _rack_pads:
		if _spring_live_nodes.has(_pi0):
			var _ln0: Object = _spring_live_nodes[_pi0]
			if _ln0 != null and is_instance_valid(_ln0) and _ln0 is Node2D:
				_rack_has_live = true
				break
	if _rack_has_live:
		_sim_return_at = float(TTPlatform.rack_return_at)
		_sim_return_pending = bool(TTPlatform.rack_return_pending)
		_sim_ever_contacted = bool(TTPlatform.rack_ever_contacted)
	else:
		_sim_return_at = _spring_rack_return_at
		_sim_return_pending = _spring_rack_return_pending
		_sim_ever_contacted = _spring_rack_ever_contacted
	var _sim_t: float = _elapsed
	var _prev_lead: float = feet.x + 7.5 * dir
	# Fix round 2 Cycle 3 (F1/F2): optional inputs, only set by
	# the airborne spring branch (the other callers — route
	# planning, landing checks — pass the defaults and behave
	# exactly as before). cur_lead is the hero's CURRENT lead
	# (feet + 7.5 * dir) at sim-call time; 1e18 means "unknown".
	# waypoint_pi is the route waypoint this flight is aiming
	# for, or -1.
	var _have_cur_lead: bool = absf(cur_lead) < 1e17
	var _brake_active: bool = false
	var _brake_rest_cx: float = 0.0
	if waypoint_pi >= 0 and waypoint_pi < plats.size():
		var _wpd: Dictionary = plats[waypoint_pi]
		if str(_wpd.get("kind", "")) == "spring" and str(_wpd.get("subtype", "")) == "hanging":
			_brake_active = true
			_brake_rest_cx = float(_wpd.get("x", 0.0)) + float(_wpd.get("w", 0.0)) * 0.5
	var _rack_active: bool = v > 0.0 and not _rack_pads.is_empty()
	for _i in range(240):
		vy = minf(vy + g * dt, float(_player_cfg.get("max_fall_speed", 600.0)))
		prev_y = y
		y += vy * dt
		x += vx * dt
		_sim_t += dt
		# Rack shift on bar crossing (see above), then the H-R1
		# return (arm on shift completion, fire at return_at,
		# target -> 0), then slide the offset toward the target
		# and update the hanging pads' sim rects BEFORE the
		# landing check so it sees the pads where they will be
		# when the hero arrives. Order mirrors the runtime
		# (platform_node.gd _spring_hanging_step): bar check,
		# return arm/fire, slide.
		if _rack_active:
			if dir != 0.0:
				var _lead: float = x + 7.5 * dir
				for _pi in _rack_pads:
					# BASE bar: the pad's REST edge (data x), NOT
					# its live edge. The runtime fires on
					# rect.position.x (platform_node.gd
					# _spring_hanging_step) — and `rect` there is
					# the REST rect, assigned once at build
					# (platform_node.gd:365) and never updated
					# ("the rest rect never changes", :44). Fix
					# round 2 Cycle 1 used the live bar here and
					# it broke the sim: the live bar runs away
					# from the lead at 4 px/frame while the lead
					# gains only 4.05 px/frame, so the shift
					# re-fired every iteration and the return
					# race flipped bounce 1's +1 between a pad-2
					# landing and a pit frame to frame.
					var _pd: Dictionary = plats[_pi]
					var _bx: float = float(_pd.get("x", 0.0))
					var _bar: float = _bx if dir > 0.0 else _bx + float(_pd.get("w", 0.0))
					var _crossed: bool = false
					if dir > 0.0:
						_crossed = _prev_lead < _bar and _lead >= _bar
					else:
						_crossed = _prev_lead > _bar and _lead <= _bar
					if _crossed:
						# Fix round 2 Cycle 3 (F1): a bar the hero's
						# CURRENT lead has already passed fired in
						# reality BEFORE this sim call — its effect
						# is already in the live target the sim
						# started from. Firing it again in the
						# replay double-counts it (live 48 + sim 48
						# = 96) and slides the pad 48 px too far
						# right: L035 bounce 2 flipped to a pit at
						# t=2.20 (sim +1 scored a pit at 850.4, the
						# hero stalled at x=660 and died 660.0,
						# 763.2). Skip it; bars ahead of the
						# current lead still fire once when the sim
						# lead crosses them, so the verdict is
						# continuous across the crossing (early:
						# 0+48=48; late: 48+0=48).
						var _already: bool = false
						if _have_cur_lead:
							if dir > 0.0:
								_already = cur_lead >= _bar
							elif dir < 0.0:
								_already = cur_lead <= _bar
						if not _already:
							_sim_rack_target = minf(96.0, _sim_rack_target + _rack_step)
							# H-R1: a shift fired with no prior pad
							# contact arms the return (once).
							if not _sim_ever_contacted and _sim_return_at < 0.0:
								_sim_return_pending = true
						break
				_prev_lead = _lead
			if _sim_return_pending and _sim_rack_offset == _sim_rack_target:
				_sim_return_at = _sim_t + 0.6
				_sim_return_pending = false
			if _sim_return_at >= 0.0 and _sim_t >= _sim_return_at:
				_sim_rack_target = 0.0
				_sim_return_at = -1.0
			if _sim_rack_offset != _sim_rack_target:
				_sim_rack_offset = move_toward(_sim_rack_offset, _sim_rack_target, _rack_speed * dt)
				for _pj in _rack_pads:
					var _pd2: Dictionary = plats[_pj]
					var _r2: Rect2 = sim_plats[_pj]
					_r2.position.x = float(_pd2.get("x", 0.0)) + _sim_rack_offset
					sim_plats[_pj] = _r2
		# Fix round 2 Cycle 3 (F2): centre-brake. The winning
		# driver (crossing probe) steers at each pad's LIVE
		# centre (+-8 deadband) and drops onto it; a constant-+1
		# flight overshoots pad 3's right edge (lands 797.7 vs
		# pad 3 [710,780], misses by ~18 px) and dies at 886.8.
		# Model the same brake the driver performs (see the
		# airborne spring branch below): while the hero is
		# within 8 px of the waypoint pad's live centre (rest
		# centre + sim offset), vx is 0 — he falls straight down
		# onto the pad. Outside the deadband the candidate dir
		# still drives, so a centre that slides away again
		# resumes the chase, exactly like the driver's
		# per-frame rule. Scoped to hanging waypoints (piston
		# waypoints keep the nearest-point rule — centre-
		# steering overshot the L032 piston into the gap, died
		# 856.4,761.4) and to callers that pass waypoint_pi.
		if _brake_active and dir != 0.0:
			var _bcx: float = _brake_rest_cx + _sim_rack_offset
			if absf(x - _bcx) <= 8.0:
				vx = 0.0
			else:
				vx = dir * float(_player_cfg.get("run_speed", 243.0))
		if y > float(lowest["y"]):
			lowest = {"x": x, "y": y, "pi": -1}
		# Wall clamp: hero rect overlaps a solid side.
		for bi in range(sim_plats.size()):
			var bp_r: Rect2 = sim_plats[bi]
			if str((plats[bi] as Dictionary).get("kind", "")) == "visual":
				continue
			var bl: float = bp_r.position.x
			var br: float = bp_r.end.x
			var bt: float = bp_r.position.y
			var bb: float = bp_r.end.y
			if y > bt + 2.0 and y < bb and prev_y > bt + 2.0 \
					and x + 7.5 > bl and x - 7.5 < br:
				# Clamp to the face just entered, stop horizontal.
				# Only when the hero was ALREADY below the top
				# last frame (a genuine side hit) — on the frame
				# his feet CROSS the top (prev_y <= bt) he is
				# landing, and clamping here zeroed vx and moved
				# x to the face, so the landing check below saw
				# 0 px of overlap and every direction scored pit
				# (the fl1 launch's +1 flight to 527, past S1,
				# was scored a pit and the driver steered 0).
				if vx > 0.0:
					x = bl - 7.5
				elif vx < 0.0:
					x = br + 7.5
				# NOTE (P1 sim-fidelity fix): vx is NOT zeroed here. The
				# driver keeps holding the direction, so real physics
				# recovers vx and the hero slides up the face and over
				# the top (L032 piston/gap-1, L033 glider). Zeroing vx
				# made the sim fall straight back onto the launch pad.
		# Mid-flight hazard: the flight path can graze a spike
		# corner even when the landing is safe (L032 gap-1 -> P2
		# died at 381.2/439.9 on P2's teeth corner). Flag it; the
		# caller scores a grazed arc as lethal.
		for h in (level.get("hazards", []) as Array):
			var hd: Dictionary = h
			if str(hd.get("type", "")) != "spikes":
				continue
			var hx: float = float(hd.get("x", 0.0))
			var hw: float = float(hd.get("w", 0.0))
			var hy: float = float(hd.get("y", 0.0))
			var hh: float = float(hd.get("h", 0.0))
			if x + 7.5 <= hx or x - 7.5 >= hx + hw:
				continue
			if y - 39.0 >= hy + hh or y <= hy:
				continue
			if hd.has("retract_trigger_x"):
				var rt2: float = float(hd["retract_trigger_x"])
				if x >= rt2 or feet.x >= rt2:
					continue  # crossed it: retracted, safe
			if hd.has("trigger_x"):
				var tt2: float = float(hd["trigger_x"])
				if x < tt2 and feet.x < tt2:
					continue  # never crossed: never arms
			graze = true
		# Top landing: feet cross a top with >= 8 px of RECT
		# overlap. A 0.5 px corner overlap is not a landing (the
		# L032 phantom at 377 slid off P2's edge onto its teeth)
		# — but a 2 px-inside centre with 9.5 px of rect overlap
		# IS (L035 pad 2 at x586, live rect [522,588]).
		# Fix round 2 (L031): when one fall step crosses TWO tops,
		# return the HIGHEST (smallest y) — the feet meet it first
		# on the way down. The old loop returned the first match
		# in array order: at max fall (600 px/s) a step is 10 px,
		# so a dir=0 bounce off L031's pad pi7 crossed both the
		# pad top (572) and the floor top (580) in one frame and
		# the floor (pi4, earlier index) won — the sim scored a
		# floor landing at 631.2 while the real hero lands back
		# on the pad and re-bounces (dir=0 loop, then the greedy
		# walks him into spikes S2, died 700.0,570.5).
		var _best_land: Dictionary = {}
		var _best_top: float = 1e9
		for bi2 in range(sim_plats.size()):
			var bp2_r: Rect2 = sim_plats[bi2]
			if str((plats[bi2] as Dictionary).get("kind", "")) == "visual":
				continue
			var bl2: float = bp2_r.position.x
			var br2: float = bp2_r.end.x
			var bt2: float = bp2_r.position.y
			var ov2: float = minf(x + 7.5, br2) - maxf(x - 7.5, bl2)
			if prev_y <= bt2 and y >= bt2 and ov2 >= 8.0 and bt2 < _best_top:
				_best_top = bt2
				_best_land = {"x": x, "y": bt2, "pi": bi2, "graze": graze}
		if not _best_land.is_empty():
			return _best_land
		if y > 760.0:
			break
	lowest["graze"] = graze
	return lowest


func _spring_landing_lethal(level: Dictionary, land_x: float,
		land_y: float, arc_max_x: float, arc_min_x: float) -> bool:
	# A landing ON a spike rect kills, unless the strip's trigger
	# state at landing says otherwise (trigger strips arm when the
	# arc crosses trigger_x; retract strips disarm when the arc
	# crosses retract_trigger_x).
	for h in (level.get("hazards", []) as Array):
		var hd: Dictionary = h
		if str(hd.get("type", "")) != "spikes":
			continue
		var hx: float = float(hd.get("x", 0.0))
		var hw: float = float(hd.get("w", 0.0))
		var hy: float = float(hd.get("y", 0.0))
		var hh: float = float(hd.get("h", 0.0))
		if land_x + 7.5 <= hx or land_x - 7.5 >= hx + hw:
			continue
		if land_y < hy or land_y > hy + hh + 4.0:
			continue
		if hd.has("retract_trigger_x"):
			var rt: float = float(hd["retract_trigger_x"])
			if arc_max_x >= rt or arc_min_x <= rt:
				continue  # crossed it mid-flight: retracted, safe
			return true
		if hd.has("trigger_x"):
			var tt: float = float(hd["trigger_x"])
			if arc_max_x >= tt or arc_min_x <= tt:
				return true  # crossed it: armed, lethal
			continue
		return true
	return false


# --- Door 7 spring driver (owns spring stretches of the route) ---
# Returns {} when inactive (normal greedy/planner owns the frame).
# While active it returns waiting=true so the door-distance
# no-progress counter does not kill route progress that moves away
# from the door (ledge spring, ferry ride). A waypoint stall of
# > 20 s falls back to normal flow ({}).
# Is platform `a_pi`'s exit on `side` (-1 left, +1 right) lipped
# by a neighbouring solid standing higher than the feet? L034:
# pi1 [4,96,92,56] lips the spawn block's left edge by 8 px —
# the hero walked left for 20 s without moving. A lipped edge
# needs a jump; a clear edge is walked off.
func _spring_edge_lipped(level: Dictionary, a_pi: int, side: float,
		feet_y: float) -> bool:
	var plats: Array = level.get("platforms", []) as Array
	var a: Dictionary = plats[a_pi]
	var edge_x: float = float(a.get("x", 0.0)) if side < 0.0 \
			else float(a.get("x", 0.0)) + float(a.get("w", 0.0))
	for ci in range(plats.size()):
		if ci == a_pi:
			continue
		var cp: Dictionary = plats[ci]
		if str(cp.get("kind", "")) == "visual":
			continue
		var cl: float = float(cp.get("x", 0.0))
		var cr: float = cl + float(cp.get("w", 0.0))
		var ct: float = float(cp.get("y", 0.0))
		var cb: float = ct + float(cp.get("h", 0.0))
		var meets: bool = (side < 0.0 and absf(cr - edge_x) <= 1.0) \
				or (side > 0.0 and absf(cl - edge_x) <= 1.0)
		if meets and ct < feet_y - 2.0 and cb > feet_y:
			return true
	return false


# Pick the drop-off exit: prefer a lip-clear edge; jump if both
# are lipped. Returns [dir, jump]. `target_x` (the waypoint's
# target centre, when known) picks the edge nearest the target:
# dropping from the nearest edge on L034 put the column-spring
# launch ~70 px left of its pad centre and the flight never
# reached step 1 (infinite bounce loop). A mid-walk STEP (a
# solid whose top is within the 57 px frozen jump rise above
# the feet, e.g. the 12 px ledge-spring pad across the L031
# ledge walk) is jumped over, not walked into.
func _spring_drop_exit(level: Dictionary, stood_pi: int,
		feet: Vector2, target_x: float = -1.0, span: Array = [],
		waypoint_pi: int = -1) -> Array:
	var plats: Array = level.get("platforms", []) as Array
	var sp: Dictionary = plats[stood_pi]
	var sl: float = float(sp.get("x", 0.0))
	var sr: float = sl + float(sp.get("w", 0.0))
	var near_left: bool = feet.x - sl <= sr - feet.x
	if target_x >= 0.0:
		near_left = absf(sl - target_x) <= absf(sr - target_x)
	var l_lip: bool = _spring_edge_lipped(level, stood_pi, -1.0, feet.y)
	var r_lip: bool = _spring_edge_lipped(level, stood_pi, 1.0, feet.y)
	var dir: float = -1.0 if near_left else 1.0
	var jump: bool = false
	if not l_lip and r_lip:
		dir = -1.0
	elif not r_lip and l_lip:
		dir = 1.0
	elif l_lip and r_lip:
		jump = true
	# Span rule (L034 probe C): when the waypoint below has a
	# known x-span, prefer the edge whose post-drop centre can
	# actually land on it. The hero leaves an edge at centre
	# edge ∓ 7.5 (half his 15 px width); a centre outside the
	# waypoint span means the fall starts off the waypoint, and
	# a solid face between the two (here step 1's left face at
	# x244) can pin him there for the whole fall. Left-edge
	# drop from step 1 leaves him at centre 236.5, outside the
	# floor span [244,1276]; the right edge leaves him at
	# 1109.5, on the floor.
	if not span.is_empty():
		var post_l: float = sl - 7.5
		var post_r: float = sr + 7.5
		var in_l: bool = post_l >= float(span[0]) + 1.0 and post_l <= float(span[1]) - 1.0
		var in_r: bool = post_r >= float(span[0]) + 1.0 and post_r <= float(span[1]) - 1.0
		if in_l != in_r:
			var want: float = -1.0 if in_l else 1.0
			# Lip rule still wins: a lipped preferred edge yields to the other.
			if want < 0.0 and l_lip and not r_lip:
				want = 1.0
			elif want > 0.0 and r_lip and not l_lip:
				want = -1.0
			dir = want
			jump = false
	# Landing-aware override (L034 probe, fix round 2): the span
	# rule only checks the post-drop centre against the waypoint's
	# x-span; it cannot tell that a fall from the chosen edge lands
	# on an INTERMEDIATE platform first. Platform 5's left edge
	# drops onto platform 6 (pi 6), and platform 6's walk right is
	# blocked by platform 5's own left face at x816 — the hero
	# pins at 808.5 forever (fixed-copy game run: 4/4 no-progress,
	# 0 deaths, pin (808.5,296.0)). Simulate the fall from each
	# edge (v=0 drop, steering per the falling branch: straight
	# down when already above the waypoint span, else toward its
	# centre) and take the edge that lands on the waypoint.
	# Conservative: only override when the current choice's fall
	# misses the waypoint AND the other edge's fall hits it; a
	# lipped target edge vetoes the override; no override while
	# the both-lipped jump is set.
	if waypoint_pi >= 0 and not span.is_empty() and not jump:
		var wp_cx: float = (float(span[0]) + float(span[1])) * 0.5
		var cur_post: float = sl - 7.5 if dir < 0.0 else sr + 7.5
		var cur_fdir: float = 0.0
		if cur_post < float(span[0]) or cur_post > float(span[1]):
			cur_fdir = 1.0 if wp_cx >= cur_post else -1.0
		var cur_land: Dictionary = _spring_arc_land(level,
			Vector2(cur_post, feet.y), cur_fdir, 0.0, stood_pi)
		if int(cur_land.get("pi", -1)) != waypoint_pi:
			var other_dir: float = -dir
			var other_post: float = sl - 7.5 if other_dir < 0.0 else sr + 7.5
			var other_fdir: float = 0.0
			if other_post < float(span[0]) or other_post > float(span[1]):
				other_fdir = 1.0 if wp_cx >= other_post else -1.0
			var other_land: Dictionary = _spring_arc_land(level,
				Vector2(other_post, feet.y), other_fdir, 0.0, stood_pi)
			if int(other_land.get("pi", -1)) == waypoint_pi:
				var other_lip: bool = l_lip if other_dir < 0.0 else r_lip
				var cur_lip: bool = l_lip if dir < 0.0 else r_lip
				if not other_lip or cur_lip:
					dir = other_dir
					jump = false
	# Mid-walk step: a solid across the walk to the chosen edge
	# whose top is a jumpable step above the feet.
	if not jump:
		var edge_x: float = sl if dir < 0.0 else sr
		var lo: float = minf(feet.x, edge_x)
		var hi: float = maxf(feet.x, edge_x)
		for ci in range(plats.size()):
			if ci == stood_pi:
				continue
			var cp: Dictionary = plats[ci]
			if str(cp.get("kind", "")) == "visual":
				continue
			var cl: float = float(cp.get("x", 0.0))
			var cr: float = cl + float(cp.get("w", 0.0))
			var ct: float = float(cp.get("y", 0.0))
			if cr <= lo or cl >= hi:
				continue
			if ct < feet.y - 2.0 and ct >= feet.y - 57.0:
				jump = true
				break
	return [dir, jump]


func _spring_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	if _spring_route.is_empty():
		return {}
	if _elapsed - _spring_wp_since > 20.0:
		return {}
	if on_floor:
		_spring_drop_dir = 0.0
	# Advance: standing on the current (or a later) waypoint.
	var plats: Array = level.get("platforms", []) as Array
	var floor_body: Object = _floor_body()
	var stood_pi: int = -1
	if on_floor:
		for k in _spring_live_nodes.keys():
			if _spring_live_nodes[k] == floor_body:
				stood_pi = int(k)
				break
		if stood_pi < 0:
			# Solid ground: which data rect is under the feet?
			for pi in range(plats.size()):
				var p: Dictionary = plats[pi]
				var top: float = float(p.get("y", 0.0))
				if absf(top - feet.y) <= 6.0 \
						and feet.x >= float(p.get("x", 0.0)) - 7.5 \
						and feet.x <= float(p.get("x", 0.0)) + float(p.get("w", 0.0)) + 7.5:
					stood_pi = pi
					break
	if on_floor and stood_pi >= 0 and _spring_wp < _spring_route.size():
		var w0: Dictionary = _spring_route[_spring_wp]
		if int(w0.get("pi", -2)) == stood_pi:
			# Standing on the CURRENT waypoint solid: advance
			# one step. (The old scan-ahead loop advanced past
			# EVERY later waypoint on the same platform — the
			# L031 floor appears 3x, so wp jumped 0->1->3->5 in
			# 3 frames, skipping fl1 and fl2, and the greedy
			# walked into armed S1.) Standing on a waypoint
			# SPRING pad advances only once it launches (below,
			# via _spring_launched).
			if str(w0.get("kind", "")) != "spring":
				_spring_wp += 1
				_spring_wp_since = _elapsed
	# Launched from the current waypoint pad: advance to the landing.
	# D7 recheck fix round 1 (M2, Cycle 2): the piston's FIRST launch
	# is a standard launch from the rest top — the hero must land
	# BACK on the extending pad for the re-contact launch, which is
	# the one that carries him onward. Do not advance on a piston
	# launch until the piston is extended (state 2); the re-contact
	# launch from the extended top advances. If he lands back while
	# still extending (state 1), the re-contact fires from state 1
	# and no advance happens — an extra bounce, then the state-2
	# launch advances.
	if _spring_launched and _spring_wp < _spring_route.size():
		var wl: Dictionary = _spring_route[_spring_wp]
		if int(wl.get("pi", -2)) == _spring_launch_pad:
			var _adv: bool = true
			if _spring_launch_pad >= 0:
				var _lp: Dictionary = plats[int(_spring_launch_pad)]
				if str(_lp.get("subtype", "")) == "piston" \
						and _spring_live_nodes.has(_spring_launch_pad):
					var _pn: Object = _spring_live_nodes[_spring_launch_pad]
					if _pn != null and int(_pn.get("_piston_state")) != 2:
						_adv = false
			if _adv:
				_spring_wp += 1
				_spring_wp_since = _elapsed
	if _spring_wp >= _spring_route.size():
		return {}
	var w: Dictionary = _spring_route[_spring_wp]
	if str(w.get("kind", "")) == "door":
		return {}
	var wpi: int = int(w.get("pi", -1))
	var wpd: Dictionary = plats[wpi]
	var wsub: String = str(wpd.get("subtype", ""))
	# Live target centre (moving pads track their live node).
	var target: Vector2 = _spring_node_pos(wpi, level)
	if wsub == "column":
		target.x = float(wpd.get("left_x", 0.0)) + float(wpd.get("w", 0.0)) * 0.5
	# Approach point for a SOLID waypoint: cached when the
	# waypoint activates — the hero's x at that moment, clamped
	# to the span (the ENTRY point, e.g. the L031 floor entered
	# from the left where the hero drops off the ledge). Steering
	# at the next waypoint instead sent the hero right into the
	# ceiling beam at x476.5. Airborne falling steers at the
	# waypoint CENTRE (the drop's landing), not this point.
	var approach_x: float = target.x
	if str(w.get("kind", "")) != "spring":
		if _spring_approach_wp != _spring_wp:
			_spring_approach_wp = _spring_wp
			var w_left: float = float(wpd.get("x", 0.0)) + 8.0
			var w_right: float = float(wpd.get("x", 0.0)) + float(wpd.get("w", 0.0)) - 8.0
			_spring_approach_x = clampf(feet.x, w_left, w_right)
		approach_x = _spring_approach_x
	# Riding a rideable spring: walk to its destination end, jump
	# (spring launch) when the live centre is at the destination.
	# B2-probe: on the flag frame the hero's body overlaps both
	# pads, so _floor_body() may report the glider (stood_pi ==
	# next waypoint) instead of the ferry — the old
	# stood_pi == wpi gate then skipped the walk-over entirely
	# (att 0: frames 2.883, 2.900; att 2: 3.883). Enter the
	# rideable branch when standing on the current pad OR on
	# the next spring pad; the walk-over below fires on the
	# live centres either way.
	var _b2_nxt_pi: int = -1
	if _spring_wp + 1 < _spring_route.size():
		_b2_nxt_pi = int((_spring_route[_spring_wp + 1] as Dictionary).get("pi", -1))
	if on_floor and _spring_is_rideable(wpd) and (stood_pi == wpi \
			or (_b2_nxt_pi >= 0 and stood_pi == _b2_nxt_pi)):
		var dest_cx: float = target.x
		if wsub == "ferry":
			dest_cx = float(wpd.get("far_x", 0.0)) + float(wpd.get("w", 0.0)) * 0.5
		elif wsub == "glider":
			dest_cx = float(wpd.get("dock_x", 0.0)) + float(wpd.get("w", 0.0)) * 0.5
		var live_cx: float = _spring_node_pos(wpi, level).x
		# Walk-over: the next pad's live rect overlaps (or nearly
		# touches) this pad's — the hero steps across instead of
		# jumping. L033: the ferry at far [632,680] and the
		# glider at appear [650,710] overlap by 30 px; a jump
		# (frozen 97 / spring 182) overshoots into the pit
		# (died at 706.7).
		if _spring_wp + 1 < _spring_route.size():
			var nxt_r: Dictionary = _spring_route[_spring_wp + 1]
			var nxt_pi: int = int(nxt_r.get("pi", -1))
			if nxt_pi >= 0 and str(nxt_r.get("kind", "")) == "spring":
				var nxt_c: Vector2 = _spring_node_pos(nxt_pi, level)
				var nxt_pd: Dictionary = plats[nxt_pi]
				# Transfer position: where the next pad WILL be
				# when the transfer happens. The glider sits at
				# its dock (978) until the ferry reaches far_x,
				# so its live pos made the walk-over fail on
				# exactly the frame it should fire — the
				# jump-off launched past its appear rect
				# [650,710] into the pit.
				if str(nxt_pd.get("subtype", "")) == "glider":
					nxt_c.x = float(nxt_pd.get("appear_x", 0.0)) \
							+ float(nxt_pd.get("w", 0.0)) * 0.5
				elif str(nxt_pd.get("subtype", "")) == "ferry":
					nxt_c.x = float(nxt_pd.get("far_x", 0.0)) \
							+ float(nxt_pd.get("w", 0.0)) * 0.5
				elif str(nxt_pd.get("subtype", "")) == "column":
					nxt_c.x = float(nxt_pd.get("left_x", 0.0)) \
							+ float(nxt_pd.get("w", 0.0)) * 0.5
				var nxt_hw: float = float(nxt_pd.get("w", 0.0)) * 0.5
				var my_hw: float = float(wpd.get("w", 0.0)) * 0.5
				var centres: float = absf(nxt_c.x - live_cx)
				var walkover_ok: bool = centres <= my_hw + nxt_hw + 10.0
				if str(nxt_pd.get("subtype", "")) == "glider":
					# Fix cycle 2 (L033 probe B): patch V fired on
					# appear_x alone, but the glider is hidden
					# (non-solid) until the ferry reaches far_x,
					# so the hero walked off the ferry 0.26 s
					# before the glider existed (died 694.6,571.1).
					# Transfer only once the runtime has appeared
					# it; then use its LIVE centre, not appear_x.
					if not bool(TTPlatform.ferry_at_far_shared):
						walkover_ok = false
					else:
						centres = absf(_spring_node_pos(nxt_pi, level).x - live_cx)
						walkover_ok = centres <= my_hw + nxt_hw + 10.0
				if walkover_ok:
					var wdir: float = 1.0 if nxt_c.x >= feet.x else -1.0
					_spring_wp += 1
					_spring_wp_since = _elapsed
					return {"dir": wdir, "jump": false, "waiting": true}
		# Fix cycle 2 (L033 probe B, follow-on): with the walk-over
		# gated, this jump-off fires ~8 frames before the ferry
		# reaches far, while the glider is still hidden — the 1093
		# launch transfer fails (attempt 0 died 658.1,570.6). When
		# the next pad is a glider that has not appeared yet, do
		# not jump; keep the centred ride and let the walk-over
		# fire on the arrival frame.
		var jumpoff_ok: bool = true
		if _spring_wp + 1 < _spring_route.size():
			var _nr: Dictionary = _spring_route[_spring_wp + 1]
			var _npi: int = int(_nr.get("pi", -1))
			if _npi >= 0 and str((plats[_npi] as Dictionary).get("subtype", "")) == "glider" \
					and not bool(TTPlatform.ferry_at_far_shared):
				jumpoff_ok = false
		if absf(live_cx - dest_cx) <= 20.0 and jumpoff_ok:
			var nxt_cx: float = float(level["door"]["x"])
			if _spring_wp + 1 < _spring_route.size():
				nxt_cx = float((_spring_route[_spring_wp + 1] as Dictionary).get("cx", nxt_cx))
			_spring_launch_pending = {"v": _spring_first_move_v(1093.0), "rise": 0.0}
			_spring_ride_launched = true
			_spring_launch_v = 1067.0
			_spring_launch_pos = feet
			# The ride waypoint is spent at jump-off: the airborne
			# arc sim below targets the NEXT waypoint (glider /
			# right block). Without this the driver steers back
			# toward the ferry after landing on the glider.
			_spring_wp += 1
			_spring_wp_since = _elapsed
			var jdir: float = 1.0 if nxt_cx >= feet.x else -1.0
			return {"dir": jdir, "jump": true, "waiting": true}
		# Stay centred on the pad while it carries the hero
		# (walking toward the destination end walks off a 48 px
		# pad in ~0.1 s — the L033 pit death). Jump only at the
		# destination (handled above).
		# B2-probe: a centred ride parks the hero at feet ~652,
		# 12 px short of the winnable transfer position. Walking
		# right on the retreating ferry (300 px/s) nets -0.95
		# px/frame while the glider's left edge advances +2.5,
		# so from the centre the gap opens 3.45 px/frame and the
		# hero falls off the ferry edge (att 1: died 684.3).
		# Feet >= 664 at arrival puts his whole body on the
		# glider when the ferry edge passes it (overlap 9-15 px
		# for feet 668-676). Hold the ferry's right edge
		# (live_cx + 16, deadband +-4) while the next pad is a
		# glider; the ordinary centre hold stays for every
		# other rideable leg.
		var hold_cx: float = live_cx
		var hold_db: float = 8.0
		if wsub == "ferry" and _spring_wp + 1 < _spring_route.size():
			var _nr2: Dictionary = _spring_route[_spring_wp + 1]
			var _npi2: int = int(_nr2.get("pi", -1))
			if _npi2 >= 0 and str((plats[_npi2] as Dictionary).get("subtype", "")) == "glider":
				hold_cx = live_cx + 16.0
				hold_db = 4.0
		if feet.x < hold_cx - hold_db:
			return {"dir": 1.0, "jump": false, "waiting": true}
		if feet.x > hold_cx + hold_db:
			return {"dir": -1.0, "jump": false, "waiting": true}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Airborne after a spring launch: steer by arc simulation.
	if not on_floor and (_spring_launched or _spring_ride_launched):
		var nxt: Dictionary = w.duplicate()
		# Live target: a moving pad (ferry/glider/rack) is chased
		# at its live centre, not its rest/dock centre — the old
		# code steered at the glider's dock while it was still at
		# appear_x, 300 px away.
		if str(w.get("kind", "")) == "spring":
			nxt["cx"] = _spring_node_pos(wpi, level).x
			if wsub == "column":
				nxt["cx"] = float(wpd.get("left_x", 0.0)) + float(wpd.get("w", 0.0)) * 0.5
			elif wsub == "hanging":
				# D7 recheck fix round 1 (L035, Cycle 2): score
				# against the rack TARGET centre, matching the
				# target rects the arc sim uses — the live centre
				# slides mid-flight and the score drifts with it.
				# The target comes from the live nodes (game mode)
				# or the mirror (harness), via _spring_rack_live_state.
				nxt["cx"] = float(wpd.get("x", 0.0)) + float(wpd.get("w", 0.0)) * 0.5 + _spring_rack_live_state(level).y
		# D7 recheck fix round 1 (M2): the piston's first flight is
		# a STANDARD 1093 launch now (no 610 first flight, no land-
		# back-on-the-pad); the old launch-pad retargeting block
		# (launch_v < 800) is deleted.
		var launch_is_hanging: bool = false
		if _spring_launch_pad >= 0:
			var lp: Dictionary = plats[_spring_launch_pad]
			launch_is_hanging = str(lp.get("subtype", "")) == "hanging"
		# Simulate the WHOLE flight from the captured launch
		# point/velocity. Re-running it every frame with the
		# decaying vy made a good +1 flight look lethal
		# mid-flight and the driver steered the hero back
		# (L032 apex 377 dir 0; L033 638 dir 0). NOTE (D-L035,
		# fix round 2): the prediction is re-run every frame
		# against LIVE rects, so the verdict CAN flip mid-flight
		# — the rack sliding to +48 flipped L035's +1 to -1 at
		# rack offset ~40.4. The old "dir never flips" claim
		# here was disproved by probes A2 and D.
		var sim_from: Vector2 = _spring_launch_pos
		var sim_v: float = _spring_launch_v
		if sim_from == Vector2.ZERO:
			sim_from = feet
			sim_v = 1067.0
		var best_dir: float = 0.0
		var best_score: float = 1e18
		for cand_dir in [-1.0, 0.0, 1.0]:
			# Fix round 2 Cycle 3: pass the hero's CURRENT lead
			# (F1 — skip shifts already fired in reality) and
			# the waypoint pad (F2 — model the centre-brake).
			var land: Dictionary = _spring_arc_land(level, sim_from, cand_dir, sim_v, _spring_launch_pad, feet.x + 7.5 * cand_dir, int(nxt.get("pi", -1)))
			var score: float = absf(float(land["x"]) - float(nxt.get("cx", feet.x))) \
					+ 0.5 * absf(float(land["y"]) - float(nxt.get("top", feet.y)))
			if bool(land.get("graze", false)):
				score += 100000.0
			# D7 recheck fix round 1 (M2, Cycle 2): the +500 penalty
			# discourages landing back on the launch pad when the
			# driver is going ELSEWHERE. When the launch pad IS the
			# target (the piston's first flight — landing back on
			# the extending pad is the goal), it must not apply.
			if int(land.get("pi", -1)) == _spring_launch_pad \
					and int(nxt.get("pi", -2)) != _spring_launch_pad:
				score += 500.0  # landed back on the launch pad.
			if _spring_landing_lethal(level, float(land["x"]), float(land["y"]),
						maxf(feet.x, float(land["x"])), minf(feet.x, float(land["x"]))):
				score += 100000.0
			if int(land.get("pi", -1)) < 0:
				score += 1000.0  # fell into a pit
			if launch_is_hanging and float(land["x"]) < sim_from.x - 1.0:
				# D-L035 (fix round 2, Skeptic F3 correction):
				# a hanging-pad launch never flies back toward its
				# own pad. Scoped to hanging launches ONLY — Probe
				# A2 rejected a generic backward-flight penalty
				# (backward flights are legitimate elsewhere, e.g.
				# L031's ledge bounce). Hardening only; Fix 1 is
				# what saves L035.
				score += 100000.0
			if score < best_score:
				best_score = score
				best_dir = cand_dir
		# Fix round 2 Cycle 3 (F2): centre-brake, driver half.
		# The sim above models it; the driver must PERFORM it
		# or the sim's brake-landing never happens in reality.
		# When the waypoint is a hanging pad and the hero is
		# within 8 px of its ACTUAL live centre (node position
		# — NOT the target-based scoring centre nxt.cx), hold
		# still and drop onto it: the crossing probe's winning
		# move on L035 bounce 2 (brakes at 741, pad 3 live
		# centre 745, lands; constant +1 overshoots to 797.7
		# and dies at 886.8). Hanging only: piston waypoints
		# keep nearest-point (centre-steering overshot the
		# L032 piston, died 856.4,761.4).
		if wsub == "hanging" and best_dir != 0.0:
			var _live_cx: float = _spring_node_pos(wpi, level).x
			if absf(feet.x - _live_cx) <= 8.0:
				best_dir = 0.0
		return {"dir": best_dir, "jump": false, "waiting": true}
	# Airborne from a drop-exit step-jump (e.g. over the 12 px
	# ledge-spring pad on L031): keep steering the drop way
	# while still within the jump's height band — the falling
	# branch below would steer toward the waypoint centre
	# (the floor, 648 -> right) and pin the hero against the
	# ceiling beam. Once he falls below the platform he jumped
	# from, the override clears and normal steering resumes.
	if not on_floor and _spring_drop_dir != 0.0:
		if feet.y <= _spring_drop_top + 2.0:
			return {"dir": _spring_drop_dir, "jump": false, "waiting": true}
		_spring_drop_dir = 0.0
	# Airborne, falling toward the current waypoint pad (drop onto
	# a spring: gap-1, D column; or a solid: the L031 floor, the
	# L034 descent): steer to its live centre / approach point.
	if not on_floor:
		if feet.y < float(w.get("top", 0.0)):
			var fall_tx: float = target.x
			if str(w.get("kind", "")) != "spring":
				# Solid waypoint: when already above its span,
				# fall toward the point on it nearest the hero
				# (straight down). Steering at the CENTRE (the
				# floor, 648) carried the L031 ledge-drop landing
				# from [48,217] right into armed S1 (died at
				# 380.0,570.5). Outside the span (a gap jump:
				# L032 P2->P3) keep the centre — steering at
				# the near edge stopped the hero short and he
				# fell into gap 2 (died at 620.5,770.0).
				var wl2: float = float(wpd.get("x", 0.0))
				var wr2: float = wl2 + float(wpd.get("w", 0.0))
				if feet.x >= wl2 and feet.x <= wr2:
					fall_tx = clampf(feet.x, wl2, wr2)
			else:
				# Spring pad: same nearest-point rule — steering
				# at the pad's CENTRE (piston 846) carried the
				# hero from P3's edge (814) 56 px right in a
				# 0.23 s fall and he landed at ~870, past the
				# pad's right edge (862), into the gap (died
				# at 856.4,761.4). Steer to the pad's edge,
				# then fall straight down onto it.
				var pl2: float = float(_spring_node_pos(wpi, level).x) \
						- float(wpd.get("w", 0.0)) * 0.5
				var pr2: float = pl2 + float(wpd.get("w", 0.0))
				if wsub == "column":
					pl2 = float(wpd.get("left_x", 0.0))
					pr2 = pl2 + float(wpd.get("w", 0.0))
				if feet.x >= pl2 and feet.x <= pr2:
					if wsub == "hanging":
						# D-L035 (fix round 2): the launch x IS the
						# contact x. The nearest-point rule drops vx
						# to 0 and the hero contacts the pad's left
						# edge (376.6), ~25 px short of the launch
						# window. Steer at the live centre instead,
						# like the crossing driver. Hanging only:
						# the nearest-point rule must stay for the
						# piston (centre-steering overshot it into
						# the gap, L032 death at 856.4,761.4).
						fall_tx = (pl2 + pr2) * 0.5
					else:
						fall_tx = clampf(feet.x, pl2, pr2)
			if str(w.get("kind", "")) == "spring":
				# Launch-x graze: a spring launch from the pad
				# centre can clip a spike corner beside the pad
				# (L032 gap-1 -> P2 teeth). If the next waypoint
				# lies right and a spike sits just right of the
				# pad, land near the pad's LEFT edge instead
				# (mirrored for leftward). The flight from
				# pad_left+6 clears P2's teeth by ~48 px.
				var nxt_cx2: float = float(level["door"]["x"])
				if _spring_wp + 1 < _spring_route.size():
					nxt_cx2 = float((_spring_route[_spring_wp + 1] as Dictionary).get("cx", nxt_cx2))
				var pad_l: float = float(wpd.get("x", 0.0))
				var pad_r: float = pad_l + float(wpd.get("w", 0.0))
				var pad_top2: float = float(w.get("top", 0.0))
				for h2 in (level.get("hazards", []) as Array):
					var hd2: Dictionary = h2
					if str(hd2.get("type", "")) != "spikes":
						continue
					if hd2.has("retract_trigger_x"):
						continue  # retracted by the flight: safe
					var shx: float = float(hd2.get("x", 0.0))
					var shr: float = shx + float(hd2.get("w", 0.0))
					var shy: float = float(hd2.get("y", 0.0))
					var shh: float = float(hd2.get("h", 0.0))
					if shy + shh < pad_top2 - 200.0 or shy > pad_top2 + 4.0:
						continue
					if nxt_cx2 > target.x and shx >= pad_r - 10.0 and shx <= pad_r + 70.0:
						fall_tx = pad_l + 6.0
					elif nxt_cx2 < target.x and shr <= pad_l + 10.0 and shr >= pad_l - 70.0:
						fall_tx = pad_r - 6.0
			if feet.x < fall_tx - 8.0:
				return {"dir": 1.0, "jump": false, "waiting": true}
			if feet.x > fall_tx + 8.0:
				return {"dir": -1.0, "jump": false, "waiting": true}
			return {"dir": 0.0, "jump": false, "waiting": true}
	# On the ground: walk to a SOLID waypoint's approach point;
	# jump to mount it when close and it sits 8-48 px above the
	# feet (a step up, e.g. onto a step or a block).
	if on_floor and str(w.get("kind", "")) != "spring":
		var wtop: float = float(w.get("top", 0.0))
		# Same-level gap: the waypoint sits at the feet's height
		# but its near edge is 20-80 px ahead across a gap
		# (L032 P2->P3: the hero walked off P2's edge into the
		# gap and died at 616.4/766.9 because the driver never
		# jumps — it owns the frame, so the greedy's gap jump
		# never runs). Jump it.
		if absf(wtop - feet.y) <= 3.0:
			var near_edge: float = float(wpd.get("x", 0.0))
			var walk_dir2: float = 1.0 if approach_x >= feet.x else -1.0
			if walk_dir2 < 0.0:
				near_edge = float(wpd.get("x", 0.0)) + float(wpd.get("w", 0.0))
			var gap_dist: float = (near_edge - feet.x) * walk_dir2
			if gap_dist >= 20.0 and gap_dist <= 80.0:
				return {"dir": walk_dir2, "jump": true, "waiting": true}
		# The waypoint sits BELOW the feet: walk off the
		# lip-clear edge of the platform under the feet (the
		# L031 ledge: drop off the left end onto the floor).
		# This runs BEFORE the walk-to-approach branches: the
		# approach point is the ENTRY point, not a station to
		# hold — requiring |feet.x - approach_x| <= 8 first
		# made the driver oscillate -1/+1 around the spawn
		# (449.9) and never leave the ledge.
		if float(w.get("top", 0.0)) > feet.y + 6.0 and stood_pi >= 0:
			var ex2: Array = _spring_drop_exit(level, stood_pi, feet, approach_x,
				[float(wpd.get("x", 0.0)), float(wpd.get("x", 0.0)) + float(wpd.get("w", 0.0))],
				wpi)
			_spring_drop_dir = float(ex2[0])
			_spring_drop_top = feet.y
			return {"dir": float(ex2[0]), "jump": bool(ex2[1]), "waiting": true}
		if absf(feet.x - approach_x) <= 70.0 and wtop < feet.y - 6.0 \
				and wtop >= feet.y - 48.0:
			var sdir: float = 1.0 if approach_x >= feet.x else -1.0
			return {"dir": sdir, "jump": true, "waiting": true}
		if feet.x < approach_x - 8.0:
			return {"dir": 1.0, "jump": false, "waiting": true}
		if feet.x > approach_x + 8.0:
			return {"dir": -1.0, "jump": false, "waiting": true}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On the ground: walk to the current waypoint pad. Jump to mount
	# it when close and it sits 8-14 px above the ground (the pad
	# is a step up from the floor/ledge/step).
	if on_floor and str(w.get("kind", "")) == "spring":
		var pad_top: float = float(w.get("top", 0.0))
		# The pad sits BELOW the feet (a drop onto it, e.g. the
		# L034 column from the spawn block): walk off the
		# lip-clear edge directly — same limit-cycle reason as
		# the solid branch above (the walk-to-target branches
		# pull the hero back whenever he leaves the 8 px
		# window around the target).
		# Fix cycle 1 (L032 probe A): compare against the pad's
		# LIVE top, not its data rest top — a piston's top rises
		# with _piston_ext, so the rest top goes stale the frame
		# it starts extending. And never drop-exit off the
		# waypoint pad itself: stood_pi == wpi means there is
		# nothing to drop off of — stay centred and ride it.
		var live_top: float = pad_top
		if _spring_live_nodes.has(wpi):
			live_top = float((_spring_live_nodes[wpi] as Node2D).position.y) \
					- float(wpd.get("h", 0.0)) * 0.5
		if live_top > feet.y + 6.0 and stood_pi >= 0 and stood_pi != wpi:
			# L034 probe C: pass the waypoint pad's LIVE span
			# (target.x already is the live centre — column
			# left_x, ferry/glider/rack live node pos).
			var _span_hw: float = float(wpd.get("w", 0.0)) * 0.5
			var ex: Array = _spring_drop_exit(level, stood_pi, feet, target.x,
				[target.x - _span_hw, target.x + _span_hw], wpi)
			_spring_drop_dir = float(ex[0])
			_spring_drop_top = feet.y
			return {"dir": float(ex[0]), "jump": bool(ex[1]), "waiting": true}
		if absf(feet.x - target.x) <= 70.0 and pad_top < feet.y - 6.0 \
				and pad_top >= feet.y - 16.0:
			var mdir: float = 1.0 if target.x >= feet.x else -1.0
			return {"dir": mdir, "jump": true, "waiting": true}
		if feet.x < target.x - 8.0:
			return {"dir": 1.0, "jump": false, "waiting": true}
		if feet.x > target.x + 8.0:
			return {"dir": -1.0, "jump": false, "waiting": true}
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {}


# ---------------------------------------------------------------------------
# Door 8 warp support (29 Nov 2026, DESIGN-SPEC rev. 2.1 §2/§8)
# ---------------------------------------------------------------------------
# A warp is a non-solid teleport pad (kind "warp", 6 subtypes:
# static / dropper / slider / stepper / consumer / roamer). The
# route BFS mirrors the spring BFS (nodes = platform indices, goal
# = the platform under the door, accepted only on a path that used
# a warp); the edge model mirrors tools/check_levels.py (walk-in /
# fall-entry / exit-fall with the discrete 60 fps fall simulation
# at the door-wide fall gravity 1950, D8-12). The driver mirrors
# the spring driver (waypoint list, live node positions, teleport
# wait, per-waypoint approach points from the BFS entries).
# Collapse model: L039's corridor (collapse_on_pass) is a one-way
# street -- solid->solid edges only go rightward there (the hero
# can only move left via a warp exit); without it the BFS walks
# the whole corridor, backtracks to use the warp, and walks
# forward again -- geometrically valid, physically impossible
# (the segments collapse behind him).
# Harness mode: warps have no bodies and no teleport runtime, so
# the driver walks into the warp and the attempt fails on
# no-progress -- record-only (expected 0/5), never a pass.

const WARP_FALL_GRAVITY := 1950.0
const WARP_MAX_DEPTH := 36


func _warp_fall_g(level: Dictionary) -> float:
	# Door-wide fall gravity (D8-12): 1950 on D08 levels, frozen
	# 3110 everywhere else. Drops fall at this gravity; jump
	# RISES always use the frozen gravity (rise unchanged).
	return float(level.get("fall_gravity", 3110.0))


func _warp_dicts(level: Dictionary) -> Array:
	var out: Array = []
	for pi in range((level.get("platforms", []) as Array).size()):
		var p: Dictionary = (level["platforms"] as Array)[pi]
		if str(p.get("kind", "")) == "warp":
			out.append({"idx": pi, "dict": p})
	return out


func _warp_positions(level: Dictionary, idx: int) -> Array:
	# All positions a warp can occupy: rest + slide_to + slots
	# (deduped). Mirrors check_levels.py platform_positions for
	# warps. A slider's live centre is anywhere on its slide
	# path; the BFS tries the endpoints (the driver steers at the
	# LIVE centre, not the BFS position). For non-warps this
	# returns just the rest rect (used for solids in the sim).
	var p: Dictionary = (level["platforms"] as Array)[idx]
	var out: Array = []
	var rest := Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)),
			float(p.get("w", 0.0)), float(p.get("h", 0.0)))
	out.append(rest)
	if p.has("slide_to"):
		var slid := Rect2(float(p.get("slide_to", 0.0)), rest.position.y,
				rest.size.x, rest.size.y)
		if not out.has(slid):
			out.append(slid)
	for s in (p.get("slots", []) as Array):
		var slot := Rect2(float(s), rest.position.y,
				rest.size.x, rest.size.y)
		if not out.has(slot):
			out.append(slot)
	return out


func _warp_exit_points(level: Dictionary, idx: int, rect: Rect2) -> Array:
	# Exit feet points for a warp at position `rect`. A stepper's
	# exit moves with the slot (centre + exit_offset_x). A
	# dropper has no exit (D8-13(a): pure decoy). A warp with
	# near+far exits (B floor-left) selects by SLIDE PROGRESS
	# FROM REST at entry -- the exact rule platform_node.gd
	# warp_exit_point() uses (fix round, 29 Nov 2026, replacing
	# the old absolute-x WARP_NEAR_X_THRESHOLD 288, which broke
	# nightmare): progress = |live_left - slide_from| /
	# |slide_to - slide_from| (0 at rest, 1 at the cap); NEAR if
	# progress < 0.5, FAR if >= 0.5. The position rect IS the
	# entry position (its left edge is the live left), and
	# slide_from/slide_to are the warp's own data fields --
	# mirrored in nightmare by nightmare.gd, so the same formula
	# gives the mirrored threshold (normal: rest 268, cap 608 ->
	# threshold left 438; nightmare: rest 970, cap 630 ->
	# threshold left 800) with no hardcoded threshold. The BFS
	# tries the endpoints (rest -> near -> bar 3, slid -> far ->
	# bar 4) and finds the official two-touch route; the driver
	# steers at the LIVE centre and its slider wait holds the
	# hero until the live progress is >= 0.5 for a far entry
	# (the 100 px wait puts the live left >= 508, progress
	# >= 0.70). A zero span (no slide fields) reads progress 0
	# -> near, exactly like the runtime.
	var p: Dictionary = (level["platforms"] as Array)[idx]
	var out: Array = []
	var st: String = str(p.get("subtype", ""))
	if st == "stepper":
		out.append(Vector2(rect.get_center().x
				+ float(p.get("exit_offset_x", 0.0)),
				float(p.get("exit_y", 0.0))))
		return out
	if st == "dropper":
		return out
	if p.get("exit_x") == null or p.get("exit_y") == null:
		return out
	var near := Vector2(float(p.get("exit_x")), float(p.get("exit_y")))
	if p.get("exit_x_far") != null and p.get("exit_y_far") != null:
		var far := Vector2(float(p.get("exit_x_far")),
				float(p.get("exit_y_far")))
		var slide_from: float = float(p.get("slide_from", 0.0))
		var slide_to: float = float(p.get("slide_to", 0.0))
		var span: float = absf(slide_to - slide_from)
		var progress: float = 0.0
		if span > 0.0:
			progress = absf(rect.position.x - slide_from) / span
		if progress < 0.5:
			out.append(near)
		else:
			out.append(far)
	else:
		out.append(near)
	return out


func _warp_stance_safe(level: Dictionary, rect: Rect2,
		opens_shaft: bool) -> bool:
	# The landing/touch stance rect overlaps no lethal hazard.
	# Mirrors check_levels.py _warp_stance_safe (static saws by
	# circle, spikes / columns / pillars by rect; moving saws are
	# skipped -- their timed checks own them). Hazards with
	# retracts_with == "shaft" are excluded when the source warp
	# opens the shaft (the teeth retract with the shaft piece).
	for h in level.get("hazards", []):
		if opens_shaft and str(h.get("retracts_with", "")) == "shaft":
			continue
		var typ: String = str(h.get("type", ""))
		if typ == "saw":
			if h.has("path") or h.has("swing"):
				continue
			var shape: Dictionary = {"centre": Vector2(float(h["x"]),
					float(h["y"])), "radius": float(h["r"])}
			if _shape_hits_rect(shape, rect):
				return false
		elif typ in ["spikes", "spiked_column", "hanging_pillar"]:
			var shape2: Dictionary = {"rect": Rect2(float(h["x"]),
					float(h["y"]), float(h["w"]), float(h["h"]))}
			if _shape_hits_rect(shape2, rect):
				return false
	return true


func _warp_exit_fall_land(level: Dictionary, ex: float, ey: float,
		target: int, tb: Rect2, opens_shaft: bool) -> float:
	# Discrete 60 fps fall from the warp exit point (ex, ey)
	# steering toward the target rect tb; returns the landing
	# centre-x if the hero lands on the target, else -1.0. Port
	# of check_levels.py _warp_fall_landing (same gravity,
	# steering, wall-block clamps, inclusive landing test).
	var plats: Array = level.get("platforms", []) as Array
	var g: float = WARP_FALL_GRAVITY
	var maxfall: float = float(_player_cfg["max_fall_speed"])
	var run_speed: float = float(_player_cfg["run_speed"])
	var pw: float = float(_player_cfg["width"])
	var hw: float = pw / 2.0
	var ph: float = float(_player_cfg["height"])
	var dt: float = 1.0 / 60.0
	var tcx: float = tb.get_center().x
	var target_is_warp: bool = str((plats[target] as Dictionary).get("kind", "")) == "warp"
	var solids: Array = []
	var warps: Array = []
	for c in range(plats.size()):
		var p: Dictionary = plats[c]
		if str(p.get("kind", "")) == "visual":
			continue
		if opens_shaft and str(p.get("retracts_with", "")) == "shaft":
			continue
		if str(p.get("kind", "")) == "solid":
			for rc in _warp_positions(level, c):
				solids.append([c, rc])
		elif str(p.get("kind", "")) == "warp":
			# A moving warp occupies ONE position at a time, so
			# its alternative positions are NOT simultaneous
			# obstacles: only the targeted position can block
			# this fall (the hero waits for the roamer to hop
			# away). A dropper flees on approach and is never
			# a landing. Single-position warps (static /
			# consumer) are always where they are.
			if str(p.get("subtype", "")) == "dropper":
				continue
			var positions: Array = _warp_positions(level, c)
			if positions.size() == 1:
				for rc2 in positions:
					warps.append([c, rc2])
			elif c == target:
				warps.append([c, tb])
	# Immediate landing: the exit point is already on the
	# target's top (drop ~0) with the hero rect on its span.
	if absf(ey - tb.position.y) <= 0.5:
		var rect := Rect2(ex - hw, ey - ph, pw, ph)
		var on_target: bool = false
		if target_is_warp:
			on_target = rect.intersects(tb)
		else:
			on_target = rect.position.x >= tb.position.x \
					and rect.position.x + rect.size.x <= tb.position.x + tb.size.x
		if on_target:
			if _warp_stance_safe(level, rect, opens_shaft):
				return ex
			return -1.0
	var x: float = ex
	var feet: float = ey
	var vy: float = 0.0
	for _frame in range(180):
		var vx: float = 0.0
		if tcx > x + 1.0:
			vx = run_speed
		elif tcx < x - 1.0:
			vx = -run_speed
		var rect2 := Rect2(x - hw, feet - ph, pw, ph)
		# Wall-block: a solid face the rect penetrates while the
		# feet level is inside the solid holds x at the face until
		# the feet clear the solid's top.
		for s in solids:
			var rc: Rect2 = s[1]
			if not (rc.position.y < feet and feet < rc.position.y + rc.size.y):
				continue
			if vx > 0.0 and rect2.position.x + rect2.size.x > rc.position.x \
					and rect2.position.x < rc.position.x:
				x = rc.position.x - hw
				rect2 = Rect2(x - hw, feet - ph, pw, ph)
			elif vx < 0.0 and rect2.position.x < rc.position.x + rc.size.x \
					and rect2.position.x + rect2.size.x > rc.position.x + rc.size.x:
				x = rc.position.x + rc.size.x + hw
				rect2 = Rect2(x - hw, feet - ph, pw, ph)
		var prev_feet: float = feet
		vy = minf(vy + g * dt, maxfall)
		feet += vy * dt
		x += vx * dt
		if feet > FALL_DEATH_Y:
			return -1.0
		var new_rect := Rect2(x - hw, feet - ph, pw, ph)
		# Landing: the first top crossed this frame (smallest
		# top wins; ties break toward the nearer centre). The
		# left bound is INCLUSIVE: the hero may start the fall
		# standing exactly on a solid's top (a warp exit whose
		# feet-y equals a platform top).
		var crossed: Array = []
		for s in solids + warps:
			var c2: int = int(s[0])
			var rc2: Rect2 = s[1]
			var top: float = rc2.position.y
			if not (prev_feet <= top and top <= feet):
				continue
			if str((plats[c2] as Dictionary).get("kind", "")) == "warp":
				if new_rect.intersects(rc2):
					crossed.append([top, absf(x - rc2.get_center().x), c2, rc2])
			elif new_rect.position.x >= rc2.position.x \
					and new_rect.position.x + new_rect.size.x <= rc2.position.x + rc2.size.x:
				crossed.append([top, absf(x - rc2.get_center().x), c2, rc2])
		if not crossed.is_empty():
			var best: Array = crossed[0]
			for cand in crossed:
				if float(cand[0]) < float(best[0]) \
						or (float(cand[0]) == float(best[0]) \
							and float(cand[1]) < float(best[1])):
					best = cand
			var c3: int = int(best[2])
			var rc3: Rect2 = best[3]
			if c3 == target and rc3 == tb:
				var land_rect := Rect2(x - hw, rc3.position.y - ph, pw, ph)
				if _warp_stance_safe(level, land_rect, opens_shaft):
					return x
				return -1.0
			return -1.0
	return -1.0


func _warp_exit_edge(level: Dictionary, a: int, ra: Rect2,
		b: int, rb: Rect2) -> bool:
	# Exit edge warp a -> platform/warp b. The hero falls from the
	# warp's exit point(s); the landing is found by the discrete
	# fall simulation. Mirrors check_levels.py _warp_exit_edge
	# (dropper: no exit; trap exits: no landing, so no edge).
	var plats: Array = level.get("platforms", []) as Array
	var pa: Dictionary = plats[a]
	if str(pa.get("subtype", "")) == "dropper":
		return false
	for ex_pt in _warp_exit_points(level, a, ra):
		var land_x: float = _warp_exit_fall_land(level,
				float(ex_pt.x), float(ex_pt.y), b, rb,
				bool(pa.get("opens_shaft", false)))
		if land_x >= 0.0:
			return true
	return false


func _warp_edge_gap(ax1: float, ax2: float, bx1: float, bx2: float) -> float:
	# Horizontal gap from the platform's nearest EDGE to the warp
	# interval (the hero falls from an edge; a warp under the
	# middle of a wide platform is far from either edge).
	var d1: float = 0.0
	if bx1 <= ax1 and ax1 <= bx2:
		d1 = 0.0
	else:
		d1 = minf(absf(ax1 - bx1), absf(ax1 - bx2))
	var d2: float = 0.0
	if bx1 <= ax2 and ax2 <= bx2:
		d2 = 0.0
	else:
		d2 = minf(absf(ax2 - bx1), absf(ax2 - bx2))
	return minf(d1, d2)


func _warp_entry_edge(level: Dictionary, a: int, ra: Rect2,
		b: int, rb: Rect2) -> bool:
	# Entry edge platform a -> warp b. Walk-in (the warp rect
	# overlaps the hero's standing band on a's top) or fall-entry
	# (the warp is below a; the horizontal gap from a's nearest
	# edge to the warp is within steering range; the vertical line
	# at the warp centre from a's top to the warp's top crosses no
	# solid except a). Mirrors check_levels.py _warp_entry_edge
	# (with the edge-distance + steering-bound fix). The shaft
	# piece is NOT exempted here -- it only retracts after the W2
	# warp is used, which this edge does not assume.
	var ax1: float = ra.position.x
	var ay: float = ra.position.y
	var aw: float = ra.size.x
	var bx1: float = rb.position.x
	var by: float = rb.position.y
	var bw: float = rb.size.x
	var ax2: float = ax1 + aw
	var bx2: float = bx1 + bw
	var bcx: float = bx1 + bw / 2.0
	var ph: float = float(_player_cfg["height"])
	# Walk-in.
	var band_top: float = ay - ph
	if rb.position.y + rb.size.y > band_top and by < ay \
			and bx1 < ax2 and bx2 > ax1:
		return true
	# Fall-entry.
	if by <= ay:
		return false
	var plats: Array = level.get("platforms", []) as Array
	# The hero can only fall from the walkable RUN's outer edges:
	# the source plus all same-top touching solids form one run
	# (L039's corridor is a single run) -- the hero walks onto a
	# neighbour instead of falling. A warp under the run's interior
	# (e.g. L039's lower warp under the corridor) is unreachable:
	# the nearest edge is hundreds of px away, far beyond the
	# steering bound. The gap is measured from the run edge nearest
	# the warp centre, minus half the warp width (a touch suffices).
	var run_l: float = ax1
	var run_r: float = ax2
	var changed: bool = true
	while changed:
		changed = false
		for p in plats:
			if str(p.get("kind", "")) != "solid":
				continue
			if absf(float(p.get("y", 0.0)) - ay) > 3.0:
				continue
			var pl: float = float(p.get("x", 0.0))
			var pr: float = pl + float(p.get("w", 0.0))
			if pr >= run_l - 0.5 and pl <= run_r + 0.5:
				if pl < run_l:
					run_l = pl
					changed = true
				if pr > run_r:
					run_r = pr
					changed = true
	var edge: float = run_l if absf(bcx - run_l) < absf(bcx - run_r) else run_r
	var gap: float = maxf(0.0, absf(bcx - edge) - bw / 2.0)
	var drop: float = by - ay
	var steer: float = float(_player_cfg["run_speed"]) \
			* sqrt(2.0 * drop / _warp_fall_g(level)) \
			+ float(_player_cfg["width"]) / 2.0
	if gap > steer:
		return false
	for c in range(plats.size()):
		if c == a:
			continue
		var p: Dictionary = plats[c]
		if str(p.get("kind", "")) != "solid":
			continue
		for rc in _warp_positions(level, c):
			if rc.position.x <= bcx and bcx <= rc.position.x + rc.size.x \
					and rc.position.y < by \
					and rc.position.y + rc.size.y > ay:
				return false
	return true


func _warp_walk_clear(level: Dictionary, a_pi: int,
		x0: float, x1: float, exclude_pi: int = -1) -> bool:
	# Walk clearance for warp-route jumps: like
	# _spring_walk_clear, but warps are not walls (a warp pad has
	# no collision shape; the hero walks through it, and touching
	# a route warp is the point).
	var plats: Array = level.get("platforms", []) as Array
	var a_top: float = float((plats[a_pi] as Dictionary).get("y", 0.0))
	var lo: float = minf(x0, x1)
	var hi: float = maxf(x0, x1)
	for ci in range(plats.size()):
		if ci == a_pi or ci == exclude_pi:
			continue
		var cp: Dictionary = plats[ci]
		if str(cp.get("kind", "")) in ["visual", "warp"]:
			continue
		var cl: float = float(cp.get("x", 0.0))
		var cr: float = cl + float(cp.get("w", 0.0))
		var ct: float = float(cp.get("y", 0.0))
		var cb: float = ct + float(cp.get("h", 0.0))
		if cr <= lo or cl >= hi:
			continue
		if cb > a_top - 39.0 and ct < a_top - 57.0:
			return false
	return true


func _warp_edge_landing(level: Dictionary, from_pi: int, from_rect: Rect2,
		to_pi: int, to_rect: Rect2, entry_x: float = -1.0) -> Array:
	# Landing interval on to_pi for the from_pi -> to_pi edge, or
	# [] when no such edge exists. Mirrors _spring_edge_landing
	# (walk / jump / drop) plus warp entry (the warp's span) and
	# warp exit (the fall sim's landing point +/- half-width).
	var plats: Array = level.get("platforms", []) as Array
	var a: Dictionary = plats[from_pi]
	var b: Dictionary = plats[to_pi]
	var a_top: float = from_rect.position.y
	var a_l: float = from_rect.position.x
	var a_r: float = a_l + from_rect.size.x
	var a_cx: float = (a_l + a_r) * 0.5
	var walk_from: float = entry_x if entry_x >= 0.0 else a_cx
	var b_top: float = to_rect.position.y
	var b_l: float = to_rect.position.x
	var b_r: float = b_l + to_rect.size.x
	var rise_b: float = a_top - b_top
	var gap: float = 0.0
	if b_r < a_l:
		gap = a_l - b_r
	elif a_r < b_l:
		gap = b_l - a_r
	# Collapse one-way (L039): solid->solid edges only go
	# rightward when either end is a collapse segment (see the
	# header note). Warp entry/exit edges are exempt (the exits
	# move the hero left by design).
	if str(a.get("kind", "")) != "warp" and str(b.get("kind", "")) != "warp":
		if (bool(a.get("collapse_on_pass", false)) \
				or bool(b.get("collapse_on_pass", false))) \
				and b_r <= a_l:
			return []
	# Warp exit FIRST when a is a warp: a warp->warp pair (W2->W3
	# on L036) is an exit edge (teleport from a, fall, land on b),
	# NOT an entry edge -- and the entry test would wrongly reject
	# it (the shaft piece blocks the fall-entry line, which is
	# correct for entries: the piece only retracts AFTER the W2
	# warp is used, which is exactly what the exit sim models).
	# A solid -> warp pair reaches the entry branch below.
	if str(a.get("kind", "")) == "warp":
		for ex_pt in _warp_exit_points(level, from_pi, from_rect):
			var land_x: float = _warp_exit_fall_land(level,
					float(ex_pt.x), float(ex_pt.y), to_pi, to_rect,
					bool(a.get("opens_shaft", false)))
			if land_x >= 0.0:
				return [land_x - 7.5, land_x + 7.5]
		return []
	# Warp entry: a solid -> warp b.
	if str(b.get("kind", "")) == "warp":
		if _warp_entry_edge(level, from_pi, from_rect, to_pi, to_rect):
			return [b_l, b_r]
		return []
		return []
	# Walk: same top, touching.
	if absf(rise_b) <= 3.0 and gap <= 0.0:
		var wl: float = maxf(a_l, b_l)
		var wr: float = minf(a_r, b_r)
		if wr - wl < 1.0:
			# Touching boundary (L039's corridor segments touch
			# at a point): there is no span to be safe in, so
			# check the hero's rect AT the boundary point
			# instead -- _spring_safe_span rejects any span < 1 px.
			if _spring_span_clear(level, wl - 7.5, wr + 7.5, a_top, a_cx):
				return [wl, wr]
			return []
		if _spring_safe_span(level, wl, wr, a_top, a_cx):
			return [wl, wr]
		return []
	# Frozen jump: rise <= 48, gap <= 80, safe landing span, and
	# the hero can walk to the takeoff point.
	if rise_b >= -3.0 and rise_b <= 48.0 and gap <= 80.0:
		var jl: float = maxf(b_l, a_l - 97.0)
		var jr: float = minf(b_r, a_r + 97.0)
		var takeoff: float = a_r if b_l >= a_cx else a_l
		if rise_b > 3.0:
			takeoff = clampf((b_l + b_r) * 0.5, a_l, a_r)
		# Ceiling blocker (mirrors check_levels.py _edge_for_rects):
		# a solid spanning the jump's x-range and reaching into
		# the arc band [top_min - apex, top_min] blocks the jump --
		# the hero's head would hit it (L037 bar 3 -> bar 4: the
		# top band; the warps are required). Warps and visuals
		# never block (a warp is a non-solid trigger).
		var top_min: float = minf(a_top, b_top)
		var apex: float = 52.24
		var lo_x: float = minf(takeoff, jl)
		var hi_x: float = maxf(takeoff, jr)
		for c in range(plats.size()):
			if c == from_pi or c == to_pi:
				continue
			var cp: Dictionary = plats[c]
			if str(cp.get("kind", "")) in ["visual", "warp"]:
				continue
			for rc in _warp_positions(level, c):
				if rc.position.x < hi_x \
						and rc.position.x + rc.size.x > lo_x \
						and rc.position.y <= top_min - 20.0 \
						and rc.position.y + rc.size.y >= top_min - apex:
					return []
		if _spring_safe_span(level, jl, jr, b_top, a_cx) \
				and _warp_walk_clear(level, from_pi, walk_from, takeoff, to_pi) \
				and _spring_span_clear(level, minf(walk_from, takeoff),
					maxf(walk_from, takeoff), a_top, walk_from):
			return [jl, jr]
		return []
	# Drop: B below within fall-steer reach (door-wide fall
	# gravity on D08), safe landing span. The spring drop sim
	# (frozen gravity) is conservative on D08 (the slower fall
	# steers further); reuse it to rule out face-pinned /
	# intermediate-slab falls.
	if rise_b < -3.0:
		var drop: float = -rise_b
		var reach_d: float = 243.0 * sqrt(2.0 * drop / _warp_fall_g(level)) + 15.0
		if gap > reach_d:
			return []
		if _spring_drop_fall_ok(level, from_pi, to_pi, -1.0, walk_from) \
				or _spring_drop_fall_ok(level, from_pi, to_pi, 1.0, walk_from):
			return [maxf(b_l, a_l - reach_d), minf(b_r, a_r + reach_d)]
		return []
	return []


func _warp_neighbours(level: Dictionary, cur: int, cur_rect: Rect2,
		entry_x: float, step_n: int, stepper_idx: int) -> Array:
	# Neighbours of `cur` (at position cur_rect) as [pi, rect]
	# pairs: solid->solid (walk/jump/drop) and warp entry/exit
	# edges via _warp_edge_landing. The position rect matters for
	# warps (a slider's slide_to, a stepper's slot). The stepper's
	# slot is sequence-driven (one touch = one slot forward):
	# only the CURRENT slot (slots[step_n]) is reachable now, not
	# every slot.
	var plats: Array = level.get("platforms", []) as Array
	var out: Array = []
	for bi in range(plats.size()):
		if bi == cur:
			continue
		var b: Dictionary = plats[bi]
		if str(b.get("kind", "")) == "visual":
			continue
		var positions: Array = _warp_positions(level, bi)
		if bi == stepper_idx:
			var slots: Array = (b.get("slots", []) as Array)
			if step_n < slots.size():
				positions = [Rect2(float(slots[step_n]),
						float(b.get("y", 0.0)), float(b.get("w", 0.0)),
						float(b.get("h", 0.0)))]
			else:
				positions = []
		for to_rect in positions:
			var land: Array = _warp_edge_landing(level, cur, cur_rect,
					bi, to_rect, entry_x)
			if not land.is_empty():
				out.append([bi, to_rect])
				# No break: each warp position is a distinct state
				# with a different exit (B floor-left: rest -> near
				# exit, slid -> far exit). Breaking after the rest
				# position hides the far exit and the BFS loops
				# 3 -> 10(rest) -> 3 forever. Solids have exactly
				# one position, so this changes nothing for them.
	return out


func _warp_goal_entry_ok(level: Dictionary, from_pi: int, from_rect: Rect2,
		goal_pi: int, door_x: float, entry_x: float = -1.0) -> bool:
	# Mirror of _spring_goal_entry_ok using _warp_edge_landing:
	# the hero must land on the goal platform in a spot from
	# which the walk to the door is clear of lethal spikes.
	var plats: Array = level.get("platforms", []) as Array
	var g: Dictionary = plats[goal_pi]
	var gl: float = float(g.get("x", 0.0))
	var top: float = float(g.get("y", 0.0))
	var fx: float = from_rect.get_center().x
	var goal_rect := Rect2(gl, top, float(g.get("w", 0.0)),
			float(g.get("h", 0.0)))
	var landing: Array = _warp_edge_landing(level, from_pi, from_rect,
			goal_pi, goal_rect, entry_x)
	if landing.is_empty():
		return false
	var lo: float = float(landing[0])
	var hi: float = float(landing[1])
	# A walk across a touching boundary lands on a single point
	# (hi == lo, e.g. L039's corridor segments touch at x=960):
	# the hero's centre passes through that point and is then ON
	# the goal platform, so the safe span is the platform's span,
	# not the degenerate point. The walk to the door is still
	# checked by _spring_span_clear below.
	if hi - lo < 1.0:
		lo = gl
		hi = gl + float(g.get("w", 0.0))
	var safe: Array = _spring_safe_intervals(level, lo, hi, top, fx)
	for s_iv2 in safe:
		if float(s_iv2[1]) - float(s_iv2[0]) < 1.0:
			continue
		var p: float = clampf(door_x, float(s_iv2[0]), float(s_iv2[1]))
		if _spring_span_clear(level, minf(p, door_x), maxf(p, door_x),
				top, p):
			return true
	return false


func _warp_state_key(node: int, depth: int, used: bool, entry: float,
		rect: Rect2, step_n: int) -> String:
	return "%d|%d|%s|%d|%s|%d" % [node, depth, str(used), int(entry),
			str(rect), step_n]


func _warp_route_for(level: Dictionary) -> Array:
	# BFS over (node, depth, used_warp, entry, rect, step_n):
	# routes revisit platforms (L039's corridor segments and the
	# stepper warp many times), so `seen` is keyed by state, not
	# by node. Max depth 36 (the L039 stepper chain is 28 edges).
	# The goal is accepted only on a path that used a warp.
	# Waypoints carry pi/kind/subtype/cx/top/entry/rect (the rect
	# is the warp's entry position for warp waypoints: a slider's
	# slide_to, a stepper's slot).
	var plats: Array = level.get("platforms", []) as Array
	if plats.is_empty():
		return []
	var has_warp: bool = false
	var stepper_idx: int = -1
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) == "warp":
			has_warp = true
			if str(p.get("subtype", "")) == "stepper" and stepper_idx < 0:
				stepper_idx = pi
	if not has_warp:
		return []
	var spawn: Dictionary = level.get("spawn", {})
	var door: Dictionary = level.get("door", {})
	var sx: float = float(spawn.get("x", 0.0))
	var sy: float = float(spawn.get("y", 0.0))
	var dx: float = float(door.get("x", 0.0))
	var dy: float = float(door.get("y", 0.0))
	var start: int = _spring_platform_under(plats, sx, sy)
	var goal: int = _spring_platform_under(plats, dx, dy)
	if start < 0 or goal < 0:
		return []
	var start_rect := Rect2(
			float((plats[start] as Dictionary).get("x", 0.0)),
			float((plats[start] as Dictionary).get("y", 0.0)),
			float((plats[start] as Dictionary).get("w", 0.0)),
			float((plats[start] as Dictionary).get("h", 0.0)))
	var prev: Dictionary = {}
	var seen: Dictionary = {}
	var queue: Array = [[start, 0, false, sx, start_rect, 0]]
	seen[_warp_state_key(start, 0, false, sx, start_rect, 0)] = true
	var found_state: Array = []
	while not queue.is_empty() and found_state.is_empty():
		var cur_state: Array = queue.pop_front()
		var cur: int = int(cur_state[0])
		var cur_depth: int = int(cur_state[1])
		var cur_used: bool = bool(cur_state[2])
		var cur_entry: float = float(cur_state[3])
		var cur_rect: Rect2 = cur_state[4]
		var cur_step: int = int(cur_state[5])
		if cur_depth >= WARP_MAX_DEPTH:
			continue
		for nb in _warp_neighbours(level, cur, cur_rect, cur_entry,
				cur_step, stepper_idx):
			var nbi: int = int(nb[0])
			var nb_rect: Rect2 = nb[1]
			var nb_step: int = cur_step + (1 if nbi == stepper_idx else 0)
			var nb_used: bool = cur_used \
					or str((plats[cur] as Dictionary).get("kind", "")) == "warp" \
					or str((plats[nbi] as Dictionary).get("kind", "")) == "warp"
			var nb_entry: float = float((plats[nbi] as Dictionary).get("x", 0.0)) \
					+ float((plats[nbi] as Dictionary).get("w", 0.0)) * 0.5
			var nb_land: Array = _warp_edge_landing(level, cur, cur_rect,
					nbi, nb_rect, cur_entry)
			if nbi == goal:
				if nb_used and _warp_goal_entry_ok(level, cur, cur_rect,
						goal, dx, cur_entry):
					var nb_state: Array = [nbi, cur_depth + 1, nb_used,
							nb_entry, nb_rect, nb_step]
					prev[_warp_state_key(nbi, cur_depth + 1, nb_used,
							nb_entry, nb_rect, nb_step)] = cur_state
					found_state = nb_state
					break
				# Not accepted as the goal yet: the goal platform
				# can still be an INTERMEDIATE -- fall through
				# and queue it instead of dropping the edge.
			if not nb_land.is_empty():
				var nb_top: float = nb_rect.position.y
				var nb_from_cx: float = cur_rect.get_center().x
				var nb_safe: Array = _spring_safe_intervals(level,
						float(nb_land[0]), float(nb_land[1]), nb_top, nb_from_cx)
				var nb_best: Array = []
				var nb_best_d: float = 1.0e9
				for s_iv3 in nb_safe:
					if float(s_iv3[1]) - float(s_iv3[0]) < 1.0:
						continue
					var p3: float = clampf(dx, float(s_iv3[0]), float(s_iv3[1]))
					if _spring_span_clear(level, minf(p3, dx), maxf(p3, dx),
							nb_top, p3) and absf(p3 - dx) < nb_best_d:
						nb_best_d = absf(p3 - dx)
						nb_best = s_iv3
				if nb_best.is_empty():
					for s_iv3 in nb_safe:
						if float(s_iv3[1]) - float(s_iv3[0]) < 1.0:
							continue
						var p3b: float = clampf(dx, float(s_iv3[0]), float(s_iv3[1]))
						if absf(p3b - dx) < nb_best_d:
							nb_best_d = absf(p3b - dx)
							nb_best = s_iv3
				if not nb_best.is_empty():
					nb_entry = (float(nb_best[0]) + float(nb_best[1])) * 0.5
				else:
					nb_entry = (float(nb_land[0]) + float(nb_land[1])) * 0.5
			var key: String = _warp_state_key(nbi, cur_depth + 1, nb_used,
					nb_entry, nb_rect, nb_step)
			if not seen.has(key):
				seen[key] = true
				prev[key] = cur_state
				queue.append([nbi, cur_depth + 1, nb_used, nb_entry,
						nb_rect, nb_step])
	if found_state.is_empty():
		return []
	var states: Array = []
	var st: Array = found_state
	while not (int(st[0]) == start and int(st[1]) == 0):
		states.push_front(st)
		st = prev[_warp_state_key(int(st[0]), int(st[1]), bool(st[2]),
				float(st[3]), st[4], int(st[5]))]
	var out: Array = []
	for s in states:
		var pi: int = int(s[0])
		var pd: Dictionary = plats[pi]
		out.append({"pi": pi, "kind": str(pd.get("kind", "")),
				"subtype": str(pd.get("subtype", "")),
				"cx": float((s[4] as Rect2).get_center().x),
				"top": float((s[4] as Rect2).position.y),
				"entry": float(s[3]),
				"rect": s[4]})
	out.append({"pi": -1, "kind": "door", "subtype": "",
			"cx": dx, "top": dy, "entry": dx, "rect": Rect2()})
	return out


func _collect_warp_nodes(level: Dictionary) -> void:
	# Live warp nodes for this attempt, keyed by platform index,
	# plus the TTRuntime node (for the public `teleporting` flag).
	# Game: scan the built level tree for nodes carrying a
	# `warp_subtype` property (TTPlatform), matched to their data
	# rect by live centre -- a slider's live centre is anywhere
	# on its slide path, a stepper/roamer's is one of its slots.
	# Harness: no warp bodies exist, so the maps stay empty and
	# the driver reads data rects (record-only).
	_warp_live_nodes = {}
	_warp_runtime = null
	if _drive_kind == "harness":
		return
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	var found: Array = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		var st: Variant = n.get("warp_subtype")
		if st != null and str(st) != "":
			found.append(n)
		if _warp_runtime == null and n.get("teleporting") != null:
			_warp_runtime = n
		for c in n.get_children():
			stack.append(c)
	for sd in _warp_dicts(level):
		var p: Dictionary = sd["dict"]
		var idx: int = int(sd["idx"])
		var want_y: float = float(p.get("y", 0.0)) + float(p.get("h", 0.0)) * 0.5
		var sub: String = str(p.get("subtype", ""))
		for n in found:
			var pos: Vector2 = (n as Node2D).position
			if absf(pos.y - want_y) > 2.0:
				continue
			var matched: bool = false
			if sub == "slider":
				var lo: float = minf(float(p.get("slide_from", 0.0)),
						float(p.get("slide_to", 0.0))) + float(p.get("w", 0.0)) * 0.5
				var hi: float = maxf(float(p.get("slide_from", 0.0)),
						float(p.get("slide_to", 0.0))) + float(p.get("w", 0.0)) * 0.5
				matched = pos.x >= lo - 2.0 and pos.x <= hi + 2.0
			else:
				for rc in _warp_positions(level, idx):
					if absf(pos.x - rc.get_center().x) <= 2.0:
						matched = true
						break
			if matched:
				_warp_live_nodes[idx] = n
				break


func _warp_node_pos(idx: int, level: Dictionary) -> Vector2:
	# Live centre of a warp pad (falls back to its data rest
	# centre when no live node was collected, e.g. harness mode
	# or before the first build).
	if _warp_live_nodes.has(idx):
		var n: Node = _warp_live_nodes[idx]
		if is_instance_valid(n) and n is Node2D:
			return (n as Node2D).position
	var p: Dictionary = (level["platforms"] as Array)[idx]
	return Vector2(float(p.get("x", 0.0)) + float(p.get("w", 0.0)) * 0.5,
			float(p.get("y", 0.0)) + float(p.get("h", 0.0)) * 0.5)


func _collect_live_solids(level: Dictionary) -> void:
	# Live solid platform nodes for this attempt, keyed by
	# platform index (game mode only). Same subtree scan as
	# _collect_warp_nodes, but matched to their DATA rect
	# (TTPlatform.rect is the rest rect; the node's position /
	# shape is the live span). Only solids are collected -- the
	# ceiling check is the only reader, and it only reads
	# solids. Harness mode: no bodies, the map stays empty and
	# every reader falls back to the data rect.
	_live_solid_nodes = {}
	if _drive_kind == "harness":
		return
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	var found: Array = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		if n.has_method("live_rect") and n.get("rect") != null:
			found.append(n)
		for c in n.get_children():
			stack.append(c)
	var plats: Array = level.get("platforms", []) as Array
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) != "solid":
			continue
		var want := Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)),
				float(p.get("w", 0.0)), float(p.get("h", 0.0)))
		for n in found:
			var nr: Rect2 = n.get("rect")
			if absf(nr.position.x - want.position.x) <= 2.0 \
					and absf(nr.position.y - want.position.y) <= 2.0 \
					and absf(nr.size.x - want.size.x) <= 2.0 \
					and absf(nr.size.y - want.size.y) <= 2.0:
				_live_solid_nodes[pi] = n
				break


func _live_rect_for(pi: int, level: Dictionary) -> Rect2:
	# Live rect of a solid platform: the runtime's live_rect()
	# when a live node was collected, else the data rect. For a
	# static platform the two are identical; for the L038 mid
	# bar (D8-15) the live rect is the retracted span (right
	# edge 574 once the hero has crossed the trigger) while the
	# data rect is the full rest span (right edge 624).
	var p: Dictionary = (level["platforms"] as Array)[pi]
	var data := Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)),
			float(p.get("w", 0.0)), float(p.get("h", 0.0)))
	if _live_solid_nodes.has(pi):
		var n: Node = _live_solid_nodes[pi]
		if is_instance_valid(n) and n.has_method("live_rect"):
			var lr: Variant = n.call("live_rect")
			if lr is Rect2:
				return lr
	return data


# Door 14 D14 (01 Dec 2026): live `moving` platform nodes for
# this attempt, keyed by platform index (game mode only). Same
# subtree scan as _collect_live_solids, matched to the DATA
# rest rect (TTPlatform.rect is the rest rect; the node's
# position / shape is the live span). Only `moving` kinds are
# collected -- the D14 driver reads them for rise_on_board /
# sink_on_board rides, which the analytic oneway clock does
# NOT model (it never freezes on board, never sinks, and has
# no arming timer). Harness mode: no bodies, the map stays
# empty and every reader falls back to the analytic rect.
func _collect_d14_movers(level: Dictionary) -> void:
	_d14_mover_nodes = {}
	if _drive_kind == "harness":
		return
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	var found: Array = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		if n.has_method("live_rect") and n.get("rect") != null:
			found.append(n)
		for c in n.get_children():
			stack.append(c)
	var plats: Array = level.get("platforms", []) as Array
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) != "moving":
			continue
		var want := Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)),
				float(p.get("w", 0.0)), float(p.get("h", 0.0)))
		for n in found:
			var nr: Rect2 = n.get("rect")
			if absf(nr.position.x - want.position.x) <= 2.0 \
					and absf(nr.position.y - want.position.y) <= 2.0 \
					and absf(nr.size.x - want.size.x) <= 2.0 \
					and absf(nr.size.y - want.size.y) <= 2.0:
				_d14_mover_nodes[pi] = n
				break


# Door 16 D16-10 (02 Dec 2026): collect the live TTPlatform
# nodes for the D16 kinds (piston, gap_filler, elevator, sweeper
# warp), keyed by platform index (the _collect_d14_movers
# pattern: match by data rect). Game mode only; harness mode
# leaves the map empty and the driver returns {} (record-only).
func _collect_d16_nodes(level: Dictionary) -> void:
	_d16_nodes = {}
	if _drive_kind == "harness":
		return
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	var found: Array = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		if n.has_method("live_rect") and n.get("rect") != null:
			found.append(n)
		for c in n.get_children():
			stack.append(c)
	var plats: Array = level.get("platforms", []) as Array
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		var k: String = str(p.get("kind", ""))
		if k != "piston" and k != "gap_filler" and k != "elevator" \
				and not (k == "warp" and str(p.get("subtype", "")) == "sweeper"):
			continue
		var want := Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)),
				float(p.get("w", 0.0)), float(p.get("h", 0.0)))
		for nn in found:
			var nr: Rect2 = nn.get("rect")
			if absf(nr.position.x - want.position.x) <= 2.0 \
					and absf(nr.position.y - want.position.y) <= 2.0 \
					and absf(nr.size.x - want.size.x) <= 2.0 \
					and absf(nr.size.y - want.size.y) <= 2.0:
				_d16_nodes[pi] = nn
				break


func _d14_live_rect(pi: int, level: Dictionary) -> Rect2:
	# Live rect of a `moving` platform: the runtime's
	# live_rect() in game mode (authoritative -- it reflects
	# rise_on_board freezes, sink_on_board sinks, and the
	# oneway clock), else the analytic _mover_rect_at() in
	# harness mode (record-only: the analytic clock does NOT
	# model rise_on_board / sink_on_board, so a harness run of
	# a D14 level is not a proof of the ride).
	var p: Dictionary = (level["platforms"] as Array)[pi]
	var data := Rect2(float(p.get("x", 0.0)), float(p.get("y", 0.0)),
			float(p.get("w", 0.0)), float(p.get("h", 0.0)))
	if _d14_mover_nodes.has(pi):
		var n: Node = _d14_mover_nodes[pi]
		if is_instance_valid(n) and n.has_method("live_rect"):
			var lr: Variant = n.call("live_rect")
			if lr is Rect2:
				return lr
	return _mover_rect_at(p, _elapsed)


func _d14_disc_radius(level: Dictionary) -> float:
	# Live radius of the D disc (L069): the runtime's
	# saw_radius_now() in game mode (authoritative -- the pulse
	# waveform is the stage clock from t=0, but the live node
	# is the proof), else the analytic _pulse_radius_at() in
	# harness mode. Returns -1 when no live state is available
	# and the level has no pulse saw.
	var live: Array = _saw_live()
	if not live.is_empty():
		for st in live:
			var d: Dictionary = st as Dictionary
			if d.has("radius"):
				return float(d["radius"])
	var hazards: Array = level.get("hazards", []) as Array
	for h in hazards:
		var hd: Dictionary = h as Dictionary
		if str(hd.get("type", "")) == "saw" and hd.has("pulse"):
			return _pulse_radius_at(hd["pulse"], _elapsed)
	return -1.0


func _warp_runtime_teleporting() -> bool:
	if _warp_runtime == null or not is_instance_valid(_warp_runtime):
		return false
	return bool(_warp_runtime.get("teleporting"))


func _warp_roamer_blocks(level: Dictionary, wpi: int, live_c: Vector2,
		feet: Vector2) -> bool:
	# True when the hero is standing on a solid, about to drop
	# into warp wpi (a floor warp below the feet), and the live
	# roamer sits within 60 px of the warp's centre x on the fall
	# line -- falling now would touch the roamer (trap exit)
	# instead of the warp. The driver waits for the next hop
	# (<= ~2.75 s) instead of falling into the trap.
	var plats: Array = level.get("platforms", []) as Array
	var wpd: Dictionary = plats[wpi]
	if float(wpd.get("y", 0.0)) <= feet.y:
		return false
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) != "warp":
			continue
		if str(p.get("subtype", "")) != "roamer":
			continue
		var rc: Vector2 = _warp_node_pos(pi, level)
		if absf(rc.x - live_c.x) < 60.0:
			return true
	return false


func _warp_stepper_info(level: Dictionary) -> Dictionary:
	# The level's stepper warp, if any: {"idx", "slots"}.
	# L039 is the only level with one (7 slots).
	var plats: Array = level.get("platforms", []) as Array
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) == "warp" \
				and str(p.get("subtype", "")) == "stepper":
			return {"idx": pi, "slots": p.get("slots", [])}
	return {}


func _warp_touched_stepper(level: Dictionary, feet: Vector2) -> bool:
	# True when the warp the hero just touched is the stepper.
	# The touched warp is the one whose rect overlaps the hero's
	# body rect on the teleport-start frame (the player does not
	# move during the teleport). The stepper's slot advances in
	# the same runtime call that starts the teleport, so its live
	# centre is already the NEXT slot -- test the body against
	# every slot rect, not just the live one. Other warps do not
	# move on use, so their live rect is the touched rect. If no
	# warp overlaps at all (a detection miss by a frame), fall
	# back to the corridor band (feet.y < 400): the only warp
	# touchable there is the stepper -- the lower warp sits
	# below the corridor (feet.y > 500 at its touch).
	var info: Dictionary = _warp_stepper_info(level)
	if info.is_empty():
		return false
	var body := Rect2(feet.x - 7.5, feet.y - 39.0, 15.0, 39.0)
	var plats: Array = level.get("platforms", []) as Array
	var stepper_idx: int = int(info["idx"])
	var sp: Dictionary = plats[stepper_idx]
	for s in (info["slots"] as Array):
		var srect := Rect2(float(s), float(sp.get("y", 0.0)),
				float(sp.get("w", 0.0)), float(sp.get("h", 0.0)))
		if body.intersects(srect):
			return true
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) != "warp" or pi == stepper_idx:
			continue
		var c: Vector2 = _warp_node_pos(pi, level)
		var wrect := Rect2(c.x - float(p.get("w", 0.0)) * 0.5,
				c.y - float(p.get("h", 0.0)) * 0.5,
				float(p.get("w", 0.0)), float(p.get("h", 0.0)))
		if body.intersects(wrect):
			return false
	return feet.y < 400.0


func _warp_stand_drop_drive(level: Dictionary, feet: Vector2,
		on_floor: bool) -> Dictionary:
	# L039 official ending after the final stepper touch
	# (Skeptic F-2; DESIGN-SPEC rev. 2.2 §1 Stage D): the hero
	# reappears over the already-collapsing segment and must NOT
	# run on. Phase 1 -- standing on the reappearance segment
	# (corridor band): stand still and wait for the collapse
	# drop. Phase 2 -- airborne below the corridor: steer to
	# stay over the lower block (the first solid below the hero
	# within reach) and land on it. Phase 3 -- landed below the
	# corridor (on the lower block): walk left into the lower
	# warp; its teleport clears this state and the normal driver
	# takes over from the exit. RIDE (fix round 1, cycle 2,
	# 29 Nov 2026 -- F-4c): the collapsing segment stays solid
	# while it sinks, so the hero RIDES it down at the 300 px/s
	# sink rate instead of free-falling -- he is ON_FLOOR at
	# feet.y 400-580 while riding, and Phase 3 must NOT walk him
	# left there (he would walk off the segment's edge to his
	# death; gates: died 4/4 at (489,762)). Stand still until
	# the feet reach the block top (y580) and only then walk left.
	if on_floor and feet.y < 400.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	if not on_floor:
		# (a) A solid below contains the hero's x: hold over it
		# (land on the lower block -- the block appears 1.86 s
		# after the 6th touch, ~5 frames @30 fps before the hero
		# lands on it, riding the segment down).
		var target: float = -1.0
		var best_top: float = 1.0e9
		var plats: Array = level.get("platforms", []) as Array
		for pi in range(plats.size()):
			var p: Dictionary = plats[pi]
			if str(p.get("kind", "")) != "solid":
				continue
			var top: float = float(p.get("y", 0.0))
			if top <= feet.y or top >= best_top:
				continue
			var l: float = float(p.get("x", 0.0))
			var r: float = l + float(p.get("w", 0.0))
			if feet.x >= l and feet.x <= r:
				best_top = top
				target = (l + r) * 0.5
		if target >= 0.0:
			if feet.x < target - 10.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if feet.x > target + 10.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}
		# (b) No solid below under the hero: he has walked/fallen
		# off the lower block's edge (the block ends at x528 but
		# the warp touch needs centre x <= 507.5, so the touch
		# can only happen mid-fall). Steer toward the lower warp
		# (the nearest non-stepper warp in the lower area) and
		# enter it mid-fall. Steering back to the block here
		# would carry him past the warp to his death (measured:
		# dir 0 fell straight to (513.3, 612.9), 5.8 px past the
		# warp's right edge).
		var wtarget: float = feet.x
		var best_d: float = 1.0e9
		for pi in range(plats.size()):
			var p2: Dictionary = plats[pi]
			if str(p2.get("kind", "")) != "warp":
				continue
			if str(p2.get("subtype", "")) == "stepper":
				continue
			var c: Vector2 = _warp_node_pos(pi, level)
			if c.y <= 400.0:
				continue
			var d: float = absf(c.x - feet.x)
			if d < best_d:
				best_d = d
				wtarget = c.x
		if feet.x < wtarget - 10.0:
			return {"dir": 1.0, "jump": false, "waiting": false}
		if feet.x > wtarget + 10.0:
			return {"dir": -1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	# Phase 3 -- on_floor below the corridor band. RIDE GUARD (see
	# header): while feet.y is below the block top (y580) the hero
	# is still riding the sinking segment down, NOT standing on the
	# block -- stand still. 574 = block top - 6, the standing
	# tolerance used elsewhere in this driver.
	if feet.y < 574.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On the lower block: WAIT until the lower warp appears (F-4d
	# -- the official hero waits on the block; the warp appears
	# 2.68 s after the 6th touch, ~0.6 s after the landing. Walking
	# left at once drops him off the block's edge before the warp
	# appears -- gates attempt 3 landed at (537.6,579.9) and died
	# at (489,768.3)). Find the lower warp (non-stepper, y > 400)
	# and its live node; while hidden, walk to the wait spot (24 px
	# inside the block's warp-side edge, as the crossing driver
	# does) and stand; once visible, walk into it. No live node
	# (harness mode): fall through to the old walk-left behaviour.
	var _block: Dictionary = {}
	var _warp_pi: int = -1
	var _plats3: Array = level.get("platforms", []) as Array
	for _pi in range(_plats3.size()):
		var _p: Dictionary = _plats3[_pi]
		if str(_p.get("kind", "")) == "solid" and float(_p.get("y", 0.0)) >= 574.0 \
				and feet.x >= float(_p.get("x", 0.0)) and feet.x <= float(_p.get("x", 0.0)) + float(_p.get("w", 0.0)):
			_block = _p
		if str(_p.get("kind", "")) == "warp" and str(_p.get("subtype", "")) != "stepper" \
				and float(_p.get("y", 0.0)) > 400.0:
			_warp_pi = _pi
	if _warp_pi >= 0 and _warp_live_nodes.has(_warp_pi):
		var _wn: Node = _warp_live_nodes[_warp_pi]
		var _wcx: float = _warp_node_pos(_warp_pi, level).x
		if bool(_wn.get("_appear_hidden")):
			if not _block.is_empty():
				var _bcx: float = float(_block.get("x", 0.0)) + float(_block.get("w", 0.0)) * 0.5
				var _wait_x: float = float(_block.get("x", 0.0)) + 24.0 if _wcx < _bcx else float(_block.get("x", 0.0)) + float(_block.get("w", 0.0)) - 24.0
				if feet.x < _wait_x - 6.0:
					return {"dir": 1.0, "jump": false, "waiting": false}
				if feet.x > _wait_x + 6.0:
					return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		if feet.x < _wcx - 6.0:
			return {"dir": 1.0, "jump": false, "waiting": false}
		if feet.x > _wcx + 6.0:
			return {"dir": -1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	return {"dir": -1.0, "jump": false, "waiting": false}


func _warp_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	if _warp_route.is_empty():
		return {}
	if _elapsed - _warp_wp_since > 20.0:
		return {}
	var plats: Array = level.get("platforms", []) as Array
	# Teleport start: advance past the warp waypoint so the driver
	# steers the post-exit fall to the landing waypoint. The
	# transition is caught here (once per frame); the flag is set
	# by the runtime's _physics_process.
	var tp_now: bool = _warp_runtime_teleporting()
	if tp_now and not _warp_was_teleporting:
		# L039 official ending (fix round, Skeptic F-2): count
		# stepper touches. The final one (slots.size() - 1;
		# 6 of 7 slots on L039) arms the stand-and-drop -- the
		# hero reappears over the collapsing segment and must
		# not run on. A non-stepper touch while armed is the
		# lower warp: the ending is complete, clear the state.
		if _warp_touched_stepper(level, feet):
			_warp_step_touches += 1
			var _sinfo: Dictionary = _warp_stepper_info(level)
			var _nslots: int = (_sinfo.get("slots", []) as Array).size()
			if _nslots > 0 and _warp_step_touches >= _nslots - 1:
				_warp_stand_drop = true
		elif _warp_stand_drop:
			_warp_stand_drop = false
		if _warp_wp < _warp_route.size():
			var w0: Dictionary = _warp_route[_warp_wp]
			if str(w0.get("kind", "")) == "warp":
				_warp_wp += 1
				_warp_wp_since = _elapsed
	_warp_was_teleporting = tp_now
	if tp_now:
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Which solid are we standing on? (Data-rect scan; warps are
	# not solids.) Two passes: first exact containment (the
	# hero's centre inside the span), then the +/-7.5 tolerance
	# (the hero is 15 px wide). The tolerance pass alone reports
	# the LEFT platform at a touching boundary (L039: x=147 is
	# within seg3's [40.5,151.5] but the centre is on seg4), so
	# the waypoint never advances and the driver stalls.
	var stood_pi: int = -1
	if on_floor:
		for pi in range(plats.size()):
			var p: Dictionary = plats[pi]
			if str(p.get("kind", "")) != "solid":
				continue
			var top: float = float(p.get("y", 0.0))
			if absf(top - feet.y) <= 6.0 \
					and feet.x >= float(p.get("x", 0.0)) \
					and feet.x <= float(p.get("x", 0.0)) + float(p.get("w", 0.0)):
				stood_pi = pi
				break
	if on_floor and stood_pi < 0:
		for pi in range(plats.size()):
			var p: Dictionary = plats[pi]
			if str(p.get("kind", "")) != "solid":
				continue
			var top: float = float(p.get("y", 0.0))
			if absf(top - feet.y) <= 6.0 \
					and feet.x >= float(p.get("x", 0.0)) - 7.5 \
					and feet.x <= float(p.get("x", 0.0)) + float(p.get("w", 0.0)) + 7.5:
				stood_pi = pi
				break
	# Advance: standing on the current waypoint solid.
	if on_floor and stood_pi >= 0 and _warp_wp < _warp_route.size():
		var w0b: Dictionary = _warp_route[_warp_wp]
		if str(w0b.get("kind", "")) != "warp" \
				and int(w0b.get("pi", -2)) == stood_pi:
			_warp_wp += 1
			_warp_wp_since = _elapsed
	# L039 official ending (fix round, Skeptic F-2): while the
	# stand-and-drop is armed, this driver owns the hero -- the
	# BFS shortcut (touch once, outrun the collapse) cannot
	# express the collapse drop, so the normal waypoint logic
	# below must not run him on.
	if _warp_stand_drop:
		return _warp_stand_drop_drive(level, feet, on_floor)
	if _warp_wp >= _warp_route.size():
		return {}
	var w: Dictionary = _warp_route[_warp_wp]
	if str(w.get("kind", "")) == "door":
		return {}
	var wpi: int = int(w.get("pi", -1))
	var wpd: Dictionary = plats[wpi]
	var wkind: String = str(w.get("kind", ""))
	var wsub: String = str(w.get("subtype", ""))
	# Warp waypoint: drive into the pad at its LIVE centre
	# (sliders/steppers/roamers move; the BFS position is the
	# entry the route expects, the live centre is where the pad
	# actually is).
	if wkind == "warp":
		var live_c: Vector2 = _warp_node_pos(wpi, level)
		var wrect: Rect2 = w.get("rect", Rect2())
		# Slider wait (fall-entry only): the waypoint targets a
		# slid position below the feet (a drop onto the pad) and
		# the pad has not arrived within 100 px of it yet --
		# stand on the current solid and wait (B second entry:
		# the floor-left warp slides to x>=520 before the hero
		# drops from the mid bar; 100 px from slide_to 608 is
		# x>=529, the design's measured threshold). A walk-in
		# (the pad overlaps the standing band) never waits:
		# walk into the pad's live centre as it slides.
		if wsub == "slider" and on_floor \
				and float(wpd.get("y", 0.0)) > feet.y:
			var want_cx: float = float(wrect.get_center().x)
			if absf(live_c.x - want_cx) > 100.0:
				return {"dir": 0.0, "jump": false, "waiting": true}
		if on_floor:
			# Roamer guard (E): about to drop from a block into
			# a floor warp while the roamer sits over the fall
			# line -- wait for the next hop (<= ~2.75 s).
			if _warp_roamer_blocks(level, wpi, live_c, feet):
				return {"dir": 0.0, "jump": false, "waiting": true}
			# Fall-entry (the pad is below the feet): walk toward
			# the pad's live centre WITHOUT the 8 px stop -- the
			# hero must walk OFF the platform edge to fall onto
			# the pad (L037 second entry: the hero stalls at
			# bar 3's edge x=624, within 8 px of the pad centre
			# 629, and never falls). The airborne branch steers
			# onto the pad once the hero leaves the edge.
			if float(wpd.get("y", 0.0)) > feet.y:
				if feet.x < live_c.x:
					return {"dir": 1.0, "jump": false, "waiting": false}
				if feet.x > live_c.x:
					return {"dir": -1.0, "jump": false, "waiting": false}
				return {"dir": 1.0 if live_c.x >= feet.x else -1.0,
						"jump": false, "waiting": false}
			# Walk-in: walk toward the pad's live centre. A
			# fall-entry walks off the edge nearest the pad and
			# steers in the air (below); a walk-in touches it on
			# the way.
			if feet.x < live_c.x - 8.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if feet.x > live_c.x + 8.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}
		# Airborne: steer toward the pad's live centre (reactive
		# air-steering; the slow fall gravity gives time to
		# correct). Release within 10 px so the hero does not
		# overshoot past the pad.
		if feet.x < live_c.x - 10.0:
			return {"dir": 1.0, "jump": false, "waiting": false}
		if feet.x > live_c.x + 10.0:
			return {"dir": -1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	# Solid waypoint: walk/jump/drop to the BFS entry point.
	# The entry is clamped to the waypoint platform's LIVE span
	# (fix round, 29 Nov 2026, L038 D8-15): the BFS entry comes
	# from the data rect, but the L038 mid bar retracts (live
	# right edge 574, data 624), so the data entry 575.5 sits
	# 1.5 px past the live edge -- and the airborne branch's
	# +/-10 dead zone around it then returns dir 0 while the
	# hero falls at x584.8, past the live edge, to the floor
	# (measured: rollback lands on the bar at 568.6, the fixed
	# run fell to 580.7 on the floor). For a static platform
	# the live span IS the data span, so nothing else changes.
	var _wlive: Rect2 = _live_rect_for(wpi, level)
	var approach_x: float = clampf(float(w.get("entry", 0.0)),
			_wlive.position.x + 8.0,
			_wlive.position.x + _wlive.size.x - 8.0)
	var wtop: float = float(w.get("top", 0.0))
	if not on_floor:
		# Airborne (post-exit fall or a jump/drop): steer toward
		# the approach point.
		if feet.x < approach_x - 10.0:
			return {"dir": 1.0, "jump": false, "waiting": false}
		if feet.x > approach_x + 10.0:
			return {"dir": -1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	# On the ground: mount-jump when the waypoint sits 8-48 px
	# above the feet and is close (L038 block 11 / mid bar 12).
	# Ceiling check (L038): an overhanging solid whose bottom the
	# head would hit within the first 48 px of rise (the max the
	# driver ever needs -- a 48 px mount, a 44 px pad clear) caps
	# the jump (the mid bar ends at x574; jumping from x<577 rises
	# only ~8 px, mount probe 29 Nov 2026). A ceiling whose bottom
	# is only reached at the apex (L039's top mass, bottom y244 =
	# feet.y-96) does NOT block -- the hero has already risen past
	# the obstacle by then. While under a real ceiling, keep
	# walking -- the check clears once the hero is past the
	# overhang's edge, and the jump fires then. Guards the
	# mount-, gap- and stepper-jump.
	var ceiling: bool = false
	for cpi in range(plats.size()):
		if cpi == wpi:
			continue
		var cp: Dictionary = plats[cpi]
		if str(cp.get("kind", "")) != "solid":
			continue
		# The span is the platform's LIVE rect, not its data
		# rect (fix round, 29 Nov 2026, L038 D8-15): the mid
		# bar's data rect is the full 620 span (right edge
		# 624), but the runtime retracts it to 574 once the
		# hero crosses the trigger -- and the mount happens
		# after the retraction finishes. Reading the data
		# rect here blocks the mount forever (the ceiling
		# clears only at x >= 631.5, unreachable from a floor
		# ending at 624). For a static platform the live rect
		# IS the data rect, so nothing else changes.
		var lr: Rect2 = _live_rect_for(cpi, level)
		var cb: float = lr.position.y + lr.size.y
		if cb < feet.y - 87.0 or cb > feet.y - 39.0:
			continue
		if lr.position.y >= feet.y - 39.0:
			continue
		var cl: float = lr.position.x
		var cr: float = cl + lr.size.x
		if feet.x + 7.5 > cl and feet.x - 7.5 < cr:
			ceiling = true
			break
	# Stepper jump-over (L039): a warp pad that is NOT the current
	# or next waypoint, sitting on this floor ahead within jump
	# range, would teleport the hero back if walked into (the
	# stepper re-touch loop: the hero re-touches the stepper at
	# later slots while running the corridor). Jump OVER it -- a
	# 42 px pad is cleared by a 97 px jump, the feet at apex clear
	# the pad's top by ~8 px. Never jump over the next waypoint
	# warp (the hero must touch it when it gets there).
	var wdir: float = 1.0 if approach_x >= feet.x else -1.0
	if not ceiling:
		var next_pi: int = -1
		if _warp_wp + 1 < _warp_route.size():
			next_pi = int((_warp_route[_warp_wp + 1] as Dictionary).get("pi", -1))
		for jpi in range(plats.size()):
			if jpi == wpi or jpi == next_pi:
				continue
			var jp: Dictionary = plats[jpi]
			if str(jp.get("kind", "")) != "warp":
				continue
			# A stepper is a chain warp: the hero must touch it
			# at every slot (L039 official ending, Skeptic F-2,
			# fix round 29 Nov 2026). Jumping over it desyncs
			# the slot sequence and strands the hero on the
			# collapsing corridor -- the shortcut the jump-over
			# served is retired, so the stepper is never jumped.
			if str(jp.get("subtype", "")) == "stepper":
				continue
			var jtop: float = float(jp.get("y", 0.0))
			var jbot: float = jtop + float(jp.get("h", 0.0))
			if jtop >= feet.y or jbot <= feet.y - 39.0:
				continue
			var jc: Vector2 = _warp_node_pos(jpi, level)
			var jdx: float = (jc.x - feet.x) * wdir
			if jdx > 10.0 and jdx <= 80.0:
				return {"dir": wdir, "jump": true, "waiting": false}
	if wtop < feet.y - 6.0 and wtop >= feet.y - _plan_max_rise(level):
		var near_edge: float = float(wpd.get("x", 0.0)) if approach_x >= feet.x \
				else float(wpd.get("x", 0.0)) + float(wpd.get("w", 0.0))
		if absf(near_edge - feet.x) <= 70.0 and not ceiling:
			var mdir: float = 1.0 if approach_x >= feet.x else -1.0
			return {"dir": mdir, "jump": true, "waiting": false}
	# Gap jump: the waypoint is across a gap from this floor --
	# jump when the hero reaches the floor edge.
	if stood_pi >= 0 and stood_pi != wpi:
		var s: Dictionary = plats[stood_pi]
		var s_l: float = float(s.get("x", 0.0))
		var s_r: float = s_l + float(s.get("w", 0.0))
		var edge: float = s_r if approach_x >= feet.x else s_l
		var w_near: float = float(wpd.get("x", 0.0)) if approach_x >= feet.x \
				else float(wpd.get("x", 0.0)) + float(wpd.get("w", 0.0))
		var gap: float = (w_near - edge) if approach_x >= feet.x else (edge - w_near)
		if gap > 0.0 and gap <= 80.0 and absf(wtop - feet.y) <= 48.0 \
				and absf(edge - feet.x) <= 30.0 and not ceiling:
			var gdir: float = 1.0 if approach_x >= feet.x else -1.0
			return {"dir": gdir, "jump": true, "waiting": false}
	# Drop: the waypoint is BELOW on a different platform and the
	# hero stands on another platform (L037: platform 7 at y292,
	# door platform 8 at y436 -- the approach point lies ON the
	# current platform, so walking to it stops the hero on the
	# wrong level, dir 0 within 8 px, and the waypoint never
	# advances). Walk off the current platform's edge on the
	# approach side (no 8 px dead zone) and drop onto the
	# waypoint; the airborne branch steers to the approach point.
	if stood_pi >= 0 and stood_pi != wpi and wtop > feet.y + 6.0:
		# The walk-off direction is LATCHED on this branch's
		# first frame for this (waypoint, stood platform) --
		# re-deriving it per frame from approach_x limit-cycles
		# (Lane T diagnosis, WARP-TRACE-DIAGNOSIS.md): on the
		# L037 arch the hero crosses the entry x1166 mid-walk,
		# the sign flips every frame, and the feet ping-pong
		# 1163.9 <-> 1168.0 forever. The latched direction is
		# the edge on the approach side (entry left of the
		# stood platform's centre -> left edge, dir -1). It is
		# held until the waypoint advances or the hero stands
		# elsewhere (the key changes), or the hero is airborne
		# (this branch does not run then). A dir-0 dead zone
		# is NOT used -- it would park the hero on the
		# platform. The BFS entry itself never changes.
		var drop_key: Array = [_warp_wp, stood_pi]
		if _warp_drop_key != drop_key:
			_warp_drop_key = drop_key
			var s: Dictionary = plats[stood_pi]
			var s_cx: float = float(s.get("x", 0.0)) \
					+ float(s.get("w", 0.0)) * 0.5
			_warp_drop_dir = -1.0 if approach_x < s_cx else 1.0
		return {"dir": _warp_drop_dir, "jump": false, "waiting": false}
	if feet.x < approach_x - 8.0:
		return {"dir": 1.0, "jump": false, "waiting": false}
	if feet.x > approach_x + 8.0:
		return {"dir": -1.0, "jump": false, "waiting": false}
	return {"dir": 0.0, "jump": false, "waiting": false}


# ---------------------------------------------------------------------------
# Game-builder discovery (preferred mode)
# ---------------------------------------------------------------------------

const GAME_SCENES: Array = ["res://scenes/game.tscn", "res://scenes/Game.tscn",
	"res://game.tscn", "res://scenes/main.tscn", "res://main.tscn",
	"res://scenes/level.tscn", "res://scenes/gameplay.tscn"]
const GAME_SCRIPTS: Array = ["res://scripts/level_builder.gd",
	"res://scripts/game.gd", "res://scripts/level.gd",
	"res://scripts/builder.gd", "res://scripts/main.gd",
	"res://scripts/level_data.gd"]
const BUILD_METHODS: Array = ["build_level", "load_level", "setup_level",
	"create_level", "load_level_data", "set_level", "start_level",
	"build", "setup"]


func _find_player(node: Node) -> CharacterBody2D:
	if node is CharacterBody2D:
		return node
	for child in node.get_children():
		var found: CharacterBody2D = _find_player(child)
		if found != null:
			return found
	return null


func _property_names(obj: Object) -> Dictionary:
	var out: Dictionary = {}
	for d in obj.get_property_list():
		out[str(d["name"])] = true
	return out


func _detect_drive(game_node: Node, player: CharacterBody2D) -> String:
	# 1) Input actions.
	var sets: Array = [["move_left", "move_right", "jump"],
		["ui_left", "ui_right", "ui_accept"],
		["left", "right", "jump"]]
	for s in sets:
		var ok: bool = true
		for a in s:
			if not InputMap.has_action(a):
				ok = false
		if ok:
			_action_names = s
			return "actions"
	# 2) Touch/input properties on the player or game node.
	var left_names: Array = ["touch_left", "left_pressed",
		"move_left_pressed", "input_left", "left_held"]
	var right_names: Array = ["touch_right", "right_pressed",
		"move_right_pressed", "input_right", "right_held"]
	var jump_names: Array = ["touch_jump", "jump_pressed", "jump_requested",
		"jump_held", "input_jump"]
	var dir_names: Array = ["move_dir", "input_dir", "move_direction"]
	var nodes: Array = []
	if player != null:
		nodes.append(player)
	if game_node != null:
		nodes.append(game_node)
	_prop_nodes = {}
	for node in nodes:
		var props: Dictionary = _property_names(node)
		for arr: Array in [left_names, right_names, jump_names, dir_names]:
			for nm in arr:
				if props.has(nm) and not _prop_nodes.has(nm):
					_prop_nodes[nm] = node
	var has_left: bool = left_names.any(func(n: String) -> bool:
		return _prop_nodes.has(n))
	var has_right: bool = right_names.any(func(n: String) -> bool:
		return _prop_nodes.has(n))
	var has_jump: bool = jump_names.any(func(n: String) -> bool:
		return _prop_nodes.has(n))
	var has_dir: bool = dir_names.any(func(n: String) -> bool:
		return _prop_nodes.has(n))
	if (has_left and has_right and has_jump) or (has_dir and has_jump):
		return "props"
	return "none"


func _try_game_build(level: Dictionary) -> Dictionary:
	"""Returns {ok, mode, notes}. On success sets _level_root/_player."""
	var notes: Array = []
	# Candidate scenes first.
	for scene_path in GAME_SCENES:
		if not ResourceLoader.exists(scene_path):
			continue
		var packed: PackedScene = load(scene_path) as PackedScene
		if packed == null:
			continue
		var inst: Node = packed.instantiate()
		if inst == null:
			continue
		_level_root = inst
		root.add_child(inst)
		await physics_frame
		await physics_frame
		var built: bool = await _call_build_method(inst, level, notes)
		# Fix cycle 2 (L033 probe B): the scene branch is the live
		# build path (not the RefCounted branch below) — reset the
		# game's spring nodes here too, after the level is built
		# and before its first physics frame, so a fresh build
		# behaves like the first build (stale ferry/rack statics
		# made retries collect live=1 and the glider dock early).
		_reset_game_spring_nodes()
		await physics_frame
		await physics_frame
		var player: CharacterBody2D = _find_player(inst)
		if player != null:
			var drive: String = _detect_drive(inst, player)
			if drive != "none":
				_player = player
				_game_node = inst
				_drive_kind = drive
				_spawn_pos = player.position
				return {"ok": true, "mode": "game",
						"notes": "scene %s build=%s drive=%s" % [
								scene_path, built, drive]}
			notes.append("scene %s: player found but no drivable input"
					% scene_path)
		else:
			notes.append("scene %s: no CharacterBody2D player" % scene_path)
		inst.queue_free()
		_level_root = null
		await physics_frame
		await physics_frame
	# Candidate builder scripts.
	for script_path in GAME_SCRIPTS:
		if not ResourceLoader.exists(script_path):
			continue
		var scr: Script = load(script_path) as Script
		if scr == null:
			continue
		var obj: Variant = scr.new()
		if obj is Node:
			_level_root = obj
			root.add_child(obj)
			await physics_frame
			await physics_frame
			await _call_build_method(obj, level, notes)
			_reset_game_spring_nodes()
			await physics_frame
			await physics_frame
			var player2: CharacterBody2D = _find_player(obj)
			if player2 != null:
				var drive2: String = _detect_drive(obj, player2)
				if drive2 != "none":
					_player = player2
					_game_node = obj
					_drive_kind = drive2
					_spawn_pos = player2.position
					return {"ok": true, "mode": "game",
							"notes": "script %s drive=%s" % [script_path,
									drive2]}
			obj.queue_free()
			_level_root = null
			await physics_frame
			await physics_frame
		elif obj != null and obj.has_method("build_level"):
			var built_node: Variant = obj.call("build_level", level, _tun)
			if built_node is Node:
				_level_root = built_node
				root.add_child(built_node)
				_reset_game_spring_nodes()
				await physics_frame
				await physics_frame
				var player3: CharacterBody2D = _find_player(built_node)
				if player3 != null:
					var drive3: String = _detect_drive(built_node, player3)
					if drive3 != "none":
						_player = player3
						_game_node = built_node
						_drive_kind = drive3
						_spawn_pos = player3.position
						return {"ok": true, "mode": "game",
								"notes": "RefCounted builder %s" % script_path}
				built_node.queue_free()
				_level_root = null
				await physics_frame
				await physics_frame
		notes.append("script %s: no usable build path" % script_path)
	return {"ok": false, "mode": "blocked",
			"notes": "; ".join(notes) if not notes.is_empty()
					else "no game scene/script found under res://"}


func _call_build_method(obj: Node, level: Dictionary,
		notes: Array) -> bool:
	for m in BUILD_METHODS:
		if obj.has_method(m):
			# Try (level, tuning) then (level). Wrong arity logs an
			# error and returns null; we check the tree afterwards.
			obj.call(m, level, _tun)
			notes.append("called %s(level, tuning)" % m)
			return true
	return false


func _teardown_level() -> void:
	_release_drive()
	if _level_root != null and is_instance_valid(_level_root):
		_level_root.queue_free()
	_level_root = null
	_player = null
	_game_node = null
	_plat_nodes = []
	_pillar_nodes = {}
	_drive_kind = "none"
	await physics_frame
	await physics_frame


func _release_drive() -> void:
	for a in _action_names:
		Input.action_release(a)
	_action_names = []
	_prop_nodes = {}


# ---------------------------------------------------------------------------
# Door 9 scale driver
# ---------------------------------------------------------------------------
# Per-level scripted state machines (like _warp_driver) that own
# Door-9 levels end to end. Each state returns {"dir", "jump",
# "waiting"} every frame; the driver returns {} on non-Door-9
# levels (the generic planner runs there). The driver reads the
# LIVE hero size (_hero_pw/_hero_ph) -- a wide/tall hero's route
# (bridging, shrink-jumps, re-jump climbs) is nothing like the
# frozen hero's. waiting=true while growing / waiting / climbing
# so the no-progress counter does not kill a healthy wait or an
# airborne climb. A state that runs > 15 s restarts the route
# (state 0); the 45 s attempt timeout is the outer bound.
func _scale_adv(s: int) -> void:
	_scale_state = s
	_scale_state_since = _elapsed
	_scale_jump_t = -1.0


# Door 9 D9-25: pulse a mid-air re-jump while wide. Fires when the
# hero is airborne, still below the target top (feet.y above it),
# rising slowly or falling (vy > -300 -- near the apex, time for
# another boost), and at least 0.09 s since the last pulse. Each
# pulse resets vy to the frozen jump and adds ~57 px of rise.
func _scale_rejump_pulse(feet: Vector2, target_top_y: float) -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	if _on_floor():
		return false
	if feet.y <= target_top_y + 18.0:
		return false
	if float(_player.velocity.y) <= -300.0:
		return false
	if _elapsed - _scale_jump_t < 0.09:
		return false
	_scale_jump_t = _elapsed
	return true


func _scale_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L041", "L042", "L043", "L044", "L045"]:
		return {}
	if _elapsed - _scale_state_since > 15.0:
		_scale_adv(0)
	var pw: float = _hero_pw()
	var ph: float = _hero_ph()
	match lid:
		"L041":
			return _scale_l041(feet, on_floor, pw, ph)
		"L042":
			return _scale_l042(feet, on_floor, pw, ph)
		"L043":
			return _scale_l043(feet, on_floor, pw, ph)
		"L044":
			return _scale_l044(feet, on_floor, pw, ph)
		"L045":
			return _scale_l045(feet, on_floor, pw, ph)
	return {}


# L041 (D9-20): walk left to the corridor pad, grow tall, walk
# right, jump-shrink into the shaft, walk right growing fast on
# the big-room pad, jump-shrink before the top-right teeth, walk
# to the door at normal size.
func _scale_l041(feet: Vector2, on_floor: bool, pw: float,
		ph: float) -> Dictionary:
	match _scale_state:
		0:  # Walk left to the corridor pad (x60-84).
			if feet.x <= 80.0:
				_scale_adv(1)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": -1.0, "jump": false, "waiting": false}
		1:  # Walk right at once -- growth continues while walking
			# (target-size, D9-14(b)). Growing IN PLACE to the cap
			# kills him: at cap h136 the head (256) is inside the
			# down-spikes band (244-258) the moment his right edge
			# touches x192. Walking, he reaches the teeth exit
			# (x388) at ph~110 (head 282, 24 px clear) and the
			# shaft jump (x480) at ph~127.
			if feet.x >= 480.0:
				_scale_adv(2)
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		2:  # Shrink-jump into the shaft; walk right until on the
			# big-room floor (feet 534) at normal size.
			if _scale_jump_t < 0.0:
				_scale_jump_t = _elapsed
				return {"dir": 1.0, "jump": true, "waiting": false}
			if on_floor and feet.y >= 530.0 and ph <= 41.0:
				_scale_adv(3)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		3:  # Walk right, growing fast on the big-room pad
			# (rate 3.0, uncapped); jump-shrink before the teeth.
			if ph >= 330.0 or feet.x >= 1080.0:
				_scale_adv(4)
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		4:  # Shrink-jump; land normal, then walk to the door.
			if _scale_jump_t < 0.0:
				_scale_jump_t = _elapsed
				return {"dir": 1.0, "jump": true, "waiting": false}
			if on_floor and ph <= 41.0:
				_scale_adv(5)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		5:  # Walk right to the door at normal size.
			return {"dir": 1.0, "jump": false, "waiting": false}
	return {}


# L042: walk right to the right pad, grow uniform, walk left,
# jump-shrink, walk right (re-growing over the right pad),
# jump-shrink before the door, walk to the door at normal size.
func _scale_l042(feet: Vector2, on_floor: bool, pw: float,
		ph: float) -> Dictionary:
	match _scale_state:
		0:  # Walk right to the right pad (x924-948).
			if feet.x >= 930.0:
				_scale_adv(1)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:  # Grow uniform in place (stop at ph 380 -- the head
			# must stay below the down-teeth at y100-114).
			if ph >= 380.0:
				_scale_adv(2)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:  # Walk left; jump-shrink before the head reaches the
			# teeth (ph 514 at x829 -- jump at x860, ph ~475).
			if feet.x <= 860.0:
				_scale_adv(3)
				return {"dir": -1.0, "jump": true, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		3:  # Shrink-jump; land normal, then walk right.
			if _scale_jump_t < 0.0:
				_scale_jump_t = _elapsed
				return {"dir": -1.0, "jump": true, "waiting": false}
			if on_floor and ph <= 41.0:
				_scale_adv(4)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": true}
		4:  # Walk right to the door at normal size (the official
			# att14 return: f1574-1603, zero growth over the
			# right pad -- D9-32 latch, the pad is already used).
			# No second growth: a wide body hits the upper wall
			# (x1152) and gets shoved back into the teeth.
			return {"dir": 1.0, "jump": false, "waiting": false}
	return {}


# L043 (D9-25/D9-30/D9-31): climb the left staircase from the
# spawn ledge (ledge 294 -> p4 248 -> p5 196 -> p6 152, each a
# 44-52 px frozen jump, then fall right to the bottom floor),
# walk left to the pad, grow wide, walk right under blk1, floor
# jump (wide, so no shrink, D9-30) + chained re-jumps up the
# floating-block stems to the door ledge, walking-shrink on the
# ledge (D9-31), walk to the door at normal size. The staircase
# is forced: p4 blocks walking right on the ledge at x236, p5
# blocks walking on p4 past x282, p6 blocks walking on p5 past
# x330. Takeoffs are placed so the body clears each step's face
# at the jump apex (discrete rise ~57 px): ledge->p4 at x195,
# p4->p5 at x<=244 (walk back if he landed past it), p5->p6 at
# x<=298.
func _scale_l043(feet: Vector2, on_floor: bool, pw: float,
		ph: float) -> Dictionary:
	match _scale_state:
		0:  # Ledge (feet 294) -> p4 (top 248, rise 46).
			if on_floor and feet.y < 280.0:
				_scale_adv(1)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if feet.x >= 195.0:
				return {"dir": 1.0, "jump": true, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:  # p4 (feet 248) -> p5 (top 196, rise 52, at the
			# frozen-jump limit: take off at x<=244 or the body
			# bonks p5's face at x290). Walk back if past it.
			# The jump fires ONLY on p4 (on_floor): an un-gated
			# jump fires from the ledge after falling off p4
			# and loops ledge -> p4 -> ledge forever.
			if on_floor and feet.y < 230.0:
				_scale_adv(2)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y > 260.0:
				# Fell back to the spawn ledge (feet 294) --
				# state 0 walks right and jumps back onto p4.
				_scale_adv(0)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.x > 244.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			if on_floor:
				return {"dir": 1.0, "jump": true, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": true}
		2:  # p5 (feet 196) -> p6 (top 152, rise 44). Take off
			# at x<=298 or the body bonks p6's face at x338.
			# Jump only on p5 (on_floor); a fall to p4 (feet
			# 248) goes back to state 1.
			if on_floor and feet.y < 180.0:
				_scale_adv(3)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y > 210.0:
				_scale_adv(1)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.x > 298.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			if on_floor:
				return {"dir": 1.0, "jump": true, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": true}
		3:  # p6 (feet 152): walk right off its edge (x384) and
			# fall to the bottom floor / panel (feet 534).
			if feet.y >= 530.0:
				_scale_adv(4)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		4:  # Walk left to the scale pad (x56-78).
			if feet.x <= 75.0:
				_scale_adv(5)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": -1.0, "jump": false, "waiting": false}
		5:  # Grow wide in place (anchor left; cap w242).
			if pw >= 235.0:
				_scale_adv(6)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		6:  # Walk right to x~650 -- LEFT of blk1 (x816-861),
			# under the pillar (D9-34: its bottom is y384, the
			# hero walks under it at feet 534). The wide body
			# bridges the panel gap either way. Do NOT walk to
			# x838 (under blk1): rising there bonks blk1, and
			# drifting right into the x1006-1248 slot wedges
			# the 242 px body exactly (blk2 face / right wall).
			if feet.x >= 650.0:
				_scale_adv(7)
				return {"dir": 0.0, "jump": true, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		7:  # Climb in two phases (no shrink -- wide, D9-30).
			# Phase A (rise): pulse re-jumps vertically (dir 0)
			# at x~650 -- a clear corridor (left of blk1
			# x816-861 and blk2 x960-1005) -- until feet <= 200
			# (body above blk2's top 246). Phase B (traverse):
			# keep pulsing while drifting right (dir 1) onto
			# the door ledge; stop pulsing once over the ledge
			# (x >= 1056) to descend onto it (feet 150).
			# Landing on the ledge advances; landing back on
			# the panel retries the jump from there.
			if on_floor and feet.y <= 160.0:
				_scale_adv(8)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and _scale_jump_t < 0.0:
				_scale_jump_t = _elapsed
				return {"dir": 0.0, "jump": true, "waiting": true}
			if on_floor:
				# Landed back on the panel -- retry from here
				# (the jump re-arms below).
				_scale_jump_t = -1.0
				return {"dir": 0.0, "jump": false, "waiting": true}
			if feet.y > 200.0:
				# Phase A: rise vertically (dir 0). The pulse
				# target 182 fires while feet.y > 200.
				if _scale_rejump_pulse(feet, 182.0):
					return {"dir": 0.0, "jump": true, "waiting": true}
				return {"dir": 0.0, "jump": false, "waiting": true}
			# Phase B: traverse right at height.
			if feet.x >= 1056.0:
				# Over the ledge -- stop pulsing, descend.
				return {"dir": 1.0, "jump": false, "waiting": true}
			if _scale_rejump_pulse(feet, 182.0):
				return {"dir": 1.0, "jump": true, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": true}
		8:  # On the ledge: walk right; the walking-shrink
			# (D9-31) fires once his centre is over the ledge.
			if ph <= 41.0 and pw <= 17.0:
				_scale_adv(9)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		9:  # Walk right to the door at normal size.
			return {"dir": 1.0, "jump": false, "waiting": false}
	return {}


# L044 (D9-28/D9-30): walk left into the zone, grow wide to
# pw >= 250, hop the floating-block staircase (spawn block 532
# -> blk1 484 -> blk2 438 -> blk3 base 388, each a 46-50 px
# frozen jump -- the wide body bridges the 98 px gaps, so the
# landings work), then jump + chained re-jumps drifting left
# across the open section onto the corridor bar, walk left
# (walking-shrink once his centre is over the bar, D9-28b
# revised to centre-over), walk left to the door at normal size.
# The 250 threshold (not 560): the blk2 -> blk3-base jump only
# fits while pw <= ~570 (the bar bottom 388 + base face 1152
# leave a 9 px window at the cap 584), so the climb starts
# early and reaches the base at pw ~430-490. Takeoffs are
# pw-aware (body's right edge touches the next block's left
# face) with a 3 px margin against the exact-boundary stall.
# The old fly-up is impossible: the bar is a solid ceiling and
# a straight-up jump bonks its underside at feet 427. The
# flight's re-jump target (362) keeps feet in 323-380: head
# clear of the top mass (bottom 280) and body clear of the
# blk3 base top (388) while still over it. Takeoffs are placed
# so the body clears each block's face at the jump apex.
func _scale_l044(feet: Vector2, on_floor: bool, pw: float,
		ph: float) -> Dictionary:
	match _scale_state:
		0:  # Walk left into the scale zone (x580-622).
			if feet.x <= 610.0:
				_scale_adv(1)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		1:  # Walk left to clear floor (x400 -- his wide body
			# must not grow into the spawn block at x720), then
			# stand and grow to pw >= 250. The climb starts
			# EARLY (not at the cap): the blk2 -> blk3-base
			# jump only fits while pw <= ~570 (the bar bottom
			# 388 and the base face 1152 leave a 9 px window
			# at the cap 584 -- impossible). Growing to 250
			# then climbing puts him at pw ~430-490 at the
			# base jump, inside the window.
			if feet.x > 410.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			if pw >= 250.0:
				_scale_adv(2)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:  # Hop onto the spawn block (top 532, rise 48).
			# Take off when the body's right edge touches the
			# spawn block's left face (x720) -- the takeoff
			# is pw-aware (x720 - pw/2), so it works at any
			# width from 250 to the cap.
			if on_floor and feet.y <= 540.0:
				_scale_adv(3)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor:
				if feet.x >= 720.0 - pw * 0.5 - 3.0:  # -3 px: exact-boundary stall
					return {"dir": 1.0, "jump": true, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			# Airborne: drift right toward the block.
			return {"dir": 1.0, "jump": false, "waiting": true}
		3:  # On the spawn block (feet 532) -> blk1 (top 484,
			# rise 48). Take off when the body's right edge
			# touches blk1's left face (x864).
			if on_floor and feet.y <= 492.0:
				_scale_adv(4)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 570.0:
				_scale_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor:
				if feet.x >= 864.0 - pw * 0.5 - 3.0:  # -3 px: exact-boundary stall
					return {"dir": 1.0, "jump": true, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		4:  # On blk1 (feet 484) -> blk2 (top 438, rise 46).
			# Take off when the body's right edge touches
			# blk2's left face (x1008).
			if on_floor and feet.y <= 446.0:
				_scale_adv(5)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 570.0:
				_scale_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 500.0:
				# Fell back to the spawn block -- S3 sorts it out.
				_scale_adv(3)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor:
				if feet.x >= 1008.0 - pw * 0.5 - 3.0:  # -3 px: exact-boundary stall
					return {"dir": 1.0, "jump": true, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		5:  # On blk2 (feet 438) -> blk3 base (top 388, rise
			# 50 -- the stem at 372 is 66 px up, NOT jumpable).
			# Take off when the body's right edge touches the
			# base's left face (x1152), 5 px margin. The bar
			# clearance needs the left edge >= 622 at the apex,
			# which holds while pw <= ~570 (see state 1).
			if on_floor and feet.y <= 396.0:
				_scale_adv(6)
				return {"dir": -1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 570.0:
				_scale_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 470.0:
				# Fell back to blk1 / the spawn block -- S3
				# sorts out which block he is on.
				_scale_adv(3)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor:
				if feet.x >= 1152.0 - pw * 0.5 - 5.0:
					return {"dir": 1.0, "jump": true, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		6:  # On the blk3 base (feet 388): jump + chained
			# re-jumps drifting left across the open section
			# to the bar (top 340). No shrink -- wide, D9-30.
			if on_floor and feet.y <= 350.0:
				_scale_adv(7)
				return {"dir": -1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 570.0:
				# Fell to the floor -- restart the block climb.
				_scale_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor:
				# On the blk3 base: jump left (again after a
				# bonk-landing back on the base).
				return {"dir": -1.0, "jump": true, "waiting": true}
			# Airborne: drift left; pulse re-jumps (target 362
			# keeps feet in 323-380) until over the bar
			# (x<=600), then descend onto it.
			if feet.x <= 600.0:
				return {"dir": -1.0, "jump": false, "waiting": true}
			if _scale_rejump_pulse(feet, 362.0):
				return {"dir": -1.0, "jump": true, "waiting": true}
			return {"dir": -1.0, "jump": false, "waiting": true}
		7:  # On the bar: walk left; the walking-shrink (D9-28b)
			# fires once his centre is over the bar.
			if ph <= 41.0 and pw <= 17.0:
				_scale_adv(8)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": true}
		8:  # Walk left to the door at normal size.
			return {"dir": -1.0, "jump": false, "waiting": false}
	return {}


# L045 (D9-21/D9-24/D9-29): walk left to the shrink pad, shrink
# tiny, walk right and fall through the shaft gap, walk right to
# the lower growth zone, grow wide, jump-shrink to normal in
# place (the official f7640-7650, w99->21), walk right at normal
# size to the launch point and launch twice through the hole
# onto the upper floor (the launch stays armed after the shrink:
# the launch velocity persists, D9-24), walk to the door.
func _scale_l045(feet: Vector2, on_floor: bool, pw: float,
		ph: float) -> Dictionary:
	match _scale_state:
		0:  # Walk left to the shrink pad (x392-424).
			if feet.x <= 415.0:
				_scale_adv(1)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": -1.0, "jump": false, "waiting": false}
		1:  # Shrink tiny in place (cap h14; the pad shrinks
			# him at -36 px/s).
			if ph <= 15.0:
				_scale_adv(2)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:  # Walk right and fall through the shaft gap
			# (x556-576) to the lower floor (feet 528).
			if feet.y >= 526.0:
				_scale_adv(3)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		3:  # Walk right to the lower growth zone (x640-682),
			# then stand and grow wide (pw >= 200 -- the launch
			# shrink needs ph > 41, D9-30).
			if feet.x < 660.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if pw >= 200.0:
				_scale_adv(4)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		4:  # Jump-shrink in place (the official f7640-7650:
			# he jumps wide at cx334 and shrinks w99->21
			# mid-jump, then walks right at NORMAL size to the
			# launch point -- a 264-wide body cannot pass the
			# p6 block at x816 to reach launch_x [718,766]).
			# The launch stays armed: the shrink clears the
			# mode but not the launch velocity (D9-24), and the
			# D9-32 latch keeps the zone used, not re-triggered.
			if on_floor and ph <= 41.0 and pw <= 17.0:
				_scale_adv(5)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and _scale_jump_t < 0.0:
				_scale_jump_t = _elapsed
				return {"dir": 0.0, "jump": true, "waiting": true}
			if on_floor:
				_scale_jump_t = -1.0
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 0.0, "jump": false, "waiting": true}
		5:  # Walk right to the launch point (x718-766) at
			# normal size.
			if feet.x >= 735.0:
				_scale_adv(6)
				return {"dir": 0.0, "jump": true, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		6:  # Launch 1 -- dir 0, so he lands over the hole and
			# falls back to the lower floor (like att2's f7691
			# jump: apex feet 165, lands cx379.5 over the hole,
			# falls back through it).
			if _scale_jump_t < 0.0:
				_scale_jump_t = _elapsed
				return {"dir": 0.0, "jump": true, "waiting": true}
			if on_floor and feet.y >= 526.0:
				_scale_adv(7)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y <= 395.0 and ph <= 41.0 \
					and pw <= 17.0:
				# Landed on the upper floor normal (did not
				# fall back) -- walk to the door.
				_scale_adv(8)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		7:  # Second launch, drifting right onto the upper floor
			# right of the hole (like att2's f7745+ jump).
			if feet.x >= 735.0:
				if _scale_jump_t < 0.0:
					_scale_jump_t = _elapsed
					return {"dir": 1.0, "jump": true, "waiting": true}
				if on_floor and feet.y <= 395.0:
					_scale_adv(8)
					return {"dir": -1.0, "jump": false, "waiting": false}
				if on_floor and feet.y >= 526.0:
					# Fell back again -- retry the second launch.
					_scale_jump_t = -1.0
					return {"dir": 1.0, "jump": false, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		8:  # Walk toward the door (839,386) at normal size.
			if feet.x < 830.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if feet.x > 850.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}
	return {}


# ---------------------------------------------------------------------------
# Driving + observation
# ---------------------------------------------------------------------------

func _set_drive(dir: float, jump: bool) -> void:
	if _drive_kind == "harness":
		# Door 7: a jump decided from a rideable spring (ferry /
		# glider) is a spring launch, not a frozen jump — the
		# spring driver sets _spring_launch_pending for it.
		if jump and not _spring_launch_pending.is_empty() \
				and _player != null and _player is HarnessPlayer:
			var hp: HarnessPlayer = _player as HarnessPlayer
			hp.spring_launch_v = float(_spring_launch_pending.get("v", 1067.0))
			hp.spring_launch_rise = float(_spring_launch_pending.get("rise", 0.0))
			hp.spring_just = true
			_spring_launch_pending = {}
			_player.input_dir = dir
			return
		if _player != null and is_instance_valid(_player):
			_player.input_dir = dir
			_player.jump_held = jump
			if jump:
				_player.jump_just = true
	elif _drive_kind == "actions":
		if _action_names.size() == 3:
			_set_action(_action_names[0], dir < 0.0)
			_set_action(_action_names[1], dir > 0.0)
			_set_action(_action_names[2], jump)
	elif _drive_kind == "props":
		_set_prop(["touch_left", "left_pressed", "move_left_pressed",
				"input_left", "left_held"], dir < 0.0)
		_set_prop(["touch_right", "right_pressed", "move_right_pressed",
				"input_right", "right_held"], dir > 0.0)
		_set_prop(["touch_jump", "jump_pressed", "jump_requested",
				"jump_held", "input_jump"], jump)
		_set_prop(["move_dir", "input_dir", "move_direction"], dir)


func _set_action(action: String, pressed: bool) -> void:
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _set_prop(names: Array, value: Variant) -> void:
	for nm in names:
		if _prop_nodes.has(nm):
			var node: Object = _prop_nodes[nm]
			if is_instance_valid(node):
				node.set(nm, value)
			return


# Door 12 D12 (01 Dec 2026): the hero's vertical velocity, for
# the flap controller (flap only while falling, vy >= 0). Both the
# real TTPlayer and the HarnessPlayer are CharacterBody2D, so
# .velocity exists in both modes; Object.get() returns null when
# the property is absent, so this is safe for every drive kind.
func _vy() -> float:
	if _player != null and is_instance_valid(_player):
		var v: Variant = _player.get("velocity")
		if v != null:
			return float((v as Vector2).y)
	return 0.0


func _feet_pos() -> Vector2:
	if _player == null or not is_instance_valid(_player):
		return Vector2.ZERO
	# Door 9: the feet are the centre + LIVE half-height (a scaled
	# hero's centre moves as he resizes; the feet stay planted).
	return _player.global_position \
			+ Vector2(0.0, _hero_ph() / 2.0)


func _player_rect() -> Rect2:
	var feet: Vector2 = _feet_pos()
	# Door 9: the LIVE size (a wide/tall hero's rect is his real
	# collision rect; the frozen 15x39 would miss teeth hits and
	# door touches).
	return Rect2(feet.x - _hero_pw() / 2.0,
			feet.y - _hero_ph(),
			_hero_pw(), _hero_ph())


# Door 9: live hero size. HarnessPlayer and the real TTPlayer both
# carry pw/ph (15x39 normal); any other player falls back to the
# tuning size. Object.get() returns null when the property is
# absent, so this is safe for every drive kind.
func _hero_pw() -> float:
	if _player != null and is_instance_valid(_player):
		var v: Variant = _player.get("pw")
		if v != null:
			return float(v)
	return float(_player_cfg["width"])


func _hero_ph() -> float:
	if _player != null and is_instance_valid(_player):
		var v: Variant = _player.get("ph")
		if v != null:
			return float(v)
	return float(_player_cfg["height"])


func _hero_is_normal() -> bool:
	if _player != null and is_instance_valid(_player) \
			and _player.has_method("scale_is_normal"):
		return bool(_player.call("scale_is_normal"))
	return true


func _door_adv(s: int) -> void:
	_door_state = s
	_door_state_since = _elapsed


# Door 10: the runtime's live door state in game mode (the public
# vars level_runtime.gd exposes for drivers/probes). {} in harness
# mode or when no runtime node carries door state (the driver then
# returns {} and the generic planner runs -- harness D10 is
# record-only). The runtime is found by _collect_door_runtime
# (the game node is the scene root; the runtime is a child of it,
# so _game_node itself does NOT carry the flags).
func _door_live() -> Dictionary:
	var rt: Object = _door_runtime
	if rt == null or not is_instance_valid(rt):
		if _game_node != null and is_instance_valid(_game_node) \
				and _game_node.get("door_state") != null:
			rt = _game_node
		else:
			return {}
	return {
		"state": str(rt.get("door_state")),
		"cx": float(rt.get("door_cx")),
		"cy": float(rt.get("door_cy")),
		"active": bool(rt.get("door_active")),
		"win": bool(rt.get("door_win_allowed")),
		"train_count": int(rt.get("train_count")),
		"train_top": float(rt.get("train_sink_top")),
	}


# Door 10: collect the TTRuntime node for this attempt (same scan
# pattern as _collect_warp_nodes: scan the built level tree for a
# node carrying a `door_state` property). Harness mode has no
# runtime, so _door_runtime stays null and the driver returns {}.
func _collect_door_runtime() -> void:
	_door_runtime = null
	if _drive_kind == "harness":
		return
	if _level_root == null:
		return
	var stack: Array = [_level_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		if _door_runtime == null and n.get("door_state") != null:
			_door_runtime = n
			break
		for c in n.get_children():
			stack.append(c)


# Door 11 (30 Nov 2026): collect the live TTHazard nodes for this
# attempt, in data order (level_builder adds them as children of
# the runtime in level order, before the player; filtering by the
# live_state() method keeps their relative order). Harness mode
# has no runtime, so _saw_nodes stays empty and the driver returns
# {} (record-only). Call after _collect_door_runtime (it reuses
# _door_runtime when available).
func _collect_saw_nodes() -> void:
	_saw_nodes = []
	if _drive_kind == "harness":
		return
	var rt: Object = _door_runtime
	if rt == null or not is_instance_valid(rt):
		if _level_root == null:
			return
		var stack: Array = [_level_root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n == null:
				continue
			if n.get("door_state") != null:
				rt = n
				break
			for c in n.get_children():
				stack.append(c)
	if rt == null or not is_instance_valid(rt):
		return
	for c in (rt as Node).get_children():
		if c != null and c.has_method("live_state"):
			_saw_nodes.append(c)


# Door 11 (30 Nov 2026): the live saw states for this attempt, one
# dict per hazard in data order ({} for a missing/invalid node).
# Each dict carries centre / centres / radius / seq_state / seq_t /
# crossing_t / e2_state / e2_state_t / visible / retracted / popped
# / elapsed (see hazard_node.gd live_state()).
func _saw_live() -> Array:
	var out: Array = []
	for n in _saw_nodes:
		if n != null and is_instance_valid(n) and n.has_method("live_state"):
			out.append(n.call("live_state"))
		else:
			out.append({})
	return out


# Door 11 (30 Nov 2026): the saw driver owns Door-11 levels (the
# triggered saw timelines). It returns {} when the level is not a
# Door-11 level or no live saw state is available (harness mode).
# The drivers below own their level completely: they read the
# runtime's live saw state and the hero's feet, and return {"dir",
# "jump", "waiting"} like the door driver. Jump windows are narrow
# (a held jump bunny-hops on landing), so each jump condition is
# false again after the takeoff (gated on on_floor).
func _saw_d11_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L051", "L052", "L053", "L054", "L055"]:
		return {}
	if _saw_nodes.is_empty():
		return {}
	var live: Array = _saw_live()
	match lid:
		"L051":
			return _saw_l051(feet, on_floor, live)
		"L052":
			return _saw_l052(feet, on_floor, live)
		"L053":
			return _saw_l053(feet, on_floor, live)
		"L054":
			return _saw_l054(feet, on_floor, live)
		"L055":
			return _saw_l055(feet, on_floor, live)
	return {}


func _saw_adv(s: int) -> void:
	_saw_state = s
	_saw_state_since = _elapsed


# L051 (A): trigger the growth once, wait out the roll+shrink, then
# run right and jump the small r24 saw. The roll always goes RIGHT
# (to_x 1100), away from the hero approaching from the left, so the
# hero only has to stop walking while it rolls (walking into the
# rolling disc's trailing edge kills). After the sequence the saw
# resumes patrolling from 1100 moving left; the hero jumps it as it
# comes toward him.
func _saw_l051(feet: Vector2, on_floor: bool, live: Array) -> Dictionary:
	if live.is_empty():
		return {}
	var st: Dictionary = live[0]
	var seq: String = str(st.get("seq_state", "patrol"))
	match _saw_state:
		0:
			# Walk right until the growth triggers.
			if seq != "patrol":
				_saw_adv(1)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:
			# Wait (stand still) until the roll+shrink completes.
			if seq == "done":
				_saw_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 0.0, "jump": false, "waiting": true}
		_:
			# Run right; jump the small saw when it is close ahead.
			# The saw is r24 (seq done) patrolling left toward the
			# hero; jump when its centre is 45-95 px ahead.
			var c: Vector2 = st.get("centre", Vector2.ZERO)
			var dx: float = c.x - feet.x
			if on_floor and dx > 45.0 and dx < 95.0:
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}


# L052 (B): trigger the growth once, RETREAT left immediately (the
# r136 disc reaches 110 px at t~1.27 s), wait out the roll+shrink
# at the far left, then run right and jump the small r24 saw (now
# at the left end, patrolling right toward the door).
func _saw_l052(feet: Vector2, on_floor: bool, live: Array) -> Dictionary:
	if live.is_empty():
		return {}
	var st: Dictionary = live[0]
	var seq: String = str(st.get("seq_state", "patrol"))
	match _saw_state:
		0:
			if seq != "patrol":
				_saw_adv(1)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:
			# Retreat left to the far end of the bar (x~160) and
			# wait until the roll+shrink completes.
			if seq == "done":
				_saw_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": true}
			if feet.x > 165.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		_:
			var c: Vector2 = st.get("centre", Vector2.ZERO)
			var dx: float = c.x - feet.x
			if on_floor and dx > 45.0 and dx < 95.0:
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}


# L053 (C): late takeoff (cx>=150) for the ledge->bar jump, walk
# right to trigger the crossing (hero cx>=480.5), jump the small
# r25 disc when it is close, then run right past x858 before the
# disc grows to r204 -- the grow is hero-triggered (fix round 2,
# M1: it fires when the hero reaches cx>=800, and he outruns it
# by walking right), jump the bar->right-mass gap and walk to the
# door.
func _saw_l053(feet: Vector2, on_floor: bool, live: Array) -> Dictionary:
	if live.is_empty():
		return {}
	var st: Dictionary = live[0]
	var cross_t: float = float(st.get("crossing_t", -1.0))
	match _saw_state:
		0:
			# Walk right on the ledge; jump (late) at cx>=150.
			if feet.x >= 150.0 and on_floor:
				_saw_adv(1)
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:
			# On the bar: walk right toward the disc. The crossing
			# triggers at cx>=480.5 (live crossing_t >= 0). STOP
			# at once -- the disc rolls LEFT toward the hero at
			# 110 px/s while shrinking, so walking on drives him
			# into it (fix round 1: the hero died at x571.8
			# walking into the rolling disc).
			if cross_t >= 0.0:
				_saw_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		2:
			# Standing still at cx~480. The disc shrinks to r25
			# by cross_t=0.47 and rolls left toward the hero
			# (dx = disc_cx - feet.x falls at 110 px/s). Jump
			# when it is small and 60-100 px ahead: takeoff at
			# dx~100 lands ~97 px right, past the 50 px disc,
			# while the disc keeps rolling left away from him.
			var c: Vector2 = st.get("centre", Vector2.ZERO)
			var dx: float = c.x - feet.x
			if on_floor and cross_t >= 0.47 and dx > 60.0 and dx < 100.0:
				_saw_adv(3)
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		3:
			# Past the disc: run right (do NOT stop) to clear
			# x858 -- the r204 grow fires when the hero reaches
			# cx>=800 (fix round 2, M1: hero-triggered), and he
			# outruns it by walking right -- then jump the
			# bar->right-mass gap (bar ends 1054, mass starts
			# 1104) and walk to the door.
			if feet.x >= 1050.0 and feet.x < 1104.0 and on_floor:
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		_:
			# Fallback (unreachable in the designed flow): walk right.
			return {"dir": 1.0, "jump": false, "waiting": false}


# L054 (D): drop the left gap in the snap window, walk the
# under-passage right, climb the RIGHT shaft bottom->middle, walk
# the middle corridor left, climb the LEFT shaft middle->top, walk
# the top corridor right, drop the slot to the floor, walk to the
# door. The snap phase is the shared clock (elapsed % 5.2); the
# drop window is p in [1.97, 2.09) (fix round 1 -- the [1.88, 2.22)
# window was wrong: the hero enters the lower disc's lethal zone
# (feet 424-535) at drop+0.63 s, and the lower switch at 2.5-2.6
# is double-disc, so the drop must start at p>=1.97; and he exits
# the upper disc's zone at drop+0.38 s, before the upper switch
# at 2.5, so the drop must start at p<2.13. The 0.03 s walk-off
# from the edge puts the effective drop at [2.00, 2.12), inside
# the safe [1.97, 2.13).)
func _saw_l054(feet: Vector2, on_floor: bool, live: Array) -> Dictionary:
	if live.size() < 3:
		return {}
	var up: Dictionary = live[0]
	var elapsed: float = float(up.get("elapsed", 0.0))
	var phase: float = fposmod(elapsed, 5.2)
	match _saw_state:
		0:
			# Walk right to the gap edge (x~185) and wait for the
			# snap window.
			if feet.x >= 185.0:
				if phase >= 1.97 and phase < 2.09:
					_saw_adv(1)
					return {"dir": 1.0, "jump": false, "waiting": false}
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:
			# Walk off the edge; once airborne, NO horizontal
			# input (fall straight down hugging the left wall).
			# On landing on the floor (feet>=578), advance to
			# the under-passage walk (fix round 1: state 1 never
			# advanced, so the hero walked right forever and
			# wedged against bar 2 at x760).
			if not on_floor:
				return {"dir": 0.0, "jump": false, "waiting": false}
			if feet.y >= 578.0:
				_saw_adv(2)
			return {"dir": 1.0, "jump": false, "waiting": false}
		2:
			# On the floor (the gap saws retract on feet>=578):
			# walk right under the passage to the right shaft.
			if feet.y >= 578.0 and on_floor:
				if feet.x >= 740.0:
					_saw_adv(3)
					return {"dir": 0.0, "jump": false, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			# Still falling: no input.
			return {"dir": 0.0, "jump": false, "waiting": false}
		3:
			# Climb the RIGHT shaft rung-to-rung (rung tops
			# 532/486/438/388) to the middle corridor (y390).
			return _saw_climb_rungs(feet, on_floor,
					[532.0, 486.0, 438.0, 388.0], 744.0, 4)
		4:
			# Walk the middle corridor left to the left shaft.
			if feet.x <= 362.0:
				_saw_adv(5)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": -1.0, "jump": false, "waiting": false}
		5:
			# Climb the LEFT shaft rung-to-rung (rung tops
			# 340/292/244/196) to the top corridor (y196).
			return _saw_climb_rungs(feet, on_floor,
					[340.0, 292.0, 244.0, 196.0], 360.0, 6)
		6:
			# Walk the top corridor right to the drop slot; drop
			# through it (no horizontal input once airborne --
			# the drop saw pops behind the hero). Fix round 1:
			# advancing at x>=812 strands the hero balanced on
			# the middle block's edge (feet 196, floor=true on a
			# 3 px sliver) -- state 7 then returns dir=0 and he
			# never drops. Advance only once airborne (falling
			# through the slot) or landed on the bottom floor.
			if not on_floor:
				_saw_adv(7)
				return {"dir": 0.0, "jump": false, "waiting": false}
			if feet.y >= 578.0:
				_saw_adv(7)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		_:
			# On the floor: walk right to the door.
			if feet.y >= 578.0 and on_floor:
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}


# Door 11 (30 Nov 2026): rung-climb helper for L054. The rungs are
# vertically aligned (same x-range); each jump rises 57 px, one
# rung up (46-50 px spacing), so the hero jumps straight up
# repeatedly. `rungs` are the rung-top y values bottom->top;
# `shaft_cx` is the rung centre-x; `next_state` is the stage to
# advance to when the top rung is reached. The hero first walks to
# the shaft centre, then jumps when standing on a rung (or the
# floor below the bottom rung). Returns {"dir", "jump", "waiting"}.
func _saw_climb_rungs(feet: Vector2, on_floor: bool, rungs: Array,
		shaft_cx: float, next_state: int) -> Dictionary:
	var top_y: float = float(rungs[rungs.size() - 1])
	# At the top rung: advance to the next stage.
	if on_floor and absf(feet.y - top_y) <= 3.0:
		_saw_adv(next_state)
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Walk to the shaft centre first.
	if absf(feet.x - shaft_cx) > 6.0:
		return {"dir": 1.0 if feet.x < shaft_cx else -1.0,
				"jump": false, "waiting": false}
	# On a rung (or the floor below the bottom rung): jump straight
	# up to the next rung.
	if on_floor:
		return {"dir": 0.0, "jump": true, "waiting": false}
	return {"dir": 0.0, "jump": false, "waiting": false}


# L055 (E): wait BACK from the block edge (x~240) for E1's
# RETURN leg (moving left), run to the edge and jump on, ride
# right and back left, drop reactively onto E2's bottom leg, ride
# right, jump to the door ledge. Fix round 1: the first-pass
# boarding was unworkable -- standing at the edge (x278) when E1
# appears at cx320 kills the hero (the r48 disc's left edge is
# 272, overlapping his rect), and taking off from the edge lands
# ~18 px behind E1's centre (1.2 px of platform overlap). On the
# return leg E1 moves left at 144 px/s toward the hero, so jumping
# when it is at cx~395-425 lands centred on it.
func _saw_l055(feet: Vector2, on_floor: bool, live: Array) -> Dictionary:
	if live.size() < 2:
		return {}
	var e1: Dictionary = live[0]
	var e2: Dictionary = live[1]
	var e1c: Vector2 = e1.get("centre", Vector2.ZERO)
	var e1_vis: bool = bool(e1.get("visible", false))
	var e2_state: String = str(e2.get("e2_state", "waiting"))
	var e2c: Vector2 = e2.get("centre", Vector2.ZERO)
	match _saw_state:
		0:
			# Walk right to the safe wait position (x~240 -- well
			# left of E1's disc reach at cx320) and wait for E1's
			# return leg: visible, moving left, cx<=430. Then run
			# to the edge and jump when E1 is at cx 395-425.
			if feet.x < 240.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if not e1_vis:
				_saw_e1_prev_x = -1.0
				return {"dir": 0.0, "jump": false, "waiting": true}
			var moving_left: bool = _saw_e1_prev_x > 0.0 \
					and e1c.x < _saw_e1_prev_x - 0.5
			_saw_e1_prev_x = e1c.x
			if not moving_left or e1c.x > 430.0:
				return {"dir": 0.0, "jump": false, "waiting": true}
			if feet.x < 285.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if e1c.x >= 395.0 and e1c.x <= 425.0:
				_saw_adv(1)
				return {"dir": 1.0, "jump": true, "waiting": false}
			# Missed the window (E1 too close): retreat to the
			# wait position and catch the next return leg.
			if e1c.x < 390.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		1:
			# Boarded E1 (or jumping onto it). While AIRBORNE
			# keep moving right (dir=1) -- the player stops
			# instantly, so releasing the direction mid-jump
			# kills the horizontal velocity and the hero rises
			# straight up and falls back on the block (fix
			# round 1: the hero stalled at x291.1). Once on E1
			# (feet ~170) stand still and ride.
			if not on_floor:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if feet.y >= 190.0:
				# Landed back on the block (missed E1): retreat
				# to the wait position and try the next return.
				_saw_adv(0)
				return {"dir": -1.0, "jump": false, "waiting": false}
			# Riding: E1's top is at feet.y ~170 (feet on the disc
			# top). If the hero is on E1 and E1 is on its return
			# leg (moving left, centre decreasing past ~900), the
			# drop window opens when E2's bottom cx is ~125 px
			# left of the hero (E2 moves right 208 px/s during
			# the ~0.6 s fall).
			if e2_state == "bottom" and e1c.x < 900.0:
				var gap: float = feet.x - e2c.x
				# Fix round 1: the gap window [100,150] lands the
				# hero at dx~35-39 from E2's centre (the gap falls
				# 110 px during the ~0.65 s drop), off the 46 px
				# ride platform (+-23) -- he falls into the disc
				# (died at feet (499,568.9)). [90,130] lands at
				# dx~-20..+20, on the platform.
				if gap >= 90.0 and gap <= 130.0:
					_saw_adv(2)
					return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}
		2:
			# Dropping onto E2's bottom: keep walking right off
			# E1's edge. While AIRBORNE and still close to E1
			# (horizontal separation < 62 px), keep moving right --
			# the player stops instantly (vx=0), so no input while
			# falling leaves him under E1's disc and he dies (fix
			# round 1: died at feet (473.8,210.8)). Once clear of
			# E1 (separation > 62: horizontal gap 54.5 > r48),
			# no input while falling so E2 (moving right) catches
			# up to him; once on E2 (feet ~554) ride it right.
			if not on_floor:
				if absf(feet.x - e1c.x) < 62.0:
					return {"dir": 1.0, "jump": false, "waiting": false}
				return {"dir": 0.0, "jump": false, "waiting": false}
			if feet.y >= 550.0:
				_saw_adv(3)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		_:
			# Riding E2's bottom right to the end (cx1150, over
			# the door ledge): stand still and ride. When E2
			# vanishes at the right end, the hero drops 28 px
			# onto the door ledge (feet 582); then walk right to
			# the door. Fix round 1 (D11-E2-END): the spec's
			# bottom-leg end (1020) is wrong -- the hero rides E2
			# to cx1151 (f8036) and drops onto the ledge. The
			# "jump to the ledge" is geometrically blocked by the
			# middle-right block (bottom y484; the frozen jump's
			# head rises to y458 under it). No jump is needed:
			# E2 vanishes over the ledge.
			if on_floor and feet.y >= 578.0:
				# On the door ledge: walk right to the door.
				return {"dir": 1.0, "jump": false, "waiting": false}
			# Riding E2 (feet ~554) or falling onto the ledge:
			# no input (fall straight down onto the ledge).
			return {"dir": 0.0, "jump": false, "waiting": false}


# Door 10 (30 Nov 2026): the door driver owns Door-10 levels (the
# moving door -- flee / train / slide / roam). It returns {} when
# the level is not a Door-10 level or the live door state is
# unavailable (harness mode). The drivers below own their level
# completely: they read the runtime's live door state and the
# hero's feet, and return {"dir", "jump", "waiting"} like the
# scale driver. Jump windows are narrow (a held jump bunny-hops
# on landing -- _set_drive holds the action while jump is true),
# so each jump condition is false again after the takeoff.
func _door_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L046", "L047", "L048", "L049", "L050"]:
		return {}
	var live: Dictionary = _door_live()
	if live.is_empty():
		return {}
	match lid:
		"L046":
			return _door_l046(feet, on_floor, live)
		"L047":
			return _door_l047(feet, on_floor, live)
		"L048":
			return _door_l048(feet, on_floor, live)
		"L049":
			return _door_l049(feet, on_floor, live)
		"L050":
			return _door_l050(feet, on_floor, live)
	return {}


# L046 (flee): walk right to ~564 (hop1), wait out the HOLD_694
# timeout for cycles 1-2 (the blink-home teleport returns the
# door), then on cycle 3 walk right, jump the fixed teeth at
# cx>=600 (the hop2 trigger fires mid-jump at cx 628.5), walk
# right to the proximity escape (~780, the door dissolves to
# 310), jump back left over the teeth at cx<=700, walk left to
# 310 and enter. The cycle count is the driver's own (the
# runtime's attempt counter is private); a death restarts both.
func _door_l046(feet: Vector2, on_floor: bool, live: Dictionary) -> Dictionary:
	var st: String = str(live.get("state", ""))
	match _door_state:
		0:  # Walk right to hop1 (the door leaves HOLD_HOME).
			if st != "HOLD_HOME":
				_door_adv(1)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:  # Wait at ~564 for the blink-home teleport.
			if st == "HOLD_HOME":
				_door_cycles += 1
				if _door_cycles < 2:
					_door_adv(0)
				else:
					_door_adv(2)
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:  # Cycle 3: jump the teeth, jump the parked cluster, walk
			# right to the escape. Fix round 1 (D10-L046-1
			# FIXED): the mobile cluster is PARKED at [768,816]
			# (it pops when the hero closes to 60 px of the
			# HOLD_FAR door at 838) -- it is jumped like the
			# teeth, takeoff feet.x in [738,754] (lands ~831-851,
			# past the cluster; the escape fires on the way).
			# The descent crosses the cluster's top edge ~4 px
			# before landing, so the landing needs ~12 px of
			# clearance -- hence the 738 floor (a takeoff at 730
			# lands at ~823 and clips the corner). Measured jump
			# distance 93.2 px, not 97.
			if st == "DISSOLVE" or st == "HOLD_310":
				_door_adv(3)
				return {"dir": 0.0, "jump": false, "waiting": true}
			var jump: bool = on_floor and feet.y >= 478.0 \
					and feet.x >= 600.0 and feet.x <= 620.0
			var jump_cluster: bool = on_floor and feet.y >= 478.0 \
					and feet.x >= 738.0 and feet.x <= 754.0
			return {"dir": 1.0, "jump": jump or jump_cluster, "waiting": false}
		3:  # Wait for the dissolve to finish (door at 310). KEEP
			# walking right through the dissolve (fix round 1):
			# the escape fires mid-jump over the parked cluster,
			# and stopping here drops the hero straight down onto
			# it (he died at feet (792,472) in DISSOLVE on the
			# first lethality-probe run). The floor runs to 1150,
			# so walking right is safe; state 4 turns him back.
			if st == "HOLD_310":
				_door_adv(4)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": true}
		4:  # Jump back left over the parked cluster, then over the
			# teeth, walk left to 310. Fix round 1: the return
			# cluster jump (takeoff feet.x in [824,845], lands
			# ~731-752, left of the cluster [768,816]) runs
			# before the fixed-teeth return jump at (640,700].
			# The descent crosses the cluster's top edge ~4 px
			# before landing, so the landing needs ~12 px of
			# clearance -- hence the 845 cap (a takeoff at 853
			# lands at ~760 and clips the corner, killing the
			# hero at feet (764,472)).
			var jump_cluster2: bool = on_floor and feet.y >= 478.0 \
					and feet.x >= 824.0 and feet.x <= 845.0
			var jump2: bool = on_floor and feet.y >= 478.0 \
					and feet.x <= 700.0 and feet.x > 640.0
			return {"dir": -1.0, "jump": jump_cluster2 or jump2, "waiting": false}
	return {}


# L047 (train): walk left to ~830, jump left onto the 742 door
# top (the feet.y>=478 guard keeps the landing from re-jumping),
# ride the steps, hop right door-to-door at the sink (each hop is
# a 97 px jump to the next door 96 px away), jump right from the
# 742 door onto the safe floor, run right and enter the exit door.
func _door_l047(feet: Vector2, on_floor: bool, live: Dictionary) -> Dictionary:
	var st: String = str(live.get("state", ""))
	match _door_state:
		0:  # Walk left to the board jump (takeoff <= 830).
			if st == "RIDING" or st == "SINK" or st == "DONE":
				_door_adv(1)
				return {"dir": 0.0, "jump": false, "waiting": true}
			var jump: bool = on_floor and feet.y >= 478.0 \
					and feet.x <= 830.0
			return {"dir": -1.0, "jump": jump, "waiting": false}
		1:  # Ride the steps; wait for train-complete (SINK).
			if st == "SINK" or st == "DONE":
				_door_adv(2)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:  # Hop right door-to-door, then onto the safe floor.
			if on_floor and feet.x >= 820.0 and feet.y >= 478.0:
				_door_adv(3)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": on_floor, "waiting": false}
		3:  # Run right to the exit door at 1078 and enter.
			return {"dir": 1.0, "jump": false, "waiting": false}
	return {}


# L048 (snake maze): walk the snake (right, left, right, left
# drops -- each drop is a walk-off, the landing is the next
# corridor's feet.y), then walk right on corridor 4 toward the
# live door cx and enter (the win fires before the spikes).
func _door_l048(feet: Vector2, on_floor: bool, live: Dictionary) -> Dictionary:
	match _door_state:
		0:  # Pocket: walk right, drop to corridor 1 (feet 194).
			if on_floor and feet.y >= 190.0:
				_door_adv(1)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:  # Corridor 1: walk left, drop to corridor 2 (feet 290).
			if on_floor and feet.y >= 286.0:
				_door_adv(2)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		2:  # Corridor 2: walk right, drop to corridor 3 (feet 386).
			if on_floor and feet.y >= 382.0:
				_door_adv(3)
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		3:  # Corridor 3: walk left, drop to corridor 4 (feet 578).
			if on_floor and feet.y >= 574.0:
				_door_adv(4)
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		4:  # Corridor 4: walk right toward the live door cx.
			var dcx: float = float(live.get("cx", 898.0))
			var d: float = 0.0
			if dcx - feet.x > 24.0:
				d = 1.0
			elif feet.x - dcx > 24.0:
				d = -1.0
			return {"dir": d, "jump": false, "waiting": false}
	return {}


# L049 (fast slide): pre-position at the ledge edge (~375) during
# the 2.6 s hold, walk off the moment the slide starts, steer
# toward the live door cx through the drop-in fall and the
# bounce-ride (|offset| > 12), and land on the door top in
# HOLD_FAR (the win fires on overlap). No jumps -- the drop-in is
# a walk-off and the bounces are spring launches.
func _door_l049(feet: Vector2, on_floor: bool, live: Dictionary) -> Dictionary:
	var st: String = str(live.get("state", ""))
	var dcx: float = float(live.get("cx", 409.0))
	match _door_state:
		0:  # Walk right to the ledge edge; wait for the slide.
			if st == "SLIDE" or st == "SINK" or st == "RESURFACE" \
					or st == "HOLD_FAR":
				_door_adv(1)
				return {"dir": 1.0, "jump": false, "waiting": false}
			if feet.x >= 370.0:
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:  # Fall + bounce-ride: steer toward the live door cx.
			var off: float = dcx - feet.x
			var d: float = 0.0
			if off > 12.0:
				d = 1.0
			elif off < -12.0:
				d = -1.0
			return {"dir": d, "jump": false, "waiting": false}
	return {}


# L050 (roam): wait at spawn -- the door comes to 216 (snap) and
# the win fires on overlap. No movement, no jumps.
func _door_l050(feet: Vector2, on_floor: bool, live: Dictionary) -> Dictionary:
	return {"dir": 0.0, "jump": false, "waiting": true}


func _door_rect(level: Dictionary) -> Rect2:
	var d: Dictionary = level["door"]
	return Rect2(float(d["x"]) - DOOR_W / 2.0, float(d["y"]) - DOOR_H,
			DOOR_W, DOOR_H)


func _on_floor() -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	return _player.is_on_floor()


func _update_triggers(level: Dictionary) -> void:
	var feet: Vector2 = _feet_pos()
	var hazards: Array = level["hazards"]
	for idx in range(hazards.size()):
		var h: Dictionary = hazards[idx]
		var tx: Variant = h.get("trigger_x", h.get("drop_trigger_x", h.get("retract_trigger_x")))
		if tx == null or _trig_times.has(idx):
			continue
		var ftx: float = float(tx)
		if (_prev_feet_x - ftx) * (feet.x - ftx) <= 0.0 \
				and feet.x != _prev_feet_x:
			_trig_times[idx] = _elapsed
			if _pillar_nodes.has(idx):
				_pillar_nodes[idx].triggered = true
	# Schema v5 collapsing sections: hero-x trigger, same crossing
	# test as hazards; arms the data-path clip and the harness body.
	for pi in range(level["platforms"].size()):
		var pp: Dictionary = level["platforms"][pi]
		if str(pp.get("kind", "")) != "collapsing":
			continue
		if _collapse_trig.has(pi):
			continue
		var ftx2: float = float(pp.get("trigger_x", 0.0))
		if (_prev_feet_x - ftx2) * (feet.x - ftx2) <= 0.0 \
				and feet.x != _prev_feet_x:
			_collapse_trig[pi] = _elapsed
			if _collapse_nodes.has(pi):
				(_collapse_nodes[pi] as CollapsingPlatform).triggered = true
	# Fix cycle 2 (F3): hero-triggered `moving` platforms (P-D3-3):
	# same crossing test; records the live trigger time for the
	# planner mirror (_mover_rect_at) and arms the harness node.
	for pi2 in range(level["platforms"].size()):
		var mp: Dictionary = level["platforms"][pi2]
		if str(mp.get("kind", "")) != "moving" or not mp.has("trigger_x"):
			continue
		var key: String = _mover_key(mp)
		if _mover_trig.has(key):
			continue
		var ftx3: float = float(mp.get("trigger_x", 0.0))
		if (_prev_feet_x - ftx3) * (feet.x - ftx3) <= 0.0 \
				and feet.x != _prev_feet_x:
			_mover_trig[key] = _elapsed
			if _mover_nodes.has(pi2):
				(_mover_nodes[pi2] as MovingPlatform).triggered = true
	_prev_feet_x = feet.x


func _floor_body() -> Object:
	# Godot 4 has no get_floor_body(); use the last move_and_slide
	# collisions and pick the one with an upward (floor-like) normal.
	if _player == null or not is_instance_valid(_player):
		return null
	for i in range(_player.get_slide_collision_count()):
		var col: KinematicCollision2D = _player.get_slide_collision(i)
		if col.get_normal().y < -0.5:
			return col.get_collider()
	return null


func _update_falling_flags() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var floor_body: Object = null
	if _player.is_on_floor():
		floor_body = _floor_body()
	for node in _plat_nodes:
		if node is FallingPlatform:
			node.stood = (floor_body == node)
		elif node is CollapsingPlatform:
			node.stood = (floor_body == node)


func _check_died(level: Dictionary) -> bool:
	if _player == null or not is_instance_valid(_player):
		return true  # player freed: treat as death + rebuild
	var feet: Vector2 = _feet_pos()
	if feet.y > FALL_DEATH_Y:
		return true
	if _drive_kind == "harness":
		var prect: Rect2 = _player_rect()
		for shape in _lethal_shapes(level):
			if _shape_hits_rect(shape, prect):
				return true
		return false
	# Game mode: the deaths counter is authoritative when the game
	# node exposes it (TTRuntime._die increments it synchronously).
	# The respawn heuristic (moved > 60 px away, then back within
	# 8 px of the spawn) is only a fallback for game nodes that do
	# NOT expose a deaths counter. Door 9 L041's route walks right
	# THROUGH the spawn (pad x80 -> x480), so the heuristic fires
	# a false death there when the counter is also present.
	var deaths_known := false
	if _game_node != null and is_instance_valid(_game_node):
		var props: Dictionary = _property_names(_game_node)
		if props.has("deaths"):
			deaths_known = true
			var d: int = int(_game_node.get("deaths"))
			if _deaths_seen >= 0 and d > _deaths_seen:
				return true
			_deaths_seen = d
	if not deaths_known:
		if feet.distance_to(_spawn_pos + Vector2(0.0,
				float(_player_cfg["height"]) / 2.0)) > 60.0:
			_has_moved_away = true
		elif _has_moved_away and feet.distance_to(_spawn_pos + Vector2(0.0,
				float(_player_cfg["height"]) / 2.0)) < 8.0:
			return true
	return false


func _check_won(level: Dictionary) -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	# Door 10: a moving door has no static position -- the hero
	# walking past the home door position while the door is
	# elsewhere would false-positive the static rect (L046's hero
	# walks through the home door's x-range on his way back left;
	# L049's hero falls through it during the drop-in). Skip the
	# fast path on door_motion levels and use ONLY the runtime's
	# level_completed flag (game mode). In harness mode there is
	# no game node, so a D10 level never wins there (record-only).
	# Rev. 4.5 cycle 2 (F-3): the same applies to `door_slide`
	# levels (L077: the door slides 1158 -> 1206 when the hero
	# approaches, so the static home rect is not the win — the
	# runtime's level_completed on the LIVE door is. The Skeptic's
	# sk_a2 probe proved the runtime win fires on the slid door).
	# Door 30: L149 locked alcove + L150 phase door -- static
	# rect touch is not a win; runtime level_completed only.
	if not level.has("door_motion") and not level.has("door_slide") \
			and str(level.get("id", "")) not in ["L149", "L150"]:
		if _door_rect(level).intersects(_player_rect()):
			# Door 9 D9-16: the door opens only at normal size. A
			# scale-capable hero must be normal; the rect intersect
			# alone is NOT a win for an enlarged hero (in game mode
			# the real runtime enforces this via level_completed;
			# in harness mode this gate is the enforcement).
			return _hero_is_normal()
	if _game_node != null and is_instance_valid(_game_node):
		var props: Dictionary = _property_names(_game_node)
		for nm in ["level_completed", "completed", "won", "level_won"]:
			if props.has(nm) and bool(_game_node.get(nm)):
				return true
	return false


# ---------------------------------------------------------------------------
# Ballistic jump planner (static-geometry approaches only)
# ---------------------------------------------------------------------------
# The fixed-lookahead trigger mistimes jumps over tall/wide obstacles and
# chains poorly: it jumps as soon as a hazard enters a 96px probe, so a
# jump can land a few pixels before the next hazard, leaving no run-up
# for the re-jump, or fly clean over a step it should land on. The
# planner instead simulates the exact discrete trajectory the game
# integrates (jump velocity set on the jump frame, then gravity per
# 1/60s frame, horizontal move_toward with ground/air acceleration, all
# from the loaded tuning) for every frame-aligned takeoff along the
# current ground run, and picks one whose flight clears every lethal
# shape and wall, lands on solid ground, and leaves a stance from which
# the next obstacle is itself jumpable. Planning uses geometry +
# declarative trap params only: no level id or template is ever read.
# Scope (Round 3): falling/tilting platforms count as solid when the
# hero can cross them inside stand_time; moving/dashed platforms are
# time-parameterised geometry (sampled at flight time) plus a timed
# (departure, t_dep) plan for the crossing itself. Only hanging
# pillars and moving (path/swing) saws still disable the planner
# outright, because a planned jump before a pillar drop desyncs the
# greedy wait that makes those levels pass. Once the player is past
# such a feature, the planner may engage for the static stretch that
# follows.
# Triggered and pop-up spikes are planned around as always-lethal
# rects: clearing them ballistically is safe in every phase, and
# waiting for them to "appear" is what made the greedy trigger jump
# too late.

# --- Round 3 (Lane P) helpers -------------------------------------------
# Time-parameterised platform geometry. All phase math uses attempt time
# (_elapsed resets per attempt), never wall time.

func _same_mover(a: Dictionary, b: Dictionary) -> bool:
	# Rest-rect identity for a moving platform (vertical-mount
	# verification names its target mover; two movers with the
	# same rest rect are the same platform for this purpose).
	return absf(float(a.get("x", 0.0)) - float(b.get("x", 0.0))) < 0.01 \
			and absf(float(a.get("y", 0.0)) - float(b.get("y", 0.0))) < 0.01 \
			and absf(float(a.get("w", 0.0)) - float(b.get("w", 0.0))) < 0.01 \
			and absf(float(a.get("h", 0.0)) - float(b.get("h", 0.0))) < 0.01


func _mover_key(p: Dictionary) -> String:
	# Rest-rect identity for a moving platform (same key as the
	# rest-rect comparison below; two movers with the same rest rect
	# are the same platform for this purpose).
	return "%s,%s,%s,%s" % [str(p.get("x", 0.0)), str(p.get("y", 0.0)),
			str(p.get("w", 0.0)), str(p.get("h", 0.0))]


func _mover_trig_time(p: Dictionary) -> float:
	# Fix cycle 2 (F3): absolute level time at which a triggered
	# `moving` platform starts travelling. Recorded live time wins
	# (set by _update_triggers when the hero-x first crosses
	# trigger_x). Before that, predict it from the hero's CURRENT
	# position: the step is still at rest (that is the truth until
	# the crossing happens), and a run-right hero reaches trigger_x
	# in (trigger_x - feet.x) / run_speed from now. Predicting from
	# the SPAWN is wrong whenever the hero waits (autopilot wait
	# offsets): it claims the step has been travelling since level
	# start while the real step still waits at rest, and the planner
	# then boards a step that is not there. If the hero is already
	# past trigger_x, the step fires now.
	if _mover_trig.has(_mover_key(p)):
		return float(_mover_trig[_mover_key(p)])
	var tx: float = float(p.get("trigger_x", 0.0))
	var dir: float = -1.0 if float(p.get("sweep_dir", 1.0)) < 0.0 else 1.0
	if _player == null or not is_instance_valid(_player):
		if _spawn_pos.x <= 0.0:
			return 0.0
		var d0: float = (_spawn_pos.x - tx) if dir < 0.0 else (tx - _spawn_pos.x)
		return maxf(0.0, d0) / float(_player_cfg["run_speed"])
	var feet_x: float = _feet_pos().x
	var dist: float = (feet_x - tx) if dir < 0.0 else (tx - feet_x)
	if dist <= 0.0:
		return _elapsed
	return _elapsed + dist / float(_player_cfg["run_speed"])


func _mover_rect_at(p: Dictionary, t: float) -> Rect2:
	if p.has("trigger_x"):
		# Fix cycle 2 (F3): gated one-way latch mirror of
		# platform_node.gd P-D3-3/P-D3-10 — rest until hero-x crosses
		# trigger_x, then one-way travel over period/2 with the
		# sine-half profile, then latch at the far end. The profile
		# is the first half of the clock sine, so positions during
		# travel match the old clock step's first half-swing.
		var t0: float = _mover_trig_time(p)
		if t < t0:
			return Rect2(float(p["x"]), float(p["y"]),
					float(p["w"]), float(p["h"]))
		var dur: float = float(p["period"]) * 0.5 if float(p["period"]) > 0.0 else 4.0
		var u: float = clampf((t - t0) / dur, 0.0, 1.0)
		var f: float = 0.5 - 0.5 * cos(PI * u)
		return Rect2(float(p["x"]) + float(p.get("dx", 0.0)) * f,
				float(p["y"]) + float(p.get("dy", 0.0)) * f,
				float(p["w"]), float(p["h"]))
	if str(p.get("move_mode", "")) == "oneway":
		# D7-D1: clock-driven one-way profile mirror of
		# platform_node.gd _oneway_f (rest_a -> travel -> rest_b ->
		# return; 0.0 return = instant reset at the phase wrap).
		var ph: float = fposmod(t, float(p["period"]))
		var ra: float = float(p.get("rest_a", 0.0))
		var tr: float = float(p.get("travel", 0.0))
		var rb: float = float(p.get("rest_b", 0.0))
		var rt: float = float(p.get("return", 0.0))
		var f3: float = 0.0
		if ph < ra:
			f3 = 0.0
		elif tr > 0.0 and ph < ra + tr:
			f3 = (ph - ra) / tr
		elif ph < ra + tr + rb:
			f3 = 1.0
		elif rt > 0.0:
			f3 = 1.0 - (ph - ra - tr - rb) / rt
		else:
			f3 = 0.0
		return Rect2(float(p["x"]) + float(p.get("dx", 0.0)) * f3,
				float(p["y"]) + float(p.get("dy", 0.0)) * f3,
				float(p["w"]), float(p["h"]))
	var f2: float = 0.5 - 0.5 * cos(TAU * t / float(p["period"]))
	return Rect2(float(p["x"]) + float(p.get("dx", 0.0)) * f2,
			float(p["y"]) + float(p.get("dy", 0.0)) * f2,
			float(p["w"]), float(p["h"]))


func _dashed_solid_at(p: Dictionary, t: float) -> bool:
	return fposmod(t - float(p.get("phase", 0.0)),
			float(p["period"])) < float(p["on_time"])


func _timed_rect_at(p: Dictionary, t: float) -> Dictionary:
	# {"rect": Rect2, "solid": bool} for a moving/dashed platform at time t.
	if str(p["kind"]) == "moving":
		return {"rect": _mover_rect_at(p, t), "solid": true}
	return {"rect": Rect2(float(p["x"]), float(p["y"]), float(p["w"]),
			float(p["h"])), "solid": _dashed_solid_at(p, t)}


func _strip_window(r: Rect2, dir: float, ground_y: float,
		traj: Dictionary = {}) -> Dictionary:
	# Height-aware takeoff window for a ground-sitting up-spike strip:
	# the hero's feet must clear the strip's top (ground_y - r.y
	# above the ground line) across the whole rect-overlap span
	# [rx0-hw, rx1+hw]. X_lo/X_hi are the x-offsets where the
	# trajectory's rise first reaches / last stays above that height
	# (linear interpolation between frames). For 10px teeth this
	# reproduces the measured window [takeoff+4.1, takeoff+88.8];
	# for taller strips it shrinks, and an empty window proves the
	# strip unjumpable in one jump (e.g. the selftest fixture's
	# 60x24 strip: 70.8px clearance span < 75px needed).
	var hw: float = _plan_half_w()
	var h: float = ground_y - r.position.y
	var t: Dictionary = traj if not traj.is_empty() else _plan_trajectory()
	var offs: Array = t["offs"]
	var step: float = float(_player_cfg["run_speed"]) * PLAN_DT
	var first: int = -1
	var last: int = -1
	for f in range(offs.size()):
		if -float(offs[f]) >= h:
			if first < 0:
				first = f
			last = f
	if first < 0:
		return {"lo": 0.0, "hi": -1.0, "ok": false}
	var x_lo: float
	if first == 0:
		x_lo = step
	else:
		var r0: float = -float(offs[first - 1])
		var r1: float = -float(offs[first])
		var frac: float = (h - r0) / maxf(0.001, r1 - r0)
		x_lo = float(first) * step + frac * step
	var x_hi: float
	if last >= offs.size() - 1:
		x_hi = float(last + 1) * step
	else:
		var ra: float = -float(offs[last])
		var rb: float = -float(offs[last + 1])
		var frac2: float = (ra - h) / maxf(0.001, ra - rb)
		x_hi = float(last + 1) * step + frac2 * step
	var rx0: float = r.position.x
	var rx1: float = r.position.x + r.size.x
	var lo: float = rx1 + hw - x_hi if dir > 0.0 else rx1 + hw + x_lo
	var hi: float = rx0 - hw - x_lo if dir > 0.0 else rx0 - hw + x_hi
	return {"lo": lo, "hi": hi, "ok": lo <= hi}


# --- Round 4 (Lane P4) helpers -------------------------------------------
# Chain windows, column windows, blocked_by reasons. All windows are
# derived from the game-true air distance PLAN_AIR_DX = 97.2 (see the
# constant's comment); the retired planner-nominal 93.15 appears
# nowhere here.

func _rise_span(h: float, traj: Dictionary) -> Dictionary:
	# Takeoff-relative offsets [x_lo, x_hi] where the discrete
	# trajectory's rise is >= h (same frame math as _strip_window).
	var t: Dictionary = traj if not traj.is_empty() else _plan_trajectory()
	var offs: Array = t["offs"]
	var step: float = float(_player_cfg["run_speed"]) * PLAN_DT
	var first: int = -1
	var last: int = -1
	for f in range(offs.size()):
		if -float(offs[f]) >= h:
			if first < 0:
				first = f
			last = f
	if first < 0:
		return {"x_lo": 0.0, "x_hi": -1.0, "ok": false}
	var x_lo: float
	if first == 0:
		x_lo = step
	else:
		var r0: float = -float(offs[first - 1])
		var r1: float = -float(offs[first])
		x_lo = float(first) * step \
				+ (h - r0) / maxf(0.001, r1 - r0) * step
	var x_hi: float
	if last >= offs.size() - 1:
		x_hi = float(last + 1) * step
	else:
		var ra: float = -float(offs[last])
		var rb: float = -float(offs[last + 1])
		x_hi = float(last + 1) * step \
				+ (ra - h) / maxf(0.001, ra - rb) * step
	return {"x_lo": x_lo, "x_hi": x_hi, "ok": x_lo <= x_hi}


func _chain_window(w1: Dictionary, w2: Dictionary,
		land_lo: float, land_hi: float, dir: float) -> Dictionary:
	# Chained-pair window W = W1 n (L - dir * PLAN_AIR_DX),
	# where L = [land_lo, land_hi] is the CALLER-VALIDATED landing
	# interval and D = 97.2 is the game-true air distance (a
	# takeoff lands dir * D ahead of itself). The shift is a
	# translation, so the interval keeps its orientation in both
	# directions. The caller (_strip_applicable_window) decides
	# what L is: the landing zone capped at the W2 window on the
	# run-to side when the hero can RUN from the zone to a W2
	# takeoff (Lane P: W2.hi for dir > 0, W2.lo for dir < 0),
	# else the zone intersected with W2 (old rule: the landing
	# itself must be a W2 takeoff). Returns the window plus its centre: the
	# planner picks the CENTRE of W, never the earliest lattice
	# point (the earliest point sits on the window edge and dies
	# on any one-frame slip).
	var llo: float = land_lo
	var lhi: float = land_hi
	if llo > lhi:
		return {"lo": 0.0, "hi": -1.0, "ok": false, "centre": 0.0}
	var shift: float = -dir * PLAN_AIR_DX
	var lo: float = maxf(float(w1["lo"]), llo + shift)
	var hi: float = minf(float(w1["hi"]), lhi + shift)
	var ok: bool = lo <= hi
	return {"lo": lo, "hi": hi, "ok": ok,
			"centre": (lo + hi) * 0.5 if ok else 0.0}


func _chain_landing_zone(near_r: Rect2, far_r: Rect2,
		dir: float) -> Dictionary:
	# Margin-only landing zone L between two consecutive strips on
	# the same ground line: the gap between their PLAN_MARGIN-
	# inflated rects, minus the hero half-width on each side.
	# near_r is the strip nearer the hero, far_r the farther one.
	var hw: float = _plan_half_w()
	var lo: float
	var hi: float
	if dir > 0.0:
		lo = near_r.position.x + near_r.size.x + PLAN_MARGIN + hw
		hi = far_r.position.x - PLAN_MARGIN - hw
	else:
		lo = far_r.position.x + far_r.size.x + PLAN_MARGIN + hw
		hi = near_r.position.x - PLAN_MARGIN - hw
	return {"lo": lo, "hi": hi, "ok": lo <= hi}


func _column_window(col: Rect2, ground_y: float, dir: float,
		ground_rect: Rect2, traj: Dictionary = {}) -> Dictionary:
	# Takeoff window for a spiked column, from three constraints
	# (ALL must hold; missing any one was a Round 3 gap):
	#  (a) rise: the flight must stay above the column top across
	#      the whole rect-overlap span (span(h) math, same as
	#      _strip_window). When h_req = 0 this condition is vacuous
	#      on its own, so it must NOT be the only check.
	#  (b) landing-past: the flight must land PAST the column
	#      (landing rect clear of the margined column), using the
	#      game-true air distance PLAN_AIR_DX for a same-level
	#      landing (a drop landing only flies further, so the
	#      same-level bound is the strictest).
	#  (c) takeoff-ground: the takeoff ground must extend under
	#      the takeoff point (rect-overlap: centre within
	#      [ground.x - hw, ground.x + ground.w + hw]). The P3
	#      capsule's 18.24 px window was overstated exactly
	#      because it ignored (c): the step ends at x = 560, so
	#      the true upper bound is 560 + hw = 567.5.
	# Returns blocked_by when no takeoff exists; the planner then
	# refuses the jump instead of dying on the column.
	var hw: float = _plan_half_w()
	var h: float = ground_y - col.position.y
	var span: Dictionary = _rise_span(h, traj)
	if not bool(span.get("ok", false)):
		return {"lo": 0.0, "hi": -1.0, "ok": false, "centre": 0.0,
				"blocked_by": "column_no_rise: span %.2f < %.2f" % [
						float(span["x_hi"]) - float(span["x_lo"]),
						col.size.x + 2.0 * hw]}
	var x_lo: float = float(span["x_lo"])
	var x_hi: float = float(span["x_hi"])
	var cx0: float = col.position.x
	var cx1: float = col.position.x + col.size.x
	var lo_rise: float = cx1 + hw - x_hi if dir > 0.0 \
			else cx1 + hw + x_lo
	var hi_rise: float = cx0 - hw - x_lo if dir > 0.0 \
			else cx0 - hw + x_hi
	# (b) landing-past, same-level air distance. For dir > 0 the
	# bound is a lower bound on the takeoff (landing must reach
	# past the column's far side); for dir < 0 it is an upper
	# bound (landing must reach past the column's near side).
	var land_need: float = cx1 + PLAN_MARGIN + hw if dir > 0.0 \
			else cx0 - PLAN_MARGIN - hw
	var land_bound: float = land_need - dir * PLAN_AIR_DX
	# (c) takeoff-ground bounds.
	var g_lo: float = ground_rect.position.x - hw
	var g_hi: float = ground_rect.position.x + ground_rect.size.x + hw
	var lo: float = maxf(lo_rise, land_bound) if dir > 0.0 \
			else maxf(lo_rise, g_lo)
	var hi: float = minf(hi_rise, g_hi) if dir > 0.0 \
			else minf(hi_rise, land_bound)
	if dir > 0.0:
		lo = maxf(lo, g_lo)
	else:
		hi = minf(hi, g_hi)
	var ok: bool = lo <= hi
	if not ok:
		return {"lo": lo, "hi": hi, "ok": false, "centre": 0.0,
				"blocked_by": "column_no_window: rise [%.2f, %.2f] land-past-bound %.2f ground [%.2f, %.2f]" % [
						lo_rise, hi_rise, land_bound, g_lo, g_hi]}
	return {"lo": lo, "hi": hi, "ok": true,
			"centre": (lo + hi) * 0.5, "blocked_by": ""}


func _ground_rect_at(x: float, y: float, solids: Array) -> Rect2:
	# Solid rect the point (x, y) stands on (top within 3 px),
	# lip-aware: the hero rect may overlap the edge by up to hw.
	var hw: float = _plan_half_w()
	for r in solids:
		var rr: Rect2 = r
		if absf(rr.position.y - y) <= 3.0 \
				and x >= rr.position.x - hw \
				and x <= rr.position.x + rr.size.x + hw:
			return rr
	return Rect2()


func _strip_applicable_window(lethal: Array, strip_r: Rect2,
		ground_y: float, dir: float,
		traj: Dictionary = {}) -> Dictionary:
	# The window that governs a jump over strip_r: the CHAIN
	# window W when strip_r is the first of a chained pair on the
	# same ground line, else the single-strip window W1. Mirrored
	# for dir < 0 (the second strip is the one further left).
	var w1: Dictionary = _strip_window(strip_r, dir, ground_y, traj)
	if not bool(w1.get("ok", false)):
		return {"lo": 0.0, "hi": -1.0, "ok": false, "centre": 0.0,
				"kind": "strip"}
	var best2 := Rect2()
	var best_dist: float = 1e9
	for shape in lethal:
		if not shape.has("rect"):
			continue
		if str(shape.get("kind", "")) == "spiked_column":
			continue
		var r: Rect2 = shape["rect"]
		if r == strip_r:
			continue
		if absf(r.position.y + r.size.y - ground_y) > 14.0:
			continue
		# Second strip must lie ahead of the first (in `dir`),
		# within one chain reach (gap between strips < air range).
		var dist: float = (r.position.x - strip_r.position.x) * dir
		if dist < 0.0 or dist > 320.0:
			continue
		if dist < best_dist:
			best_dist = dist
			best2 = r
	if best_dist > 1e8:
		return {"lo": float(w1["lo"]), "hi": float(w1["hi"]),
				"ok": true, "centre": (float(w1["lo"])
						+ float(w1["hi"])) * 0.5, "kind": "strip"}
	var w2: Dictionary = _strip_window(best2, dir, ground_y, traj)
	if not bool(w2.get("ok", false)):
		return {"lo": float(w1["lo"]), "hi": float(w1["hi"]),
				"ok": true, "centre": (float(w1["lo"])
						+ float(w1["hi"])) * 0.5, "kind": "strip"}
	var zone: Dictionary = _chain_landing_zone(strip_r, best2, dir)
	if not bool(zone.get("ok", false)):
		return {"lo": float(w1["lo"]), "hi": float(w1["hi"]),
				"ok": true, "centre": (float(w1["lo"])
						+ float(w1["hi"])) * 0.5, "kind": "strip"}
	# Lane P: the first jump's landing need not itself be a
	# second-jump takeoff when the zone lets the hero RUN to one:
	# any landing in the zone at or before W2.hi can run forward
	# to a W2 takeoff (ground is continuous on the chain's ground
	# line). Only when the zone ends before W2 opens (zone.hi <
	# w2.lo) must the landing itself be a W2 takeoff (old rule).
	# Door 5 fix (27 Nov 2026): that capping is DIRECTIONAL. It
	# was written for dir > 0 (run RIGHT to the takeoff: the
	# landing must be at or before W2.hi). For dir < 0 the hero
	# runs LEFT to the takeoff, so the landing must be at or
	# AFTER W2.lo -- capping land_hi at w2.hi instead empties
	# the chain window whenever the zone extends past w2.hi
	# (L022: zone [779.5, 900.5], w2 [781.66, 799.46] -- the old
	# cap gave land [779.5, 799.46], whose shift [876.7, 896.66]
	# never meets W1 [973.66, 991.46]: chain_no_window, no plan,
	# and the greedy probe jump then died on the strip at
	# feet (963, 426.5)). The old rule's condition mirrors too:
	# for dir < 0 it is zone.lo > w2.hi.
	var land_lo: float = float(zone["lo"])
	var land_hi: float = float(zone["hi"])
	if dir > 0.0:
		if float(zone["hi"]) >= float(w2["lo"]):
			land_hi = minf(float(zone["hi"]), float(w2["hi"]))
		else:
			land_lo = maxf(float(zone["lo"]), float(w2["lo"]))
			land_hi = minf(float(zone["hi"]), float(w2["hi"]))
	else:
		if float(zone["lo"]) <= float(w2["hi"]):
			land_lo = maxf(float(zone["lo"]), float(w2["lo"]))
		else:
			land_lo = maxf(float(zone["lo"]), float(w2["lo"]))
			land_hi = minf(float(zone["hi"]), float(w2["hi"]))
	var w: Dictionary = _chain_window(w1, w2, land_lo, land_hi, dir)
	if not bool(w.get("ok", false)):
		# Chained pair with an empty chain window: the first jump
		# cannot land in a spot with a valid second jump. The
		# single-strip window is not a substitute (it lands the
		# hero with no way out), so the chain window governs and
		# the pair is blocked.
		return {"lo": float(w["lo"]), "hi": float(w["hi"]),
				"ok": false, "centre": 0.0, "kind": "chain",
				"blocked_by": "chain_no_window"}
	w["kind"] = "chain"
	return w


func _plan_entry_none(entry: float, dir: float) -> bool:
	return entry > 1e8 if dir > 0.0 else entry < -1e8


func _plan_entry_dist(entry: float, land_x: float, dir: float) -> float:
	return (entry - land_x) * dir


func _plan_reached(feet: Vector2, dir: float) -> bool:
	# Lane P: a step-back plan's takeoff is BEHIND the stance, so
	# the one-sided test would fire at the landing stance (wrong
	# place). A step-back plan is reached only when the hero is
	# AT the takeoff (within 0.5 px; the walk-back lands on the
	# lattice exactly).
	if _plan_step_back:
		return absf(feet.x - _plan_x) <= 0.5
	return feet.x >= _plan_x - 0.1 if dir > 0.0 \
			else feet.x <= _plan_x + 0.1


func _plan_overshot(feet: Vector2, dir: float) -> bool:
	if _plan_step_back:
		# Step-back plan: the hero walks BACK to the takeoff, so
		# "overshot" is passing it by 12 px on the far side. The
		# stance itself sits past it in the travel direction by
		# design, so the one-sided travel test would drop the
		# plan on its first frame (L014 vertical mount: takeoff
		# 12+ px behind the spawn stance).
		return feet.x < _plan_x - 12.0 if dir > 0.0 \
				else feet.x > _plan_x + 12.0
	return feet.x > _plan_x + 12.0 if dir > 0.0 \
			else feet.x < _plan_x - 12.0


func _recheck_due(feet: Vector2, dir: float) -> bool:
	if absf(_plan_next_check_x) > 1e8:
		return true  # sentinel from reset: always due once
	return feet.x >= _plan_next_check_x if dir > 0.0 \
			else feet.x <= _plan_next_check_x


func _nearest_strip(level: Dictionary, feet: Vector2,
		dir: float) -> Dictionary:
	# Nearest ground-sitting up-spike strip ahead + its takeoff window.
	var best_r := Rect2()
	var best_dist: float = 1e9
	var found: bool = false
	for shape in _lethal_shapes(level):
		if not shape.has("rect"):
			continue
		var r: Rect2 = shape["rect"]
		if absf(r.position.y + r.size.y - feet.y) > 14.0:
			continue
		var near: float = r.position.x if dir > 0.0 \
				else r.position.x + r.size.x
		var dist: float = (near - feet.x) * dir
		if dist < -20.0:
			continue
		if dist < best_dist:
			best_dist = dist
			best_r = r
			found = true
	if not found:
		return {"ok": false}
	var win: Dictionary = _strip_window(best_r, dir, feet.y)
	return {"ok": bool(win["ok"]), "rect": best_r,
			"lo": float(win["lo"]), "hi": float(win["hi"])}


func _mover_ride_state(level: Dictionary, feet: Vector2, on_floor: bool,
		dir: float) -> Dictionary:
	# Riding = standing on a moving platform (no solid underfoot at
	# this x). Returns step_off / jump_off exit decisions, plus --
	# Round 4 -- the intra-mover walk target (walk_to), the mover's
	# period (2-period safety net), the mover rect, and a mountable
	# higher destination (mount_dest) for the jump-off: the old
	# code only accepted SAME-LEVEL solids as exits, so on D15S2
	# (destination 40 px above the mover) step_off/jump_off were
	# false in every phase of every period and the hero rode
	# forever. The mount exit is decided by the exact flight sim
	# in _ride_jump_off, not by this function.
	if not on_floor:
		return {"riding": false}
	for p in level["platforms"]:
		if str(p["kind"]) != "moving":
			continue
		var r: Rect2 = _mover_rect_at(p, _elapsed)
		if absf(r.position.y - feet.y) > 3.0:
			continue
		# Phase tolerance (L014): the game mover's clock starts at
		# level build, ~2 frames before _elapsed resets, so the
		# model rect lags the live mover by up to ~10 px at full
		# mover speed. A hero standing on the mover near its edge
		# reads as off it without this. 12 px covers the lag; the
		# on_solid guard below still excludes standing on a solid
		# at this height, and on_floor is required above.
		if feet.x < r.position.x - 12.0 \
				or feet.x > r.position.x + r.size.x + 12.0:
			continue
		var on_solid: bool = false
		for q in level["platforms"]:
			if str(q["kind"]) != "solid":
				continue
			if absf(float(q["y"]) - feet.y) <= 3.0 \
					and feet.x >= float(q["x"]) \
					and feet.x <= float(q["x"]) + float(q["w"]):
				on_solid = true
				break
		if on_solid:
			continue
		# Intra-mover walk target (moved up: the exit decisions
		# below are gated on it): stand just inside the exit
		# edge so the mover cannot slide out from under the hero
		# (the D15S2 lip stranding: waiting still at x~327.3
		# while the mover slid away).
		var hw2: float = _plan_half_w()
		var walk_to: float = r.position.x + r.size.x - hw2 - 1.0 \
				if dir > 0.0 else r.position.x + hw2 + 1.0
		var step_off: bool = false
		var jump_off: bool = false
		if dir > 0.0:
			var l2: float = 1e9
			for q in level["platforms"]:
				if str(q["kind"]) != "solid":
					continue
				if absf(float(q["y"]) - feet.y) > 3.0:
					continue
				if float(q["x"]) >= float(p["x"]) + float(p["w"]) - 1.0:
					l2 = minf(l2, float(q["x"]))
			if l2 < 1e8:
				var edge: float = r.position.x + r.size.x
				step_off = edge >= l2 - 8.0
				# Stage 2 pillar fix (L165): jump off only
				# when the hero is AT the exit edge -- jumping
				# from mid-ride lands ~5 px short of the far
				# floor (the mover edge, not the hero, was in
				# range). The ride branch walks the hero to
				# walk_to first; the exit fires from there.
				jump_off = not step_off and (l2 - edge) <= 40.0 \
						and feet.x >= walk_to - 20.0
		else:
			var l2b: float = -1e9
			for q in level["platforms"]:
				if str(q["kind"]) != "solid":
					continue
				if absf(float(q["y"]) - feet.y) > 3.0:
					continue
				if float(q["x"]) + float(q["w"]) <= float(p["x"]) + 1.0:
					l2b = maxf(l2b, float(q["x"]) + float(q["w"]))
			if l2b > -1e8:
				var edge2: float = r.position.x
				step_off = edge2 <= l2b + 8.0
				jump_off = not step_off and (edge2 - l2b) <= 40.0 \
						and feet.x <= walk_to + 20.0
		# Mountable higher destination in `dir` (top up to
		# PLAN_MAX_RISE above the mover): the jump-off target.
		var mount_dest: Dictionary = {}
		var best_md: float = 1e9
		for q in level["platforms"]:
			if str(q["kind"]) != "solid":
				continue
			var qtop: float = float(q["y"])
			if qtop < feet.y - _plan_max_rise(level) or qtop >= feet.y - 3.0:
				continue
			var qnear: float = float(q["x"]) if dir > 0.0 \
					else float(q["x"]) + float(q["w"])
			var mdist: float = (qnear - feet.x) * dir
			if mdist < -20.0 or mdist > 320.0:
				continue
			if mdist < best_md:
				best_md = mdist
				mount_dest = {"x": qnear, "top": qtop}
		return {"riding": true, "step_off": step_off,
				"jump_off": jump_off, "walk_to": walk_to,
				"period": float(p.get("period", 0.0)),
				"mover_rect": r, "mount_dest": mount_dest}
	return {"riding": false}


func _plan_half_w() -> float:
	return float(_player_cfg["width"]) / 2.0


func _plan_height() -> float:
	return float(_player_cfg["height"])


# Rule 7 (v1.0.9 Lane A): designated main floor — the widest solid
# rect in the level; tie -> the slab whose top is lowest on screen
# (largest y). Identical to check_levels.main_floor_index and
# level_data._vis_main_floor_index; the three must never drift.
# Returns the platform index, or -1 when the level has no solid.
func _main_floor_index(level: Dictionary) -> int:
	var best: int = -1
	var plats: Array = level.get("platforms", [])
	for i in range(plats.size()):
		var p: Dictionary = plats[i]
		if str(p.get("kind", "")) != "solid":
			continue
		if best < 0:
			best = i
			continue
		var r := Rect2(float(p["x"]), float(p["y"]),
				float(p["w"]), float(p["h"]))
		var b: Dictionary = plats[best]
		var br := Rect2(float(b["x"]), float(b["y"]),
				float(b["w"]), float(b["h"]))
		if r.size.x > br.size.x \
				or (r.size.x == br.size.x \
						and r.position.y > br.position.y):
			best = i
	return best


# True iff the level's designated main floor qualifies for the
# rule-7 floating-slab exception (w >= 800, h >= 100, top in
# y 200..500). The planner treats a qualifying slab exactly like
# any other solid: landable ground, with its edges as fall-death
# edges (feet > FALL_DEATH_Y). No reject here on purpose: the
# checker is the validator (it runs the full grounding fixpoint,
# which the planner must not second-guess — a wide platform
# grounded via resting/pillar is checker-legal but would fail a
# naive "bottom != 720" test here, so the autopilot never rejects
# on grounding; it plays whatever the checker passed).
func _main_floor_slab_ok(level: Dictionary) -> bool:
	var idx: int = _main_floor_index(level)
	if idx < 0:
		return false
	var p: Dictionary = (level.get("platforms", []) as Array)[idx]
	return float(p["w"]) >= SLAB_MIN_W \
			and float(p["h"]) >= SLAB_MIN_H \
			and float(p["y"]) >= SLAB_TOP_MIN_Y \
			and float(p["y"]) <= SLAB_TOP_MAX_Y


func _plan_geometry(level: Dictionary, feet: Vector2,
		dir: float) -> Dictionary:
	# Direction-aware window: geometry only on the approach side.
	var hx_lo: float = feet.x - 40.0 if dir > 0.0 else feet.x - 900.0
	var hx_hi: float = feet.x + 900.0 if dir > 0.0 else feet.x + 40.0
	# Solids first (P6): the pillar timing check below windows the
	# landed pillar against the stance ground, so solids must exist
	# before the disable loop runs. (Moved up unchanged from below.)
	var solids: Array = []
	var timed: Array = []
	var flight_solids: Array = []
	for p in level["platforms"]:
		var kind: String = str(p["kind"])
		var r := Rect2(float(p["x"]), float(p["y"]), float(p["w"]),
				float(p["h"]))
		var span_lo: float = r.position.x - absf(float(p.get("dx", 0.0)))
		var span_hi: float = r.position.x + r.size.x \
				+ absf(float(p.get("dx", 0.0)))
		if span_hi < hx_lo or span_lo > hx_hi:
			continue
		if kind == "visual":
			continue  # schema v4: visual is invisible to the planner (no edge, no landing, no flight block)
		if kind == "solid":
			solids.append(r)
		elif kind == "falling" or kind == "tilting":
			# Solid-if-crossable-in-stand_time: crossing the platform
			# at run speed must fit inside stand_time (90px at
			# 243px/s = 0.37s < stand_time 1.0-1.2s). A platform too
			# wide to cross before it falls blocks flights but is
			# never a landing.
			var cross: float = float(p["w"]) \
					/ float(_player_cfg["run_speed"])
			if cross <= float(p.get("stand_time", 1.0)):
				solids.append(r)
			else:
				flight_solids.append(r)
		elif kind == "collapsing":
			# Schema v5 (Door 1 Option B, D01 scope only): the section
			# is solid at rest and the crossing is a run-race won by
			# running, not a jump; the timed removal is the game
			# mode's business (see §9.2E). A general timed model for
			# collapsing is out of scope for Door 1 — do not inherit
			# this silently for a later door with a jump over a
			# collapsing section.
			# Door 4 D7-6 / L016 (27 Nov 2026, fix cycle 1): L016 IS
			# that later door — its collapsing section is a 48 px pit
			# (trigger_x 774, sweep 480) that the official jumps OVER
			# (DESIGN-SPEC §2.1), not a walk section to run across.
			# Treating it as solid made the planner run the hero onto
			# ground that vanishes under him (died 4/4 strategies at
			# feet ~933). A NARROW collapsing section (w <= 80, the
			# checker envelope max_gap — the widest jumpable gap) is
			# therefore NOT a solid here: the planner sees the gap
			# between the flanking slabs and jumps it, exactly like
			# the checker's direct jump edge 0->1. Wide sections
			# (L004/L005, 648/574 px) keep the run-race behaviour
			# unchanged. Scoped to width only: a wider pit stays a
			# run-across section and is a future door's problem.
			if float(p["w"]) <= 80.0:
				continue  # jump-over pit: not planner ground
			solids.append(r)
		elif kind == "moving" or kind == "dashed":
			# Time-parameterised geometry, never ok:false: the
			# planner samples these rects at flight time instead.
			timed.append(p)
	# P6: landed rects of triggered pillars proven down by takeoff
	# time (see the pillar branch below); the lethal loop turns
	# them into static column obstacles.
	var landed_pillars: Array = []
	# Hanging pillars ahead still disable the planner: their lethal
	# timing stays the greedy policy's business. Moving saws do NOT
	# disable it any more (Stage 1, Path C): when the disc's swept
	# box can meet a body the planner could put there, the saw is
	# recorded in timed_saws and the planner switches to timed-saw
	# mode instead of returning ok:false (design §2.1). The
	# swept-box/band test stays as the *trigger*; only the response
	# changes.
	var timed_saws: Array = []
	# P5: scoped to the planning horizon (PLAN_HORIZON ahead),
	# not ANY feature anywhere ahead. The old blanket disable
	# killed the planner for the whole level (e.g. D07S3's stair
	# strips 400+ px before its pillar at 1080, D08's strips
	# before its swing saw): a feature beyond the horizon cannot
	# affect any flight the planner can propose from here, and
	# the planner re-checks every 24 px, so it disengages again
	# as the feature enters the horizon.
	for hidx in range(level["hazards"].size()):
		var h: Dictionary = level["hazards"][hidx]
		var typ0: String = str(h.get("type", ""))
		if typ0 == "hanging_pillar":
			var px0: float = float(h["x"])
			var px1: float = px0 + float(h["w"])
			var ahead: bool = (dir > 0.0 and px1 > feet.x \
						and px0 < feet.x + PLAN_HORIZON) \
					or (dir < 0.0 and px0 < feet.x \
						and px1 > feet.x - PLAN_HORIZON)
			if not ahead:
				continue
			# P5: a PERIODIC pillar only disables the planner
			# while it is dropping/rising, or about to drop.
			# While hanging it is harmless (hazard_node kills()
			# is false and its solid is disabled), and the
			# blanket disable killed the saw plan behind it
			# (D44S2V1: pillar at 540 disabled the planner for
			# the whole approach, so the hero ran greedily into
			# the saw at 600 while the pillar was still high).
			# Phase math mirrors hazard_node._update_pillar:
			# hang_time = period - drop_time - 1.0, cyc =
			# fposmod(elapsed - phase, period). The 0.75 s
			# buffer covers passing under the pillar
			# ((60 + 15) / 243 = 0.31 s) plus one flight
			# (0.38 s); the planner re-checks every 24 px, so
			# it disengages again as the drop approaches.
			if h.has("period"):
				var skip_disable: bool = false
				var per: float = float(h.get("period", 0.0))
				var dsp: float = float(h.get("drop_speed", 0.0))
				if per > 0.0 and dsp > 0.0:
					var dd: float = maxf(0.0, feet.y
							- (float(h["y"]) + float(h["h"])))
					var dt: float = dd / dsp
					var ht: float = maxf(0.0, per - dt - 1.0)
					var cyc: float = fposmod(_elapsed
							- float(h.get("phase", 0.0)), per)
					if ht - cyc >= 0.75:
						skip_disable = true
				if not skip_disable:
					# Stage 2 pillar fix (L121): a periodic pillar
					# only disables the planner when it actually
					# threatens the segment the planner must cross
					# next -- from the hero to the far edge of the
					# nearest spikes / spiked_column ahead (the
					# run + flight + landing of the next jump),
					# else one flight ahead. A pillar beyond that
					# segment cannot touch any flight the planner
					# can propose from here; the planner re-checks
					# every 24 px, so it disengages again as the
					# pillar enters the segment.
					var hw_p: float = _plan_half_w()
					var seg_end: float = feet.x + dir * 120.0
					var seg_best: float = 120.0
					for h2 in level["hazards"]:
						var ty2: String = str(h2.get("type", ""))
						if ty2 != "spikes" \
								and ty2 != "spiked_column":
							continue
						var far2: float = float(h2["x"]) \
								if dir > 0.0 \
								else float(h2["x"]) + float(h2["w"])
						var d2: float = (far2 - feet.x) * dir
						if d2 < -28.0 or d2 > PLAN_HORIZON:
							continue
						if d2 < seg_best:
							seg_best = d2
							seg_end = far2
					var seg_lo: float = minf(feet.x, seg_end) - hw_p
					var seg_hi: float = maxf(feet.x, seg_end) + hw_p
					if px1 < seg_lo or px0 > seg_hi:
						skip_disable = true
				if not skip_disable:
					return {"ok": false}
				continue
			# P6: a TRIGGERED pillar is a static step once it is
			# down -- it stays down until restart (hazard_node:
			# pillar_hanging = false forever after the drop), so
			# the old blanket disable ("drop is hero-triggered,
			# not phase-predictable") made the hero run greedily
			# into the landed wall (D06S1V1: died at feet 576.3
			# on landed pillar [580,616,40,104], takeoff ~572,
			# ~8 px past G7's proven window end 564.4). Treat it
			# as a landed column when it will be down by the
			# earliest window takeoff: the drop is fully timed
			# (trigger_x + drop_time), and the window's column
			# math is the same _column_window the planner already
			# uses for spiked columns. Until then keep the
			# disable; the planner re-checks every 24 px and the
			# drop finishes while the hero is still ~130 px out
			# (trigger ~260 px before the pillar, drop <= 0.75 s
			# = ~180 px of run), so the plan forms in time.
			var home_y: float = float(h["y"])
			var pil_h: float = float(h["h"])
			var drop_dist: float = maxf(0.0,
					FLOOR_Y - (home_y + pil_h))
			var drop_speed: float = float(h.get("drop_speed", 700.0))
			var drop_time: float = drop_dist / maxf(drop_speed, 1.0)
			var trig_x: float = float(h.get("drop_trigger_x", 0.0))
			var t_land: float
			if _trig_times.has(hidx):
				t_land = maxf(0.0, drop_time - (_elapsed
						- float(_trig_times[hidx])))
			else:
				t_land = maxf(0.0, (trig_x - feet.x) * dir
						/ float(_player_cfg["run_speed"])) \
						+ drop_time
			var landed_r := Rect2(float(h["x"]), FLOOR_Y - pil_h,
					float(h["w"]), pil_h)
			# P6 fix: the takeoff ground is the ground under the
			# pillar, not the stance ground. D06S5's floor is
			# segmented (solid/dashed/solid/falling/solid): the
			# stance ground (the falling platform [620,640,120,20])
			# ends at 740 while the pillar takeoff window sits at
			# ~865 on the floor slab [740,640,540,80], so the
			# stance ground made the window empty and the planner
			# stayed disabled (hero died greedily on the 800
			# spikes). The takeoff is ~35 px before the pillar,
			# so the pillar's own ground is the takeoff ground;
			# fall back to the stance ground when the pillar
			# stands over a gap.
			var near_x: float = landed_r.position.x if dir > 0.0 \
					else landed_r.position.x + landed_r.size.x
			var ground_r: Rect2 = _ground_rect_at(near_x, feet.y,
					solids)
			if ground_r.size.x <= 0.0:
				ground_r = _ground_rect_at(feet.x, feet.y, solids)
			var safe: bool = false
			if ground_r.size.x > 0.0:
				var cwin: Dictionary = _column_window(landed_r,
						feet.y, dir, ground_r)
				if bool(cwin.get("ok", false)):
					# Earliest takeoff the window allows, in
					# travel order; the pick can only take off
					# at or after the window, never before it,
					# so the window edge is the conservative
					# arrival time. The 0.02 s margin covers the
					# one-frame slop between the autopilot's
					# trigger record and the game's own trigger
					# detection -- nothing more is needed:
					# t_land already OVERSTATES the remaining
					# drop (the trigger is recorded up to a
					# frame late), and the jump can only fire
					# late (first step past the takeoff), never
					# early. A bigger margin strands the hero
					# (D06S5V1: landed 9.8 px / 0.04 s short of
					# the window with the pillar already down).
					var edge: float = float(cwin["lo"]) \
							if dir > 0.0 else float(cwin["hi"])
					var t_takeoff: float = maxf(0.0,
							(edge - feet.x) * dir
							/ float(_player_cfg["run_speed"]))
					safe = t_takeoff >= t_land + 0.02
			if not safe:
				return {"ok": false}
			landed_pillars.append(landed_r)
		elif typ0 == "saw" and (h.has("path") or h.has("swing")):
			# P6: disable only when the disc's ACTUAL swept box can
			# meet a body the planner could put there. The old
			# full-circle reach for swing saws (pivot +/- reach)
			# disabled the planner for the whole approach (D08S3:
			# the 12-degree swing at 1080 sweeps x 1033..1127 but
			# the circle claimed 818..1342, killing the stair
			# plans while the hero was still at x~600), and a disc
			# far above the hero's jump apex (D08S4/S5: disc bottom
			# y~436, apex body-top y~544 from the floor) can never
			# be hit at all. Swept box: 13-sample arc for swing
			# (the checker's sampling), segment bbox for path.
			# Body band: apex body-top (feet.y - 57 rise - 39
			# height) widened by one mount (45) for followup
			# flights, down to the deepest drop landing in one
			# flight (feet.y + 220). The planner re-checks every
			# 24 px, so the disable re-engages as the saw enters
			# the band.
			var bx0: float
			var bx1: float
			var by0: float
			var by1: float
			if h.has("path"):
				var pth: Dictionary = h["path"]
				var prr: float = float(h["r"])
				bx0 = minf(float(h["x"]), float(pth["x2"])) - prr
				bx1 = maxf(float(h["x"]), float(pth["x2"])) + prr
				by0 = minf(float(h["y"]), float(pth["y2"])) - prr
				by1 = maxf(float(h["y"]), float(pth["y2"])) + prr
			else:
				var s0: Dictionary = h["swing"]
				var piv := Vector2(float(s0["pivot_x"]),
						float(s0["pivot_y"]))
				var off: Vector2 = Vector2(float(h["x"]),
						float(h["y"])) - piv
				var half_arc: float = deg_to_rad(
						float(s0["arc_deg"])) * 0.5
				var srr: float = float(h["r"])
				bx0 = 1e9
				bx1 = -1e9
				by0 = 1e9
				by1 = -1e9
				for k in range(13):
					var ang: float = -half_arc + 2.0 * half_arc \
							* float(k) / 12.0
					var c: Vector2 = piv + off.rotated(ang)
					bx0 = minf(bx0, c.x - srr)
					bx1 = maxf(bx1, c.x + srr)
					by0 = minf(by0, c.y - srr)
					by1 = maxf(by1, c.y + srr)
			var band_top: float = feet.y - 141.0
			var band_bot: float = feet.y + 220.0
			var x_hit: bool = (dir > 0.0 and bx1 > feet.x \
						and bx0 < feet.x + PLAN_HORIZON) \
					or (dir < 0.0 and bx0 < feet.x \
						and bx1 > feet.x - PLAN_HORIZON)
			var y_hit: bool = by1 > band_top and by0 < band_bot
			# Stage 1 (§2.1): timed-saw mode, not planner-off.
			if x_hit and y_hit:
				timed_saws.append(h)
	var lethal: Array = []
	for h in level["hazards"]:
		var typ: String = str(h.get("type", ""))
		if typ == "dotted_line":
			continue
		if typ == "hanging_pillar":
			# P6: a triggered pillar proven landed (see the disable
			# loop above) is a static column in the planner's
			# lethal set -- kind spiked_column, so the planner
			# windows it with _column_window and plans over it
			# (D06/D24/D25). Periodic pillars and unlanded
			# triggered pillars stay excluded: their drop is still
			# the greedy wait's business. Pillar x values are
			# unique within a level, so the x match is exact.
			for pr in landed_pillars:
				if absf(float(pr.position.x) - float(h["x"])) < 0.5:
					var lr := Rect2(pr.position.x - PLAN_MARGIN,
							pr.position.y - PLAN_MARGIN,
							pr.size.x + 2.0 * PLAN_MARGIN,
							pr.size.y + 2.0 * PLAN_MARGIN)
					if lr.position.x + lr.size.x >= hx_lo \
							and lr.position.x <= hx_hi:
						lethal.append({"rect": pr, "land_rect": lr,
								"kind": "spiked_column"})
			continue
		if typ == "saw" and (h.has("path") or h.has("swing")):
			# Stage 1 (§2.1): a timed circle in the planner's
			# lethal set, sampled per frame by _plan_flight via
			# _shape_hits_rect_at. In-flight radius is the REAL r
			# (the game's kills() test is closest-distance < r,
			# no margin, same rule as static saws); land_radius
			# (r + PLAN_MARGIN) guards only the landing check.
			# This is a DIFFERENT collection from _lethal_shapes'
			# {"centre", "timed"} entries (used by greedy sensing
			# in _decide); do not conflate the two key shapes.
			lethal.append({"saw": h, "radius": float(h["r"]),
					"land_radius": float(h["r"]) + PLAN_MARGIN,
					"timed": true, "kind": "saw_moving"})
			continue
		if typ == "spikes" or typ == "spiked_column":
			# REAL rect for takeoff/standing/flight checks; the 4px
			# margin lives ONLY on the landing rect (land_rect).
			var real := Rect2(float(h["x"]), float(h["y"]),
					float(h["w"]), float(h["h"]))
			var lr := Rect2(float(h["x"]) - PLAN_MARGIN,
					float(h["y"]) - PLAN_MARGIN,
					float(h["w"]) + 2.0 * PLAN_MARGIN,
					float(h["h"]) + 2.0 * PLAN_MARGIN)
			if lr.position.x + lr.size.x >= hx_lo \
					and lr.position.x <= hx_hi:
				# Round 4: carry the hazard kind so the planner
				# can tell a spiked_column (column window +
				# blocked_by) from a spikes strip (strip/chain
				# window) in _plan_required_runup.
				lethal.append({"rect": real, "land_rect": lr,
						"kind": typ})
		elif typ == "saw":
			var c := Vector2(float(h["x"]), float(h["y"]))
			if c.x + float(h["r"]) >= hx_lo \
					and c.x - float(h["r"]) <= hx_hi:
				# P5: the planner's flight/standing checks use
				# the REAL disc radius (the game's kills() test
				# is closest-distance < r, no margin). The old
				# r + PLAN_MARGIN erased the only crossing
				# takeoffs for floor saws (D03S1V2: the late
				# window [414, 415] grazes at 27 px from a
				# 24 px disc -- real-clear by 3 px, margin-
				# rejected) and truncated _plan_candidates at
				# stances the game accepts. The margin survives
				# ONLY as "land_radius" for the landing check
				# in _plan_flight, where it guards the
				# landing-position model error.
				lethal.append({"centre": c,
						"radius": float(h["r"]),
						"land_radius": float(h["r"]) + PLAN_MARGIN})
	return {"ok": true, "lethal": lethal, "solids": solids,
			"timed": timed, "flight_solids": flight_solids,
			"timed_saws": timed_saws, "landed_pillars": landed_pillars}


func _plan_trajectory() -> Dictionary:
	var g: float = float(_player_cfg["gravity"])
	var vy: float = float(_player_cfg["jump_velocity"])
	var maxfall: float = float(_player_cfg["max_fall_speed"])
	var offs: Array = []
	var falling: Array = []
	var off: float = 0.0
	# Door 5 D7-D2: super-launch trajectory (L024 only) -- mirrors
	# player.gd exactly: constant-velocity fast rise until launch_rise
	# px risen (final frame clamped to the cap), then vy = 0 and normal
	# gravity to max_fall. Frame 0 moves at the full launch velocity
	# (no gravity first frame), same as the runtime and the launch
	# probe -- and the jump frame's own step IS charged against the
	# cap (player.gd fix: _launch_left = launch_rise + vy * DT).
	if not _launch_cfg.is_empty() \
			and float(_launch_cfg.get("launch_rise", 0.0)) > 0.0:
		var lv_vy: float = float(_launch_cfg.get("jump_velocity", vy))
		var left: float = float(_launch_cfg["launch_rise"])
		vy = lv_vy
		for f in range(PLAN_MAX_FRAMES):
			if left > 0.0:
				var step: float = -vy * PLAN_DT
				if step >= left:
					vy = -left / PLAN_DT
					left = 0.0
				else:
					left -= step
				off += vy * PLAN_DT
				offs.append(off)
				falling.append(false)
				if left <= 0.0:
					vy = 0.0
				continue
			vy = minf(vy + g * PLAN_DT, maxfall)
			off += vy * PLAN_DT
			offs.append(off)
			falling.append(vy > 0.0)
			if off > 220.0:
				break
		return {"offs": offs, "falling": falling}
	for f in range(PLAN_MAX_FRAMES):
		if f > 0:
			vy = minf(vy + g * PLAN_DT, maxfall)
		off += vy * PLAN_DT
		offs.append(off)
		falling.append(vy > 0.0)
		if off > 220.0:
			break
	return {"offs": offs, "falling": falling}


func _plan_dx(vx0: float, dir: float, cache: Dictionary) -> Dictionary:
	var key: int = int(round(vx0))
	if cache.has(key):
		return cache[key]
	# Instant game player (player.gd): velocity.x = dir * run_speed
	# every frame; no accel ramp. vx0 is irrelevant to the motion and
	# survives only in the cache key / signature.
	var speed: float = float(_player_cfg["run_speed"])
	var vx: float = dir * speed
	var dxs: Array = []
	var vxs: Array = []
	var dx: float = 0.0
	for f in range(PLAN_MAX_FRAMES):
		dx += vx * PLAN_DT
		dxs.append(dx)
		vxs.append(vx)
	var res: Dictionary = {"dx": dxs, "vx": vxs}
	cache[key] = res
	return res


func _plan_dx_braked(vx0: float, dir: float, brake_frame: int,
		cache: Dictionary) -> Dictionary:
	# Horizontal motion with the stick released from brake_frame on:
	# velocity is dir * run_speed before, 0 at brake_frame immediately
	# (instant stop -- no decay). Vertical motion is unchanged
	# (shared trajectory). brake_frame is the count of full-speed
	# frames before release.
	var key: String = "%d:%d" % [int(round(vx0)), brake_frame]
	if cache.has(key):
		return cache[key]
	var speed: float = float(_player_cfg["run_speed"])
	var dxs: Array = []
	var vxs: Array = []
	var dx: float = 0.0
	for f in range(PLAN_MAX_FRAMES):
		var vx: float = dir * speed if f < brake_frame else 0.0
		dx += vx * PLAN_DT
		dxs.append(dx)
		vxs.append(vx)
	var res: Dictionary = {"dx": dxs, "vx": vxs}
	cache[key] = res
	return res


func _plan_flight(x0: float, y0: float, traj: Dictionary,
		horiz: Dictionary, lethal: Array, solids: Array,
		t0: float = -1.0, timed: Array = [],
		flight_solids: Array = [], mount_p: Dictionary = {},
		_clipped: bool = false) -> Dictionary:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	# Mutable copies: ceiling clipping (below) rebuilds the
	# trajectory from the bump frame with vy = 0.
	var offs: Array = (traj["offs"] as Array).duplicate()
	var falling: Array = (traj["falling"] as Array).duplicate()
	var dxs: Array = horiz["dx"]
	var vxs: Array = horiz["vx"]
	var n: int = mini(offs.size(), dxs.size())
	var start_t: float = _elapsed if t0 < 0.0 else t0
	var prev_feet: float = y0
	for f in range(n):
		var x: float = x0 + float(dxs[f])
		var feet: float = y0 + float(offs[f])
		var rect := Rect2(x - hw, feet - ph, 2.0 * hw, ph)
		# Stage 1 (§2.2): the time is computed BEFORE the lethal
		# test (it used to be computed after it, so the test was
		# time-blind). Timed circles are sampled at this frame's
		# t; static shapes test identically to before.
		var t: float = start_t + float(f) * PLAN_DT
		for shape in lethal:
			if _shape_hits_rect_at(shape, rect, t):
				return {"ok": false, "fail_frame": f}
		# Timed rects (moving platforms) are solid for this
		# flight frame, sampled at the frame's time t.
		var landable: Array = []
		landable.append_array(solids)
		var blocking: Array = []
		blocking.append_array(solids)
		blocking.append_array(flight_solids)
		for tp in timed:
			var tr: Dictionary = _timed_rect_at(tp, t)
			if bool(tr["solid"]):
				var trr: Rect2 = tr["rect"]
				landable.append(trr)
				# Vertical-mount verification (L014): the target
				# mover's 16 px face is a slide-up, not a wall --
				# the game resolves the mount (probe-proven), so
				# the flight's blocking test must not reject the
				# mount for touching that face. The landing test
				# above is still the arbiter: the flight must
				# cross the mover's top plane over its span.
				# Only the named mount platform is exempt.
				if not mount_p.is_empty() and _same_mover(tp, mount_p):
					continue
				blocking.append(trr)
		if bool(falling[f]):
			for r in landable:
				var rr: Rect2 = r
				var top: float = rr.position.y
				# Crossing-point landing test (Round 4): the body
				# lands on a top face only if it overlaps the
				# solid at the moment its feet cross the top
				# plane (linear interpolation between the
				# previous and current frame). The physics engine
				# collides on the swept shape, but a swept
				# INTERVAL overstates the overlap: it also counts
				# a corner the body reaches only AFTER falling
				# below the top, which the game resolves as a
				# wall hit, not a floor landing (D15S2 mover-2
				# exit: the sweep overlapped the solid by 0.97 px
				# at feet 604.4, 4.4 px below its top, so the
				# planner "landed" the flight at 1033.5 while the
				# game slid the hero down the solid's left face
				# to its death at 1036.5). The old endpoint-centre
				# test (x within [span - 6, span + 6]) missed the
				# other side of the same coin (D02S4V1: hop from
				# 272.5, endpoint 369.7, 9.7 px past block 1's
				# edge at 360, but the f=22 rect overlapped the
				# block by 1.85 px -- the game grants is_on_floor()
				# for exactly one frame there). The crossing x
				# catches the lip (crossing x ~365.7, rect
				# overlaps the block by 1.8 px) and rejects the
				# corner clip (crossing x ~1025.4, rect ends
				# 7.1 px short of the solid).
				var px: float = x if f == 0 \
						else x0 + float(dxs[f - 1])
				var alpha: float = clampf((top - prev_feet) \
						/ maxf(0.001, feet - prev_feet), 0.0, 1.0)
				var cross_x: float = px + (x - px) * alpha
				if prev_feet <= top + 1.0 and feet >= top \
						and cross_x - hw < rr.position.x + rr.size.x \
						and cross_x + hw > rr.position.x:
					var land_rect := Rect2(x - hw, top - ph, 2.0 * hw, ph)
					for shape2 in lethal:
						# Landing check uses the MARGINED rect only
						# for rect hazards, and the MARGINED disc
						# (land_radius) for saws: a landing must
						# keep 4 px clear of the disc, while the
						# in-flight check uses the real radius
						# (P5: the margin erased the only crossing
						# takeoffs for floor saws). Stage 1: a
						# timed disc's centre is evaluated at this
						# frame's t, not at its rest centre.
						var lshape: Dictionary = shape2
						if shape2.has("land_rect"):
							lshape = {"rect": shape2["land_rect"]}
						elif shape2.has("saw"):
							lshape = {"saw": shape2["saw"],
									"radius": shape2["land_radius"]}
						elif shape2.has("land_radius"):
							lshape = {"centre": shape2["centre"],
									"radius": shape2["land_radius"]}
						if _shape_hits_rect_at(lshape, land_rect, t):
							return {"ok": false, "fail_frame": f}
					for r2 in solids:
						var rr2: Rect2 = r2
						if rr2 != rr and rr2.intersects(land_rect):
							return {"ok": false, "fail_frame": f}
					# P5 lip slide (D11S5V1, D02S2): the crossing
					# test grants a landing whose rect overlaps
					# the solid by only a couple of px (a lip),
					# but the game slides the hero TWO frames
					# past the planner's crossing x before the
					# floor check fails -- the hero's ACTUAL
					# stance is 8.1 px past the predicted
					# land_x, and from there the followup finds
					# no grounded stance at all (D11S5V1: sim
					# 920.5, game 928.6, grounded range ends
					# 927.5; the hero then falls onto the
					# spikes). When the crossing overlap is under
					# half the hero width (7.5 px), shift the
					# granted land_x two frames in the travel
					# direction so every downstream check
					# (usefulness, followup, pick) is evaluated
					# from where the hero really ends up. A solid
					# landing (overlap >= 7.5 px) is untouched; a
					# lip the game grants for one frame (D02S4V1,
					# 1.85 px) still counts, just from its slid
					# position.
					var overlap: float = minf(cross_x + hw,
							rr.position.x + rr.size.x) \
							- maxf(cross_x - hw, rr.position.x)
					var land_x2: float = x
					# Only slide a landing the hero is still
					# RUNNING into (land_vx != 0): a braked
					# flight stops dead on the lip (no momentum
					# to carry it past the edge), so its landing
					# is where the sim says it is. Sliding a
					# braked lip landing broke D08S2/D22S5/
					# D30S2/D30S4, whose routes land braked on
					# step lips and jump again from the one-frame
					# floor (D02S4V1 pattern).
					if overlap < 7.5 and absf(float(vxs[f])) > 0.0:
						var dir_s: float = 1.0
						for d in dxs:
							if float(d) != 0.0:
								dir_s = 1.0 if float(d) > 0.0 else -1.0
								break
						land_x2 = x + dir_s * 8.1
					return {"ok": true, "land_x": land_x2, "land_y": top,
							"land_vx": float(vxs[f]), "land_frame": f,
							"land_rect": rr}
		for r in blocking:
			if (r as Rect2).intersects(rect):
				# P5 ceiling clip (head bump): a solid whose
				# bottom is well above the takeoff ground line
				# is a ceiling, not a wall. The real game zeroes
				# vy on the head hit and the hero falls back --
				# the flight continues, clipped, and can still
				# clear a low strip (D15S3/D16S2/D27S3: floor
				# y520, beam bottom y436, full-jump head at
				# y424 -- every flight was rejected, though a
				# clipped jump still rises 45 px, far above the
				# 10 px teeth). Rebuild the trajectory from the
				# bump frame with vy = 0 and re-simulate. A wall
				# (bottom at/below the ground line) still fails.
				if not _clipped and not bool(falling[f]) \
						and (r as Rect2).position.y \
								+ (r as Rect2).size.y <= y0 - 30.0:
					var new_offs: Array = offs.slice(0, f)
					var new_falling: Array = falling.slice(0, f)
					var vy2: float = 0.0
					var off2: float = float(offs[f - 1]) if f > 0 \
							else 0.0
					var g2: float = float(_player_cfg["gravity"])
					var mf2: float = float(
							_player_cfg["max_fall_speed"])
					for k in range(f, n):
						if k == f:
							new_offs.append(off2)
							new_falling.append(false)
						else:
							vy2 = minf(vy2 + g2 * PLAN_DT, mf2)
							off2 += vy2 * PLAN_DT
							new_offs.append(off2)
							new_falling.append(vy2 > 0.0)
					return _plan_flight(x0, y0,
							{"offs": new_offs,
									"falling": new_falling},
							horiz, lethal, solids, t0, timed,
							flight_solids, mount_p, true)
				return {"ok": false, "fail_frame": f}
		if feet > FALL_DEATH_Y:
			return {"ok": false, "fail_frame": f}
		prev_feet = feet
	return {"ok": false, "fail_frame": n}


func _plan_candidates(x0: float, y0: float, vx0: float, dir: float,
		lethal: Array, solids: Array, timed: Array = [],
		t_now: float = -1.0, skip_timed_stance: bool = false) -> Array:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var speed: float = float(_player_cfg["run_speed"])
	var step: float = speed * PLAN_DT  # 4.05 px/frame, from step 1
	var now: float = _elapsed if t_now < 0.0 else t_now
	var out: Array = []
	var x: float = x0
	for k in range(90):
		var rect := Rect2(x - hw, y0 - ph, 2.0 * hw, ph)
		var bad: bool = false
		for shape in lethal:
			# Stage 1 (§2.3): a timed disc is tested at the
			# ARRIVAL time (now + travel at 243 px/s), not at
			# its rest centre -- a stance clear now may be
			# lethal when the hero gets there, and vice versa.
			# skip_timed_stance is solver-only: the run-in
			# solver departs at t_dep, so a stance's arrival
			# time depends on the (takeoff, t_dep) combo being
			# tested, not on an immediate run from `now`; the
			# per-combo flight sim (frame 0 tests the takeoff
			# rect against the disc at t_take) is the arbiter
			# there instead. Static shapes keep the old test.
			if shape.has("saw"):
				if skip_timed_stance:
					continue
				var t_arrive: float = now + absf(x - x0) / speed
				if _shape_hits_rect_at(shape, rect, t_arrive):
					bad = true
					break
			elif _shape_hits_rect(shape, rect):
				bad = true
				break
		if not bad:
			for r in solids:
				if (r as Rect2).intersects(rect):
					bad = true
					break
		if bad:
			break
		# Grounded = the hero RECT still overlaps the ground
		# (centre within [x - hw, x + w + hw]), not centre-within-
		# span: the game grants is_on_floor() for exactly one frame
		# on an edge lip (D02S4V1: 1.8 px overlap), and a planned
		# takeoff from that lip frame is valid. The same lip rule
		# bounds the column window's takeoff-ground constraint
		# (P3: step ends at 560, last lip takeoff 564.1).
		var grounded: bool = false
		for r in solids:
			var rr: Rect2 = r
			if absf(rr.position.y - y0) <= 3.0 \
					and x >= rr.position.x - hw \
					and x <= rr.position.x + rr.size.x + hw:
				grounded = true
				break
		if not grounded:
			for tp in timed:
				var tr: Dictionary = _timed_rect_at(tp, now)
				if not bool(tr["solid"]):
					continue
				var trr: Rect2 = tr["rect"]
				if absf(trr.position.y - y0) <= 3.0 \
						and x >= trr.position.x - hw \
						and x <= trr.position.x + trr.size.x + hw:
					grounded = true
					break
		if not grounded:
			break
		out.append({"x": x, "vx": dir * speed, "step_back": false})
		if absf(x - x0) >= PLAN_MAX_TAKEOFF_AHEAD:
			break
		x += dir * step
	# Lane P: step-back takeoffs — up to 2 lattice steps (8.1 px)
	# BEHIND the stance, same per-stance checks. A jump can land
	# just past the next obstacle's takeoff window (L140: the strip
	# jump lands at 284.65, 3.45 px past the column window
	# [265.71, 281.17]); the hero then steps back one frame and
	# jumps from inside the window. The direct braked landing in
	# the window is margin-blocked (land_rect is the strip + 4 px),
	# but the step-back landing is margin-safe and the standing /
	# flight checks use the REAL rect, so the chain is valid.
	# The hero reverses instantly in the game (no accel ramp), so
	# a 1–2 frame step-back is physically real. Marked step_back
	# so _decide walks back to the takeoff instead of firing
	# immediately (its one-sided _plan_reached would fire at the
	# landing stance).
	var bx: float = x0 - step
	for _bi in range(2):
		var brect := Rect2(bx - hw, y0 - ph, 2.0 * hw, ph)
		var bbad: bool = false
		for shape in lethal:
			if shape.has("saw"):
				if skip_timed_stance:
					continue
				var t_arrive_b: float = now + absf(bx - x0) / speed
				if _shape_hits_rect_at(shape, brect, t_arrive_b):
					bbad = true
					break
			elif _shape_hits_rect(shape, brect):
				bbad = true
				break
		if not bbad:
			for r in solids:
				if (r as Rect2).intersects(brect):
					bbad = true
					break
		if bbad:
			break
		var bgrounded: bool = false
		for r in solids:
			var rr: Rect2 = r
			if absf(rr.position.y - y0) <= 3.0 \
					and bx >= rr.position.x - hw \
					and bx <= rr.position.x + rr.size.x + hw:
				bgrounded = true
				break
		if not bgrounded:
			for tp in timed:
				var tr: Dictionary = _timed_rect_at(tp, now)
				if not bool(tr["solid"]):
					continue
				var trr: Rect2 = tr["rect"]
				if absf(trr.position.y - y0) <= 3.0 \
						and bx >= trr.position.x - hw \
						and bx <= trr.position.x + trr.size.x + hw:
					bgrounded = true
					break
		if not bgrounded:
			break
		out.append({"x": bx, "vx": dir * speed, "step_back": true})
		bx -= step
	return out


func _plan_next_entry(land_x: float, land_y: float, lethal: Array,
		solids: Array, dir: float, door_x: float,
		t: float = -1.0) -> float:
	# Nearest hard entry ahead in `dir`. Entries beyond the door, and
	# unmountable tops (>57px above land_y) that do not reach the
	# ground line, never generate an entry -- so a landing past the
	# last spike yields 1e9/-1e9 and the _plan_pick shortcut fires.
	# The right wall (1232,150) is excluded by the door rule.
	# Stage 1 (§2.4): `t` is the time the entry is evaluated at
	# (default _elapsed, preserving all existing callers); a timed
	# disc's entry uses its centre at t, not its rest centre.
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var tt: float = _elapsed if t < 0.0 else t
	var best: float = 1e9 if dir > 0.0 else -1e9
	for shape in lethal:
		if shape.has("rect"):
			var r: Rect2 = shape["rect"]
			if r.position.y + r.size.y > land_y - ph \
					and r.position.y < land_y:
				if land_y - r.position.y > 57.0 \
						and r.position.y + r.size.y <= land_y - 39.0:
					continue
				var e: float = r.position.x - hw if dir > 0.0 \
						else r.position.x + r.size.x + hw
				if dir > 0.0:
					if e > door_x - 18.0:
						continue
					if e > land_x - 28.0:
						best = minf(best, e)
				else:
					if e < door_x + 18.0:
						continue
					if e < land_x + 28.0:
						best = maxf(best, e)
		else:
			var c: Vector2
			var rad: float
			if shape.has("saw"):
				c = _saw_centre(shape["saw"], tt)
				rad = float(shape["radius"])
			else:
				c = shape["centre"]
				rad = float(shape["radius"])
			if c.y + rad > land_y - ph and c.y - rad < land_y:
				if land_y - (c.y - rad) > 57.0 \
						and c.y + rad <= land_y - 39.0:
					continue
				var e2: float = c.x - rad - hw if dir > 0.0 \
						else c.x + rad + hw
				if dir > 0.0:
					if e2 > door_x - 18.0:
						continue
					if e2 > land_x - 28.0:
						best = minf(best, e2)
				else:
					if e2 < door_x + 18.0:
						continue
					if e2 < land_x + 28.0:
						best = maxf(best, e2)
	for r in solids:
		var rr: Rect2 = r
		if rr.position.y < land_y - 8.0 \
				and rr.position.y + rr.size.y > land_y - ph:
			if land_y - rr.position.y > 57.0 \
					and rr.position.y + rr.size.y <= land_y - 39.0:
				continue
			var e3: float = rr.position.x - hw if dir > 0.0 \
					else rr.position.x + rr.size.x + hw
			if dir > 0.0:
				if e3 > door_x - 18.0:
					continue
				if e3 > land_x - 28.0:
					best = minf(best, e3)
			else:
				if e3 < door_x + 18.0:
					continue
				if e3 < land_x + 28.0:
					best = maxf(best, e3)
	return best


# NOTE (v3): the 170.0 vertical window below is a conservative
# planner-engagement window retained unchanged from v2. Wider is
# safe (the planner simulates the exact trajectory and only takes
# over when a plan is feasible); shrinking it to the new rise would
# be a behaviour change beyond the constant repoints, so it stays
# pending a Lead decision. See the Round 1 report, deferred sites.
func _plan_engaged(feet: Vector2, lethal: Array, solids: Array,
		dir: float, timed: Array = []) -> bool:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var a_lo: float = feet.x if dir > 0.0 else feet.x - PLAN_HORIZON
	var a_hi: float = feet.x + PLAN_HORIZON if dir > 0.0 else feet.x
	for shape in lethal:
		if shape.has("rect"):
			var r: Rect2 = shape["rect"]
			if r.position.x - hw <= a_hi \
					and r.position.x + r.size.x + hw >= a_lo \
					and r.position.y + r.size.y >= feet.y - 170.0 \
					and r.position.y <= feet.y + 200.0:
				return true
		else:
			# Stage 1: a timed disc engages at its CURRENT centre
			# (rest centre would engage/disengage on a disc that
			# is not there yet, or miss one that is).
			var c: Vector2
			var rad: float
			if shape.has("saw"):
				c = _saw_centre(shape["saw"], _elapsed)
				rad = float(shape["radius"])
			else:
				c = shape["centre"]
				rad = float(shape["radius"])
			if c.x - rad - hw <= a_hi \
					and c.x + rad + hw >= a_lo \
					and c.y + rad >= feet.y - 170.0 \
					and c.y - rad <= feet.y + 200.0:
				return true
	for r in solids:
		var rr: Rect2 = r
		if rr.position.y < feet.y - 8.0 \
				and rr.position.y + rr.size.y > feet.y - ph \
				and rr.position.x - hw <= a_hi \
				and rr.position.x + rr.size.x + hw >= a_lo:
			return true
	var seen_gap: bool = false
	var x: float = feet.x + dir * 12.0
	var end_x: float = feet.x + dir * (PLAN_HORIZON + 120.0)
	while (dir > 0.0 and x <= end_x) or (dir < 0.0 and x >= end_x):
		var g: bool = false
		for r in solids:
			var rr2: Rect2 = r
			if absf(rr2.position.y - feet.y) <= 3.0 \
					and x >= rr2.position.x \
					and x <= rr2.position.x + rr2.size.x:
				g = true
				break
		if not g:
			for tp in timed:
				var tr: Dictionary = _timed_rect_at(tp, _elapsed)
				if not bool(tr["solid"]):
					continue
				var trr: Rect2 = tr["rect"]
				if absf(trr.position.y - feet.y) <= 3.0 \
						and x >= trr.position.x \
						and x <= trr.position.x + trr.size.x:
					g = true
					break
		if not g:
			seen_gap = true
		elif seen_gap:
			return true
		x += dir * 12.0
	return false


# Lane P (v1.0.9): memoised wrapper. The runup need is deterministic
# given (land_x, land_y, dir, t_land) inside one _compute_plan call:
# lethal/solids/traj/door/timed/flight_solids are fixed there and
# _elapsed is fixed within one frame, and `cache` is created fresh
# per _compute_plan (never shared across geometries). The unmemoised
# saw branch re-simulates up to 90 flights per stance; _plan_pick
# calls it once per followup candidate, so one _compute_plan on
# L211 ran 2,236 runups / ~200k flights (~4 s a call, effectively
# hanging the level). The memo returns the identical value and
# restores _last_blocked_by exactly as the unmemoised call left it
# (diagnostic only; it never affects pass/fail). No decision changes.
func _plan_required_runup(land_x: float, land_y: float, lethal: Array,
		solids: Array, traj: Dictionary, cache: Dictionary,
		dir: float, door_x: float, t_land: float = -1.0,
		timed: Array = [], flight_solids: Array = []) -> float:
	var rk: String = "runup|" + str(land_x) + "|" + str(land_y) \
			+ "|" + str(dir) + "|" \
			+ str(int(round(t_land * 60.0)) if t_land >= 0.0 else -1)
	if cache.has(rk):
		var rm: Dictionary = cache[rk]
		var rb: String = str(rm.get("blocked", ""))
		if rb != "":
			_last_blocked_by = rb
		return float(rm["need"])
	var before: String = _last_blocked_by
	var need: float = _plan_required_runup_inner(land_x, land_y,
			lethal, solids, traj, cache, dir, door_x, t_land, timed,
			flight_solids)
	var after: String = _last_blocked_by
	cache[rk] = {"need": need,
			"blocked": after if after != before else ""}
	return need


func _plan_required_runup_inner(land_x: float, land_y: float, lethal: Array,
		solids: Array, traj: Dictionary, cache: Dictionary,
		dir: float, door_x: float, t_land: float = -1.0,
		timed: Array = [], flight_solids: Array = []) -> float:
	# Ground distance a stance needs before the next hard obstacle.
	# Returns 0 when nothing hard lies ahead, and 1e9 when the
	# obstacle cannot be cleared from this ground level.
	var entry: float = _plan_next_entry(land_x, land_y, lethal, solids,
			dir, door_x, t_land)
	if _plan_entry_none(entry, dir):
		return 0.0
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var step: float = float(_player_cfg["run_speed"]) * PLAN_DT
	# Strip run-up is WINDOW-based: at least one frame-aligned
	# takeoff (4.05px grid from the landing) must exist inside the
	# strip's applicable takeoff window -- the CHAIN window when
	# this strip is the first of a chained pair, else the single-
	# strip window. Round 4 dir<0 fix: the old code only searched
	# forward from land_x, so for dir < 0 it returned 1e9 whenever
	# land_x was past the window (i.e. always), killing every
	# leftward chained-strip plan (D29S1 0/3 in R3).
	for shape in lethal:
		if not shape.has("rect"):
			continue
		if str(shape.get("kind", "")) == "spiked_column":
			continue
		var r: Rect2 = shape["rect"]
		if absf(r.position.y + r.size.y - land_y) > 14.0:
			continue
		# Lane P: walk-under — a strip whose bottom clears the
		# hero's head (hanging teeth) needs no runup; the hero
		# runs under it. Ground strips never meet this (their
		# bottom is the ground line itself).
		if r.position.y + r.size.y <= land_y - ph:
			continue
		var e: float = r.position.x - hw if dir > 0.0 \
				else r.position.x + r.size.x + hw
		var at_entry: bool = (e > land_x - 28.0 and e <= entry + 12.0) \
				if dir > 0.0 \
				else (e < land_x + 28.0 and e >= entry - 12.0)
		if not at_entry:
			continue
		var win: Dictionary = _strip_applicable_window(lethal, r,
				land_y, dir, traj)
		if not bool(win.get("ok", false)):
			_last_blocked_by = str(win.get("blocked_by",
					"strip_no_window"))
			return 1e9
		var lo: float = float(win["lo"])
		var hi: float = float(win["hi"])
		var first: float = land_x
		if dir > 0.0:
			if lo > land_x:
				first = land_x + ceil((lo - land_x) / step) * step
			if first <= hi:
				return first - land_x
		else:
			if hi < land_x:
				first = land_x - ceil((land_x - hi) / step) * step
			if first >= lo:
				return land_x - first
		_last_blocked_by = "strip_no_lattice_point"
		return 1e9
	# Column run-up is COLUMN-WINDOW-based (Round 4): when the
	# next hard obstacle is a spiked column, the stance needs a
	# lattice takeoff inside the column window (landing-past +
	# takeoff-ground). The old rise-only path returned 0.0 when
	# h_req = 0 (column top level with the stance, e.g. P3 from
	# the step top), which is vacuous -- the planner then took the
	# earliest candidate takeoff and died on the column. Landing-
	# past governs instead; the greedy earliest-takeoff path is
	# suppressed here.
	for shape in lethal:
		if not shape.has("rect"):
			continue
		if str(shape.get("kind", "")) != "spiked_column":
			continue
		var c: Rect2 = shape["rect"]
		# Lane P: walk-under column — its bottom clears the
		# hero's head (hanging spiked column), so the hero runs
		# under it; no column window, no runup.
		if c.position.y + c.size.y <= land_y - ph:
			continue
		var ce: float = c.position.x - hw if dir > 0.0 \
				else c.position.x + c.size.x + hw
		var at_entry_c: bool = (ce > land_x - 28.0 \
						and ce <= entry + 12.0) if dir > 0.0 \
				else (ce < land_x + 28.0 and ce >= entry - 12.0)
		if not at_entry_c:
			continue
		var ground_c: Rect2 = _ground_rect_at(land_x, land_y, solids)
		if ground_c.size.x <= 0.0:
			_last_blocked_by = "column_no_ground"
			return 1e9
		var cwin: Dictionary = _column_window(c, land_y, dir,
				ground_c, traj)
		if not bool(cwin.get("ok", false)):
			_last_blocked_by = str(cwin.get("blocked_by",
					"column_no_window"))
			return 1e9
		var clo: float = float(cwin["lo"])
		var chi: float = float(cwin["hi"])
		var cfirst: float = land_x
		if dir > 0.0:
			if clo > land_x:
				cfirst = land_x + ceil((clo - land_x) / step) * step
			if cfirst <= chi:
				return cfirst - land_x
		else:
			if chi < land_x:
				cfirst = land_x - ceil((land_x - chi) / step) * step
			if cfirst >= clo:
				return land_x - cfirst
		_last_blocked_by = "column_no_lattice_point"
		return 1e9
	# P5 saw branch: the rise-based need below is WRONG for a
	# disc. It models the saw as a flat wall of height
	# land_y - (c.y - rad) at the margined entry plane and
	# demands ~28 px of runup before that plane -- but a jump
	# over a disc can take off 8 px before the disc (D03S1V2:
	# stance 406, crossing takeoff 414, entry dist 22.5 <
	# rise-need 28.35, so every followup was rejected although
	# the game clears it). For a saw, the need is the distance
	# to the first lattice takeoff whose simulated flight
	# actually CROSSES the disc (lands with its rect past the
	# disc's far side). Static saws only: a moving saw never
	# reaches this branch (the planner is disabled inside its
	# horizon, and _plan_geometry excludes moving saws).
	# Stage 1 (§2.4): a moving saw DOES reach this branch now.
	# The timed variant is the DIRECT scan: the runup need is
	# the distance to the FIRST lattice takeoff (from
	# _plan_candidates(land_x, land_y, ..., t_land)) whose
	# simulated flight at its arrival time lands past the
	# disc's far side at the landing time. That is the design's
	# concrete §2.4 spec -- and it is also the only variant
	# that can run here: this branch is called from the plain
	# planner's inner loop (once per candidate landing via
	# _plan_followup_ok), and the full rectangle search
	# (_solve_saw_runin, ~200 ms a call) from here makes a
	# single _compute_plan take minutes on an unpassable level
	# (r30-t16: 217+ solver calls from one _compute_plan, the
	# run never returning). The full solver stays in
	# _compute_plan's saw branch, where it produces the plan
	# that is actually executed; a runup DISTANCE only needs
	# the first crossing takeoff, not the largest-rect centre
	# (which would also overstate the need and reject feasible
	# followups). No recursion risk either way: the direct
	# scan never calls the solver.
	for shape in lethal:
		if shape.has("rect"):
			continue
		if shape.has("saw"):
			var saw2: Dictionary = shape["saw"]
			var rad2: float = float(shape["radius"])
			var c2: Vector2 = _saw_centre(saw2,
					t_land if t_land >= 0.0 else _elapsed)
			var es2: float = c2.x - rad2 - hw if dir > 0.0 \
					else c2.x + rad2 + hw
			var at_entry_s2: bool = (es2 > land_x - 28.0 \
							and es2 <= entry + 12.0) if dir > 0.0 \
					else (es2 < land_x + 28.0 and es2 >= entry - 12.0)
			if not at_entry_s2:
				continue
			if c2.y + rad2 <= land_y - ph or c2.y - rad2 >= land_y:
				continue
			if dir > 0.0 and es2 > door_x - 18.0:
				continue
			if dir < 0.0 and es2 < door_x + 18.0:
				continue
			var step_s2: float = float(_player_cfg["run_speed"]) * PLAN_DT
			var cands_s2: Array = _plan_candidates(land_x, land_y,
					dir * float(_player_cfg["run_speed"]), dir, lethal,
					solids, timed, t_land)
			for cand_s2 in cands_s2:
				var tk2: float = float(cand_s2["x"])
				var k_s2: int = int(round(absf(tk2 - land_x) / step_s2))
				var tt_s2: float = t_land
				if t_land >= 0.0:
					tt_s2 = t_land + float(k_s2) * PLAN_DT
				else:
					tt_s2 = _elapsed + float(k_s2) * PLAN_DT
				var hz_s2: Dictionary = _plan_dx(float(cand_s2["vx"]),
						dir, cache)
				var fl_s2: Dictionary = _plan_flight(tk2, land_y, traj,
						hz_s2, lethal, solids, tt_s2, timed, flight_solids)
				if not bool(fl_s2.get("ok", false)):
					continue
				var cl2: Vector2 = _saw_centre(saw2, tt_s2
						+ float(fl_s2.get("land_frame", 0)) * PLAN_DT)
				var past2: bool = (float(fl_s2["land_x"]) \
								> cl2.x + rad2 + hw) if dir > 0.0 \
						else (float(fl_s2["land_x"]) < cl2.x - rad2 - hw)
				if past2:
					return absf(tk2 - land_x)
			_last_blocked_by = "saw_no_crossing_takeoff"
			return 1e9
		var c: Vector2 = shape["centre"]
		var rad: float = shape["radius"]
		var es: float = c.x - rad - hw if dir > 0.0 \
				else c.x + rad + hw
		var at_entry_s: bool = (es > land_x - 28.0 \
						and es <= entry + 12.0) if dir > 0.0 \
				else (es < land_x + 28.0 and es >= entry - 12.0)
		if not at_entry_s:
			continue
		if c.y + rad <= land_y - ph or c.y - rad >= land_y:
			continue
		if dir > 0.0 and es > door_x - 18.0:
			continue
		if dir < 0.0 and es < door_x + 18.0:
			continue
		var step_s: float = float(_player_cfg["run_speed"]) * PLAN_DT
		var cands_s: Array = _plan_candidates(land_x, land_y,
				dir * float(_player_cfg["run_speed"]), dir, lethal,
				solids, timed, t_land)
		for cand_s in cands_s:
			var tk: float = float(cand_s["x"])
			var k_s: int = int(round(absf(tk - land_x) / step_s))
			var tt_s: float = t_land
			if t_land >= 0.0:
				tt_s = t_land + float(k_s) * PLAN_DT
			else:
				tt_s = _elapsed + float(k_s) * PLAN_DT
			var hz_s: Dictionary = _plan_dx(float(cand_s["vx"]),
					dir, cache)
			var fl_s: Dictionary = _plan_flight(tk, land_y, traj,
					hz_s, lethal, solids, tt_s, timed, flight_solids)
			if not bool(fl_s.get("ok", false)):
				continue
			var past: bool = (float(fl_s["land_x"]) \
							> c.x + rad + hw) if dir > 0.0 \
					else (float(fl_s["land_x"]) < c.x - rad - hw)
			if past:
				return absf(tk - land_x)
		_last_blocked_by = "saw_no_crossing_takeoff"
		return 1e9
	# Rise-based need, ONLY for solid step-ups (and saws/columns):
	# the distance travelled while rising above the obstacle's top.
	var h_req: float = 0.0
	for shape in lethal:
		if shape.has("rect"):
			var r: Rect2 = shape["rect"]
			var e: float = r.position.x - hw if dir > 0.0 \
				else r.position.x + r.size.x + hw
			var at_entry2: bool = (e > land_x - 28.0 and e <= entry + 12.0) \
				if dir > 0.0 \
				else (e < land_x + 28.0 and e >= entry - 12.0)
			if at_entry2 and r.position.y + r.size.y > land_y - ph \
					and r.position.y < land_y:
				if land_y - r.position.y > 57.0 \
						and r.position.y + r.size.y <= land_y - 39.0:
					continue
				if dir > 0.0 and e > door_x - 18.0:
					continue
				if dir < 0.0 and e < door_x + 18.0:
					continue
				h_req = maxf(h_req, land_y - r.position.y)
		else:
			# Stage 1: timed discs never reach the rise proxy --
			# the saw branch above owns them (its runup is the
			# distance to a crossing takeoff, not a rise need).
			if shape.has("saw"):
				continue
			var c: Vector2 = shape["centre"]
			var rad: float = shape["radius"]
			var e2: float = c.x - rad - hw if dir > 0.0 \
				else c.x + rad + hw
			var at_entry3: bool = (e2 > land_x - 28.0 and e2 <= entry + 12.0) \
				if dir > 0.0 \
				else (e2 < land_x + 28.0 and e2 >= entry - 12.0)
			if at_entry3 and c.y + rad > land_y - ph and c.y - rad < land_y:
				if land_y - (c.y - rad) > 57.0 \
						and c.y + rad <= land_y - 39.0:
					continue
				if dir > 0.0 and e2 > door_x - 18.0:
					continue
				if dir < 0.0 and e2 < door_x + 18.0:
					continue
				h_req = maxf(h_req, land_y - (c.y - rad))
	for r in solids:
		var rr: Rect2 = r
		var e3: float = rr.position.x - hw if dir > 0.0 \
				else rr.position.x + rr.size.x + hw
		var at_entry4: bool = (e3 > land_x - 28.0 and e3 <= entry + 12.0) \
				if dir > 0.0 \
				else (e3 < land_x + 28.0 and e3 >= entry - 12.0)
		if at_entry4 and rr.position.y < land_y - 8.0 \
				and rr.position.y + rr.size.y > land_y - ph:
			if land_y - rr.position.y > 57.0 \
					and rr.position.y + rr.size.y <= land_y - 39.0:
				continue
			if dir > 0.0 and e3 > door_x - 18.0:
				continue
			if dir < 0.0 and e3 < door_x + 18.0:
				continue
			h_req = maxf(h_req, land_y - rr.position.y)
	if h_req <= 0.0:
		return 0.0
	# P5 mount window (replaces the old rise+margin formula):
	# the old need = dx to reach rise h_req + 4 px (28.35 px
	# for a 40 px step) conflated the flight's rise distance
	# with the ground runup, and the 4 px margin rejected
	# mounts the exact flight sim clears (D03S2V1: stance
	# 771.3, step face entry 792.5, 21.2 px available -- the
	# flight from 771.3 clears the face, the sim proves it,
	# the proxy said no). The exact condition is a takeoff
	# WINDOW: _rise_span(h_req) gives the takeoff-relative
	# offsets where the trajectory is above the step top, so
	# takeoffs in [entry - x_hi, entry - x_lo] (dir > 0) clear
	# the face; the stance needs only the distance to the
	# first lattice takeoff inside that window (0 when the
	# landing itself is in-window). The frame-exact flight
	# sim in _plan_followup_ok remains the arbiter for the
	# actual clearance; this proxy only asks whether a
	# lattice takeoff exists in the window.
	var span2: Dictionary = _rise_span(h_req, traj)
	if not bool(span2.get("ok", false)):
		_last_blocked_by = "mount_no_rise"
		return 1e9
	var step2: float = float(_player_cfg["run_speed"]) * PLAN_DT
	var wlo: float
	var whi: float
	if dir > 0.0:
		wlo = entry - float(span2["x_hi"])
		whi = entry - float(span2["x_lo"])
	else:
		wlo = entry + float(span2["x_lo"])
		whi = entry + float(span2["x_hi"])
	var first2: float
	if dir > 0.0:
		first2 = land_x + maxf(0.0,
				ceil((wlo - land_x) / step2) * step2)
		if first2 <= whi:
			return first2 - land_x
	else:
		first2 = land_x - maxf(0.0,
				ceil((land_x - whi) / step2) * step2)
		if first2 >= wlo:
			return land_x - first2
	_last_blocked_by = "mount_no_lattice_point"
	return 1e9


# Lane P (v1.0.9): memoised wrapper, same scope/guarantee as
# _plan_required_runup above. _plan_pick calls this once per
# feasible candidate (up to ~90), and each call re-scans every
# followup candidate's flight; distinct (land_x, land_y, land_vx,
# t_land) stances per _compute_plan are few, so the memo collapses
# the repeated work. Returns the identical bool; restores
# _last_blocked_by exactly as the unmemoised call left it.
func _plan_followup_ok(land_x: float, land_y: float, land_vx: float,
		dir: float, traj: Dictionary, cache: Dictionary, lethal: Array,
		solids: Array, door_x: float, t_land: float = -1.0,
		timed: Array = [], flight_solids: Array = []) -> bool:
	var fk: String = "followup|" + str(land_x) + "|" + str(land_y) \
			+ "|" + str(land_vx) + "|" + str(dir) + "|" \
			+ str(int(round(t_land * 60.0)) if t_land >= 0.0 else -1)
	if cache.has(fk):
		var fm: Dictionary = cache[fk]
		var fb: String = str(fm.get("blocked", ""))
		if fb != "":
			_last_blocked_by = fb
		return bool(fm["ok"])
	var fbefore: String = _last_blocked_by
	var fok: bool = _plan_followup_ok_inner(land_x, land_y, land_vx,
			dir, traj, cache, lethal, solids, door_x, t_land, timed,
			flight_solids)
	var fafter: String = _last_blocked_by
	cache[fk] = {"ok": fok,
			"blocked": fafter if fafter != fbefore else ""}
	return fok


func _plan_followup_ok_inner(land_x: float, land_y: float, land_vx: float,
		dir: float, traj: Dictionary, cache: Dictionary, lethal: Array,
		solids: Array, door_x: float, t_land: float = -1.0,
		timed: Array = [], flight_solids: Array = []) -> bool:
	# P5: a stance with no hard entry ahead AND continuous ground
	# to the door needs no followup jump (D08S2V1: the saw jump
	# lands at 1147 past the last saw, door at 1190 on the same
	# platform; every full jump from there flies into the right
	# wall at 1232, so the old code rejected the saw jump that
	# lands there -- the hero just runs to the door). A gap ahead
	# still needs a jump, so require the stance's ground solid to
	# reach the door.
	var entry_here: float = _plan_next_entry(land_x, land_y, lethal,
			solids, dir, door_x, t_land)
	if _plan_entry_none(entry_here, dir):
		var hw0: float = _plan_half_w()
		for r in solids:
			var rr: Rect2 = r
			if absf(rr.position.y - land_y) <= 3.0 \
					and land_x >= rr.position.x - hw0 \
					and land_x <= rr.position.x + rr.size.x + hw0:
				var far: float = rr.position.x + rr.size.x \
						if dir > 0.0 else rr.position.x
				if (dir > 0.0 and far >= door_x - 18.0) \
						or (dir < 0.0 and far <= door_x + 18.0):
					# Stage 1 (§2.4): the run to the door must
					# be clean for SOME departure in the next
					# period of the timed saw (the disc sweeps
					# back over the landing zone; the hero may
					# have to wait out a return sweep). If no
					# departure in the next period is clean, do
					# NOT take the shortcut -- the candidate
					# loop below may still find a jump out.
					var saw_f: Dictionary = _first_timed_saw(lethal)
					if saw_f.is_empty():
						return true
					var per_f: float = _saw_period(saw_f)
					if per_f <= 0.0:
						return true
					var t_start_f: float = t_land \
							if t_land >= 0.0 else _elapsed
					for k in range(int(per_f / PLAN_DT) + 1):
						if _run_segment_clean(land_x, door_x,
								land_y, t_start_f + float(k) * PLAN_DT,
								lethal, solids):
							return true
	var cands: Array = _plan_candidates(land_x, land_y, land_vx, dir,
			lethal, solids, timed, t_land)
	var step: float = float(_player_cfg["run_speed"]) * PLAN_DT
	for cand in cands:
		var t_takeoff: float = t_land
		if t_land >= 0.0:
			# Frame count from the landing to the takeoff (always
			# non-negative; the old signed form time-travelled for
			# dir < 0, desyncing timed followup flights).
			var k: int = int(round(absf(float(cand["x"]) - land_x)
					/ step))
			t_takeoff = t_land + float(k) * PLAN_DT
		# Stage 1 (§2.4): the run from the landing to this
		# takeoff must itself be clean of the disc (timed-only
		# check: static cleanliness of the intermediate stances
		# is already proven by the _plan_candidates scan above).
		if not _first_timed_saw(lethal).is_empty():
			var t_run: float = t_land if t_land >= 0.0 else _elapsed
			if not _run_segment_clean(land_x, float(cand["x"]),
					land_y, t_run, lethal, solids, true):
				continue
		var horiz: Dictionary = _plan_dx(float(cand["vx"]), dir, cache)
		var fl: Dictionary = _plan_flight(float(cand["x"]), land_y, traj,
				horiz, lethal, solids, t_takeoff, timed, flight_solids)
		if not bool(fl.get("ok", false)):
			continue
		var entry: float = _plan_next_entry(float(fl["land_x"]),
				float(fl["land_y"]), lethal, solids, dir, door_x,
				t_takeoff + float(fl.get("land_frame", 0)) * PLAN_DT)
		if _plan_entry_none(entry, dir):
			return true
		var t_land2: float = -1.0
		if t_land >= 0.0:
			t_land2 = t_takeoff \
					+ float(fl.get("land_frame", 0)) * PLAN_DT
		var need: float = _plan_required_runup(float(fl["land_x"]),
				float(fl["land_y"]), lethal, solids, traj, cache, dir,
				door_x, t_land2, timed, flight_solids)
		if _plan_entry_dist(entry, float(fl["land_x"]), dir) >= need:
			return true
	return false


func _plan_pick(feasible: Array, dir: float, traj: Dictionary,
		cache: Dictionary, lethal: Array, solids: Array, door_x: float,
		t0: float = -1.0, timed: Array = [],
		flight_solids: Array = [], win: Dictionary = {}) -> Dictionary:
	# Round 4 pick rule (restores the R2 behaviour that R3 lost,
	# plus the chain centre-pick):
	#  * runup > 1e8 (landing past the last obstacle): pick the
	#    takeoff nearest the applicable window's CENTRE when a
	#    window is known, else the first -- never the earliest
	#    lattice point by default (a chain/column window edge is
	#    a knife-edge: one frame of slip kills).
	#  * otherwise sort runup DESC (R2), tie-broken by distance
	#    to the window centre, then takeoff ASC in `dir`; skip
	#    runup < 6.0 (R2 skip: a <6 px stance cannot host the
	#    next jump's lattice point); first candidate passing
	#    follow-up wins. No top-N cap (R3 kept that part).
	#  * the pick carries "marginal": true when its takeoff lies
	#    within one frame (4.05 px) of a window edge -- flagged
	#    marginal, never clean.
	if feasible.is_empty():
		return {"ok": false}
	var win_ok: bool = bool(win.get("ok", false))
	var win_centre: float = float(win.get("centre", 0.0))
	var mk_pick := func(f: Dictionary) -> Dictionary:
		var tk: float = float(f["takeoff"])
		var marg: bool = false
		if win_ok:
			marg = tk - float(win["lo"]) < PLAN_KNIFE_EDGE \
					or float(win["hi"]) - tk < PLAN_KNIFE_EDGE
		return {"ok": true, "takeoff": tk,
				"brake_x": float(f.get("brake_x", -1.0)),
				"t_dep": float(f.get("t_dep", -1.0)),
				"timed_kind": str(f.get("timed_kind", "")),
				"board": bool(f.get("board", false)),
				"land_x": float(f.get("land_x", -1.0)),
				"land_y": float(f.get("land_y", -1.0)),
				"step_back": bool(f.get("step_back", false)),
				"marginal": marg}
	var past_last: Array = []
	for f in feasible:
		if float(f["runup"]) > 1e8:
			past_last.append(f)
	if not past_last.is_empty():
		# P5: the past-last branch used to return the first (or
		# centre-nearest) candidate WITHOUT a followup check, on
		# the assumption that landing past the last obstacle is
		# always good. It is not: a landing can be past the last
		# COUNTED entry yet still dead -- D11S5V1's lip landing
		# at 936.7 on the 560 platform has no counted entry
		# ahead (the strip 40 px below is not an entry) but is
		# ungrounded (grounded range ends 927.5), so the hero
		# cannot take the next jump and falls onto the spikes.
		# Filter past-last candidates by followup, in the same
		# order (centre-nearest first when a window is known,
		# else first); if none passes, fall through to the main
		# loop, which applies the same check to every candidate.
		if win_ok:
			past_last.sort_custom(func(a: Dictionary,
					b: Dictionary) -> bool:
				return absf(float(a["takeoff"]) - win_centre) \
						< absf(float(b["takeoff"]) - win_centre))
		for f in past_last:
			if _plan_followup_ok(float(f["land_x"]),
					float(f["land_y"]), float(f["land_vx"]), dir,
					traj, cache, lethal, solids, door_x,
					float(f.get("t_land", -1.0)), timed, flight_solids):
				return mk_pick.call(f)
	var chain_active: bool = win_ok \
			and str(win.get("kind", "")) == "chain"
	feasible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if chain_active:
			# Chained jump: the window centre governs, not the
			# earliest takeoff (the earliest point is the window
			# edge; D28S3V1 died one lattice step before the
			# window opened for exactly this reason).
			var da: float = absf(float(a["takeoff"]) - win_centre)
			var db: float = absf(float(b["takeoff"]) - win_centre)
			if absf(da - db) > 0.01:
				return da < db
			return float(a["runup"]) > float(b["runup"])
		if absf(float(a["runup"]) - float(b["runup"])) > 6.0:
			return float(a["runup"]) > float(b["runup"])
		if win_ok:
			var da2: float = absf(float(a["takeoff"]) - win_centre)
			var db2: float = absf(float(b["takeoff"]) - win_centre)
			if absf(da2 - db2) > 0.01:
				return da2 < db2
		return float(a["takeoff"]) * dir < float(b["takeoff"]) * dir)
	for f in feasible:
		if float(f["runup"]) < 6.0:
			continue
		if _plan_followup_ok(float(f["land_x"]), float(f["land_y"]),
				float(f["land_vx"]), dir, traj, cache, lethal, solids,
				door_x, float(f.get("t_land", -1.0)), timed, flight_solids):
			return mk_pick.call(f)
	return {"ok": false}


# Timed departure plans (Round 3): a moving/dashed crossing is
# solved as an earliest feasible (departure point, t_dep) pair, not
# as a static jump. All phase math uses attempt time (_elapsed).
# Round 4: a mover plan ALSO carries its exit (t_exit, exit_x) --
# the strip jump and the mover departure are planned JOINTLY, and
# the ride exit is timed from the same solve instead of being left
# to a wait that never resolves (D15S2: the hero boarded fine and
# then rode forever because the exit search only accepted
# same-level solids while the destination sits 40 px higher).
# Stage 2 pillar fix (L165): is a mover boarding at time `s`
# (boarding at the mover's near end, riding to its far end) clear
# of every periodic pillar hanging over the ride? Simulates the
# ride frame by frame: the hero walks toward the exit edge at run
# speed while the mover carries him, and each periodic pillar is
# sampled with the same hang/drop/rise arithmetic as
# _lethal_shapes (a hanging pillar is harmless -- kills() is
# false while it hangs; a dropping/rising one is lethal). A
# boarding whose ride clips a pillar corner is rejected, so the
# planner waits for the next boardable window instead.
func _mover_board_pillar_safe(level: Dictionary, p: Dictionary,
		s: float, dir: float) -> bool:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var feet_y: float = float(p["y"])
	var period: float = float(p.get("period", 0.0))
	if period <= 0.0:
		return true
	var dep_x: float = float(p["x"]) - hw if dir > 0.0 \
			else float(p["x"]) + float(p["w"]) + hw
	var hx: float = dep_x
	var t_end: float = s + period * 0.5 + 0.3
	var t: float = s
	while t <= t_end:
		var mr: Rect2 = _mover_rect_at(p, t)
		var target: float = mr.position.x + mr.size.x - hw - 1.0 \
				if dir > 0.0 else mr.position.x + hw + 1.0
		var step: float = float(_player_cfg["run_speed"]) * PLAN_DT
		if target > hx:
			hx = minf(target, hx + step)
		elif target < hx:
			hx = maxf(target, hx - step)
		var hr := Rect2(hx - hw, feet_y - ph, 2.0 * hw, ph)
		for h in level.get("hazards", []):
			if str(h.get("type", "")) != "hanging_pillar":
				continue
			if not h.has("period"):
				continue
			var per: float = float(h.get("period", 0.0))
			var dsp: float = float(h.get("drop_speed", 0.0))
			if per <= 0.0 or dsp <= 0.0:
				continue
			var dd: float = maxf(0.0, FLOOR_Y \
					- (float(h["y"]) + float(h["h"])))
			var dt: float = dd / dsp
			var ht: float = maxf(0.0, per - dt - 1.0)
			var cyc: float = fposmod(t - float(h.get("phase", 0.0)), per)
			if cyc < ht:
				continue  # hanging: harmless
			var dy: float = 0.0
			if cyc < ht + dt:
				dy = dsp * (cyc - ht)
			else:
				dy = dd * (1.0 - minf(1.0, (cyc - ht - dt) / 1.0))
			var pr := Rect2(float(h["x"]), float(h["y"]) + dy,
					float(h["w"]), float(h["h"]))
			if pr.intersects(hr):
				return false
		t += PLAN_DT
	return true


func _mover_joint_exit(level: Dictionary, p: Dictionary, dir: float,
		s: float, ref_y: float) -> Dictionary:
	# Joint mover exit, measured from ref_y: first time after
	# boarding when the mover's exit edge is within jump range
	# (PLAN_AIR_DX) of a mountable destination solid (top within
	# PLAN_MAX_RISE above ref_y, or level with it). Sampled over
	# two periods; t_exit -1 when no such time exists (the ride
	# branch's 2-period safety net then owns the exit). ref_y is
	# the mover top for a vertical mount (so a destination 45 px
	# above the mover is plannable at plan time); the gap-edge
	# branch below keeps its own boarding-floor filter untouched.
	var t_exit: float = -1.0
	var exit_x: float = -1.0
	var period: float = float(p.get("period", 0.0))
	if period <= 0.0 or level.is_empty():
		return {"t_exit": t_exit, "exit_x": exit_x}
	var dest_near: float = 1e9 if dir > 0.0 else -1e9
	for q in level["platforms"]:
		if str(q["kind"]) != "solid":
			continue
		var qtop: float = float(q["y"])
		if qtop < ref_y - _plan_max_rise(level) or qtop > ref_y + 3.0:
			continue
		if dir > 0.0:
			if float(q["x"]) > float(p["x"]) \
					and float(q["x"]) < dest_near:
				dest_near = float(q["x"])
		else:
			var qfar: float = float(q["x"]) + float(q["w"])
			if qfar < float(p["x"]) and qfar > dest_near:
				dest_near = qfar
	if absf(dest_near) < 1e8:
		var t_end: float = s + 2.0 * period
		var tt: float = s + 0.15
		while tt <= t_end:
			var mr: Rect2 = _mover_rect_at(p, tt)
			var edge: float = mr.position.x + mr.size.x if dir > 0.0 \
					else mr.position.x
			var gap: float = (dest_near - edge) * dir
			if gap <= PLAN_AIR_DX:
				t_exit = tt
				exit_x = edge - dir * (_plan_half_w() + 1.0)
				break
			tt += PLAN_DT
	return {"t_exit": t_exit, "exit_x": exit_x}


func _timed_departure_for(p: Dictionary, feet: Vector2, dir: float,
		speed: float, level: Dictionary = {}) -> Dictionary:
	var r0 := Rect2(float(p["x"]), float(p["y"]), float(p["w"]),
			float(p["h"]))
	if str(p["kind"]) == "dashed":
		var period: float = float(p["period"])
		var on_time: float = float(p["on_time"])
		var phase: float = float(p.get("phase", 0.0))
		var dep_x: float = r0.position.x if dir > 0.0 \
				else r0.position.x + r0.size.x
		var travel: float = maxf(0.0, (dep_x - feet.x) * dir / speed)
		# Crossing duration: centre from near edge to far edge + hw,
		# plus a 0.1s margin.
		var dur: float = (r0.size.x + _plan_half_w()) / speed + 0.1
		for k in range(-2, 9):
			var istart: float = phase + float(k) * period
			var iend: float = istart + on_time
			var s: float = maxf(_elapsed + travel, istart)
			if s + dur <= iend:
				return {"ok": true, "takeoff": dep_x, "brake_x": -1.0,
						"t_dep": s, "timed_kind": "dashed",
						"board": true, "engaged": true,
						"t_exit": -1.0, "exit_x": -1.0}
		return {"ok": false}
	# Moving: board when the mover's near edge is at the gap edge
	# (within 8px). Mover phase is _elapsed-based (no phase offset).
	var period2: float = float(p["period"])
	var dx: float = float(p.get("dx", 0.0))
	if absf(dx) < 1.0:
		return {"ok": false}
	# Vertical mount (L014 / D03): the mover's rest top sits up to
	# PLAN_MAX_RISE above the hero's floor with no gap -- the hero
	# boards by jumping up onto it from beside its near edge while
	# it is near rest (sine dwell), not by running off a gap edge
	# onto its near end. The takeoff is a lattice step-back from
	# the stance (walk back to it, wait, jump at t_dep); the
	# flight is verified by the exact sim, landing on the mover
	# top. When nothing verifies, fall through to the gap-edge
	# mount below.
	var rise_v: float = feet.y - float(p["y"])
	if str(p["kind"]) == "moving" and rise_v > 3.0 \
			and rise_v <= _plan_max_rise(level):
		var geo_v: Dictionary = _plan_geometry(level, feet, dir)
		if bool(geo_v.get("ok", false)):
			var traj_v: Dictionary = _plan_trajectory()
			var cache_v: Dictionary = {}
			var horiz_v: Dictionary = _plan_dx(speed, dir, cache_v)
			var step_v: float = speed * PLAN_DT
			var hw_v: float = _plan_half_w()
			var f_hi_v: float = clampf(8.0 / absf(dx), 0.0, 1.0)
			var theta_v: float = acos(1.0 - 2.0 * f_hi_v)
			var t_a_v: float = theta_v * period2 / TAU
			for k in range(0, 4):
				var base_v: float = float(k) * period2
				for win_v in [[base_v, base_v + t_a_v],
						[base_v + period2 - t_a_v, base_v + period2]]:
					var ws_v: float = float(win_v[0])
					var we_v: float = float(win_v[1])
					for n_v in range(0, 9):
						var takeoff_v: float = feet.x \
								- dir * float(n_v) * step_v
						var travel_v: float = absf(takeoff_v - feet.x) \
								/ speed
						var s_v: float = maxf(_elapsed + travel_v, ws_v)
						if s_v + 0.15 > we_v:
							continue
						# Takeoff must stand on solid ground at
						# the boarding floor.
						var g_v: Rect2 = _plan_ground_at(takeoff_v,
								feet.y, geo_v["solids"], geo_v["timed"],
								s_v)
						if g_v.size.x <= 0.0:
							continue
						# Takeoff beside the mover's near edge at
						# jump time (hero's far side at most 2 px
						# inside the mover span): a side mount,
						# not a jump up through the mover body.
						var mr_v: Rect2 = _mover_rect_at(p, s_v)
						if dir > 0.0:
							if takeoff_v + hw_v > mr_v.position.x + 2.0:
								continue
						else:
							if takeoff_v - hw_v < mr_v.position.x \
									+ mr_v.size.x - 2.0:
								continue
						if not _mover_board_pillar_safe(level, p,
								s_v, dir):
							continue
						var fl_v: Dictionary = _plan_flight(takeoff_v,
								feet.y, traj_v, horiz_v, geo_v["lethal"],
								geo_v["solids"], s_v, geo_v["timed"],
								geo_v["flight_solids"], p)
						if not bool(fl_v.get("ok", false)):
							continue
						if absf(float(fl_v.get("land_y", -1.0)) \
								- float(p["y"])) > 3.0:
							continue
						var ex_v: Dictionary = _mover_joint_exit(
								level, p, dir, s_v, float(p["y"]))
						print("VERT_MOUNT takeoff=%.2f t_dep=%.4f "
								% [takeoff_v, s_v]
								+ "land=(%.2f,%.2f) t_exit=%.4f "
								% [float(fl_v.get("land_x", -1.0)),
								float(fl_v.get("land_y", -1.0)),
								float(ex_v.get("t_exit", -1.0))]
								+ "elapsed=%.4f" % _elapsed)
						return {"ok": true, "takeoff": takeoff_v,
								"brake_x": -1.0, "t_dep": s_v,
								"timed_kind": "mover",
								"board": false, "engaged": true,
								"t_exit": float(ex_v.get("t_exit", -1.0)),
								"exit_x": float(ex_v.get("exit_x", -1.0)),
								"step_back": (takeoff_v - feet.x) * dir \
										< -0.01,
								"land_x": float(fl_v.get("land_x", -1.0)),
								"land_y": float(fl_v.get("land_y", -1.0))}
	var dep2: float = r0.position.x - _plan_half_w() if dir > 0.0 \
			else r0.position.x + r0.size.x + _plan_half_w()
	var travel2: float = maxf(0.0, (dep2 - feet.x) * dir / speed)
	var f_hi: float = clampf(8.0 / absf(dx), 0.0, 1.0)
	var theta: float = acos(1.0 - 2.0 * f_hi)
	var t_a: float = theta * period2 / TAU
	var earliest: float = _elapsed + travel2
	# Stage 2 L078 fix (21 Nov): BOTH mover windows are offered
	# again. The pillar fix's near-end-only rule (f=1 dropped
	# when |dx| > 8 px) regressed nightmare L078: the f=1
	# boarding (t_dep 1.88) is the only phase that clears the
	# timed spike, while the near-end boarding (t_dep 2.21)
	# puts the hero at the spike as it turns on (died 4/4 at
	# (604.8, 590.5)). The guard that actually protects L165
	# is _mover_board_pillar_safe below (it rejects the 4.16
	# pillar-clipping boarding; L165 still adopts 6.24), not
	# the near-end rule -- so the rule is removed, not relaxed.
	for k in range(0, 4):
		var base: float = float(k) * period2
		for win in [[base, base + t_a],
				[base + period2 - t_a, base + period2]]:
			var ws: float = float(win[0])
			var we: float = float(win[1])
			if we < earliest:
				continue
			var s: float = maxf(earliest, ws)
			# Hero needs ~0.15s to step fully onto the mover.
			if s + 0.15 <= we:
				# Joint mover+pillar departure: a boarding
				# whose ride clips a periodic pillar is not a
				# plan -- wait for the next boardable window.
				if not _mover_board_pillar_safe(level, p, s, dir):
					continue
				# Joint exit: first time after boarding when the
				# mover's exit edge is within jump range
				# (PLAN_AIR_DX) of a mountable destination solid
				# (top within PLAN_MAX_RISE above the mover, or
				# level with it). Sampled over two periods; -1
				# when no such time exists (the ride branch's
				# 2-period safety net then owns the exit).
				var t_exit: float = -1.0
				var exit_x: float = -1.0
				if not level.is_empty():
					var dest_near: float = 1e9 if dir > 0.0 else -1e9
					for q in level["platforms"]:
						if str(q["kind"]) != "solid":
							continue
						var qtop: float = float(q["y"])
						if qtop < feet.y - _plan_max_rise(level) \
								or qtop > feet.y + 3.0:
							continue
						if dir > 0.0:
							if float(q["x"]) > float(p["x"]) \
									and float(q["x"]) < dest_near:
								dest_near = float(q["x"])
						else:
							var qfar: float = float(q["x"]) \
									+ float(q["w"])
							if qfar < float(p["x"]) \
									and qfar > dest_near:
								dest_near = qfar
					if absf(dest_near) < 1e8:
						var t_end: float = s + 2.0 * period2
						var tt: float = s + 0.15
						while tt <= t_end:
							var mr: Rect2 = _mover_rect_at(p, tt)
							var edge: float = mr.position.x \
									+ mr.size.x if dir > 0.0 \
									else mr.position.x
							var gap: float = (dest_near - edge) \
									* dir
							if gap <= PLAN_AIR_DX:
								t_exit = tt
								exit_x = edge - dir \
										* (_plan_half_w() + 1.0)
								break
							tt += PLAN_DT
				return {"ok": true, "takeoff": dep2, "brake_x": -1.0,
						"t_dep": s, "timed_kind": "mover",
						"board": true, "engaged": true,
						"t_exit": t_exit, "exit_x": exit_x}
	return {"ok": false}


func _timed_departure_plan(level: Dictionary, feet: Vector2,
		dir: float, timed: Array) -> Dictionary:
	# Earliest feasible (departure point, t_dep) for the nearest
	# moving/dashed platform the hero must cross at this level.
	# Returns {"ok": false} when no timed platform is the immediate
	# crossing (static planning proceeds).
	var speed: float = float(_player_cfg["run_speed"])
	var ordered: Array = timed.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ea: float = (float(a["x"]) - feet.x) * dir
		var eb: float = (float(b["x"]) - feet.x) * dir
		return ea < eb)
	for p in ordered:
		var r0 := Rect2(float(p["x"]), float(p["y"]), float(p["w"]),
				float(p["h"]))
		# Vertical mount (L014): a moving platform whose rest top
		# sits up to PLAN_MAX_RISE above the floor, with the hero
		# under / just beside its rest span. Same-level platforms
		# keep the old near-edge distance rule below; dashed
		# platforms never take this branch (a dashed crossing is
		# a same-level crossing).
		var rise0: float = feet.y - r0.position.y
		var vertical_mount: bool = str(p["kind"]) == "moving" \
				and rise0 > 3.0 and rise0 <= _plan_max_rise(level)
		if vertical_mount:
			var hw0: float = _plan_half_w()
			if feet.x < r0.position.x - hw0 \
					or feet.x > r0.position.x + r0.size.x + hw0:
				continue
		else:
			if absf(r0.position.y - feet.y) > 3.0:
				continue
			var near_edge: float = r0.position.x if dir > 0.0 \
					else r0.position.x + r0.size.x
			var dist: float = (near_edge - feet.x) * dir
			if dist < -20.0 or dist > 200.0:
				continue
		# Already standing on it: riding, not departing.
		var cur: Dictionary = _timed_rect_at(p, _elapsed)
		if bool(cur["solid"]):
			var cr: Rect2 = cur["rect"]
			if absf(cr.position.y - feet.y) <= 3.0 \
					and feet.x >= cr.position.x \
					and feet.x <= cr.position.x + cr.size.x:
				continue
		var plan: Dictionary = _timed_departure_for(p, feet, dir, speed,
				level)
		if bool(plan.get("ok", false)):
			return plan
	return {"ok": false}


func _plan_ground_at(x: float, y: float, solids: Array,
		timed: Array, t: float) -> Rect2:
	# Solid/timed rect the point (x, y) stands on (top within 3px),
	# or an empty rect when standing on nothing.
	for r in solids:
		var rr: Rect2 = r
		if x >= rr.position.x and x <= rr.position.x + rr.size.x \
				and absf(rr.position.y - y) <= 3.0:
			return rr
	for p in timed:
		var cur: Dictionary = _timed_rect_at(p, t)
		if bool(cur.get("solid", false)):
			var cr: Rect2 = cur["rect"]
			if x >= cr.position.x and x <= cr.position.x + cr.size.x \
					and absf(cr.position.y - y) <= 3.0:
				return cr
	return Rect2()


func _plan_flight_useful(land_x: float, land_y: float, feet: Vector2,
		entry0: float, lethal: Array, solids: Array, timed: Array,
		dir: float, door_x: float, t0: float, t_land: float) -> bool:
	# A candidate jump is useful only if it makes progress past the
	# immediate obstacle. Without this, _plan_pick (earliest feasible)
	# picks no-op jumps that land before the obstacle (takeoff 70 and
	# 163 on D15S1V1, both landing on the same ground with the strip
	# still ahead), wasting the approach and chaining into the timed
	# shadow bug below. Useful when any of:
	#  (1) it lands on a different level (mount / drop);
	#  (2) the next entry ahead changed (cleared a lethal / wall);
	#  (3) it crossed a gap (landing ground starts past the takeoff
	#      ground's far edge).
	if absf(land_y - feet.y) > 1.0:
		return true
	var entry_after: float = _plan_next_entry(land_x, land_y, lethal,
			solids, dir, door_x, t_land)
	if entry_after != entry0:
		return true
	var g0: Rect2 = _plan_ground_at(feet.x, feet.y, solids, timed, t0)
	var g1: Rect2 = _plan_ground_at(land_x, land_y, solids, timed, t_land)
	if g0.size.x > 0.0 and g1.size.x > 0.0 and g0 != g1:
		if dir > 0.0 \
				and g1.position.x > g0.position.x + g0.size.x + 0.5:
			return true
		if dir < 0.0 \
				and g1.position.x + g1.size.x < g0.position.x - 0.5:
			return true
	return false


func _strip_below_engageable(base: float, feet: Vector2, dir: float,
		solids: Array) -> bool:
	# A strip on a ground line BELOW the hero is the governing
	# obstacle only when its line is the IMMEDIATE next line
	# below and it starts ahead within the drop horizon (120 px):
	# the hero is about to drop onto that line and jump the strip
	# from there (D19S2V1: strip at 784 on the 640-step, 40 px
	# below the 600-step, line starting 83 px ahead). A strip two
	# lines down (D19S5V2: 560-step under the 480-step with the
	# 520-step between) or far ahead (D15S4V1: 640-step 390 px
	# ahead of the spawn) is not yet the obstacle -- engaging it
	# early plans a premature jump from the wrong line (the broad
	# 14 px -> 200 px widening broke D15S4V1 and D19S5V2/V3).
	if base <= feet.y + 14.0:
		return false
	var drop_found: bool = false
	for r in solids:
		var rr: Rect2 = r
		if absf(rr.position.y - base) > 3.0:
			continue
		var st: float = rr.position.x if dir > 0.0 \
				else rr.position.x + rr.size.x
		var d: float = (st - feet.x) * dir
		if d >= 0.0 and d <= 120.0:
			drop_found = true
			break
	if not drop_found:
		return false
	# No intermediate line between the hero and the strip's line
	# may start ahead within the horizon.
	for r in solids:
		var rr: Rect2 = r
		var top: float = rr.position.y
		if top <= feet.y + 14.0 or top >= base - 3.0:
			continue
		var st2: float = rr.position.x if dir > 0.0 \
				else rr.position.x + rr.size.x
		var d2: float = (st2 - feet.x) * dir
		if d2 >= 0.0 and d2 <= 120.0:
			return false
	return true


func _active_window(level: Dictionary, feet: Vector2, dir: float,
		lethal: Array, solids: Array, timed: Array, t0: float,
		traj: Dictionary) -> Dictionary:
	# The window governing the next jump (chain > strip > column,
	# by nearest entry): the chain window when the next obstacle
	# is the first of a chained strip pair, else the single-strip
	# window, else the column window. Drives _plan_pick's
	# centre-pick / marginal flag and surfaces blocked_by when no
	# takeoff exists.
	var hw: float = _plan_half_w()
	var strip_r := Rect2()
	var strip_entry: float = 1e9 if dir > 0.0 else -1e9
	var strip_found: bool = false
	var col_r := Rect2()
	var col_entry: float = 1e9 if dir > 0.0 else -1e9
	var col_found: bool = false
	for shape in lethal:
		if not shape.has("rect"):
			continue
		var r: Rect2 = shape["rect"]
		if str(shape.get("kind", "")) == "spiked_column":
			var ce: float = r.position.x - hw if dir > 0.0 \
					else r.position.x + r.size.x + hw
			var cdist: float = (ce - feet.x) * dir
			if cdist < -28.0:
				continue
			if r.position.y + r.size.y <= feet.y - PLAN_MAX_RISE - 12.0 \
					or r.position.y > feet.y + 3.0:
				continue
			# Lane P: walk-under column — its bottom clears the
			# hero's head (hanging spiked column), so it is not
			# the governing obstacle; the hero runs under it.
			if r.position.y + r.size.y <= feet.y - _plan_height():
				continue
			if (dir > 0.0 and ce < col_entry) \
					or (dir < 0.0 and ce > col_entry):
				col_entry = ce
				col_r = r
				col_found = true
			continue
		# Same-line strips (|base - feet.y| <= 14) always engage.
		# A strip on a line BELOW engages only when that line is
		# the immediate next line below (see
		# _strip_below_engageable); a strip on a line ABOVE is
		# not yet reachable.
		var sbase2: float = r.position.y + r.size.y
		if absf(sbase2 - feet.y) > 14.0 \
				and not _strip_below_engageable(sbase2, feet, dir,
						solids):
			continue
		var se: float = r.position.x - hw if dir > 0.0 \
				else r.position.x + r.size.x + hw
		var sdist: float = (se - feet.x) * dir
		if sdist < -28.0:
			continue
		if (dir > 0.0 and se < strip_entry) \
				or (dir < 0.0 and se > strip_entry):
			strip_entry = se
			strip_r = r
			strip_found = true
	var strip_first: bool = strip_found and (not col_found \
			or (dir > 0.0 and strip_entry <= col_entry) \
			or (dir < 0.0 and strip_entry >= col_entry))
	if strip_first:
		var w: Dictionary = _strip_applicable_window(lethal, strip_r,
				feet.y, dir, traj)
		return w
	if col_found:
		var ground: Rect2 = _plan_ground_at(feet.x, feet.y, solids,
				timed, t0)
		if ground.size.x <= 0.0:
			return {"lo": 0.0, "hi": -1.0, "ok": false, "centre": 0.0,
					"kind": "column", "blocked_by": "column_no_ground"}
		var cw: Dictionary = _column_window(col_r, feet.y, dir,
				ground, traj)
		cw["kind"] = "column"
		return cw
	return {"lo": 0.0, "hi": -1.0, "ok": false, "centre": 0.0,
			"kind": "none", "blocked_by": ""}


func _next_strip_ahead(level: Dictionary, feet: Vector2,
		dir: float) -> Dictionary:
	# Nearest up-spike strip ahead in `dir` on ANY ground line
	# within the planner's vertical engagement window (used by the
	# fallback gap suppression: the strip may sit a floor below
	# the hero's current lip, so _nearest_strip's same-line filter
	# must not hide it).
	var best_r := Rect2()
	var best_dist: float = 1e9
	var found: bool = false
	for shape in _lethal_shapes(level):
		if not shape.has("rect"):
			continue
		var r: Rect2 = shape["rect"]
		if r.position.y + r.size.y < feet.y - 170.0 \
				or r.position.y > feet.y + 200.0:
			continue
		var near: float = r.position.x if dir > 0.0 \
				else r.position.x + r.size.x
		var dist: float = (near - feet.x) * dir
		if dist < -20.0 or dist > 420.0:
			continue
		if dist < best_dist:
			best_dist = dist
			best_r = r
			found = true
	if not found:
		return {"ok": false}
	var win: Dictionary = _strip_window(best_r, dir,
			best_r.position.y + best_r.size.y)
	return {"ok": bool(win["ok"]), "rect": best_r,
			"lo": float(win["lo"]), "hi": float(win["hi"])}


func _drop_landing_exists(level: Dictionary, feet: Vector2,
		dir: float) -> bool:
	# True when solid ground continues IMMEDIATELY below ahead
	# (a step-down, not a pit): a solid whose top is 8-200 px
	# below the hero and whose span starts within 30 px ahead.
	# Dropping onto it is safe, so a gap jump must not fire.
	# The 30 px horizon matches the first ground probe (30 px):
	# the gap jump fires as soon as the edge is < 30 px ahead,
	# so a drop landing 12-30 px ahead was invisible to this
	# check and the hero jumped into the strip below instead
	# (D19S2V1-3 regression: the 640-step starts 26.2 px ahead
	# of the 600-step edge; the old planner dropped here).
	for p in level["platforms"]:
		if str(p["kind"]) != "solid":
			continue
		var top: float = float(p["y"])
		if top <= feet.y + 8.0 or top > feet.y + 200.0:
			continue
		var px: float = float(p["x"])
		var pw: float = float(p["w"])
		if dir > 0.0:
			if px <= feet.x + 30.0 and px + pw >= feet.x:
				return true
		else:
			if px + pw >= feet.x - 30.0 and px <= feet.x:
				return true
	return false


func _ride_jump_off(level: Dictionary, feet: Vector2, dir: float,
		ride: Dictionary) -> bool:
	# Exact-sim jump-off from a mover: jump only when a full
	# simulated flight from the hero's CURRENT position lands on
	# a solid past the mover's exit edge, at the same level or
	# mounted above it (D15S2: destination 40 px up, landing
	# 560-608.5, clear of the strip at 620). The flight sim is
	# the arbiter -- no rise/gap approximation. Drops off the
	# mover are never taken here (a blind drop is not an exit).
	if not bool(ride.get("riding", false)):
		return false
	var geo: Dictionary = _plan_geometry(level, feet, dir)
	if not bool(geo.get("ok", false)):
		return false
	var traj: Dictionary = _plan_trajectory()
	var cache: Dictionary = {}
	var horiz: Dictionary = _plan_dx(float(_player_cfg["run_speed"]),
			dir, cache)
	var fl: Dictionary = _plan_flight(feet.x, feet.y, traj, horiz,
			geo["lethal"], geo["solids"], _elapsed, geo["timed"],
			geo["flight_solids"])
	if not bool(fl.get("ok", false)):
		return false
	if float(fl["land_y"]) > feet.y + 3.0:
		return false
	var mr: Rect2 = ride.get("mover_rect", Rect2())
	var edge: float = mr.position.x + mr.size.x if dir > 0.0 \
			else mr.position.x
	if dir > 0.0 and float(fl["land_x"]) <= edge:
		return false
	if dir < 0.0 and float(fl["land_x"]) >= edge:
		return false
	# Fix cycle 2 (27 Nov 2026, L014): a flight that lands back on the
	# SAME mover is not an exit — it is a hop along the ride. The sim
	# grants it whenever the landing x is past the mover's CURRENT
	# edge, but the mover slides right under the hero, so the landing
	# sits near the mover's far edge at land time; in the real game
	# the hero overshoots that edge by a few px (execution lag) and
	# falls into the gap (L014: sim land 630.4 on the step, game death
	# at 718.5). Only a landing on a DIFFERENT platform counts as an
	# exit; the ride branch already walks the hero along the mover.
	# REFINED twice same day (L129 regression, then L014 re-check):
	# the rejection fires ONLY when the landing is not a real
	# exit: a SOLID landing on the mover (>= 7.5 px overlap —
	# the hop-along-the-ride) or a LIP landing with no solid
	# ground below-ahead to catch the fall (a pit, not a
	# step-down). Anchors: L014's fatal lip has only the pit
	# below (game death at 718.5) — reject; L129's winning lip
	# has the wall top [660,708] y232 below-ahead and the hero
	# drops onto it (old autopilot PASS 290 steps) — allow.
	if fl.has("land_rect"):
		var land_r: Rect2 = fl["land_rect"]
		for p in level["platforms"]:
			if str(p.get("kind", "")) != "moving":
				continue
			if absf(float(_mover_rect_at(p, _elapsed).position.x) - mr.position.x) > 1.0 \
					or absf(float(_mover_rect_at(p, _elapsed).position.y) - mr.position.y) > 1.0:
				continue
			var t_land: float = _elapsed + float(fl.get("land_frame", 0)) * PLAN_DT
			var at_land: Rect2 = _mover_rect_at(p, t_land)
			if absf(at_land.position.x - land_r.position.x) <= 1.0 \
					and absf(at_land.position.y - land_r.position.y) <= 1.0 \
					and absf(at_land.size.x - land_r.size.x) <= 1.0 \
					and absf(at_land.size.y - land_r.size.y) <= 1.0:
				# Same-mover landing. Reject it ONLY when it is
				# not a real exit: a SOLID landing on the mover
				# (>= 7.5 px overlap — the hop-along-the-ride)
				# or a LIP landing (overlap < 7.5 px) with no
				# solid ground below-ahead to catch the fall.
				# Measured anchors: L014's fatal lip (sim land
				# 630.4, body 11.9 px past the step's edge) has
				# only the pit below (game death at 718.5) —
				# reject; L129's winning lip (land 639.2, body
				# 5.35 px past its mover's edge) has the wall
				# top below-ahead and the hero drops onto it
				# (old autopilot PASS 290 steps) — allow. A
				# landing that also stands on a different
				# platform (>= 7.5 px) is a real exit either way.
				var hw: float = _plan_half_w()
				var ph: float = _plan_height()
				var body := Rect2(float(fl["land_x"]) - hw,
						float(fl["land_y"]) - ph, 2.0 * hw, ph)
				var ov_mover: float = 0.0
				if at_land.intersects(body):
					ov_mover = minf(body.position.x + body.size.x,
							at_land.position.x + at_land.size.x) \
							- maxf(body.position.x, at_land.position.x)
				# A landing that also stands on a different
				# platform (>= 7.5 px overlap) is a real exit.
				var other_support := false
				for p2 in level["platforms"]:
					var r2 := Rect2()
					if str(p2.get("kind", "")) == "moving":
						r2 = _mover_rect_at(p2, t_land)
						if absf(r2.position.x - at_land.position.x) <= 1.0 \
								and absf(r2.position.y - at_land.position.y) <= 1.0 \
								and absf(r2.size.x - at_land.size.x) <= 1.0 \
								and absf(r2.size.y - at_land.size.y) <= 1.0:
							continue
					elif str(p2.get("kind", "")) in ["solid", "collapsing"]:
						r2 = Rect2(float(p2["x"]), float(p2["y"]),
								float(p2["w"]), float(p2["h"]))
					else:
						continue
					if not r2.intersects(body):
						continue
					var ov: float = minf(body.position.x + body.size.x,
							r2.position.x + r2.size.x) \
							- maxf(body.position.x, r2.position.x)
					if ov >= 7.5:
						other_support = true
						break
				# Catch check for a LIP landing: is there solid
				# ground below-ahead of the landing point (a
				# step-down, not a pit)? _drop_landing_exists
				# answers exactly that from the landing feet.
				# L129's lip has the wall top [660,708] y232
				# 21 px ahead, 32 px below — the hero drops
				# onto it and wins (old PASS 290). L014's lip
				# has only the pit below — reject.
				var catch_below: bool = _drop_landing_exists(level,
						Vector2(float(fl["land_x"]),
								float(fl["land_y"])), dir)
				if (ov_mover >= 7.5 or not catch_below) \
						and not other_support:
					return false
	return true


# ---------------------------------------------------------------------------
# Stage 1 (Path C): timed moving-saw run-in solver (design §2.5).
# ---------------------------------------------------------------------------

# Hero runs x0 -> x1 at 243 px/s from t_start on ground line y; the
# rect is tested every frame. Timed circles are sampled at each
# frame's t; static shapes use the ordinary test. With timed_only,
# only timed circles are tested: static cleanliness of the
# intermediate stances is already proven by the _plan_candidates
# scan that produced the takeoff (it breaks at the first statically
# bad stance), so re-testing statics here would only duplicate that
# proof at 60x the cost. Returns false on any hit, or when the run
# leaves ground (solids given and no ground under the rect).
func _run_segment_clean(x0: float, x1: float, y: float, t_start: float,
		lethal: Array, solids: Array = [], timed_only: bool = false) -> bool:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var speed: float = float(_player_cfg["run_speed"])
	var dir: float = 1.0 if x1 >= x0 else -1.0
	var dist: float = absf(x1 - x0)
	var n: int = int(ceil(dist / (speed * PLAN_DT)))
	for k in range(n + 1):
		var x: float = x0 + dir * minf(dist, float(k) * speed * PLAN_DT)
		var rect := Rect2(x - hw, y - ph, 2.0 * hw, ph)
		var t: float = t_start + float(k) * PLAN_DT
		for shape in lethal:
			if timed_only and not shape.has("saw"):
				continue
			if _shape_hits_rect_at(shape, rect, t):
				return false
		if not solids.is_empty():
			var grounded: bool = false
			for r in solids:
				var rr: Rect2 = r
				if absf(rr.position.y - y) <= 3.0 \
						and x >= rr.position.x - hw \
						and x <= rr.position.x + rr.size.x + hw:
					grounded = true
					break
			if not grounded:
				return false
	return true


# Minimum clearance (closest-distance minus r, px) of a jump flight
# against one moving saw, over frames 0..land_frame. The probe's
# clearance is the same quantity (simulated, not the set maximum).
func _saw_flight_clearance(x0: float, y0: float, traj: Dictionary,
		horiz: Dictionary, saw: Dictionary, t_take: float,
		land_frame: int) -> float:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var offs: Array = traj["offs"]
	var dxs: Array = horiz["dx"]
	var best: float = 1e9
	var n: int = mini(land_frame + 1, mini(offs.size(), dxs.size()))
	for f in range(n):
		var rect := Rect2(x0 + float(dxs[f]) - hw,
				y0 + float(offs[f]) - ph, 2.0 * hw, ph)
		var c: Vector2 = _saw_centre(saw, t_take + float(f) * PLAN_DT)
		var closest := Vector2(clampf(c.x, rect.position.x,
				rect.position.x + rect.size.x),
				clampf(c.y, rect.position.y,
				rect.position.y + rect.size.y))
		best = minf(best, closest.distance_to(c) - float(saw["r"]))
	return best


# Stage 1: is a landing stance safe from one moving saw for a whole
# period? Samples the disc at PLAN_DT from t_start; any hit means
# the hero cannot stand (or wait) there. Used by the walk-out filter
# and by the blind-wait guard in _decide (a hero must never WAIT on
# a stance the disc sweeps through: the wait traps him until the
# disc returns into him -- spike-d09 strategy 0 died exactly so,
# waiting at 665.4 while the disc swept back to 695).
func _saw_stance_safe_period(rect: Rect2, saw: Dictionary,
		period: float, t_start: float) -> bool:
	var shape: Dictionary = {"saw": saw, "radius": float(saw["r"])}
	var n: int = int(ceil(period / PLAN_DT))
	for k in range(n + 1):
		if _shape_hits_rect_at(shape, rect,
				t_start + float(k) * PLAN_DT):
			return false
	return true


# Stage 1: swept x-range [lo, hi] of a moving saw (path: segment
# bbox; swing: 13-sample arc), radius included.
func _saw_swept_x(saw: Dictionary) -> Array:
	var sr: float = float(saw["r"])
	if saw.has("path"):
		var pth: Dictionary = saw["path"]
		return [minf(float(saw["x"]), float(pth["x2"])) - sr,
				maxf(float(saw["x"]), float(pth["x2"])) + sr]
	var s0: Dictionary = saw["swing"]
	var piv := Vector2(float(s0["pivot_x"]), float(s0["pivot_y"]))
	var off: Vector2 = Vector2(float(saw["x"]),
			float(saw["y"])) - piv
	var half_arc: float = deg_to_rad(float(s0["arc_deg"])) * 0.5
	var lo: float = 1e9
	var hi: float = -1e9
	for k in range(13):
		var ang: float = -half_arc + 2.0 * half_arc * float(k) / 12.0
		var cc: Vector2 = piv + off.rotated(ang)
		lo = minf(lo, cc.x - sr)
		hi = maxf(hi, cc.x + sr)
	return [lo, hi]


# Stage 1: walk-out filter -- the cheap, provable stand-in for the
# probe's full walk-out simulation. After landing at land_x at
# t_land, the hero runs right (or left) at 243 px/s while the disc
# moves at most ~84 px/s, so the disc can never catch him from
# behind and can never reach him once he is past the sweep. The
# landing is walk-out-safe iff (a) the landing rect lies fully past
# the swept far edge, or (b) the disc is fully behind the hero at
# landing time (disc centre + r + hw < land_x), or (c) the landing
# stance is safe for a whole period. Validated against the probe:
# on spike-d09-patrol the (run + flight + filter) set is EXACTLY
# the probe's 465 lattice combos, and its largest floor rectangle
# is [661.3, 669.4] x [1.5, 1.7333] -- while the filter-less set's
# largest rectangle is the trap region (560.05-580.3) x
# (0.6667-1.5667), the region the first solver build picked and
# died in (landing 665, disc returning to 720).
func _saw_walkout_ok(land_x: float, land_y: float, saw: Dictionary,
		period: float, t_land: float, dir: float) -> bool:
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	var sw: Array = _saw_swept_x(saw)
	var far: float = float(sw[1]) if dir > 0.0 else float(sw[0])
	if dir > 0.0 and land_x - hw >= far - 1e-9:
		return true
	if dir < 0.0 and land_x + hw <= far + 1e-9:
		return true
	var c: Vector2 = _saw_centre(saw, t_land)
	if dir > 0.0 and c.x + float(saw["r"]) + hw < land_x:
		return true
	if dir < 0.0 and c.x - float(saw["r"]) - hw > land_x:
		return true
	var rect := Rect2(land_x - hw, land_y - ph, 2.0 * hw, ph)
	return _saw_stance_safe_period(rect, saw, period, t_land)


# Stage 1 (§2.5): cheap feasibility of one (takeoff, phase) combo:
# run-segment from dep_x at t_dep, one timed flight at t_take, and
# the walk-out filter on the landing. No followup check (that is
# the refine pass's job). t_shift shifts the DISC sampling time
# (flight, clearance, walkout) by one frame when the caller wants
# the probe's (checker) model; 0.0 is the game model. Returns
# {"ok": ...} with the flight.
func _saw_combo_feasible(tk: float, phi: float, dep_x: float,
		feet: Vector2, dir: float, saw: Dictionary, period: float,
		lethal: Array, solids: Array, timed: Array,
		flight_solids: Array, traj: Dictionary,
		cache: Dictionary, t_shift: float = 0.0) -> Dictionary:
	var speed: float = float(_player_cfg["run_speed"])
	var travel: float = absf(tk - dep_x) / speed
	var base: float = _elapsed + travel
	var delta: float = fposmod(phi - fposmod(base, period), period)
	var t_take: float = base + delta
	var t_dep: float = _elapsed + delta
	if not _run_segment_clean(dep_x, tk, feet.y, t_dep, lethal,
			solids, true):
		return {"ok": false}
	var horiz: Dictionary = _plan_dx(dir * speed, dir, cache)
	var fl: Dictionary = _plan_flight(tk, feet.y, traj, horiz, lethal,
			solids, t_take + t_shift, timed, flight_solids)
	if not bool(fl.get("ok", false)):
		return {"ok": false}
	var clear: float = _saw_flight_clearance(tk, feet.y, traj, horiz,
			saw, t_take + t_shift, int(fl.get("land_frame", 0)))
	var t_land: float = t_take + t_shift \
			+ float(fl.get("land_frame", 0)) * PLAN_DT
	if not _saw_walkout_ok(float(fl["land_x"]), float(fl["land_y"]),
			saw, period, t_land, dir):
		return {"ok": false}
	return {"ok": true, "takeoff": tk, "t_dep": t_dep,
			"t_take": t_take, "land_x": float(fl["land_x"]),
			"land_y": float(fl["land_y"]),
			"land_vx": float(fl["land_vx"]), "clearance": clear,
			"t_land": t_land}


func _saw_solve_done(res: Dictionary) -> Dictionary:
	_saw_solve_depth = maxi(0, _saw_solve_depth - 1)
	return res


# Stage 1 (§2.5, C1 fix): search (takeoff, t_dep) for a timed run-in
# over one moving saw. The hero departs the CURRENT stance (dep_x)
# at t_dep so arrival at the takeoff matches the saw phase; the hero
# never waits at the takeoff and never jumps late.
#
# Pick rule (the design's floor-rectangle rule, not a max-slack
# heuristic): scan (takeoff, takeoff-phase) exactly as the probe
# does -- with the probe's model (checker traj: offs and falling
# shifted down one frame; disc sampled one frame later via
# t_shift), so the rectangle found is the design's rectangle,
# not the larger game-true one; a combo is feasible iff
# run-segment + timed
# flight + the walk-out filter all pass; find the LARGEST-AREA
# axis-aligned rectangle with takeoff width >= 8.1 px (two
# lattice frames), phase width >= 0.10 s (six frames) -- area
# (Wx + 4.05) x (Wt + 1/60), the probe's definition -- and execute
# its CENTRE (phase edges refined to 1/60 s first). The centre
# combo must clear by >= 4.05 px (F3) and pass the full followup
# check at PLAN_DT refinement (game trajectory); if it fails, the
# next-largest rectangle is tried (up to 5). The refinement
# targets the EXECUTED combo: the harness fires the jump one
# frame (4.05 px) early, so the plan's takeoff is the S5 target
# (executed + 4.05) and its t_dep one frame earlier. NEVER the
# largest-rectangle centre of the unfiltered set: for d09-lattice
# that is the trap region, and the max-slack (Chebyshev) pick on
# the unfiltered set lands in it too (centre 570.18 / 1.1167,
# landing 665 inside the sweep, disc returning to 720 -- the
# first build's death). The floor-rect centre for d09-lattice is
# (665.35, 1.6167, clear 6.88).
func _solve_saw_runin(feet: Vector2, dir: float, saw: Dictionary,
		period: float, lethal: Array, solids: Array, timed: Array,
		flight_solids: Array, traj: Dictionary, cache: Dictionary,
		door_x: float) -> Dictionary:
	_saw_solve_depth += 1
	var speed: float = float(_player_cfg["run_speed"])
	var hw: float = _plan_half_w()
	var ph: float = _plan_height()
	if period <= 0.0:
		return _saw_solve_done({"ok": false})
	# Departure point: the current stance, iff safe for a whole
	# period (the hero waits there; it must clear the disc at
	# every phase). No backwards walking to find safe ground in
	# Stage 1 -- the level must supply safe approach ground.
	var dep_x: float = feet.x
	var dep_rect := Rect2(dep_x - hw, feet.y - ph, 2.0 * hw, ph)
	if not _saw_stance_safe_period(dep_rect, saw, period, _elapsed):
		return _saw_solve_done({"ok": false})
	# Checker model for the rectangle search: the probe (and the
	# design's §5.2 rectangle) samples the disc one frame later
	# than _plan_flight does at the same hero position --
	# _plan_flight's frame f is the probe's position k = f+1
	# (dxs[f] = (f+1) * 4.05, y = offs[f] = the probe's offs[k-1])
	# but sampled at t_take + f * DT, while the probe is at that
	# position at t_take + (f+1) * DT. The disc moves ~1.4 px /
	# frame, so the planner is ~1.4 px too permissive in the
	# flight check (d09 (661.30, 1.8833) clips the disc by 0.56 px
	# in the probe model and clears in the planner's). Passing
	# t_shift = PLAN_DT to _saw_combo_feasible samples the disc
	# at the probe's times (and lands the walkout filter at the
	# probe's t_land). The trajectory itself is NOT shifted:
	# _plan_trajectory's offs already are the checker's offs
	# (both start at -9.5); shifting them moves the hero a frame
	# high and inflates the rectangle. The refine pass below
	# verifies the executed combo with the GAME model
	# (t_shift = 0).
	# Swept zone (same construction as _plan_geometry's trigger).
	# Takeoffs are searched only inside swept zone +- 60 px
	# (the probe's scan range; C3 speed fallback, applied first).
	var sw: Array = _saw_swept_x(saw)
	var sw_lo: float = float(sw[0])
	var sw_hi: float = float(sw[1])
	var cands: Array = _plan_candidates(feet.x, feet.y, dir * speed,
			dir, lethal, solids, timed, _elapsed, true)
	var tks: Array = []
	for cand in cands:
		var tk: float = float(cand["x"])
		if tk >= sw_lo - 60.0 and tk <= sw_hi + 60.0:
			tks.append(tk)
	# F2 (Stage 2): sort takeoffs ascending. _plan_candidates
	# returns them in TRAVEL order, which is descending leftward
	# (dir=-1, nightmare mirror); the rectangle search below
	# assumes ascending tks (width test tks[i2]-tks[i1] >= 8.1,
	# area, tk_lo < tk_hi for refine). Rightward tks are already
	# ascending, so this is a no-op there.
	tks.sort()
	if tks.is_empty():
		return _saw_solve_done({"ok": false})
	# The rectangle search uses the CHECKER's y0 (the floor top),
	# not the hero's real feet.y. The design's §5.2 rectangle is
	# defined by the probe, which stands the hero at y0 =
	# floor_top exactly; the game really stands him 0.07 px
	# above the floor (Godot move_and_slide contact margin, see
	# the PLAN_AIR_DX note), and that 0.07 px flips two
	# knife-edge corners -- (632.95, 1.90) and (645.10, 2.0833)
	# are lethal by ~0.07 px in the probe and clear by ~0.04 px
	# in the game -- which makes [632.95, 645.10] x [1.90, 2.0833]
	# (area 3.24) a rectangle in the game model but not in the
	# probe, so the largest-rect rule picks it over the probe's
	# [661.30, 669.40] x [1.50, 1.7333] (area 3.04). Using the
	# floor top for the rectangle search restores the probe's
	# set (the game is 0.06 px MORE permissive, so a rect that
	# is a rectangle here is also one in the game). The refine
	# pass below keeps the REAL feet.y: the executed combo is
	# verified in the game model, where the hero really stands.
	var floor_top: float = feet.y
	var best_gap: float = 1.0
	for s in solids:
		var sr: Rect2 = s
		if dep_x >= sr.position.x - 0.01 \
				and dep_x <= sr.position.x + sr.size.x + 0.01:
			var gap: float = absf(sr.position.y - feet.y)
			if gap < best_gap:
				best_gap = gap
				floor_top = sr.position.y
	var feet_chk := Vector2(feet.x, floor_top)
	# Coarse pass: (takeoff, phase), phase step 0.05 s over one
	# period; feasibility = run + flight + walk-out filter.
	var coarse_step: float = 0.05
	var ph_vals: Array = []
	var pv: float = 0.0
	while pv < period - 1e-9:
		ph_vals.append(pv)
		pv += coarse_step
	var n_tk: int = tks.size()
	var n_ph: int = ph_vals.size()
	var feas: Array = []
	for i in range(n_tk):
		var row: Array = []
		for j in range(n_ph):
			var cb: Dictionary = _saw_combo_feasible(
					float(tks[i]), float(ph_vals[j]), dep_x, feet_chk,
					dir, saw, period, lethal, solids, timed,
					flight_solids, traj, cache, PLAN_DT)
			row.append(bool(cb.get("ok", false)))
		feas.append(row)
	# Column prefix sums: pref[j][i] = feasible count in tk rows
	# 0..i at phase j, so a rectangle's column test is O(1).
	var pref: Array = []
	for j in range(n_ph):
		var col: Array = []
		var run: int = 0
		for i in range(n_tk):
			if bool(feas[i][j]):
				run += 1
			col.append(run)
		pref.append(col)
	# Largest-area rectangles meeting the floor widths.
	var rects: Array = []
	for i1 in range(n_tk):
		for i2 in range(i1, n_tk):
			if float(tks[i2]) - float(tks[i1]) < 8.1 - 0.001:
				continue
			var run_start: int = -1
			for j in range(n_ph + 1):
				var all_ok: bool = false
				if j < n_ph:
					var cnt: int = int(pref[j][i2]) \
							- (int(pref[j][i1 - 1]) if i1 > 0 else 0)
					all_ok = cnt == i2 - i1 + 1
				if all_ok:
					if run_start < 0:
						run_start = j
				else:
					if run_start >= 0:
						var j1: int = run_start
						var j2: int = j - 1
						if float(ph_vals[j2]) - float(ph_vals[j1]) \
								>= 0.10 - 0.001:
							var area: float = (float(tks[i2]) \
									- float(tks[i1]) + 4.05) \
									* (float(ph_vals[j2]) \
									- float(ph_vals[j1]) + PLAN_DT)
							rects.append({"area": area,
									"i1": i1, "i2": i2,
									"j1": j1, "j2": j2})
						run_start = -1
	if rects.is_empty():
		return _saw_solve_done({"ok": false})
	rects.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["area"]) > float(b["area"]))
	# Rank by REFINED area, not coarse area. The coarse grid's
	# 0.05 s phase step quantises a rectangle's height, so a
	# coarse-larger rect can be refined-smaller: d09's
	# [641.05, 653.20] rect scores 2.70 coarse but 2.97 refined,
	# while the probe's [661.30, 669.40] rect scores 2.63 coarse
	# but 3.04 refined -- ranking by coarse area executes the
	# wrong centre. So refine the top 10 coarse rects' phase
	# edges to 1/60 s (verified at EVERY tk row -- the feasible
	# phi range shifts with tk, so testing only the centre row
	# would claim a rectangle that is not one; the first build's
	# rect [645.10, 657.25] x [1.6333, 1.95] was inflated exactly
	# so), then rank by the refined area.
	var refined_rects: Array = []
	for rect in rects.slice(0, 10):
		var i1: int = int(rect["i1"])
		var i2: int = int(rect["i2"])
		var j1: int = int(rect["j1"])
		var j2: int = int(rect["j2"])
		var tk_lo: float = float(tks[i1])
		var tk_hi: float = float(tks[i2])
		var phi_lo: float = float(ph_vals[j1])
		var phi_hi: float = float(ph_vals[j2])
		# Bound the walks against the ORIGINAL coarse edges: the
		# bound must not move with phi_hi/phi_lo (the walk assigns
		# phi_hi = probe_phi inside the loop, so `probe_phi <=
		# phi_hi + coarse_step` never terminates while combos stay
		# feasible -- vpatrol3 ran the hi walk to phi 111.28 s).
		# At most one coarse step (0.05 s, ~3 frames) past each
		# edge, which is all the 1/60 s refinement needs.
		var phi_hi_orig: float = phi_hi
		var probe_phi: float = phi_hi + PLAN_DT
		while probe_phi <= phi_hi_orig + coarse_step + 1e-9:
			var all_ok_hi: bool = true
			for i in range(i1, i2 + 1):
				var cb_hi: Dictionary = _saw_combo_feasible(
						float(tks[i]), probe_phi, dep_x, feet_chk,
						dir, saw, period, lethal, solids, timed,
						flight_solids, traj, cache, PLAN_DT)
				if not bool(cb_hi.get("ok", false)):
					all_ok_hi = false
					break
			if not all_ok_hi:
				break
			phi_hi = probe_phi
			probe_phi += PLAN_DT
		var phi_lo_orig: float = phi_lo
		probe_phi = phi_lo - PLAN_DT
		while probe_phi >= phi_lo_orig - coarse_step - 1e-9:
			var all_ok_lo: bool = true
			for i in range(i1, i2 + 1):
				var cb_lo: Dictionary = _saw_combo_feasible(
						float(tks[i]), probe_phi, dep_x, feet_chk,
						dir, saw, period, lethal, solids, timed,
						flight_solids, traj, cache, PLAN_DT)
				if not bool(cb_lo.get("ok", false)):
					all_ok_lo = false
					break
			if not all_ok_lo:
				break
			phi_lo = probe_phi
			probe_phi -= PLAN_DT
		var area_r: float = (tk_hi - tk_lo + 4.05) * (phi_hi - phi_lo + PLAN_DT)
		refined_rects.append({"area": area_r, "i1": i1, "i2": i2,
				"phi_lo": phi_lo, "phi_hi": phi_hi})
	refined_rects.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["area"]) > float(b["area"]))
	# Try the largest refined rectangles first (up to 5): take
	# the centre, and verify it at PLAN_DT with the full
	# followup check and F3 (centre clearance >= 4.05 px).
	# The first centre that passes is executed.
	var tried: int = 0
	for rect in refined_rects:
		if tried >= 5:
			break
		tried += 1
		var i1: int = int(rect["i1"])
		var i2: int = int(rect["i2"])
		var tk_lo: float = float(tks[i1])
		var tk_hi: float = float(tks[i2])
		var tk_c: float = 0.5 * (tk_lo + tk_hi)
		var phi_lo: float = float(rect["phi_lo"])
		var phi_hi: float = float(rect["phi_hi"])
		var phi_c: float = 0.5 * (phi_lo + phi_hi)
		# PLAN_DT refinement around the centre, targeting the
		# EXECUTED combo. The harness fires the jump one frame
		# (4.05 px) early: at _elapsed == t_take the feet are
		# exactly one frame short of the planned takeoff (d08:
		# planned 592.45 fired 588.40; d09: planned 661.30 fired
		# 657.25 -- the S5 branch fires at the first frame where
		# both windows hold, and the position lags the clock by
		# one frame because _decide runs before the frame's
		# movement update). So the plan's takeoff is the S5
		# TARGET (executed + 4.05) and its t_dep is one frame
		# earlier than the executed combo's departure; the combo
		# verified here (run + flight + walkout + useful +
		# followup, game trajectory, F3) is the EXECUTED one
		# (tk_exec, t_take). The planned combo (tk_exec + 4.05)
		# is a rectangle member by construction (the rectangle
		# is >= 8.1 px wide, so centre + 4.05 <= tk_hi).
		var tk_opts: Array = []
		for i in range(i1, i2 + 1):
			tk_opts.append(float(tks[i]))
		tk_opts.sort_custom(func(a: float, b: float) -> bool:
			return absf(a - tk_c) < absf(b - tk_c))
		var refined: Array = []
		for tk_exec in tk_opts.slice(0, 2):
			var tk_plan: float = float(tk_exec) + 4.05
			var travel_e: float = absf(float(tk_exec) - dep_x) / speed
			var base_e: float = _elapsed + travel_e
			var delta_c: float = fposmod(phi_c \
					- fposmod(base_e, period), period)
			var t_dep_c: float = _elapsed + delta_c
			for m in range(-3, 4):
				var t_dep2: float = t_dep_c + float(m) * PLAN_DT
				if t_dep2 < _elapsed:
					continue
				var t_take2: float = t_dep2 + travel_e
				var cb2: Dictionary = _saw_combo_feasible(
						float(tk_exec), fposmod(t_take2, period),
						dep_x, feet, dir, saw, period, lethal,
						solids, timed, flight_solids, traj, cache)
				if not bool(cb2.get("ok", false)):
					continue
				var clear2: float = float(cb2["clearance"])
				if clear2 < PLAN_KNIFE_EDGE:
					continue
				# True run: the hero actually departs one frame
				# earlier than the combo's t_dep (the S5 target
				# is one frame ahead of the executed takeoff),
				# so re-check the run at the actual departure
				# time; the combo's own run check is one frame
				# late in the departure and models the hero
				# 4.05 px behind his true position.
				var t_dep_act: float = t_dep2 - PLAN_DT
				if t_dep_act < _elapsed:
					continue
				if not _run_segment_clean(dep_x, float(tk_exec),
						feet.y, t_dep_act, lethal, solids, true):
					continue
				var entry0b: float = _plan_next_entry(feet.x,
						feet.y, lethal, solids, dir, door_x,
						_elapsed)
				if not _plan_flight_useful(float(cb2["land_x"]),
						float(cb2["land_y"]), feet, entry0b,
						lethal, solids, timed, dir, door_x,
						t_take2, float(cb2["t_land"])):
					continue
				if not _plan_followup_ok(float(cb2["land_x"]),
						float(cb2["land_y"]), float(cb2["land_vx"]),
						dir, traj, cache, lethal, solids, door_x,
						float(cb2["t_land"]), timed, flight_solids):
					continue
				var phase2: float = fposmod(t_take2, period)
				var dist2: float = absf(float(tk_exec) - tk_c) \
						+ speed * absf(phase2 - phi_c)
				refined.append({"takeoff": tk_plan,
						"exec_takeoff": float(tk_exec),
						"t_dep": t_dep_act, "t_take": t_take2,
						"clearance": clear2, "dist": dist2})
		if refined.is_empty():
			continue
		refined.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if absf(float(a["dist"]) - float(b["dist"])) > 0.01:
				return float(a["dist"]) < float(b["dist"])
			return float(a["clearance"]) > float(b["clearance"]))
		var pick: Dictionary = refined[0]
		var phase_p: float = fposmod(float(pick["t_take"]), period)
		# Marginal is judged on the EXECUTED point (the combo
		# that actually fires), not the S5 target. The 0.001 /
		# 0.0001 guards are float-error guards only: tk values
		# are lattice multiples of 4.05 and phases multiples of
		# 1/60, so a true distance is 0 or >= one step; the
		# guards keep a 4.05 (one full step) from reading as
		# marginal through float error.
		var marg: bool = absf(float(pick["exec_takeoff"]) - tk_lo) \
						< PLAN_KNIFE_EDGE - 0.001 \
				or absf(tk_hi - float(pick["exec_takeoff"])) \
						< PLAN_KNIFE_EDGE - 0.001 \
				or absf(phase_p - phi_lo) < PLAN_DT - 0.0001 \
				or absf(phi_hi - phase_p) < PLAN_DT - 0.0001
		print("SAW_RUNIN_PICK takeoff=%.2f exec=%.2f t_dep=%.4f t_take=%.4f "
				% [float(pick["takeoff"]), float(pick["exec_takeoff"]),
				float(pick["t_dep"]), float(pick["t_take"])]
				+ "phase=%.4f clearance=%.2f rect=[%.2f,%.2f]x[%.4f,%.4f] marginal=%s"
				% [phase_p, float(pick["clearance"]), tk_lo, tk_hi,
				phi_lo, phi_hi, str(marg)])
		return _saw_solve_done({"ok": true,
				"takeoff": float(pick["takeoff"]),
				"t_dep": float(pick["t_dep"]),
				"takeoff_time": float(pick["t_take"]),
				"timed_kind": "saw_runin", "board": false,
				"brake_x": -1.0, "dep_x": dep_x, "saw": saw,
				"marginal": marg, "clearance": float(pick["clearance"])})
	return _saw_solve_done({"ok": false})


func _compute_plan(level: Dictionary, feet: Vector2,
		dir: float) -> Dictionary:
	var geo: Dictionary = _plan_geometry(level, feet, dir)
	if not bool(geo.get("ok", false)):
		return {"ok": false, "engaged": false}
	var lethal: Array = geo["lethal"]
	var solids: Array = geo["solids"]
	var timed: Array = geo["timed"]
	var flight_solids: Array = geo["flight_solids"]
	# Stage 2 pillar fix: the landed trigger pillar stays a pure
	# lethal rect in the planner (hazard_node.gd: its solid is
	# disabled once dropped, overlap = lethal) -- flights must
	# clear it and land on the floor past it. No pillar-top
	# landing exists in the real game; see the P5 scope fix in
	# _plan_geometry, which is what lets the planner engage here.
	var door_x: float = float(level["door"]["x"])
	# Stage 1 (§2.5): a timed-saw run-in is the immediate action
	# only when the saw is the nearest hard entry. The solver runs
	# BEFORE the timed departure plan (mover/dashed); if a plain
	# obstacle lies between the hero and the timed takeoff, fall
	# through to plain planning and re-solve after it lands. Failed
	# solves are throttled to one per 24 px of approach (the plain
	# planner re-checks every 4.05 px when engaged).
	var timed_saws: Array = geo.get("timed_saws", [])
	if not timed_saws.is_empty():
		var saw_best: Dictionary = {}
		var saw_best_d: float = 1e9
		for s in timed_saws:
			var sd: float = (float(s["x"]) - feet.x) * dir
			if sd >= -20.0 and sd < saw_best_d:
				saw_best_d = sd
				saw_best = s
		if not saw_best.is_empty():
			var per_s: float = _saw_period(saw_best)
			var key_s: String = str(float(saw_best["x"])) + "/" \
					+ str(float(saw_best["y"])) + "/" + str(per_s)
			var throttled: bool = key_s == _saw_last_solve_key \
					and absf(feet.x - _saw_last_solve_x) < 24.0
			if not throttled and per_s > 0.0:
				_saw_last_solve_key = key_s
				_saw_last_solve_x = feet.x
				var traj_s: Dictionary = _plan_trajectory()
				var cache_s: Dictionary = {}
				var ms0: int = Time.get_ticks_msec()
				var sol: Dictionary = _solve_saw_runin(feet, dir,
						saw_best, per_s, lethal, solids, timed,
						flight_solids, traj_s, cache_s, door_x)
				print("SAW_RUNIN_SOLVE ms=%d ok=%s feet=%.2f" % [
						Time.get_ticks_msec() - ms0,
						str(bool(sol.get("ok", false))), feet.x])
				if bool(sol.get("ok", false)):
					# S1 defence in depth: never adopt a plan
					# whose departure is already past.
					if float(sol.get("t_dep", -1.0)) >= _elapsed:
						var lethal_plain: Array = []
						for sh in lethal:
							if not sh.has("saw"):
								lethal_plain.append(sh)
						var entry_plain: float = _plan_next_entry(
								feet.x, feet.y, lethal_plain, solids,
								dir, door_x)
						var shadowed_s: bool = (dir > 0.0 \
										and entry_plain \
										< float(sol["takeoff"])) \
								or (dir < 0.0 and entry_plain \
										> float(sol["takeoff"]))
						if not shadowed_s:
							return sol
	# Nearest plain entry ahead (lethal / wall / step face). Gaps
	# produce no entry here, so this is the obstacle a timed plan
	# must not shadow.
	var entry0: float = _plan_next_entry(feet.x, feet.y, lethal,
			solids, dir, door_x)
	# Timed departure first: a mover/dashed crossing is solved as
	# (takeoff, t_dep), not as a static jump -- but ONLY when it is
	# the immediate action. If a plain obstacle lies between the hero
	# and the timed takeoff (strip at 300 vs mover takeoff 432.5 on
	# D15S1V1; strip at 520 vs dashed takeoff ~612 on D12S1V1),
	# returning the timed plan makes _decide hold the plan and run
	# straight into the strip. Fall through to plain planning; the
	# timed plan is re-solved after the strip jump lands.
	var tp: Dictionary = _timed_departure_plan(level, feet, dir, timed)
	if bool(tp.get("ok", false)):
		var tp_takeoff: float = float(tp.get("takeoff", 0.0))
		var shadowed: bool = (dir > 0.0 and entry0 < tp_takeoff) \
				or (dir < 0.0 and entry0 > tp_takeoff)
		if not shadowed:
			return tp
	if not _plan_engaged(feet, lethal, solids, dir, timed):
		return {"ok": false, "engaged": false}
	var vx0: float = 0.0
	if _player != null and is_instance_valid(_player):
		vx0 = _player.velocity.x
	var traj: Dictionary = _plan_trajectory()
	var cache: Dictionary = {}
	var t0: float = _elapsed
	_last_blocked_by = ""
	var active_win: Dictionary = _active_window(level, feet, dir,
			lethal, solids, timed, t0, traj)
	if not bool(active_win.get("ok", false)) \
			and str(active_win.get("blocked_by", "")) != "":
		_last_blocked_by = str(active_win["blocked_by"])
	var cands: Array = _plan_candidates(feet.x, feet.y, vx0, dir, lethal,
			solids, timed, t0)
	var feasible: Array = []
	var fail_frames: Dictionary = {}
	for ci in range(cands.size()):
		var cand: Dictionary = cands[ci]
		var horiz: Dictionary = _plan_dx(float(cand["vx"]), dir, cache)
		var fl: Dictionary = _plan_flight(float(cand["x"]), feet.y, traj,
				horiz, lethal, solids, t0, timed, flight_solids)
		if not bool(fl.get("ok", false)):
			fail_frames[ci] = int(fl.get("fail_frame", 0))
			continue
		var entry: float = _plan_next_entry(float(fl["land_x"]),
				float(fl["land_y"]), lethal, solids, dir, door_x,
				t0 + float(fl.get("land_frame", 0)) * PLAN_DT)
		if not _plan_flight_useful(float(fl["land_x"]),
				float(fl["land_y"]), feet, entry0, lethal, solids,
				timed, dir, door_x, t0,
				t0 + float(fl.get("land_frame", 0)) * PLAN_DT):
			continue
		feasible.append({"takeoff": float(cand["x"]),
				"land_x": float(fl["land_x"]),
				"land_y": float(fl["land_y"]),
				"land_vx": float(fl["land_vx"]),
				"runup": _plan_entry_dist(entry, float(fl["land_x"]), dir),
				"brake_x": -1.0,
				"step_back": bool(cand.get("step_back", false)),
				"t_land": t0 + float(fl.get("land_frame", 0)) * PLAN_DT})
	var picked: Dictionary = _plan_pick(feasible, dir, traj, cache,
			lethal, solids, door_x, t0, timed, flight_solids, active_win)
	if bool(picked.get("ok", false)):
		return picked
	# Fallback: shorten the jump by releasing the stick mid-air. Some
	# tight chains are infeasible at full speed (the full-speed landing
	# overshoots the gap before the next obstacle) but feasible when
	# the flight is braked to land earlier in the gap. Only brake
	# frames up to the no-brake failure frame can change the outcome.
	var braked: Array = []
	for ci in range(cands.size()):
		var cand2: Dictionary = cands[ci]
		var fail_at: int = int(fail_frames.get(ci, 999))
		# Lane P: brake at EVERY frame 8..44, not just the 4-frame grid.
		# A chained landing window can be narrower than one lattice
		# step (L140: the strip jump must land in [277.5, 281.2] to
		# take the column jump; the 4-frame grid lands at 276.55
		# (lethal, 1 px strip overlap) or 284.65 (past the window),
		# while bf=21 lands at 280.6). Brake landings are one
		# lattice step apart on the full grid, so any window >= 4.05
		# px wide is hittable. Cost is bounded by the memo (§1b).
		for bf in range(8, 45):
			if bf > fail_at and fail_frames.has(ci):
				continue
			var horiz2: Dictionary = _plan_dx_braked(float(cand2["vx"]),
					dir, bf, cache)
			var fl2: Dictionary = _plan_flight(float(cand2["x"]), feet.y,
					traj, horiz2, lethal, solids, t0, timed, flight_solids)
			if not bool(fl2.get("ok", false)):
				continue
			var entry2: float = _plan_next_entry(float(fl2["land_x"]),
					float(fl2["land_y"]), lethal, solids, dir, door_x,
					t0 + float(fl2.get("land_frame", 0)) * PLAN_DT)
			if not _plan_flight_useful(float(fl2["land_x"]),
					float(fl2["land_y"]), feet, entry0, lethal, solids,
					timed, dir, door_x, t0,
					t0 + float(fl2.get("land_frame", 0)) * PLAN_DT):
				continue
			var dxs2: Array = horiz2["dx"]
			# Brake margin in the direction of travel (dxs2 is
			# signed; the old literal -3.0 pointed the wrong way
			# for dir < 0).
			var brake_x: float = float(cand2["x"]) + float(dxs2[bf - 1]) \
					- 3.0 * dir
			braked.append({"takeoff": float(cand2["x"]),
					"land_x": float(fl2["land_x"]),
					"land_y": float(fl2["land_y"]),
					"land_vx": float(fl2["land_vx"]),
					"runup": _plan_entry_dist(entry2, float(fl2["land_x"]), dir),
					"brake_x": brake_x,
					"step_back": bool(cand2.get("step_back", false)),
					"t_land": t0 + float(fl2.get("land_frame", 0)) * PLAN_DT})
	var bp: Dictionary = _plan_pick(braked, dir, traj, cache, lethal,
			solids, door_x, t0, timed, flight_solids, active_win)
	if bool(bp.get("ok", false)):
		return bp
	if _last_blocked_by != "":
		return {"ok": false, "engaged": true,
				"blocked_by": _last_blocked_by}
	return {"ok": false, "engaged": true}


# ---------------------------------------------------------------------------
# Greedy policy
# ---------------------------------------------------------------------------


# Door 12 D12 (01 Dec 2026): the flap driver owns Door-12 levels
# (L056-L060). A waypoint follower over the §6 routes
# (DESIGN-SPEC.md §6): each waypoint is [x, target_feet] in
# 720-space; the flap controller holds the hero at the target
# feet line (flap when the feet are below it and falling -- a
# flap rises ~62 px, so the feet oscillate in [target-62,
# target]). The A and C final approaches carry a gate: inside
# the gate's x-range the hero only moves while his feet are
# inside the entry window (the door rects are 54 px tall against
# a 62 px flap oscillation, so an ungated crossing can pass
# over the door). The D pipes need no gate: a mistimed entry
# bumps the pipe's solid side face and slides down into the gap
# (the pipes are solid, not lethal; the side spikes sit outside
# every gap's flight line). The B final approach needs no gate:
# the pillar is gone by then (attempt_timers sink it at 8.6 s)
# and the hero lands on the ledge and walks into the door. The
# E climb needs no gate: the route flies over the corner pillar
# at feet 40, then drops into the door rect from above.
func _flap_route(lid: String) -> Dictionary:
	match lid:
		"L056":
			return {"wps": [[300.0, 340.0], [700.0, 340.0], [1000.0, 340.0], [1175.0, 340.0]],
					"gate": {"x0": 1040.0, "x1": 1200.0, "lo": 300.0, "hi": 342.0}}
		"L057":
			return {"wps": [[500.0, 170.0], [950.0, 170.0], [150.0, 170.0], [940.0, 170.0], [85.0, 344.0]],
					"gate": {}}
		"L058":
			return {"wps": [[600.0, 330.0], [78.0, 330.0], [600.0, 360.0], [1000.0, 380.0], [1127.0, 380.0]],
					"gate": {"x0": 1050.0, "x1": 1200.0, "lo": 336.0, "hi": 382.0}}
		"L059":
			return {"wps": [[265.0, 334.0], [407.0, 382.0], [551.0, 238.0], [695.0, 562.0],
							[839.0, 336.0], [983.0, 384.0], [1127.0, 384.0], [1180.0, 388.0],
							[1127.0, 384.0], [983.0, 382.0], [839.0, 352.0], [695.0, 548.0],
							[551.0, 284.0], [407.0, 404.0], [265.0, 372.0], [73.0, 346.0]],
					"gate": {}}
		"L060":
			return {"wps": [[1150.0, 560.0], [150.0, 500.0], [1150.0, 440.0], [150.0, 380.0],
							[1000.0, 320.0], [300.0, 200.0], [70.0, 40.0], [25.0, 40.0], [25.0, 148.0]],
					"gate": {}}
	return {}


func _flap_d12_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L056", "L057", "L058", "L059", "L060"]:
		return {}
	var route: Dictionary = _flap_route(lid)
	if route.is_empty():
		return {}
	var wps: Array = route["wps"]
	if _flap_wp >= wps.size():
		return {}
	var wp: Array = wps[_flap_wp]
	var wx: float = float(wp[0])
	var wfeet: float = float(wp[1])
	# Advance when the hero reaches the waypoint's x (or passes
	# it in the leg's direction). The last waypoint also needs
	# the feet on the target line, so the driver stays in control
	# through a final descent (E's drop into the door).
	var prev_x: float = float(level["spawn"]["x"]) if _flap_wp == 0 else float(wps[_flap_wp - 1][0])
	var leg_dir: float = signf(wx - prev_x)
	var is_last: bool = _flap_wp == wps.size() - 1
	var reached: bool = absf(wx - feet.x) < 14.0 \
			or (leg_dir > 0.0 and feet.x > wx + 14.0) \
			or (leg_dir < 0.0 and feet.x < wx - 14.0)
	if is_last:
		reached = absf(wx - feet.x) < 14.0 and absf(wfeet - feet.y) < 25.0
	if reached:
		_flap_wp += 1
		if _flap_wp >= wps.size():
			return {}
		wp = wps[_flap_wp]
		wx = float(wp[0])
		wfeet = float(wp[1])
	var dxw: float = wx - feet.x
	var move_dir := 0.0
	if absf(dxw) > 10.0:
		move_dir = signf(dxw)
	# Gate (A and C final approaches): inside the gate's x-range
	# the hero only moves while his feet are inside the entry
	# window; otherwise he hovers (flapping to hold the target
	# line) and the no-progress counter pauses (waiting=true).
	var waiting := false
	var gate: Dictionary = route.get("gate", {})
	if not gate.is_empty():
		var gx0: float = float(gate["x0"])
		var gx1: float = float(gate["x1"])
		if feet.x >= gx0 and feet.x <= gx1:
			if feet.y < float(gate["lo"]) or feet.y > float(gate["hi"]):
				move_dir = 0.0
				waiting = true
	# Flap: on the floor, jump only to climb (the target line is
	# above the perch -- otherwise walk off the edge); in the air,
	# flap when the feet are below the target line and falling
	# (vy >= 0). Above the line the hero falls toward it
	# unpowered -- that is how descents happen (B final, D P4
	# lineup, E drop). The flap is edge-triggered, so a one-frame
	# true is a single flap; the condition is false again while
	# rising, so no double-flap.
	var jump := false
	if on_floor:
		if wfeet < feet.y - 5.0:
			jump = true
	elif feet.y > wfeet and _vy() >= 0.0:
		jump = true
	# Pulse the jump: the player is edge-triggered (a held jump
	# fires once), so a continuously-true flap condition would
	# flap once and then hold the action down forever while the
	# hero falls -- L059 P2->P3 (fix cycle 1): the target drops
	# 144 px, the condition stays true for the whole climb, the
	# action never releases, no second flap ever fires, and the
	# hero falls to the death plane. Enforce a minimum 0.15 s
	# between taps: shorter than the 0.20 s rise, so a climb
	# chains flaps every 0.15 s and a hold re-taps as soon as
	# the feet cross the target line.
	if jump and _elapsed - _flap_last_tap < 0.15:
		jump = false
	if jump:
		_flap_last_tap = _elapsed
	return {"dir": move_dir, "jump": jump, "waiting": waiting}


# Door 13 D13 (01 Dec 2026): gravity driver state helpers.
func _grav_flipped() -> bool:
	# Live toggle state of the hero (TTPlayer in game mode,
	# HarnessPlayer in harness mode -- both carry
	# gravity_flipped; Object.get() returns null when absent).
	if _player != null and is_instance_valid(_player):
		var v: Variant = _player.get("gravity_flipped")
		if v != null:
			return bool(v)
	return false


func _d13_bar_extended(level: Dictionary) -> bool:
	# Is the L064 drop_bar fully extended right now? Game mode:
	# the live runtime state (level_runtime.gd publishes
	# d13_bar_extended every frame). Harness mode: the analytic
	# cycle (the bar starts RETRACTED at load: off_s retracted
	# -> drop_s dropping -> on_s extended -> retract_s
	# retracting, repeating). No drop_bar in the level = false.
	if _drive_kind != "harness" and _door_runtime != null \
			and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("d13_bar_extended")
		if v != null:
			return bool(v)
	for p in (level.get("platforms", []) as Array):
		if str(p.get("kind", "")) != "drop_bar":
			continue
		var cyc: float = float(p.get("off_s", 3.0)) \
				+ float(p.get("drop_s", 0.13)) \
				+ float(p.get("on_s", 1.6)) \
				+ float(p.get("retract_s", 0.13))
		var lo: float = float(p.get("off_s", 3.0)) \
				+ float(p.get("drop_s", 0.13))
		var hi: float = lo + float(p.get("on_s", 1.6))
		var t: float = fmod(_elapsed, cyc) if cyc > 0.0 else 0.0
		return t >= lo and t < hi
	return false


# Door 13 fix1 (01 Dec 2026): the vanish_on_flip trigger of the
# level's flagged platform, if any: {"ge": bool, "x": float} --
# the flip-up arms the fade when the hero's centre-x is >= x
# (hero_cx_ge) or <= x (hero_cx_le). {} when the level carries
# no flagged platform (every level but L061).
func _d13_notch2_trigger(level: Dictionary) -> Dictionary:
	for p in (level.get("platforms", []) as Array):
		var pd := p as Dictionary
		if pd.has("vanish_on_flip"):
			var vf: Dictionary = pd["vanish_on_flip"]
			var trg: Dictionary = vf["trigger"]
			return {"ge": str(trg.get("kind", "")) == "hero_cx_ge",
					"x": float(trg.get("x", 0.0))}
	return {}


func _d13_notch2_present(level: Dictionary) -> bool:
	# Is the L061 notch2 present right now? Game mode: the live
	# runtime state (level_runtime.gd publishes
	# d13_notch2_present every frame). Harness mode: the analytic
	# model -- the notch arms on the driver's own flip-up at/after
	# the trigger x (see _d13_notch2_arm_t, set where the driver
	# fires a flip-up jump), then fades after fade_delay_s +
	# fade_s. No flagged platform in the level = present (true).
	if _drive_kind != "harness" and _door_runtime != null \
			and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("d13_notch2_present")
		if v != null:
			return bool(v)
	if _d13_notch2_arm_t < 0.0:
		return true
	for p in (level.get("platforms", []) as Array):
		var pd := p as Dictionary
		if pd.has("vanish_on_flip"):
			var vf: Dictionary = pd["vanish_on_flip"]
			var total: float = float(vf.get("fade_delay_s", 0.0)) \
					+ float(vf.get("fade_s", 0.0))
			return _elapsed < _d13_notch2_arm_t + total
	return true


func _gravity_route(lid: String) -> Dictionary:
	# Waypoints [flip_x, target_feet, land_x, midair?]: flip_x is
	# where the hero flips, target_feet is the feet level after
	# the flip (the surface he lands on), land_x is where he
	# should be when he lands (== flip_x for a vertical
	# rise/fall, offset when the official drifts during the
	# rise/fall), and midair (1.0) allows the flip to fire while
	# falling (only the L061 drop-through flip-up at 689, over
	# the void, may fire mid-air; every other flip-up waits for
	# the hero to land first, or it fires while he is still
	# falling toward a bar and rises to the level top instead
	# of under it, as the L063 hop-2 flip-up did).
	# L061 A: up 71, down 134, up 173, down 301, up 432, down
	# 615 (drop-through: the falling platform drops away, the
	# hero flips up mid-air at 689), up 689, down 904, up 994,
	# down 994 (first excursion: a 4-frame ceiling stand, as the
	# official's f2557-2560 -- it is this excursion that latches
	# the notch2 fade), up 994, down 1152 (second excursion:
	# the ceiling run 994-1152 through the vacated notch span,
	# stand at 1152, drop into the door -- the official's final
	# leg, f2595-2696; fix1, F-1). The old P6 bypass (drop at
	# 1096 + mid-air flip-up at 1154 past the bar's right face
	# 1150) is deleted: the official never performs it -- the
	# notch vanishes (F-1) and he runs the ceiling to x576
	# (1152) and stands there.
	# L062 B: up 119, down 203, up 373, down 433 onto pillar 2
	# top, walk off to the floor at 464, up 613, down 683, up
	# 809, down 869 onto pillar 4 top, walk right to 952, drop
	# to the floor, up 947, down 905 onto pillar 4 top, up 907,
	# down 1190 into the door. (The official's second 453.5
	# pillar-4 drop is skipped: the ceiling from 907 to 1190 is
	# clear under the top bar, then on the level top.)
	# L063 C: up 71, down 285 onto bar 1, up 301, down 635 onto
	# bar 2, up 597, down 879 onto bar 3, up 894 (drifting right
	# under the top bar to land_x 1014 on its underside, feet
	# 139), down 1155 into the door from above.
	# L064 D: up 159 (drop_bar wait at cx <= 272 before x288),
	# down 313 falling right to the long bar at 512, up 623
	# (ceiling stand under the nub318), down 653 to the long
	# bar, up 790, down 1159 into the door.
	# L065 E: up 291 to the bar underside, down 412 to the
	# floor at 456, up 557, down 682 to the floor at 726, up
	# 813, down 1011 to the floor at 1055, up 1137 to the
	# ceiling band underside, then the return leg left: down
	# 1064 to the bar top at 1020, up 958, down 778 to the bar
	# top at 734, up 707, down 583 to the bar top at 539, up
	# 535, down 264 to the bar top at 220, up 216, down 60 to
	# the bar top at 60 (vertical: drifting left would fall
	# off the bar's left edge at x48), then walk right into
	# the door (the driver owns the level until the win).
	match lid:
		"L061":
			return {"wps": [[71.0, 91.0, 71.0], [134.0, 486.0, 134.0],
					[173.0, 91.0, 292.0], [301.0, 486.0, 301.0],
					[432.0, 91.0, 432.0], [615.0, 486.0, 615.0],
					[689.0, 91.0, 689.0, 1.0], [904.0, 486.0, 904.0],
					[994.0, 91.0, 994.0], [994.0, 486.0, 994.0],
					[994.0, 91.0, 994.0], [1152.0, 486.0, 1152.0]]}
		"L062":
			return {"wps": [[119.0, 139.0, 119.0], [217.0, 486.0, 217.0],
					[373.0, 139.0, 400.0], [433.0, 388.0, 433.0],
					[464.0, 486.0, 464.0], [613.0, 139.0, 613.0],
					[683.0, 486.0, 683.0], [809.0, 139.0, 860.0],
					[869.0, 388.0, 869.0], [952.0, 486.0, 952.0],
					[947.0, 139.0, 947.0], [905.0, 388.0, 905.0],
					[907.0, 139.0, 907.0], [1190.0, 486.0, 1190.0]]}
		"L063":
			return {"wps": [[71.0, 139.0, 180.0], [285.0, 580.0, 285.0],
					[301.0, 139.0, 420.0], [635.0, 580.0, 635.0],
					[597.0, 139.0, 720.0], [879.0, 580.0, 879.0],
					[894.0, 139.0, 1014.0], [1155.0, 532.0, 1155.0]]}
		"L064":
			return {"wps": [[159.0, 91.0, 159.0], [313.0, 582.0, 512.0],
					[623.0, 91.0, 623.0], [653.0, 582.0, 653.0],
					[790.0, 91.0, 790.0], [1159.0, 534.0, 1159.0]]}
		"L065":
			return {"wps": [[291.0, 427.0, 291.0], [412.0, 534.0, 456.0],
					[557.0, 427.0, 557.0], [682.0, 534.0, 726.0],
					[813.0, 427.0, 830.0], [1011.0, 534.0, 1055.0],
					[1137.0, 139.0, 1137.0], [1064.0, 246.0, 1020.0],
					[958.0, 139.0, 958.0], [778.0, 246.0, 734.0],
					[695.0, 139.0, 695.0], [583.0, 246.0, 539.0],
					[535.0, 139.0, 535.0], [495.0, 246.0, 495.0],
					[415.0, 139.0, 415.0], [264.0, 246.0, 220.0],
					[216.0, 139.0, 216.0], [60.0, 246.0, 60.0]]}
	return {}


func _gravity_d13_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L061", "L062", "L063", "L064", "L065"]:
		return {}
	var route: Dictionary = _gravity_route(lid)
	if route.is_empty():
		return {}
	var wps: Array = route["wps"]
	# Waypoints exhausted: own the level until the win -- seek
	# the door, never flip (a generic-planner jump would flip
	# gravity, which is never harmless on a flip level).
	if _grav_wp >= wps.size():
		var door: Dictionary = level["door"]
		var ddx: float = float(door["x"]) - feet.x
		var mdir := 0.0
		if absf(ddx) > 10.0:
			mdir = signf(ddx)
		return {"dir": mdir, "jump": false, "waiting": false}
	var wp: Array = wps[_grav_wp]
	var fx: float = float(wp[0])
	var tfeet: float = float(wp[1])
	var lx: float = float(wp[2])
	var midair: bool = wp.size() > 3 and float(wp[3]) > 0.5
	# need_flip: the target surface is ABOVE the surface the
	# hero is coming from (the previous waypoint's target, or
	# the spawn feet for the first waypoint) -- an absolute
	# threshold cannot work, because the L065 bar underside
	# (feet 427) is a ceiling while the L065 bar top (feet 246)
	# is a floor. Flip up to a surface above, flip down to one
	# below.
	var prev_tfeet: float = float(level["spawn"]["y"]) \
			if _grav_wp == 0 else float(wps[_grav_wp - 1][1])
	var need_flip: bool = tfeet < prev_tfeet
	var flipped: bool = _grav_flipped()
	var vy: float = _vy()
	# Settled: on a surface in either orientation, or clamped at
	# the level top (flipped, feet <= ~96, |vy| small -- the top
	# is not a body, so is_on_floor() is false there).
	var settled: bool = on_floor \
			or (flipped and feet.y <= 96.0 and absf(vy) < 50.0)
	# Advance: (a) a drop into the void advances on the flip
	# itself -- the flipped state matches the target and the
	# hero is at the flip x (this is what lets the L061
	# drop-through waypoints advance while the hero falls
	# through the void toward the mid-air flip-up). Only a
	# waypoint whose NEXT waypoint is midair-flagged is a drop
	# into the void; every other waypoint advances on (b), once
	# the hero is settled on the target surface near the
	# landing x. (A flip-down onto a narrow bar must NOT
	# advance on the flip: the driver would steer toward the
	# next waypoint's land_x during the long fall and overshoot
	# the bar into the void, as the L063 hop-3 flip-down did.)
	var _next_midair: bool = _grav_wp + 1 < wps.size() \
			and (wps[_grav_wp + 1] as Array).size() > 3 \
			and float((wps[_grav_wp + 1] as Array)[3]) > 0.5
	if (lx == fx and _next_midair and flipped == need_flip \
			and absf(feet.x - fx) < 14.0) \
			or (settled and absf(feet.x - lx) < 40.0 \
					and absf(feet.y - tfeet) < 30.0):
		_grav_wp += 1
		if _grav_wp >= wps.size():
			var door2: Dictionary = level["door"]
			var ddx2: float = float(door2["x"]) - feet.x
			var mdir2 := 0.0
			if absf(ddx2) > 10.0:
				mdir2 = signf(ddx2)
			return {"dir": mdir2, "jump": false, "waiting": false}
		wp = wps[_grav_wp]
		fx = float(wp[0])
		tfeet = float(wp[1])
		lx = float(wp[2])
		midair = wp.size() > 3 and float(wp[3]) > 0.5
		prev_tfeet = float(level["spawn"]["y"]) \
				if _grav_wp == 0 else float(wps[_grav_wp - 1][1])
		need_flip = tfeet < prev_tfeet
		flipped = _grav_flipped()
		vy = _vy()
		settled = on_floor \
				or (flipped and feet.y <= 96.0 and absf(vy) < 50.0)
	# Movement: toward the flip x while settled on a surface;
	# toward the landing x while rising/falling (the drift the
	# official uses on the L063 final rise and the L064/L065
	# falls). A vertical flip (land_x == flip_x) holds still
	# in the air. Falling past a top bar: fall straight down
	# until the feet are below the bars (feet > 139 = the bar
	# bottom y100 + the 39 px body) before steering sideways
	# -- steering into a bar's left face while still overlapping
	# its y-range slides the hero down the face into the void
	# (the L061 drop-through at 689: the hero falls past the
	# falling platform's span and must be below the ceiling
	# bars before steering toward the mid-air flip-up).
	var move_dir := 0.0
	var target_x: float = fx if settled else lx
	if absf(target_x - feet.x) > 10.0:
		move_dir = signf(target_x - feet.x)
	if not settled and not flipped and vy > 0.0 and feet.y <= 139.0:
		move_dir = 0.0
	# Wrong-surface recovery: settled on a surface that is not
	# the waypoint's target (feet mismatch > 30 px), not flipped,
	# target below -- walk toward the landing x past the deadband
	# so the hero walks off the edge and falls to the target.
	# The flip-down fires up to 14 px early and the hero's body
	# can catch a pillar top (L062: pillar 1 at 203, pillar 3
	# at 683); without this the 10 px deadband holds him still
	# on the wrong surface forever. The target is the LANDING x,
	# not the flip x: retargeting to the flip x (01 Dec 2026)
	# regressed L065 -- the hero oscillates on nub P6 around the
	# flip x (587.3 vs 583) instead of walking off toward the
	# bar top at 539.
	if settled and not flipped and not need_flip \
			and absf(feet.y - tfeet) > 30.0:
		if absf(lx - feet.x) > 2.0:
			move_dir = signf(lx - feet.x)
		else:
			move_dir = 1.0
	# L064 drop_bar wait (M4): on the ceiling, do not cross the
	# bar's x-range [288,332] while it is extended -- wait at
	# cx <= 272 (the hero's right edge 279.5 clears the bar's
	# left face 288). The bar state is live in game mode, the
	# analytic cycle in harness mode.
	var waiting := false
	if lid == "L064" and flipped and feet.x < 288.0 and lx > 288.0 \
			and _d13_bar_extended(level):
		if feet.x >= 272.0:
			move_dir = 0.0
			waiting = true
		# (below 272 the hero still walks right toward the wait line)
	# Flip: near the flip x, the flipped state is wrong for the
	# target, and the hero is flippable -- settled on a surface,
	# or (only on a midair-flagged waypoint) falling (vy > 0,
	# normal gravity) toward a target above (the L061 mid-air
	# flip-up at x689, over the void). Never
	# flip while rising (vy < 0): that would send the hero back
	# down. A non-flagged flip-up never fires mid-air: the hero
	# is falling toward a bar/floor and must land first.
	var jump := false
	if absf(feet.x - fx) < 14.0 and flipped != need_flip:
		if settled:
			jump = true
		elif midair and not flipped and vy > 50.0 and tfeet < feet.y:
			jump = true
	# Pulse the jump: the flip is edge-triggered (a held jump
	# fires once), so enforce 0.15 s between taps (same rule as
	# the flap driver -- a climb chains flips every 0.15 s).
	if jump and _elapsed - _grav_last_tap < 0.15:
		jump = false
	if jump:
		_grav_last_tap = _elapsed
	return {"dir": move_dir, "jump": jump, "waiting": waiting}


# Door 14 D14 (01 Dec 2026): the movement routes -- one
# waypoint dict per step. Fields: kind (jump/run/drop/ride/
# wait_jump/wait_drop/ride_drop/wait_disc_fall), jx (jump or
# walk-off x), feet (target feet y after the step), lx (landing
# x), mover (platform index, -1 = none), mover_top (the mover's
# live top y to wait for / ride to), mover_top_min/max (a live
# top WINDOW to wait for -- a boarding window on a rising mover
# with no rest to wait for), mover_x (the mover's live left x
# to wait for, horizontal sliders), drop_x (ride_drop: the hero
# x at which to walk off the mover), wait_saw_hidden (L068: wait
# until the rolling saw is hidden before dropping),
# wait_burst_clear_s (L067: wait until the burst saws will stay
# OFF for at least that many seconds -- a ride that outlasts
# the OFF window is a death), wait_platr (L067: wait until the
# episodic platR is PRESENT before jumping onto it),
# waive_feet_y_on_mover (drop onto a rising mover: the landing
# feet-y varies with the drop moment, so waive it while he
# stands on the mover), edge_x (wait_disc_fall: pre-position x
# on the block while waiting for the min window).
# L068's route goes via the LEFT end (the lower-bar nub at
# [1214,368] blocks the right end for the fixed-height frozen
# jump -- no takeoff both clears the nub and lands on a bar;
# see IMPLEMENTATION.md D14-DRIVER-1).
func _d14_route(lid: String) -> Dictionary:
	match lid:
		"L066":
			return {"wps": [
				{"kind": "jump", "jx": 610.0, "feet": 486.0,
					"lx": 690.0},
				{"kind": "ride", "mover": 6, "jx": 1115.0,
					"feet": 342.0, "lx": 800.0, "mover_top": 342.0,
					"mover_rest": 486.0, "wait_x": 1000.0},
				# D14 fix-round 1 (F-1): jx 768 -> 772, lx 700 -> 690.
				# The bar spikes are 20 px tall now (y320-340, left
				# edge x714); the old landing at ~709.4 grazes the
				# spike rect's left edge. Taking off 4 px further
				# right and steering to a landing 10 px further
				# left shifts the descent clear of x714 (new
				# landing ~693.5).
				{"kind": "jump", "jx": 772.0, "feet": 342.0,
					"lx": 690.0},
				{"kind": "jump", "jx": 640.0, "feet": 342.0,
					"lx": 560.0},
				{"kind": "run", "lx": 121.0, "feet": 342.0},
			]}
		"L067":
			return {"wps": [
				# D14 fix-round 1 (M-3/M-4/M-5): P1 rest 712 (was
				# 678). wait_burst_clear_s: board P1 only when
				# the burst saws will stay OFF for >= 7.5 s --
				# the 6.13 s ride + jump margin. "Hidden now"
				# alone is NOT enough: at t=0 the saws are
				# hidden but turn ON at t=2, mid-ride, and the
				# hero dies at P1's top (the cycle-1 rise is
				# inside the ON window). The cycle-2 rest
				# [10.68,12.68] has 23.4 s of OFF ahead.
				{"kind": "wait_jump", "mover": 5, "jx": 85.0,
					"feet": 712.0, "lx": 268.0, "mover_top": 712.0,
					"wait_burst_clear_s": 7.5},
				# D14 fix-round 1 (M-6): wait_platr -- jump off
				# P1 only while platR is PRESENT (it is a
				# timing gate, hidden ~95% of the time; jumping
				# while it is hidden drops the hero to the
				# floor). P1's top always lands inside a
				# platR-present window by design, so this is a
				# safety net, not the timing.
				{"kind": "wait_jump", "mover": 5, "jx": 380.0,
					"feet": 310.0, "lx": 470.0, "mover_top": 252.0,
					"wait_platr": true},
				# D14 fix-round 1 (M-7): boarding-window drop
				# onto the RISING platR2 (no rest to wait for --
				# it rests off-screen at y720). Drop from
				# platR's right edge (jx 1006) when platR2's
				# top is in [540,600] (t 22.28-23.08, cycle 2);
				# the ~0.5 s fall lands him on platR2 at feet
				# ~500-565 while it is still rising. The
				# feet-y check is waived while he stands on
				# platR2 (the mover IS the surface -- the
				# landing feet-y varies with the drop moment).
				{"kind": "wait_drop", "mover": 7, "jx": 1006.0,
					"feet": 535.0, "lx": 1120.0,
					"mover_top_min": 540.0, "mover_top_max": 600.0,
					"waive_feet_y_on_mover": true},
				{"kind": "wait_jump", "mover": 7, "jx": 1140.0,
					"feet": 144.0, "lx": 1200.0, "mover_top": 190.0},
				{"kind": "run", "lx": 1223.0, "feet": 144.0},
			]}
		"L068":
			return {"wps": [
				{"kind": "wait_drop", "mover": -1, "jx": 130.0,
					"feet": 240.0, "lx": 160.0,
					"wait_saw_hidden": true},
				# D14 fix round (cycle 1, rev. 3.5): the bar nubs
				# are VISUAL (the official hero walks through them --
				# final win runs right along the bottom bar past the
				# nub, f10948-11176; the F-4 spine h94 + solid nub
					# made the jump-over-nub unthreadable, 5 px
					# window). Run right along the middle bar, under
					# the spine, to x680 -- no jump.
				{"kind": "run", "lx": 680.0, "feet": 240.0},
				{"kind": "drop", "jx": 1198.0, "feet": 388.0,
					"lx": 1210.0},
				# D14 fix round (cycle 1, rev. 2): the old route
				# walked left along the lower bar to x48, crossing
				# the nub [636,368,20,16] -- but the nub + spine 2
				# [624,288,44,40] make the crossing impossible
				# (1-px window: feet must be in (367,368) to clear
				# both), and the left wall blocks the x48 drop
				# anyway. The official win route drops down the
				# right side instead: walk right off the lower
				# bar's edge, steer left in the fall, land on the
				# bottom bar at ~1230, then run left to the door.
				{"kind": "drop", "jx": 1215.0, "feet": 532.0,
					"lx": 1220.0},
				{"kind": "run", "lx": 1177.0, "feet": 532.0},
			]}
		"L069":
			return {"wps": [
				# D14 fix-round 1 (M-9..M-13): pre-position at the
				# block's right edge (edge_x 662 -- the block
				# spans 624-670, the hero is 15 px wide, so his
				# body 654.5-669.5 sits just inside the edge)
				# during the wait, then walk off at min start.
				{"kind": "wait_disc_fall", "lx": 647.0, "feet": 674.0,
					"edge_x": 662.0},
			]}
		"L070":
			return {"wps": [
				{"kind": "jump", "jx": 920.0, "feet": 290.0,
					"lx": 837.0},
				{"kind": "jump", "jx": 820.0, "feet": 338.0,
					"lx": 741.0},
				{"kind": "jump", "jx": 724.0, "feet": 386.0,
					"lx": 645.0},
				{"kind": "jump", "jx": 628.0, "feet": 434.0,
					"lx": 549.0},
				{"kind": "jump", "jx": 532.0, "feet": 482.0,
					"lx": 453.0},
				{"kind": "drop", "jx": 435.0, "feet": 532.0,
					"lx": 430.0},
				{"kind": "wait_jump", "mover": 7, "jx": 370.0,
					# D14 fix-round 1 (M-14/F-9): E lift rest 560 (was 546).
					"feet": 560.0, "lx": 280.0, "mover_top": 560.0},
				{"kind": "ride", "mover": 7, "jx": 200.0,
					"feet": 98.0, "lx": 200.0, "mover_top": 100.0},
				# D14 fix round (cycle 1, rev. 4): hop from the
				# lift onto the top-left bar. The lift's top (100)
				# and the bar's top (98) are co-located (same x
				# 142-282), so walking never transfers him -- he
				# stays on the lift and its 1.0-s rest_b return
				# carries him back down to 546 (measured: fell
				# to the lift at t=13.50 in rev. 3/4). A small hop
				# (jx 220, land 260) puts him on the bar (one_way,
				# lands from above) before the return, and the
				# slider wait then runs safely on the bar.
				{"kind": "jump", "jx": 220.0, "feet": 98.0,
					"lx": 260.0},
				# D14 fix round (cycle 1, rev. 3): jx 280 -> 260 --
				# the old jx sat 2 px from the top-left bar's right
				# edge (282), so waiting there tipped him off the
				# bar onto the returning E lift; 260 is safely on
				# the bar (22 px from the edge) and still over the
				# slider's left end (240) for the jump down.
				{"kind": "wait_jump", "mover": 9, "jx": 260.0,
					"feet": 144.0, "lx": 300.0, "mover_x": 240.0},
				# D14 fix round (cycle 1, rev. 12): drop_x 1040 ->
				# 1020. Walk-off was stuck at x~1187 (the
				# slider's rightmost edge) for drop_x 1050 and
				# 1040 -- he starts walking only once the slider
				# is already near its rightmost, so the walk-off
				# tracks the slider, not drop_x. Empirically the
				# walk-off sits ~147 px right of drop_x (not the
				# modelled 93); drop_x 1020 should put the
				# walk-off at ~1167, landing the ~14 px rightward
				# drift on pillar 3 (1060-1198) instead of past
				# its right edge.
				{"kind": "ride_drop", "mover": 9, "jx": 300.0,
					"feet": 240.0, "lx": 1129.0, "drop_x": 1020.0},
				{"kind": "run", "lx": 1129.0, "feet": 240.0},
			]}
	return {}


func _d14_on_mover(level: Dictionary, pi: int, feet: Vector2) -> bool:
	# True when the hero is standing on mover pi (feet within
	# 6 px of the mover's live top, centre over its span).
	if pi < 0:
		return false
	var r: Rect2 = _d14_live_rect(pi, level)
	return absf(feet.y - r.position.y) <= 6.0 \
			and feet.x >= r.position.x - 4.0 \
			and feet.x <= r.end.x + 4.0


func _d14_mover_ready(level: Dictionary, wp: Dictionary) -> bool:
	# True when the waypoint's mover is at its waited position
	# (live top == mover_top, and/or live left x == mover_x).
	# mover_top_min/mover_top_max: true when the live top is
	# inside the window (a boarding window on a rising mover --
	# the window is crossed once per cycle, on the rise, so no
	# separate rising check is needed). No mover field = always
	# ready (the wait is on something else, e.g. the saw).
	var pi: int = int(wp.get("mover", -1))
	if pi < 0:
		return true
	var r: Rect2 = _d14_live_rect(pi, level)
	if wp.has("mover_top"):
		if absf(r.position.y - float(wp["mover_top"])) > 6.0:
			return false
	if wp.has("mover_top_min") or wp.has("mover_top_max"):
		var top: float = r.position.y
		if top < float(wp.get("mover_top_min", -1e9)) \
				or top > float(wp.get("mover_top_max", 1e9)):
			return false
	if wp.has("mover_x"):
		if absf(r.position.x - float(wp["mover_x"])) > 20.0:
			return false
	return true


func _d14_burst_off_remaining(level: Dictionary) -> float:
	# Seconds until the L067 burst saws next turn ON (analytic,
	# from the burst dict + the attempt clock -- the runtime
	# computes visibility from the same formula, so this is
	# exact in both modes). Returns 0.0 when they are ON now,
	# and 1e9 when the level has no burst saws.
	var hazards: Array = level.get("hazards", []) as Array
	for h in hazards:
		var hd: Dictionary = h as Dictionary
		if str(hd.get("type", "")) == "saw" and hd.has("burst"):
			var b: Dictionary = hd["burst"]
			var on: float = float(b.get("on", 0.0))
			var period: float = float(b.get("period", 0.0))
			var phase: float = float(b.get("phase", 0.0))
			if period <= 0.0:
				return 1e9
			var u: float = fposmod(_elapsed - phase, period)
			if u < on:
				return 0.0
			return period - u
	return 1e9


func _d14_platr_present(level: Dictionary) -> bool:
	# True when the episodic L067 platR (platform index 6) is
	# PRESENT right now (not in its hide leg). Game mode reads
	# the node's is_hidden_now() (authoritative); harness mode
	# uses the analytic hide cycle (rest_a+travel+rest_b
	# present, return hidden, after start_delay).
	var pi: int = 6
	if _d14_mover_nodes.has(pi):
		var n: Node = _d14_mover_nodes[pi]
		if is_instance_valid(n) and n.has_method("is_hidden_now"):
			return not bool(n.call("is_hidden_now"))
	var plats: Array = level.get("platforms", []) as Array
	if pi >= plats.size():
		return true
	var p: Dictionary = plats[pi]
	var sd: float = float(p.get("start_delay", 0.0))
	var period: float = float(p.get("period", 0.0))
	var present: float = float(p.get("rest_a", 0.0)) \
		+ float(p.get("travel", 0.0)) + float(p.get("rest_b", 0.0))
	if period <= 0.0 or _elapsed < sd:
		return _elapsed >= sd and present > 0.0
	return fposmod(_elapsed - sd, period) < present


func _d14_saw_hidden(level: Dictionary) -> bool:
	# True when the L068 rolling saw is hidden (in its re-entry
	# gap) -- the safe window to drop to the middle bar. Reads
	# live state in game mode (authoritative); in harness mode
	# the analytic roll cycle (roll 5.67 s, hide 10.3 s).
	var live: Array = _saw_live()
	if not live.is_empty():
		for st in live:
			var d: Dictionary = st as Dictionary
			if d.has("visible"):
				return not bool(d["visible"])
	var hazards: Array = level.get("hazards", []) as Array
	for h in hazards:
		var hd: Dictionary = h as Dictionary
		if str(hd.get("type", "")) == "saw" and hd.has("roll"):
			var rl: Dictionary = hd["roll"]
			if str(rl.get("return", "")) == "hide":
				var fx: Variant = rl.get("from_x", 0.0)
				if typeof(fx) != TYPE_STRING:
					var total: float = absf(float(rl.get("to_x", 0.0)) \
							- float(fx))
					var spd: float = float(rl.get("speed", 0.0))
					if total > 0.0 and spd > 0.0:
						var dur: float = total / spd
						var cyc: float = dur \
								+ float(rl.get("reentry_s", 0.0))
						if cyc > 0.0:
							return fposmod(_elapsed, cyc) >= dur
	return true


func _d14_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L066", "L067", "L068", "L069", "L070"]:
		return {}
	var route: Dictionary = _d14_route(lid)
	if route.is_empty():
		return {}
	var wps: Array = route["wps"]
	# Waypoints exhausted: own the level until the win -- seek
	# the door, never jump (a generic-planner jump would not
	# know the mover rides or the disc window).
	if _d14_wp >= wps.size():
		var door: Dictionary = level["door"]
		var ddx: float = float(door["x"]) - feet.x
		var mdir := 0.0
		if absf(ddx) > 10.0:
			mdir = signf(ddx)
		return {"dir": mdir, "jump": false, "waiting": false}
	var wp: Dictionary = wps[_d14_wp]
	var kind: String = str(wp.get("kind", "jump"))
	var jx: float = float(wp.get("jx", 0.0))
	var tfeet: float = float(wp.get("feet", 0.0))
	var lx: float = float(wp.get("lx", 0.0))
	var vy: float = _vy()
	var settled: bool = on_floor
	# Debug (D14 fix cycle 1): trace the driver state every 30
	# steps so a stuck waypoint is visible in the log.
	if _elapsed * 60.0 < 1.0 or fmod(_elapsed * 60.0, 30.0) < 1.0:
		print("D14_DRV id=%s t=%.2f wp=%d kind=%s jx=%.0f lx=%.0f tfeet=%.0f feet=(%.1f,%.1f) settled=%s mover=%d ready=%s disc_r=%.1f saw_hidden=%s" % [
				lid, _elapsed, _d14_wp, kind, jx, lx, tfeet,
				feet.x, feet.y, str(settled), int(wp.get("mover", -1)),
				str(_d14_mover_ready(level, wp)),
				_d14_disc_radius(level), str(_d14_saw_hidden(level))])
	# Advance: settled on the target surface near the landing
	# x (same tolerance as the gravity driver). The disc-fall
	# waypoint advances once the hero is falling (the door
	# fires mid-fall, so there is no landing to wait for).
	# Fix cycle 1: for a waypoint with a mover, ALSO require
	# the mover to be at its waited position -- otherwise a
	# rising mover passing through the target height fires
	# the advance early (L067 wp=1: P1 at y336, within 30 px
	# of platR's 310, while still rising to 252). EXCEPT when
	# the hero is standing ON that mover (he just landed on a
	# clocked mover that is already leaving the waited
	# position -- L070 wp=6: the E lift starts rising the
	# moment rest_a expires, so requiring it to still be at
	# rest after landing strands the hero on the ride).
	var adv: bool = false
	if kind == "wait_disc_fall":
		adv = not settled and vy > 0.0 and feet.y > 200.0
	else:
		var _mready: bool = _d14_mover_ready(level, wp)
		var _on_mover: bool = int(wp.get("mover", -1)) >= 0 \
			and _d14_on_mover(level, int(wp.get("mover", -1)), feet)
		if _on_mover:
			_mready = true
		# D14 fix-round 2, cycle 2 (M2-1): a board-triggered
		# (rise_on_board) mover never returns to its top once the
		# hero has stepped off onto the target surface -- the
		# clocked A lift used to cycle back up under his feet and
		# re-arm _mready, the triggered lift does not. For a
		# "ride" waypoint, once the hero is off the mover with
		# his feet on the target surface (feet at tfeet), the
		# mover's position only matters for boarding, not for
		# advancing -- mirrors the crossing probe's cycle-2
		# stepped-off fix. Scoped to ride wps.
		if kind == "ride" and not _on_mover \
				and absf(feet.y - tfeet) <= 6.0:
			_mready = true
		# D14 fix-round 1 (M-7): a drop onto a RISING mover
		# lands at a feet-y that varies with the drop moment
		# (the mover keeps rising during the fall), so when
		# the waypoint asks for it AND the hero stands on the
		# mover, waive the feet-y check -- the mover IS the
		# surface. The |feet.x - lx| check still applies.
		# Scoped to the waypoint (wp2 only): wp3 needs the
		# feet-y check to tell "on platR2 at 190" from "on
		# the ledge at 144".
		var _feet_ok: bool = absf(feet.y - tfeet) < 30.0 \
			or (bool(wp.get("waive_feet_y_on_mover", false)) and _on_mover)
		adv = settled and absf(feet.x - lx) < 40.0 \
				and _feet_ok and _mready
	if adv:
		_d14_wp += 1
		if _d14_wp >= wps.size():
			var door2: Dictionary = level["door"]
			var ddx2: float = float(door2["x"]) - feet.x
			var mdir2 := 0.0
			if absf(ddx2) > 10.0:
				mdir2 = signf(ddx2)
			return {"dir": mdir2, "jump": false, "waiting": false}
		wp = wps[_d14_wp]
		kind = str(wp.get("kind", "jump"))
		jx = float(wp.get("jx", 0.0))
		tfeet = float(wp.get("feet", 0.0))
		lx = float(wp.get("lx", 0.0))
	# Movement / jump per kind.
	var move_dir := 0.0
	var jump := false
	var waiting := false
	var pi: int = int(wp.get("mover", -1))
	match kind:
		"jump":
			# Walk toward the jump x; jump when near it and
			# settled. While airborne, steer toward the
			# landing x. Fix cycle 1: when jumping, KEEP a
			# horizontal velocity toward the landing (the old
			# code left move_dir=0 at the jump point, so the
			# hero jumped vertically in place and never
			# cleared the nub -- L068 wp=1 oscillated at
			# x628 forever).
			# D15-FIX-16: tight walk-to/jump windows (4/6 px, not
			# 10/14). The loose windows let the hero jump up to 10 px
			# past a gap-climb takeoff, putting his 15 px body under
			# the bar above the gap (gap4 jump 1: right edge 1012.2
			# vs gap edge 1008 -- jump truncated at feet 519).
			if settled:
				if absf(jx - feet.x) > 4.0:
					move_dir = signf(jx - feet.x)
				elif absf(feet.x - jx) < 6.0:
					jump = true
					move_dir = signf(lx - feet.x) \
							if absf(lx - feet.x) > 10.0 else 0.0
			else:
				if absf(lx - feet.x) > 10.0:
					move_dir = signf(lx - feet.x)
		"run":
			if settled:
				if absf(lx - feet.x) > 10.0:
					move_dir = signf(lx - feet.x)
			else:
				if absf(lx - feet.x) > 10.0:
					move_dir = signf(lx - feet.x)
		"drop":
			# Walk toward the walk-off x and keep going past
			# it in the direction of (lx - jx) so the hero
			# falls off the edge. Do NOT turn back once past
			# jx (fix cycle 1: the old code walked back toward
			# lx when lx==jx, stranding the hero on the ledge
			# oscillating around x130). The route guarantees
			# lx != jx, with lx beyond jx in the drop
			# direction. While airborne, steer toward lx.
			if settled:
				var ddir: float = signf(lx - jx)
				if ddir == 0.0:
					ddir = 1.0
				move_dir = ddir
			else:
				if absf(lx - feet.x) > 10.0:
					move_dir = signf(lx - feet.x)
		"wait_jump":
			# Wait for the mover at its waited position, then
			# jump at jx. While waiting, walk toward jx (and
			# hold there -- waiting=true so the no-progress
			# check does not kill the wait). When jumping,
			# keep a horizontal velocity toward the landing
			# (fix cycle 1, same as "jump").
			# D14 fix-round 1 (M-5/M-6): two extra gates. The
			# burst gate (wait_burst_clear_s) requires the
			# burst saws to stay OFF for the whole ride ahead;
			# the platR gate (wait_platr) requires the episodic
			# platR to be PRESENT before jumping onto it.
			var _wj_ready: bool = _d14_mover_ready(level, wp)
			if wp.has("wait_burst_clear_s"):
				_wj_ready = _wj_ready and _d14_burst_off_remaining(level) \
					>= float(wp["wait_burst_clear_s"])
			if bool(wp.get("wait_platr", false)):
				_wj_ready = _wj_ready and _d14_platr_present(level)
			if _wj_ready:
				if settled:
					if absf(jx - feet.x) > 10.0:
						move_dir = signf(jx - feet.x)
					elif absf(feet.x - jx) < 14.0:
						jump = true
						move_dir = signf(lx - feet.x) \
								if absf(lx - feet.x) > 10.0 else 0.0
				else:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
			else:
				if settled and absf(jx - feet.x) > 10.0:
					move_dir = signf(jx - feet.x)
				else:
					waiting = true
		"wait_drop":
			# Wait for the mover (or the saw, L068) at its
			# waited position, then walk off at jx. While
			# waiting, walk toward jx and hold there.
			var ready: bool = _d14_mover_ready(level, wp)
			if bool(wp.get("wait_saw_hidden", false)):
				ready = ready and _d14_saw_hidden(level)
			if ready:
				if settled:
					var ddir2: float = signf(lx - jx)
					if ddir2 == 0.0:
						ddir2 = 1.0
					move_dir = ddir2
				else:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
			else:
				if settled and absf(jx - feet.x) > 10.0:
					move_dir = signf(jx - feet.x)
				else:
					waiting = true
		"ride":
			# Board the mover at jx, ride it until its live
			# top reaches mover_top, then step off toward lx.
			# If the hero is already standing on the mover
			# (landed on it by the previous waypoint), skip
			# the boarding and ride directly. If he has
			# already stepped off (hero on the target surface),
			# walk toward lx -- NOT back to jx (fix: the old
			# else-branch walked back to the boarding x after
			# stepping off, stranding the hero on the bar /
			# dropping him in the lift gap).
			# Fix cycle 1: for a mover at rest (the A/E lifts
			# are board-triggered, rise_on_board), wait for
			# the mover at its rest top (mover_rest)
			# before walking to jx -- walking to jx while
			# the lift is up drops the hero into the lift
			# gap (no floor at x1080-1150). While waiting,
			# hold at wait_x (a safe floor spot).
			if _d14_on_mover(level, pi, feet):
				var mr: Rect2 = _d14_live_rect(pi, level)
				if absf(mr.position.y - float(wp.get("mover_top", 0.0))) \
						<= 6.0:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
					else:
						move_dir = 0.0
				else:
					# Ride: stay centred on the mover so it
					# does not slide out from under the hero.
					var mcx: float = mr.position.x + mr.size.x * 0.5
					if absf(mcx - feet.x) > 10.0:
						move_dir = signf(mcx - feet.x)
					waiting = true
			else:
				var mr3: Rect2 = _d14_live_rect(pi, level)
				if absf(feet.y - tfeet) <= 6.0:
					# Stepped off onto the target surface:
					# continue toward lx. (D14 fix-round 2,
					# cycle 2, M2-1: the mover's position only
					# matters for BOARDING -- a board-triggered
					# mover never returns to its top once the
					# hero has stepped off, so requiring it at
					# top strands the hero on the bar. Mirrors
					# the crossing probe's cycle-2 stepped-off
					# fix.)
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
					else:
						move_dir = 0.0
				elif wp.has("mover_rest"):
					var rest_top: float = float(wp["mover_rest"])
					if absf(mr3.position.y - rest_top) > 6.0:
						# Mover not at rest yet: hold at
						# wait_x (safe floor), do not walk
						# to jx (the lift gap has no floor).
						var wx: float = float(wp.get("wait_x", jx))
						if absf(wx - feet.x) > 10.0:
							move_dir = signf(wx - feet.x)
						else:
							waiting = true
					elif settled:
						if absf(jx - feet.x) > 10.0:
							move_dir = signf(jx - feet.x)
						else:
							waiting = true
					else:
						if absf(lx - feet.x) > 10.0:
							move_dir = signf(lx - feet.x)
				elif settled:
					if absf(jx - feet.x) > 10.0:
						move_dir = signf(jx - feet.x)
					else:
						waiting = true
				else:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
		"ride_drop":
			# Board the mover at jx, ride it right until the
			# hero's x reaches drop_x, then walk off (drop)
			# onto the target below.
			if _d14_on_mover(level, pi, feet):
				if feet.x >= float(wp.get("drop_x", 0.0)) - 20.0:
					move_dir = 1.0
				else:
					var mr2: Rect2 = _d14_live_rect(pi, level)
					var mcx2: float = mr2.position.x \
							+ mr2.size.x * 0.5
					if absf(mcx2 - feet.x) > 10.0:
						move_dir = signf(mcx2 - feet.x)
					waiting = true
			else:
				# D14 fix round (cycle 1, rev. 8): when he has
				# walked to/past the drop point (feet.x >=
				# drop_x) but is no longer counted on the mover
				# (his centre passed the slider's right edge),
				# keep walking RIGHT off the edge (move_dir=1.0)
				# -- walking back toward lx (1129, left) pulled
				# him back onto the slider and he looped forever
				# (rev. 7 trace: 45 s on the slider). Once he is
				# airborne the not-settled branch below steers him
				# left toward lx, landing him on pillar 3.
				# Below the drop point, jx is still the boarding
				# target.
				if settled:
					if feet.x >= float(wp.get("drop_x", 0.0)) - 20.0:
						move_dir = 1.0
					elif absf(jx - feet.x) > 10.0:
						move_dir = signf(jx - feet.x)
					else:
						waiting = true
				else:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
		"wait_disc_fall":
			# D14 fix-round 1 (M-9..M-13, F-7): wait on the block
			# until the live disc radius is <= 22 (lethal_r --
			# the disc kills nothing at or below it), then WALK
			# off (no hop) and fall. The threshold carries a
			# +0.5 epsilon: the live radius is exactly r_min
			# during hold_min, but a float hair above 22.0
			# would otherwise miss the 33-fr window entirely.
			# The bunny-hop jump+fall (~1.34 s) does NOT fit
			# in the 33-fr (1.1 s) min window -- the fall alone
			# needs 31.8 fr and the door-light overlap is at
			# 29.8 fr, so the fall must start at min start
			# (margin ~3.2 fr). Pre-position at the block's
			# right edge (edge_x) DURING the wait, so the
			# walk-off at min start is only ~15 px (~2 ticks)
			# instead of the 24 px from the centre.
			var r: float = _d14_disc_radius(level)
			if r < 0.0 or r > 22.5:
				waiting = true
				if settled and wp.has("edge_x"):
					var ex: float = float(wp["edge_x"])
					if absf(ex - feet.x) > 6.0:
						move_dir = signf(ex - feet.x)
			else:
				if settled:
					# Walk right off the edge (no jump).
					move_dir = 1.0
				else:
					# In the air, steer toward the door x.
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (same rule as the flap /
	# gravity drivers).
	if jump and _elapsed - _d14_last_tap < 0.15:
		jump = false
	if jump:
		_d14_last_tap = _elapsed
	return {"dir": move_dir, "jump": jump, "waiting": waiting}


# Door 15 D15 (02 Dec 2026): wraparound routes. Waypoint kinds:
# "fall" -- walk toward jx (the walk-off edge; jx==0 means the
# hero is already airborne, e.g. a re-entry fall) and steer to lx
# while airborne; advances on a fresh wrap, or on landing back
# near lx after being airborne (the door was missed -- the
# exhausted fallback seeks the LIVE door). "land" -- same walk /
# steer, advances on settling near lx at tfeet. "jump" -- jump at
# jx, land at lx (D14 pattern). "run" -- walk to lx (advances on
# settling at tfeet, or on a fresh wrap). All coords are
# 720-space, hero x is centre-x, feet are platform tops.
func _d15_route(lid: String) -> Dictionary:
	match lid:
		"L071":
			return {"wps": [
				# Walk right off the crossbar's right end (x718),
				# fall at ~710, exit bottom in the slide window
				# [480,800] (fires the slide + spikes). Advance
				# on the wrap.
				{"kind": "fall", "jx": 718.0, "lx": 710.0,
					"feet": 288.0, "ddir": 1.0},
				# Re-enter top at ~710, fall steering left to 685,
				# touch the SLID door (cx696, rect x678-714)
				# mid-fall. The slide is done 0.35 s after the
				# exit; he reaches door height ~0.51 s after it.
				{"kind": "fall", "jx": 0.0, "lx": 685.0,
					"feet": 288.0, "ddir": 0.0},
			]}
		"L072":
			return {"wps": [
				# Walk left off the lower bar (x1152), fall steering
				# to 1030, exit bottom (wrap 1). Approach columns
				# clear the r16 saws by >= 24 px (x640 clears saw
				# 596 by 36.5 px; tightest is x340 vs saw 308 at
				# 24.5 px). The driver steers immediately on
				# re-entry, so each lateral move completes above
				# the saw band (y588-620).
				{"kind": "fall", "jx": 1152.0, "lx": 1030.0,
					"feet": 288.0, "ddir": -1.0},
				{"kind": "fall", "jx": 0.0, "lx": 830.0,
					"feet": 288.0, "ddir": 0.0},
				{"kind": "fall", "jx": 0.0, "lx": 640.0,
					"feet": 288.0, "ddir": 0.0},
				{"kind": "fall", "jx": 0.0, "lx": 490.0,
					"feet": 288.0, "ddir": 0.0},
				{"kind": "fall", "jx": 0.0, "lx": 340.0,
					"feet": 288.0, "ddir": 0.0},
				{"kind": "fall", "jx": 0.0, "lx": 340.0,
					"feet": 288.0, "ddir": 0.0},
				{"kind": "fall", "jx": 0.0, "lx": 200.0,
					"feet": 288.0, "ddir": 0.0},
				{"kind": "fall", "jx": 0.0, "lx": 188.0,
					"feet": 288.0, "ddir": 0.0},
				# Final fall at x75 touches the door (cx68, rect
				# x50-86, y428-482) mid-fall (feet ~440); if missed
				# he lands on the left ledge and the exhausted
				# fallback walks him left into the door.
				{"kind": "fall", "jx": 0.0, "lx": 75.0,
					"feet": 288.0, "ddir": 0.0},
			]}
		"L073":
			return {"wps": [
				# D15-RUNTIME-6: the official's right-exit (feet
				# ~470-480 over UP teeth) is NOT reproducible under
				# the frozen 15-wide rect collision -- the
				# wall-slide exit is at feet ~506, which re-enters
				# inside the lower-left ledge (and the lower-wall
				# slide exits at feet ~611, inside the lower left
				# wall). The shipped route wins via bottom wraps
				# only, landing on the safe lower-left ledge.
				# Walk left off the lower-left ledge, exit left,
				# re-enter right on the right ledge (feet 482,
				# teeth DOWN).
				{"kind": "fall", "jx": 5.0, "lx": 1272.0,
					"feet": 482.0, "ddir": -1.0},
				# Walk left on the right ledge to its left end.
				{"kind": "run", "lx": 1152.0, "feet": 482.0},
				# Walk off, fall steering to 1050, exit bottom
				# (wrap 1).
				{"kind": "fall", "jx": 1152.0, "lx": 1050.0,
					"feet": 482.0, "ddir": -1.0},
				# Fall steering right to 1200, exit bottom (wrap 2).
				{"kind": "fall", "jx": 0.0, "lx": 1200.0,
					"feet": 482.0, "ddir": 0.0},
				# Fall steering left to 913, exit bottom (wrap 3 --
				# the teeth + bottom strip POP at re-entry; he is
				# at the top, clear of them).
				{"kind": "fall", "jx": 0.0, "lx": 913.0,
					"feet": 482.0, "ddir": 0.0},
				# Fall steering left to 800 (clears the block teeth:
				# at the teeth band he is at x~800, between block 2
				# (ends 768) and block 3 (starts 912)), exit bottom
				# (wrap 4).
				{"kind": "fall", "jx": 0.0, "lx": 800.0,
					"feet": 482.0, "ddir": 0.0},
				# Fall steering left to 478 (exit bottom (wrap 5)
				# at ~488: the steering dead zone stops him at
				# lx+10, and 488 clears the bottom strip (ends
				# x478) by 2.5 px while the -22 gap drift re-enters
				# him at ~466).
				{"kind": "fall", "jx": 0.0, "lx": 478.0,
					"feet": 482.0, "ddir": 0.0},
				# Fix cycle 3: land on the lower-left ledge (feet
				# 482) instead of exiting bottom again. From
				# re-entry ~466 the 0.74 s fall to the ledge allows
				# 180 px of steering, landing him at ~286 (rect
				# 278-294, 7.5 px on the ledge x0-286); the door
				# (cx260) is 26 px left, and the "land" advance
				# (|x-260|<40) fires on the landing. The old
				# bottom-exit plan died on the strip: crossing its
				# x-range (238-478) needs the re-entry <=480, and
				# the exit+drift variability (±10 px) made that a
				# coin flip.
				{"kind": "land", "jx": 0.0, "lx": 260.0,
					"feet": 482.0, "ddir": 0.0},
				# Walk right into the door (cx260).
				{"kind": "run", "lx": 260.0, "feet": 482.0},
			]}
		"L074":
			return {"wps": [
				# D15 (02 Dec 2026, fix round, DESIGN-SPEC rev. 4.1
				# §6 D, attempt-3 timings): the Stage D win route.
				# The official's re-entry columns (cx 547 / 851 /
				# 1137) are NOT reproducible under the frozen wrap
				# (re-entry = exit cx +/- 48 drift), so the route
				# lands on the top bars after wraps 2-4 and drops
				# to the next mid bar -- a runtime-faithful detour
				# (same bars, same columns, same 5 bottom wraps).
				# NO 8.6 s wait anywhere (that was attempt 1 only).
				# Walk right off the left ledge, fall steering
				# left to 120, exit bottom (wrap 1).
				{"kind": "fall", "jx": 188.0, "lx": 120.0,
					"feet": 288.0, "ddir": 1.0},
				# Re-enter top at ~120, fall, land on the y144
				# ledge [0,144,188,48] (feet 144). P1 fires on
				# the re-entry / the walk left (cx<=80, feet<=150).
				{"kind": "land", "jx": 0.0, "lx": 56.0,
					"feet": 144.0, "ddir": 0.0},
				# Walk right off the ledge, fall down the P1
				# column (slides the hanging's left face, drifts
				# right below it), land on stump P1 (feet 578).
				# P1's segment retracts 0.47 s after firing --
				# the fall takes ~0.66 s, so the gap is open.
				{"kind": "fall", "jx": 188.0, "lx": 334.0,
					"feet": 578.0, "ddir": 1.0},
				# Walk right off stump P1, fall, exit bottom
				# (wrap 2, through S2's column while S2 DOWN).
				{"kind": "fall", "jx": 334.0, "lx": 430.0,
					"feet": 578.0, "ddir": 1.0},
				# Re-enter top at ~430, fall, land on top bar 1
				# [286,48,240,46] (feet 48).
				{"kind": "land", "jx": 0.0, "lx": 458.0,
					"feet": 48.0, "ddir": 0.0},
				# Walk right off top bar 1's end, drop onto mid
				# bar 1 [430,144,192,48] (feet 144).
				{"kind": "land", "jx": 526.0, "lx": 580.0,
					"feet": 144.0, "ddir": 1.0},
				# Walk left off mid bar 1's left end, drop onto
				# lower bar 1 [286,240,144,48] (feet 240). P2
				# fires at cx<=512 on the walk left (and arms
				# the floor wave: S1 rises at P2+0.3 s).
				{"kind": "land", "jx": 430.0, "lx": 419.0,
					"feet": 240.0, "ddir": -1.0},
				# Walk right off lower bar 1, fall down the P2
				# column, land on stump P2 (feet 578). P2's
				# segment is retracted before the hero reaches
				# y432 (fired ~0.5 s earlier, retract 0.47 s).
				{"kind": "land", "jx": 430.0, "lx": 598.0,
					"feet": 578.0, "ddir": 1.0},
				# Walk right off stump P2, fall, exit bottom
				# (wrap 3, through S3's column while S3 DOWN).
				{"kind": "fall", "jx": 622.0, "lx": 714.0,
					"feet": 578.0, "ddir": 1.0},
				# Re-enter top at ~714, fall, land on top bar 2
				# [574,48,242,46] (feet 48).
				{"kind": "land", "jx": 0.0, "lx": 741.0,
					"feet": 48.0, "ddir": 0.0},
				# Walk right off top bar 2's end, drop onto mid
				# bar 2 [672,144,240,48] (feet 144).
				# D15-FIX-15: lx 820, NOT the spec-model 756. The hero
				# walks off top bar 2's end (x816) and falls hugging its
				# right face: leftward air steering toward 756 is
				# physically blocked by that face for most of the 96 px
				# fall, so he lands at ~820-828 (per-frame probe,
				# cycle 1). The settled "land" logic then pins him near
				# jx=816 (oscillating 823.6/827.6) instead of sending him
				# to 756, and the advance (|x-756|<40) never fires.
				# Landing at ~820 on the SAME mid bar 2 and walking left
				# to the same drop (x672) is the runtime-faithful route;
				# the spec-model 744 landing needs a jump off the top
				# bar, which the spec's walk-off drop does not do.
				{"kind": "land", "jx": 816.0, "lx": 820.0,
					"feet": 144.0, "ddir": 1.0},
				# Walk left off mid bar 2's left end, drop onto
				# lower bar 2 [574,240,242,48] (feet 240).
				{"kind": "land", "jx": 660.0, "lx": 690.0,
					"feet": 240.0, "ddir": -1.0},
				# Walk right off lower bar 2 (P3 fires at cx>=732
				# on the walk right), fall down the P3 column,
				# land on stump P3 (feet 578).
				{"kind": "land", "jx": 816.0, "lx": 903.0,
					"feet": 578.0, "ddir": 1.0},
				# Walk right off stump P3, fall, exit bottom
				# (wrap 4, through S4's column while S4 DOWN).
				{"kind": "fall", "jx": 912.0, "lx": 1000.0,
					"feet": 578.0, "ddir": 1.0},
				# Re-enter top at ~1000, fall, land on top bar 3
				# [864,48,240,46] (feet 48).
				{"kind": "land", "jx": 0.0, "lx": 1027.0,
					"feet": 48.0, "ddir": 0.0},
				# Walk right off top bar 3's end, drop onto mid
				# bar 3 [960,144,240,48] (feet 144).
				{"kind": "land", "jx": 1104.0, "lx": 1160.0,
					"feet": 144.0, "ddir": 1.0},
				# Walk left off mid bar 3's left end, drop onto
				# lower bar 3 [864,240,240,48] (feet 240). P4
				# fires at cx<=1062 on the walk left.
				{"kind": "land", "jx": 960.0, "lx": 982.0,
					"feet": 240.0, "ddir": -1.0},
				# D15-RUNTIME-9 (02 Dec 2026, fix round): the win
				# fall. The official threads the door-ledge slot
				# at cx~1143 (feet 440, 1.5 px clearance) and
				# clears the P4 stump corner (1200,578) by
				# 14.5-21.5 px -- that clearance needs ~354 px/s
				# air drift (63 px in the 0.179 s feet-471->578
				# window) against the frozen 243 px/s, so the
				# frozen hero CANNOT clear the stump: it lands on
				# it instead. The route therefore steers to 1143
				# until feet 440 (threading the slot; the
				# official's rect right edge is <=1150.5 vs the
				# ledge at 1152, 1.5 px -- the BUILD's measured
				# band minimum over feet 386-471 is 0.5 px,
				# crossing probe, both modes), then to
				# lx2 1192 to land on stump P4 (feet 578, advance
				# judged against lx_adv 1192). Same columns, same
				# wraps, same door touch as the official -- the
				# stump landing is the runtime-faithful detour.
				# Star (1130,320) is collected on this fall.
				{"kind": "fall", "jx": 1104.0, "lx": 1143.0,
					"lx2": 1192.0, "feet2": 440.0, "lx_adv": 1192.0,
					"feet": 240.0, "ddir": 1.0},
				# Walk right off stump P4, fall, exit bottom
				# (wrap 5, through S5's column before S5 rises
				# at P2+9.9 s). Then the exhausted fallback seeks
				# the live door (cx1248) and touches it mid-fall
				# after re-entry (feet ~344-346, door top y344).
				{"kind": "fall", "jx": 1200.0, "lx": 1240.0,
					"feet": 578.0, "ddir": 1.0},
			]}
		"L075":
			return {"wps": [
				# D15 (02 Dec 2026, fix round, DESIGN-SPEC rev. 4.1
				# §6 E): the official perch climb. The rev. 3
				# deliberately-proven trap route below is SUPERSEDED
				# (D15-E8 fixed by the frame ledges + cycle-less
				# dashed). Each gap is climbed in two 48 px jumps
				# (frozen jump 57 px, margins 7-9 px): jump 1 to the
				# tray (feet = gap bottom + 2), jump 2 to the top
				# edge (feet = bar top). The bar-5 strip zone
				# (x816-864) is NEVER ENTERED (the route walks left
				# on bar 5 only); the bar-4 strip zone (x206-254)
				# is never entered and never stood in (takeoff
				# cx>=272). The bar-5 strip fires on RIGHTWARD
				# approach only, so the leftward crossing of x790
				# on the way to gap4 is safe. Star (500,100) is NOT
				# collected by this route (no jump on the way to
				# the door) -- it is proven separately by
				# verify_stars.py d15_e_jump.
				# Jump waypoints carry the LANDING feet (the advance
				# is a landing check: "settling near lx at tfeet"),
				# NOT the starting bar -- a jump whose feet is the
				# starting floor advances on the first frame, before
				# any jump (wp0 did exactly that: the hero spawned
				# at (644,580) = (lx, feet) and walked into the
				# spawn-block wedge). Each climb jump therefore
				# names its target ledge (tray, then top edge).
				# Jump straight up from the spawn block through
				# gap5, land on gap5's top edge (feet 530).
				{"kind": "jump", "jx": 644.0, "lx": 656.0,
					"feet": 530.0},
				# Walk LEFT off bar 5's left end, exit left
				# (wrap 1), re-enter right at ~1262.
				{"kind": "fall", "jx": 5.0, "lx": 1262.0,
					"feet": 530.0, "ddir": -1.0},
				# Walk left on bar 5 to the gap4 takeoff
				# (cx~995). Crosses x790 LEFTWARD (safe: the
				# bar-5 strip is a rightward-approach law).
				{"kind": "run", "lx": 990.0, "feet": 530.0},
				# Gap4 climb: jump 1 to the tray (feet 482).
				{"kind": "jump", "jx": 990.0, "lx": 995.0,
					"feet": 482.0},
				# Gap4 climb: jump 2 to the top edge (feet 434).
				{"kind": "jump", "jx": 990.0, "lx": 995.0,
					"feet": 434.0},
				# Walk left on bar 4 to the gap3 takeoff
				# (cx~300).
				{"kind": "run", "lx": 305.0, "feet": 434.0},
				# Gap3 climb: jump 1 to the tray (feet 386).
				{"kind": "jump", "jx": 305.0, "lx": 300.0,
					"feet": 386.0},
				# Gap3 climb: jump 2 to the top edge (feet 336).
				{"kind": "jump", "jx": 305.0, "lx": 300.0,
					"feet": 336.0},
				# Walk right on bar 3 to the gap2 takeoff
				# (cx~610).
				{"kind": "run", "lx": 610.0, "feet": 336.0},
				# Gap2 climb: jump 1 to the tray (feet 288).
				{"kind": "jump", "jx": 610.0, "lx": 610.0,
					"feet": 288.0},
				# Gap2 climb: jump 2 to the top edge (feet 240).
				{"kind": "jump", "jx": 610.0, "lx": 610.0,
					"feet": 240.0},
				# Walk right on bar 2 to the gap1 takeoff
				# (cx~953).
				{"kind": "run", "lx": 975.0, "feet": 240.0},
				# Gap1 climb: jump 1 to the tray (feet 192).
				{"kind": "jump", "jx": 975.0, "lx": 1000.0,
					"feet": 192.0},
				# Gap1 climb: jump 2 to the top edge (feet 144),
				# steering right to the official landing cx1036.
				{"kind": "jump", "jx": 990.0, "lx": 1036.0,
					"feet": 144.0},
				# Walk LEFT across the top edge onto bar 1's left
				# segment (feet 144).
				{"kind": "run", "lx": 934.0, "feet": 144.0},
				# Walk RIGHT across the top edge to bar 1's right
				# end (cx~1257).
				{"kind": "run", "lx": 1257.0, "feet": 144.0},
				# Walk right off bar 1's end, exit right (wrap 2),
				# re-enter left at ~20. Then the exhausted
				# fallback walks right into the door (308,144).
				{"kind": "fall", "jx": 1280.0, "lx": 20.0,
					"feet": 144.0, "ddir": 1.0},
			]}
	return {}


func _d15_wrapping() -> bool:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		return bool(_door_runtime.get("d15_wrapping"))
	return false


# Door 15 D15: the centre-x where the hero will re-enter after
# the current wrap, from the runtime's live exit centre + drift
# (+/- the room width for a side wrap). -1 when no runtime.
func _d15_expected_reentry_x() -> float:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return -1.0
	var edge: String = str(_door_runtime.get("d15_wrap_edge"))
	var exit_c: Vector2 = _door_runtime.get("d15_wrap_exit_centre")
	var drift: float = float(_door_runtime.get("d15_wrap_drift_x"))
	var rx: float = float(exit_c.x) + drift
	if "left" in edge:
		rx += 1280.0
	elif "right" in edge:
		rx -= 1280.0
	return rx


func _d15_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L071", "L072", "L073", "L074", "L075"]:
		return {}
	# Harness mode has no runtime wrap: the generic planner owns
	# it (record-only; the D15 gates run in game mode).
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var route: Dictionary = _d15_route(lid)
	if route.is_empty():
		return {}
	var wps: Array = route["wps"]
	# Waypoints exhausted: own the level until the win -- seek
	# the LIVE door (the L071 door slides to cx696; the home door
	# at cx598 is empty), never jump.
	if _d15_wp >= wps.size():
		var live_cx: float = float(level["door"]["x"])
		var dc: Variant = _door_runtime.get("door_cx")
		# D15-FIX-17: a runtime door_cx of 0.0 means "no live door"
		# (static doors never had it assigned) -- it must not
		# override the level's door x (L074 walked to x=0, L075
		# stood still at x=7.5). No door in this game sits at x=0.
		if dc != null and float(dc) > 0.0:
			live_cx = float(dc)
		var ddx: float = live_cx - feet.x
		var mdir := 0.0
		if absf(ddx) > 10.0:
			mdir = signf(ddx)
		return {"dir": mdir, "jump": false, "waiting": false}
	var wp: Dictionary = wps[_d15_wp]
	var kind: String = str(wp.get("kind", "fall"))
	var jx: float = float(wp.get("jx", 0.0))
	var tfeet: float = float(wp.get("feet", 0.0))
	var lx: float = float(wp.get("lx", 0.0))
	var vy: float = _vy()
	var settled: bool = on_floor
	var wrapping: bool = _d15_wrapping()
	# Arming: the wrap that advanced the previous waypoint is
	# still in flight when this one begins. Only a wrap that
	# starts after wrapping was seen false on THIS waypoint
	# advances it. The airborne latch arms the "fall" landing
	# safety (see the advance below).
	if not wrapping:
		_d15_wp_armed = true
	if settled:
		_d15_seen_settled = true
	if not settled and _d15_seen_settled:
		_d15_wp_airborne = true
	# Debug trace every 30 steps.
	if _elapsed * 60.0 < 1.0 or fmod(_elapsed * 60.0, 30.0) < 1.0:
		print("D15_DRV id=%s t=%.2f wp=%d kind=%s jx=%.0f lx=%.0f tfeet=%.0f feet=(%.1f,%.1f) settled=%s wrapping=%s armed=%s" % [
				lid, _elapsed, _d15_wp, kind, jx, lx, tfeet,
				feet.x, feet.y, str(settled), str(wrapping),
				str(_d15_wp_armed)])
	# Advance: a fresh wrap advances ANY kind (a fall that wraps
	# instead of landing, a run that walks off). A "fall" also
	# advances on landing back near lx after being airborne (the
	# door was missed -- the exhausted fallback seeks the live
	# door). A "land" / "run" / "jump" advances on settling near
	# lx at tfeet.
	var adv: bool = false
	if wrapping and _d15_wp_armed:
		adv = true
	# Door 15 D15 (02 Dec 2026, fix round): a "fall" waypoint may
	# carry `lx_adv` -- the landing x the advance is judged
	# against, when the steering target (lx) and the landing spot
	# differ (L074 win fall: steers to lx 1143 to thread the
	# door-ledge slot, but lands on the P4 stump at lx_adv 1192).
	elif kind == "fall" and settled and _d15_wp_airborne \
			and absf(feet.x - float(wp.get("lx_adv", lx))) < 40.0:
		adv = true
	elif kind != "fall" and settled and absf(feet.x - lx) < 40.0 \
			and absf(feet.y - tfeet) < 30.0:
		adv = true
	if adv:
		_d15_wp += 1
		_d15_wp_armed = false
		_d15_wp_airborne = false
		if _d15_wp >= wps.size():
			var live_cx2: float = float(level["door"]["x"])
			var dc2: Variant = _door_runtime.get("door_cx")
			if dc2 != null and float(dc2) > 0.0:
				live_cx2 = float(dc2)
			var ddx2: float = live_cx2 - feet.x
			var mdir2 := 0.0
			if absf(ddx2) > 10.0:
				mdir2 = signf(ddx2)
			return {"dir": mdir2, "jump": false, "waiting": false}
		wp = wps[_d15_wp]
		kind = str(wp.get("kind", "fall"))
		jx = float(wp.get("jx", 0.0))
		tfeet = float(wp.get("feet", 0.0))
		lx = float(wp.get("lx", 0.0))
	# While wrapping, steer the re-entry x toward this waypoint's
	# lx (the runtime applies the drift from the live input).
	# waiting=true so the no-progress check does not kill the gap.
	if wrapping:
		var rx: float = _d15_expected_reentry_x()
		var wdir := 0.0
		if rx >= 0.0 and absf(lx - rx) > 10.0:
			wdir = signf(lx - rx)
		return {"dir": wdir, "jump": false, "waiting": true}
	# Movement / jump per kind.
	var move_dir := 0.0
	var jump := false
	var waiting := false
	match kind:
		"fall", "land":
			# Walk toward the walk-off x while settled; past it,
			# keep going in the waypoint's drop direction (ddir)
			# so the hero falls off instead of turning back (the
			# D14 "drop" rule). jx==0 means "already airborne"
			# (a re-entry fall): steer to lx from the start; if
			# settled early, walk toward lx. While airborne,
			# steer toward the fall/landing column.
			if settled:
				if jx != 0.0:
					if absf(jx - feet.x) > 10.0:
						move_dir = signf(jx - feet.x)
					else:
						var ddir: float = float(wp.get("ddir", 0.0))
						if ddir == 0.0:
							ddir = signf(lx - jx)
						move_dir = ddir
				else:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
			else:
				# Door 15 D15 (02 Dec 2026, fix round): a "fall"
				# waypoint may carry `lx2` + `feet2` -- while
				# airborne, steer toward lx until feet pass
				# feet2, then steer toward lx2. (L074 win fall:
				# thread the door-ledge slot at lx~1143 until
				# feet 440, then steer right to lx2 1192 for the
				# P4 stump landing. Full-speed steering toward
				# the exit from the bar end would land the hero
				# ON the door ledge instead of falling past it.)
				var target_lx := lx
				if wp.has("lx2") and feet.y > float(wp.get("feet2", 0.0)):
					target_lx = float(wp["lx2"])
				if absf(target_lx - feet.x) > 10.0:
					move_dir = signf(target_lx - feet.x)
		"jump":
			# Walk toward the jump x; jump when near it and
			# settled. While airborne, steer toward the landing
			# x (D14 pattern: keep a horizontal velocity toward
			# the landing at the jump point).
			if settled:
				if absf(jx - feet.x) > 10.0:
					move_dir = signf(jx - feet.x)
				elif absf(feet.x - jx) < 14.0:
					jump = true
					move_dir = signf(lx - feet.x) \
							if absf(lx - feet.x) > 10.0 else 0.0
			else:
				if absf(lx - feet.x) > 10.0:
					move_dir = signf(lx - feet.x)
		"run":
			if absf(lx - feet.x) > 10.0:
				move_dir = signf(lx - feet.x)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (same rule as the flap /
	# gravity / D14 drivers).
	if jump and _elapsed - _d15_last_tap < 0.15:
		jump = false
	if jump:
		_d15_last_tap = _elapsed
	return {"dir": move_dir, "jump": jump, "waiting": waiting}



# Door 16 D16-10 (02 Dec 2026): live D16 platform node by kind +
# data position (the piston / elevator / SPB reads below). Null
# when the node is not collected (harness mode -- the driver
# returns {} before reading) or the rect does not match.
func _d16_node(level: Dictionary, kind: String, x: float, y: float) -> Node:
	var plats: Array = level.get("platforms", []) as Array
	for pi in range(plats.size()):
		var p: Dictionary = plats[pi]
		if str(p.get("kind", "")) == kind and absf(float(p.get("x", 0.0)) - x) < 2.0 and absf(float(p.get("y", 0.0)) - y) < 2.0:
			if _d16_nodes.has(pi):
				var n: Node = _d16_nodes[pi]
				if is_instance_valid(n):
					return n
			return null
	return null


# Door 16 D16-10 (02 Dec 2026): is the piston at (x, y) MOVED
# (piston_open)? For a DOWN piston that means the slot is OPEN
# (a pit); for P4 (UP) it means the piston is RAISED (a 96 px
# wall). False when the node is missing (harness mode -- the
# driver never reads there).
func _d16_piston_open(level: Dictionary, x: float, y: float) -> bool:
	var n: Node = _d16_node(level, "piston", x, y)
	if n == null:
		return false
	return bool(n.get("piston_open"))


# Door 16 D16-10 (02 Dec 2026): the exhausted fallback -- seek
# the LIVE door (the D15 pattern: a runtime door_cx of 0.0 means
# "no live door" and must not override the level's door x).
func _d16_seek_door(level: Dictionary, feet: Vector2) -> Dictionary:
	var live_cx: float = float(level["door"]["x"])
	var dc: Variant = _door_runtime.get("door_cx")
	if dc != null and float(dc) > 0.0:
		live_cx = float(dc)
	var ddx: float = live_cx - feet.x
	var mdir := 0.0
	if absf(ddx) > 10.0:
		mdir = signf(ddx)
	return {"dir": mdir, "jump": false, "waiting": false}


func _d16_route(lid: String) -> Dictionary:
	match lid:
		"L076":
			return {"wps": [
				# Run right to cx~1042 (fires slide step 1 at 1030;
				# min_x forces the crossing -- the 40 px advance
				# tolerance turned him at 995 and the door never
				# slid. Body right edge at 1054, 6 px clear of the
				# spiral at x1060). The teeth wave cannot fire on
				# the win run (it needs deaths>=1 AND 11 s since
				# the last death; the run right takes ~4.3 s).
				{"kind": "run", "lx": 1042.0, "feet": 384.0, "min_x": 1042.0},
				# Run left to the pit's right edge (x140).
				{"kind": "run", "lx": 140.0, "feet": 384.0},
				# Jump the pit (48 px) from its right edge to touch
				# the slid door [52,344,32,40] mid-fall (the win
				# fires on the touch; if missed he lands on the
				# band and the exhausted fallback seeks the live
				# door cx116).
				{"kind": "jump", "jx": 135.0, "lx": 60.0, "feet": 384.0},
			]}
		"L080":
			return {"wps": [
				# Run right jumping the 6 bumps (each 22 wide, 14
				# tall): jump 20 px before each bump, land past it.
				{"kind": "jump", "jx": 277.0, "lx": 340.0, "feet": 384.0},
				{"kind": "jump", "jx": 421.0, "lx": 484.0, "feet": 384.0},
				{"kind": "jump", "jx": 567.0, "lx": 630.0, "feet": 384.0},
				{"kind": "jump", "jx": 711.0, "lx": 774.0, "feet": 384.0},
				{"kind": "jump", "jx": 855.0, "lx": 918.0, "feet": 384.0},
				{"kind": "jump", "jx": 999.0, "lx": 1062.0, "feet": 384.0},
				# The teleport fires at cx>=1000 (during the last
				# jump's flight / the run past it). Run right to
				# the far end, then turn left and run to the
				# teleported door (the exhausted fallback seeks
				# the LIVE door cx, which slides/flees right).
				{"kind": "run", "lx": 1150.0, "feet": 384.0},
				# Return leg: JUMP the 6 bumps again on the way back
				# (a straight run left dies on the 1019 spike -- the
				# hero ran into it at 1045.5). Leftward jumps: jx is
				# 20 px right of the bump, lx 20 px left of it.
				{"kind": "jump", "jx": 1061.0, "lx": 999.0, "feet": 384.0},
				{"kind": "jump", "jx": 917.0, "lx": 855.0, "feet": 384.0},
				{"kind": "jump", "jx": 773.0, "lx": 711.0, "feet": 384.0},
				{"kind": "jump", "jx": 629.0, "lx": 567.0, "feet": 384.0},
				{"kind": "jump", "jx": 483.0, "lx": 421.0, "feet": 384.0},
				{"kind": "jump", "jx": 339.0, "lx": 277.0, "feet": 384.0},
				{"kind": "run", "lx": 124.0, "feet": 384.0},
			]}
	return {}


# Door 16 D16-10 (02 Dec 2026): L077 piston state machine. The
# bar top is y288; the pistons cycle (period 3.4 s). Columns
# (data rects): P1 [140,288,50], P2 [382,288,48], P3a
# [816,288,48], P3 [864,288,96], P4 [960,288,48] (UP), P5
# [1152,288,50]. At each column: closed (flush) -> walk across;
# open + jumpable (P1/P2/P3a/P5, 48-50 px) -> jump at the slot's
# left edge - 10; open + P3 (96 px -- the boost jump covers 102
# px, a 6 px margin, too tight) -> WAIT until it closes, then
# walk; open + P4 (raised 96 px wall, unjumpable) -> WAIT until
# it lowers, then walk. Past P5, seek the live door (it slides
# +48 at cx~1112).
func _d16_l077(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	var cols: Array = [
		{"x": 140.0, "w": 50.0, "jump": true},
		{"x": 382.0, "w": 48.0, "jump": true},
		# Rev. 4.4 cycle 1: P3a's machine width is NARROWED (48 -> 24,
		# data unchanged) so the machine targets P3 (the S3 gap) once
		# the hero is on P3a's right half (x >= 850). The hero must
		# jump the S3 gap FROM P3a's top (jx 854) — jumping P3a itself
		# lands him inside the latched-open S3 gap (864-960). S3 opens
		# when he crosses 770 (trigger_x 770, rev. 4.5 cycle 2) and
		# S3a opens +0.4 s after that — so P3a is still closed under
		# him at the jump (he reaches jx ~0.29 s after the trigger,
		# P3a opens at +0.40 s) and P3 is open ahead of him.
		{"x": 816.0, "w": 24.0, "jump": true},
		# P3's machine width is NARROWED (96 -> 80, data unchanged)
		# so the machine targets P4 once the hero has cleared the S3
		# gap (x >= 954): the P3 jump lands him at ~960 (P4's left
		# edge), and the old 96 width kept targeting P3 (range to 970)
		# and ran him back left into the gap he had just cleared.
		{"x": 864.0, "w": 80.0, "jump": true},
		{"x": 960.0, "w": 48.0, "jump": false},
		{"x": 1152.0, "w": 50.0, "jump": true},
	]
	var target := {}
	for c in cols:
		var cx0: float = float(c["x"])
		if feet.x < cx0 + float(c["w"]) + 10.0:
			target = c
			break
	if target.is_empty():
		return _d16_seek_door(level, feet)
	var cx0b: float = float(target["x"])
	var open: bool = _d16_piston_open(level, cx0b, 288.0)
	# Rev. 4.4 cycle 1: preemptive P2 jump. S2 opens +1.40 s after S1
	# and the hero walks onto P2 (closed) at ~1.06 s; if he is still
	# on it when S2 opens he falls into the slot and wedges there for
	# ~10 s (the piston cycles push him out only at ~11.6 s). The
	# official hero is past P2 before S2 opens, but the autopilot's
	# hero runs slower through the approach, so jump P2 as he reaches
	# it instead of walking onto it — jumping a closed 48 px piston
	# is safe and keeps him off it when S2 opens.
	if cx0b == 382.0 and not open and on_floor and feet.x >= 350.0 and feet.x < 382.0:
		if _elapsed - _d16_last_tap >= 0.15:
			_d16_last_tap = _elapsed
			return {"dir": 1.0, "jump": true, "waiting": false}
	# Rev. 4.5 cycle 2 (F-3): P5 jump. P5 (cycle=false) is never
	# "open" — it slides +48 with the door when the hero crosses
	# 1112 — so the generic `if not open: walk` gate below never
	# jumps it, and the hero walks off the bar edge at 1152 into
	# the gap P5 leaves behind. That never mattered before: the
	# static-rect win fired mid-air over the gap (feet ~1150).
	# The live-door win (F-3) needs him ON the slid P5, so jump
	# it at jx 1142 once on the floor in the window (the Skeptic's
	# sk_a2 route: tap-jump at 1142 after the slide starts; the
	# slide fires at 1112, before the window opens at 1128, so
	# the jump is always post-slide).
	if cx0b == 1152.0 and not open and on_floor and feet.x >= 1128.0 and feet.x < 1156.0:
		if _elapsed - _d16_last_tap >= 0.15:
			_d16_last_tap = _elapsed
			return {"dir": 1.0, "jump": true, "waiting": false}
	if not open:
		return {"dir": 1.0, "jump": false, "waiting": false}
	if not bool(target["jump"]):
		# P4 (raised wall): stand still until it lowers.
		# waiting=true so the no-progress check does not kill the
		# wait. (Rev. 4.4: P3 IS jumpable now — the 96 px S3 gap is
		# the official win jump (apex rise 68 px); it jumps from
		# jx 854 like the other columns.)
		return {"dir": 0.0, "jump": false, "waiting": true}
	var jx: float = cx0b - 10.0
	if on_floor and absf(feet.x - jx) < 14.0:
		if _elapsed - _d16_last_tap >= 0.15:
			_d16_last_tap = _elapsed
			return {"dir": 1.0, "jump": true, "waiting": false}
	if on_floor:
		var md := 0.0
		if absf(jx - feet.x) > 10.0:
			md = signf(jx - feet.x)
		return {"dir": md, "jump": false, "waiting": false}
	return {"dir": 1.0, "jump": false, "waiting": false}


# Door 16 D16-10 (02 Dec 2026): L078 elevator + SPB phase
# machine. Phases: 0 walk to the block edge + wait for the
# elevator at the bottom, jump onto it; 1 ride to the top, jump
# right onto the left bar; 2 walk right across the filler to
# the launch zone [690,720] (the launch fires on the landing);
# 3 during the launch steer RIGHT while rising (vy<0, collect
# the star at (800,110)), steer LEFT once falling (vy>=0, meet
# the SPB); 4 after each SPB teleport steer RIGHT to meet the
# SPB again (count teleports on the rising edge of the runtime's
# `teleporting`); 5 after the 3rd teleport fall right onto the
# right block and walk to the door.
func _d16_l078(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	var rt: Object = _door_runtime
	# Count SPB teleports on the rising edge of `teleporting`.
	var tp_now: bool = false
	if rt != null and is_instance_valid(rt):
		tp_now = bool(rt.get("teleporting"))
	if tp_now and not _d16_tp_prev:
		_d16_tp_count += 1
	_d16_tp_prev = tp_now
	match _d16_phase:
		0:
			# Walk right to the board point (x~285) and board the
			# elevator at the bottom (top 496). Rev. 4.4 cycle 1:
			# the elevator is board-triggered now (it waits at the
			# bottom until the hero lands on it), so there is no
			# cycle to wait for — jump as soon as it is at the
			# bottom (top >= 490). Jump origin 285, NOT 300: the
			# stationary elevator (top 496, 34 px above the block
			# top 530) is reached later in the jump's fall, so the
			# drift is ~90 px (not the old 83 px against a rising
			# elevator); from 300 he lands at ~390, past the
			# elevator's right edge (382), and falls into the gap.
			# From 285 he lands at ~375, on the elevator (334-382).
			var el: Node = _d16_node(level, "elevator", 334.0, 230.0)
			var el_top := 496.0
			if el != null and el.has_method("live_rect"):
				var lr: Variant = el.call("live_rect")
				if lr is Rect2:
					el_top = (lr as Rect2).position.y
			if feet.x < 279.0:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if el_top < 490.0:
				return {"dir": 0.0, "jump": false, "waiting": true}
			if on_floor and absf(feet.x - 285.0) < 6.0:
				if _elapsed - _d16_last_tap >= 0.15:
					_d16_last_tap = _elapsed
					_d16_phase = 1
					return {"dir": 1.0, "jump": true, "waiting": false}
			var md0 := 0.0
			if absf(285.0 - feet.x) > 10.0:
				md0 = signf(285.0 - feet.x)
			return {"dir": md0, "jump": false, "waiting": false}
		1:
			# Riding the elevator (stand still). When its top is
			# near the top (<= 235), jump right onto the left bar
			# (lx 460, feet 240). Advance when landed on the bar.
			# AIRBORNE: keep steering right -- the phase-0 jump
			# fires dir=1 for one frame, then phase 1 returned
			# dir=0 and the hero's vx dropped to 0 mid-air, so he
			# fell straight back onto the block (the player sets
			# velocity.x from input every frame; no air momentum).
			if not on_floor:
				return {"dir": 1.0, "jump": false, "waiting": false}
			# Landed back on the block (feet ~530): the jump
			# missed the elevator -- retry from phase 0.
			if on_floor and absf(feet.y - 530.0) < 6.0:
				_d16_phase = 0
				return {"dir": 0.0, "jump": false, "waiting": true}
			if on_floor and absf(feet.y - 240.0) < 6.0 and feet.x >= 430.0 and feet.x <= 622.0:
				_d16_phase = 2
				return {"dir": 1.0, "jump": false, "waiting": false}
			var el1: Node = _d16_node(level, "elevator", 334.0, 230.0)
			var el_top1 := 496.0
			if el1 != null and el1.has_method("live_rect"):
				var lr1: Variant = el1.call("live_rect")
				if lr1 is Rect2:
					el_top1 = (lr1 as Rect2).position.y
			if on_floor and el_top1 <= 235.0:
				if _elapsed - _d16_last_tap >= 0.15:
					_d16_last_tap = _elapsed
					return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:
			# JUMP into the launch zone (705). The launch fires
			# ONLY on a LANDING in x[690,720] (runtime _d16_c_step)
			# -- walking into the zone never fires it (the hero
			# stood at 698.1 forever). The official route jumps
			# onto the right bar and lands in the zone. Boost jump
			# (vy -660, airtime 0.424 s) travels ~103 px at 243
			# px/s, so jumping from ~600 lands at ~703, inside
			# the zone (jump origin in [592,608] lands in
			# [695,711]). Retry loop: if he lands on the right
			# bar past the zone without firing, walk back to 600
			# and jump again. Advance when the runtime reports
			# the launch fired.
			var fired: bool = false
			if rt != null and is_instance_valid(rt):
				fired = bool(rt.get("_d16_launch_fired"))
			if fired:
				_d16_phase = 3
				return {"dir": 1.0, "jump": false, "waiting": false}
			if not on_floor:
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and absf(feet.x - 600.0) < 8.0:
				if _elapsed - _d16_last_tap >= 0.15:
					_d16_last_tap = _elapsed
					return {"dir": 1.0, "jump": true, "waiting": false}
			var md2 := 0.0
			if absf(600.0 - feet.x) > 10.0:
				md2 = signf(600.0 - feet.x)
			return {"dir": md2, "jump": false, "waiting": false}
		3:
			# Launch + fall: steer RIGHT while rising (vy<0 --
			# the star at (800,110) is on the way up), steer LEFT
			# once falling (vy>=0 -- meet the SPB). The
			# first SPB teleport advances to phase 4. LEFT only
			# until feet.x <= 540 (the OFFICIAL first touch,
			# recheck fix round 2, R2-V1): the full-speed left
			# steer overshoots the gap if left running — he fell
			# at x~576 while the SPB (sweeping RIGHT at 150 px/s)
			# was at ~693, moving apart. Stopping at ~660 let
			# the SPB sweep into him under the OLD 0.25 s delay;
			# with the re-derived 1.27 s delay the SPB is at
			# ~508 when he reaches y632, so he must fall at
			# ~540 to meet it: he reaches y632 at ~t_launch+2.33 s
			# at (536.4, 636.9), inside the official touch window
			# (532–554, 604–634), and the SPB span [508,548]
			# overlaps his body. Steering left costs no time —
			# the y632 arrival time is identical to the 660-fall
			# (adjudication probes B/C).
			if _d16_tp_count >= 1:
				_d16_phase = 4
				return {"dir": -1.0, "jump": false, "waiting": false}
			# RISING (vy<0, launch, vx capped at 120): steer
			# RIGHT only until feet.x ~785 (the star at (800,110)
			# is collected as the body passes it), then steer LEFT
			# for the rest of the rise. Steering right the whole
			# rise carries him to ~823, and his fall then lands
			# on the right bar (674) instead of through the gap --
			# the bar landing costs ~0.4 s and the SPB has swept
			# past (730) by the time he reaches y 632. Turning
			# left at 785 puts him at ~754 at the apex, so his
			# fall carries him through the gap (622-672) directly
			# and he reaches y 632 at ~t_launch+2.33 s, falling
			# at ~540 to meet the SPB at ~508 (R2-V1).
			if _vy() < 0.0:
				if feet.x < 785.0:
					return {"dir": 1.0, "jump": false, "waiting": false}
				return {"dir": -1.0, "jump": false, "waiting": false}
			if feet.x > 540.0:
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}
		4:
			# After each SPB teleport the hero reappears at
			# (touch_x+60, 348) and falls: steer RIGHT to meet
			# the SPB again (it sweeps right at 150 px/s). After
			# the 3rd teleport, fall right onto the right block.
			if _d16_tp_count >= 3:
				_d16_phase = 5
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		5:
			# Fall right onto the right block (top 530, x>=960),
			# then walk right to the door.
			if on_floor and absf(feet.y - 530.0) < 6.0 and feet.x >= 960.0:
				return _d16_seek_door(level, feet)
			return {"dir": 1.0, "jump": false, "waiting": false}
	return {"dir": 0.0, "jump": false, "waiting": true}


# Door 16 D16-10 (02 Dec 2026): L079 vertical-wrap phase machine.
# Phases: 0 walk right (the launch triggers automatically after
# 0.7 s of continuous rightward walking on the bar); 1 launch
# (rising, physics frozen -- no input); 2 hang (steer right
# toward the door's x 1224, drop on JUMP when within 20 px);
# 3 drop fall (steer toward the door's x while falling out the
# bottom and back in the top); 4 landed on the bar -- wait for
# the reveal (6.7 s, the door appears then) and walk into the
# live door.
func _d16_l079(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	var rt: Object = _door_runtime
	var phase: String = ""
	if rt != null and is_instance_valid(rt):
		phase = str(rt.get("_d16_wrap_phase"))
	match _d16_phase:
		0:
			if phase == "launch" or phase == "hang" or phase == "drop_fall":
				_d16_phase = 1 if phase == "launch" else 2
				return {"dir": 0.0, "jump": false, "waiting": true}
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:
			if phase == "hang":
				_d16_phase = 2
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:
			if phase == "drop_fall" or phase == "":
				_d16_phase = 3
				return {"dir": 0.0, "jump": false, "waiting": false}
			# Hang: steer right toward the door (cx 1224). Drop
			# on JUMP when within 20 px (the runtime drops on
			# JUMP / DOWN input, or the 5 s failsafe).
			var live_cx2: float = float(level["door"]["x"])
			var dc2: Variant = _door_runtime.get("door_cx")
			if dc2 != null and float(dc2) > 0.0:
				live_cx2 = float(dc2)
			if absf(feet.x - live_cx2) < 20.0:
				if _elapsed - _d16_last_tap >= 0.15:
					_d16_last_tap = _elapsed
					return {"dir": 0.0, "jump": true, "waiting": false}
			var md3 := 0.0
			if absf(live_cx2 - feet.x) > 10.0:
				md3 = signf(live_cx2 - feet.x)
			return {"dir": md3, "jump": false, "waiting": false}
		3:
			if on_floor and absf(feet.y - 336.0) < 6.0:
				_d16_phase = 4
				return _d16_seek_door(level, feet)
			var live_cx3: float = float(level["door"]["x"])
			var dc3: Variant = _door_runtime.get("door_cx")
			if dc3 != null and float(dc3) > 0.0:
				live_cx3 = float(dc3)
			var md4 := 0.0
			if absf(live_cx3 - feet.x) > 10.0:
				md4 = signf(live_cx3 - feet.x)
			return {"dir": md4, "jump": false, "waiting": false}
		4:
			# Landed: the door appears at the reveal (6.7 s). If
			# the reveal is not done yet, stand still (waiting)
			# -- the saws are live from 6.7 s, but the hero is
			# at the door's x, far from the saw rest (62/85).
			var rev: String = ""
			if rt != null and is_instance_valid(rt):
				rev = str(rt.get("_d16_reveal_phase"))
			if rev != "done":
				return {"dir": 0.0, "jump": false, "waiting": true}
			return _d16_seek_door(level, feet)
	return {"dir": 0.0, "jump": false, "waiting": true}


func _d16_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L076", "L077", "L078", "L079", "L080"]:
		return {}
	# Harness mode has no runtime: the generic planner owns it
	# (record-only; the D16 gates run in game mode).
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	# L077/L078/L079 run phase machines (live piston / elevator /
	# SPB / wrap state -- the generic waypoint machine cannot
	# model them).
	if lid == "L077":
		return _d16_l077(level, feet, on_floor)
	if lid == "L078":
		return _d16_l078(level, feet, on_floor)
	if lid == "L079":
		return _d16_l079(level, feet, on_floor)
	var route: Dictionary = _d16_route(lid)
	if route.is_empty():
		return {}
	var wps: Array = route["wps"]
	# Waypoints exhausted: own the level until the win -- seek
	# the LIVE door (the D15 pattern), never jump.
	if _d16_wp >= wps.size():
		return _d16_seek_door(level, feet)
	var wp: Dictionary = wps[_d16_wp]
	var kind: String = str(wp.get("kind", "fall"))
	var jx: float = float(wp.get("jx", 0.0))
	var tfeet: float = float(wp.get("feet", 0.0))
	var lx: float = float(wp.get("lx", 0.0))
	var settled: bool = on_floor
	if settled:
		_d16_seen_settled = true
	if not settled and _d16_seen_settled:
		_d16_wp_airborne = true
	# Debug trace every 30 steps.
	if _elapsed * 60.0 < 1.0 or fmod(_elapsed * 60.0, 30.0) < 1.0:
		print("D16_DRV id=%s t=%.2f wp=%d kind=%s jx=%.0f lx=%.0f tfeet=%.0f feet=(%.1f,%.1f) settled=%s" % [
				lid, _elapsed, _d16_wp, kind, jx, lx, tfeet,
				feet.x, feet.y, str(settled)])
	# Advance: a "fall" advances on landing back near lx after
	# being airborne; a "land" / "run" / "jump" advances on
	# settling near lx at tfeet (the D15 pattern, without the wrap
	# advance -- D16 has no bottom-wrap levels except L079, which
	# runs its own phase machine).
	var adv: bool = false
	# Door 16 D16-10 (02 Dec 2026, fix): a waypoint may carry
	# `min_x` -- advance ONLY once the hero's feet have REACHED
	# it. The 40 px advance tolerance turns the hero up to 40 px
	# short of lx, which is fatal when lx IS a trigger: L076 wp0
	# (run to 1035) turned him at 995, so he never crossed the
	# slide trigger (cx>=1030) and the door never slid. min_x is
	# EXCLUSIVE -- it suppresses the tolerance advance entirely
	# (the first version only added a second advance condition,
	# so the tolerance still fired at 1005, 37 px short of the
	# 1042 min_x). He traverses 1030->1042 moving right, giving
	# the runtime 3 frames to fire step 1.
	if wp.has("min_x"):
		if feet.x >= float(wp["min_x"]):
			adv = true
	elif kind == "fall" and settled and _d16_wp_airborne \
			and absf(feet.x - float(wp.get("lx_adv", lx))) < 40.0:
		adv = true
	elif kind != "fall" and settled and absf(feet.x - lx) < 40.0 \
			and absf(feet.y - tfeet) < 30.0:
		adv = true
	if adv:
		_d16_wp += 1
		_d16_wp_armed = false
		_d16_wp_airborne = false
		if _d16_wp >= wps.size():
			return _d16_seek_door(level, feet)
		wp = wps[_d16_wp]
		kind = str(wp.get("kind", "fall"))
		jx = float(wp.get("jx", 0.0))
		tfeet = float(wp.get("feet", 0.0))
		lx = float(wp.get("lx", 0.0))
	# Movement / jump per kind (the D15 pattern).
	var move_dir := 0.0
	var jump := false
	var waiting := false
	match kind:
		"fall", "land":
			if settled:
				if jx != 0.0:
					if absf(jx - feet.x) > 10.0:
						move_dir = signf(jx - feet.x)
					else:
						var ddir: float = float(wp.get("ddir", 0.0))
						if ddir == 0.0:
							ddir = signf(lx - jx)
						move_dir = ddir
				else:
					if absf(lx - feet.x) > 10.0:
						move_dir = signf(lx - feet.x)
			else:
				var target_lx := lx
				if wp.has("lx2") and feet.y > float(wp.get("feet2", 0.0)):
					target_lx = float(wp["lx2"])
				if absf(target_lx - feet.x) > 10.0:
					move_dir = signf(target_lx - feet.x)
		"jump":
			if settled:
				if absf(jx - feet.x) > 10.0:
					move_dir = signf(jx - feet.x)
				elif absf(feet.x - jx) < 14.0:
					jump = true
					move_dir = signf(lx - feet.x) \
							if absf(lx - feet.x) > 10.0 else 0.0
			else:
				if absf(lx - feet.x) > 10.0:
					move_dir = signf(lx - feet.x)
		"run":
			# Door 16 D16-10 (02 Dec 2026, fix): a `min_x`
			# waypoint steers toward min_x itself with a 1 px dead
			# zone -- the normal 10 px dead zone stops the hero up
			# to 10 px short of lx, which deadlocks against the
			# min_x advance (he stood at 1033.3, 8.7 px short of the
			# 1042 min_x, vx=0, no-progress). With a 1 px dead zone
			# he crosses min_x (4 px/frame) and the advance fires.
			if wp.has("min_x"):
				# NO dead zone here: the 1 px dead zone caught the
				# hero at 1041.4, 0.6 px short of the 1042 min_x
				# (deadlock -- advance needs >=1042, steering
				# stopped inside 1 px). Steer every frame; the
				# advance check runs first each frame, so the frame
				# he reaches min_x he advances before moving on.
				var mtx: float = float(wp["min_x"])
				move_dir = signf(mtx - feet.x)
			elif absf(lx - feet.x) > 10.0:
				move_dir = signf(lx - feet.x)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15 pattern).
	if jump and _elapsed - _d16_last_tap < 0.15:
		jump = false
	if jump:
		_d16_last_tap = _elapsed
	return {"dir": move_dir, "jump": jump, "waiting": waiting}



# ---------------------------------------------------------------------------
# Door 17 D17-5 (03 Dec 2026): Ball Mission driver.
# ---------------------------------------------------------------------------
# Owns L081-L085 in game mode (harness mode has no runtime, so the
# driver returns {} there -- record-only). Dispatched early in
# _decide, after D16: the E balls are rideable (the hero stands on
# a ball's 46-wide ride platform), and the generic mover-ride check
# must not intercept the ride. Returns {dir, jump, waiting} like
# the other drivers. All x directions derive from the level data
# (trigger_cx / door / ball x), so the same code plays the mirrored
# (nightmare) levels: the hero runs toward the data, never a
# hardcoded left/right. The two star-jump x positions (L082 640,
# L083 200) are NOT mirrored by nightmare (stars spawn at
# normal-mode coordinates -- the game.gd coins comment), so the
# hero passes them in both modes.
#
# Ball laws (mirroring hazard_node.gd exactly):
# - Gravity modes (bounce / drift): the steady loop is pinned by
#   the anchor (apex or trough at at_s); the loop period is
#   max(period, the natural gravity period), with a dwell at the
#   trough for the difference. Before the first trough the entry
#   runs (constant_speed rise/fall at v; hold_then_gravity hold
#   then fall from rest).
# - Track (A): live-state driving -- the ball follows the hero cx
#   once activated, so the driver only needs the position triggers
#   (232 to activate, 1040 to flee the door a second time).
# - Plunge (B): non-lethal, so the driver runs straight through.
# - Drift (D): the horizontal motion is live (wall reversal
#   only; ball-ball meetings are PASS-THROUGH, rev. 3.4
#   D17-D4b -- no contact test, no velocity change), so the
#   driver dodges reactively from the live ball positions, and
#   chases the live door.
# - E trampoline: the predictive jump solver below simulates the
#   hero's jump arc (vy0 from the frozen jump: rise 57 px at
#   g 3110 -> vy0 = sqrt(2*3110*57) = 595 px/s) against the
#   target ball's analytic cy(t) and jumps only when a landing
#   on the 46-wide ride platform exists.
func _d17_ball_live(level: Dictionary, bi: int) -> Dictionary:
	# Live dict of the bi-th ball hazard (balls in data order),
	# or {} when unavailable. Index via _d17_ball_live_idx
	# (see above) -- live[] is in tree order, not data order.
	var live: Array = _saw_live()
	var li := _d17_ball_live_idx(level, bi)
	if li < 0 or li >= live.size():
		return {}
	if typeof(live[li]) == TYPE_DICTIONARY:
		return live[li]
	return {}


func _d17_ball_live_idx(level: Dictionary, bi: int) -> int:
	# Live-state index of the bi-th ball hazard (balls in data
	# order), or -1. _saw_live() is in TREE order, and the
	# builder moves every saw/ball node to just before the first
	# platform (level_builder.gd D17-1), so live[] lists the
	# saw/ball hazards first (in data order), then the rest --
	# it does NOT align 1:1 with the hazards array. The live
	# index is the count of saw/ball hazards at or before that
	# ball's data position. L084 is the only D17 level where
	# this matters (data [spikes x3, balls x3] but live[]
	# [balls x3, spikes x3]); indexing live[] by the hazard
	# index read the SPIKES' (0,0) centres, so the L084 dodge
	# was a no-op in both modes -- normal passed on timing
	# alone, and nightmare died on the trailing ball (F1
	# fix-round, cycle 1). For L081/L082/L083/L085 the balls
	# precede every other hazard in the data, so the index
	# equals the data position and nothing changes there.
	var hz: Array = level.get("hazards", []) as Array
	var seen := 0
	for i in range(hz.size()):
		if str((hz[i] as Dictionary).get("type", "")) != "ball":
			continue
		if seen == bi:
			var k := 0
			for j in range(i + 1):
				var t := str((hz[j] as Dictionary).get("type", ""))
				if t == "saw" or t == "ball":
					k += 1
			return k - 1
		seen += 1
	return -1


func _d17_ball_cy(b: Dictionary, t: float) -> float:
	# Analytic ball centre y at attempt-time t, mirroring
	# hazard_node.gd _ball_gravity_cy + the entry law. Before the
	# first trough the entry runs; after it, the steady gravity
	# loop pinned by the anchor. Used for the C departure plan
	# and the E jump solver (both need the FUTURE position, which
	# no live dict can give).
	var apex := float(b.get("apex_y", 0.0))
	var trough := float(b.get("trough_y", 0.0))
	var g := float(b.get("g", 0.0))
	var period := float(b.get("period", 0.0))
	var an: Dictionary = b.get("anchor", {})
	var at := float(an.get("at_s", 0.0))
	var event := str(an.get("event", "trough"))
	var rng := trough - apex
	var half := sqrt(2.0 * rng / g) if g > 0.0 and rng > 0.0 else 0.0
	var per := maxf(period, 2.0 * half)
	var v0 := sqrt(2.0 * g * rng) if g > 0.0 and rng > 0.0 else 0.0
	var dwell := per - 2.0 * half
	# Entry: constant_speed from the spawn cy, or
	# hold_then_gravity. First trough at the anchor time (the
	# runtime clamps the entry fall at trough_y and joins the
	# loop there; the join is ~3 px, tracker noise).
	var ent: Variant = b.get("entry", null)
	if typeof(ent) == TYPE_DICTIONARY:
		var ek := str((ent as Dictionary).get("kind", ""))
		if ek == "constant_speed":
			var v := float((ent as Dictionary).get("v", 0.0))
			var spawn_cy := float(b.get("y", 0.0))
			if t < at:
				if str((ent as Dictionary).get("dir", "")) == "up":
					var eapex := float((ent as Dictionary).get("apex_y", apex))
					var t_rise := (spawn_cy - eapex) / v if v > 0.0 else 0.0
					if t < t_rise:
						return spawn_cy - v * t
					return eapex + v * (t - t_rise)
				return minf(trough, spawn_cy + v * t)
		elif ek == "hold_then_gravity":
			var hold := float((ent as Dictionary).get("hold_until_s", 0.0))
			var f_apex := float((ent as Dictionary).get("first_apex_y", apex))
			var f_trough := float((ent as Dictionary).get("first_trough_y", trough))
			var f_ts := float((ent as Dictionary).get("first_trough_s", at))
			if t < f_ts:
				if t < hold:
					return f_apex
				var u := t - hold
				return minf(f_trough, f_apex + 0.5 * g * u * u)
	# Steady loop pinned by the anchor. Trough anchor: dwell at
	# the trough FIRST (right after the anchor), then rise, then
	# fall -- mirrors hazard_node.gd _ball_gravity_cy (D17-5
	# dwell-first fix; the old rise-then-dwell order teleported
	# the ball to the trough for the dwell).
	if event == "apex":
		var p := fposmod(t - at, per)
		if p < half:
			return apex + 0.5 * g * p * p
		if p < half + dwell:
			return trough
		var tr := p - half - dwell
		return trough - v0 * tr + 0.5 * g * tr * tr
	var p2 := fposmod(t - at, per)
	if p2 < dwell:
		return trough
	if p2 < dwell + half:
		var pr := p2 - dwell
		return trough - v0 * pr + 0.5 * g * pr * pr
	var tf := p2 - dwell - half
	return apex + 0.5 * g * tf * tf


func _d17_c_departure(level: Dictionary, from_x: float, from_t: float) -> float:
	# Earliest departure >= from_t from from_x such that running
	# at 243 px/s passes every ball ahead while its cy stays <=
	# 440 (comfortably above the standing hero's head 535 -- a
	# ball bottom at 487; 48 px of margin) over the whole +-0.25 s
	# crossing window. Searches one full period (3.03 s) in 0.05 s
	# steps; -1 when none found (the caller waits and retries --
	# the balls cycle every ~3 s, so a window always comes).
	# DIRECTION-AWARE: the balls ahead are those in the run
	# direction (sign of door.x - from_x). The original version
	# only checked bx > from_x, so in nightmare mode (hero runs
	# left) it checked NO balls, departed at once, and ran into
	# the mirrored E ball at 930 (the L083 NM deaths at (881,
	# 574) -- deterministic, 3x identical).
	var door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var run_dir := 1.0 if door_x > from_x else -1.0
	var balls: Array = []
	for h in (level.get("hazards", []) as Array):
		if str((h as Dictionary).get("type", "")) == "ball":
			balls.append(h)
	var t0 := from_t
	while t0 < from_t + 3.1:
		var ok := true
		for b in balls:
			var bx := float((b as Dictionary).get("x", 0.0))
			var dx := (bx - from_x) * run_dir
			if dx <= 30.0:
				continue
			var t_arr := t0 + dx / 243.0
			var tt := t_arr - 0.25
			while tt <= t_arr + 0.25:
				# +0.07: the live balls run ~0.066 s ahead of the
				# autopilot clock (build + collect frames); in
				# nightmare mode the entry falls at 700 px/s, so
				# the offset is a 46 px error -- enough to call a
				# lethal ball safe (the L083 NM deaths).
				if _d17_ball_cy(b, tt + 0.07) > 440.0:
					ok = false
					break
				tt += 0.05
			if not ok:
				break
		if ok:
			return t0
		t0 += 0.05
	return -1.0


func _d17_jump_lands_on(feet: Vector2, run_dir: float, ball: Dictionary, t_now: float) -> bool:
	# Predictive jump solver: if the hero jumps NOW from feet
	# with horizontal speed 243*run_dir, does he land on the
	# target ball's ride platform (top = cy - 44, 46 wide) while
	# descending? Simulates the hero arc (vy0 = 595 px/s up from
	# the frozen jump, g 3110) against the target's analytic
	# cy(t) at 1/60 steps for up to 1.2 s. A landing is a
	# sign change of (feet_y - platform_top) from negative to
	# >= 0 while descending -- the same test also catches the
	# platform rising into the hero's feet. Returns false when
	# the arc falls below the pit line (612) without landing.
	# The analytic ball law is evaluated at t_now + 0.07: the
	# live balls run ~0.066 s ahead of the autopilot clock (the
	# build + collect frames before _reset_attempt_state), and
	# without the correction the predicted landing misses the
	# ride platform by up to 28 px vertically (the L085 board
	# deaths at (411, 619) -- the solver said land, the hero
	# fell straight past B1 into the pit).
	var vy0 := sqrt(2.0 * 3110.0 * 57.0)
	var tx := float(ball.get("x", 0.0))
	var dt := 1.0 / 60.0
	var t := 0.0
	var prev_feet_y := feet.y
	var prev_top := _d17_ball_cy(ball, t_now + 0.07) - 44.0
	while t < 1.2:
		t += dt
		var hx := feet.x + 243.0 * run_dir * t
		var hy := feet.y - vy0 * t + 0.5 * 3110.0 * t * t
		if hy > 612.0:
			return false
		var top := _d17_ball_cy(ball, t_now + 0.07 + t) - 44.0
		if hy > prev_feet_y and prev_feet_y <= prev_top and hy >= top:
			if absf(hx - tx) < 20.0:
				return true
		prev_feet_y = hy
		prev_top = top
	return false


func _d17_jump_lands_platform(feet: Vector2, run_dir: float, plat_top: float, x_min: float, x_max: float) -> bool:
	# Same solver for a STATIC platform top (the E right
	# platform): lands when the feet cross plat_top from above
	# while descending with x inside [x_min, x_max].
	var vy0 := sqrt(2.0 * 3110.0 * 57.0)
	var dt := 1.0 / 60.0
	var t := 0.0
	var prev_feet_y := feet.y
	while t < 1.2:
		t += dt
		var hx := feet.x + 243.0 * run_dir * t
		var hy := feet.y - vy0 * t + 0.5 * 3110.0 * t * t
		if hy > 612.0:
			return false
		if hy > prev_feet_y and prev_feet_y <= plat_top and hy >= plat_top:
			if hx >= x_min and hx <= x_max:
				return true
		prev_feet_y = hy
	return false


func _d17_ride_top(level: Dictionary, bi: int) -> float:
	# Live ride-platform top of the bi-th ball (cy - 44), or -1
	# when the ball is invisible / unavailable.
	var st: Dictionary = _d17_ball_live(level, bi)
	if st.is_empty() or not bool(st.get("ball_visible", true)):
		return -1.0
	var c: Vector2 = st.get("ball_centre", Vector2.ZERO)
	return c.y - 44.0


func _d17_riding_ball(level: Dictionary, feet: Vector2, on_floor: bool) -> int:
	# Which ball (data index) the hero is standing on, or -1.
	# The hero is on a ball when on the floor with his feet
	# within 12 px of a live ride top (the E left/right
	# platforms sit at feet.y 242 and are not balls) AND within
	# 23 px horizontally of that ball's centre (the ride
	# platform is 46 wide). The horizontal test is essential:
	# the three BOT balls share one cy (and the two TOP balls
	# another), so the y test alone returns the first ball in
	# data order (B1) even when the hero stands on B3 or B5 --
	# the driver then walked him left off B3 toward B1's edge
	# and he died in the pit (D17-5 diagnosis).
	if not on_floor:
		return -1
	var hz: Array = level.get("hazards", []) as Array
	var bi := 0
	for h in hz:
		if str((h as Dictionary).get("type", "")) != "ball":
			continue
		var top := _d17_ride_top(level, bi)
		if top > 0.0 and absf(feet.y - top) < 12.0:
			var st: Dictionary = _d17_ball_live(level, bi)
			var cx := (st.get("ball_centre", Vector2.ZERO) as Vector2).x
			if absf(feet.x - cx) < 30.0:
				return bi
		bi += 1
	return -1


func _d17_seek_door(level: Dictionary, feet: Vector2) -> Dictionary:
	# Run toward the live door centre (runtime door_cx); the
	# win fires on overlap with the 36x54 trigger rect. Used by
	# L081 phase 2 and L083 phase 2 (static doors) and as the
	# L084 fallback when the door is far.
	var dcx := 0.0
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null:
			dcx = float(v)
	if dcx <= 0.0:
		dcx = float((level.get("door", {}) as Dictionary).get("x", 0.0))
	if absf(dcx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(dcx - feet.x), "jump": false, "waiting": false}


func _d17_l081(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage A: run left to the activation trigger (cx 232), then
	# run right to the second flee trigger (cx 1040), then seek
	# the raised door. The ball is far above the hero throughout
	# (rolling trough bottom = platform top - 4; the platform
	# top starts at 314), so no dodge is needed. Never jump.
	var dm: Dictionary = level.get("door_motion", {})
	var trig := float(dm.get("trigger_cx", 232.0))
	var trig2 := float(dm.get("flee2_trigger_cx", 1040.0))
	var spawn_x := float((level.get("spawn", {}) as Dictionary).get("x", 0.0))
	# The approach direction is FIXED per phase (from the level
	# data), never the live sign(trigger - feet.x): the live sign
	# flips the instant the hero crosses the trigger, so an
	# advance gated on it never fires and the hero oscillates
	# +-4 px around the trigger forever (D17-5 diagnosis: 15/30
	# frames drove -1 between traces, feet pinned at 229.7).
	# Phase 0 approaches the trigger from the spawn side; phase
	# 1 approaches the second trigger from the first.
	var adir0 := signf(trig - spawn_x)
	var adir1 := signf(trig2 - trig)
	if _d17_phase == 0:
		if (adir0 > 0.0 and feet.x >= trig) or (adir0 < 0.0 and feet.x <= trig):
			_d17_phase = 1
			return {"dir": adir1, "jump": false, "waiting": false}
		return {"dir": adir0, "jump": false, "waiting": false}
	if _d17_phase == 1:
		if (adir1 > 0.0 and feet.x >= trig2) or (adir1 < 0.0 and feet.x <= trig2):
			_d17_phase = 2
		return {"dir": adir1, "jump": false, "waiting": false}
	return _d17_seek_door(level, feet)


func _d17_l082(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage B: run straight to the door; the giant disc is
	# NON-lethal, so no dodge. One jump at feet.x in [625, 645]
	# on the floor for the star (640, 452): the jump apex puts
	# the hero's head at 430, covering the star's y 452.
	if not _d17_star_jumped and on_floor and feet.x >= 625.0 and feet.x <= 645.0:
		_d17_star_jumped = true
		return {"dir": 1.0 if float((level.get("door", {}) as Dictionary).get("x", 0.0)) > feet.x else -1.0, "jump": true, "waiting": false}
	return _d17_seek_door(level, feet)


func _d17_l083(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage C: timed departure + sprint with feedback. Phase 0
	# waits at the spawn until the planned departure; phase 1
	# sprints right, stopping when the next ball ahead is
	# predicted low (cy > 440) at arrival, and resuming when it
	# rises. One jump at feet.x in [190, 210] on the floor for
	# the star (200, 478). Phase 2 seeks the door.
	var door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var run_dir := 1.0 if door_x > feet.x else -1.0
	if _d17_phase == 0:
		if _d17_dep_t < 0.0:
			_d17_dep_t = _d17_c_departure(level, feet.x, _elapsed)
			if _d17_dep_t < 0.0:
				_d17_dep_t = _elapsed + 0.1
		if _elapsed >= _d17_dep_t:
			_d17_phase = 1
			return {"dir": run_dir, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	if _d17_phase == 1:
		# Star jump (once, on the floor, at the star x).
		if not _d17_star_jumped and on_floor and feet.x >= 190.0 and feet.x <= 210.0:
			_d17_star_jumped = true
			return {"dir": run_dir, "jump": true, "waiting": false}
		# Feedback stop: the next ball ahead within 150 px,
		# predicted over the whole approach window. A single
		# point check at arrival is NOT enough: the hero enters
		# the ball's 94 px disc ~0.22 s before reaching its
		# centre, and the ball can be low (lethal) during the
		# approach yet risen by arrival -- the L083 normal-mode
		# death at (492, 574) at 1.73 s (the E ball at 542 was
		# at its trough while the hero entered its x-range).
		# Scan [t_arr - 0.25, t_arr + 0.25]: the hero spends
		# 0.39 s under the disc, and the ball can fall onto him
		# AFTER he passes the centre but BEFORE he exits the
		# far side -- the L083 NM deaths at (893-917, 574)
		# (the mirrored E ball at 930 fell on him at t=1.0,
		# after he passed under it high at t=0.85).
		var hz: Array = level.get("hazards", []) as Array
		for h in hz:
			if str((h as Dictionary).get("type", "")) != "ball":
				continue
			var bx := float((h as Dictionary).get("x", 0.0))
			var dx := (bx - feet.x) * run_dir
			if dx > 0.0 and dx < 150.0:
				var t_arr := _elapsed + dx / 243.0
				var tt := t_arr - 0.25
				while tt <= t_arr + 0.25:
					# +0.07: the live balls run ~0.066 s ahead of
					# the autopilot clock; in nightmare mode the
					# entry falls at 700 px/s, so the offset is a
					# 46 px error (the L083 NM deaths).
					if _d17_ball_cy(h, tt + 0.07) > 440.0:
						return {"dir": 0.0, "jump": false, "waiting": true}
					tt += 0.05
		# Reached the door x: stop sprinting, seek it.
		if (run_dir > 0.0 and feet.x >= door_x - 10.0) or (run_dir < 0.0 and feet.x <= door_x + 10.0):
			_d17_phase = 2
			return _d17_seek_door(level, feet)
		return {"dir": run_dir, "jump": false, "waiting": false}
	return _d17_seek_door(level, feet)


func _d17_l084_dodge(level: Dictionary, feet: Vector2, ddir: float) -> bool:
	# Predictive stop (Stage D): a ball ahead (dx in (0, 180))
	# that will be low (analytic cy > 420) within the next 0.7 s
	# means stop NOW. Stopping only once the ball is already low
	# leaves it horizontally overlapping the hero while it drops
	# (D17-5: the att-1 death at (376, 526) at 1.87 s -- ball 1
	# was 29 px ahead and falling onto the stopped hero). The
	# analytic law is evaluated at _elapsed + 0.07: the live
	# balls run ~0.066 s ahead of the autopilot clock (the build
	# + collect frames before _reset_attempt_state).
	# F1 fix-round (DESIGN-SPEC rev. 3.3 §3 D, D17-D4): the
	# horizontal start delay (vx_delay_s 0.70, STEP with
	# vx_ramp_s 0.0) needs NO analytic mirror here -- the dodge
	# reads the LIVE ball x-centres (ball_centre from
	# live_state), which already follow the runtime drift law
	# including the delay and the step; _d17_ball_cy below
	# predicts only the VERTICAL position, which the delay does
	# not touch. The +0.07 clock offset is unchanged.
	# Trailing-ball guard (F1 fix-round, cycle 1): the rev. 3.3
	# delay moved the nightmare ball 1 from AHEAD of the hero
	# to ~59 px BEHIND him while it descends -- the ahead check
	# above is blind to it, and the ball (230.77 px/s in
	# nightmare, vs the hero's 243) trails him for over a
	# second and descends onto his back (the L084 NM crossing
	# deaths at (945, 526) at 1.17 s, 4x deterministic, on the
	# rev. 3.3 tree). A ball behind (gap in (0, 180)) that is
	# CLOSING in the run direction is lethal while the gap is
	# < 67 (ball r 47 + hero half-width ~20) and its cy is
	# > 420. If the hero keeps running the gap grows only at
	# (243 - |vx|) px/s, so a low ball trailing inside 67 px
	# kills him before he clears it. If he stops NOW, the ball
	# reaches his x in gap/|vx| s -- stopping is safe only
	# while the ball is still HIGH (cy <= 420) on arrival,
	# when it passes over his head and the ahead check takes
	# over. So: stop when the run continuation is low-while-
	# close AND the stop arrival is high. The closing velocity
	# is the LIVE ball_vx from live_state (0 while held, sign-
	# flipped by wall reversal only -- pass-through, rev. 3.4
	# D17-D4b: ball-ball meetings no longer flip vx) -- exact,
	# unlike the data vx, which is only the initial direction.
	# (Assumes |vx| < 243, true for D17: 150 normal, 230.77
	# nightmare.) The live index comes from
	# _d17_ball_live_idx: live[] is in tree order, not data
	# order (see _d17_ball_live_idx -- the old live[i] read
	# the spikes' (0,0) centres and the whole dodge was a
	# no-op for L084).
	var live: Array = _saw_live()
	var hz: Array = level.get("hazards", []) as Array
	var bi := 0
	for i in range(hz.size()):
		if str((hz[i] as Dictionary).get("type", "")) != "ball":
			continue
		var li := _d17_ball_live_idx(level, bi)
		bi += 1
		if li < 0 or li >= live.size() or typeof(live[li]) != TYPE_DICTIONARY:
			continue
		var st: Dictionary = live[li]
		var c: Vector2 = (st as Dictionary).get("ball_centre", Vector2.ZERO)
		var dx := (c.x - feet.x) * ddir
		if dx > 0.0 and dx < 180.0:
			var t0 := _elapsed + 0.07
			var tt := t0
			while tt <= t0 + 0.7:
				if _d17_ball_cy(hz[i], tt) > 420.0:
					return true
				tt += 0.1
		var behind := (feet.x - c.x) * ddir
		var closing := float(st.get("ball_vx", 0.0)) * ddir
		if behind > 0.0 and behind < 180.0 and closing > 0.0:
			var v := closing
			var t0b := _elapsed + 0.07
			var t_clear := (67.0 - behind) / maxf(243.0 - v, 1.0)
			var run_low := false
			var tb := t0b
			while tb <= t0b + minf(t_clear, 0.7):
				if _d17_ball_cy(hz[i], tb) > 420.0:
					run_low = true
					break
				tb += 0.1
			if run_low:
				var t_arr := t0b + behind / v
				if _d17_ball_cy(hz[i], t_arr) <= 420.0:
					return true
	return false


func _d17_l084_spike_jump(level: Dictionary, feet: Vector2, on_floor: bool, ddir: float) -> bool:
	# Spike jump (Stage D): a spike 30-60 px ahead in the run
	# direction. The window lands the hero past the 14 px spike
	# with the feet above its tip (514) across the whole spike:
	# a dx-79 takeoff clips the far top corner on the descent
	# (the att-0 death at (983, 516)), a dx-95 takeoff lands ON
	# the spike. This check runs BEFORE the ball dodge in both
	# phases: stopping on a spike's approach lets it pop under
	# the hero (the att-2 death at (603, 526) at 3.28 s).
	if not on_floor:
		return false
	var hz: Array = level.get("hazards", []) as Array
	for h in hz:
		if str((h as Dictionary).get("type", "")) != "spikes":
			continue
		var sx := float((h as Dictionary).get("x", 0.0)) + float((h as Dictionary).get("w", 0.0)) * 0.5
		var dx := (sx - feet.x) * ddir
		if dx >= 30.0 and dx <= 60.0:
			return true
	return false


func _d17_l084(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage D: run right to the trigger (cx 456), then chase the
	# live door. Jump-win when close to the door and it is near
	# the sine bottom (door base > 430: standing overlap needs
	# base > 487, jumping extends it to > 430). Spikes: jump over
	# any spike 30-60 px ahead (see _d17_l084_spike_jump) -- no
	# time gate, jumping over an unpopped spike (before 3.3 s)
	# is harmless.
	var dm: Dictionary = level.get("door_motion", {})
	var trig := float(dm.get("trigger_cx", 456.0))
	var door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var run_dir := 1.0 if door_x > float((level.get("spawn", {}) as Dictionary).get("x", 0.0)) else -1.0
	if _d17_phase == 0:
		if _d17_l084_spike_jump(level, feet, on_floor, run_dir):
			return {"dir": run_dir, "jump": true, "waiting": false}
		if _d17_l084_dodge(level, feet, run_dir):
			return {"dir": 0.0, "jump": false, "waiting": true}
		if (run_dir > 0.0 and feet.x >= trig) or (run_dir < 0.0 and feet.x <= trig):
			_d17_phase = 1
		return {"dir": run_dir, "jump": false, "waiting": false}
	# Phase 1: chase the live door.
	var dcx := 0.0
	var dcy := 0.0
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null:
			dcx = float(v)
		var v2: Variant = _door_runtime.get("door_cy")
		if v2 != null:
			dcy = float(v2)
	if dcx <= 0.0:
		dcx = door_x
		dcy = 526.0
	var ddir := signf(dcx - feet.x)
	# Jump-win: close to the door, door near the sine bottom.
	if on_floor and absf(dcx - feet.x) < 25.0 and dcy > 430.0:
		return {"dir": ddir, "jump": true, "waiting": false}
	# Spike jump before the ball dodge (see above).
	if _d17_l084_spike_jump(level, feet, on_floor, ddir):
		return {"dir": ddir, "jump": true, "waiting": false}
	# Ball dodge: stop when a ball ahead is predicted low. The
	# door drifts toward the hero, so waiting is safe.
	if _d17_l084_dodge(level, feet, ddir):
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": ddir, "jump": false, "waiting": false}


func _d17_l085(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage E: trampoline phase machine over the balls in data
	# order B1(410) -> B2(530) -> B3(650) -> B4(770) -> B5(890)
	# -> right platform -> door. Board rule: jump when the
	# predictive solver says the jump lands on the target ball's
	# ride platform. While riding, walk to the edge toward the
	# next ball and jump when the solver says it lands. B5
	# is collapsible: board it ONLY while rising with its top in
	# [180, 320] (so the jump to the right platform is available
	# at once), and jump off the moment the platform solver says
	# it lands (or 0.18 s after boarding, whichever first --
	# B5 vanishes 0.3 s after first touch).
	var hz: Array = level.get("hazards", []) as Array
	var balls: Array = []
	for h in hz:
		if str((h as Dictionary).get("type", "")) == "ball":
			balls.append(h)
	# Sort in TRAVEL order: the route visits the balls in order
	# along the line from the spawn toward the door -- ascending
	# x in normal mode (spawn 156 -> door 1071), DESCENDING x in
	# nightmare mode (spawn 1124 -> door 209). Sorting ascending
	# always targets the far ball first in nightmare (B5 at 390
	# from the start platform at 966 -- 576 px away, unreachable)
	# and the hero waits at the platform edge forever (the L085
	# NM timeout at (966, 242)). _d17_target and the riding
	# position below are TRAVEL-ORDER positions; ord_of[] maps a
	# travel-order position back to the data-order ordinal that
	# _d17_ball_live / _d17_riding_ball use. Without the sort,
	# riding B1 targeted balls[1] = B3 (650), 240 px away -- the
	# solver could never fire, and the hero rode B1 until the
	# 2700-step timeout (D17-5 diagnosis).
	var _door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var _spawn_x := float((level.get("spawn", {}) as Dictionary).get("x", 0.0))
	var _travel_dir := 1.0 if _door_x > _spawn_x else -1.0
	var ord_of: Array = []
	for i in range(balls.size()):
		ord_of.append(i)
	for i in range(1, balls.size()):
		var j := i
		while j > 0 and ((float((balls[j] as Dictionary).get("x", 0.0)) - float((balls[j - 1] as Dictionary).get("x", 0.0))) * _travel_dir < 0.0):
			var tb = balls[j]
			balls[j] = balls[j - 1]
			balls[j - 1] = tb
			var to = ord_of[j]
			ord_of[j] = ord_of[j - 1]
			ord_of[j - 1] = to
			j -= 1
	var nb := balls.size()
	# The target platform: the solid platform whose top y equals
	# the door base y and whose x-range contains the door x.
	var door: Dictionary = level.get("door", {})
	var door_x := float(door.get("x", 0.0))
	var door_base := float(door.get("y", 0.0))
	var plat_top := -1.0
	var plat_x0 := 0.0
	var plat_x1 := 0.0
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		var top := float(pd.get("y", 0.0))
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		if absf(top - door_base) < 1.0 and door_x >= x0 and door_x <= x1:
			plat_top = top
			plat_x0 = x0
			plat_x1 = x1
	# Riding? Which ball? _d17_riding_ball returns a DATA-order
	# ordinal; rx is its TRAVEL-ORDER position (the route order).
	var riding := _d17_riding_ball(level, feet, on_floor)
	var rx := ord_of.find(riding) if riding >= 0 else -1
	if riding >= 0:
		_d17_target = rx
	# B5 jump-off: riding the collapsible last ball (travel-order
	# last -- the rightmost, 890, in normal mode; the leftmost,
	# 390, in nightmare mode).
	if rx == nb - 1 and on_floor:
		if _d17_b5_board_t < 0.0:
			_d17_b5_board_t = _elapsed
		var run_dir := 1.0 if plat_x0 > feet.x else -1.0
		if _d17_jump_lands_platform(feet, run_dir, plat_top, plat_x0 + 8.0, plat_x1 - 8.0):
			_d17_phase = 5
			return {"dir": run_dir, "jump": true, "waiting": false}
		# Desperation jump: B5 vanishes 0.3 s after touch, so
		# jump anyway after 0.18 s rather than fall with it.
		if _elapsed - _d17_b5_board_t > 0.18:
			_d17_phase = 5
			return {"dir": run_dir, "jump": true, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	if rx >= 0 and rx < nb - 1:
		# Riding ball rx (travel-order): walk to the edge toward
		# ball rx+1, then jump when the solver says it lands. The edge
		# matters: the balls are 120 px apart and the frozen
		# jump covers 97 px, so from the centre the hero lands
		# 23 px short of the next centre (outside the solver's
		# |hx - tx| < 20 window) and never jumps -- the L085
		# timeouts, riding B1 for a whole cycle. From the edge
		# (centre + 14, the ride platform is 46 wide) the jump
		# lands within 9 px of the next centre.
		var tgt: Dictionary = balls[rx + 1]
		var tcx := float(tgt.get("x", 0.0))
		var run_dir := 1.0 if tcx > feet.x else -1.0
		var live: Dictionary = _d17_ball_live(level, riding)
		var ccx := float(tgt.get("x", 0.0))
		if not live.is_empty():
			ccx = (live.get("ball_centre", Vector2.ZERO) as Vector2).x
		if _d17_jump_lands_on(feet, run_dir, tgt, _elapsed):
			# Advance the target BEFORE returning: the airborne
			# branch steers toward balls[_d17_target], and without
			# this it steers back toward the ball just left (the
			# L085 deaths at (411, 619) -- the hero jumped to B2
			# but was steered left toward B1 and fell into the
			# pit at B1's x). B5 gate: the last ball is
			# collapsible -- jump to it ONLY while it is rising
			# with its top in [180, 320], so the jump-off to the
			# right platform is available at once (boarding it at
			# top ~430 strands the hero: B5 vanishes 0.3 s after
			# touch, before it rises high enough -- the att-0
			# death at (893, 561)).
			if rx + 1 == nb - 1:
				var bst: Dictionary = _d17_ball_live(level, int(ord_of[rx + 1]))
				if bst.is_empty() or not bool(bst.get("ball_visible", true)):
					return {"dir": 0.0, "jump": false, "waiting": true}
				var bc: Vector2 = bst.get("ball_centre", Vector2.ZERO)
				var btop := bc.y - 44.0
				var brising := _d17_ball_cy(tgt, _elapsed + 0.12) < _d17_ball_cy(tgt, _elapsed + 0.07)
				if not brising or btop < 180.0 or btop > 320.0:
					return {"dir": 0.0, "jump": false, "waiting": true}
			_d17_target = rx + 1
			return {"dir": run_dir, "jump": true, "waiting": false}
		var edge_x := ccx + 14.0 * run_dir
		if absf(edge_x - feet.x) > 5.0:
			return {"dir": signf(edge_x - feet.x), "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	if _d17_phase >= 5:
		# On (or jumping toward) the right platform: seek the door.
		return _d17_seek_door(level, feet)
	# Not riding: board the target ball. While AIRBORNE keep
	# moving toward the target -- returning dir 0 in the air
	# kills the jump's horizontal travel (D17-5 diagnosis: the
	# hero jumped straight up from the edge at (318, 216) and
	# landed on the lip at (326, 242), then walked off it).
	# In phase 5 the target is the platform, not a ball.
	if not on_floor:
		if _d17_phase >= 5:
			var pcx := (plat_x0 + plat_x1) * 0.5
			return {"dir": signf(pcx - feet.x), "jump": false, "waiting": false}
		var tgb: Dictionary = balls[_d17_target]
		return {"dir": signf(float(tgb.get("x", 0.0)) - feet.x), "jump": false, "waiting": false}
	# Board check FIRST: if the solver says the jump lands, jump
	# from wherever he stands (even the lip -- it is closer to
	# the ball). B5 (the last ball) is collapsible: board it ONLY
	# while rising with its top in [180, 320], so the jump-off to
	# the platform is available at once. The target is NOT
	# advanced here: _d17_target advances when the hero actually
	# BOARDS a ball (the riding branch sets it from the ridden
	# ball) -- advancing on the jump COMMAND strands him if the
	# jump misses and he falls back to the platform, targeting
	# B2 from the platform forever (the att-3 45 s timeout).
	# Standing on the start platform always retargets B1. The
	# start platform is derived from the level data (the solid
	# platform containing the spawn), NOT hardcoded x324 -- in
	# nightmare mode the start platform mirrors to [956,1280].
	var _sp := level.get("spawn", {}) as Dictionary
	var _sx0 := -1.0
	var _sx1 := -1.0
	for _p in (level.get("platforms", []) as Array):
		var _pd: Dictionary = _p
		if str(_pd.get("kind", "")) != "solid":
			continue
		var _px0 := float(_pd.get("x", 0.0))
		var _px1 := _px0 + float(_pd.get("w", 0.0))
		if float(_sp.get("x", 0.0)) >= _px0 and float(_sp.get("x", 0.0)) <= _px1:
			_sx0 = _px0
			_sx1 = _px1
	if _sx0 >= 0.0 and feet.x >= _sx0 - 8.0 and feet.x <= _sx1 + 8.0:
		_d17_target = 0
	var tgt: Dictionary = balls[_d17_target]
	var tcx := float(tgt.get("x", 0.0))
	var run_dir := 1.0 if tcx > feet.x else -1.0
	if on_floor:
		var board_ok := true
		if board_ok and _d17_target == nb - 1:
			var st: Dictionary = _d17_ball_live(level, int(ord_of[_d17_target]))
			if st.is_empty() or not bool(st.get("ball_visible", true)):
				board_ok = false
			else:
				var c: Vector2 = st.get("ball_centre", Vector2.ZERO)
				var top := c.y - 44.0
				var rising := _d17_prev_cy > 0.0 and c.y < _d17_prev_cy
				if not rising or top < 180.0 or top > 320.0:
					board_ok = false
			_d17_prev_cy = st.get("ball_centre", Vector2.ZERO).y if not st.is_empty() else -1.0
		if board_ok and _d17_jump_lands_on(feet, run_dir, tgt, _elapsed):
			return {"dir": run_dir, "jump": true, "waiting": false}
	# Edge walk: walk to the platform edge in the run direction
	# only while short of it; step BACK if past it (on the lip)
	# -- walking further right off the lip falls into the pit
	# (D17-5 diagnosis: feet (326, 242) walked off at 324).
	var edge_x := feet.x
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		var top := float(pd.get("y", 0.0))
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		if absf(top - feet.y) < 2.0 and feet.x >= x0 and feet.x <= x1:
			edge_x = x1 - 8.0 if run_dir > 0.0 else x0 + 8.0
	if on_floor and (edge_x - feet.x) * run_dir > 6.0:
		return {"dir": run_dir, "jump": false, "waiting": false}
	if on_floor and (feet.x - edge_x) * run_dir > 8.0:
		return {"dir": -run_dir, "jump": false, "waiting": false}
	return {"dir": 0.0, "jump": false, "waiting": true}



# Door 18 D18-1 (03 Dec 2026): the Crates Mission driver
# (L086-L090). Data-driven directions, mirror-safe: jump windows
# are feet-x windows in the level's own coordinates (the driver
# reads the level dict, which is already mirrored in nightmare),
# and push-completion jumps are gated on the LIVE crate left
# edge (the platform-live collector below), not on a fixed x.
# The driver owns D18 levels BEFORE the generic mover-ride check
# (the D14-D17 pattern: the generic check would intercept a hero
# standing on a crate / slab and bypass this driver).
func _d18_live_rect(rest: Rect2) -> Rect2:
	# The live rect of the platform whose rest rect is `rest`
	# (the crate / slab / pedestal nodes move; `rect` is their
	# rest rect). Falls back to the rest rect with no runtime
	# (harness mode) or when the node is not found.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return rest
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return rest
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return (pn as Object).call("live_rect")
	return rest


func _d18_seek_door(level: Dictionary, feet: Vector2) -> Dictionary:
	# Run toward the live door centre (runtime door_cx); the win
	# fires on overlap with the 36x54 trigger rect. The L089 door
	# teleports (rest 255 -> second 1119), so the live cx is
	# essential there (the _d17_seek_door pattern).
	var dcx := 0.0
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null:
			dcx = float(v)
	if dcx <= 0.0:
		dcx = float((level.get("door", {}) as Dictionary).get("x", 0.0))
	if absf(dcx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(dcx - feet.x), "jump": false, "waiting": false}


func _d18_l086(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage A: run right pushing C1a, jump the P1/C1a -> P2 gap
	# (star at (540,260) mid-jump), run right pushing C2a, jump
	# the C2a -> P3 gap, seek the door. All tops are y336, so the
	# phases are feet-x windows. D18-DATA-12: P2 SINKS (30 px/s
	# after 1.4 s, to 376), so by the time C2a has fallen the
	# hero's feet are ~24 px BELOW the dropped crate's top --
	# he cannot run across, he must JUMP from the sinking P2 up
	# onto the dropped C2a (the C2a-live-top branch below fires
	# once the crate has nearly landed, top >= 330). The P3
	# window is widened to [920,955] because that jump lands
	# him at cx ~951 on the dropped crate, past the old [940].
	if not on_floor:
		return {"dir": _d18_air_dir, "jump": false, "waiting": false}
	var c2a := _d18_live_rect(Rect2(710, 288, 96, 48))
	if c2a.position.y >= 330.0 and feet.x >= 840.0 and feet.x <= 860.0 and feet.y >= 336.0 and feet.y <= 380.0:
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": true, "waiting": false}
	if feet.x >= 920.0 and feet.x <= 955.0:
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": true, "waiting": false}
	if feet.x >= 500.0 and feet.x <= 515.0:
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": true, "waiting": false}
	_d18_air_dir = 1.0
	return {"dir": 1.0, "jump": false, "waiting": false}


func _d18_l087(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage B: run right on the BAND pushing S1; when S1's live
	# left edge is >= 880 (near max 890) jump onto its top;
	# run right on S1's top and jump the 68 px gap to W1 (star at
	# (1058,213) mid-jump); seek the door on W1. The slide slab
	# and the notch crate are not on the win route.
	if not on_floor:
		return {"dir": _d18_air_dir, "jump": false, "waiting": false}
	var s1_live := _d18_live_rect(Rect2(354, 288, 136, 52))
	if absf(feet.y - 340.0) < 6.0:
		# On the BAND: push S1 right; jump onto its top only
		# once it is near max (else the W1 gap is too wide).
		if s1_live.position.x >= 880.0 and feet.x >= 875.0 and feet.x <= 900.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if absf(feet.y - 288.0) < 6.0:
		if feet.x > 1094.0:
			return _d18_seek_door(level, feet)
		if feet.x >= 1005.0 and feet.x <= 1015.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	_d18_air_dir = 1.0
	return {"dir": 1.0, "jump": false, "waiting": false}


func _d18_l088(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage C: climb the right staircase, pushing K10 left, K7
	# right, K3 left, K2 left (each push-completion jump is gated
	# on the crate's LIVE left edge); the step jumps are running
	# jumps at feet-x windows that land on the next step (a
	# vertical hop would need a 2 px window where the steps only
	# touch at a point). K2's crumble starts 0.3 s after its
	# first push, so the driver moves promptly across K2 (no
	# waiting there). The star (600,125) is collected walking
	# left across K2's top.
	if not on_floor:
		# Rise-first (crossing fix cycle 2): after the jump
		# onto K10 the hero rises straight up (air_dir 0)
		# until his feet clear K10's top (530), THEN moves
		# left. A running jump left from against K10's face
		# wedges him inside the crate (x freezes, he falls
		# back to P1 and double-jumps) -- on NM retries this
		# leaves him airborne at cx ~904.7 before the K9
		# window and he dies in the [854,857] gap.
		if _d18_air_dir == 0.0 and feet.y < 530.0:
			_d18_air_dir = -1.0
		# (Fix round cycle 1: the cycle-2 coyote jump is REMOVED.
		# It returned jump=true while airborne, but the player
		# has no mid-air jump (frozen tuning: no coyote time,
		# no jump buffer -- player.gd only jumps when
		# is_on_floor(), outside flap/scale levels), so it was
		# a no-op that only consumed jump taps through the
		# 0.15 s pulse gate. The trace shows the "floor
		# flicker" it was meant to cover was the hero walking
		# off the stale 67 px K10 sliver, not a detection
		# flicker -- fixed by the engine reset fix instead.)
		return {"dir": _d18_air_dir, "jump": false, "waiting": false}
	var k10 := _d18_live_rect(Rect2(974, 530, 192, 48))
	var k7 := _d18_live_rect(Rect2(926, 386, 192, 48))
	var k3 := _d18_live_rect(Rect2(926, 240, 192, 48))
	var k2 := _d18_live_rect(Rect2(638, 144, 192, 48))
	var k5 := _d18_live_rect(Rect2(230, 386, 192, 48))
	if absf(feet.y - 578.0) < 6.0:
		# On P1: push K10 left; jump LEFT onto its top when it
		# is near min. The hero pushes from the RIGHT side, so
		# he stands OUTSIDE K10's span -- a vertical hop lands
		# back on P1 (the hop loop that stuck the driver at
		# cx 1068.3, bouncing in place). A running jump left
		# lands at cx ~971 on K10 [862,1054] (the official
		# jumps left onto K10 after pushing it ~16 px).
		# Rise-first (cycle 2): jump straight up (dir 0,
		# air_dir 0); the not-on-floor branch above moves
		# him left once his feet clear K10's top (530).
		# A running jump left from against K10's face wedges
		# him inside the crate (see the not-on-floor note).
		if k10.position.x <= 862.0:
			_d18_air_dir = 0.0
			return {"dir": 0.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 530.0) < 6.0 and feet.x > 800.0:
		# On K10: hop left across it onto K9 (482). ALWAYS
		# jump (no feet-x window): the hero lands on K10 at
		# cx ~990, hops to ~893, hops again to ~796 on K9.
		# The x guard keeps this off P2 (feet 530, x < 200),
		# which has its own seek-door branch below.
		# (Crossing fix cycle 2: a run-left on K10 to a
		# [858,910] window fails on NM retries -- the hero
		# goes airborne mid-platform at cx ~904-931, before
		# the window, and falls in the [854,857] gap. The
		# window itself was sound -- from 910 he lands on K9
		# at ~845 -- but he never reaches it on retry.
		# Hopping avoids the run on K10 entirely.)
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": true, "waiting": false}
	if absf(feet.y - 482.0) < 6.0 and feet.x > 700.0:
		# On K9: running jump right onto K8 (436). The rise
		# is 46 px over a 48 px gap -- takeoff must be at
		# K9's right edge (840-854) so he is over K8 at feet
		# 436; from 805-839 he hits K8's left face (feet ~455
		# at x902) and bounces back.
		# (Fix round cycle 3: the x guard. Without it the
		# branch fired for ANY grounded feet.y 482 -- including
		# the hero riding a falling K5 down through 482, which
		# sent him RIGHT into the pit (trace cycle 2, t~8.0).
		# K9 is [758,854]; the hero standing on it is never
		# below 700, so the guard cannot block the real case.)
		if feet.x >= 840.0 and feet.x <= 854.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if absf(feet.y - 436.0) < 6.0:
		# On K8: push K7 right; jump right onto its top when it
		# is near max (the hero stands against K7's left edge,
		# OUTSIDE its span, so this is a running jump, not a hop).
		if k7.position.x >= 1005.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if absf(feet.y - 386.0) < 6.0 and feet.x > 900.0:
		# On K7: running jump right onto K11 (338). The steps
		# overlap in x ([1192,1204]), but K11's left face blocks
		# the hero at cx 1184.5 -- the overlap window is
		# unreachable, and a vertical hop from there lands back
		# on K7 (he is not over K11). Jumping right from
		# cx ~1150 clears K11's left face (feet ~334 < 338 at
		# x1192) and lands on K11 at cx ~1208. The x guard
		# keeps this off K5 (feet 386, x < 500), which has its
		# own branch below -- without it the hero on K5 runs
		# right to K11 and falls in the [422,506] gap.
		if feet.x >= 1145.0 and feet.x <= 1160.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if absf(feet.y - 338.0) < 6.0:
		# On K11: running jump left onto K4 (288). Takeoff
		# must be at K11's LEFT edge: from cx 1220 he is over
		# the [1142,1192] gap at feet 292 and falls into it
		# (the bounce loop at cx ~1150-1206). From 1192-1200
		# he is over K4 [998,1142] at feet ~292.
		if feet.x >= 1192.0 and feet.x <= 1200.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 288.0) < 6.0:
		# On K4: push K3 left; jump LEFT onto its top when it
		# is near min (same as K10: the hero pushes from the
		# right side, outside K3's span, so a vertical hop
		# lands back on K4).
		if k3.position.x <= 860.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 240.0) < 6.0:
		# On K3: running jump left onto K1 (192).
		if feet.x >= 860.0 and feet.x <= 940.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 192.0) < 6.0:
		# On K1: push K2 left; jump LEFT onto its top when it
		# is near min (same as K10/K3: the hero pushes from
		# the right side, outside K2's span).
		# (Fix round cycle 1: gate on the PUSH-DIRECTION edge
		# (k2.end.x), not the normal left edge. K2 crumbles
		# WHILE pushed, so in nightmare the mirrored-back left
		# edge retreats as it crumbles (698-w) and never
		# reaches 514 -- the hero pushed forever against the
		# clamped, crumbling crate until it vanished (trace
		# cycle 0, t=7.33-10.33). The push-direction edge is
		# 698 at completion in both modes; 706 = 698+8, the
		# same +8 margin the old 514 = 506+8 had.)
		if k2.end.x <= 706.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		# (Face approach REVERTED, cycle 2: running right to
		# cx 838 wedged the hero at the face -- K2 never
		# moved and he timed out there in both modes. The
		# original run-left push stands; the NM attempt-1
		# K2-crumble death it left behind was fixed in fix
		# round cycle 1 (push-direction-edge gate) + cycle 2
		# (push hysteresis -- the half-speed push had let the
		# NM crumble eat K5 before the landing).)
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 144.0) < 6.0:
		# On K2: run left across it (star at (600,125)), then a
		# running jump left onto K5 (386).
		# (Fix round cycle 1: jump when within 25 px of the
		# LIVE left edge, not in the absolute [506,530] window.
		# In nightmare the live left edge is already ~540 when
		# the hero lands (K2 lost ~35 px of width to the
		# faster NM crumble during the push+jump), so the
		# absolute window is unreachable -- the hero steps off
		# at ~555 before ever seeing a grounded frame in it.
		# The live edge + 25 fires ~17 px before the step-off
		# point (edge+7.5) in both modes; the long drop to K5
		# (~187 px of travel) lands him on K5 from there.)
		if feet.x <= k2.position.x + 25.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 386.0) < 6.0 and feet.x < 500.0:
		# On K5: running jump left onto P2 (530). The x guard
		# is the mirror of the K7 branch above (feet 386 also).
		# (Fix round cycle 2: jump when within 25 px of the
		# LIVE left edge, not in the absolute [250,275] window
		# -- same class as the cycle-1 K2->K5 fix. K5 crumbles
		# while the hero crosses it, so in nightmare its live
		# left edge is already ~270 when he lands and he steps
		# off at ~278 before ever reaching 275. The live edge
		# + 25 fires ~17 px before the step-off (edge+7.5) in
		# both modes; the drop to P2 lands him on it from
		# there.)
		if feet.x <= k5.position.x + 25.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 530.0) < 6.0 and feet.x < 200.0:
		return _d18_seek_door(level, feet)
	_d18_air_dir = -1.0
	return {"dir": -1.0, "jump": false, "waiting": false}


func _d18_l089(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage D: push T1/T2/T3 right with gap jumps (phase 0),
	# jump B3 -> W2 to cross stub_trigger.x 930 (phase 1),
	# return left with gap jumps (phases 2-3), walk off B1's
	# left edge into the pit (phase 4 -- the door teleports and
	# the slabs expand on the feet-376 descent), run right on
	# P1 and jump to SL1 (phase 5), hop the slab gaps (phase 6,
	# star at (566,453) on the SL1 -> SL2 jump), land P2 and
	# seek the teleported door (phase 7). The slabs are fully
	# expanded by the time the hero jumps from P1 (the expand
	# runs 0.6 s from the pit descent; the fall + run take
	# ~0.9 s), so the P1 -> SL1 jump lands on the full slab.
	if not on_floor:
		return {"dir": _d18_air_dir, "jump": false, "waiting": false}
	var t1 := _d18_live_rect(Rect2(330, 192, 40, 48))
	var t2 := _d18_live_rect(Rect2(572, 192, 38, 48))
	var t3 := _d18_live_rect(Rect2(812, 192, 38, 48))
	if _d18_phase == 0:
		# Outbound: run right, pushing the tabs; the gap jumps
		# fire at feet-x windows (a jump may land on a tab's top
		# instead of the next B -- the feet.y ~192 branch below
		# hops off it to the next B, so both converge).
		if absf(feet.y - 192.0) < 6.0:
			if feet.x >= 450.0 and feet.x <= 470.0:
				_d18_air_dir = 1.0
				return {"dir": 1.0, "jump": true, "waiting": false}
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": false, "waiting": false}
		if t3.position.x >= 895.0:
			_d18_phase = 1
		elif feet.x >= 400.0 and feet.x <= 420.0 and t1.position.x >= 415.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		elif feet.x >= 640.0 and feet.x <= 660.0 and t2.position.x >= 655.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if _d18_phase == 1:
		# To W2: jump the B3 -> W2 gap (crossing 930, which fires
		# SL3's stub trigger); on W2, go to the return phase.
		if feet.x >= 952.0:
			_d18_phase = 2
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": false, "waiting": false}
		if feet.x >= 880.0 and feet.x <= 900.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if _d18_phase == 2:
		# Return: jump W2 -> B3, then drop to the return-across
		# phase once back on B3.
		if feet.x < 900.0:
			_d18_phase = 3
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": false, "waiting": false}
		# (Fix round, L089 regression fix, 03 Dec 2026: window
		# widened [960,980] -> [940,980]. The cycle-2 push
		# hysteresis (correct engine behaviour -- pushes run at
		# hero speed, R1) changed the phase-1 jump's landing:
		# the hero now lands on T3's top (~907) and reaches W2
		# at ~955, BELOW the old 960 floor -- running left from
		# there he moves AWAY from [960,980] and never enters
		# it, so he runs off W2's left edge (952) and falls
		# through the unexpanded-slab gap to the pit (4
		# identical deaths, t~3.95 s, x~833). W2's left edge
		# is 952, so [940,980] catches EVERY W2 landing (any
		# landing >= 952 starts inside it or enters it running
		# left); jumping left from anywhere on W2 lands on B3.)
		if feet.x >= 940.0 and feet.x <= 980.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if _d18_phase == 3:
		# Return across B3 -> B2 -> B1 with gap jumps; walk off
		# B1's left edge into the pit. The windows sit BEFORE
		# the tabs' faces: on the return the tabs are already
		# pushed (T2 at [662,700], T1 at [422,462]) and block
		# the hero at cx ~707 / ~469 -- the old windows
		# [680,700] / [440,460] lay past the block point, so
		# the hero wedged against T2's right face at cx 702.6
		# and never jumped. Jumping from ~740 / ~500 clears
		# the tab tops (feet ~188 < 192 at the tab edge).
		if feet.x < 230.0:
			_d18_phase = 4
			_d18_air_dir = 0.0
			return {"dir": 0.0, "jump": false, "waiting": false}
		if feet.x >= 730.0 and feet.x <= 750.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		if feet.x >= 490.0 and feet.x <= 510.0:
			_d18_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if _d18_phase == 4:
		# Walk off B1's left edge, then fall straight down onto
		# P1; once on P1 (feet.y ~530), go to phase 5. The hero
		# grounds on B1's lip at cx ~229 (his right edge still
		# overlaps B1 past x230), so dir 0 never drops him --
		# keep walking left (dir -1) until he is actually off,
		# but keep air_dir 0 so the fall is straight down onto
		# P1 [182,326] (air_dir -1 would drift him past its
		# left edge 182).
		if absf(feet.y - 530.0) < 6.0:
			_d18_phase = 5
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": false, "waiting": false}
		_d18_air_dir = 0.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if _d18_phase == 5:
		# On P1: run right, jump to SL1 (full slab by now).
		# Window [275,335]: jumping from 275 still lands on
		# SL1 [350,542] (275+97=372). The wide window matters
		# in nightmare mode, where P1 retracts at 215 px/s
		# (vs 140 normal) and retracts past the hero before
		# he reaches [320,335] -- he falls off P1 at ~t=7.10s
		# NM and dies on the SG spikes (crossing fix cycle 2).
		if feet.x >= 275.0 and feet.x <= 335.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		if feet.x > 350.0:
			_d18_phase = 6
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if _d18_phase == 6:
		# On the slabs (tops ~530, sinking slowly): hop the gaps
		# SL1 -> SL2 (star), SL2 -> SL3, SL3 -> P2.
		if feet.x >= 505.0 and feet.x <= 525.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		if feet.x >= 770.0 and feet.x <= 790.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		if feet.x >= 1010.0 and feet.x <= 1025.0:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		if feet.x > 1046.0:
			_d18_phase = 7
			return _d18_seek_door(level, feet)
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	return _d18_seek_door(level, feet)


func _d18_l090(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Stage E: the maze zigzag -- run left on M2 and walk off
	# its left edge, falling to M4 (D18-DATA-11: M3 is a visual
	# decoration, not a solid tab -- the official runs straight
	# through it at M2's level, so there is no M2 jump window
	# any more), walk off M4's RIGHT edge to M6, off M6's left
	# edge to M7, off M7's right edge to M8, off M8's left edge
	# to F1, run across the pit bridge onto F2 (star at
	# (1050,543) walk-collect on the F2 run), seek the door.
	# (Rev. 3.3 D18-14: the spine is one continuous rect -- the
	# old M5 ledge the driver walked onto is gone, so the driver
	# follows the spec S-route.)
	# The walk-off falls use air dir 0 (fall straight down --
	# any horizontal drift would miss the narrow landing below).
	# D18-DATA-9: there is NO pit jump -- the dense 30fps
	# measurement shows the bridge rising into the pit and the
	# hero running across at feet ~572-576 in both official
	# attempts. D18-15: the bridge trigger fires ONLY on the
	# rightward floor-run crossing of cx 850 (feet >= 500),
	# after a 0.20 s delay -- the wait at feet.x >= 880 below
	# IS the mechanism (the hero crosses 850 on the floor run,
	# waits for the rise, then crosses). The saw column
	# (enters 9.1 s) and the square saw (14.97 - 17.3 s) are not
	# on the win route (the win is ~5-6 s).
	if not on_floor:
		return {"dir": _d18_air_dir, "jump": false, "waiting": false}
	if absf(feet.y - 96.0) < 6.0:
		_d18_air_dir = -1.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 192.0) < 6.0:
		_d18_air_dir = 0.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if absf(feet.y - 288.0) < 6.0:
		_d18_air_dir = 0.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 388.0) < 6.0:
		_d18_air_dir = 0.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	if absf(feet.y - 482.0) < 6.0:
		_d18_air_dir = 0.0
		return {"dir": -1.0, "jump": false, "waiting": false}
	if absf(feet.y - 578.0) < 6.0:
		if feet.x >= 956.0:
			return _d18_seek_door(level, feet)
		# D18-DATA-9: cross only once the bridge is UP (live top
		# 578); until then approach the edge (which fires the
		# trigger) and wait there. The bridge rises in 0.15 s.
		var bridge := _d18_live_rect(Rect2(896, 578, 60, 48))
		var bridge_up := bridge.size.x > 0.0 and bridge.position.y <= 578.0
		if bridge_up:
			_d18_air_dir = 1.0
			return {"dir": 1.0, "jump": false, "waiting": false}
		if feet.x >= 880.0:
			_d18_air_dir = 0.0
			return {"dir": 0.0, "jump": false, "waiting": true}
		_d18_air_dir = 1.0
		return {"dir": 1.0, "jump": false, "waiting": false}
	_d18_air_dir = 0.0
	return {"dir": 0.0, "jump": false, "waiting": true}


func _d18_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L086" and lid != "L087" and lid != "L088" and lid != "L089" and lid != "L090":
		return {}
	# Harness mode has no runtime (no live door, no live crates),
	# so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L086":
		out = _d18_l086(level, feet, on_floor)
	elif lid == "L087":
		out = _d18_l087(level, feet, on_floor)
	elif lid == "L088":
		out = _d18_l088(level, feet, on_floor)
	elif lid == "L089":
		out = _d18_l089(level, feet, on_floor)
	else:
		out = _d18_l090(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15/D16/D17 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d18_last_tap < 0.15:
		jump = false
	if jump:
		_d18_last_tap = _elapsed
	out["jump"] = jump
	return out


# ---------------------------------------------------------------------------
# Door 19 (Push B, L091-L095) driver. Owns D19 levels end to end
# BEFORE the generic mover-ride check (same reason as D14-D18:
# the generic check would intercept a hero standing on a lift /
# popup / rise_slide / pit_fill and bypass the D19 driver).
# The 4 new kinds (lift / popup / rise_slide / pit_fill) are
# door-scoped to L091-L095 (D19-1). waiting=true while riding a
# lift so the no-progress counter does not kill a healthy ride
# (L095's lift-1 ride alone is ~11.5 s at 42 px/s; L094's lift
# rides are ~1.3 s each). The 0.15 s jump pulse is the D15-D18
# pattern (a held jump bunny-hops on landing).
# ---------------------------------------------------------------------------
func _d19_live_rect(rest: Rect2) -> Rect2:
	# The live rect of the platform whose rest rect is `rest`
	# (the D19 platforms move; `rect` is their rest rect).
	# Falls back to the rest rect with no runtime (harness
	# mode) or when the node is not found (the _d18_live_rect
	# pattern).
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return rest
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return rest
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return (pn as Object).call("live_rect")
	return rest


func _d19_seek_door(level: Dictionary, feet: Vector2) -> Dictionary:
	# Run toward the live door centre (runtime door_cx); the win
	# fires on overlap with the 36x54 trigger rect. The L094
	# door rides lift 6 (D19-3), so the live cx is essential
	# there (the _d18_seek_door pattern).
	var dcx := 0.0
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null:
			dcx = float(v)
	if dcx <= 0.0:
		dcx = float((level.get("door", {}) as Dictionary).get("x", 0.0))
	if absf(dcx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(dcx - feet.x), "jump": false, "waiting": false}


func _d19_l091(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L091: walkway left -> jump onto the rising rise_slide ->
	# ride it up -> jump left onto the ceiling-left -> run left
	# and walk off onto the lower floor -> run right over the
	# filled pit -> late jump (cx 880-910, before the retract
	# trigger at 920) to the lower-right floor -> door.
	var slide := _d19_live_rect(Rect2(568, 334, 144, 100))
	var fill := _d19_live_rect(Rect2(806, 244, 146, 190))  # rev. 3.9 D19-27 (rest rect).
	# Airborne: keep the jump's air direction (set at takeoff).
	if not on_floor:
		return {"dir": _d19_air_dir, "jump": false, "waiting": false}
	# On the filled pit block (feet ~530, cx in the pit span):
	# run right; jump right in the late window [880, 910].
	if feet.y > 500.0 and feet.y < 535.0 and feet.x > 806.0 and feet.x < 952.0:
		if feet.x >= 880.0 and feet.x <= 910.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		return {"dir": 1.0, "jump": false, "waiting": false}
	# On the lower floor (feet 532): run right toward the door
	# (collects the star at (600, 480) on the way).
	if feet.y > 525.0:
		# Mount the filled pit block: it sits 2 px above the
		# floor (top 530 vs 532), so the hero cannot step up --
		# he must hop onto it (a hop from cx 740-806 lands
		# 837-903 on the block). If the fill is not yet
		# descended (top < 529), wait at the pit edge instead
		# of falling in.
		if feet.x >= 740.0 and feet.x <= 806.0:
			if fill.position.y >= 529.0:
				_d19_air_dir = 1.0
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		return _d19_seek_door(level, feet)
	# On the ceiling-left (feet 244, cx < 566): run left to the
	# edge and walk off onto the lower floor (air_dir -1 drifts
	# the hero left past the big mass's left edge).
	if feet.y > 238.0 and feet.y < 250.0 and feet.x < 566.0:
		return {"dir": -1.0, "jump": false, "waiting": false}
	# Riding the rise_slide up (feet < 240, cx in the slide
	# span): position on its left half, then jump left onto the
	# ceiling-left once it has risen enough (top <= 170).
	if feet.y < 240.0 and feet.x >= 568.0 and feet.x <= 712.0:
		if slide.position.y <= 170.0 and feet.x <= 620.0:
			_d19_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
		if feet.x > 620.0:
			return {"dir": -1.0, "jump": false, "waiting": true}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On the walkway (feet 244, cx > 712): run left; when the
	# slide has started rising (top in [200, 244)) and the hero
	# is in range, jump left onto it. The window is ~58 px
	# (cx 722-780), ~14 frames -- it always hits.
	if feet.x >= 700.0 and feet.x <= 780.0 and slide.position.y < 244.0 and slide.position.y >= 200.0:
		_d19_air_dir = -1.0
		return {"dir": -1.0, "jump": true, "waiting": false}
	return {"dir": -1.0, "jump": false, "waiting": false}


func _d19_l092(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L092: run right, jump the G1 pit (96 px floor gap is the
	# P1 shaft, not G1), jump the P1 shaft at the very edge
	# (cx 418-429 -- the hero's shape overlaps the floor until
	# cx 429.5, so a takeoff at 429 lands 526 on the mid floor),
	# ride P2 up and jump right to the high floor. Boarding P1
	# (a short shaft jump) is a recovery only: ride it up and
	# jump right to the mid floor.
	var p2 := _d19_live_rect(Rect2(664, 482, 140, 194))
	if not on_floor:
		return {"dir": _d19_air_dir, "jump": false, "waiting": false}
	# On P2 (rising): run right; jump right once high enough
	# (feet <= 460, apex head 369 clears mass-4 bottom 334) and
	# far enough right (cx >= 690) to clear the shaft onto the
	# high floor (lands ~805-830).
	if feet.y < 478.0 and feet.x >= 660.0 and feet.x <= 804.0:
		if feet.y <= 460.0 and feet.x >= 690.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		return {"dir": 1.0, "jump": false, "waiting": true}
	# On P1 (recovery -- the shaft jump landed short): run right
	# and jump right once high enough (feet <= 460) to reach
	# the mid floor (lands ~585).
	if feet.y < 478.0 and feet.x >= 460.0 and feet.x <= 520.0:
		if feet.y <= 460.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		return {"dir": 1.0, "jump": false, "waiting": true}
	# On the high floor (feet 482, cx >= 806): seek the door
	# (collects the star at (600, 430) on the mid-floor run).
	if feet.x >= 806.0:
		return _d19_seek_door(level, feet)
	# Jump the P1 shaft (gap 422-518): takeoff cx 418-429 lands
	# 515-526 on the mid floor.
	if feet.x >= 418.0 and feet.x <= 429.0:
		_d19_air_dir = 1.0
		return {"dir": 1.0, "jump": true, "waiting": false}
	# Jump the G1 pit (gap 278-326): takeoff cx 250-270 lands
	# 347-367 on the second floor.
	if feet.x >= 250.0 and feet.x <= 270.0:
		_d19_air_dir = 1.0
		return {"dir": 1.0, "jump": true, "waiting": false}
	return {"dir": 1.0, "jump": false, "waiting": false}


func _d19_l093(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L093: run left, jumping the four 50 px gaps. Landings on
	# a risen popup ride it down (safe -- the popup re-arms
	# only after the hero leaves its zone, so it never re-fires
	# under a hero standing on its block). If a popup blocks the
	# run, jump left to land on it as it retracts.
	var pops: Array = [
		_d19_live_rect(Rect2(424, 290, 44, 98)),
		_d19_live_rect(Rect2(520, 290, 44, 98)),
		_d19_live_rect(Rect2(664, 290, 44, 98)),
		_d19_live_rect(Rect2(904, 290, 44, 98))]
	if not on_floor:
		return {"dir": _d19_air_dir, "jump": false, "waiting": false}
	# Riding a popup down (feet < 384, on a popup top): wait for
	# it to retract, then keep running left.
	if feet.y < 384.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Gap jumps (50 px gaps; takeoff windows 20 px, ~5 frames):
	# [950, 1000] at cx 1005-1025, [710, 760] at 765-785,
	# [470, 520] at 525-545, [230, 280] at 285-305.
	if feet.x >= 1005.0 and feet.x <= 1025.0:
		_d19_air_dir = -1.0
		return {"dir": -1.0, "jump": true, "waiting": false}
	if feet.x >= 765.0 and feet.x <= 785.0:
		_d19_air_dir = -1.0
		return {"dir": -1.0, "jump": true, "waiting": false}
	if feet.x >= 525.0 and feet.x <= 545.0:
		_d19_air_dir = -1.0
		return {"dir": -1.0, "jump": true, "waiting": false}
	if feet.x >= 285.0 and feet.x <= 305.0:
		_d19_air_dir = -1.0
		return {"dir": -1.0, "jump": true, "waiting": false}
	# Blocked by a risen popup ahead: jump left to land on it as it
	# retracts -- ONLY when the takeoff lands ON the 44 px popup.
	# A jump travels ~97 px, so the popup's right edge must be
	# 53-97 px left of the hero (takeoff - 97 inside the popup
	# span). The old 0-70 px window fired too close and the jump
	# overshot the popup into the gap (D19-FIX4, fix cycle 2:
	# L093 NM, hero at normal 606 vs R 564 landed at 509, in the
	# [470,520] gap, 4 deaths). The size.x > 0 guard excludes a
	# parked popup (live_rect() returns an empty rect at (0,0)).
	for pr in pops:
		if pr.size.x > 0.0 and pr.position.y < 380.0 and pr.position.x + pr.size.x >= feet.x - 97.0 and pr.position.x + pr.size.x <= feet.x - 53.0:
			_d19_air_dir = -1.0
			return {"dir": -1.0, "jump": true, "waiting": false}
	# Blocked by a risen popup AT the hero's face (its right edge
	# within 12 px): WAIT for it to retract instead of jumping --
	# from this close a jump overshoots the popup into the gap.
	# The popup re-arms only after the hero leaves its zone, so
	# once it retracts he runs straight over the parked popup.
	# (D19-FIX4, fix cycle 2.)
	for pr in pops:
		if pr.size.x > 0.0 and pr.position.y < 380.0 and pr.position.x + pr.size.x >= feet.x - 12.0 and pr.position.x + pr.size.x <= feet.x + 5.0:
			return {"dir": 0.0, "jump": false, "waiting": true}
	return _d19_seek_door(level, feet)


func _d19_l094(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L094: walk off the column tops into the lift gaps (steer
	# onto the lift centres while falling -- the fall is 384 px,
	# so a straight walk-off lands on the lift's left edge),
	# ride each lift up, jump the 50 px column gaps, ride lift 5
	# (two-phase + 0.2 s pause) up and step right onto C6 once
	# its top passes 126 -- lift 5 never latches, it exits the
	# frame (top_y -480, rev. 3.5 D19-10), so 120 is a step-off
	# threshold, not a latch point -- then walk onto lift 6 and
	# touch the risen door (the live door_cx follows lift 6,
	# D19-3). The lift-6 bursts fire from the G1/G3/G5 landings
	# (feet 578 in gaps 1/3/5).
	var l1 := _d19_live_rect(Rect2(232, 578, 46, 142))
	var l3 := _d19_live_rect(Rect2(616, 578, 46, 142))
	var l5 := _d19_live_rect(Rect2(1000, 578, 46, 480))
	if not on_floor:
		# Falling into a lift gap (feet > 300, so the column-gap
		# jump arcs -- feet never exceed 300 there -- are never
		# steered): steer onto the lift centre (G1 -> 255,
		# G3 -> 639, G5 -> 1023, +-5 px dead zone).
		if feet.y > 300.0:
			if feet.x >= 225.0 and feet.x <= 285.0:
				_d19_air_dir = 1.0 if feet.x < 250.0 else (-1.0 if feet.x > 260.0 else 0.0)
			elif feet.x >= 609.0 and feet.x <= 669.0:
				_d19_air_dir = 1.0 if feet.x < 634.0 else (-1.0 if feet.x > 644.0 else 0.0)
			elif feet.x >= 993.0 and feet.x <= 1053.0:
				_d19_air_dir = 1.0 if feet.x < 1018.0 else (-1.0 if feet.x > 1028.0 else 0.0)
		return {"dir": _d19_air_dir, "jump": false, "waiting": false}
	# On lift 6 or C7 (feet 194, cx >= 1146): the door is risen
	# -- seek it (the live door_cx follows lift 6).
	if feet.y > 190.0 and feet.y < 200.0 and feet.x >= 1146.0:
		return _d19_seek_door(level, feet)
	# Standing on / riding a lift (feet 194-578, cx in a lift
	# span -- the column tops are excluded by the span check):
	# wait until it reaches the top, then step right onto the
	# next column. Lift 5's step-off threshold (120) is above
	# the column tops, so it steps right at top <= 126 and falls
	# 74 px onto C6 -- the lift keeps rising past the threshold
	# to its exit (top_y -480, rev. 3.5 D19-10).
	if feet.y >= 194.0 and feet.y <= 578.0:
		var top := -1.0
		var dest := 194.0
		if feet.x >= 232.0 and feet.x <= 278.0:
			top = l1.position.y
		elif feet.x >= 616.0 and feet.x <= 662.0:
			top = l3.position.y
		elif feet.x >= 1000.0 and feet.x <= 1046.0:
			top = l5.position.y
			dest = 120.0
		if top >= 0.0:
			if top <= dest + 6.0:
				_d19_air_dir = 1.0
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
	# On a column top (feet 194) or the floor (feet 578): run
	# right; jump the 50 px column gaps G2 (422-472) at cx
	# 400-420 and G4 (806-856) at cx 785-805. air_dir is reset
	# to 0 here so a walk-off falls straight down until the
	# steering (feet > 300) takes over -- a stale +1 would drift
	# the hero past the lift onto the floor.
	if feet.y > 190.0 and feet.y < 200.0:
		if feet.x >= 400.0 and feet.x <= 420.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		if feet.x >= 785.0 and feet.x <= 805.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
	_d19_air_dir = 0.0
	return {"dir": 1.0, "jump": false, "waiting": false}


func _d19_l095(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L095 (rev. 3.3, D19-FIX1 corrected): ride lift 1 up (~11.5 s
	# at 42 px/s) to the top mass, walk right onto lift 2, ride it
	# down and jump right onto the ledge at (890, 286) once lift 2
	# is near the bottom of its descent (feet >= 296 -- the official
	# jumps at feet ~306). Wait on the ledge until lift 2 has
	# descended clear below it (live top >= 380), then walk left off
	# the ledge and fall straight (air_dir 0) back onto lift 2 --
	# it descends CONTINUOUSLY at 42 px/s to the floor (top_y 580;
	# it does NOT return -- the rising object in the video is a
	# separate disc, not lift 2, DESIGN-SPEC rev. 3.3 §2E). Ride
	# lift 2 to the floor (live top >= 570), walk right onto the
	# floor strip, then seek the door. (Rev. 3.2's route -- wait for
	# lift 2 to return to rest, walk off the ledge and drift right
	# down the open shaft -- is WRONG: the hero slides down the
	# ledge face and the floor-strip face and dies in the pit.
	# The corrected route never falls down the open shaft.)
	var l1 := _d19_live_rect(Rect2(376, 580, 142, 140))
	var l2 := _d19_live_rect(Rect2(714, 96, 138, 144))  # rev. 3.9 D19-26 (rest rect).
	if not on_floor:
		return {"dir": _d19_air_dir, "jump": false, "waiting": false}
	# On the ledge (feet ~286, cx in [844, 912] -- the hero's
	# 15 px body overlaps the ledge [855, 904] with cx down to
	# ~848 at the left edge): wait until lift 2 has descended
	# below the ledge (live top >= 380), then walk left off it
	# and fall straight onto lift 2 (air_dir 0 -- drifting left
	# or right here misses lift 2 or the floor strip).
	if feet.y > 280.0 and feet.y < 292.0 and feet.x >= 844.0 and feet.x <= 912.0:
		if l2.position.y >= 380.0:
			_d19_air_dir = 0.0
			return {"dir": -1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On lift 2, second ride (feet >= 340 -- landed back on it
	# from the ledge): ride it to the floor (live top >= 570),
	# then walk right onto the floor strip.
	if feet.y >= 340.0 and feet.y < 580.0 and feet.x >= 714.0 and feet.x <= 852.0:
		if l2.position.y >= 570.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On lift 2, first ride (feet 100-338): wait until near the
	# jump point (feet >= 296 -- the ledge is latched at 286 by
	# then: it starts descending when the hero's feet cross 280
	# and covers 86 px at 160 px/s in 0.54 s), then jump right
	# onto it (lands ~880, on the ledge).
	if feet.y > 100.0 and feet.y < 340.0 and feet.x >= 714.0 and feet.x <= 852.0:
		if feet.y >= 296.0:
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": true, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On lift 1 (rising, feet 98-580): wait until it is near the
	# top (top <= 105), then walk right onto the top mass. First,
	# walk to the lift's centre (x >= 430) while riding: boarding
	# at the left edge (x ~379) is a 1-frame race -- if the lift
	# rises ~1 px before the floor snap catches the hero, its left
	# face shoves him off and he falls back to the floor while the
	# lift rises without him (full-run death: feet lagged l1top by
	# 0.8 px at t=1.30, off at t=1.60, shaft death at t=12.73).
	# At the centre the top carries him reliably. The centre-walk
	# only applies while actually ON the lift (feet ~= l1top):
	# standing on the floor under a risen lift (feet ~580, l1top
	# high) must WAIT, never walk right into the open shaft.
	if feet.y > 95.0 and feet.y <= 580.0 and feet.x >= 376.0 and feet.x <= 518.0:
		if absf(feet.y - l1.position.y) < 5.0 and feet.x < 430.0:
			return {"dir": 1.0, "jump": false, "waiting": false}
		if l1.position.y <= 105.0:
			# Rev. 3.9 D19-26: the top mass now sits 2 px ABOVE
			# lift 1 (mass top y96 vs lift top y98), so walking
			# right off the lift is blocked at the mass face
			# (the hero stalls at x512). Hop right from the
			# lift's right edge (cx >= 500) onto the mass — the
			# jump lands ~x550-600 on it. The mass -> lift 2
			# step stays flush (both tops y96).
			if feet.x >= 500.0:
				_d19_air_dir = 1.0
				return {"dir": 1.0, "jump": true, "waiting": false}
			_d19_air_dir = 1.0
			return {"dir": 1.0, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Otherwise (floor, top mass, mid masses): run right to the
	# door. Walking right steps onto lift 1 / lift 2 (flush
	# tops) and off lift 2's right edge onto the floor strip
	# (lift 2 at the floor is flush with it, top 580).
	# Collects the star at (300, 542) on the opening floor run.
	return _d19_seek_door(level, feet)

func _d19_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L091" and lid != "L092" and lid != "L093" and lid != "L094" and lid != "L095":
		return {}
	# Harness mode has no runtime (no live door, no live lifts),
	# so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L091":
		out = _d19_l091(level, feet, on_floor)
	elif lid == "L092":
		out = _d19_l092(level, feet, on_floor)
	elif lid == "L093":
		out = _d19_l093(level, feet, on_floor)
	elif lid == "L094":
		out = _d19_l094(level, feet, on_floor)
	else:
		out = _d19_l095(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15/D16/D17/D18 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d19_last_tap < 0.15:
		jump = false
	if jump:
		_d19_last_tap = _elapsed
	out["jump"] = jump
	return out


# ---------------------------------------------------------------------------
# Door 20 (Levers, L096-L100) driver. Owns D20 levels end to end
# BEFORE the generic mover-ride check (same reason as D14-D19:
# the generic check would intercept a hero standing on a lever
# and bypass the D20 driver). The 5 new kinds (lever_slab /
# lever_rotor / lever_square / lever_bridge / lever_swing) are
# door-scoped to L096-L100 (D20-1). waiting=true while waiting
# for a lever (the slab's sweep, a rotor's ride, the square's
# rock, the bridge's drop) so the no-progress counter does not
# kill a healthy wait. The 0.15 s jump pulse is the D15-D19
# pattern (a held jump bunny-hops on landing).
# Mirror-aware: every rest rect is read from the (mirrored)
# level dict, never hardcoded -- in nightmare mode the level
# dict is already mirrored, so the drivers mirror with it.
# ---------------------------------------------------------------------------
func _d20_plat(level: Dictionary, kind: String, part: String = "", bar_index: int = -999) -> Rect2:
	# The rest rect of the platform entry of `kind` in the
	# level dict (optionally filtered by `part` for
	# lever_square, or by `bar_index` for lever_swing).
	# Returns an empty rect when not found.
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) != kind:
			continue
		if part != "" and str((p as Dictionary).get("part", "")) != part:
			continue
		if bar_index != -999 and int((p as Dictionary).get("bar_index", -999)) != bar_index:
			continue
		return Rect2(float((p as Dictionary).get("x", 0.0)), float((p as Dictionary).get("y", 0.0)), float((p as Dictionary).get("w", 0.0)), float((p as Dictionary).get("h", 0.0)))
	return Rect2()


func _d20_rotors(level: Dictionary) -> Array:
	# The rest rects of ALL lever_rotor entries in the level
	# dict, sorted by x ascending. (D20-FIX3: the rewritten
	# _d20_l097 needs the whole set; _d20_plat returns one.)
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) != "lever_rotor":
			continue
		out.append(Rect2(float((p as Dictionary).get("x", 0.0)), float((p as Dictionary).get("y", 0.0)), float((p as Dictionary).get("w", 0.0)), float((p as Dictionary).get("h", 0.0))))
	out.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	return out


func _d20_live_rect(rest: Rect2) -> Rect2:
	# The live rect of the platform whose rest rect is `rest`.
	# Falls back to the rest rect with no runtime (harness
	# mode) or when the node is not found (the _d19_live_rect
	# pattern).
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return rest
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return rest
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return (pn as Object).call("live_rect")
	return rest


func _d20_live_angle(rest: Rect2) -> float:
	# The live angle (degrees) of the lever whose rest rect is
	# `rest` (slab sweep / rotor rotation / square rock / swing
	# tilt). Falls back to the rest angle: -90 for the slab
	# (vertical at load), 0 for everything else.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return -90.0 if rest.position.y == 0.0 and rest.size.x < 200.0 else 0.0
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return 0.0
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return float((pn as Object).call("d20_live_angle"))
	return 0.0


func _d20_live_state(rest: Rect2) -> int:
	# The live state of the lever whose rest rect is `rest`
	# (0 = at rest / untriggered). Falls back to 0.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return 0
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return 0
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return int((pn as Object).call("d20_live_state"))
	return 0


func _d20_swing_far_x(dir: float) -> float:
	# The furthest live centre x of the six lever_swing bars in
	# the given direction (+1 = max x, -1 = min x). The hubs-only
	# entry (bar_index -1) is skipped. Falls back to the stack
	# centre (no runtime / harness mode). Used by the L100 driver
	# to know when the walkway has formed past the stack.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return 138.0 if dir > 0.0 else 1142.0
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return 138.0 if dir > 0.0 else 1142.0
	var best := 0.0 if dir > 0.0 else 1280.0
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		if str((pn as Object).get("kind")) != "lever_swing":
			continue
		if int((pn as Object).get("d20_sw_bar_index")) < 0:
			continue
		var lr: Rect2 = (pn as Object).call("live_rect")
		if dir > 0.0:
			best = maxf(best, lr.get_center().x)
		else:
			best = minf(best, lr.get_center().x)
	return best

func _d20_seek_door(level: Dictionary, feet: Vector2) -> Dictionary:
	# Run toward the live door centre (runtime door_cx); the win
	# fires on overlap with the 36x54 trigger rect (the
	# _d19_seek_door pattern).
	var dcx := 0.0
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null:
			dcx = float(v)
	if dcx <= 0.0:
		dcx = float((level.get("door", {}) as Dictionary).get("x", 0.0))
	if absf(dcx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(dcx - feet.x), "jump": false, "waiting": false}


func _d20_l096(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L096: wait at spawn while the slab sweeps down from -90
	# deg, then run left (right in nightmare) to the door. The
	# run starts once the slab has swept 65 deg from rest
	# (theta -25 deg normal, -155 deg mirrored) -- the hero
	# arrives at the door at theta ~-3 deg, before the slab
	# reaches +18 deg. The crush rule (head-centre in the long
	# arm) never fires on this timing: the head-centre stays
	# outside the slab for the whole run.
	var slab := _d20_plat(level, "lever_slab")
	var ang := _d20_live_angle(slab)
	if not on_floor:
		return {"dir": _d20_air_dir, "jump": false, "waiting": false}
	# Degrees swept from rest (-90 deg): normal sweeps up
	# (+25.1 deg/s), mirrored sweeps down (-25.1 deg/s).
	var swept := ang + 90.0 if slab.position.x < 640.0 else -90.0 - ang
	if swept < 65.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return _d20_seek_door(level, feet)


func _d20_l097(level: Dictionary, feet: Vector2, _dt: float) -> Dictionary:
	# Lever B (rotor): three bars, trigger step-on, omega
	# [-11, +13, +51] deg/s. Route: spawn ledge -> bar 0 ->
	# bar 1 -> bar 2 -> door ledge.
	# D20-FIX3 (05 Dec 2026): do NOT ride the far bar's
	# rotation to exit. The v1 driver waited for ~150 deg of
	# rotation (the hero was carried over the pivot and fell
	# off the far end, x1131 t=6.5 s) and the v2 driver fired
	# at ~75 deg (the hero was launched from x950/y450 and
	# fell short of the ledge, x1202 t=6.8 s). The robust
	# route is to run across bar 2 and hop onto the door
	# ledge from its far end, exactly like the bar-to-bar
	# hops: bar 2 has rotated only ~11 deg by the time the
	# hero reaches its far end (~1.1 s after boarding), its
	# end is ~32 px low, and a hop from there lands on the
	# ledge (top y480). The official hero rides the rotation
	# and is flung; the hop is the same door, a shorter road.
	var rotors: Array = _d20_rotors(level)
	if rotors.is_empty():
		return {"dir": 0.0, "jump": false, "waiting": false}
	var door: Dictionary = level.get("door", {})
	var door_cx := float(door.get("x", 0))
	var toward := 1.0 if door_cx > feet.x else -1.0
	# On the door ledge (the far end, past the far bar's rest
	# rect): seek the door.
	var far: Rect2 = rotors[0] as Rect2
	if toward > 0.0:
		for rb in rotors:
			if (rb as Rect2).end.x > far.end.x:
				far = rb as Rect2
	else:
		for rb in rotors:
			if (rb as Rect2).position.x < far.position.x:
				far = rb as Rect2
	if feet.y > 470.0 and feet.y < 490.0:
		if (toward > 0.0 and feet.x > far.end.x - 10.0) or (toward < 0.0 and feet.x < far.position.x + 10.0):
			return _d20_seek_door(level, feet)
	# Hop from EVERY bar's far end (in the door direction)
	# onto the next surface. The bars rotate once boarded,
	# so by the time the hero reaches a bar's far end it has
	# drooped ~15-46 px below the next bar's near end -- he
	# cannot step up, he must hop (a hop from within 30 px
	# of the far end lands ~97 px on, well onto the next
	# surface). The far end is read from the REST rects (the
	# ends barely move in x as they droop).
	for rb in rotors:
		var far_end := (rb as Rect2).end.x if toward > 0.0 else (rb as Rect2).position.x
		if feet.y > 440.0 and feet.y < 530.0 and absf(feet.x - far_end) <= 30.0:
			# Only hop from the bar the hero is actually on
			# (his feet are inside this bar's rest span).
			if feet.x >= (rb as Rect2).position.x - 10.0 and feet.x <= (rb as Rect2).end.x + 10.0:
				_d20_air_dir = toward
				return {"dir": toward, "jump": true, "waiting": false}
	# Otherwise run toward the door. (The bars' tops are 2 px
	# below the ledge tops, so the hero walks off the ledge
	# onto the first bar.)
	return {"dir": toward, "jump": false, "waiting": false}

func _d20_l098(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L098: run toward the door on the spawn ledge (the ramp
	# appears as the hero approaches), walk up the ramp, jump
	# onto the square's near top corner, ride the square to its
	# far edge, then jump onto the shelf (which extends from
	# the door-side mass) and run to the door.
	var square := _d20_plat(level, "lever_square", "square")
	var shelf := _d20_plat(level, "lever_square", "shelf")
	var ramp := _d20_plat(level, "lever_square", "ramp")
	var door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var toward := 1.0 if door_x > feet.x else -1.0
	var sq_cx := square.get_center().x
	var sq_ang := _d20_live_angle(square)
	var shelf_live := _d20_live_rect(shelf)
	if not on_floor:
		return {"dir": _d20_air_dir, "jump": false, "waiting": false}
	# On the shelf / door ledge (feet ~384, past the square's
	# far edge): run to the door.
	if (toward > 0.0 and feet.x > square.end.x) or (toward < 0.0 and feet.x < square.position.x):
		if feet.y > 378.0 and feet.y < 390.0:
			return _d20_seek_door(level, feet)
	# On the square (feet in its REST rect, above the
	# ledges): wait at the square's CENTRE until the shelf
	# is close, then hop toward it from wherever the square's
	# rotation has carried the hero. D20-FIX6 (05 Dec 2026):
	# the exit must happen during the ROCKING phase (the
	# first 10.94 s). The v3 driver waited for the shelf to
	# reach x1004 (200 px) AND a near-level angle, which
	# opens only after the square starts SPINNING (10.94 s)
	# -- and the hero cannot survive the spin at the centre
	# (he is embedded in the rotating square and ejected,
	# crossing probe: death at x579, t=15.5 s). The official
	# hero jumps at t_rel ~16.7 s from a TILTED spinning
	# square (angle ~67 deg), i.e. the hop is boosted by the
	# rotation (DATA-6), not a level jump. So the window is
	# now: the shelf within 220 px of the square's far edge
	# (reached ~11.9 s after the trigger, just into the
	# spin). D20-FIX14 (05 Dec 2026): with the D20-BOOST
	# the hop travels ~219 px, so 220 px is enough -- the
	# 165 px window opened too late (15.9 s) for the
	# centre-hold to survive (dies 15.5 s).
	# NO angle requirement -- the hop fires from the hero's
	# current spot on the square, and the rotation + the hop
	# carry him onto the shelf. The far edge is the REST
	# rect's edge (D20-FIX4).
	# D20-SPEC-FIX2 (05 Dec 2026, spec-fix cycle 2): the
	# on-square test admitted only the REST rect +/-10 px
	# (feet.x <= 814 normal), while the far-side jump test
	# below requires feet.x > 820 and the corner hold is
	# far_edge + 35 = 839 -- mutually exclusive, so the exit
	# jump could NEVER fire (SF4: 0 jump intents in 8/8
	# attempts on the cycle-1 tree). The hero holds and jumps
	# from the LIFTED corner of the tilted square, whose feet
	# reach ~60 px past the rest edge (corner x up to ~858
	# while lifted, feet.y < 330), so the test is widened to
	# +/-60 px. The ramp jump still fires first (at
	# feet.x ~376, |x - ramp_end| <= 30), so the wider lower
	# bound cannot catch the ramp walker.
	if feet.x >= square.position.x - 60.0 and feet.x <= square.end.x + 60.0 and feet.y < 380.0:
		var far_edge := square.end.x if toward > 0.0 else square.position.x
		var shelf_edge := shelf_live.position.x if toward > 0.0 else shelf_live.end.x
		# D20-FIX15 (05 Dec 2026): the 220 px window fires
		# but the hero lands UNDER the shelf (he reaches its
		# x at y~550-770, below its top y384). The official
		# hop is a normal jump (243 px/s, 169 px in 0.7 s)
		# from the square's LIFTED corner (takeoff x839,
		# y316 -- 74 px above the rest top), not from the
		# far edge (x803, y242). From y316 the fall to y384
		# takes 0.7 s, travelling 170 px to the shelf. So
		# the jump must fire only when the hero is lifted
		# (feet y < 330) AND far right (feet x > 820) --
		# i.e. standing on the tilted corner -- as well as
		# the shelf being within 220 px. The D20-BOOST
		# (vertical surface velocity) is still applied.
		# D20-SPEC-FIX1 (05 Dec 2026, rev. 3.1 / DATA-13): the
		# 220 px window fires too early — with the corrected shelf
		# law (15 px/s from the first rocking extremum, cap x952)
		# the shelf is still at ~1000-1024 when the window opens,
		# and the hop (frozen jump ~113-134 px from the lifted
		# corner, with the D20-BOOST) lands UNDER it (crossing
		# probe: deaths at x1046-1075). The jump must fire only
		# when the shelf edge is within the hop's reach from the
		# hero's CURRENT position (130 px): shelf_edge <=
		# feet.x + 130 (normal) / shelf_edge >= feet.x - 130
		# (nightmare). The far-side test is mirror-aware too
		# (feet.x > 820 normal / feet.x < 460 nightmare,
		# 460 = 1280-820): the old hardcoded feet.x > 820 could
		# never fire in nightmare, so the NM hero never jumped
		# and fell off the left edge instead (crossing probe:
		# NM deaths at x232.9, t=13.82).
		var far_side_ok := (feet.x > 820.0) if toward > 0.0 else (feet.x < 460.0)
		# D20-SPEC-FIX3 (05 Dec 2026, spec-fix cycle 2): reach
		# 130 -> 120 px. The hop lands ~120-125 px from takeoff,
		# so 130 fired while the shelf was still out of reach;
		# 120 fires only once the shelf edge is inside the hop's
		# actual landing, ~0.7 s later (shelf ~10 px further
		# left = ~10 px more landing margin). Reachable only
		# because the -53 spin (D20-DATA-14 closure, same cycle)
		# lifts the corner instead of dropping it, so the hero
		# is still on the square when the window opens.
		var reach_ok := (shelf_edge <= feet.x + 120.0) if toward > 0.0 else (shelf_edge >= feet.x - 120.0)
		if reach_ok and feet.y < 330.0 and far_side_ok:
			_d20_air_dir = toward
			return {"dir": toward, "jump": true, "waiting": false}
		# D20-SPEC-FIX4 (05 Dec 2026, spec-fix cycle 3, SF6): SPIN
		# HOPS + TIMED CORNER APPROACH. The official hero does NOT
		# ride the spin glued to the square: he JUMPS during the
		# spin (SF6 fresh video measurement — big lift vt 102.8-
		# 103.57, apex feet 118 in 720, +86 px right; hop 4 vt
		# 104.23-104.77, +86 px right; both ACTIVE jumps against
		# the surface's leftward carry, vx opposite to the surface
		# velocity). Ours stays glued (D20-STICK) and is carried
		# left off the edge at t~14.3, 1.5 s before the shelf
		# reaches the 120-window (SF4 baseline re-verified this
		# cycle: 0 exit intents in 8/8 attempts). The first hop
		# shape (cycle 3, SF4 h1) proved the hops work — 3 hops
		# carry the hero 616 -> 696 -> 808 -> corner 820 — but
		# rushing to the corner at t~13.9 strands him there
		# while the shelf is still at ~1003: the square rotates
		# to -90 deg and the surface drops away under him at
		# t=14.00 (X384 t=14.37 x=906.7, shelf 996.2). The
		# official hero arrives at the corner only 0.23 s before
		# takeoff (hop 4 lands 806 at vt 104.77, takeoff vt
		# 105.0, shelf already at max_left 952), so the approach
		# must be TIMED to the shelf, not rushed. Two phases:
		# (1) STATION-KEEP while the shelf is far (shelf_edge
		# >= 975 / <= 305): hold near the centre (the always-
		# covered disc) and hop right only when drifted left of
		# 600 / 680 — the hop cancels the spin's leftward carry
		# (~140 px/s on the ground) without advancing to the
		# corner. (2) CORNER APPROACH once the shelf is close
		# (shelf_edge < 975 / > 305): hop while left of 780 /
		# 500, then run to the corner hold (far_edge + 35) and
		# take the exit jump the moment reach_ok fires — the
		# shelf parks at max_left 952, so arriving late is free
		# and the corner wait is ~0. A hop travels 30-60 px, so
		# hopping past 780 risks landing past the square's right
		# edge into the pit; inside 780 the corner hold's run
		# covers the last 60 px.
		var spin_started := (shelf_edge < 1024.0) if toward > 0.0 else (shelf_edge > 256.0)
		# D20-FIX31 (fix round 1 cycle 3, 05 Dec 2026): approach
		# threshold 975 -> 970 -> 965 (NM 305 -> 310 -> 315). The F-M2 rocking
		# correction negated the extrema, so the spin now starts
		# from the last MAXIMUM (+12.6 deg) instead of -12.6 deg:
		# the spin phase shifts +25.2 deg (0.48 s) relative to the
		# shelf clock, and the hero is LAUNCHED off the square at
		# the same spin angle (-139 deg) 0.48 s later -- landing
		# back at (709,254) with the shelf already at 974, 1 px
		# past the old 975 threshold, so the driver hopped him
		# straight from the landing spot (709) toward a shelf 265
		# px away (unreachable; death x1018, t=18.0 s) instead of
		# walking back to the centre first (the old-rocking run
		# landed with the shelf at 980, walked back, then
		# approached -- PASS 18.93 s). 970 restores that order:
		# at the landing the shelf is 974 > 970, so he walks
		# back to the centre hold, and the staged approach hops
		# begin only once the shelf passes 970 (~0.33 s later).
		# CYCLE 3b: 970 -> 965. The 970 walk-back worked, but the hop
		# then fired at ~17.0 s (square -181 deg), 20 deg before the
		# old run's successful hop angle (-201.6 deg), and landed on
		# no face (death 18.67 x1039). 965 delays the hop to ~17.4 s
		# (square ~-205 deg), matching the old hop's spin phase.
		# The shelf law, spin rate and rocking table are
		# untouched (all video-pinned); only the driver's
		# approach clock moves 5 px (0.33 s).
		var approach_started := (shelf_edge < 965.0) if toward > 0.0 else (shelf_edge > 315.0)
		if spin_started and not far_side_ok:
			if approach_started:
				var hop_limit_ok := (feet.x < 780.0) if toward > 0.0 else (feet.x > 500.0)
				if hop_limit_ok:
					_d20_air_dir = toward
					return {"dir": toward, "jump": true, "waiting": false}
			else:
				var keep_hop := (feet.x < 600.0) if toward > 0.0 else (feet.x > 680.0)
				if keep_hop:
					_d20_air_dir = toward
					return {"dir": toward, "jump": true, "waiting": false}
		# Window closed: TWO-PHASE hold. D20-FIX10
		# (05 Dec 2026): the debug probe (hero placed on the
		# square, no input) shows the rocking carries the hero
		# LEFT and down -- he drifts to x456 and falls off the
		# left edge at t=13.5 s, i.e. the rotation works
		# AGAINST the exit (the shelf is on the right). The
		# centre survives the rocking (the driver corrects the
		# drift back), but a centre jump falls short: from
		# x806 the hero travels only ~134 px in the ~0.5 s
		# before he falls below the shelf's top (death at
		# x1061, t=16.1 s, over the shelf but 380 px below
		# it). The exit needs the hero on the square's RIGHT
		# side, where the spin lifts him (counterclockwise:
		# the right side moves up), so the hop gets extra
		# airtime. But holding out at 100 px during the
		# ROCKING flings him off (FIX8: death at x1005,
		# t=4.5 s). So: hold at the centre while the shelf is
		# still far, then move to the right side once the spin
		# has started, and take the hop from there. D20-
		# SPEC-FIX4 (cycle 3) refines the timing: the corner
		# move waits until the shelf is close (approach_started,
		# shelf < 975 / > 305) and the spin is survived by
		# station-keep hops — rushing to the corner at t~13.9
		# strands him while the shelf is still at ~1003.
		var hold_x := sq_cx
		if approach_started:
			# D20-FIX17 (05 Dec 2026): hold at the corner
			# (far edge + 35, x~839), not the rest far edge
			# (799). The takeoff is from the lifted corner
			# (x839, y316); holding at 799 caps the hero 40 px
			# short, and the hop lands 40 px short of the
			# shelf. The corner is a point on the tilted
			# square, so the hero runs toward it and the
			# rotation carries him onto it; the D20-STICK
			# floor_constant_speed keeps him on the square
			# while he runs there.
			hold_x = far_edge + toward * 35.0
		var hold_dir := 1.0 if hold_x > feet.x else -1.0
		# D20-FIX32 (fix round 1 cycle 3, 05 Dec 2026): the corner
		# hold needs a 5 px deadband, not 20 px. The exit jump
		# needs reach_ok (shelf 952 <= feet.x + 120, i.e. feet.x
		# >= 832) and the corner hold is 839 -- a 7 px margin,
		# smaller than the 20 px deadband, so the driver called
		# 825 "at the hold" and waited while the spinning square
		# (to -268 deg) dropped the hero (death 19.68 x1058).
		# With 5 px he keeps walking right to 839, inside the
		# reach window. The centre hold keeps 20 px.
		var hold_tol := 5.0 if approach_started else 20.0
		if absf(feet.x - hold_x) > hold_tol:
			return {"dir": hold_dir, "jump": false, "waiting": true}
		return {"dir": 0.0, "jump": false, "waiting": true}
	# On the ramp (feet between the ledge and the square top):
	# run toward the door; at the ramp's far end, jump onto
	# the square's near top corner.
	if feet.y < 380.0 and feet.y > 230.0 and feet.x >= ramp.position.x - 10.0 and feet.x <= ramp.end.x + 10.0:
		var ramp_end := ramp.end.x if toward > 0.0 else ramp.position.x
		if absf(feet.x - ramp_end) <= 30.0:
			_d20_air_dir = toward
			return {"dir": toward, "jump": true, "waiting": false}
		return {"dir": toward, "jump": false, "waiting": false}
	# On the spawn ledge: run toward the door (the ramp
	# appears once the hero's cx passes its trigger).
	return {"dir": toward, "jump": false, "waiting": false}


func _d20_l099(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L099: run toward the shaft on the top floor (crossing
	# the bridge trigger on the way), wait by the shaft until
	# the bridge bar has slid in and dropped, cross it to the
	# far top floor, run to the far end and walk off onto the
	# bottom floor, then run to the door.
	var bridge := _d20_plat(level, "lever_bridge")
	var br := _d20_live_rect(bridge)
	var target_cx := 634.0
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "lever_bridge":
			target_cx = float((p as Dictionary).get("slide_target_cx", 634.0))
			break
	var door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	# The top-floor direction is AWAY from the spawn (toward
	# the far end), NOT toward the door: after crossing the
	# bridge the door is behind the hero (he must keep going
	# to the far end and drop). Normal spawn (1068,240) is
	# right, so the far direction is left; mirrored spawn
	# (212,240) is left, so it is right.
	var spawn_x := float((level.get("spawn", {}) as Dictionary).get("x", 0.0))
	var top_dir := -1.0 if spawn_x > 640.0 else 1.0
	if not on_floor:
		return {"dir": _d20_air_dir, "jump": false, "waiting": false}
	# On the bottom floor (feet ~530): run to the door.
	if feet.y > 520.0:
		return _d20_seek_door(level, feet)
	# On the far top floor (past the shaft, away from spawn):
	# run to the far end and walk off onto the bottom floor.
	var past_shaft := (top_dir < 0.0 and feet.x < target_cx - 100.0) or (top_dir > 0.0 and feet.x > target_cx + 100.0)
	if past_shaft and feet.y > 230.0 and feet.y < 250.0:
		return {"dir": top_dir, "jump": false, "waiting": false}
	# On the spawn-side top floor: if the bridge has dropped
	# (its top is at floor level and its centre is at the
	# slide target), run across it; otherwise run to the wait
	# position by the shaft (70 px from the target, spawn
	# side) and wait.
	var dropped := br.position.y >= 240.0 and absf(br.get_center().x - target_cx) < 30.0
	if dropped:
		return {"dir": top_dir, "jump": false, "waiting": false}
	var wait_x := target_cx - top_dir * 70.0
	if absf(feet.x - wait_x) > 20.0:
		return {"dir": signf(wait_x - feet.x), "jump": false, "waiting": false}
	return {"dir": 0.0, "jump": false, "waiting": true}


func _d20_l100(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L100: wait on the stack until the bars have spread into a
	# walkway, run along the bottom toward the climb side, climb
	# the bar staircase (jumping bar to bar), then run along
	# the top to the door. The climb side is opposite the door
	# (the door is left, the climb is right; mirrored in
	# nightmare). The bars follow the hero, so the driver only
	# needs to keep moving toward the door along the route.
	# D20-FIX19 (fix cycle 2, 05 Dec 2026): WAIT on the stack
	# until the walkway is formed. The bars trigger 0.3 s after
	# step-on and move at <=243 px/s, so the hero reaches the
	# stack's end (x276) at 0.69 s before the furthest bar is in
	# place -- he walks off and falls (crossing probe: 4 deaths
	# at x287, t=1.15 s). Wait until the furthest bar is past
	# x400 (normal) / x880 (NM); a bar centred there spans back
	# over the stack's end, so the walkway is continuous.
	# D20-FIX24 (fix cycle 2, 05 Dec 2026): CLIMB before
	# drifting to the door (see also FIX25: vertical jumps). The old driver jumped toward the
	# door whenever near the climb side, even at feet.y ~390 --
	# the top run is at y252, 138 px above, and a 57 px jump
	# cannot reach it, so he drifted left into open air and
	# fell (crossing probe: deaths at x415, t~6 s). Now: while
	# on the climb and feet.y >= 320, jump UP staying near the
	# climb (dir toward climb_x); only once feet.y < 320 (near
	# the top) jump toward the door onto the top run.
	var door_x := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var door_left := door_x < 640.0
	var climb_x := 1100.0 if door_left else 180.0
	if not on_floor:
		return {"dir": _d20_air_dir, "jump": false, "waiting": false}
	# On the top run (feet < 280): run to the door.
	# D20-FIX27 (fix cycle 2, 05 Dec 2026): the top-run branch
	# must only fire when he is actually ON the top run (y252).
	# The old threshold (y < 400) also caught him at y311-360,
	# still on a diagonal bar BELOW the top run; running left
	# there just walked him off the diagonal's end into open
	# air (crossing probe: deaths at x319, t~5.8 s). In the
	# transition band (y280-400) JUMP toward the door: from
	# y~311 a 57 px jump reaches the top-run bars at y252, and
	# a bar is above him there (the bars follow his route-s,
	# which is already on the top segment).
	if feet.y < 280.0:
		# D20-FIX29 (fix cycle 2, 05 Dec 2026): WAIT for the
		# walkway to extend ahead. The bars move at <=243 px/s
		# (the frozen track law) -- the SAME speed as the hero --
		# so when he sprints left they can never catch up to
		# their targets ahead of him: the leftmost bar lags ~150
		# px behind, he outruns the walkway and falls off its
		# front edge (TOPRUN log: at x213 the leftmost bar is
		# still at x360, he is past its left edge x220 and
		# airborne). Wait (dir 0) until the furthest bar toward
		# the door is >= 150 px ahead of him, then run. The
		# bars' targets ahead are clamped to the route end, so
		# they DO catch up while he waits.
		var _door_dir := -1.0 if door_left else 1.0
		var _far := _d20_swing_far_x(_door_dir)
		var _ahead := (feet.x - _far) if door_left else (_far - feet.x)
		# FIX-ROUND-4 CYCLE 2 (live port of the cycle-1 scratch probe
		# driver): FIX29 threshold 150 -> 140. The walkway's geometric
		# maximum ahead is 148 px (leftmost bar centre clamps at the
		# route end x138, hero at x286: 286-138=148), so 150 is
		# unsatisfiable at the route end -- cycle-1 run 3 deadlocked
		# there 50 s (x286 normal / x994 NM, dir 0). In baseline
		# the carry drifted the waiting hero into the FIX30 zone
		# and masked it; with static bars there is no drift, so
		# the wait must clear on its own. 140 clears with 8 px
		# margin; mid-run behaviour is unchanged (the wait only
		# binds at the start of the top run and at the end).
		# D20-FIX30 (fix cycle 2, 05 Dec 2026): the FIX29 wait
		# must not apply in the door-end approach zone. Near the
		# door the walkway CANNOT extend 150 px ahead -- the
		# route ends (x138 normal / x1142 NM) -- so waiting is
		# futile and deadlocks him 2 px short of the FIX28 gap
		# jump (NM: waited at x1078 for 50 s, _ahead stuck at
		# 64). Inside the approach zone (x<280 normal / x>1000
		# NM) skip the wait and proceed to FIX28 / seek_door.
		var _approach := (door_left and feet.x < 280.0) or (not door_left and feet.x > 1000.0)
		if _ahead < 140.0 and not _approach:
			return {"dir": 0.0, "jump": false, "waiting": true}
		# D20-FIX28 (fix cycle 2, 05 Dec 2026): JUMP the gap to
		# the door pedestal. The top-run bars end at the route's
		# left end (x138) but the pedestal/door is at x40-84, so
		# there is a 54 px gap (x84-138) with no bar. Running left
		# just walks him off the bars at x138 into the gap (crossing
		# probe: deaths at x11, t~7 s, after running the whole top
		# run). When within 200 px of the door's side, hop left
		# (right in NM) across the gap onto the pedestal.
		var near_door_end := (door_left and feet.x < 200.0) or (not door_left and feet.x > 1080.0)
		if near_door_end:
			_d20_air_dir = -1.0 if door_left else 1.0
			return {"dir": _d20_air_dir, "jump": true, "waiting": false}
		return _d20_seek_door(level, feet)
	if feet.y < 400.0:
		# FIX-ROUND-4 CYCLE 2 (live port of the cycle-1 scratch probe
		# driver): NO jump in the transition band. On static
		# (non-carrying) bars the climb is a penetration-push
		# elevator ride on the bar under the hero; jumping off it
		# strands him mid-air with no bar below. Walk toward the
		# door and ride the bar around the corner onto the top run
		# (top-run branch takes over at feet.y < 280).
		_d20_air_dir = -1.0 if door_left else 1.0
		return {"dir": _d20_air_dir, "jump": false, "waiting": false}
	# On the climb side (near the climb x, above the bottom):
	# WALK toward the door (no jump). D20-FIX26 (fix cycle 2,
	# 05 Dec 2026): jumping on the climb is fatal -- when the
	# hero jumps his route-s rises, the bars follow (their
	# targets shift), and the bar he jumped from moves away, so
	# he lands in open air and falls (crossing probe: deaths at
	# x1028, t~5 s, right after a jump at y298). The climb works
	# by WALKING up the diagonal bars: on the climb the bars
	# tilt -30 deg (left end up), so walking left (toward the
	# door) gains height along the slope, and the bars follow
	# his rising s, maintaining the staircase. No jump until
	# he is on the top run (feet.y < 400, handled above).
	# Rev. 3.2 / DATA-19 (spec-fix round, 05 Dec 2026, REVERTED):
	# the threshold was raised to 545 when the bottom run moved
	# to y553, but the route reverted to y549 (the 553 route
	# regressed the crossing), so the threshold is back to 540
	# (the hero's feet on the bottom run are at the bar top 537).
	if absf(feet.x - climb_x) < 80.0 and feet.y < 540.0:
		# FIX-ROUND-4 CYCLE 2 (live port of the cycle-1 scratch probe
		# driver): lift-wait. The unmodified driver oscillates here
		# on static bars (dir flips every frame at the
		# |x-climb_x|=80 threshold, net zero -- cycle-1 run 1:
		# 3000 vx sign flips, wedged 54 s), because the carry that
		# used to break the cycle is gone. Not yet lifted
		# (feet.y > 480): short of the corner, walk TOWARD it
		# (push through the threshold); at the corner, WAIT (dir 0)
		# for the bar under him to rise and lift him via
		# penetration push. Lifted (feet.y <= 480): walk toward
		# the door as before. (Cycle-1 run 2 used 520: the hero
		# walked left at y~515 while still outside the climb
		# wedge -- (1100-x) > (549-y) -- so his route-s dropped,
		# the bar targets dropped, and the lift stalled in a
		# 509-531 bobble. At y<=480 from the corner the wedge
		# holds: 210 px/s left vs 243 px/s rise.)
		var _to_corner := 1.0 if climb_x > feet.x else -1.0
		if feet.y > 480.0:
			if absf(feet.x - climb_x) > 5.0:
				return {"dir": _to_corner, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		_d20_air_dir = -1.0 if door_left else 1.0
		return {"dir": _d20_air_dir, "jump": false, "waiting": false}
	# On the stack (feet ~541, near the spawn side): wait until
	# the walkway is formed past the stack's end.
	var climb_dir := 1.0 if door_left else -1.0
	var on_stack := (door_left and feet.x < 280.0) or (not door_left and feet.x > 1000.0)
	if feet.y > 500.0 and on_stack:
		var far_x := _d20_swing_far_x(climb_dir)
		var formed := (far_x > 400.0) if door_left else (far_x < 880.0)
		if not formed:
			return {"dir": 0.0, "jump": false, "waiting": true}
	# On the bottom (feet ~537, the bar top on the bottom run
	# whose centre is y549): run toward the climb side.
	return {"dir": 1.0 if door_left else -1.0, "jump": false, "waiting": false}

func _d20_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L096" and lid != "L097" and lid != "L098" and lid != "L099" and lid != "L100":
		return {}
	# Harness mode has no runtime (no live door, no live
	# levers), so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L096":
		out = _d20_l096(level, feet, on_floor)
	elif lid == "L097":
		out = _d20_l097(level, feet, on_floor)
	elif lid == "L098":
		out = _d20_l098(level, feet, on_floor)
	elif lid == "L099":
		out = _d20_l099(level, feet, on_floor)
	else:
		out = _d20_l100(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15-D19 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d20_last_tap < 0.15:
		jump = false
	if jump:
		_d20_last_tap = _elapsed
	out["jump"] = jump
	return out

func _d21_plat(level: Dictionary, kind: String) -> Rect2:
	# The rest rect of the first platform entry of `kind` in the
	# level dict. Returns an empty rect when not found.
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) != kind:
			continue
		return Rect2(float((p as Dictionary).get("x", 0.0)), float((p as Dictionary).get("y", 0.0)), float((p as Dictionary).get("w", 0.0)), float((p as Dictionary).get("h", 0.0)))
	return Rect2()


func _d21_plats(level: Dictionary, kind: String) -> Array:
	# The rest rects of ALL platform entries of `kind` in the
	# level dict.
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) != kind:
			continue
		out.append(Rect2(float((p as Dictionary).get("x", 0.0)), float((p as Dictionary).get("y", 0.0)), float((p as Dictionary).get("w", 0.0)), float((p as Dictionary).get("h", 0.0))))
	return out


func _d21_live_rect(rest: Rect2) -> Rect2:
	# The live rect of the platform whose rest rect is `rest`.
	# Falls back to the rest rect with no runtime (harness
	# mode) or when the node is not found (the _d20_live_rect
	# pattern).
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return rest
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return rest
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return (pn as Object).call("live_rect")
	return rest


func _d21_node_var(rest: Rect2, varname: String) -> Variant:
	# A member var of the platform node whose rest rect is
	# `rest` (sweep state, lift state, panel t, disc rolling).
	# Returns null with no runtime or when not found.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return null
	var plats: Variant = _door_runtime.get("platforms")
	if plats == null:
		return null
	for pn in (plats as Array):
		if pn == null or not is_instance_valid(pn):
			continue
		var pr: Rect2 = (pn as Object).get("rect")
		if pr == rest:
			return (pn as Object).get(varname)
	return null


func _d21_door_cx(level: Dictionary) -> float:
	# The live door centre x (runtime door_cx); falls back to
	# the level door x.
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null and float(v) > 0.0:
			return float(v)
	return float((level.get("door", {}) as Dictionary).get("x", 0.0))


func _d21_seek(feet: Vector2, tx: float) -> Dictionary:
	# Run toward target x (no jump). Waits (dir 0) when close.
	if absf(tx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(tx - feet.x), "jump": false, "waiting": false}


func _d21_l101(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L101: run to the staircase, climb the steps (48-50 px
	# rises, frozen-jump apex 52), run left on the top corridor
	# to the door. The steps are the draw:false one-way solids
	# (D21-DATA-16); the next step is the solid whose top is
	# 40-52 px above the hero's feet and whose x-range is under
	# him or just ahead in the stair direction (derived from
	# the first step above the spawn vs the spawn x --
	# mirror-aware). The bar body [696,586,218,38] is 38 px
	# above the floor, so the >= 40 rise filter excludes it. On
	# the top corridor (feet <= 150) run to the door with NO
	# jumps (the ceiling saw slides at y0-60 and threatens only
	# a jumper). The hidden spikes first pop at attempt-time
	# 14.37 (x540) / 15.85 (x444); the win run is on the top
	# corridor at ~4-6 s, so the spikes never threaten it -- the
	# guard below waits out a pop window if a slow attempt ever
	# reaches one.
	# TARGET LATCH: the target step is computed ONLY while the
	# hero is on the floor and latched in _d21_l101_target for
	# the whole jump. Recomputing it from the AIRBORNE feet.y
	# switches the target mid-jump (480 -> 432 as he rises),
	# and the "too close" back-up then fires while he is
	# airborne, reversing his drift and stalling the climb in
	# a left/right oscillation around x780-792. While airborne
	# the driver NEVER backs up; it just holds the jump
	# direction until he lands.
	# STAR WAYPOINT: the star is at (800,286) -- the hero climbs
	# the x816-920 steps at x~824.7 (left edge + 8), which is
	# 3.2 px past the star box (his rect starts at 817.2, the
	# box ends at 814), so he never collects it on the climb.
	# When he is standing on the 382/334 steps (feet 330-386,
	# BEFORE the 286 step) and not yet at the star, run him to
	# the star x first (he collects it by passing through its
	# 28-px box on the 286 step), then the normal climb resumes.
	# (On the 286 step itself he is pinned at x813 by the
	# one-way 238 step overhead, so the waypoint must fire
	# earlier.) The star x is mirror-aware: 800 in normal mode
	# (door x350), 480 in nightmare (door x930).
	var door_cx := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var star_x := 800.0 if door_cx < 640.0 else 480.0
	if on_floor and feet.y >= 330.0 and feet.y <= 386.0 and absf(feet.x - star_x) > 10.0:
		return {"dir": signf(star_x - feet.x), "jump": false, "waiting": false}
	if feet.y <= 150.0:
		# Top corridor: run to the door. Spike guard: if a pop
		# window is open and the hero is near a spike, wait.
		_d21_l101_target = Rect2()
		var spike_xs: Array = []
		for h in (level.get("hazards", []) as Array):
			var hd := h as Dictionary
			if str(hd.get("type", "")) == "spikes":
				spike_xs.append(float(hd.get("x", 0.0)) + float(hd.get("w", 0.0)) * 0.5)
		for sx in spike_xs:
			var phase := 14.37 if absf(float(sx) - 540.0) < 30.0 else 15.85
			if _elapsed >= phase - 0.2 and _elapsed <= phase + 0.5 and absf(feet.x - float(sx)) < 40.0:
				return {"dir": 0.0, "jump": false, "waiting": true}
		return _d21_seek(feet, door_cx)
	# Stair direction: the first step above the spawn (the
	# largest top still below the spawn feet).
	var spawn_x := float((level.get("spawn", {}) as Dictionary).get("x", 0.0))
	var spawn_y := float((level.get("spawn", {}) as Dictionary).get("y", 0.0))
	var stair_dir := 1.0
	var first_top := -1e9
	var first_cx := 0.0
	for p in (level.get("platforms", []) as Array):
		var pd := p as Dictionary
		if str(pd.get("kind", "")) != "solid":
			continue
		var top := float(pd.get("y", 0.0))
		if top < spawn_y - 20.0 and top > first_top:
			first_top = top
			first_cx = float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) * 0.5
	if first_cx != 0.0:
		stair_dir = signf(first_cx - spawn_x)
	# Target step: latched on the floor, held while airborne.
	var best := Rect2()
	if on_floor:
		var best_top := -1e9
		for p in (level.get("platforms", []) as Array):
			var pd := p as Dictionary
			if str(pd.get("kind", "")) != "solid":
				continue
			var top := float(pd.get("y", 0.0))
			var rise := feet.y - top
			if rise < 40.0 or rise > 52.0:
				continue
			var r := Rect2(float(pd.get("x", 0.0)), top, float(pd.get("w", 0.0)), float(pd.get("h", 0.0)))
			# Under him, or ahead in the stair direction (within 60).
			var ahead := false
			if stair_dir > 0.0:
				ahead = r.end.x >= feet.x - 8.0 and r.position.x <= feet.x + 60.0
			else:
				ahead = r.position.x <= feet.x + 8.0 and r.end.x >= feet.x - 60.0
			if not ahead:
				continue
			if top > best_top:
				best_top = top
				best = r
		_d21_l101_target = best
	else:
		best = _d21_l101_target
	if best.size.x <= 0.0:
		# No step above in reach: run in the stair direction.
		return {"dir": stair_dir, "jump": false, "waiting": false}
	# The step's near edge (the face the hero approaches) and
	# the hero's distance to it (in the stair direction; > 0
	# before the edge, < 0 past it). The steps are ONE-WAY
	# (D21-DATA-16), so their faces do NOT block horizontal
	# movement: the hero runs right UNDER the next step (through
	# its face) and jumps vertically once his centre is over it.
	# There is NO jump-while-moving and NO back-up: the old
	# [40,80] jump window made him jump from x736-776 and fly
	# OVER the star at (800,286) (his feet are at 234-250 while
	# passing x800, above the star box y272-300). Running on the
	# ground through x800 collects the star (feet 286, rect
	# y247-286 overlaps the star box y272-300).
	var edge := best.position.x if stair_dir > 0.0 else best.end.x
	var dist := (edge - feet.x) * stair_dir
	if feet.x >= best.position.x + 8.0 and feet.x <= best.end.x - 8.0:
		# Centre well over the step: vertical jump onto it.
		if on_floor:
			return {"dir": 0.0, "jump": true, "waiting": false}
		# Airborne over the target: hold still horizontally
		# (he is above it; drifting would carry him past it).
		return {"dir": 0.0, "jump": false, "waiting": false}
	# Not over the step yet: run toward its centre (through
	# the one-way face if needed; the face does not block).
	return {"dir": signf(best.get_center().x - feet.x), "jump": false, "waiting": false}


func _d21_l102(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L102: L-shaft climb -> bottom corridor -> wait for the disc
	# merge -> board the discs -> middle corridor -> right shaft
	# climb -> mid bar -> left shaft climb -> top bar -> door.
	# Every x target is read from the (mirrored) level dict.
	var discs := _d21_plats(level, "soko_disc")
	# The corridor discs are the y480 ones (the pocket disc y576
	# is static and not on the win route).
	var corridor: Array = []
	for d in discs:
		if (d as Rect2).position.y == 480.0:
			corridor.append(d)
	var lshaft := _d21_plat(level, "climb_shaft")
	# The L-shaft is the climb_shaft whose y is 528 (the
	# 624->528 climb); the other two are the left/right shafts.
	var lshaft_r := Rect2()
	var left_r := Rect2()
	var right_r := Rect2()
	for c in _d21_plats(level, "climb_shaft"):
		var cr := c as Rect2
		if cr.position.y == 528.0:
			lshaft_r = cr
		elif cr.position.y == 144.0:
			left_r = cr
		elif cr.position.y == 194.0:
			right_r = cr
	var door_cx := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var spawn_x := float((level.get("spawn", {}) as Dictionary).get("x", 0.0))
	match _d21_phase:
		0:
			# L-shaft climb: run to the shaft centre, pulse jumps
			# (each tap = one 48-px rise at 300 px/s).
			var scx := lshaft_r.get_center().x
			if absf(scx - feet.x) > 12.0:
				return {"dir": signf(scx - feet.x), "jump": false, "waiting": false}
			if feet.y <= 530.0:
				_d21_phase = 1
				return {"dir": 0.0, "jump": false, "waiting": false}
			# CHAIN: jump both on the floor AND airborne. A climb
			# rise is 48 px with no rung to land on, so a
			# floor-only pulse rises then falls back to the same
			# floor forever (feet oscillate 568-624, phase never
			# advances). The player's climb branch re-triggers
			# while airborne in the zone, so the airborne tap
			# chains the next 48-px rise.
			return {"dir": 0.0, "jump": true, "waiting": false}
		1:
			# Wait for the merge AT the climb exit (x~830). The
			# discs sweep the whole bottom corridor as they roll,
			# so running left before the merge would run the hero
			# INTO a rolling disc (side contact kills). The hero
			# waits here (behind the right disc, which rolls away
			# from him) until the live disc centres are within 50.
			var live: Array = []
			for d in corridor:
				live.append(_d21_live_rect(d as Rect2).get_center().x)
			if live.size() == 2 and absf(float(live[0]) - float(live[1])) <= 50.0:
				_d21_phase = 2
			return {"dir": 0.0, "jump": false, "waiting": true}
		2:
			# Board the merged pair: run to the pair's near edge
			# (+16 px) and jump INTO it (dir into the pair).
			# The hero can NOT run to the pair centre -- the pair
			# is a 48-px wall on the bottom corridor and blocks
			# him at x~532 -- and a vertical jump from the edge
			# lands back right of the pair. He must jump toward
			# it AND keep drifting toward it while airborne: the
			# old code returned dir 0 while airborne near the
			# board point, so velocity.x (= dir * spd, set every
			# frame) went to 0 mid-jump and he stalled at x~546,
			# feet 471-480, never reaching the discs.
			var pair_edge := 524.0
			var live2: Array = []
			for d in corridor:
				live2.append(_d21_live_rect(d as Rect2))
			if live2.size() == 2:
				var e0 := (live2[0] as Rect2).end.x
				var e1 := (live2[1] as Rect2).end.x
				pair_edge = maxf(e0, e1) if feet.x > maxf(e0, e1) else minf((live2[0] as Rect2).position.x, (live2[1] as Rect2).position.x)
			# Tight board: +8 px (not +16) and tol 4 (not 12).
			# The jump clears the pair's 48-px top by only 4 px
			# (apex feet 476 vs top 480), so the hero is above
			# the top for ~0.05 s = ~12 px of leftward drift; from
			# +16 he lands 8 px short (x~532), from +8 he lands
			# on the pair (x~520).
			var board_x := pair_edge + 8.0 if feet.x > pair_edge else pair_edge - 8.0
			if feet.y <= 482.0:
				_d21_phase = 3
				return {"dir": 0.0, "jump": false, "waiting": false}
			if absf(board_x - feet.x) > 4.0:
				return {"dir": signf(board_x - feet.x), "jump": false, "waiting": false}
			var into := -1.0 if feet.x > pair_edge else 1.0
			if on_floor:
				return {"dir": into, "jump": true, "waiting": false}
			return {"dir": into, "jump": false, "waiting": false}
		3:
			# Jump from the discs (feet 480) to the middle corridor
			# (feet 432).
			if feet.y <= 434.0:
				_d21_phase = 4
				return {"dir": 0.0, "jump": false, "waiting": false}
			if on_floor:
				return {"dir": 0.0, "jump": true, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}
		4:
			# Middle corridor: run toward the right shaft centre.
			# STAR DETOUR: the hero lands on the middle corridor
			# at the pair's edge (x~524 normal / ~756 NM), 24 px
			# past the star (500 / 780) on the shaft side, and
			# runs away from it. Run back to the star once
			# (latched -- without it he oscillates), then to the
			# shaft. The star x is mirror-aware via the door x.
			var star_x := 500.0 if door_cx > 640.0 else 780.0
			var rcx := right_r.get_center().x
			if not _d21_l102_star_done and feet.y >= 428.0 and feet.y <= 436.0:
				if absf(star_x - feet.x) > 10.0:
					return {"dir": signf(star_x - feet.x), "jump": false, "waiting": false}
				_d21_l102_star_done = true
			if absf(rcx - feet.x) > 12.0:
				return {"dir": signf(rcx - feet.x), "jump": false, "waiting": false}
			_d21_phase = 5
			return {"dir": 0.0, "jump": false, "waiting": false}
		5:
			# Right shaft climb: pulse jumps (432->382->334->286
			# ->238). The zone is the right climb_shaft rect.
			if feet.y <= 240.0:
				_d21_phase = 6
				return {"dir": 0.0, "jump": false, "waiting": false}
			# Stay centred in the shaft while climbing.
			var rcx2 := right_r.get_center().x
			if absf(rcx2 - feet.x) > 14.0:
				return {"dir": signf(rcx2 - feet.x), "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": true, "waiting": false}
		6:
			# Mid bar: run toward the left shaft centre.
			var lcx := left_r.get_center().x
			if absf(lcx - feet.x) > 12.0:
				return {"dir": signf(lcx - feet.x), "jump": false, "waiting": false}
			_d21_phase = 7
			return {"dir": 0.0, "jump": false, "waiting": false}
		7:
			# Left shaft climb: pulse jumps (238->190->142).
			if feet.y <= 144.0:
				_d21_phase = 8
				return {"dir": 0.0, "jump": false, "waiting": false}
			var lcx2 := left_r.get_center().x
			if absf(lcx2 - feet.x) > 14.0:
				return {"dir": signf(lcx2 - feet.x), "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": true, "waiting": false}
		_:
			# Top bar: run to the door.
			return _d21_seek(feet, door_cx)


func _d21_l103_shafts(level: Dictionary) -> Dictionary:
	# L103 shaft geometry, derived from the (mirrored) level
	# dict (mirror-aware). The 44x16 landings form columns by x.
	# The H1-climb shaft is the column with a landing at feet
	# 238; the H2 corridor containing it leads to the climb
	# shaft (the OTHER 576/480/382/334 column inside that H2
	# corridor's x-range). Returns {climb_cx, h1_cx, h2_y}.
	var cols := {}
	for p in (level.get("platforms", []) as Array):
		var pd := p as Dictionary
		if str(pd.get("kind", "")) != "solid":
			continue
		if float(pd.get("w", 0.0)) != 44.0 or float(pd.get("h", 0.0)) != 16.0:
			continue
		var x := float(pd.get("x", 0.0))
		var top := float(pd.get("y", 0.0))
		if not cols.has(x):
			cols[x] = []
		(cols[x] as Array).append(top)
	# H1-climb shaft: the column with a landing at feet 238.
	var h1_x := -1.0
	for x in cols:
		if 238.0 in (cols[x] as Array):
			h1_x = float(x)
			break
	# The H2 corridor containing the H1-climb column.
	var h2 := Rect2()
	for p in (level.get("platforms", []) as Array):
		var pd := p as Dictionary
		if str(pd.get("kind", "")) != "solid":
			continue
		if float(pd.get("y", 0.0)) != 286.0 or float(pd.get("h", 0.0)) != 48.0:
			continue
		var r := Rect2(float(pd.get("x", 0.0)), 286.0, float(pd.get("w", 0.0)), 48.0)
		if h1_x >= r.position.x and h1_x <= r.end.x:
			h2 = r
			break
	# Climb shaft: the OTHER column inside that H2 corridor with
	# landings at 576/480/382/334.
	var climb_x := -1.0
	for x in cols:
		var tops := cols[x] as Array
		if float(x) == h1_x:
			continue
		if not (576.0 in tops and 480.0 in tops and 382.0 in tops and 334.0 in tops):
			continue
		if h2.size.x > 0.0 and float(x) >= h2.position.x and float(x) <= h2.end.x:
			climb_x = float(x)
			break
	return {"climb_cx": climb_x + 22.0 if climb_x >= 0.0 else 0.0,
		"h1_cx": h1_x + 22.0 if h1_x >= 0.0 else 0.0,
		"h2_y": 286.0}


func _d21_l103(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L103: the SPEED route (no dwells -- the discs start rising
	# 2.2 s after respawn (fix round 1; the H6 knife-edge is GONE,
	# clearance ~64 px). Run the H6, climb the shaft (frozen jumps,
	# ~0.33 s/rise), run the H2, climb the H1 shaft, run the H1,
	# jump at x~730 for the door-entry lift. All x targets from
	# _d21_l103_shafts (data-derived, mirror-aware). The maze gate
	# flips to state B on the speed route (fix round 1, D21-23 --
	# the hero is in H4 while the discs rise since +2.2 s), which
	# is harmless: the flanks never intersect the route and the
	# entry lift goes OVER the door plug, so the gate does not
	# block the win).
	var sh := _d21_l103_shafts(level)
	var climb_cx := float(sh.get("climb_cx", 0.0))
	var h1_cx := float(sh.get("h1_cx", 0.0))
	var door_cx := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	# Jump point on H1: door_cx + 92 (normal 730) / door_cx - 92
	# (NM 550) -- the side the hero approaches from. The H1 run
	# comes from the H1-climb shaft, so the side is the shaft's
	# side relative to the door.
	var jump_side := 1.0 if h1_cx < door_cx else -1.0
	var jump_x := door_cx + 92.0 * jump_side
	match _d21_phase:
		0:
			# H6 run: run toward the climb shaft, but STOP at
			# 48 px (x~302) -- NOT at the centre (254). At the
			# centre the hero stands under the first landing
			# with his head inside it (585 in 576-592) and the
			# jump never fires. From x286 he jumps with a
			# leftward drift onto the landing (phase 1).
			if absf(climb_cx - feet.x) <= 48.0:
				_d21_phase = 1
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": signf(climb_cx - feet.x), "jump": false, "waiting": false}
		1:
			# Shaft climb: pulse jumps up the landings (one_way
			# 44x16 steps) alternating with the corridors
			# (576->528 H5, 480->432 H4, 334->286 H2). The hero
			# must RISE VERTICALLY first (dir 0) until his head
			# clears the landing's top (feet <= 600, head <=
			# 561 < landing top 576), THEN drift toward the
			# shaft. Drifting left from the floor enters the
			# landing from the SIDE while his head (585) is
			# inside its span (576-592) and the jump is cut at
			# 9 px (feet 624->615). CHAIN: jump airborne too.
			if feet.y <= 290.0:
				_d21_phase = 2
				return {"dir": 0.0, "jump": false, "waiting": false}
			var steer1 := signf(climb_cx - feet.x)
			if absf(climb_cx - feet.x) > 48.0:
				return {"dir": steer1, "jump": false, "waiting": false}
			if feet.y > 600.0:
				return {"dir": 0.0, "jump": true, "waiting": false}
			return {"dir": steer1, "jump": true, "waiting": false}
		2:
			# H2 run: same as phase 0 -- stop 32 px short
			# (x~110) so the hero jumps from beside the H1
			# landing (x40-84), not from under it (head inside
			# 238-254, jump never fires).
			if absf(h1_cx - feet.x) <= 48.0:
				_d21_phase = 3
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": signf(h1_cx - feet.x), "jump": false, "waiting": false}
		3:
			# H1-shaft climb: same as phase 1 -- rise vertically
			# until the head clears the landing top (feet <=
			# 244, head <= 205 < landing top 238), then drift.
			if feet.y <= 194.0:
				_d21_phase = 4
				return {"dir": 0.0, "jump": false, "waiting": false}
			var steer3 := signf(h1_cx - feet.x)
			if absf(h1_cx - feet.x) > 48.0:
				return {"dir": steer3, "jump": false, "waiting": false}
			if feet.y > 244.0:
				return {"dir": 0.0, "jump": true, "waiting": false}
			return {"dir": steer3, "jump": true, "waiting": false}
		4:
			# H1 run: run toward the jump point.
			if (jump_side > 0.0 and feet.x >= jump_x - 6.0) or (jump_side < 0.0 and feet.x <= jump_x + 6.0):
				_d21_phase = 5
				return {"dir": 0.0, "jump": true, "waiting": false}
			return {"dir": signf(jump_x - feet.x), "jump": false, "waiting": false}
		_:
			# Door jump: one jump to trigger the entry lift
			# (airborne, feet <= 142, cx in the window).
			if on_floor:
				return {"dir": 0.0, "jump": true, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": false}


func _d21_l104(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L104: the door-clamp route (D21-DATA-7). Wait for the
	# sliding door to clamp at the teeth (centre 1030 normal /
	# 250 NM, derived from the slide_dir in the level field),
	# then run toward it through the star (800 normal / 480 NM).
	# The clamp is read from the LIVE door centre (runtime
	# door_cx), so the wait is exact in both modes.
	var sd := level.get("sliding_door", {}) as Dictionary
	var sdir := float(sd.get("slide_dir", 1.0))
	var clamp_cx := 1030.0 if sdir > 0.0 else 250.0
	var dcx := _d21_door_cx(level)
	if (sdir > 0.0 and dcx < clamp_cx - 1.0) or (sdir < 0.0 and dcx > clamp_cx + 1.0):
		return {"dir": 0.0, "jump": false, "waiting": true}
	return _d21_seek(feet, dcx)


func _d21_l105(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L105: board the lift (spawned on it) -> ride up 6 steps
	# (top y146) -> push it toward the door (hold toward the
	# door until the hero's cx is at the door centre) -> release
	# (the box returns, the hero drops straight down through
	# the door rect). The push direction and target are derived
	# from the door x vs the spawn x (mirror-aware). The rise
	# delay is 0.5 s MODEL (range 0.4-1.4) -- the driver polls
	# the lift's LIVE top, so any delay in the range works.
	var lift_rest := _d21_plat(level, "soko_lift")
	var door_cx := float((level.get("door", {}) as Dictionary).get("x", 0.0))
	var spawn_x := float((level.get("spawn", {}) as Dictionary).get("x", 0.0))
	var push_dir := signf(door_cx - spawn_x)
	var push_target := door_cx - 2.0 * push_dir
	match _d21_phase:
		0:
			# Ride up: wait until the lift's live top is at the
			# top (<= 150, top y146).
			var top := _d21_live_rect(lift_rest).position.y
			if top <= 150.0:
				_d21_phase = 1
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		1:
			# Push: hold toward the door until the hero's cx is
			# at the push target (door centre -/+ 2).
			if (push_dir > 0.0 and feet.x >= push_target) or (push_dir < 0.0 and feet.x <= push_target):
				_d21_phase = 2
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": push_dir, "jump": false, "waiting": false}
		_:
			# Drop: release (the box returns, the hero falls
			# straight down through the door rect). Wait.
			return {"dir": 0.0, "jump": false, "waiting": true}


func _d21_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L101" and lid != "L102" and lid != "L103" and lid != "L104" and lid != "L105":
		return {}
	# Harness mode has no runtime (no live door, no live discs),
	# so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L101":
		out = _d21_l101(level, feet, on_floor)
	elif lid == "L102":
		out = _d21_l102(level, feet, on_floor)
	elif lid == "L103":
		out = _d21_l103(level, feet, on_floor)
	elif lid == "L104":
		out = _d21_l104(level, feet, on_floor)
	else:
		out = _d21_l105(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15-D20 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d21_last_tap < 0.15:
		jump = false
	if jump:
		_d21_last_tap = _elapsed
	out["jump"] = jump
	return out
func _d22_row(level: Dictionary) -> Dictionary:
	for h in (level.get("hazards", []) as Array):
		if str((h as Dictionary).get("type", "")) == "bomb_row":
			return h
	return {}


func _d22_haz(level: Dictionary, typ: String) -> Dictionary:
	for h in (level.get("hazards", []) as Array):
		if str((h as Dictionary).get("type", "")) == typ:
			return h
	return {}


func _d22_prods(level: Dictionary) -> Array:
	# The products list of the first bomb_product entry (wave
	# order A, C, D, E -- the list order is the wave order in
	# both modes; nightmare mirrors the cx values in place).
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "bomb_product":
			return (p as Dictionary).get("products", [])
	return []


func _d22_no_prod(level: Dictionary) -> Array:
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "bomb_product":
			return (p as Dictionary).get("no_product_cx", [])
	return []


func _d22_solids(level: Dictionary) -> Array:
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "solid":
			out.append(Rect2(float((p as Dictionary).get("x", 0.0)), float((p as Dictionary).get("y", 0.0)), float((p as Dictionary).get("w", 0.0)), float((p as Dictionary).get("h", 0.0))))
	return out


func _d22_door_dir(level: Dictionary) -> float:
	# +1 when the door is to the right of the spawn, -1 when
	# to the left. Mirror-aware: the dict is mirrored in NM.
	var sp: Dictionary = level.get("spawn", {})
	var dr: Dictionary = level.get("door", {})
	return signf(float(dr.get("x", 0.0)) - float(sp.get("x", 0.0)))


func _d22_bombs() -> Array:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return []
	var v: Variant = _door_runtime.get("d22_bombs")
	if v == null:
		return []
	return v


func _d22_blocks_rt() -> Array:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return []
	var v: Variant = _door_runtime.get("d22_blocks")
	if v == null:
		return []
	return v


func _d22_products_rt() -> Array:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return []
	var v: Variant = _door_runtime.get("d22_products")
	if v == null:
		return []
	return v


func _d22_level_t() -> float:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return 0.0
	var v: Variant = _door_runtime.get("d22_level_t")
	if v == null:
		return 0.0
	return float(v)


func _d22_seek(feet: Vector2, tx: float) -> Dictionary:
	if absf(tx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(tx - feet.x), "jump": false, "waiting": false}


func _d22_fall_T(row: Dictionary, land_top: float) -> float:
	# Two-segment fall time for the row's speeds (the runtime
	# law in _d22_spawn_row_bomb): D = landing_cy + 22 =
	# land_top (spawn cy -22, landing cy land_top - 22).
	var v1 := float(row.get("fall_speed_first", 150.0))
	var v2 := float(row.get("fall_speed_steady", 180.0))
	var D := land_top
	if v1 <= 0.0 or v2 <= 0.0:
		return 3.0
	return (D * 0.5) / v1 + (D * 0.5) / v2


func _d22_dodge(feet: Vector2, want_dir: float) -> float:
	# A live bomb falling close overhead (|cx - feet.x| < 40
	# and already below cy 100) kills on any overlap -- move
	# away from its cx until 50 px clear. Returns the
	# overriding dir, or want_dir when no dodge is needed.
	for b in _d22_bombs():
		var bd: Dictionary = b
		var cx := float(bd.get("cx", 0.0))
		var cy := float(bd.get("cy", 0.0))
		if cy > 100.0 and absf(cx - feet.x) < 40.0:
			var away := signf(feet.x - cx)
			if away == 0.0:
				away = -want_dir if want_dir != 0.0 else 1.0
			return away
	return want_dir


func _d22_block_ahead(feet: Vector2, dir: float, dist: float) -> bool:
	# A landed block (64x48, top 48 above the floor) is in the
	# run path: the hero must jump ONTO it, never run into its
	# side (side overlap with feet below top+8 kills).
	for r in _d22_blocks_rt():
		var br: Rect2 = r
		if absf(br.position.y + 48.0 - feet.y) > 6.0:
			continue
		if dir > 0.0 and br.position.x - feet.x > 0.0 and br.position.x - feet.x < dist:
			return true
		if dir < 0.0 and feet.x - br.end.x > 0.0 and feet.x - br.end.x < dist:
			return true
	return false


func _d22_free_x(rect: Rect2, forbid: Array) -> float:
	# Centre of the largest free sub-interval of rect's x-range
	# after removing the forbidden [a, b] intervals (fall
	# columns / landing-block zones). Falls back to the rect
	# centre when nothing is free.
	var ivs: Array = [[rect.position.x, rect.end.x]]
	for fb in forbid:
		var fa: float = float((fb as Array)[0])
		var fb2: float = float((fb as Array)[1])
		var next: Array = []
		for iv in ivs:
			var a: float = float((iv as Array)[0])
			var b: float = float((iv as Array)[1])
			if fb2 <= a or fa >= b:
				next.append([a, b])
			else:
				if fa > a:
					next.append([a, fa])
				if fb2 < b:
					next.append([fb2, b])
		ivs = next
	var best_c := rect.get_center().x
	var best_w := -1.0
	for iv in ivs:
		var w: float = float((iv as Array)[1]) - float((iv as Array)[0])
		if w > best_w:
			best_w = w
			best_c = (float((iv as Array)[0]) + float((iv as Array)[1])) * 0.5
	return best_c


func _d22_next_wave_cxs(level: Dictionary) -> Array:
	# The cx list of the next wave to spawn after the current
	# level clock (L107 waves list, or L106/L108 wave_start_t
	# index). Empty when no wave is left.
	var row := _d22_row(level)
	if row.is_empty():
		return []
	var t := _d22_level_t()
	if (row.get("waves", []) as Array).size() > 0:
		for wd in (row.get("waves", []) as Array):
			if float((wd as Dictionary).get("t", 0.0)) > t:
				return (wd as Dictionary).get("cx", [])
		return []
	var starts: Array = row.get("wave_start_t", [])
	var idx := 0
	for s in starts:
		if float(s) <= t:
			idx += 1
	if idx >= starts.size():
		return []
	var scpw: Array = row.get("spawn_cx_per_wave", [])
	if scpw.size() > 0:
		return scpw[min(idx, scpw.size() - 1)]
	if (row.get("cx", []) as Array).size() > 0:
		return row.get("cx", [])
	return []


func _d22_l106(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L106: wait at the spawn until the bar has sunk (last wave
	# landed + sink 2.1 s + margin), then run right to the
	# door. The star (700, 440) is collected standing on the
	# floor run. The bar has no collision and the split halves
	# have hit rects for BOMBS only (fix round 1, F2), so the run
	# is clear once the waves are done; the dodge guard below is
	# a safety net for a slow attempt (a bomb still falling in
	# the path).
	var row := _d22_row(level)
	var starts: Array = row.get("wave_start_t", [])
	var last_start := 0.0
	for s in starts:
		last_start = maxf(last_start, float(s))
	var wait_until := last_start + _d22_fall_T(row, 484.0) + 2.5
	var t := _d22_level_t()
	var dir := _d22_door_dir(level)
	if t < wait_until:
		# Cycle 3 (transient, rev. 4.2): the spawn itself is inside
		# the wave-1 landing band -- the cx160 transient [112,208]
		# overlaps the spawn hero rect [98.5,113.5] by 1.5 px, so
		# waiting AT spawn dies at the landing (lt 5.68, all 4
		# strategies). Wait 10 px toward the strip edge instead
		# (96 normal / 1184 NM: 8.5 px clear of the transient,
		# 40 px clear of the falling cx160 column), then run right
		# as before.
		var sp: Dictionary = level.get("spawn", {})
		var wait_x := float(sp.get("x", feet.x)) - dir * 10.0
		if absf(wait_x - feet.x) >= 2.0:
			return {"dir": signf(wait_x - feet.x), "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	var d := _d22_dodge(feet, dir)
	if d != dir:
		return {"dir": d, "jump": false, "waiting": false}
	if _d22_block_ahead(feet, dir, 45.0):
		return {"dir": dir, "jump": true, "waiting": false}
	return {"dir": dir, "jump": false, "waiting": false}


func _d22_l107_support(level: Dictionary, feet: Vector2) -> Dictionary:
	# The support under the hero's feet: {"kind": "solid",
	# "rect": Rect2} / {"kind": "product", "cx": float,
	# "rect": Rect2} / {"kind": "block", "rect": Rect2} / {}.
	for pr in _d22_products_rt():
		var r: Rect2 = pr
		if absf(r.position.y - feet.y) <= 6.0 and r.position.x - 8.0 <= feet.x and feet.x <= r.end.x + 8.0:
			return {"kind": "product", "cx": r.get_center().x, "rect": r}
	for p in _d22_solids(level):
		var sr: Rect2 = p
		if absf(sr.position.y - feet.y) <= 6.0 and sr.position.x - 8.0 <= feet.x and feet.x <= sr.end.x + 8.0:
			return {"kind": "solid", "rect": sr}
	for br in _d22_blocks_rt():
		var br2: Rect2 = br
		if absf(br2.position.y - feet.y) <= 6.0 and br2.position.x - 8.0 <= feet.x and feet.x <= br2.end.x + 8.0:
			return {"kind": "block", "rect": br2}
	return {}


func _d22_l107_next_solid(level: Dictionary, prod_cx: float, prod_top: float, dir: float) -> Rect2:
	# The solid after a product on the win route: the solid
	# whose top is nearest above the product top (rise <= 60),
	# on the door side of the product cx, nearest in x.
	var best := Rect2()
	var best_d := 1e9
	for p in _d22_solids(level):
		var sr: Rect2 = p
		var rise := prod_top - sr.position.y
		if rise < 0.0 or rise > 60.0:
			continue
		if dir < 0.0 and sr.end.x > prod_cx:
			continue
		if dir > 0.0 and sr.position.x < prod_cx:
			continue
		var d := prod_cx - sr.end.x if dir < 0.0 else sr.position.x - prod_cx
		if d < best_d:
			best_d = d
			best = sr
	return best


func _d22_l107_wait_x(level: Dictionary, rect: Rect2) -> float:
	# Wait position on the current platform: centre of the
	# largest interval clear of live falling bombs (+-32) and
	# of the next wave's bombs (+-32, landing blocks +-42
	# when they land on this platform).
	var forbid: Array = []
	for b in _d22_bombs():
		var cx := float((b as Dictionary).get("cx", 0.0))
		forbid.append([cx - 32.0, cx + 32.0])
	# Landed blocks stay lethal on the side for 0.4 s AND
	# block the run path after that: a wait position computed
	# without them jumps across a fresh block the moment its
	# bomb lands (L107 fix: the hero ran right into the cx920
	# block at 13.2 because the wave-C forbid vanished when
	# the bomb landed). Forbid every live block's x-range.
	for br in _d22_blocks_rt():
		var br2: Rect2 = br
		forbid.append([br2.position.x - 8.0, br2.end.x + 8.0])
	var prods := _d22_prods(level)
	var prod_cxs: Array = []
	for pd in prods:
		prod_cxs.append(float((pd as Dictionary).get("cx", 0.0)))
	var no_prod := _d22_no_prod(level)
	for cx in _d22_next_wave_cxs(level):
		var cxf := float(cx)
		forbid.append([cxf - 32.0, cxf + 32.0])
		if not prod_cxs.has(cxf) and not no_prod.has(cxf):
			# A landing block: forbid wider when it lands on
			# this platform (its top is this platform's top).
			for p in _d22_solids(level):
				var sr: Rect2 = p
				if sr.position.x <= cxf and cxf <= sr.end.x and absf(sr.position.y - rect.position.y) < 1.0:
					forbid.append([cxf - 42.0, cxf + 42.0])
					break
	return _d22_free_x(rect, forbid)


func _d22_l107(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L107: product-step phase machine, derived from live state
	# (the phase is NOT latched across deaths -- products
	# persist, so the link is re-derived from the support under
	# the hero's feet every frame). Links (doorward):
	#   spawn solid -> prod A (jump) -> next solid (jump) ->
	#   prod C (jump) -> next solid (jump) -> prod D (jump) ->
	#   next solid (jump) -> prod E (jump) -> next solid (jump)
	#   -> door (run). Jump windows are the ballistic windows
	#   for the frozen jump (v0 -570, g 3110, run 243 -- the
	#   jump frame moves at -570, so the rise is 57 px):
	#   the prodC->step3 hop only lands when the jump fires
	#   from the product's door-side edge (cx + dir*3).
	var dir := _d22_door_dir(level)
	var door: Dictionary = level.get("door", {})
	var door_x := float(door.get("x", 0.0))
	var prods := _d22_prods(level)
	var landed: Dictionary = {}
	for pr in _d22_products_rt():
		landed[float((pr as Rect2).get_center().x)] = pr
	# The door is reached from the last solid: run to it.
	var sup := _d22_l107_support(level, feet)
	if sup.is_empty():
		# Airborne (or between supports): steer doorward.
		return {"dir": dir, "jump": false, "waiting": false}
	var skind := str(sup.get("kind", ""))
	if skind == "solid":
		var sr: Rect2 = sup.get("rect", Rect2())
		# Which solid is this -- the spawn solid, a mid solid,
		# or the last solid (door side)? The last solid is the
		# one whose door-side edge is nearest the door.
		var is_last := true
		for p in _d22_solids(level):
			var orect: Rect2 = p
			if dir < 0.0 and orect.end.x < sr.position.x:
				is_last = false
			if dir > 0.0 and orect.position.x > sr.end.x:
				is_last = false
		if is_last:
			return {"dir": dir, "jump": false, "waiting": false}
		# The next product on the route is the first product
		# (in wave order) whose cx is doorward of this solid
		# and whose top is below this solid's top by <= 60...
		# simpler: the first unlanded product in wave order
		# that is reachable from here (its cx is doorward of
		# the solid's door-side edge).
		var target_prod: Dictionary = {}
		for pd in prods:
			var pcx := float((pd as Dictionary).get("cx", 0.0))
			var ptop := float((pd as Dictionary).get("top_y", 0.0))
			# The product must be on the door side of this
			# solid (inside its x-range, or just past its
			# door-side edge) and within 60 px vertically.
			if dir < 0.0 and pcx > sr.end.x + 10.0:
				continue
			if dir > 0.0 and pcx < sr.position.x - 10.0:
				continue
			if absf(sr.position.y - ptop) > 60.0:
				continue
			target_prod = pd
			break
		if target_prod.is_empty():
			return {"dir": dir, "jump": false, "waiting": false}
		var tcx := float(target_prod.get("cx", 0.0))
		if not landed.has(tcx):
			# Wait for the product at the free interval.
			var wx := _d22_l107_wait_x(level, sr)
			return _d22_seek(feet, wx)
		# Product landed: take off from the ballistic window.
		# Rise-jumps (product above this solid) fire at prod
		# cx - dir*71 with window [jx-15, jx+5] (approach
		# side); the one drop-jump (block4 -> pit product,
		# product 46 below) fires at prod cx - dir*122 with
		# window [jx-28, jx+12] -- the longer airtime of the
		# drop needs the later takeoff. Windows are mirrored
		# by dir (the approach side is the non-doorward side).
		# Verified ballistically: every takeoff in a window
		# lands inside the 32-px product. If the hero is
		# already doorward of the window (he waited past it),
		# he walks BACK into it -- never off the edge.
		var ptop2 := float(target_prod.get("top_y", 0.0))
		var drop := ptop2 > sr.position.y
		var jx := tcx - dir * (122.0 if drop else 71.0)
		var wlo := jx - (28.0 if drop else 15.0) if dir < 0.0 else jx - (12.0 if drop else 5.0)
		var whi := jx + (12.0 if drop else 5.0) if dir < 0.0 else jx + (28.0 if drop else 15.0)
		if on_floor and feet.x >= wlo and feet.x <= whi:
			return {"dir": dir, "jump": true, "waiting": false}
		if dir < 0.0:
			if feet.x < wlo:
				return {"dir": 1.0, "jump": false, "waiting": false}
		else:
			if feet.x > whi:
				return {"dir": -1.0, "jump": false, "waiting": false}
		return {"dir": dir, "jump": false, "waiting": false}
	if skind == "product":
		var pcx2 := float(sup.get("cx", 0.0))
		# The next solid after this product (block4 / step3 /
		# step2 / left block, in wave order).
		var pr2: Rect2 = sup.get("rect", Rect2())
		var ns := _d22_l107_next_solid(level, pcx2, pr2.position.y, dir)
		if ns.size.x <= 0.0:
			return {"dir": dir, "jump": false, "waiting": false}
		# Jump windows: most products jump as soon as the hero
		# is on the floor (he lands near the door-side edge
		# already); the pit product (C, top 434) must walk to
		# its jump point first (jump-x = cx + dir*12, i.e.
		# 724 normal). The window is knife-edge AND the
		# engine needs real overlap: a takeoff at 737 lands
		# centre 668 (0 px overlap with step 3) and the hero
		# falls into the pit (died 14.65 s at (665.6, 474)).
		# Takeoff must be <= 723.8 so the landing centre is
		# <= 655 (10.5 px overlap), >= 720 so the hero is
		# still on the 32-px product. (The seek condition
		# was inverted: (feet.x - jx2) * dir > 0 is the
		# doorward side, so the hero jumped the instant he
		# landed on the product.)
		if absf(pr2.position.y - 434.0) < 1.0:
			var jx2 := pcx2 + dir * 12.0
			if (feet.x - jx2) * dir < 0.0:
				# Drive doorward with a raw dir, NOT _d22_seek:
				# _d22_seek has a 10-px dead zone, so it stops
				# the hero at 730.2 (6.2 px short of 724) and
				# the jump never fires -- the hero stalled on
				# the pit product for 30 s (timeout).
				return {"dir": dir, "jump": false, "waiting": false}
			if on_floor:
				return {"dir": dir, "jump": true, "waiting": false}
			return {"dir": dir, "jump": false, "waiting": false}
		if on_floor:
			return {"dir": dir, "jump": true, "waiting": false}
		return {"dir": dir, "jump": false, "waiting": false}
	# On a landed block: jump off doorward (blocks vanish in
	# 0.4 s, so this is a fallback only).
	return {"dir": dir, "jump": on_floor, "waiting": false}


func _d22_l108_wait_x(row: Dictionary, wave_idx: int, gaps: Array) -> float:
	# The wait-x for a wave's gap band. For a DRIFT wave the gap
	# centre is NOT safe: the drifting pair lands at land_cx
	# (639/735), inside the [639, 783] gap, and the landed 64-wide
	# blocks ([703,767] at 735) kill a hero standing at the 711
	# centre (the falling 32-wide bomb misses by 0.5 px, the block
	# does not). Fix round 1 (G13/F3 consequence: the drift never fired before,
	# so the old centre wait was never exposed to it).
	# Cycle 3: the drift-landing MIDPOINT (687) is ALSO not safe
	# under the transient (rev. 4.2): the two 96-wide transient
	# blocks ([591,687] + [687,783]) meet exactly at 687, and the
	# hero waiting there dies at the landing instant (lt 5.80,
	# x679.7, all 4 strategies). The safe slot for a drift wave is
	# the WIDEST inter-landing gap -- the drift pair's landing
	# skips its spawn columns, so the landing list has one 240 gap
	# (399->639, centre 519 normal; mirrored 641->881, centre
	# 761 NM) where the transients leave a 144 px slot. The
	# falling drift bombs pass the slot while high (the cx495
	# bomb crosses x519 at cy~175, far above the hero's head;
	# worst fall-column clearance 0.5 px, the margin the lane
	# already accepts). Data-driven, so the mirrored NM landings
	# give the NM wait-x automatically.
	var g: Array = gaps[wave_idx]
	var centre := (float(g[0]) + float(g[1])) * 0.5
	var dp: Dictionary = row.get("drift_pair", {})
	var dw: Array = dp.get("waves", [])
	if dw.has(float(wave_idx + 1)):
		var lc: Array = (row.get("landing_cx_per_wave", []) as Array)
		if wave_idx < lc.size():
			var cxs: Array = lc[wave_idx]
			var best := centre
			var best_gap := -1.0
			for i in range(cxs.size() - 1):
				var a := float(cxs[i])
				var b := float(cxs[i + 1])
				if b - a > best_gap:
					best_gap = b - a
					best = (a + b) * 0.5
			return best
	return centre


func _d22_l108(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L108: gap-band machine. A wave is "falling" from its
	# wave_start_t until start + fall_T; while one falls the
	# hero stands in its gap band (gaps_per_wave). In a quiet
	# window the hero runs to the door when he can reach it
	# before the next wave lands, else to the next wave's gap.
	# The roller (start 22.6) never matters -- the win is at
	# ~10 s normal / ~9 s NM -- but the roller-jump guard
	# below covers a slow attempt. Drift waves (2, 3, 6, 7)
	# wait at the drift-landing midpoint (687), not the gap
	# centre (711) -- see _d22_l108_wait_x.
	var row := _d22_row(level)
	var starts: Array = row.get("wave_start_t", [])
	var gaps: Array = row.get("gaps_per_wave", [])
	var T := _d22_fall_T(row, 436.0)
	var t := _d22_level_t()
	var dir := _d22_door_dir(level)
	var door: Dictionary = level.get("door", {})
	var door_x := float(door.get("x", 0.0))

	# The currently falling wave, if any.
	var falling := -1
	for i in range(starts.size()):
		var st := float(starts[i])
		if st <= t and t < st + T:
			falling = i
			break
	var target := door_x
	if falling >= 0 and falling < gaps.size():
		target = _d22_l108_wait_x(row, falling, gaps)
	else:
		# Quiet window: can the hero reach the door before
		# the next wave lands?
		var next_land := 1e9
		for i in range(starts.size()):
			var st2 := float(starts[i])
			if st2 > t:
				next_land = minf(next_land, st2 + T)
				break
		if absf(door_x - feet.x) / 243.0 < next_land - t - 0.5:
			target = door_x
		elif falling < 0:
			# A wave is coming: go to ITS gap (the next
			# wave's index is the count of starts <= t).
			var idx := 0
			for s in starts:
				if float(s) <= t:
					idx += 1
			if idx < gaps.size():
				target = _d22_l108_wait_x(row, idx, gaps)
	# Overhead dodge -- ONLY while waiting at the target
	# (gap centre). In transit the hero must cross a falling
	# bomb's column while it is still high (the gap machine
	# times the move from the previous wave's landing); a
	# dodge there stops the crossing and the bomb descends
	# onto him (died 10.00 s at 809.3: per-frame trace showed
	# a 2-frame ping-pong, 805.2 <-> 809.3, dodge -1 then
	# seek +1, net zero -- the first "dodge only while
	# waiting" edit left the detection loop ungated, so it
	# still fired in transit). While waiting, the dodge is
	# LATCHED until 50 px clear or the bomb is gone.
	var want := signf(target - feet.x) if absf(target - feet.x) >= 10.0 else 0.0
	var d := want
	if absf(target - feet.x) < 10.0:
		if _d22_l108_dodge_cx >= 0.0:
			var still := false
			for b2 in _d22_bombs():
				if absf(float((b2 as Dictionary).get("cx", 0.0)) - _d22_l108_dodge_cx) < 1.0:
					still = true
					break
			if still and absf(_d22_l108_dodge_cx - feet.x) < 50.0:
				d = _d22_l108_dodge_dir
			else:
				_d22_l108_dodge_cx = -1.0
				_d22_l108_dodge_dir = 0.0
		if d == want:
			for b in _d22_bombs():
				var bd: Dictionary = b
				var bcx := float(bd.get("cx", 0.0))
				var bcy := float(bd.get("cy", 0.0))
				if bcy > 100.0 and absf(bcx - feet.x) < 24.0:
					d = signf(feet.x - bcx)
					if d == 0.0:
						d = -want if want != 0.0 else 1.0
					_d22_l108_dodge_cx = bcx
					_d22_l108_dodge_dir = d
					break
	else:
		_d22_l108_dodge_cx = -1.0
		_d22_l108_dodge_dir = 0.0
	if d != want and absf(target - feet.x) >= 10.0:
		return {"dir": d, "jump": false, "waiting": false}
	# The roller: jump it when it is close ahead.
	var rc: Variant = null
	if _door_runtime != null and is_instance_valid(_door_runtime):
		rc = _door_runtime.get("d22_roller_cx")
	if rc != null and float(rc) >= 0.0:
		var rcx := float(rc)
		if dir > 0.0 and rcx - feet.x > 0.0 and rcx - feet.x < 70.0:
			return {"dir": dir, "jump": true, "waiting": false}
		if dir < 0.0 and feet.x - rcx > 0.0 and feet.x - rcx < 70.0:
			return {"dir": dir, "jump": true, "waiting": false}
	if absf(target - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	var md := signf(target - feet.x)
	if _d22_block_ahead(feet, md, 45.0):
		return {"dir": md, "jump": true, "waiting": false}
	return {"dir": md, "jump": false, "waiting": false}


func _d22_l109(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L109: run doorward with the stop rule -- a bomb falling
	# in the path ahead (within 120 px doorward, already below
	# cy 350) makes the hero wait for it to land (+ 0.4 s for
	# the block to vanish); overhead bombs are dodged; landed
	# blocks are jumped onto. The cascade (finale 45.5) only
	# threatens a dawdler: the run is ~25 s with stops.
	var dir := _d22_door_dir(level)
	var door: Dictionary = level.get("door", {})
	var door_x := float(door.get("x", 0.0))
	var t := _d22_level_t()
	# A bomb about to land in the path ahead: wait it out.
	# The landed block is 64 wide (+-32), not 32: a hero who
	# stops 36 px from the bomb's cx (clear of the bomb) is
	# still inside the block's footprint (died 6.13 s at
	# 580.2, 3.3 px inside the cx544 block). So step back to
	# 45 px clear before waiting.
	var stopping := false
	for b in _d22_bombs():
		var bd: Dictionary = b
		var cx := float(bd.get("cx", 0.0))
		var cy := float(bd.get("cy", 0.0))
		var ahead := (cx - feet.x) * dir
		if ahead > 0.0 and ahead < 120.0 and cy > 350.0:
			stopping = true
			if ahead < 45.0:
				return {"dir": -dir, "jump": false, "waiting": false}
			break
	if stopping:
		# Waiting: dodge a bomb falling directly overhead
		# (latched -- a stateless dodge ping-pongs at the
		# column edge). Never dodge while RUNNING: the
		# shared _d22_dodge (40 px radius) fought the run
		# at every column and stalled the hero at 580-680
		# until the wave landed on him.
		var dd := 0.0
		if _d22_l109_dodge_cx >= 0.0:
			var still := false
			for b2 in _d22_bombs():
				if absf(float((b2 as Dictionary).get("cx", 0.0)) - _d22_l109_dodge_cx) < 1.0:
					still = true
					break
			if still and absf(_d22_l109_dodge_cx - feet.x) < 50.0:
				dd = _d22_l109_dodge_dir
			else:
				_d22_l109_dodge_cx = -1.0
				_d22_l109_dodge_dir = 0.0
		if dd == 0.0:
			for b3 in _d22_bombs():
				var bd3: Dictionary = b3
				var bcx := float(bd3.get("cx", 0.0))
				var bcy := float(bd3.get("cy", 0.0))
				if bcy > 100.0 and absf(bcx - feet.x) < 24.0:
					dd = signf(feet.x - bcx)
					if dd == 0.0:
						dd = -dir
					_d22_l109_dodge_cx = bcx
					_d22_l109_dodge_dir = dd
					break
		if dd != 0.0:
			return {"dir": dd, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": true}
	_d22_l109_dodge_cx = -1.0
	_d22_l109_dodge_dir = 0.0
	if _d22_block_ahead(feet, dir, 45.0):
		return {"dir": dir, "jump": true, "waiting": false}
	return {"dir": dir, "jump": false, "waiting": false}


func _d22_l110_bars(level: Dictionary) -> Array:
	# Bar rects in descent order: the four crumble_bar
	# segments (bar 1-4 by their `bar` field) then the plain
	# solid Bar 5. Live rects come from d22_bar_rects at
	# runtime; these rest rects are the descent geometry.
	var bars: Array = [{}, {}, {}, {}, Rect2()]
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		var k := str(pd.get("kind", ""))
		if k == "crumble_bar" and pd.has("bar"):
			var bi := int(pd.get("bar", 0)) - 1
			if bi >= 0 and bi < 4:
				bars[bi] = Rect2(float(pd.get("x", 0.0)), float(pd.get("y", 0.0)), float(pd.get("w", 0.0)), float(pd.get("h", 0.0)))
		elif k == "solid" and float(pd.get("y", 0.0)) == 532.0:
			bars[4] = Rect2(float(pd.get("x", 0.0)), float(pd.get("y", 0.0)), float(pd.get("w", 0.0)), float(pd.get("h", 0.0)))
	return bars


func _d22_l110(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L110: descend storey by storey through the gaps
	# (B1 left, B2 right, B3 left, B4 right), wait out
	# threatening bombs on each bar, wait on Bar 5 for the
	# slide, then run to the slid door. The current bar is
	# the one whose top is at the hero's feet; the drop side
	# alternates by bar index. Bombs spawn 1.0 s after arrival
	# on Bars 2-5 (runtime MODEL) and fall linearly -- the
	# dodge rule keeps the hero off their columns, and a drop
	# never starts into a threatened column.
	var dir := _d22_door_dir(level)
	var bars := _d22_l110_bars(level)
	# Live bar rects (a gone bar is an empty rect).
	var live: Array = []
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("d22_bar_rects")
		if v != null:
			live = v
	# Current bar index from the feet (rest tops are exact;
	# live tops match until the bar crumbles, which only
	# happens after the hero leaves).
	var cur := -1
	for i in range(bars.size()):
		var br: Rect2 = bars[i]
		if br.size.x > 0.0 and absf(br.position.y - feet.y) <= 6.0:
			cur = i
			break
	if cur < 0:
		# Airborne between bars: steer toward the next bar's
		# centre (the bar below the feet).
		var below := -1
		for i in range(bars.size()):
			var br2: Rect2 = bars[i]
			if br2.size.x > 0.0 and br2.position.y > feet.y:
				below = i
				break
		if below < 0:
			return {"dir": dir, "jump": false, "waiting": false}
		return _d22_seek(feet, (bars[below] as Rect2).get_center().x)
	if cur == 4:
		# Bar 5: wait for the slide, then run to the door.
		var slid := false
		if _door_runtime != null and is_instance_valid(_door_runtime):
			var sv: Variant = _door_runtime.get("d22_slide_slid")
			slid = bool(sv) if sv != null else false
		if not slid:
			# Stay clear of falling bombs while waiting.
			var d0 := _d22_dodge(feet, 0.0)
			if d0 != 0.0:
				return {"dir": d0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		var door: Dictionary = level.get("door", {})
		return _d22_seek(feet, float(door.get("x", 0.0)))
	# Descend from bar cur: the drop side is read off the
	# rect, NOT the bar index -- the parity (B1 left, B2
	# right, ...) flips in nightmare, and the parity rule
	# stranded the hero at the NM B1 left wall (x192) for
	# 60 s (crossing 9/10). The gap is the side where the
	# segment stands off the wall: compare the segment's
	# ends against the two full-height side walls (read
	# from the level dict, so they mirror with it).
	var br3: Rect2 = bars[cur]
	var left_face := 178.0
	var right_face := 1096.0
	for p2 in (level.get("platforms", []) as Array):
		var pd2: Dictionary = p2
		if str(pd2.get("kind", "")) == "solid" and float(pd2.get("h", 0.0)) >= 700.0:
			if float(pd2.get("x", 0.0)) <= 0.0:
				left_face = float(pd2.get("x", 0.0)) + float(pd2.get("w", 0.0))
			if float(pd2.get("x", 0.0)) + float(pd2.get("w", 0.0)) >= 1280.0:
				right_face = float(pd2.get("x", 0.0))
	var drop_left := (br3.position.x - left_face) > (right_face - br3.end.x)
	var drop_x := br3.position.x - 25.0 if drop_left else br3.end.x + 25.0
	# Never drop into a threatened column.
	for b in _d22_bombs():
		var bd: Dictionary = b
		var cx := float(bd.get("cx", 0.0))
		var cy := float(bd.get("cy", 0.0))
		if absf(cx - drop_x) < 45.0 and cy < 400.0:
			return {"dir": 0.0, "jump": false, "waiting": true}
	# Dodge overhead bombs on this bar first.
	var dd := _d22_dodge(feet, signf(drop_x - feet.x) if absf(drop_x - feet.x) >= 10.0 else 0.0)
	if dd != 0.0 and signf(dd) != signf(drop_x - feet.x):
		return {"dir": dd, "jump": false, "waiting": false}
	return _d22_seek(feet, drop_x)


func _d22_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L106" and lid != "L107" and lid != "L108" and lid != "L109" and lid != "L110":
		return {}
	# Harness mode has no runtime (no live bombs, no live
	# bars), so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L106":
		out = _d22_l106(level, feet, on_floor)
	elif lid == "L107":
		out = _d22_l107(level, feet, on_floor)
	elif lid == "L108":
		out = _d22_l108(level, feet, on_floor)
	elif lid == "L109":
		out = _d22_l109(level, feet, on_floor)
	else:
		out = _d22_l110(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15-D21 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d22_last_tap < 0.15:
		jump = false
	if jump:
		_d22_last_tap = _elapsed
	out["jump"] = jump
	return out


func _d23_haz(level: Dictionary, typ: String) -> Dictionary:
	for h in (level.get("hazards", []) as Array):
		if str((h as Dictionary).get("type", "")) == typ:
			return h
	return {}


func _d23_solids(level: Dictionary) -> Array:
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "solid":
			out.append(Rect2(float((p as Dictionary).get("x", 0.0)), float((p as Dictionary).get("y", 0.0)), float((p as Dictionary).get("w", 0.0)), float((p as Dictionary).get("h", 0.0))))
	return out


func _d23_bar_gaps(level: Dictionary, top_y: float) -> Array:
	# The uncovered x-intervals between the solid segments whose
	# top is top_y, within [0, 1280], as Rect2s (x, top_y, w, 42).
	# Mirror-aware: the level dict is mirrored in NM, so the gaps
	# mirror with it. Intervals under 10 px wide are edge slivers
	# (the bars stop 2 px short of the walls), not real gaps.
	var segs: Array = []
	for r in _d23_solids(level):
		var rr: Rect2 = r
		if absf(rr.position.y - top_y) <= 0.5:
			segs.append(rr)
	segs.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	var gaps: Array = []
	var cur := 0.0
	for s in segs:
		var sr: Rect2 = s
		if sr.position.x - cur >= 10.0:
			gaps.append(Rect2(cur, top_y, sr.position.x - cur, 42.0))
		cur = maxf(cur, sr.end.x)
	if 1280.0 - cur >= 10.0:
		gaps.append(Rect2(cur, top_y, 1280.0 - cur, 42.0))
	return gaps


func _d23_door_dir(level: Dictionary) -> float:
	# +1 when the door is to the right of the spawn, -1 when
	# to the left. Mirror-aware: the dict is mirrored in NM.
	var sp: Dictionary = level.get("spawn", {})
	var dr: Dictionary = level.get("door", {})
	return signf(float(dr.get("x", 0.0)) - float(sp.get("x", 0.0)))


func _d23_bullets() -> Array:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return []
	var v: Variant = _door_runtime.get("d23_bullets")
	if v == null:
		return []
	return v


func _d23_level_t() -> float:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return 0.0
	var v: Variant = _door_runtime.get("d23_level_t")
	if v == null:
		return 0.0
	return float(v)


func _d23_door_cx(level: Dictionary) -> float:
	# The live door centre-x (the runtime moves the L113 door
	# via set_live_centre; door_cx tracks it). Falls back to
	# the level dict's door x when the runtime is absent.
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("door_cx")
		if v != null and float(v) != 0.0:
			return float(v)
	var dr: Dictionary = level.get("door", {})
	return float(dr.get("x", 0.0))


func _d23_seek(feet: Vector2, tx: float) -> Dictionary:
	if absf(tx - feet.x) < 10.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(tx - feet.x), "jump": false, "waiting": false}


func _d23_bullet_jump(feet: Vector2, dir: float) -> bool:
	# A live bullet threatens the hero's body band (|cy - the
	# hero's centre| < 40) and is close in the direction of
	# travel (within 70 px ahead) or close behind (within 40
	# px, for the faster L114 corridor bullets that catch him
	# from behind). A jump lifts the feet 57 px, above the
	# 32-tall bullet's top edge, so it passes underneath.
	for b in _d23_bullets():
		var bd: Dictionary = b
		var cx := float(bd.get("cx", 0.0))
		var cy := float(bd.get("cy", 0.0))
		if absf(cy - (feet.y - 20.0)) >= 40.0:
			continue
		var dx := cx - feet.x
		if dir > 0.0 and dx > -40.0 and dx < 120.0:
			return true
		if dir < 0.0 and dx < 40.0 and dx > -120.0:
			return true
		if dir == 0.0 and absf(dx) < 50.0:
			return true
	return false


func _d23_bar_top(level: Dictionary, feet: Vector2) -> float:
	# The top y of the solid bar the hero stands on (feet
	# within 6 px), or -1 when airborne / on a row / pad.
	for r in _d23_solids(level):
		var rr: Rect2 = r
		if absf(rr.position.y - feet.y) <= 6.0 and rr.position.x - 8.0 <= feet.x and feet.x <= rr.end.x + 8.0:
			return rr.position.y
	return -1.0


func _d23_gap_block_rect() -> Rect2:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return Rect2()
	var v: Variant = _door_runtime.get("d23_gap_block_rect")
	if v == null:
		return Rect2()
	return v


func _d23_arrangement() -> String:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return "A"
	var v: Variant = _door_runtime.get("d23_arrangement")
	if v == null:
		return "A"
	return str(v)


func _d23_l111(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L111: run along the upper bar to the gap, jump the gun
	# bullets, drop to the floor through the gap, run to the
	# door. The gap is read from the level data (mirror-aware):
	# normal gap x946-1000 (centre 973), NM gap x280-334
	# (centre 307). The old hardcoded dir=1.0 + feet.x>=1000
	# flip ping-ponged the NM hero at x1000 (he runs left to
	# the mirrored gap, so x<1000 must keep going left, not
	# turn right) and the NM bullets killed him there.
	# The stream bullets and the hero move the same way at
	# nearly the same speed (238 vs 243), so the rightward
	# floor run is nearly safe -- the jump rule below is a
	# safety net for a bullet caught ahead at the turn. In NM
	# the hero lands on the floor LEFT of the mirrored stream
	# trigger (cx>=734) and runs further left, so the stream
	# never fires there either.
	var bar_top := _d23_bar_top(level, feet)
	var door_x := _d23_door_cx(level)
	if bar_top > 0.0 and absf(bar_top - 340.0) <= 6.0:
		# On the upper bar: run toward the gap between the
		# two bar segments (the way down to the floor).
		var gaps := _d23_bar_gaps(level, 340.0)
		var gap_cx := 973.0
		if gaps.size() > 0:
			gap_cx = (gaps[0] as Rect2).get_center().x
		var dir := signf(gap_cx - feet.x)
		if dir == 0.0:
			dir = _d23_door_dir(level)
		if _d23_bullet_jump(feet, dir):
			return {"dir": dir, "jump": true, "waiting": false}
		# Do NOT jump the gap: it is the way down to the floor.
		# Walking off the segment's edge drops straight
		# through it. Jumping it lands the hero on the far
		# segment in the gun's line of fire, where a
		# spawning bullet hits point-blank.
		return {"dir": dir, "jump": false, "waiting": false}
	if absf(feet.y - 484.0) <= 6.0:
		# On the floor: run straight to the door. The nub
		# turn (left to x546) is skipped: jumping the nub
		# to reach cx<=546 fires the floor stream at t~6 s,
		# and its first bullet meets the hero mid-jump at
		# (516,466) -- no double-jump. The autopilot wins in
		# ~5 s, before t=47.5 and without ever touching x546,
		# so no stream bullets spawn. The bullet-jump uses
		# the seek direction (mirror-aware: the NM hero runs
		# left and the NM bullets come from the right).
		var fdir := signf(door_x - feet.x)
		if fdir == 0.0:
			fdir = _d23_door_dir(level)
		if _d23_bullet_jump(feet, fdir):
			return {"dir": fdir, "jump": true, "waiting": false}
		return _d23_seek(feet, door_x)
	# Airborne: above the bar, steer toward the gap; falling
	# through it, steer toward the door side.
	if feet.y < 340.0:
		var gaps2 := _d23_bar_gaps(level, 340.0)
		if gaps2.size() > 0:
			var gdir := signf((gaps2[0] as Rect2).get_center().x - feet.x)
			if gdir == 0.0:
				gdir = _d23_door_dir(level)
			return {"dir": gdir, "jump": false, "waiting": false}
	return {"dir": _d23_door_dir(level), "jump": false, "waiting": false}


func _d23_l112(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L112 route A (fix round, DESIGN-SPEC rev. 4): walk the
	# top bar to the edge FARTHER from the door (left x712 in
	# normal, right x568 in nightmare -- computed from the
	# data via the top-bar rect and the live door cx), keep
	# walking that way while falling so the hero clears the
	# bar face (falls at cx~666 normal), then run on the
	# floor straight through the [1000,384] slot -- it is
	# kind `visual` now (D23-15), no jump at the block -- to
	# the door (1166,436). Route B (right-edge drop) is DEAD:
	# the hero falls off at centre x1285.5, past the floor's
	# right edge, out of the world. The first shot is at
	# 9.0 s and the win is at ~4 s, so the bullets never fire
	# on a clean attempt -- the bullet-jump below is a safety
	# net for a slow attempt / retry (the level clock never
	# resets, so a retry meets live bullets).
	if feet.y >= 420.0:
		_d23_l112_dropped = true
	if _d23_l112_dropped:
		# On the floor: head to the door, jumping live bullets.
		var door_x := _d23_door_cx(level)
		var dir := signf(door_x - feet.x)
		if _d23_bullet_jump(feet, dir):
			return {"dir": dir, "jump": true, "waiting": false}
		return _d23_seek(feet, door_x)
	# The top bar (the solid with top y292) and the drop edge
	# farther from the door.
	var door_cx := _d23_door_cx(level)
	var bar := Rect2()
	for r in _d23_solids(level):
		var rr: Rect2 = r
		if absf(rr.position.y - 292.0) <= 6.0:
			bar = rr
			break
	var drop_dir := -1.0
	if bar != Rect2():
		drop_dir = -1.0 if door_cx > bar.get_center().x else 1.0
	var bar_top := _d23_bar_top(level, feet)
	if bar_top > 0.0 and absf(bar_top - 292.0) <= 6.0:
		# On the top bar: walk to the far edge and off it.
		return {"dir": drop_dir, "jump": false, "waiting": false}
	if on_floor and bar_top > 0.0:
		# Standing on a lower block ([1240,336] / [1240,384]
		# -- should not happen on route A): walk to the door.
		var dx2 := _d23_door_cx(level)
		var d2 := signf(dx2 - feet.x)
		if _d23_bullet_jump(feet, d2):
			return {"dir": d2, "jump": true, "waiting": false}
		return _d23_seek(feet, dx2)
	# Airborne (falling off the bar's far edge): keep walking
	# the drop way so the hero clears the bar face instead of
	# landing on the [712,336] block below the bar.
	return {"dir": drop_dir, "jump": false, "waiting": false}


func _d23_l113_bar(level: Dictionary, feet: Vector2) -> int:
	# The bar index the hero stands on (0 = Bar 1, ... 4 =
	# Bar 5 / floor), or -1 when airborne.
	var tops: Array = [100.0, 196.0, 292.0, 388.0, 484.0]
	for i in range(tops.size()):
		if absf(float(tops[i]) - feet.y) <= 6.0:
			return i
	return -1


func _d23_l113_gap(level: Dictionary, bar: int) -> Rect2:
	# The open drop gap of the bar the hero stands on, as a
	# Rect2 (x-range, top y). The gaps are read from the level
	# data (mirror-aware): the uncovered intervals between the
	# bar's solid segments. Bar 1: the spawn gap. Bar 2 /
	# Bar 4: the single gap. Bar 3: TWO gaps -- the open one
	# is the one NOT filled by the live gap-block (the
	# runtime's rect is authoritative). Bar 5: no gap (floor).
	# The old hardcoded rects were normal-mode x values: in
	# NM the Bar-2 gap is on the LEFT (x282-332) but the
	# driver sought the normal right gap (x973), where NM
	# Bar 2 is solid -- the hero stood there for 60 s.
	if bar == 4:
		return Rect2()
	var tops: Array = [100.0, 196.0, 292.0, 388.0, 484.0]
	if bar < 0 or bar >= tops.size():
		return Rect2()
	var gaps := _d23_bar_gaps(level, float(tops[bar]))
	if gaps.is_empty():
		return Rect2()
	if gaps.size() == 1:
		return gaps[0]
	# Bar 3 (two gaps): the open one is not the blocked one.
	# When the block rect is unknown, the leftmost gap is the
	# default (the old code's default, in both modes).
	var gb := _d23_gap_block_rect()
	for g in gaps:
		var gr: Rect2 = g
		if gb.size.x <= 0.0 or not gr.intersects(gb):
			return gr
	return gaps[0]


func _d23_l113(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L113: descend bar by bar through the open gaps. The
	# Bar-3 crossing (x646 leftward) flips the guns and moves
	# the gap-block, so the open gap is re-read from the live
	# runtime rect every frame -- the hero turns around
	# mid-bar when the flip moves the block under him. Volley
	# bullets are jumped when they threaten the hero's lane;
	# a drop never starts into a threatened column. On Bar 5
	# the hero runs to the LIVE door side (the runtime moves
	# the door at the flip times; the win is at whichever
	# side is live when he arrives).
	var bar := _d23_l113_bar(level, feet)
	if bar < 0:
		# Airborne: steer toward the gap of the bar below.
		var below := -1
		var tops2: Array = [100.0, 196.0, 292.0, 388.0, 484.0]
		for i in range(tops2.size()):
			if float(tops2[i]) > feet.y:
				below = i
				break
		if below < 0:
			return {"dir": _d23_door_dir(level), "jump": false, "waiting": false}
		var g := _d23_l113_gap(level, below)
		if g.size.x > 0.0:
			return _d23_seek(feet, g.get_center().x)
		return {"dir": _d23_door_dir(level), "jump": false, "waiting": false}
	if bar == 4:
		# Bar 5 (floor): run to the live door, jumping volley
		# bullets (lane 5, cy 456) close ahead.
		var dx := _d23_door_cx(level)
		if _d23_bullet_jump(feet, signf(dx - feet.x)):
			return {"dir": signf(dx - feet.x), "jump": true, "waiting": false}
		return _d23_seek(feet, dx)
	# On Bar 1 the hero spawns over the gap and falls through
	# it on his own -- stand still (any run risks landing on
	# the bar instead of the gap).
	if bar == 0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	var gap := _d23_l113_gap(level, bar)
	var gx := gap.get_center().x
	# Jump a volley bullet threatening this bar's lane.
	var dir := signf(gx - feet.x)
	if _d23_bullet_jump(feet, dir):
		return {"dir": dir, "jump": true, "waiting": false}
	# Never drop into a threatened column: a live bullet in
	# the lane below, within 100 px of the gap centre, makes
	# the hero wait on this bar.
	if absf(gx - feet.x) < 40.0:
		var below_top := 0.0
		var tops3: Array = [100.0, 196.0, 292.0, 388.0, 484.0]
		if bar + 1 < tops3.size():
			below_top = float(tops3[bar + 1])
		for b in _d23_bullets():
			var bd: Dictionary = b
			var bcx := float(bd.get("cx", 0.0))
			var bcy := float(bd.get("cy", 0.0))
			if absf(bcy - (below_top - 29.0)) < 40.0 and absf(bcx - gx) < 100.0:
				return {"dir": 0.0, "jump": false, "waiting": true}
		# Walk off the gap edge (the drop is a walk-off, not a
		# jump -- the gap is directly below the edge).
		return {"dir": dir, "jump": false, "waiting": false}
	return _d23_seek(feet, gx)


func _d23_l114_pads(level: Dictionary) -> Array:
	# spring_pad entries sorted by bar top (ascending y).
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "spring_pad":
			out.append(p)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("y", 0.0)) < float(b.get("y", 0.0)))
	return out


func _d23_l114_rows(level: Dictionary) -> Array:
	# dash_row entries sorted by row_y (ascending = top first).
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "dash_row":
			out.append(p)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("row_y", 0.0)) < float(b.get("row_y", 0.0)))
	return out


func _d23_l114(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L114: corridor run right to T1, T1 launch, steer left to
	# T2, T2 launch, land on the dash rows, climb row by row
	# (48 px apart, one jump each) to the top row, walk left
	# off its edge onto the door ledge, run to the door. The
	# climb is data-driven: the next row up is the row
	# directly above the hero; the target segment is the one
	# nearest his x; he walks along his row to under it, then
	# jumps. Corridor / drift / dash-row bullets are jumped
	# when they threaten his band.
	var pads := _d23_l114_pads(level)
	var rows := _d23_l114_rows(level)
	var door_x := _d23_door_cx(level)
	# Which dash row is the hero on (feet within 6 px)?
	var cur_row := -1
	for i in range(rows.size()):
		if absf(float((rows[i] as Dictionary).get("row_y", 0.0)) - feet.y) <= 6.0:
			cur_row = i
			break
	# Pad-launch detection (the runtime's law, re-read here):
	# the hero's feet crossed a pad bar top downward since the
	# last frame. Advances the phase past the pad.
	if _d23_prev_feet != Vector2.ZERO:
		for pd in pads:
			var bar: Array = (pd as Dictionary).get("bar", [])
			if bar.size() == 4:
				var top := float(bar[1])
				var bx0 := float(bar[0])
				var bx1 := float(bar[0]) + float(bar[2])
				if _d23_prev_feet.y < top and feet.y >= top and feet.x >= bx0 - 4.0 and feet.x <= bx1 + 4.0:
					_d23_phase = min(_d23_phase + 1, 4)
	if cur_row >= 0:
		_d23_phase = 3
	# Corridor bullets threaten the floor run: jump them.
	if _d23_phase == 0:
		# On the floor (band 2, top 532): run to T1. T1 is
		# the LOWER pad (bar y496); T2 is the upper (bar
		# y401). The pads list is sorted by y, so the last
		# pad is the lowest (T1). The run direction is
		# data-first: normal T1 is to the RIGHT (cx 1072),
		# NM T1 is to the LEFT (cx 208). The old hardcoded
		# dir=1.0 + window [1003,1010] + approach 1020/950
		# sent the NM hero RIGHT, into the mirrored corridor
		# gun's fire, and he died on the floor. The jump
		# window is bar-relative: 37-44 px before the bar's
		# near edge in the approach direction (the descent
		# lands ~85 px past the jump start, inside the bar
		# span). Normal window [1003,1010] (bar [1047,1097],
		# approach from the left); NM window [270,277] (bar
		# [183,233], approach from the right). The whole body
		# must be past the band-1 ceiling edge before the
		# jump (else his head clips its underside at y478
		# and the jump rises only ~10 px). Only when moving
		# toward the pad: a jump while walking back through
		# the window would cross past the pad. Past the
		# window (overshoot / bullet dodge) walk back to
		# re-approach from the near side.
		var t1: Dictionary = pads[pads.size() - 1]
		var t1_bar: Array = (t1 as Dictionary).get("bar", [])
		var t1_cx := float(t1.get("x", 0.0)) + float(t1.get("w", 0.0)) * 0.5
		var run_dir := signf(t1_cx - feet.x)
		if run_dir == 0.0:
			run_dir = _d23_door_dir(level)
		if absf(feet.y - 532.0) <= 6.0:
			if _d23_bullet_jump(feet, run_dir):
				return {"dir": run_dir, "jump": true, "waiting": false}
			var win_lo := 0.0
			var win_hi := 0.0
			if t1_bar.size() == 4:
				var bx0 := float(t1_bar[0])
				var bx1 := float(t1_bar[0]) + float(t1_bar[2])
				if run_dir > 0.0:
					win_lo = bx0 - 44.0
					win_hi = bx0 - 37.0
				else:
					win_lo = bx1 + 37.0
					win_hi = bx1 + 44.0
			var moving := false
			if run_dir > 0.0:
				moving = _d23_prev_feet.x < feet.x
			else:
				moving = _d23_prev_feet.x > feet.x
			if feet.x >= win_lo and feet.x <= win_hi and moving:
				return {"dir": run_dir, "jump": true, "waiting": false}
			var approach_x := 0.0
			if run_dir > 0.0:
				approach_x = win_hi + 10.0
			else:
				approach_x = win_lo - 10.0
			if (run_dir > 0.0 and feet.x > win_hi) or (run_dir < 0.0 and feet.x < win_lo):
				if run_dir > 0.0:
					approach_x = win_hi - 60.0
				else:
					approach_x = win_lo + 60.0
			return _d23_seek(feet, approach_x)
		# Airborne above the floor: if the feet are below the
		# T1 bar top the launch has not fired yet -- steer to
		# T1; if above it, the launch fired (phase 1).
		if feet.y < 450.0:
			_d23_phase = 1
		return _d23_seek(feet, t1_cx)
	if _d23_phase == 1:
		# Airborne after the T1 launch: steer left to T2.
		var t2: Dictionary = pads[0]
		var t2_cx := float(t2.get("x", 0.0)) + float(t2.get("w", 0.0)) * 0.5
		if feet.y < 380.0:
			_d23_phase = 2
		return _d23_seek(feet, t2_cx)
	if _d23_phase == 2:
		# Airborne after the T2 launch: fall onto the lowest
		# dash row (y338 is the bottom row; the y290 row is
		# the one under the T2 flight path -- the hero falls
		# from apex ~234 and the first row he meets is y290
		# when steered to its segment). Steer to the y290
		# segment nearest T2's x.
		var row290: Dictionary = {}
		for r in rows:
			if absf(float((r as Dictionary).get("row_y", 0.0)) - 290.0) < 1.0:
				row290 = r
				break
		var tx := feet.x
		if not row290.is_empty():
			var best := 1e9
			for sg in ((row290 as Dictionary).get("segments", []) as Array):
				var sd: Dictionary = sg
				var c := (float(sd.get("x0", 0.0)) + float(sd.get("x1", 0.0))) * 0.5
				if absf(c - feet.x) < best:
					best = absf(c - feet.x)
					tx = c
		return _d23_seek(feet, tx)
	# Phase 3: on a dash row -- climb to the next row up.
	if cur_row == 0:
		# Top row (y98): walk off the edge over the door
		# ledge (the solid with top y146) onto it, then run
		# to the door. The ledge and the segment over it are
		# read from the data: normal ledge [0,146,226,44],
		# segment [140,176], exit LEFT past x140; NM ledge
		# [1054,146,226,44], segment [1104,1140], exit RIGHT
		# past x1140. The old hardcoded left/x140 sent the
		# NM hero off the wrong edge.
		var ledge := Rect2()
		for r in _d23_solids(level):
			var rr: Rect2 = r
			if absf(rr.position.y - 146.0) <= 0.5:
				ledge = rr
				break
		var exit_dir := -1.0
		var exit_x := 140.0
		if ledge.size.x > 0.0:
			var ledge_cx := ledge.get_center().x
			for sg in ((rows[0] as Dictionary).get("segments", []) as Array):
				var sd: Dictionary = sg
				var sx0 := float(sd.get("x0", 0.0))
				var sx1 := float(sd.get("x1", 0.0))
				if sx1 >= ledge.position.x and sx0 <= ledge.end.x:
					exit_dir = signf(ledge_cx - (sx0 + sx1) * 0.5)
					if exit_dir == 0.0:
						exit_dir = -1.0
					if exit_dir < 0.0:
						exit_x = sx0
					else:
						exit_x = sx1
					break
		if (exit_dir < 0.0 and feet.x <= exit_x) or (exit_dir > 0.0 and feet.x >= exit_x):
			return {"dir": exit_dir, "jump": false, "waiting": false}
		return _d23_seek(feet, exit_x)
	var next_row: Dictionary = rows[cur_row - 1]
	var next_y := float(next_row.get("row_y", 0.0))
	# The target segment on the next row: the one nearest the
	# hero's x (by distance to its interval).
	var best_seg: Dictionary = {}
	var best_d := 1e9
	for sg in ((next_row as Dictionary).get("segments", []) as Array):
		var sd2: Dictionary = sg
		var x0 := float(sd2.get("x0", 0.0))
		var x1 := float(sd2.get("x1", 0.0))
		var d := 0.0
		if feet.x < x0:
			d = x0 - feet.x
		elif feet.x > x1:
			d = feet.x - x1
		if d < best_d:
			best_d = d
			best_seg = sd2
	if best_seg.is_empty():
		return _d23_seek(feet, door_x)
	var sx0 := float(best_seg.get("x0", 0.0))
	var sx1 := float(best_seg.get("x1", 0.0))
	if feet.x >= sx0 - 5.0 and feet.x <= sx1 + 5.0:
		# Under the target segment: jump up to it (48 px,
		# the frozen jump rises 57). Steer to its centre.
		return {"dir": signf((sx0 + sx1) * 0.5 - feet.x), "jump": true, "waiting": false}
	# Walk along this row toward the target segment's edge.
	if _d23_bullet_jump(feet, signf(sx0 - feet.x)):
		return {"dir": signf(sx0 - feet.x), "jump": true, "waiting": false}
	return _d23_seek(feet, clampf(feet.x, sx0, sx1) if feet.x < sx0 else sx1)


func _d23_l115_pads(level: Dictionary) -> Array:
	# spring_pad entries (bar top y, centre x).
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		if str((p as Dictionary).get("kind", "")) == "spring_pad":
			out.append({"y": float((p as Dictionary).get("y", 0.0)), "cx": float((p as Dictionary).get("x", 0.0)) + float((p as Dictionary).get("w", 0.0)) * 0.5})
	return out


func _d23_l115_tower_side(level: Dictionary, door_x: float) -> float:
	# The winning chain climbs on the same side of the
	# door as the VISUAL tower pillar (D23-16, DESIGN-
	# SPEC rev. 4): the hero must approach the tower
	# from the open side. Normal: the visual pillar
	# (cx 670) is right of the door (638), so the chain
	# is the right-side pads (y570 920 -> y474 1022 ->
	# y328 926 -> y232 734). Nightmare mirrors it
	# (visual cx 610 < door 642 -> left-side pads
	# 360 -> 258 -> 354 -> 546). Returns +1.0 / -1.0,
	# or 0.0 when the pillar is not found (no bias).
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) == "visual" and absf(float(pd.get("y", -1.0)) - 0.0) <= 1.0 and absf(float(pd.get("h", -1.0)) - 144.0) <= 1.0:
			var pcx := float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) * 0.5
			return signf(pcx - door_x)
	return 0.0


func _d23_l115(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L115: bounce pad to pad up the tower. The target pad is
	# LATCHED for a whole flight: it is picked when the hero
	# is on the floor (the y570 row, the only row a plain
	# jump can reach) or right after a launch (the pads with
	# bar top between the launch apex and the launch bar),
	# and it is NOT re-picked mid-flight. The old sliding
	# window re-picked every frame: on the floor it chose the
	# y424 pad at cx 494 (2 px from the spawn) and the hero
	# jumped straight up under it forever, and mid-rise it
	# switched from y474 to y328 and the hero ran out of
	# flight time reversing. The boomerang is slow (93 out /
	# 80 back) and the climb is ~5 s, before the first spawn
	# at 10.4 s -- the bullet rule below is a safety net for
	# a slow attempt / retry.
	var pads := _d23_l115_pads(level)
	var door_x := _d23_door_cx(level)
	# The tower base block top (the win platform).
	var tower_top := 146.0
	var tower_cx := door_x
	# Launch detection (the runtime's law): the feet crossed
	# a pad bar top downward since the last frame. The span
	# is the bar span +/- 4 px, the runtime's own tolerance.
	# Records the launch bar and clears the latched target
	# so a new one is picked for the next flight.
	if _d23_prev_feet != Vector2.ZERO:
		for pd in pads:
			var top := float(pd.get("y", 0.0))
			var cx := float(pd.get("cx", 0.0))
			if _d23_prev_feet.y < top and feet.y >= top and feet.x >= cx - 24.0 and feet.x <= cx + 24.0:
				_d23_l115_launch_y = top
				_d23_l115_target = {}
	# The tower: only after a launch from the top row (y232)
	# -- the hero's apex from a y328 launch (134) is above
	# the tower level but the flight is too short to reach
	# the base block from the y328 pad, so the y232 pad is
	# still the target until it fires. Once the y232 launch
	# has fired, steer to the tower block and drop onto it,
	# then run to the door.
	if _d23_l115_launch_y <= 232.0 and feet.y < 200.0:
		if absf(feet.y - tower_top) <= 6.0 and on_floor:
			return _d23_seek(feet, door_x)
		return _d23_seek(feet, tower_cx)
	# If the hero is back on the floor but the latched target
	# is a high pad (he fell back down after a miss), clear it
	# so a y570 pad is re-picked -- otherwise he stands under
	# a y232 pad forever waiting for it (game trace: x532.5,
	# waiting for the y232 pad at cx 540, never jumps).
	if on_floor and absf(feet.y - 580.0) <= 6.0 and not _d23_l115_target.is_empty() and absf(float(_d23_l115_target.get("y", 0.0)) - 570.0) > 1.0:
		_d23_l115_target = {}
	# Pick the target pad if none is latched.
	if _d23_l115_target.is_empty():
		var lo := _d23_l115_launch_y - 194.0
		var hi := _d23_l115_launch_y
		if on_floor and absf(feet.y - 580.0) <= 6.0:
			# On the floor: only the y570 row is in reach of a
			# plain jump (rise 57), whatever the last launch
			# was -- a fall back to the floor resets the chain.
			# (The old launch_y > 570 test re-picked a high pad
			# after a fall, because launch_y stays 328.)
			lo = 520.0
			hi = 580.0
		var best: Dictionary = {}
		var best_d := 1e9
		# Tower-side bias (fix round, DESIGN-SPEC rev. 4,
		# D23-16): the winning chain is on the visual-
		# pillar side of the door -- the left y232 pad
		# (540) can never win in normal mode, and the
		# right one (734) can never win in nightmare.
		var side := _d23_l115_tower_side(level, door_x)
		for pd2 in pads:
			var py := float(pd2.get("y", 0.0))
			if py <= lo or py >= hi:
				continue
			if side != 0.0 and signf(float(pd2.get("cx", 0.0)) - door_x) != side:
				continue
			var d := absf(float(pd2.get("cx", 0.0)) - feet.x)
			if d < best_d:
				best_d = d
				best = pd2
		if best.is_empty():
			# Fallback: no tower-side pad in reach --
			# nearest pad overall (the old behaviour).
			for pd2 in pads:
				var py := float(pd2.get("y", 0.0))
				if py <= lo or py >= hi:
					continue
				var d := absf(float(pd2.get("cx", 0.0)) - feet.x)
				if d < best_d:
					best_d = d
					best = pd2
		_d23_l115_target = best
		# Aim point: the edge of the target pad toward the pad
		# AFTER it, so the launch from the target starts as far
		# toward the next pad as possible. The y328->y232 step
		# is 190 px centre-to-centre but only ~147 px of
		# horizontal range per launch, so launching from the
		# target's centre misses by ~24 px (game trace: crossed
		# y232 at x~496, bar [520,560]); launching from its
		# edge (18 px over) plus the runtime's +/-4 px launch
		# tolerance closes the gap.
		if not _d23_l115_target.is_empty():
			var by2 := float(_d23_l115_target.get("y", 0.0))
			var bcx2 := float(_d23_l115_target.get("cx", 0.0))
			var next_cx := tower_cx
			var next_d := 1e9
			var found_next := false
			for pd3 in pads:
				var py3 := float(pd3.get("y", 0.0))
				if py3 <= by2 - 194.0 or py3 >= by2:
					continue
				if side != 0.0 and signf(float(pd3.get("cx", 0.0)) - door_x) != side:
					continue
				var d3 := absf(float(pd3.get("cx", 0.0)) - bcx2)
				if d3 < next_d:
					next_d = d3
					next_cx = float(pd3.get("cx", 0.0))
					found_next = true
			if not found_next:
				# Fallback: no tower-side pad above --
				# nearest pad above overall.
				for pd3 in pads:
					var py3 := float(pd3.get("y", 0.0))
					if py3 <= by2 - 194.0 or py3 >= by2:
						continue
					var d3 := absf(float(pd3.get("cx", 0.0)) - bcx2)
					if d3 < next_d:
						next_d = d3
						next_cx = float(pd3.get("cx", 0.0))
			var aim := bcx2
			if next_cx > bcx2:
				aim = bcx2 + 22.0
			elif next_cx < bcx2:
				aim = bcx2 - 22.0
			_d23_l115_target["aim_x"] = aim
	if _d23_l115_target.is_empty():
		# No pad in reach: steer to the tower (a fallback --
		# the chain should not strand him).
		return _d23_seek(feet, tower_cx)
	var bcx := float(_d23_l115_target.get("cx", 0.0))
	var aim_x := float(_d23_l115_target.get("aim_x", bcx))
	if on_floor and absf(feet.y - 580.0) <= 6.0:
		# On the floor: run to the pad and jump in the window
		# 73-97 px before its cx on the approach side: the
		# feet cross the bar top (y570) on the way DOWN ~85
		# px past the jump start, inside the 40-px bar. The
		# old |dx| < 45 window jumped too late and the
		# crossing landed past the pad, so the launch never
		# fired and the hero oscillated around the pad.
		if absf(bcx - feet.x) >= 73.0 and absf(bcx - feet.x) <= 97.0:
			return {"dir": signf(bcx - feet.x), "jump": true, "waiting": false}
		return _d23_seek(feet, bcx)
	# Airborne: steer to the latched pad's aim point (its
	# edge toward the next pad), not its centre. Dodge the
	# boomerang when it is close. Settle threshold is 4 px,
	# NOT _d23_seek's 10 px: the aim is up to 18 px off the
	# pad centre, so a 10 px stop can strand the hero up to
	# 28 px off-centre -- outside the pad bar and the
	# runtime's +/-4 px launch window (round 5: stopped at
	# x281.4 for a y474 pad ending at 274, missed by 3.4 px
	# and fell to the floor). Within 4 px of the aim the hero
	# is inside the launch window.
	if _d23_bullet_jump(feet, signf(aim_x - feet.x)):
		return {"dir": signf(aim_x - feet.x), "jump": true, "waiting": false}
	if absf(aim_x - feet.x) < 4.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return {"dir": signf(aim_x - feet.x), "jump": false, "waiting": false}


func _d23_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L111" and lid != "L112" and lid != "L113" and lid != "L114" and lid != "L115":
		return {}
	# Harness mode has no runtime (no live bullets, no live
	# door side), so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L111":
		out = _d23_l111(level, feet, on_floor)
	elif lid == "L112":
		out = _d23_l112(level, feet, on_floor)
	elif lid == "L113":
		out = _d23_l113(level, feet, on_floor)
	elif lid == "L114":
		out = _d23_l114(level, feet, on_floor)
	else:
		out = _d23_l115(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15-D22 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d23_last_tap < 0.15:
		jump = false
	if jump:
		_d23_last_tap = _elapsed
	out["jump"] = jump
	_d23_prev_feet = feet
	return out


func _d24_charge_step(hold_frames: int, on_floor: bool) -> bool:
	# Returns jump (held) for this frame. Start only on the
	# floor; hold `hold_frames` frames, then release (launch)
	# on the next frame. Total held frames == hold_frames,
	# the same convention as the G7 probe (press, hold H
	# frames, release).
	if _d24_charging:
		if _d24_hold_left > 0:
			_d24_hold_left -= 1
			return true
		_d24_charging = false
		_d24_launched = true
		return false
	if on_floor:
		_d24_charging = true
		_d24_hold_left = hold_frames - 1
		return true
	return false


func _d24_dir_to(feet: Vector2, tx: float) -> float:
	if absf(tx - feet.x) < 4.0:
		return 0.0
	return signf(tx - feet.x)


func _d24_solid_centre(level: Dictionary, top_y: float) -> float:
	# Centre x of the solid platform whose top is top_y
	# (mirror-aware: the dict is mirrored in NM). Falls back
	# to the door x when no such solid exists.
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) == "solid" and absf(float(pd.get("y", 0.0)) - top_y) <= 1.0:
			return float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) * 0.5
	var dr: Dictionary = level.get("door", {})
	return float(dr.get("x", 0.0))


func _d24_l116(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L116: run under the hanging pillars to the door. The
	# pillars' tips (y250-254) are 187 px above the hero's
	# head (y441) -- no jumps needed.
	var door_x := _d23_door_cx(level)
	var d := _d24_dir_to(feet, door_x)
	if d == 0.0:
		d = _d23_door_dir(level)
	return {"dir": d, "jump": false, "waiting": false}


func _d24_l117(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L117: the official hero does NOT land on the intermediate
	# steps (spec §2.2: floor -> apex -> floor arcs, last
	# detection (628,128) rising into the door). The win is a
	# single big jump from the floor at the door centre: the
	# door rect [620,48,36,54] overlaps the hero's rect as soon
	# as his feet rise past y141 (rect top below y102), well
	# before his head bonks the S3 underside (y64, feet 103).
	# H=36 (G7-measured rise ~510, apex feet ~112) clears the
	# win line with margin. No steering in flight (straight
	# up). Self-retrying: a failed jump lands back on the floor
	# and the driver jumps again.
	var door_x := _d23_door_cx(level)
	if _d24_charging:
		return {"dir": 0.0, "jump": _d24_charge_step(36, on_floor), "waiting": false}
	if not on_floor:
		return {"dir": 0.0, "jump": false, "waiting": false}
	if absf(feet.x - door_x) <= 10.0:
		return {"dir": 0.0, "jump": _d24_charge_step(36, true), "waiting": false}
	return {"dir": _d24_dir_to(feet, door_x), "jump": false, "waiting": false}


func _d24_step_edge(level: Dictionary, top_y: float, ddir: float) -> float:
	# The x of the solid step's edge facing the approach
	# (the hero climbs against the door direction: normal
	# mode approaches from the left, so the step's left
	# edge; nightmare mirrors it).
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) == "solid" and absf(float(pd.get("y", 0.0)) - top_y) <= 1.0:
			if ddir > 0.0:
				return float(pd.get("x", 0.0))
			return float(pd.get("x", 0.0)) + float(pd.get("w", 0.0))
	var dr: Dictionary = level.get("door", {})
	return float(dr.get("x", 0.0))


func _d24_l118(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L118: run left along the floor to the door. The teeth
	# (lowest tips y344) are 131 px above the hero's head
	# (y487) -- no jumps needed.
	var door_x := _d23_door_cx(level)
	var d := _d24_dir_to(feet, door_x)
	if d == 0.0:
		d = _d23_door_dir(level)
	return {"dir": d, "jump": false, "waiting": false}


func _d24_row_y_at(level: Dictionary, feet: Vector2) -> float:
	# The row_y of the dash row the hero stands on (feet
	# within 6 px), or -1.0 when on no row.
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) == "dash_row" and absf(float(pd.get("row_y", -1.0)) - feet.y) <= 6.0:
			return float(pd.get("row_y", -1.0))
	return -1.0


func _d24_l119_side(row_y: float, is_mirror: bool) -> float:
	# Exit side per row in NORMAL coordinates (144 left,
	# 192 right, 240 right, 336 left, 432 right); flipped in
	# nightmare (the dict is mirrored, so the route mirrors).
	var s := 1.0
	if absf(row_y - 144.0) <= 6.0 or absf(row_y - 336.0) <= 6.0:
		s = -1.0
	elif absf(row_y - 192.0) <= 6.0 or absf(row_y - 240.0) <= 6.0 or absf(row_y - 432.0) <= 6.0:
		s = 1.0
	return -s if is_mirror else s


func _d24_row_exit_x(level: Dictionary, row_y: float, feet_x: float, side: float) -> float:
	# The drop target x for the current row: the dash-row
	# BOUNDING-BOX end in the exit direction, 8 px outward
	# (past the edge, so the hero walks off instead of
	# stopping on the lip). The segments are VISUAL ONLY --
	# platform_node.gd gives dash_row a one-way BOUNDING-BOX
	# shape (D23-3 fallback), so the hero stands on the
	# whole bbox and the gaps never catch him.
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) == "dash_row" and absf(float(pd.get("row_y", -1.0)) - row_y) <= 1.0:
			if side < 0.0:
				return float(pd.get("x", 0.0)) - 8.0
			return float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) + 8.0
	return -1.0


func _d24_next_row_centre(level: Dictionary, row_y: float) -> float:
	# Centre x of the next dash row below row_y (the smallest
	# row_y greater than row_y), or -1.0 when there is none.
	var best_y := 1e9
	var best_cx := -1.0
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "dash_row":
			continue
		var ry := float(pd.get("row_y", -1.0))
		if ry > row_y + 1.0 and ry < best_y:
			best_y = ry
			best_cx = float(pd.get("x", 0.0)) + float(pd.get("w", 0.0)) * 0.5
	return best_cx


func _d24_l119(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L119: zigzag drop route down the dash-row bboxes.
	# The rows are continuous bbox platforms (segments are
	# visual only), so the hero walks on each row's full
	# bbox and walks off an end to drop. While falling he
	# steers toward the next row's bbox centre -- walking
	# off in the exit direction would drift him past the
	# next row's edge (diag_l119: he fell past y192-y528
	# to his death at x48.8). The y528 bbox is continuous
	# [332,944], so the hero walks straight to the door.
	# Walking right on y192 crosses cx>=820 (460 in NM)
	# after the drop, which fires the descending-ceiling
	# trigger; the remaining route takes ~6 s against a
	# ~22 s ceiling window. No jumps.
	var door_x := _d23_door_cx(level)
	if not on_floor:
		# Falling: steer toward the next row's bbox centre
		# (or the door when there is no row below).
		var ncx := _d24_next_row_centre(level, _d24_last_row_y)
		if ncx < 0.0:
			ncx = door_x
		return {"dir": _d24_dir_to(feet, ncx), "jump": false, "waiting": false}
	var row_y := _d24_row_y_at(level, feet)
	if row_y < 0.0:
		var d := _d24_dir_to(feet, door_x)
		if d == 0.0:
			d = _d23_door_dir(level)
		return {"dir": d, "jump": false, "waiting": false}
	_d24_last_row_y = row_y
	if absf(row_y - 528.0) <= 6.0:
		# Bottom row: walk to the door.
		var d2 := _d24_dir_to(feet, door_x)
		if d2 == 0.0:
			d2 = _d23_door_dir(level)
		return {"dir": d2, "jump": false, "waiting": false}
	var spawn: Dictionary = level.get("spawn", {})
	var is_mirror := float(spawn.get("x", 0.0)) > 640.0
	var side := _d24_l119_side(row_y, is_mirror)
	_d24_exit_dir = side
	# Walk in the exit direction until the hero falls off the
	# row's edge. Do NOT steer to a drop_x: _d24_dir_to's 4 px
	# dead zone stops the hero 0.8 px short of the target,
	# where his rect still overlaps the row's lip by 0.3 px
	# and he stands there forever (autopilot-d24-trace.log:
	# stuck at (372.8,335.9) from t=7.0). The falling branch
	# steers toward the next row's bbox centre.
	return {"dir": side, "jump": false, "waiting": false}


func _d24_pits(level: Dictionary) -> Array:
	# Floor pits as [{x0, x1}] (gaps between the solid floor
	# segments at y574, sorted by x0). Mirror-aware: the dict
	# is mirrored in NM, so the gaps are the mirrored pits.
	var segs: Array = []
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) == "solid" and absf(float(pd.get("y", 0.0)) - 574.0) <= 1.0:
			segs.append([float(pd.get("x", 0.0)), float(pd.get("x", 0.0)) + float(pd.get("w", 0.0))])
	segs.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out: Array = []
	for i in range(segs.size() - 1):
		out.append({"x0": float((segs[i] as Array)[1]), "x1": float((segs[i + 1] as Array)[0])})
	return out


func _d24_next_pit(level: Dictionary, feet: Vector2, ddir: float) -> Dictionary:
	# The first pit ahead in the door direction (its far
	# edge still ahead of the hero), or {} when all pits are
	# cleared.
	var pits := _d24_pits(level)
	if ddir > 0.0:
		for pit in pits:
			var pd: Dictionary = pit
			if float(pd.get("x1", 0.0)) > feet.x + 4.0:
				return pd
	else:
		for i in range(pits.size() - 1, -1, -1):
			var pd2: Dictionary = pits[i]
			if float(pd2.get("x0", 0.0)) < feet.x - 4.0:
				return pd2
	return {}


func _d24_l120(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L120: clear each floor pit with a charged jump (H=30,
	# rise 384.5, apex feet ~190, head ~158 -- safely above
	# the ceiling band at y100-140). Take off 100 px before
	# the pit's near edge; the flight covers up to ~336 px
	# and lands ~200 px past the pit's far edge. No
	# auto-bounce: jump stays released in flight, so each
	# jump is a fresh charge from a chosen takeoff. After
	# the last pit, run to the door.
	var door_x := _d23_door_cx(level)
	var ddir := _d23_door_dir(level)
	if _d24_charging:
		return {"dir": 0.0, "jump": _d24_charge_step(30, on_floor), "waiting": false}
	if not on_floor:
		return {"dir": ddir, "jump": false, "waiting": false}
	var pit := _d24_next_pit(level, feet, ddir)
	if pit.is_empty():
		var d := _d24_dir_to(feet, door_x)
		if d == 0.0:
			d = ddir
		return {"dir": d, "jump": false, "waiting": false}
	var near_edge := float(pit.get("x0", 0.0)) if ddir > 0.0 else float(pit.get("x1", 0.0))
	var takeoff_x := near_edge - 100.0 * ddir
	if absf(feet.x - takeoff_x) <= 10.0:
		return {"dir": 0.0, "jump": _d24_charge_step(30, true), "waiting": false}
	return {"dir": _d24_dir_to(feet, takeoff_x), "jump": false, "waiting": false}


func _d24_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L116" and lid != "L117" and lid != "L118" and lid != "L119" and lid != "L120":
		return {}
	# Harness mode has no runtime (no live ceiling / pits), so
	# there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L116":
		out = _d24_l116(level, feet, on_floor)
	elif lid == "L117":
		out = _d24_l117(level, feet, on_floor)
	elif lid == "L118":
		out = _d24_l118(level, feet, on_floor)
	elif lid == "L119":
		out = _d24_l119(level, feet, on_floor)
	else:
		out = _d24_l120(level, feet, on_floor)
	# NO 0.15 s pulse guard (D15-D23 pattern): D24 charges
	# are hold-frame managed by _d24_charge_step, and a held
	# jump would auto-bounce on landing.
	return out


func _d25_charge_step(hold_frames: int, on_floor: bool) -> bool:
	# Returns jump (held) for this frame. Start only on the floor;
	# hold `hold_frames` frames, then release (launch) on the next
	# frame. Total held frames == hold_frames, the same convention
	# as the G7 probe and _d24_charge_step.
	if _d25_charging:
		if _d25_hold_left > 0:
			_d25_hold_left -= 1
			return true
		_d25_charging = false
		_d25_launched = true
		return false
	if on_floor:
		_d25_charging = true
		_d25_hold_left = hold_frames - 1
		return true
	return false


func _d25_dir_to(feet: Vector2, tx: float) -> float:
	if absf(tx - feet.x) < 4.0:
		return 0.0
	return signf(tx - feet.x)


func _d25_door_cx(level: Dictionary) -> float:
	# The live sliding-door centre-x (the runtime slides the L124
	# door via set_live_centre; d25_door_cx tracks it). Falls back
	# to the level dict's door x when the runtime is absent.
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get("d25_door_cx")
		if v != null and float(v) != 0.0:
			return float(v)
	var dr: Dictionary = level.get("door", {})
	return float(dr.get("x", 0.0))


func _d25_door_moved() -> bool:
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return false
	var v: Variant = _door_runtime.get("d25_door_moved")
	if v == null:
		return false
	return bool(v)


func _d25_jump_frames(dfeet: float) -> int:
	# Frames from takeoff until the feet first reach dfeet (relative
	# to takeoff) while falling, under the frozen jump law (vy0 -570,
	# g 3110, terminal fall 600, dt 1/60, move-then-gravity order as
	# in player.gd). dfeet < 0: climbing (target above takeoff);
	# dfeet >= 0: level / dropping. Verified against the D24 sim:
	# dfeet 0 -> 23 frames (93.2 px), -48 -> 16 (64.8 px),
	# -50 -> 15 (60.8 px), -52 -> 14 (56.7 px), +194 -> 43.
	var vy := -570.0
	var feet := 0.0
	for f in range(1, 40):
		feet += vy / 60.0
		vy = minf(vy + 3110.0 / 60.0, 600.0)
		if vy > 0.0 and feet >= dfeet:
			return f
	return 39


func _d25_land_dx(dfeet: float) -> float:
	# Horizontal distance (px) covered by a frozen jump until the
	# feet reach dfeet while falling, at full run speed 243 px/s.
	return float(_d25_jump_frames(dfeet)) * 243.0 / 60.0


func _d25_stand_span(level: Dictionary, feet: Vector2) -> Vector2:
	# The (x0, x1) span of the platform the hero stands on (feet
	# within 6 px of its top, x within 8 px of its span), or
	# (-1, -1) when airborne / on no platform. Used to clamp a
	# jump takeoff onto the platform the hero actually stands on.
	# Kinds the D25 hero jumps from: dash_row, solid (incl. the
	# L122 one-way bands), popup_block, pit_segment.
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		var k := str(pd.get("kind", ""))
		var top := -1.0
		if k == "dash_row":
			top = float(pd.get("row_y", -1.0))
		elif k == "solid" or k == "popup_block" or k == "pit_segment":
			top = float(pd.get("y", -1.0))
		else:
			continue
		if top < 0.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		if absf(top - feet.y) <= 6.0 and feet.x >= x0 - 8.0 and feet.x <= x1 + 8.0:
			return Vector2(x0, x1)
	return Vector2(-1.0, -1.0)


func _d25_target(cx: float, top_y: float, x0: float, x1: float) -> Dictionary:
	return {"cx": cx, "top_y": top_y, "x0": x0, "x1": x1}


func _d25_dash_target(level: Dictionary, row_y: float, x_lo: float, x_hi: float) -> Dictionary:
	# The dash-row segment at row_y whose span overlaps
	# [x_lo, x_hi] (dict coordinates -- mirror-aware), as a
	# target dict, or {} when there is none.
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "dash_row":
			continue
		if absf(float(pd.get("row_y", -1.0)) - row_y) > 1.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		if x1 < x_lo or x0 > x_hi:
			continue
		return _d25_target((x0 + x1) * 0.5, row_y, x0, x1)
	return {}


func _d25_bar_target(level: Dictionary, top_y: float, x_lo: float, x_hi: float) -> Dictionary:
	# The BAR at top_y overlapping [x_lo, x_hi] (a solid with
	# height <= 60), or {} when there is none. _d25_solid_target
	# returns the FIRST solid at the top, which is a tall BLOCK
	# when one shares the top (L121: the right block [1096,96,
	# 182,286] sorts before the top-bar right segment [664,96,
	# 284,46] -- run 3 jumped toward the block, not the bar, and
	# died on the wrong side).
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		if absf(float(pd.get("y", -1.0)) - top_y) > 1.0:
			continue
		if float(pd.get("h", 0.0)) > 60.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		if x1 < x_lo or x0 > x_hi:
			continue
		return _d25_target((x0 + x1) * 0.5, top_y, x0, x1)
	return {}


func _d25_solid_target(level: Dictionary, top_y: float, x_lo: float, x_hi: float) -> Dictionary:
	# The solid platform whose top is top_y and whose span
	# overlaps [x_lo, x_hi] (dict coordinates), as a target
	# dict, or {} when there is none.
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		if absf(float(pd.get("y", -1.0)) - top_y) > 1.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		if x1 < x_lo or x0 > x_hi:
			continue
		return _d25_target((x0 + x1) * 0.5, top_y, x0, x1)
	return {}


func _d25_next_above(targets: Array, feet: Vector2) -> Dictionary:
	# The target strictly above the hero's feet, or {} when the
	# hero is at/above the top. Among the rows at the NEXT height
	# (the maximal top_y above feet.y), pick the one whose centre
	# is NEAREST the hero's feet -- the first row at that height
	# is the wrong one when a level has two rows at the same
	# height on the same side (L125 y192: the middle [668,704]
	# sorts before the right [764,802], but the climb from the
	# y240 right row must go to the right one -- run 3 fell into
	# the gap between them). The climb re-selects from the
	# hero's CURRENT row every frame, so a fall just re-climbs
	# from the lower row (self-healing).
	var best_y := -1e9
	for t in targets:
		var td: Dictionary = t
		var ty := float(td.get("top_y", 0.0))
		if ty < feet.y - 6.0 and ty > best_y:
			best_y = ty
	if best_y < -1e8:
		return {}
	var best := {}
	var best_d := 1e9
	for t in targets:
		var td: Dictionary = t
		if absf(float(td.get("top_y", 0.0)) - best_y) <= 1.0:
			var d := absf(float(td.get("cx", 0.0)) - feet.x)
			if d < best_d:
				best_d = d
				best = td
	return best


func _d25_next_below(targets: Array, feet: Vector2) -> Dictionary:
	# The first target (ordered top-to-bottom) strictly below the
	# hero's feet, or {} when the hero is at/below the bottom.
	for t in targets:
		var td: Dictionary = t
		if float(td.get("top_y", 0.0)) > feet.y + 6.0:
			return td
	return {}


func _d25_climb_target(targets: Array, feet: Vector2, on_floor: bool) -> Dictionary:
	# The climb target for this frame. Selected from the hero's
	# STANDING row on landing (on_floor) and remembered while
	# airborne: recomputing from airborne feet advances the target
	# mid-jump (the feet cross the next row's level before landing
	# on it), steering the hero toward a row he cannot reach in
	# this jump -- he falls back to the row below and loops forever
	# (autopilot run 2, all five levels). The remembered target is
	# reused only while it is still one of this phase's targets.
	if not on_floor and not _d25_air_target.is_empty():
		for t in targets:
			var td: Dictionary = t
			if absf(float(td.get("top_y", 0.0)) - float(_d25_air_target.get("top_y", 0.0))) <= 1.0 and absf(float(td.get("x0", 0.0)) - float(_d25_air_target.get("x0", 0.0))) <= 1.0:
				return _d25_air_target
	var tgt := _d25_next_above(targets, feet)
	_d25_air_target = tgt
	return tgt


func _d25_dash_target_doorward(level: Dictionary, row_y: float, feet: Vector2, ddir: float) -> Dictionary:
	# The dash-row segment at row_y doorward of the hero's feet
	# and nearest to them (dict coordinates -- mirror-aware), or
	# {} when there is none. _d25_dash_target returns the FIRST
	# segment at the row, which is the wrong one when the route
	# crosses to the far side (L123 phase 3: the first y192 row
	# is the left [188,274], but the falling hero needs the right
	# [908,994]).
	var best := {}
	var best_d := 1e9
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "dash_row":
			continue
		if absf(float(pd.get("row_y", -1.0)) - row_y) > 1.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		var cx := (x0 + x1) * 0.5
		var d := (cx - feet.x) * ddir
		if d <= 0.0 or d >= best_d:
			continue
		best_d = d
		best = _d25_target(cx, row_y, x0, x1)
	return best


func _d25_solid_near(level: Dictionary, top_y: float, tx: float) -> Dictionary:
	# The solid platform whose top is top_y and whose centre is
	# nearest tx (dict coordinates), or {} when there is none.
	# _d25_solid_target returns the FIRST match, which is the wrong
	# ledge when two share a top (L123 phase 4: the left ledge
	# [0,386] sorts before the right [1192,386]).
	var best := {}
	var best_d := 1e9
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		if absf(float(pd.get("y", -1.0)) - top_y) > 1.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		var cx := (x0 + x1) * 0.5
		var d := absf(cx - tx)
		if d >= best_d:
			continue
		best_d = d
		best = _d25_target(cx, top_y, x0, x1)
	return best


func _d25_top_bar(level: Dictionary, side: float) -> Dictionary:
	# The top bar (a long solid with top in [130,150]) whose centre
	# is on `side` of x640 (+1: right half, -1: left half), or {}
	# when there is none. The two L124 top bars keep their tops
	# under mirroring (left bar 136, right bar 144), so the near/far
	# bar is selected by SIDE (spawn side / door side), never by a
	# hardcoded top_y (the run-2 code had the tops swapped and
	# steered the hero toward the far bar mid-climb).
	var best := {}
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		var y := float(pd.get("y", -1.0))
		if y < 130.0 or y > 150.0:
			continue
		if float(pd.get("w", 0.0)) < 100.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		var cx := (x0 + x1) * 0.5
		if side > 0.0 and cx <= 640.0:
			continue
		if side < 0.0 and cx >= 640.0:
			continue
		best = _d25_target(cx, y, x0, x1)
	return best


func _d25_climb_to(level: Dictionary, feet: Vector2, on_floor: bool, target: Dictionary) -> Dictionary:
	# One frozen-jump step toward a target row/bar: walk to the
	# takeoff (target.cx - dir * land_dx, clamped onto the platform
	# the hero stands on) and jump; steer toward the target in the
	# air. Returns {"arrived": true} when standing on the target.
	# Works for climbs (target above), level jumps and jump-downs
	# (target below -- the flight is longer via the terminal cap).
	var tx := float(target.get("cx", 0.0))
	var ty := float(target.get("top_y", 0.0))
	var x0 := float(target.get("x0", 0.0))
	var x1 := float(target.get("x1", 0.0))
	if on_floor and absf(feet.y - ty) <= 6.0 and feet.x >= x0 - 4.0 and feet.x <= x1 + 4.0:
		return {"arrived": true}
	if not on_floor:
		return {"dir": _d25_dir_to(feet, tx), "jump": false, "waiting": false}
	var dfeet := ty - feet.y
	if dfeet < -57.0:
		# Too high for one frozen jump -- walk toward it; the
		# caller must re-select a nearer target (should not
		# happen: _d25_next_above picks 48 px steps).
		return {"dir": _d25_dir_to(feet, tx), "jump": false, "waiting": false}
	var dx := _d25_land_dx(dfeet)
	var dir_t := signf(tx - feet.x)
	var takeoff := tx - dir_t * dx
	if dir_t == 0.0:
		takeoff = feet.x
	var span := _d25_stand_span(level, feet)
	if span.x >= 0.0:
		takeoff = clampf(takeoff, span.x + 4.0, span.y - 4.0)
	if absf(feet.x - takeoff) <= 6.0:
		return {"dir": dir_t, "jump": true, "waiting": false}
	return {"dir": _d25_dir_to(feet, takeoff), "jump": false, "waiting": false}


func _d25_drop_to(level: Dictionary, feet: Vector2, on_floor: bool, target: Dictionary) -> Dictionary:
	# One walk-off drop toward a target row/bar below: walk in the
	# target's direction until the hero falls off the edge, then
	# steer toward the target in the air. Returns {"arrived": true}
	# when standing on the target.
	var tx := float(target.get("cx", 0.0))
	var ty := float(target.get("top_y", 0.0))
	var x0 := float(target.get("x0", 0.0))
	var x1 := float(target.get("x1", 0.0))
	if on_floor and absf(feet.y - ty) <= 6.0 and feet.x >= x0 - 4.0 and feet.x <= x1 + 4.0:
		return {"arrived": true}
	if not on_floor:
		return {"dir": _d25_dir_to(feet, tx), "jump": false, "waiting": false}
	var d := _d25_dir_to(feet, tx)
	if d == 0.0:
		d = -1.0
	return {"dir": d, "jump": false, "waiting": false}


func _d25_walk_to(feet: Vector2, tx: float) -> Dictionary:
	# Walk toward tx; {"arrived": true} once within 6 px.
	if absf(feet.x - tx) <= 6.0:
		return {"arrived": true}
	return {"dir": _d25_dir_to(feet, tx), "jump": false, "waiting": false}


func _d25_rows_side(level: Dictionary, side: float) -> Array:
	# Dash-row targets whose centre is on `side` of x640
	# (+1: right half, -1: left half), ordered bottom-to-top
	# (row_y descending). Dict coordinates -- mirror-aware.
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "dash_row":
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		var cx := (x0 + x1) * 0.5
		if side > 0.0 and cx <= 640.0:
			continue
		if side < 0.0 and cx >= 640.0:
			continue
		out.append(_d25_target(cx, float(pd.get("row_y", 0.0)), x0, x1))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("top_y", 0.0)) > float(b.get("top_y", 0.0)))
	return out


func _d25_spawn_side(level: Dictionary) -> float:
	var sp: Dictionary = level.get("spawn", {})
	return 1.0 if float(sp.get("x", 0.0)) > 640.0 else -1.0


func _d25_l121(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L121: climb the spawn-side ladder (zigzag dash rows) to the
	# top bar, walk across, jump the sliding-segment gap, descend
	# the far ladder to the bottom bar, walk to the door.
	# The moving segment fires on a leftward crossing of trigger_x
	# 700 (normal) -- the driver jumps the gap at cx<=678, just
	# right of the gap [614,662], landing on the far segment.
	var ss := _d25_spawn_side(level)
	var ladder := _d25_rows_side(level, ss)
	var far_ladder := _d25_rows_side(level, -ss)
	far_ladder.reverse()
	# The top bar: two long solids at top_y 96. The near one is on
	# the spawn side, the far one on the door side. Use the BAR
	# selector (height <= 60): the plain solid selector returns
	# the tall side BLOCKS first ([1096,96,182,286] before the
	# [664,96,284,46] segment -- run 3 jumped to the block).
	var near_seg := _d25_bar_target(level, 96.0, 640.0, 1280.0) if ss > 0.0 else _d25_bar_target(level, 96.0, 0.0, 640.0)
	var far_seg := _d25_bar_target(level, 96.0, 0.0, 640.0) if ss > 0.0 else _d25_bar_target(level, 96.0, 640.0, 1280.0)
	# The bottom bar on the door side (top_y 482).
	var door: Dictionary = level.get("door", {})
	var door_side := 1.0 if float(door.get("x", 0.0)) > 640.0 else -1.0
	var bot_bar := _d25_solid_target(level, 482.0, 640.0, 1280.0) if door_side > 0.0 else _d25_solid_target(level, 482.0, 0.0, 640.0)
	if _d25_phase == 0:
		# Climb the spawn-side ladder to its top row (y144).
		var tgt := _d25_climb_target(ladder, feet, on_floor)
		if tgt.is_empty():
			_d25_phase = 1
			return _d25_l121(level, feet, on_floor)
		var out := _d25_climb_to(level, feet, on_floor, tgt)
		if out.has("arrived"):
			# Standing on the top row (y144) -- on to the bar.
			if absf(feet.y - 144.0) <= 6.0:
				_d25_phase = 1
				return _d25_l121(level, feet, on_floor)
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out
	if _d25_phase == 1:
		# Jump from the top row onto the near top-bar segment.
		if near_seg.is_empty():
			_d25_phase = 2
			return _d25_l121(level, feet, on_floor)
		var out2 := _d25_climb_to(level, feet, on_floor, near_seg)
		if out2.has("arrived"):
			_d25_phase = 2
			return _d25_l121(level, feet, on_floor)
		return out2
	if _d25_phase == 2:
		# Walk across the top bar toward the far segment; jump the
		# sliding-segment gap once past the trigger (the segment
		# slides left 48 px on a leftward crossing of trigger_x).
		# Jump when within 22 px of the near segment's far edge
		# (cx<=678 normal) -- a level jump lands on the far segment.
		if on_floor and absf(feet.y - 96.0) <= 6.0:
			# Fix round (11 Dec 2026): the mirror edge is the
			# NEAR segment's door-side edge (x1, 616) -- the old
			# far_seg x1 (952) made jump_x (930) unsatisfiable
			# with on_near (feet.x <= 620), so the gap jump
			# never fired in NM and the hero walked off the bar
			# into the open gap (crossing L121 NM, 4 deaths).
			var edge := float(near_seg.get("x1", 0.0)) if ss < 0.0 else float(near_seg.get("x0", 0.0))
			# The gap jump: jump left (normal) / right (mirror)
			# when close to the near segment's door-side edge.
			# ONLY while still on the near segment: after landing
			# on the far segment (feet.x past the gap) the same
			# x<=jump_x test re-fires every landing and the hero
			# jumps in place forever (fix1: pinned at x~468).
			var on_near := (ss > 0.0 and feet.x >= float(near_seg.get("x0", 0.0)) - 4.0) or (ss < 0.0 and feet.x <= float(near_seg.get("x1", 0.0)) + 4.0)
			var jump_x := edge + 22.0 * ss
			if on_near and ((ss > 0.0 and feet.x <= jump_x) or (ss < 0.0 and feet.x >= jump_x)):
				return {"dir": -ss, "jump": true, "waiting": false}
			return {"dir": -ss, "jump": false, "waiting": false}
		if not on_floor:
			# Walked off the far segment's far edge: descend
			# (phase 3). Steering toward the far segment's centre
			# here would pull him back onto the bar (fix1: the
			# airborne branch steered to cx470, killing all
			# leftward motion, so the drop never happened).
			var past_far := (ss > 0.0 and feet.x <= float(far_seg.get("x0", 0.0))) or (ss < 0.0 and feet.x >= float(far_seg.get("x1", 0.0)))
			if past_far:
				_d25_phase = 3
				return _d25_l121(level, feet, on_floor)
			# In the air over the gap: steer toward the far segment.
			return {"dir": _d25_dir_to(feet, float(far_seg.get("cx", 0.0))), "jump": false, "waiting": false}
		# Fell to a lower row: go to the descent (phase 3 handles
		# any left-side row).
		_d25_phase = 3
		return _d25_l121(level, feet, on_floor)
	# Phase 3: descend to the bottom bar, then walk to the door.
	# SIDE-AWARE: if the hero fell on the SPAWN side (he missed
	# the top bar), descend the spawn-side ladder to the
	# spawn-side bottom bar and re-climb (phase 0) -- descending
	# the far ladder from the wrong side drops him into the void
	# (run 3: he fell from the right y192 row, phase 3 steered
	# him left across empty space and he died at (643,769)).
	# If on the door side, descend the far ladder as before.
	var on_spawn_side := (feet.x > 640.0) == (ss > 0.0)
	var desc_ladder := far_ladder
	var desc_bot := bot_bar
	var re_climb := false
	if on_spawn_side:
		var spawn_ladder := ladder.duplicate()
		spawn_ladder.reverse()
		desc_ladder = spawn_ladder
		desc_bot = _d25_bar_target(level, 482.0, 640.0, 1280.0) if ss > 0.0 else _d25_bar_target(level, 482.0, 0.0, 640.0)
		re_climb = true
	if on_floor and absf(feet.y - 482.0) <= 6.0 and not desc_bot.is_empty():
		var bx0 := float(desc_bot.get("x0", 0.0))
		var bx1 := float(desc_bot.get("x1", 0.0))
		if feet.x >= bx0 - 4.0 and feet.x <= bx1 + 4.0:
			if re_climb:
				_d25_phase = 0
				return _d25_l121(level, feet, on_floor)
			var dx := _d25_door_cx(level)
			return {"dir": _d25_dir_to(feet, dx), "jump": false, "waiting": false}
	var tgt3 := _d25_next_below(desc_ladder, feet)
	if tgt3.is_empty():
		# No row below: drop to the bottom bar.
		if desc_bot.is_empty():
			return {"dir": _d25_dir_to(feet, _d25_door_cx(level)), "jump": false, "waiting": false}
		var out3 := _d25_drop_to(level, feet, on_floor, desc_bot)
		if out3.has("arrived"):
			if re_climb:
				_d25_phase = 0
				return _d25_l121(level, feet, on_floor)
			return {"dir": _d25_dir_to(feet, _d25_door_cx(level)), "jump": false, "waiting": false}
		return out3
	var out4 := _d25_drop_to(level, feet, on_floor, tgt3)
	if out4.has("arrived"):
		return _d25_l121(level, feet, on_floor)
	return out4


func _d25_l122_top_bands(level: Dictionary) -> Array:
	# The four collision-only one-way top bands (top_y 144),
	# ordered in the DOOR direction from the spawn (left-to-right
	# normal, right-to-left in nightmare). Dict coordinates.
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		if not bool(pd.get("one_way", false)):
			continue
		if absf(float(pd.get("y", -1.0)) - 144.0) > 1.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		out.append(_d25_target((x0 + x1) * 0.5, 144.0, x0, x1))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("x0", 0.0)) < float(b.get("x0", 0.0)))
	var sp: Dictionary = level.get("spawn", {})
	var dr: Dictionary = level.get("door", {})
	if float(dr.get("x", 0.0)) < float(sp.get("x", 0.0)):
		out.reverse()
	return out


func _d25_l122_col_targets(level: Dictionary, band: Dictionary) -> Array:
	# The climb to a top band: the column bands directly below it
	# (one-way solids whose centre is inside the band's span,
	# excluding the top band itself), ordered bottom-to-top, then
	# the band itself as the final target.
	var bx0 := float(band.get("x0", 0.0))
	var bx1 := float(band.get("x1", 0.0))
	var out: Array = []
	for p in (level.get("platforms", []) as Array):
		var pd: Dictionary = p
		if str(pd.get("kind", "")) != "solid":
			continue
		if not bool(pd.get("one_way", false)):
			continue
		var y := float(pd.get("y", -1.0))
		if absf(y - 144.0) <= 1.0:
			continue
		var x0 := float(pd.get("x", 0.0))
		var x1 := x0 + float(pd.get("w", 0.0))
		var cx := (x0 + x1) * 0.5
		if cx < bx0 or cx > bx1:
			continue
		out.append(_d25_target(cx, y, x0, x1))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("top_y", 0.0)) > float(b.get("top_y", 0.0)))
	out.append(band)
	return out


func _d25_l122(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L122: climb the columns to the top bands, in door order.
	# The top bands carry always-up spike strips (T1 on band 2's
	# approach, T2 on band 4's approach), so the hero NEVER walks
	# a top band across a strip: he drops to the ground before
	# each strip and climbs the next column past it. The S2->S3
	# jump crosses the even-column gap (visual only, no solid).
	# Phases: 0 climb to band 0, 1 drop to ground, 2 walk to next
	# column, 3 climb to band 1, 4 jump to band 2, 5 drop to
	# ground, 6 walk to next column, 7 climb to band 3, 8 endgame.
	var bands := _d25_l122_top_bands(level)
	if bands.is_empty():
		return {"dir": _d25_dir_to(feet, _d25_door_cx(level)), "jump": false, "waiting": false}
	var door_x := _d25_door_cx(level)
	var ddir := _d23_door_dir(level)
	if _d25_phase == 0 or _d25_phase == 3 or _d25_phase == 7:
		# Climb to the next top band (phase 0 -> band 0, 3 -> band 1,
		# 7 -> band 3). The band index is (phase 0 ? 0 : phase 3 ? 1 : 3).
		var bi := 0
		if _d25_phase == 3:
			bi = 1
		elif _d25_phase == 7:
			bi = 3
		if bi >= bands.size():
			return {"dir": _d25_dir_to(feet, door_x), "jump": false, "waiting": false}
		var band: Dictionary = bands[bi]
		var targets := _d25_l122_col_targets(level, band)
		var tgt := _d25_climb_target(targets, feet, on_floor)
		if tgt.is_empty():
			# At/above the band: advance.
			_d25_phase = 1 if _d25_phase == 0 else (4 if _d25_phase == 3 else 8)
			return _d25_l122(level, feet, on_floor)
		var out := _d25_climb_to(level, feet, on_floor, tgt)
		if out.has("arrived"):
			if absf(feet.y - 144.0) <= 6.0:
				_d25_phase = 1 if _d25_phase == 0 else (4 if _d25_phase == 3 else 8)
				return _d25_l122(level, feet, on_floor)
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out
	if _d25_phase == 1 or _d25_phase == 5:
		# Walk in the door direction on the top band until the hero
		# falls off its end, then drift toward the next column and
		# land on the ground. T1/T2 sit ahead on the band, so the
		# hero must drop BEFORE reaching them (band 0 ends well
		# before T1; band 2 ends well before T2).
		if on_floor and absf(feet.y - 144.0) <= 6.0:
			return {"dir": ddir, "jump": false, "waiting": false}
		if not on_floor:
			# Falling off the band: fall STRAIGHT DOWN until below
			# the spike strips (feet >= 200; T1/T2 sit at y132-142
			# and the hero's body overlaps them while feet are in
			# (132,181)). Steering toward the next band at once
			# drifts him right into T1's left edge (run 3: died
			# at (275,157) on S1's drop). Only once below the
			# strips, steer toward the next column.
			if feet.y < 200.0:
				return {"dir": 0.0, "jump": false, "waiting": false}
			var bi2 := 0 if _d25_phase == 1 else 2
			var nb: Dictionary = bands[bi2 + 1]
			return {"dir": _d25_dir_to(feet, float(nb.get("cx", 0.0))), "jump": false, "waiting": false}
		# On the ground: walk to the next column.
		_d25_phase = 2 if _d25_phase == 1 else 6
		return _d25_l122(level, feet, on_floor)
	if _d25_phase == 2 or _d25_phase == 6:
		# Walk on the ground toward the next column (the next
		# band's column centre). When under it, start climbing.
		var bi3 := 1 if _d25_phase == 2 else 3
		var nb2: Dictionary = bands[bi3]
		var colx := float(nb2.get("cx", 0.0))
		# The column is ~100 px doorward of the band centre; walk
		# until the hero is under the next band, then climb.
		if on_floor and absf(feet.y - 580.0) <= 6.0:
			if absf(feet.x - colx) <= 30.0:
				_d25_phase = 3 if _d25_phase == 2 else 7
				return _d25_l122(level, feet, on_floor)
			return {"dir": _d25_dir_to(feet, colx), "jump": false, "waiting": false}
		# Not on the ground yet (still falling from the drop): keep
		# steering toward the column.
		if not on_floor:
			return {"dir": _d25_dir_to(feet, colx), "jump": false, "waiting": false}
		_d25_phase = 3 if _d25_phase == 2 else 7
		return _d25_l122(level, feet, on_floor)
	if _d25_phase == 4:
		# Jump the even-column gap from band 1 to band 2. Walk to
		# the band's door-side edge, then jump: a level jump covers
		# ~93 px, landing on band 2. Steer toward band 2 in the air.
		var b1: Dictionary = bands[1]
		var b2: Dictionary = bands[2]
		if on_floor and absf(feet.y - 144.0) <= 6.0:
			# Already on band 2 (landed the gap jump): advance.
			# Without this the jump test below re-fires on band 2
			# (feet.x >= takeoff) and the airborne steer to
			# b2.cx pins the hero at the band centre, jumping in
			# place forever (fix1: pinned at x~714.7).
			var b2x0 := float(b2.get("x0", 0.0))
			var b2x1 := float(b2.get("x1", 0.0))
			if feet.x >= b2x0 - 4.0 and feet.x <= b2x1 + 4.0:
				_d25_phase = 5
				return _d25_l122(level, feet, on_floor)
			var edge := float(b1.get("x1", 0.0)) if ddir > 0.0 else float(b1.get("x0", 0.0))
			var takeoff := edge - 4.0 * ddir
			if (ddir > 0.0 and feet.x >= takeoff) or (ddir < 0.0 and feet.x <= takeoff):
				return {"dir": ddir, "jump": true, "waiting": false}
			return {"dir": ddir, "jump": false, "waiting": false}
		if not on_floor:
			return {"dir": _d25_dir_to(feet, float(b2.get("cx", 0.0))), "jump": false, "waiting": false}
		# Landed somewhere: if on band 2, advance; if on the ground
		# (short jump), climb the middle column to band 2.
		if on_floor and absf(feet.y - 144.0) <= 6.0:
			var bx0 := float(b2.get("x0", 0.0))
			var bx1 := float(b2.get("x1", 0.0))
			if feet.x >= bx0 - 4.0 and feet.x <= bx1 + 4.0:
				_d25_phase = 5
				return _d25_l122(level, feet, on_floor)
		if on_floor and absf(feet.y - 580.0) <= 6.0:
			# Short jump: fell to the ground between the columns.
			# Climb the middle column (band 2's column) to band 2.
			var targets2 := _d25_l122_col_targets(level, b2)
			var tgt2 := _d25_climb_target(targets2, feet, on_floor)
			if tgt2.is_empty():
				_d25_phase = 5
				return _d25_l122(level, feet, on_floor)
			var out2 := _d25_climb_to(level, feet, on_floor, tgt2)
			if out2.has("arrived"):
				if absf(feet.y - 144.0) <= 6.0:
					_d25_phase = 5
					return _d25_l122(level, feet, on_floor)
				return {"dir": 0.0, "jump": false, "waiting": false}
			return out2
		return {"dir": _d25_dir_to(feet, float(b2.get("cx", 0.0))), "jump": false, "waiting": false}
	# Phase 8: endgame. Walk in the door direction on band 3 until
	# the hero falls off its end; steer doorward in the air only
	# until cx reaches the door's approach (door_x - 12 px
	# doorward), then fall straight down and clip the door
	# mid-fall. If he lands on the ground instead, walk into the
	# door; if he lands on the right block, walk off its door-side
	# edge and clip the door on the way down.
	if on_floor and absf(feet.y - 144.0) <= 6.0:
		return {"dir": ddir, "jump": false, "waiting": false}
	if not on_floor:
		# Falling: steer doorward until aligned with the door
		# (door_x, approached from the spawn side), then drop
		# straight so the fall clips the door rect.
		var align_x := door_x - 12.0 * ddir
		if (ddir > 0.0 and feet.x < align_x) or (ddir < 0.0 and feet.x > align_x):
			return {"dir": ddir, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	if on_floor and absf(feet.y - 484.0) <= 6.0:
		# On the right block: walk off its door-side edge (the
		# block's spawn-side edge), then fall and clip the door.
		return {"dir": -ddir, "jump": false, "waiting": false}
	# On the ground (or anywhere else): walk into the door.
	return {"dir": _d25_dir_to(feet, door_x), "jump": false, "waiting": false}


func _d25_l123(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L123: climb the left/middle dashes to the top row, jump
	# down-right across the middle to the right rows, then the
	# ending: drop to the right-middle row, jump right toward the
	# right ledge / door. The floor band's moving gap is below;
	# the driver never lands on the band on the win route.
	var door_x := _d25_door_cx(level)
	var ddir := _d23_door_dir(level)
	if _d25_phase == 0:
		# Climb: ledge -> y384 -> y336 -> y288 -> y240 -> y192 ->
		# y144 (the [236,370] segment, door-side of the middle).
		# Waypoints in climb order (bottom-to-top), dict-derived.
		var wps: Array = []
		var r384 := _d25_dash_target(level, 384.0, 0.0, 1280.0)
		var r336 := _d25_dash_target(level, 336.0, 0.0, 1280.0)
		var r288 := _d25_dash_target(level, 288.0, 0.0, 1280.0)
		var r240 := _d25_dash_target(level, 240.0, 0.0, 1280.0)
		var r192 := _d25_dash_target(level, 192.0, 0.0, 1280.0)
		var r144 := _d25_dash_target(level, 144.0, 0.0, 1280.0)
		# Pick the y144 segment on the spawn side of the middle
		# (the one the climb reaches): the leftmost y144 segment
		# doorward of the y192 segment.
		for r in [r384, r336, r288, r240, r192]:
			if not (r as Dictionary).is_empty():
				wps.append(r)
		# The y144 target is the segment just doorward of the y192
		# segment (the climb's top): choose by x order.
		var all144: Array = []
		for p in (level.get("platforms", []) as Array):
			var pd: Dictionary = p
			if str(pd.get("kind", "")) != "dash_row":
				continue
			if absf(float(pd.get("row_y", -1.0)) - 144.0) > 1.0:
				continue
			var x0 := float(pd.get("x", 0.0))
			var x1 := x0 + float(pd.get("w", 0.0))
			all144.append(_d25_target((x0 + x1) * 0.5, 144.0, x0, x1))
		all144.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("x0", 0.0)) < float(b.get("x0", 0.0)))
		if ddir > 0.0:
			# Normal: the climb tops out on the second y144 segment.
			if all144.size() >= 2:
				wps.append(all144[1])
			elif not all144.is_empty():
				wps.append(all144[0])
		else:
			if all144.size() >= 2:
				wps.append(all144[all144.size() - 2])
			elif not all144.is_empty():
				wps.append(all144[all144.size() - 1])
		var tgt := _d25_climb_target(wps, feet, on_floor)
		if tgt.is_empty():
			_d25_phase = 1
			return _d25_l123(level, feet, on_floor)
		var out := _d25_climb_to(level, feet, on_floor, tgt)
		if out.has("arrived"):
			if absf(feet.y - 144.0) <= 6.0:
				_d25_phase = 1
				return _d25_l123(level, feet, on_floor)
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out
	if _d25_phase == 1:
		# Jump down-right from the top row to the middle y240 row
		# (doorward), then up the right-middle rows to the far
		# y144 row. The y240 target is the segment doorward of the
		# top row's segment.
		var top_seg := _d25_dash_target(level, 144.0, feet.x - 200.0, feet.x + 200.0)
		var mid240: Dictionary = {}
		var best_dx := 1e9
		for p in (level.get("platforms", []) as Array):
			var pd: Dictionary = p
			if str(pd.get("kind", "")) != "dash_row":
				continue
			if absf(float(pd.get("row_y", -1.0)) - 240.0) > 1.0:
				continue
			var x0 := float(pd.get("x", 0.0))
			var x1 := x0 + float(pd.get("w", 0.0))
			var cx := (x0 + x1) * 0.5
			var ddx := (cx - feet.x) * ddir
			if ddx > 0.0 and ddx < best_dx:
				best_dx = ddx
				mid240 = _d25_target(cx, 240.0, x0, x1)
		if mid240.is_empty():
			_d25_phase = 2
			return _d25_l123(level, feet, on_floor)
		# If already on/below the y240 row, move to the right-side
		# climb (phase 2).
		if feet.y >= 234.0:
			_d25_phase = 2
			return _d25_l123(level, feet, on_floor)
		var out2 := _d25_climb_to(level, feet, on_floor, mid240)
		if out2.has("arrived"):
			_d25_phase = 2
			return _d25_l123(level, feet, on_floor)
		return out2
	if _d25_phase == 2:
		# Right-side climb: y240 -> y192 -> y144 (far segment) ->
		# y144 (farther segment), all doorward.
		var wps2: Array = []
		var y192s: Array = []
		var y144s: Array = []
		for p in (level.get("platforms", []) as Array):
			var pd: Dictionary = p
			if str(pd.get("kind", "")) != "dash_row":
				continue
			var ry := float(pd.get("row_y", -1.0))
			var x0 := float(pd.get("x", 0.0))
			var x1 := x0 + float(pd.get("w", 0.0))
			var cx := (x0 + x1) * 0.5
			if (cx - feet.x) * ddir <= 0.0 and absf(feet.y - ry) > 6.0:
				continue
			if absf(ry - 192.0) <= 1.0:
				y192s.append(_d25_target(cx, 192.0, x0, x1))
			elif absf(ry - 144.0) <= 1.0:
				y144s.append(_d25_target(cx, 144.0, x0, x1))
		y192s.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("x0", 0.0)) * ddir < float(b.get("x0", 0.0)) * ddir)
		y144s.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("x0", 0.0)) * ddir < float(b.get("x0", 0.0)) * ddir)
		for t in y192s:
			wps2.append(t)
		for t in y144s:
			wps2.append(t)
		# Keep only targets above the hero, in climb order.
		var tgt2 := _d25_climb_target(wps2, feet, on_floor)
		if tgt2.is_empty():
			_d25_phase = 3
			return _d25_l123(level, feet, on_floor)
		var out3 := _d25_climb_to(level, feet, on_floor, tgt2)
		if out3.has("arrived"):
			# On the far y144 row: on to the ending.
			if absf(feet.y - 144.0) <= 6.0:
				_d25_phase = 3
				return _d25_l123(level, feet, on_floor)
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out3
	if _d25_phase == 3:
		# Ending: walk doorward off the far y144 row, fall to the
		# right-middle y192 row, then jump doorward toward the
		# right ledge / door.
		if on_floor and absf(feet.y - 144.0) <= 6.0:
			return {"dir": ddir, "jump": false, "waiting": false}
		if not on_floor and feet.y < 190.0:
			# Falling from the top row: steer toward the y192 row
			# DOORWARD of the hero (the right [908,994] normal).
			# The first y192 row is the left [188,274] -- steering
			# to it drops the hero short of the ledge (run 2).
			var r192b := _d25_dash_target_doorward(level, 192.0, feet, ddir)
			var txb := float(r192b.get("cx", door_x)) if not r192b.is_empty() else door_x
			return {"dir": _d25_dir_to(feet, txb), "jump": false, "waiting": false}
		if on_floor and absf(feet.y - 192.0) <= 6.0:
			# On the right-middle y192 row: walk to its door-side
			# edge and jump doorward toward the ledge.
			var span := _d25_stand_span(level, feet)
			if span.x < 0.0:
				return {"dir": ddir, "jump": false, "waiting": false}
			var edge := span.y if ddir > 0.0 else span.x
			var takeoff := edge - 4.0 * ddir
			if (ddir > 0.0 and feet.x >= takeoff) or (ddir < 0.0 and feet.x <= takeoff):
				return {"dir": ddir, "jump": true, "waiting": false}
			return {"dir": _d25_dir_to(feet, takeoff), "jump": false, "waiting": false}
		if not on_floor:
			# In the air after the ledge jump: steer doorward.
			return {"dir": ddir, "jump": false, "waiting": false}
		# Landed on the floor band (short jump): recover -- walk
		# doorward under the ledge and charged-jump onto it.
		if on_floor and absf(feet.y - 482.0) <= 6.0:
			_d25_phase = 4
			return _d25_l123(level, feet, on_floor)
		return {"dir": ddir, "jump": false, "waiting": false}
	# Phase 4: floor-band recovery. Walk doorward to just before
	# the ledge's door-side face, then a charged jump (H=11, rise
	# ~104) straight up; once above the ledge top, drift doorward
	# and land on the ledge, then walk into the door.
	# The ledge is the solid at top 386 nearest the DOOR (the left
	# ledge [0,386] sorts first -- run 2 walked the hero left
	# toward it and into the pit).
	var ledge := _d25_solid_near(level, 386.0, door_x)
	if ledge.is_empty():
		return {"dir": _d25_dir_to(feet, door_x), "jump": false, "waiting": false}
	var lx0 := float(ledge.get("x0", 0.0))
	var lx1 := float(ledge.get("x1", 0.0))
	var lcx := float(ledge.get("cx", 0.0))
	if on_floor and absf(feet.y - 386.0) <= 6.0 and feet.x >= lx0 - 4.0 and feet.x <= lx1 + 4.0:
		# On the ledge: walk into the door.
		return {"dir": _d25_dir_to(feet, door_x), "jump": false, "waiting": false}
	if _d25_launched and on_floor:
		# Landed after a launch without reaching the ledge:
		# re-arm for another charge. (Only re-arm on a LAUNCH:
		# resetting while still charging on the floor restarts
		# the charge every frame, so it never completes and the
		# hero does tap jumps instead -- run 3 rose only 55 px.)
		_d25_launched = false
		_d25_charging = false
	if _d25_charging or _d25_launched:
		if not on_floor:
			# Airborne from the charge: once above the ledge top
			# (feet < 386), drift doorward onto the ledge.
			if feet.y < 386.0:
				return {"dir": _d25_dir_to(feet, lcx), "jump": false, "waiting": false, "charge": true}
			return {"dir": 0.0, "jump": false, "waiting": false, "charge": true}
		# Still charging on the floor: fall through to the
		# stand/charge logic below (do NOT reset here).
	if on_floor and absf(feet.y - 482.0) <= 6.0:
		# Stand just spawn-side of the ledge's face, then charge.
		# Fix round (11 Dec 2026): the mirror branch was
		# lx1 + 20*ddir (= 68, UNDER the ledge [2,88]) -- the
		# launch rose into the ledge's underside (head 430 at
		# feet 469) and hung there forever with gravity
		# suspended (crossing L123 NM, 60 s timeout, 0 deaths).
		# Spawn-side of the right face is lx1 - 20*ddir (= 108,
		# clear sky above), mirroring lx0 - 20*ddir in normal.
		var stand_x := lx0 - 20.0 * ddir if ddir > 0.0 else lx1 - 20.0 * ddir
		if absf(feet.x - stand_x) <= 8.0:
			return {"dir": 0.0, "jump": _d25_charge_step(11, true), "waiting": false, "charge": true}
		return {"dir": _d25_dir_to(feet, stand_x), "jump": false, "waiting": false}
	if not on_floor:
		return {"dir": _d25_dir_to(feet, lcx), "jump": false, "waiting": false}
	return {"dir": _d25_dir_to(feet, door_x), "jump": false, "waiting": false}


func _d25_l124(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L124: climb the spawn-side ladder FAST (G4b -- the left wall
	# starts at spawn+3.1 s and the hero must be moving right from
	# the top by wall-Delta <= 1.1 s), cross the top bar, fall down
	# the near shaft, jump to the far y484 rung, climb the far
	# ladder, cross the far top bar (triggering the door + far
	# wall), wait for the door to slide in, then jump into the far
	# shaft and clip the moved door mid-fall.
	var ss := _d25_spawn_side(level)
	var door_x := _d25_door_cx(level)
	var ddir := _d23_door_dir(level)
	if _d25_phase == 0:
		# Climb the spawn-side ladder: dash rows on the spawn side
		# (bottom-to-top), then the near top bar (top_y 136/144).
		var ladder := _d25_rows_side(level, ss)
		var tgt := _d25_climb_target(ladder, feet, on_floor)
		if tgt.is_empty():
			# Above the top row: jump to the near top bar (the bar
			# on the SPAWN side -- _d25_top_bar selects by side,
			# never by a hardcoded top_y).
			var bar := _d25_top_bar(level, ss)
			if bar.is_empty():
				_d25_phase = 1
				return _d25_l124(level, feet, on_floor)
			var outb := _d25_climb_to(level, feet, on_floor, bar)
			if outb.has("arrived"):
				_d25_phase = 1
				return _d25_l124(level, feet, on_floor)
			return outb
		var out := _d25_climb_to(level, feet, on_floor, tgt)
		if out.has("arrived"):
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out
	if _d25_phase == 1:
		# Walk doorward on the near top bar to its end, then fall
		# down the near shaft onto the bottom bar.
		if on_floor and feet.y < 200.0:
			return {"dir": ddir, "jump": false, "waiting": false}
		if not on_floor:
			# Falling down the shaft: steer toward the bottom bar
			# under the shaft (the solid at top 532 nearest the
			# shaft centre -- the spawn square shares top 532 and
			# sorts first, so the FIRST match is the wrong bar).
			var bot := _d25_solid_near(level, 532.0, feet.x)
			var tx := float(bot.get("cx", 0.0)) if not bot.is_empty() else feet.x
			return {"dir": _d25_dir_to(feet, tx), "jump": false, "waiting": false}
		if on_floor and absf(feet.y - 532.0) <= 6.0:
			_d25_phase = 2
			return _d25_l124(level, feet, on_floor)
		return {"dir": ddir, "jump": false, "waiting": false}
	if _d25_phase == 2:
		# Jump from the bottom bar to the far y484 rung. The pit
		# opens under the jump; if the hero lands on the moved pit
		# segment, the climb helper re-jumps from there to the rung.
		var rung := _d25_dash_target(level, 484.0, 640.0, 1280.0) if ddir > 0.0 else _d25_dash_target(level, 484.0, 0.0, 640.0)
		if rung.is_empty():
			_d25_phase = 3
			return _d25_l124(level, feet, on_floor)
		var out2 := _d25_climb_to(level, feet, on_floor, rung)
		if out2.has("arrived"):
			_d25_phase = 3
			return _d25_l124(level, feet, on_floor)
		return out2
	if _d25_phase == 3:
		# Climb the far ladder to the far top bar.
		var ladder2 := _d25_rows_side(level, -ss)
		var tgt2 := _d25_climb_target(ladder2, feet, on_floor)
		if tgt2.is_empty():
			# Above the top row: jump to the far top bar (the bar
			# on the DOOR side).
			var bar2 := _d25_top_bar(level, -ss)
			if bar2.is_empty():
				_d25_phase = 4
				return _d25_l124(level, feet, on_floor)
			var outb2 := _d25_climb_to(level, feet, on_floor, bar2)
			if outb2.has("arrived"):
				_d25_phase = 4
				return _d25_l124(level, feet, on_floor)
			return outb2
		var out3 := _d25_climb_to(level, feet, on_floor, tgt2)
		if out3.has("arrived"):
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out3
	if _d25_phase == 4:
		# Walk doorward on the far top bar to trigger the door +
		# far wall (hero-x >= 1100 normal), then to the bar's far
		# end. The star (1100,120) is collected on the way.
		if on_floor and feet.y < 200.0:
			var far_end := 1140.0
			var sp2: Dictionary = level.get("spawn", {})
			if float(sp2.get("x", 0.0)) > 640.0:
				far_end = 140.0
			if (ddir > 0.0 and feet.x < far_end) or (ddir < 0.0 and feet.x > far_end):
				return {"dir": ddir, "jump": false, "waiting": false}
			_d25_phase = 5
			return _d25_l124(level, feet, on_floor)
		return {"dir": ddir, "jump": false, "waiting": false}
	if _d25_phase == 5:
		# Walk back spawnward on the far top bar to near its
		# spawn-side edge, clear of the closing far wall.
		if on_floor and feet.y < 200.0:
			var wait_x := 912.0
			var sp3: Dictionary = level.get("spawn", {})
			if float(sp3.get("x", 0.0)) > 640.0:
				wait_x = 368.0
			if (ddir > 0.0 and feet.x > wait_x) or (ddir < 0.0 and feet.x < wait_x):
				return {"dir": -ddir, "jump": false, "waiting": false}
			_d25_phase = 6
			return _d25_l124(level, feet, on_floor)
		return {"dir": -ddir, "jump": false, "waiting": false}
	if _d25_phase == 6:
		# Wait for the sliding door to reach the moved rect.
		if _d25_door_moved():
			_d25_phase = 7
			return _d25_l124(level, feet, on_floor)
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Phase 7: jump spawnward off the far bar's edge and fall
	# through the far shaft, clipping the moved door mid-fall.
	if on_floor and feet.y < 200.0:
		var edge_x := 912.0
		var sp4: Dictionary = level.get("spawn", {})
		if float(sp4.get("x", 0.0)) > 640.0:
			edge_x = 368.0
		if (ddir > 0.0 and feet.x > edge_x) or (ddir < 0.0 and feet.x < edge_x):
			return {"dir": -ddir, "jump": false, "waiting": false}
		return {"dir": -ddir, "jump": true, "waiting": false}
	# Airborne: steer spawnward toward the moved door's centre
	# (the runtime's live door cx), so the fall clips it.
	var dcx := _d25_door_cx(level)
	return {"dir": _d25_dir_to(feet, dcx), "jump": false, "waiting": false}


func _d25_l125(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# L125: spawn square -> y484 dash -> left ring -> centre bar
	# (stop at cx~684, short of the pop-up trigger at 701) ->
	# jump right to the right ring -> climb to the middle y192 row
	# -> CHARGED jump (H=11) left into the door. The tap jump
	# cannot clear the solid door-block top (y96): its apex head
	# is exactly y96, so the hero bonks the block's face 4 px short
	# of the door rect; the charge (rise ~104) clears it and clips
	# the door on the way down (D25-DATA-16).
	var door_x := _d25_door_cx(level)
	var ddir := _d23_door_dir(level)
	if _d25_phase == 0:
		# Spawn square -> y484 dash segment (doorward of spawn).
		var r484 := _d25_dash_target(level, 484.0, 0.0, 1280.0)
		if r484.is_empty():
			_d25_phase = 1
			return _d25_l125(level, feet, on_floor)
		var out := _d25_climb_to(level, feet, on_floor, r484)
		if out.has("arrived"):
			_d25_phase = 1
			return _d25_l125(level, feet, on_floor)
		return out
	if _d25_phase == 1:
		# Climb the left ring: y432 -> y384 -> y336 (all on the
		# spawn side of the centre bar).
		var wps: Array = []
		for ry in [432.0, 384.0, 336.0]:
			var r := _d25_dash_target(level, ry, 0.0, 640.0) if ddir > 0.0 else _d25_dash_target(level, ry, 640.0, 1280.0)
			if not r.is_empty():
				wps.append(r)
		var tgt := _d25_climb_target(wps, feet, on_floor)
		if tgt.is_empty():
			_d25_phase = 2
			return _d25_l125(level, feet, on_floor)
		var out2 := _d25_climb_to(level, feet, on_floor, tgt)
		if out2.has("arrived"):
			if absf(feet.y - 336.0) <= 6.0:
				_d25_phase = 2
				return _d25_l125(level, feet, on_floor)
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out2
	if _d25_phase == 2:
		# Jump doorward from the y336 row onto the centre bar
		# (left piece, top 338).
		var bar := _d25_solid_target(level, 338.0, 0.0, 1280.0)
		if bar.is_empty():
			_d25_phase = 3
			return _d25_l125(level, feet, on_floor)
		var out3 := _d25_climb_to(level, feet, on_floor, bar)
		if out3.has("arrived"):
			_d25_phase = 3
			return _d25_l125(level, feet, on_floor)
		return out3
	if _d25_phase == 3:
		# Walk doorward on the centre bar to cx~684 -- short of
		# the pop-up trigger (cx>=700 on the bar) -- then stop.
		if on_floor and absf(feet.y - 338.0) <= 6.0:
			var stop_x := 660.0
			var sp: Dictionary = level.get("spawn", {})
			if float(sp.get("x", 0.0)) < 640.0:
				stop_x = 660.0
			else:
				stop_x = 596.0
			if (ddir > 0.0 and feet.x < stop_x) or (ddir < 0.0 and feet.x > stop_x):
				return {"dir": ddir, "jump": false, "waiting": false}
			_d25_phase = 4
			return _d25_l125(level, feet, on_floor)
		return {"dir": ddir, "jump": false, "waiting": false}
	if _d25_phase == 4:
		# Jump doorward from the centre bar to the right y336 row.
		var r336 := _d25_dash_target(level, 336.0, 640.0, 1280.0) if ddir > 0.0 else _d25_dash_target(level, 336.0, 0.0, 640.0)
		if r336.is_empty():
			_d25_phase = 5
			return _d25_l125(level, feet, on_floor)
		var out4 := _d25_climb_to(level, feet, on_floor, r336)
		if out4.has("arrived"):
			_d25_phase = 5
			return _d25_l125(level, feet, on_floor)
		return out4
	if _d25_phase == 5:
		# Climb the right ring: y288 -> y240 -> y192 (right), then
		# the middle y192 row.
		var wps2: Array = []
		for ry in [288.0, 240.0]:
			var r := _d25_dash_target(level, ry, 640.0, 1280.0) if ddir > 0.0 else _d25_dash_target(level, ry, 0.0, 640.0)
			if not r.is_empty():
				wps2.append(r)
		# BOTH y192 rows on the door side (right [764,802] and
		# middle [668,704]): _d25_next_above picks the nearest-cx
		# one, so the climb goes y240 -> y192-right (the FIRST
		# y192 segment in data order is the middle one -- run 3
		# jumped toward it from the y240 right row and fell into
		# the gap at cx751). The y192-right -> middle jump is a
		# separate level step (see tgt2.is_empty() below).
		for p in (level.get("platforms", []) as Array):
			var pd: Dictionary = p
			if str(pd.get("kind", "")) != "dash_row":
				continue
			if absf(float(pd.get("row_y", -1.0)) - 192.0) > 1.0:
				continue
			var x0 := float(pd.get("x", 0.0))
			var x1 := x0 + float(pd.get("w", 0.0))
			var cx := (x0 + x1) * 0.5
			if ddir > 0.0 and cx <= 640.0:
				continue
			if ddir < 0.0 and cx >= 640.0:
				continue
			wps2.append(_d25_target(cx, 192.0, x0, x1))
		var tgt2 := _d25_climb_target(wps2, feet, on_floor)
		if tgt2.is_empty():
			# At/above the top row. If on the middle y192 row,
			# finale. If on the right y192 row, jump LEFT to the
			# middle row first (a level jump: takeoff 779, land
			# 686 on the middle row).
			if absf(feet.y - 192.0) <= 6.0:
				var span5 := _d25_stand_span(level, feet)
				if span5.x >= 600.0 and span5.x <= 720.0:
					_d25_phase = 6
					return _d25_l125(level, feet, on_floor)
				var mid := _d25_dash_target(level, 192.0, 600.0, 720.0)
				if not mid.is_empty():
					var outm := _d25_climb_to(level, feet, on_floor, mid)
					if outm.has("arrived"):
						_d25_phase = 6
						return _d25_l125(level, feet, on_floor)
					return outm
			_d25_phase = 6
			return _d25_l125(level, feet, on_floor)
		var out5 := _d25_climb_to(level, feet, on_floor, tgt2)
		if out5.has("arrived"):
			if absf(feet.y - 192.0) <= 6.0:
				# On a y192 row: if it is the middle one, finale.
				var span := _d25_stand_span(level, feet)
				if span.x >= 600.0 and span.x <= 720.0:
					_d25_phase = 6
					return _d25_l125(level, feet, on_floor)
			return {"dir": 0.0, "jump": false, "waiting": false}
		return out5
	# Phase 6: finale. Charged jump (H=11) doorward from the
	# middle y192 row into the door. Charge standing still (the
	# row is only 36 px wide -- walking while charging walks off
	# it), then steer doorward in the air; the win fires on the
	# door clip at/after the apex.
	if _d25_launched and on_floor:
		# Landed after a launch without clipping the door:
		# re-arm for another charge. (Only re-arm on a LAUNCH:
		# resetting while still charging on the floor restarts
		# the charge every frame, so it never completes -- the
		# L123 phase-4 run-3 bug.)
		_d25_launched = false
		_d25_charging = false
	if _d25_charging or _d25_launched:
		if not on_floor:
			return {"dir": -ddir, "jump": false, "waiting": false, "charge": true}
		# Still charging on the floor: fall through to the
		# charge below (do NOT reset here).
	if on_floor:
		return {"dir": 0.0, "jump": _d25_charge_step(11, true), "waiting": false, "charge": true}
	return {"dir": -ddir, "jump": false, "waiting": false}


# Door 27 D27 (12 Dec 2026): Rhythm Mission drivers (L131-L135).
# Normal mode only (the autopilot is not run in nightmare; the
# crossing probe is the mirror-aware driver). Feet = normal feet
# (bbox bottom). The runtime publishes the live D27 state
# (d27_level_t, d27_beat_on, ...) -- the L133 driver reads the
# beat clock from it, never re-derives the phase from _elapsed
# (the beat is LEVEL-clocked and survives deaths).
func _d27_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d27_dir_to(feet: Vector2, tx: float) -> float:
	if absf(feet.x - tx) <= 6.0:
		return 0.0
	return 1.0 if tx > feet.x else -1.0


func _d27_walk_to(feet: Vector2, tx: float) -> Dictionary:
	return {"dir": _d27_dir_to(feet, tx), "jump": false, "waiting": false}


func _d27_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid != "L131" and lid != "L132" and lid != "L133" and lid != "L134" and lid != "L135":
		return {}
	var out: Dictionary = {}
	match lid:
		"L131":
			out = _d27_l131(level, feet, on_floor)
		"L132":
			out = _d27_l132(level, feet, on_floor)
		"L133":
			out = _d27_l133(level, feet, on_floor)
		"L134":
			out = _d27_l134(level, feet, on_floor)
		"L135":
			out = _d27_l135(level, feet, on_floor)
	if out.is_empty():
		return {}
	var jump: bool = bool(out.get("jump", false))
	if jump and _elapsed - _d27_last_tap < 0.15:
		out["jump"] = false
		jump = false
	if jump:
		_d27_last_tap = _elapsed
	return out


func _d27_l131(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Walk bands feet 188 (lip) / 330 (main) / 526 (bottom); the
	# masses are visual. Walk left off the lip, steer right onto
	# the main band, walk right off its end (x1046), steer left
	# onto the bottom band, walk left to the door (cx 302). The
	# saw (160/116) is slower than the hero (243) and never
	# catches him. Star (980,320) is collected on the main band.
	if on_floor and feet.y >= 180.0 and feet.y <= 200.0:
		return {"dir": -1.0, "jump": false, "waiting": false}
	if not on_floor and feet.y < 320.0:
		return {"dir": 1.0, "jump": false, "waiting": false}
	if on_floor and feet.y >= 320.0 and feet.y <= 342.0:
		return {"dir": 1.0, "jump": false, "waiting": false}
	if not on_floor and feet.y >= 320.0 and feet.y < 516.0:
		return {"dir": -1.0, "jump": false, "waiting": false}
	return _d27_walk_to(feet, 302.0)


func _d27_l132(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Run 630 / jump -650 (D27-12). Bars feet 144/290/434/580.
	# Phase 0: right on A, drop through the A gap and slide the
	# A-right face down to B. Phase 1: left on B, drop through
	# the B gap to C. Phase 2: right on C; the segment vanishes
	# at cx>=610 -- jump the 98 gap from cx 635-700, land C-mid,
	# drop through the C gap to D. Phase 3: left on D, jump the
	# 194 gap from cx 815-835, walk into the door (cx 110).
	# Teeth on A are visual. Star (600,410) is collected on C.
	# NOTE: the D-jump takeoff window is narrow by physics: bar
	# C's underside (bottom y480) leaves 100 px over D; takeoff
	# cx>=848 grazes C-mid's underside corner on the rise and
	# loses ~48 px travel into the gap (trace f396-442), while
	# the C-left drop routes face-slide / land back on C-left.
	# Takeoff cx 815-835 puts the head rise-crossing inside the
	# open segment-gap column x710-808; the apex head penetrates
	# C-left's underside while falling, which does not eat vx.
	if _d27_phase == 0 and on_floor and feet.y >= 284.0 and feet.y <= 302.0:
		_d27_phase = 1
	elif _d27_phase == 1 and on_floor and feet.y >= 428.0 and feet.y <= 446.0:
		_d27_phase = 2
	elif _d27_phase == 2 and on_floor and feet.y >= 574.0 and feet.y <= 592.0:
		_d27_phase = 3
	match _d27_phase:
		0:
			return {"dir": 1.0, "jump": false, "waiting": false}
		1:
			return {"dir": -1.0, "jump": false, "waiting": false}
		2:
			if on_floor and feet.y >= 428.0 and feet.y <= 446.0 \
					and feet.x >= 635.0 and feet.x <= 700.0:
				return {"dir": 1.0, "jump": true, "waiting": false}
			# C->D drop: brake so he lands D-right instead of
			# sailing past its right edge (bar C is one_way,
			# no face-slide stop -- trace f360-378).
			if not on_floor and feet.y > 450.0:
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		_:
			if on_floor and feet.y >= 574.0 and feet.y <= 592.0 \
					and feet.x >= 815.0 and feet.x <= 835.0:
				return {"dir": -1.0, "jump": true, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}


func _d27_beat_phase() -> float:
	# Level-clocked beat phase (normal mode): ON while
	# fmod(level_t + 0.28, 2.40) < 1.20.
	var lt: float = float(_d27_rt("d27_level_t", 0.0))
	return fmod(lt + 0.28, 2.40)


func _d27_fresh_on() -> bool:
	return bool(_d27_rt("d27_beat_on", false)) and _d27_beat_phase() < 0.05


func _d27_cross_row(feet: Vector2, on_floor: bool, entry_jump_cx: float, stop_cx: float, exit_cx: float) -> Dictionary:
	# Cross one beat row from a fresh ON. Stage 0: wait for the
	# fresh ON at the row entry (dir 0 -- the caller positions
	# the hero). Stage 1: run right (jumping the entry gap at
	# entry_jump_cx when >= 0) to stop_cx (or exit_cx when
	# stop_cx < 0: one-ON crossing). Stage 2: wait on the stop
	# dash for the next fresh ON. Stage 3: run to exit_cx.
	# Returns {"arrived": true} once past exit_cx on the row.
	if feet.x >= exit_cx and on_floor:
		_d27_stage = 0
		return {"arrived": true}
	match _d27_stage:
		0:
			if _d27_fresh_on():
				_d27_stage = 1
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		1:
			var target: float = stop_cx if stop_cx >= 0.0 else exit_cx
			if on_floor and feet.x >= target:
				if stop_cx >= 0.0:
					_d27_stage = 2
					return {"dir": 0.0, "jump": false, "waiting": true}
				_d27_stage = 0
				return {"arrived": true}
			if entry_jump_cx >= 0.0 and on_floor and feet.x >= entry_jump_cx:
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}
		2:
			if _d27_fresh_on():
				_d27_stage = 3
				return {"dir": 1.0, "jump": false, "waiting": false}
			return {"dir": 0.0, "jump": false, "waiting": true}
		_:
			return {"dir": 1.0, "jump": false, "waiting": false}


func _d27_jump_to(feet: Vector2, on_floor: bool, takeoff_cx: float, dir_sign: float, brake_cx: float) -> Dictionary:
	# Jump toward a narrow target (46 px riser): walk to the
	# takeoff point, jump, brake (dir 0) once past brake_cx so
	# the hero drops onto the riser instead of overshooting.
	# Returns {"arrived": true} when standing past the takeoff
	# at the target height band -- the caller checks feet.y.
	if on_floor:
		if dir_sign > 0.0 and feet.x >= takeoff_cx:
			return {"dir": 1.0, "jump": true, "waiting": false}
		if dir_sign < 0.0 and feet.x <= takeoff_cx:
			return {"dir": -1.0, "jump": true, "waiting": false}
		return {"dir": dir_sign, "jump": false, "waiting": false}
	if dir_sign > 0.0 and feet.x >= brake_cx:
		return {"dir": 0.0, "jump": false, "waiting": false}
	if dir_sign < 0.0 and feet.x <= brake_cx:
		return {"dir": 0.0, "jump": false, "waiting": false}
	return {"dir": dir_sign, "jump": false, "waiting": false}


func _d27_l133(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Beat rows feet 532/434/338, big bars feet 434 (bigC) /
	# 338 (bigB) / 242 (bigA), risers between. Rows are crossed
	# only from a fresh ON; row 3 fits one ON (OFF catches the
	# hero on dash 4), rows 2/1 stop mid-row on a dash (332 px
	# at 243 px/s outlasts the 1.20 s ON). Star (746,410) is
	# collected at the row-2 exit.
	match _d27_phase:
		0:
			# Row 3 (spawn dash): cross to dash 4 (cx 350).
			var o: Dictionary = _d27_cross_row(feet, on_floor, -1.0, -1.0, 350.0)
			if o.has("arrived"):
				_d27_phase = 1
				return {"dir": 0.0, "jump": false, "waiting": false}
			return o
		1:
			# Jump up to riser [376,484] (top 484), brake cx 395.
			if on_floor and feet.y >= 476.0 and feet.y <= 492.0:
				_d27_phase = 2
				return {"dir": -1.0, "jump": false, "waiting": false}
			return _d27_jump_to(feet, on_floor, 335.0, 1.0, 395.0)
		2:
			# Jump up-left to bigC (top 434), walk to cx 300.
			if on_floor and feet.y >= 428.0 and feet.y <= 442.0:
				if feet.x >= 300.0:
					_d27_phase = 3
					_d27_stage = 0
					return {"dir": 0.0, "jump": false, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 476.0 and feet.y <= 492.0:
				if feet.x <= 395.0:
					return {"dir": -1.0, "jump": true, "waiting": false}
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		3:
			# Row 2: entry jump at bigC edge (cx 315), mid-stop
			# dash 2 (cx 542), exit cx 740 (last dash / riser).
			var o: Dictionary = _d27_cross_row(feet, on_floor, 315.0, 542.0, 740.0)
			if o.has("arrived"):
				_d27_phase = 4
				return {"dir": 0.0, "jump": false, "waiting": false}
			return o
		4:
			# Jump up to riser [760,386] (top 386), brake cx 778.
			if on_floor and feet.y >= 378.0 and feet.y <= 394.0:
				_d27_phase = 5
				return {"dir": -1.0, "jump": false, "waiting": false}
			return _d27_jump_to(feet, on_floor, 745.0, 1.0, 778.0)
		5:
			# Jump up-left to bigB (top 338), walk to cx 680.
			if on_floor and feet.y >= 330.0 and feet.y <= 346.0:
				if feet.x >= 680.0:
					_d27_phase = 6
					_d27_stage = 0
					return {"dir": 0.0, "jump": false, "waiting": true}
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 378.0 and feet.y <= 394.0:
				if feet.x <= 778.0:
					return {"dir": -1.0, "jump": true, "waiting": false}
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		6:
			# Row 1: entry jump at bigB edge (cx 700), mid-stop
			# dash 2 (cx 926), exit cx 1120 (last dash).
			var o: Dictionary = _d27_cross_row(feet, on_floor, 700.0, 926.0, 1120.0)
			if o.has("arrived"):
				_d27_phase = 7
				return {"dir": 0.0, "jump": false, "waiting": false}
			return o
		7:
			# Jump up to riser [1144,290] (top 290), brake 1162.
			if on_floor and feet.y >= 282.0 and feet.y <= 298.0:
				_d27_phase = 8
				return {"dir": -1.0, "jump": false, "waiting": false}
			return _d27_jump_to(feet, on_floor, 1125.0, 1.0, 1162.0)
		8:
			# Jump up-left to bigA (top 242), walk right.
			if on_floor and feet.y >= 234.0 and feet.y <= 250.0:
				_d27_phase = 9
				return {"dir": 1.0, "jump": false, "waiting": false}
			if on_floor and feet.y >= 282.0 and feet.y <= 298.0:
				if feet.x <= 1162.0:
					return {"dir": -1.0, "jump": true, "waiting": false}
				return {"dir": -1.0, "jump": false, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		_:
			# bigA: jump the 98 gap to the door platform
			# (takeoff cx >= 1088 so the ~102 travel lands past
			# x1192), then walk into the door (cx 1214).
			if on_floor and feet.y >= 234.0 and feet.y <= 250.0 \
					and feet.x >= 1088.0 and feet.x <= 1100.0:
				return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}


func _d27_l134(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Top bar feet 240 (230 pulse-HI), bumps + plateau top 192;
	# bottom bar feet 480 (470 HI), bumps top 434, raised ends
	# top 436/434. Phase 0: left along the top, jumping each
	# bump from bump_right+15..+55 (bump 1 slides away as he
	# jumps), then jump onto the plateau [136,192,238,48]
	# (rev. 4 F1 -- official stance surface) and walk it left.
	# Phase 1: drop through the slot x86-136 between plateau
	# and left block (the official route) to the raised left
	# end (feet 436). Phase 2: right along the bottom, jumping
	# the bumps (bump-1 takeoff cx <= 395 so the star (500,460)
	# is collected walking the base), jump onto the raised
	# right end, door (cx 1214).
	if _d27_phase == 0 and feet.x <= 200.0 and feet.y <= 200.0:
		_d27_phase = 1
	if _d27_phase == 1 and on_floor and feet.y >= 428.0 and feet.y <= 444.0:
		_d27_phase = 2
	match _d27_phase:
		0:
			if on_floor and feet.y >= 224.0:
				# Edges: bump right faces 950/758/566 (home),
				# 518 (bump 1 slid) and 374 (plateau right
				# face) -- after the slide the hero lands
				# right of the slid bump and must jump it
				# too or he sticks on its face (trace f180);
				# same for the plateau face.
				for edge in [950.0, 758.0, 566.0, 518.0, 374.0]:
					var d: float = feet.x - edge
					if d >= 5.0 and d <= 55.0:
						return {"dir": -1.0, "jump": true, "waiting": false}
			return {"dir": -1.0, "jump": false, "waiting": false}
		1:
			return {"dir": -1.0, "jump": false, "waiting": false}
		_:
			if on_floor and feet.y >= 464.0:
				# Bottom bump 1 (left edge 424): takeoff cx
				# 370-395 (star), bumps 2/3 (664/904) and the
				# raised right end (1096): edge-cx 20-55.
				if feet.x >= 370.0 and feet.x <= 395.0:
					return {"dir": 1.0, "jump": true, "waiting": false}
				for edge in [660.0, 904.0, 1096.0]:
					var d: float = edge - feet.x
					# d >= 0: a pulse-phase landing can put the
					# hero inside d < 20 against the face
					# (fix round 1 trace: stuck x1088 vs raised
					# end 1096) -- jump from the face too.
					if d >= 0.0 and d <= 55.0:
						return {"dir": 1.0, "jump": true, "waiting": false}
			return {"dir": 1.0, "jump": false, "waiting": false}


func _d27_l135(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Squares top 386, 50 px gaps. Hop each gap (jump at
	# edge-25..edge-5, travel ~102 lands mid-next-square),
	# walk into the door (cx 1166). Star (520,365) is collected
	# on the third square. Clean run is dry (no rain burst at
	# level start; long burst at lc 53.17 is far past the route).
	if on_floor and feet.y >= 378.0 and feet.y <= 394.0:
		for edge in [182.0, 326.0, 470.0, 614.0, 758.0, 902.0, 1046.0]:
			var d: float = edge - feet.x
			# Edge 470: take off early (d 55-70) so the hero lands
			# cx 502-517 and walks through the star (520,365);
			# the normal late takeoff arcs over it (crossing
			# probe star_hit=false, 12 Dec 2026).
			if edge == 470.0:
				if d >= 55.0 and d <= 70.0:
					return {"dir": 1.0, "jump": true, "waiting": false}
			elif d >= 5.0 and d <= 25.0:
				return {"dir": 1.0, "jump": true, "waiting": false}
	return {"dir": 1.0, "jump": false, "waiting": false}


# Door 26 D26 (11 Dec 2026): invert-gravity drivers (L126-L130).
# Feet = TOP of the bbox (centre - ph/2); the jump launches downward and
# inverted gravity pulls the hero back up. The runtime publishes the live
# D26 state (d26_door_cx, d26_flee_state, d26_slot_idx, d26_gap_a/b/c,
# d26_teeth_up, d26_warp_active) -- the driver reads it, never re-derives it.
# Door 28 D28 (12 Dec 2026): Jetpack drivers (L136-L140).
# Waypoint flight controller: steer toward the target centre-x,
# thrust (jump held) to hold the target centre-y. Mirror-aware
# via the runtime's d28_is_nm (the crossing probe reuses this
# driver in nightmare); normal autopilot is unmirrored. Jump is
# HELD thrust here -- no tap guard.
func _d28_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d28_mx(x: float) -> float:
	return 1280.0 - x if bool(_d28_rt("d28_is_nm", false)) else x


func _d28_fly(feet: Vector2, tx: float, ty: float, waiting := false) -> Dictionary:
	var cx := feet.x
	var cy := feet.y - 19.5
	var vy := 0.0
	if _d28_prev_cy > -900.0:
		vy = (cy - _d28_prev_cy) * 60.0
	_d28_prev_cy = cy
	var dir := 0.0
	if tx - cx > 7.0:
		dir = 1.0
	elif cx - tx > 7.0:
		dir = -1.0
	# PD law: desired vy proportional to altitude error;
	# thrust when sinking faster than desired (tight hold,
	# needed for the L137 grille slot cy216 +-3).
	var desired_vy := clampf((ty - cy) * 4.0, -320.0, 270.0)
	var thrust := vy > desired_vy + 10.0
	return {"dir": dir, "jump": thrust, "waiting": waiting}


# Between-bars flight riding the bar bob: feedforward on the
# bar-top velocity so the hero tracks the moving band centre
# without lagging into bar-1 teeth when the bob rises.
func _d28_fly_between(feet: Vector2, tx: float, ty: float,
		bars_x: float) -> Dictionary:
	var cx := feet.x
	var cy := feet.y - 19.5
	var vy := 0.0
	if _d28_prev_cy > -900.0:
		vy = (cy - _d28_prev_cy) * 60.0
	_d28_prev_cy = cy
	var bob_vel := 0.0
	if _d28_prev_bars < 900.0:
		bob_vel = clampf((bars_x - _d28_prev_bars) * 60.0, -120.0, 120.0)
	_d28_prev_bars = bars_x
	var dir := 0.0
	if tx - cx > 7.0:
		dir = 1.0
	elif cx - tx > 7.0:
		dir = -1.0
	var desired_vy := clampf((ty - cy) * 5.0 + bob_vel, -320.0, 270.0)
	return {"dir": dir, "jump": vy > desired_vy + 5.0, "waiting": false}


func _d28_near(feet: Vector2, tx: float, ty: float, tol: float = 30.0) -> bool:
	return absf(feet.x - tx) <= tol and absf((feet.y - 19.5) - ty) <= tol


var _d28_dbg_n := 0
func _d28_driver(level: Dictionary, feet_in: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L136", "L137", "L138", "L139", "L140"]:
		return {}
	# Model round: driver targets are WORLD coords; feet arrive
	# global (screen), pan shifts L140 only.
	var feet := feet_in
	feet.y -= float(_d28_rt("d28_pan_y", 0.0))
	if OS.get_environment("D28_DEBUG") != "":
		_d28_dbg_n += 1
		if _d28_dbg_n % 30 == 0:
			print("D28DBG ", lid, " f=", _d28_dbg_n, " feet=", feet,
				" phase=", _d28_phase, " floor=", on_floor,
				" door=", _d28_rt("d28_door_state", "?"),
				" pstate=", _d28_rt("d28_phase_state", "?"),
				" pan=", _d28_rt("d28_pan_y", "?"),
				" grille=", _d28_rt("d28_grille_bars", "?"),
				" trio=", _d28_rt("d28_trio", "?"),
				" col=", _d28_rt("d28_col_lefts", "?"),
				" homing=", _d28_rt("d28_homing_state", "?"), " ",
				_d28_rt("d28_homing_pos", Vector2.ZERO))
	match lid:
		"L136":
			return _d28_l136(feet, on_floor)
		"L137":
			return _d28_l137(feet, on_floor)
		"L138":
			return _d28_l138(feet, on_floor)
		"L139":
			return _d28_l139(feet, on_floor)
		"L140":
			return _d28_l140(feet, on_floor)
	return {}


func _d28_l136(feet: Vector2, on_floor: bool) -> Dictionary:
	match _d28_phase:
		0:
			if _d28_near(feet, _d28_mx(640.0), 240.0, 34.0):
				_d28_phase = 1
			return _d28_fly(feet, _d28_mx(640.0), 240.0)
		1:
			if on_floor and absf(feet.y - 436.0) <= 8.0 \
					and absf(feet.x - _d28_mx(1180.0)) <= 60.0:
				_d28_phase = 2
			if absf(feet.x - _d28_mx(1180.0)) <= 30.0 and feet.y > 400.0 and feet.y < 440.0:
				return {"dir": 0.0, "jump": false, "waiting": false}
			return _d28_fly(feet, _d28_mx(1180.0), 414.0)
		2:
			if str(_d28_rt("d28_door_state", "")) == "present":
				_d28_phase = 3
			return _d28_fly(feet, _d28_mx(560.0), 300.0)
		_:
			return _d28_fly(feet, _d28_mx(1166.0), 414.0)


func _d28_l137(feet: Vector2, on_floor: bool) -> Dictionary:
	# Star (560,300), right side, WAIT for the grille vanish
	# schedule to open the pocket (timed MODEL), then enter.
	# Pillar descends x616: cross it early (phase 0/1 fast) or
	# wait left of it -- star leg crosses at cy300 while the
	# pillar bottom is still <280 in both modes.
	match _d28_phase:
		0:
			if _d28_near(feet, _d28_mx(560.0), 300.0, 34.0):
				_d28_phase = 1
			return _d28_fly(feet, _d28_mx(560.0), 300.0)
		1:
			if _d28_near(feet, _d28_mx(980.0), 260.0, 44.0):
				_d28_phase = 2
			return _d28_fly(feet, _d28_mx(980.0), 260.0)
		2:
			if int(_d28_rt("d28_grille_bars", 5)) == 0:
				_d28_phase = 3
			return _d28_fly(feet, _d28_mx(1020.0), 216.0, true)
		_:
			return _d28_fly(feet, _d28_mx(1214.0), 220.0)


func _d28_l138(feet: Vector2, on_floor: bool) -> Dictionary:
	match _d28_phase:
		0:
			if _d28_near(feet, _d28_mx(150.0), 470.0, 44.0):
				_d28_phase = 1
			return _d28_fly(feet, _d28_mx(150.0), 470.0)
		1:
			if _d28_near(feet, _d28_mx(150.0), 140.0, 44.0):
				_d28_phase = 2
			return _d28_fly(feet, _d28_mx(150.0), 140.0)
		2:
			if _d28_near(feet, _d28_mx(520.0), 140.0, 36.0):
				_d28_phase = 3
			return _d28_fly(feet, _d28_mx(520.0), 140.0)
		3:
			if _d28_near(feet, _d28_mx(640.0), 180.0, 30.0):
				_d28_phase = 4
			return _d28_fly(feet, _d28_mx(640.0), 180.0)
		4:
			if _d28_near(feet, _d28_mx(900.0), 114.0, 44.0):
				_d28_phase = 5
			return _d28_fly(feet, _d28_mx(900.0), 114.0)
		5:
			var trig_x := _d28_mx(1120.0)
			if (not bool(_d28_rt("d28_is_nm", false)) and feet.x >= 1090.0) \
					or (bool(_d28_rt("d28_is_nm", false)) and feet.x <= 190.0):
				_d28_phase = 6
			return _d28_fly(feet, trig_x, 114.0)
		6:
			if _d28_near(feet, _d28_mx(150.0), 114.0, 50.0):
				_d28_phase = 7
			return _d28_fly(feet, _d28_mx(150.0), 114.0)
		7:
			if bool(_d28_rt("d28_is_nm", false)):
				var saw7: Vector2 = _d28_rt("d28_saw_centre", Vector2(-999, -999))
				if saw7.y > 380.0 and saw7.x < 700.0 \
						and _d28_near(feet, _d28_mx(150.0), 680.0, 60.0):
					_d28_phase = 8
				return _d28_fly(feet, _d28_mx(150.0), 680.0)
			if _d28_near(feet, _d28_mx(150.0), 470.0, 50.0):
				_d28_phase = 8
			return _d28_fly(feet, _d28_mx(150.0), 470.0)
		8:
			if bool(_d28_rt("d28_is_nm", false)) \
					and not _d28_near(feet, _d28_mx(150.0), 470.0, 50.0):
				return _d28_fly(feet, _d28_mx(150.0), 470.0)
			_d28_phase = 9
			return _d28_fly(feet, _d28_mx(542.0), 506.0)
		_:
			var saw: Vector2 = _d28_rt("d28_saw_centre", Vector2(-999, -999))
			var door_x := _d28_mx(542.0)
			if saw.x > -900.0 and saw.y >= 220.0 \
					and not bool(_d28_rt("d28_is_nm", false)):
				return _d28_fly(feet, _d28_mx(300.0), 470.0)
			return _d28_fly(feet, door_x, 506.0)


func _d28_l139(feet: Vector2, on_floor: bool) -> Dictionary:
	# Star leg cy200 (tabs trigger as hero passes; tab ext is
	# solid but clear of cy200), trigger cx1020, climb cy110,
	# return high evading homing, descend to door.
	match _d28_phase:
		0:
			if _d28_near(feet, _d28_mx(640.0), 200.0, 34.0):
				_d28_phase = 1
			return _d28_fly(feet, _d28_mx(640.0), 200.0)
		1:
			if (not bool(_d28_rt("d28_is_nm", false)) and feet.x >= 1020.0) \
					or (bool(_d28_rt("d28_is_nm", false)) and feet.x <= 260.0):
				_d28_phase = 2
			return _d28_fly(feet, _d28_mx(1060.0), 200.0)
		2:
			if _d28_near(feet, _d28_mx(1060.0), 110.0, 40.0):
				_d28_phase = 3
			return _d28_fly(feet, _d28_mx(1060.0), 110.0)
		3:
			var hp: Vector2 = _d28_rt("d28_homing_pos", Vector2(-999, -999))
			var hs := int(_d28_rt("d28_homing_state", 0))
			var ty := 110.0
			if hs == 2 and hp.distance_to(Vector2(feet.x, feet.y - 19.5)) < 230.0:
				ty = clampf(hp.y - 240.0, 50.0, 650.0) if hp.y > 210.0 \
					else clampf(hp.y + 240.0, 50.0, 650.0)
			if absf(feet.x - _d28_mx(62.0)) <= 25.0 \
					and str(_d28_rt("d28_door_state", "")) == "present":
				_d28_phase = 4
			return _d28_fly(feet, _d28_mx(62.0), ty)
		_:
			return _d28_fly(feet, _d28_mx(62.0), 268.0)


func _d28_l140(feet: Vector2, on_floor: bool) -> Dictionary:
	# Model-round route (world coords; pan follows):
	# S0 star cy360 -> T1 zone; left under row1; T2 converge
	# cx340, back left T3 zone; below lane right (column +
	# trio fire), up right gap, between lane left (segment
	# in), wait segment dwell/out at cx220, pocket cx86 T6;
	# centre T7; shaft climb to alcove door.
	var state := str(_d28_rt("d28_phase_state", "S0"))
	if state != _d28_last_state:
		_d28_last_state = state
		_d28_state_t0 = _elapsed
	var nm := bool(_d28_rt("d28_is_nm", false))
	var cx := feet.x
	var cy := feet.y - 19.5
	var cx_n := 1280.0 - cx if nm else cx
	match state:
		"S0":
			if _d28_phase == 0:
				if _d28_near(feet, _d28_mx(640.0), 360.0, 34.0):
					_d28_phase = 1
				return _d28_fly(feet, _d28_mx(640.0), 360.0)
			return _d28_fly(feet, _d28_mx(640.0), 300.0)
		"T1":
			if _elapsed - _d28_state_t0 < 2.6:
				return _d28_fly(feet, _d28_mx(640.0), 400.0)
			return _d28_fly(feet, _d28_mx(120.0), 400.0)
		"T2":
			if _d28_phase < 2:
				_d28_phase = 2
			if _elapsed - _d28_state_t0 < 1.6:
				return _d28_fly(feet, _d28_mx(150.0), 420.0)
			if _d28_phase == 2:
				if cx_n >= 400.0:
					_d28_phase = 3
				return _d28_fly(feet, _d28_mx(460.0), 420.0)
			return _d28_fly(feet, _d28_mx(150.0), 320.0)
		"T3", "T4":
			# Drop below via the left gap before bar2 slides
			# in (T4), wait for it, then below lane right
			# (column cx840 + trio cx1040 fire behind hero).
			if _d28_phase < 4:
				_d28_phase = 4
			if _d28_phase == 4:
				if cy >= 600.0:
					_d28_phase = 5
				return _d28_fly(feet, _d28_mx(90.0), 620.0)
			# Below right: cx440 fires T4 (bar2 slides in
			# above hero), column cx840 + trio cx1040 behind.
			return _d28_fly(feet, _d28_mx(1210.0), 620.0)
		"T5":
			# Up right gap, between lane left cy420 (segment
			# slides in at cx1080), wait dwell/out at cx220,
			# pocket cx86 (T6 cx<=128 cy<=470).
			var seg_state := int(_d28_rt("d28_col_pop_state", 0))
			if _d28_phase < 6:
				_d28_phase = 6
			if _d28_phase == 6:
				if cy <= 440.0:
					_d28_phase = 7
				return _d28_fly(feet, _d28_mx(1210.0), 420.0)
			if _d28_phase == 7:
				if cx_n <= 260.0:
					_d28_phase = 8
				return _d28_fly(feet, _d28_mx(220.0), 420.0)
			if _d28_phase == 8:
				if seg_state == 4 or seg_state == 0:
					_d28_phase = 9
				return _d28_fly(feet, _d28_mx(220.0), 420.0, true)
			return _d28_fly(feet, _d28_mx(86.0), 420.0)
		"T6":
			if _elapsed - _d28_state_t0 < (1.0 if nm else 1.5):
				return _d28_fly(feet, _d28_mx(86.0), 400.0, true)
			return _d28_fly(feet, _d28_mx(640.0), 300.0)
		"T7", "T8":
			if cy > 200.0:
				return _d28_fly(feet, _d28_mx(590.0), 170.0)
			return _d28_fly(feet, _d28_mx(542.0), 122.0)
	return _d28_fly(feet, _d28_mx(640.0), 300.0)


func _d26_feet() -> Vector2:
	# Invert feet: centre - ph/2 (the top of the bbox).
	return _player.global_position + Vector2(0.0, -_hero_ph() / 2.0)


func _d26_dir_to(feet: Vector2, tx: float) -> float:
	if absf(feet.x - tx) <= 6.0:
		return 0.0
	return 1.0 if tx > feet.x else -1.0


func _d26_walk_to(feet: Vector2, tx: float) -> Dictionary:
	if absf(feet.x - tx) <= 6.0:
		return {"arrived": true}
	return {"dir": _d26_dir_to(feet, tx), "jump": false, "waiting": false}


func _d26_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d26_door_cx(level: Dictionary) -> float:
	var v: Variant = _d26_rt("d26_door_cx", null)
	if v != null:
		return float(v)
	var d: Dictionary = level.get("door", {})
	return float(d.get("x", 0.0)) + float(d.get("w", 36.0)) * 0.5


func _d26_gap(idx: int) -> Array:
	# Live gap interval [left, right]; empty = closed, [x, x] = closed.
	var key: String = "d26_gap_a" if idx == 0 else ("d26_gap_b" if idx == 1 else "d26_gap_c")
	var v: Variant = _d26_rt(key, [])
	if v is Array:
		return v
	return []


func _d26_teeth_up(idx: int) -> bool:
	var v: Variant = _d26_rt("d26_teeth_up", [])
	if v is Array and idx < (v as Array).size():
		return bool((v as Array)[idx])
	return false

func _d26_is_nm() -> bool:
	# Mirror flag, published by the runtime (level_runtime.gd
	# _d26_publish). False when there is no runtime (harness).
	return bool(_d26_rt("d26_is_nm", false))


func _d26_teeth_remain(idx: int) -> float:
	# Seconds until the L128 strip's next state change (runtime
	# d26_teeth_remain). 99.0 when unpublished (old runtime).
	var v: Variant = _d26_rt("d26_teeth_remain", [])
	if v is Array and idx < (v as Array).size():
		return float((v as Array)[idx])
	return 99.0


func _d26_slot_step_dir(level: Dictionary) -> float:
	# Direction the slot door steps, from the slot_door hazard's
	# slot list in the (mirrored) level dict: L129 -1 normal /
	# +1 nightmare; L130 -1 normal / +1 nightmare. Default -1.
	for h in (level.get("hazards", []) as Array):
		if typeof(h) == TYPE_DICTIONARY and str((h as Dictionary).get("type", "")) == "slot_door":
			var slots: Array = (h as Dictionary).get("slots", [])
			if slots.size() >= 2:
				var x0: float = float((slots[0] as Dictionary).get("x", 0.0))
				var x1: float = float((slots[1] as Dictionary).get("x", 0.0))
				if x1 > x0:
					return 1.0
				if x1 < x0:
					return -1.0
	return -1.0


func _d26_hold(feet: Vector2, tgt: float) -> float:
	# Hold a descent point: steer back toward it with a 6 px
	# deadband, else hold still. (L128 descent safety net.)
	if feet.x > tgt + 6.0:
		return -1.0
	if feet.x < tgt - 6.0:
		return 1.0
	return 0.0



func _d26_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid != "L126" and lid != "L127" and lid != "L128" and lid != "L129" and lid != "L130":
		return {}
	var inv: Vector2 = _d26_feet()
	var out: Dictionary = {}
	match lid:
		"L126":
			out = _d26_l126(level, inv, on_floor)
		"L127":
			out = _d26_l127(level, inv, on_floor)
		"L128":
			out = _d26_l128(level, inv, on_floor)
		"L129":
			out = _d26_l129(level, inv, on_floor)
		"L130":
			out = _d26_l130(level, inv, on_floor)
	if out.is_empty():
		return {}
	var jump: bool = bool(out.get("jump", false))
	if jump and _elapsed - _d26_last_tap < 0.15:
		out["jump"] = false
		jump = false
	if jump:
		_d26_last_tap = _elapsed
	_d26_prev_feet = inv
	return out


func _d26_l126(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Bar feet 432 (y292-430). Gaps A [276,326] B [660,758] C [852,902]
	# (closed at load, opened by the runtime on approach). Jump at a
	# gap's edge: the jump travels ~105 px, so taking off at the edge
	# lands past the far edge. After the door flees once it dwells at
	# the other end (state 4) and never flees again -- walk into it
	# there. Fix round cycle 1: the gap jumps run FIRST, in both
	# directions and in EVERY flee state -- the old state-4 early
	# return skipped them on the return crossing, so the hero walked
	# straight into the gaps (death at feet 790.7, 36.9). Takeoff
	# window 10 px (was 14): a 14 px takeoff could land on the far
	# edge itself at the 103 px travel extreme (gap B return); 10 px
	# lands >= 2.5 px past it. Gap intervals come from the runtime,
	# so they are already mirrored in nightmare.
	var flee_state: int = int(_d26_rt("d26_flee_state", 0))
	var door_cx: float = _d26_door_cx(level)
	if on_floor and feet.y >= 426.0 and feet.y <= 438.0:
		for gi in range(3):
			var g: Array = _d26_gap(gi)
			if g.size() != 2:
				continue
			var gl: float = float(g[0])
			var gr: float = float(g[1])
			if gr - gl < 2.0:
				continue  # closed
			if feet.x < gl and gl - feet.x <= 10.0:
				# At the gap's left edge: jump now (lands past gr).
				return {"dir": 1.0, "jump": true, "waiting": false}
			if feet.x > gr and feet.x - gr <= 10.0:
				# Approaching an open gap from the right (coming back).
				return {"dir": -1.0, "jump": true, "waiting": false}
	if flee_state == 4:
		# Door dwells at the far end; walk straight into it.
		return _d26_walk_to(feet, door_cx)
	# Still crossing (or the door is mid-flee): head for the door;
	# if it is fleeing, wait under cover of the bar until it dwells
	# (state 4) -- the walk_to above takes over then.
	if flee_state != 0 and flee_state != 4:
		return {"dir": 0.0, "jump": false, "waiting": true}
	return _d26_walk_to(feet, door_cx)

func _d26_l127(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Mass top feet 146, middle bar feet 336, bottom band feet 480.
	# The hero spawns on the BOTTOM band (feet 480): walk off its
	# far end and steer toward the middle band while rising to catch
	# it (feet 336); walk on the middle bar to the rise boundary and
	# the runtime rises him to the mass top (zone launch, band
	# disabled during the launch); jump the top notch (x564-614)
	# while the teeth are retracted, then jump into the door while
	# airborne (walking into the slot kills). Phases are derived from
	# the hero's position every frame, not a counter -- a rise that
	# overshoots the middle band lands on the mass top and the
	# driver simply continues from there.
	# Fix round cycle 1: the middle-bar rise reads the runtime's
	# d26_l127_rise_armed flag. The old code waited forever at
	# cx<=520 when the hero arrived on the middle bar LEFT of the
	# boundary (rise never armed -- arming needs cx > 516 first).
	# Now an unarmed hero on the fire side walks to the arm side
	# first, then crosses. All x-intervals mirror in nightmare
	# (boundary 516 / 764; the bottom teeth pop at load in BOTH
	# modes -- spawn sits inside their 100 px trigger zone -- so in
	# nightmare the driver must walk AWAY from the mirrored teeth,
	# i.e. right, not into them).
	var door_cx: float = _d26_door_cx(level)
	var nm: bool = _d26_is_nm()
	var sgn: float = -1.0 if nm else 1.0  # progress along the mass top
	var bnd: float = 764.0 if nm else 516.0  # rise boundary
	var armed: bool = bool(_d26_rt("d26_l127_rise_armed", false))
	# On the mass top (feet 146): notch jump + door jump.
	if on_floor and feet.y >= 140.0 and feet.y <= 152.0:
		_d26_phase = 2
		# Notch jump takeoff window / teeth-up wait window / door
		# jump takeoff window, mirrored (normal values first).
		var n0: float = 735.0 if nm else 505.0
		var n1: float = 775.0 if nm else 545.0
		# Wait window: the whole approach to the notch (takeoff
		# window included -- at the boundary cx the old code waited
		# nowhere while the teeth were up).
		var w0: float = 735.0 if nm else 470.0
		var w1: float = 810.0 if nm else 545.0
		var d0: float = 480.0 if nm else 780.0
		var d1: float = 500.0 if nm else 800.0
		# Jump the notch: take off short of it (lands past it) --
		# only while the teeth are retracted.
		if feet.x >= n0 and feet.x <= n1 and not _d26_teeth_up(0):
			return {"dir": sgn, "jump": true, "waiting": false}
		# Teeth up while approaching the notch: wait short of it.
		if feet.x >= w0 and feet.x <= w1 and _d26_teeth_up(0):
			return {"dir": 0.0, "jump": false, "waiting": true}
		# Jump into the door: take off short of it so the rising
		# body overlaps the door's white rect while airborne.
		if feet.x >= d0 and feet.x <= d1:
			return {"dir": sgn, "jump": true, "waiting": false}
		return _d26_walk_to(feet, door_cx)
	# On the middle bar (feet 336): arm the rise, then cross the
	# boundary. Armed: walk toward the boundary (the runtime fires
	# on crossing). Unarmed on the arm side: walk toward the
	# boundary (arms en route). Unarmed on the fire side: walk to
	# the arm side first -- never wait there, the rise can't fire.
	if on_floor and feet.y >= 330.0 and feet.y <= 342.0:
		_d26_phase = 1
		var on_arm_side: bool = (feet.x < bnd) if nm else (feet.x > bnd)
		if armed or on_arm_side:
			return {"dir": -sgn, "jump": false, "waiting": false}
		return {"dir": sgn, "jump": false, "waiting": false}
	# On the bottom band (feet 480): walk off its far end, then off.
	if on_floor and feet.y >= 474.0 and feet.y <= 486.0:
		_d26_phase = 0
		return {"dir": -sgn, "jump": false, "waiting": false}
	# Airborne (walking off the bottom band, or mid-rise): above
	# the jump's bounce range (feet>220) steer toward the
	# notch-takeoff centre (525 / 755) -- the zone rise (feet
	# 336->146) and the bottom-band rise both need it (steering
	# sgn the whole rise lands past the takeoff window, death
	# cx558.3). Inside the bounce range (feet<=220) the hero is
	# in a notch/door jump's airtime: steer sgn, or the jump's
	# rightward travel is cancelled and he bounces in place
	# forever (cycle-2 timeout at cx~530). The zone launch locks
	# horizontal speed (vx cap 80), so steering sgn for the
	# rise's last 74 px adds ~2 px -- he still lands in-window.
	# Never jump here -- a jump would push the hero down.
	if not on_floor:
		if feet.y > 220.0:
			var tc: float = 755.0 if nm else 525.0
			return {"dir": _d26_dir_to(feet, tc), "jump": false, "waiting": false}
		return {"dir": sgn, "jump": false, "waiting": false}
	return _d26_walk_to(feet, door_cx)

func _d26_l128(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Top bars feet 144, long bar feet 336, top-right bar feet 144.
	# Descent: chained mid-air jumps straight down at the descent
	# point (body clear of the capsule spikes); steer only once
	# below the long bar's bottom (feet > 334), then let inverted
	# gravity pull the hero up to feet 336. Teeth strips A / B are
	# periodic (per-level _d26_teeth = [A, B], indices 0/1): wait
	# while up, cross while retracted. Walk off the long bar's far
	# end and rise to the far top bar, then walk to the door.
	# Fix round cycle 1: (a) the descent is a vertical drop (diag
	# probe: cx frozen at 108.6 through the whole descent -- dir=0
	# IS vertical; the REPORT's "residual velocity" theory was
	# wrong), but the descent now holds its point with a controller
	# as a safety net against any drift source; (b) strip entry is
	# gated on the REMAINING retracted window (runtime
	# d26_teeth_remain): enter only retracted with >= 1.0 s (A) /
	# 0.6 s (B) left, else wait for a fresh retraction -- the old
	# code entered whenever the teeth were down, even 0.1 s before
	# they popped (deaths x699.9-724 at t=3.70 s); (c) everything
	# mirrors in nightmare (descent point 110 / 1170, strip zones,
	# walk directions).
	var door_cx: float = _d26_door_cx(level)
	var nm: bool = _d26_is_nm()
	var sgn: float = -1.0 if nm else 1.0  # travel along the long bar
	var tgt: float = 1170.0 if nm else 110.0  # descent hold point
	# Strip zones (mirrored) + wait aprons on the approach side.
	var a0: float = 466.0 if nm else 660.0
	var a1: float = 608.0 if nm else 814.0
	var b0: float = 186.0 if nm else 1048.0
	var b1: float = 232.0 if nm else 1094.0
	var aw0: float = 608.0 if nm else 600.0
	var aw1: float = 680.0 if nm else 660.0
	var bw0: float = 232.0 if nm else 980.0
	var bw1: float = 300.0 if nm else 1048.0
	# Far end of the long bar (phase 4 trigger) + start-bar guard.
	var far_x: float = 150.0 if nm else 1130.0
	var on_start_bar: bool = (feet.x > 680.0) if nm else (feet.x < 600.0)
	if _d26_phase == 0:
		# On the start bar (feet 144): walk to the descent point,
		# then start the chained descent.
		if on_floor and feet.y >= 138.0 and feet.y <= 150.0 and on_start_bar:
			if absf(feet.x - tgt) <= 8.0:
				_d26_phase = 1
				return {"dir": _d26_hold(feet, tgt), "jump": true, "waiting": false}
			return {"dir": _d26_dir_to(feet, tgt), "jump": false, "waiting": false}
		# On the long bar already: phase 3.
		if on_floor and feet.y >= 330.0 and feet.y <= 342.0:
			_d26_phase = 3
		return {"dir": sgn, "jump": false, "waiting": false}
	if _d26_phase == 1:
		# Descending: chain mid-air jumps while airborne and above
		# the long bar's bottom (feet<=334), holding the descent
		# point. Once feet>334, move under the bar.
		if not on_floor:
			if feet.y > 334.0:
				_d26_phase = 2
				return {"dir": sgn, "jump": true, "waiting": false}
			return {"dir": _d26_hold(feet, tgt), "jump": true, "waiting": false}
		if on_floor and feet.y >= 138.0 and feet.y <= 150.0:
			# Back on the top bar (a jump returned): jump again.
			return {"dir": _d26_hold(feet, tgt), "jump": true, "waiting": false}
		if on_floor and feet.y >= 330.0 and feet.y <= 342.0:
			_d26_phase = 3
			return {"dir": sgn, "jump": false, "waiting": false}
		return {"dir": _d26_hold(feet, tgt), "jump": true, "waiting": false}
	if _d26_phase == 2:
		# Below the bar: slide toward the slide target (250 /
		# 1030 NM) UNDER the bar while staying low -- chained
		# jumps + steer sgn -- then stop jumping and rise
		# straight up onto the bar. Steering sgn WITHOUT jumps
		# rises through the gap left of the bar (x<184) into the
		# capsule (death cx176.4, top 243). And the descent point
		# must stay 110 / 1170: at 250 the hero lands ON TOP of
		# the long bar and every downward launch is blocked by
		# it (freeze at feet 203, vy 0 -- the bar's top is y242).
		var slide_tgt: float = 1030.0 if nm else 250.0
		var arrived: bool = (feet.x <= slide_tgt) if nm else (feet.x >= slide_tgt)
		if on_floor and feet.y >= 330.0 and feet.y <= 342.0:
			_d26_phase = 3
			return {"dir": sgn, "jump": false, "waiting": false}
		if arrived:
			# Under the bar: stop jumping, rise onto it.
			return {"dir": 0.0, "jump": false, "waiting": false}
		return {"dir": sgn, "jump": true, "waiting": false}
	# Phase 3: walk along the long bar (feet 336), waiting out the
	# teeth strips, then off the far end and up.
	if on_floor and feet.y >= 330.0 and feet.y <= 342.0:
		# In a wait apron: hold unless the strip is retracted with
		# enough window left to cross it. Inside a strip: never
		# wait -- walk out.
		var in_a: bool = feet.x >= a0 and feet.x <= a1
		var in_b: bool = feet.x >= b0 and feet.x <= b1
		var ap_a: bool = (feet.x > aw0 and feet.x <= aw1) if nm else (feet.x >= aw0 and feet.x < aw1)
		var ap_b: bool = (feet.x > bw0 and feet.x <= bw1) if nm else (feet.x >= bw0 and feet.x < bw1)
		if ap_a and not in_a and (_d26_teeth_up(0) or _d26_teeth_remain(0) < 1.0):
			return {"dir": 0.0, "jump": false, "waiting": true}
		if ap_b and not in_b and (_d26_teeth_up(1) or _d26_teeth_remain(1) < 0.6):
			return {"dir": 0.0, "jump": false, "waiting": true}
		if (feet.x >= far_x) if not nm else (feet.x <= far_x):
			_d26_phase = 4
			return {"dir": sgn, "jump": false, "waiting": false}
		return {"dir": sgn, "jump": false, "waiting": false}
	if _d26_phase == 4:
		# Off the far end, rising to the far top bar (feet 144);
		# then walk to the door.
		if on_floor and feet.y >= 138.0 and feet.y <= 150.0:
			return _d26_walk_to(feet, door_cx)
		return {"dir": 0.0, "jump": false, "waiting": false}
	return {"dir": sgn, "jump": false, "waiting": false}

func _d26_l129(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Long bar feet 336 (y292-336). The slot door steps toward
	# progress when the hero comes within ~60 px of the current
	# slot's approach edge; the farthest slot is enterable. Chase
	# it slowly toward progress. Fix round cycle 1: the chase
	# direction comes from the slot list in the (mirrored) level
	# dict (step_dir -1 normal / +1 nightmare) instead of hardcoded
	# left -- the old driver chased left in nightmare too, away
	# from the mirrored door (L129 NM timeout).
	var door_cx: float = _d26_door_cx(level)
	var sdir: float = _d26_slot_step_dir(level)
	var slot_idx: int = int(_d26_rt("d26_slot_idx", 0))
	var sliding: bool = bool(_d26_rt("d26_slot_sliding", false))
	if sliding:
		# The door is mid-slide: hold position, let it settle.
		return {"dir": 0.0, "jump": false, "waiting": true}
	if slot_idx >= 4:
		# Farthest slot: walk into the door.
		return _d26_walk_to(feet, door_cx)
	# Chase: walk toward the door's current slot; the door steps
	# away when we get within ~60 px, so keep following.
	if on_floor and feet.y >= 330.0 and feet.y <= 342.0:
		if (feet.x - door_cx) * -sdir <= 70.0:
			return {"dir": sdir, "jump": false, "waiting": false}
		return _d26_walk_to(feet, door_cx - sdir * 65.0)
	return {"dir": sdir, "jump": false, "waiting": false}

func _d26_l130_slid_cx(level: Dictionary) -> float:
	# Centre-x of the slid slot (slots[1]) from the level dict
	# (already mirrored in nightmare): normal 1118, NM 162.
	# Fix round 2: the pre-slide rise steers toward this, not
	# toward the live door centre (which starts at home, 1214,
	# and would steer the hero right while the door is still
	# sliding left).
	for h in (level.get("hazards", []) as Array):
		if typeof(h) == TYPE_DICTIONARY and str((h as Dictionary).get("type", "")) == "slot_door":
			var slots: Array = (h as Dictionary).get("slots", [])
			if slots.size() >= 2:
				var s1: Dictionary = slots[1]
				return float(s1.get("x", 0.0)) + float(s1.get("w", 36.0)) * 0.5
	return _d26_door_cx(level)


func _d26_l130(level: Dictionary, feet: Vector2, on_floor: bool) -> Dictionary:
	# Pillars feet 144 (cx 301/637/926), bottom bars feet 432
	# (cx 421/757/1094), warp exits (396,584)/(732,582)/(1068,588).
	# Loop: jump + steer toward progress from a bar (the rise either
	# catches the next pillar or warps to the next bar -- both
	# progress), jump + steer from a pillar (so the warp entry lands
	# in the NEXT bar's zone); then jump off the far bar, steer to
	# arm the slide, steer to the slid door centre and rise into it
	# at feet~199.
	# Fix round cycle 1: the old driver walked off pillar edges
	# (the warp then fired with the entry at the edge, sending the
	# hero back to the SAME bar: pillar 1 -> bar 1 -> pillar 1, the
	# 60 s timeout loop) and its airborne steering (toward the
	# nearest pillar) cancelled its on-bar steering (right). The new
	# rule steers toward progress everywhere. All targets mirror in
	# nightmare (pillars 979/643/354, far bar cx<=240, slide arm
	# cx<=129, slid door centre from the runtime).
	var door_cx: float = _d26_door_cx(level)
	var nm: bool = _d26_is_nm()
	var sgn: float = -1.0 if nm else 1.0  # progress direction
	var warp_active: bool = bool(_d26_rt("d26_warp_active", false))
	var slot_idx: int = int(_d26_rt("d26_slot_idx", 0))
	if warp_active:
		# Mid-warp (invisible ~0.7 s): no input.
		return {"dir": 0.0, "jump": false, "waiting": true}
	if _d26_phase == 0:
		# On a bottom bar (feet 432): jump + steer toward progress.
		# The far bar (cx>=1040 normal / cx<=240 nightmare) -> phase 5.
		var far: bool = (feet.x <= 240.0) if nm else (feet.x >= 1040.0)
		if on_floor and feet.y >= 426.0 and feet.y <= 438.0:
			if far:
				_d26_phase = 5
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": sgn, "jump": true, "waiting": false}
		# Hanging from a pillar (feet 144): jump + steer toward
		# progress (see the header note -- walking off the edge
		# warps back to the same bar).
		if on_floor and feet.y >= 138.0 and feet.y <= 150.0:
			return {"dir": sgn, "jump": true, "waiting": false}
		# Airborne and rising toward a pillar / warping: keep
		# steering toward progress.
		if not on_floor:
			return {"dir": sgn, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	# Phase 5: on the far bar (feet 432). Jump, steer toward the
	# door side to arm the slide (the slide arms at
	# |cx-edge|<=45: normal cx>=1151, NM cx<=93), then steer to
	# the slid door centre and rise into it at feet~199. The win
	# fires before feet reach 144 (warp). Cycle 2: the pre-slide
	# rise steered sgn the WHOLE way -- the old back_x steer-back
	# (1125 / 155) fought the arming and the hero rose past the
	# door unslid (timeout loop: top bar -> warp -> bar 3).
	# Fix round 2: that whole-way steering is superseded below --
	# with the slide now firing on the upward pass (M2, feet <
	# 430) it drifts the hero ~100 px past the slid door (cx
	# 1331 at slide completion vs the slid door 1118), so the
	# rise holds at the arm zone and then steers to the slid
	# centre instead.
	if slot_idx >= 1:
		# Door already slid: steer to its centre and rise into it.
		if on_floor and feet.y >= 426.0 and feet.y <= 438.0:
			return {"dir": sgn, "jump": true, "waiting": false}
		if feet.y <= 210.0 and feet.y >= 107.0:
			return {"dir": _d26_dir_to(feet, door_cx), "jump": false, "waiting": false}
		if (feet.x < door_cx - 8.0) if nm else (feet.x > door_cx + 8.0):
			return {"dir": -sgn, "jump": false, "waiting": false}
		return {"dir": 0.0, "jump": false, "waiting": false}
	if on_floor and feet.y >= 426.0 and feet.y <= 438.0:
		# On the far bar: jump and steer toward the door side (the
		# slide arms as we rise past the arm point).
		return {"dir": sgn, "jump": true, "waiting": false}
	if not on_floor:
		# Fix round 2 (M2 consequence): the slide now fires on
		# the upward pass past the bar line (feet < 430), ~0.4 s
		# later than the old mid-jump-down fire -- steering sgn
		# the whole rise drifts the hero ~100 px too far right
		# (cx 1331 at slide completion vs the slid door 1118)
		# and he warps instead of winning. Below the bar line,
		# steer sgn only until the arm zone (cx>=1151 normal /
		# cx<=129 NM), then hold still; past the bar line, steer
		# toward the slid slot centre (1118 / 162) so the hero
		# arrives at the door as it finishes sliding. The fire
		# needs |cx-edge|<=45 at the first frame past the line,
		# so the hold keeps him inside the window instead of
		# drifting out of it to the right.
		if feet.y >= 430.0:
			var _in_zone := (feet.x >= 1151.0) if not nm else (feet.x <= 129.0)
			if _in_zone:
				return {"dir": 0.0, "jump": false, "waiting": false}
			return {"dir": sgn, "jump": false, "waiting": false}
		return {"dir": _d26_dir_to(feet, _d26_l130_slid_cx(level)), "jump": false, "waiting": false}
	return {"dir": sgn, "jump": true, "waiting": false}

func _d25_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L121" and lid != "L122" and lid != "L123" and lid != "L124" and lid != "L125":
		return {}
	# Harness mode has no runtime (no live door / walls / square),
	# so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L121":
		out = _d25_l121(level, feet, on_floor)
	elif lid == "L122":
		out = _d25_l122(level, feet, on_floor)
	elif lid == "L123":
		out = _d25_l123(level, feet, on_floor)
	elif lid == "L124":
		out = _d25_l124(level, feet, on_floor)
	else:
		out = _d25_l125(level, feet, on_floor)
	# Pulse the TAP jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15-D23 pattern). Charges
	# bypass the guard (a held charge must survive it).
	if bool(out.get("charge", false)):
		return out
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d25_last_tap < 0.15:
		jump = false
	if jump:
		_d25_last_tap = _elapsed
	out["jump"] = jump
	return out

func _d17_driver(level: Dictionary, feet: Vector2, dir: float, on_floor: bool) -> Dictionary:
	var lid := str(level.get("id", ""))
	if lid != "L081" and lid != "L082" and lid != "L083" and lid != "L084" and lid != "L085":
		return {}
	# Harness mode has no runtime (no live door, no live balls),
	# so there is nothing to drive -- record-only.
	if _door_runtime == null or not is_instance_valid(_door_runtime):
		return {}
	var out: Dictionary = {}
	if lid == "L081":
		out = _d17_l081(level, feet, on_floor)
	elif lid == "L082":
		out = _d17_l082(level, feet, on_floor)
	elif lid == "L083":
		out = _d17_l083(level, feet, on_floor)
	elif lid == "L084":
		out = _d17_l084(level, feet, on_floor)
	else:
		out = _d17_l085(level, feet, on_floor)
	# Pulse the jump: a held jump bunny-hops on landing, so
	# enforce 0.15 s between taps (the D15/D16 pattern).
	var jump := bool(out.get("jump", false))
	if jump and _elapsed - _d17_last_tap < 0.15:
		jump = false
	if jump:
		_d17_last_tap = _elapsed
	out["jump"] = jump
	return out


# Door 29 D29 (14 Dec 2026): Sharp drivers L141-L145.
# Mirror-aware: logic runs in NORMAL coordinates (nx = 1280-cx
# in nightmare, output dir flipped); runtime publishes
# d29_is_nm / d29_pub. Jump is a grounded tap (threshold +
# on_floor), never held.
var _d29_phase := 0
var _d29_t := 0.0


func _d29_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d29_nm() -> bool:
	return bool(_d29_rt("d29_is_nm", false))


func _d29_pub() -> Dictionary:
	var p: Variant = _d29_rt("d29_pub", {})
	return p if p is Dictionary else {}


func _d29_out(ndir: float, jump: bool, waiting := false) -> Dictionary:
	return {"dir": -ndir if _d29_nm() else ndir,
		"jump": jump, "waiting": waiting}


func _d29_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L141", "L142", "L143", "L144", "L145"]:
		return {}
	var nx := 1280.0 - feet.x if _d29_nm() else feet.x
	if OS.get_environment("D29_DEBUG") != "":
		print("D29DBG ", lid, " nx=%.0f fy=%.0f ph=%d floor=%s pub=%s"
			% [nx, feet.y, _d29_phase, str(on_floor), str(_d29_pub())])
	match lid:
		"L141":
			return _d29_l141(nx, feet.y, on_floor)
		"L142":
			return _d29_l142(nx, feet.y, on_floor)
		"L143":
			return _d29_l143(nx, feet.y, on_floor)
		"L144":
			return _d29_l144(nx, feet.y, on_floor)
		"L145":
			return _d29_l145(nx, feet.y, on_floor)
	return {}


func _d29_l141(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Jump detach-1 tooth (station232), jump remaining cluster
	# airborne over detach2 320, jump station454, jump onto
	# pillar (star arc), stand through both passes, jump spike.
	match _d29_phase:
		0:
			if on_floor and nx >= 205.0:
				_d29_phase = 1
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		1:
			if on_floor and nx >= 295.0:
				_d29_phase = 2
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		2:
			if on_floor and nx >= 425.0:
				_d29_phase = 3
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		3:
			if on_floor and nx >= 618.0:
				_d29_phase = 4
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		4:
			var passes: Array = _d29_pub().get("passes", [])
			var done := false
			if passes.size() >= 2:
				var b: Dictionary = passes[1]
				var bx := float(b.get("x", 0.0))
				var bw := 56.0
				var nbx := 1280.0 - (bx + bw) if _d29_nm() else bx
				done = bool(b.get("done", false)) or (bool(b.get("active", false)) and nbx + bw < 640.0)
			if done and on_floor:
				_d29_phase = 5
				return _d29_out(1.0, true)
			if fy > 360.0 and nx > 720.0:
				_d29_phase = 6
				return _d29_out(1.0, false)
			var d := 0.0
			if nx < 680.0:
				d = 1.0
			elif nx > 692.0:
				d = -1.0
			return _d29_out(d, false, true)
		5:
			return _d29_out(1.0, false)
	return _d29_out(1.0, false)


func _d29_l142(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Trigger growth, retreat, arm risen dwell under base,
	# retreat, wait sunk, climb sunk tiers (star jump tier5),
	# descend jump, door.
	var phase := str(_d29_pub().get("phase", "pre"))
	match _d29_phase:
		0:
			if nx <= 815.0:
				_d29_phase = 1
			return _d29_out(-1.0, false)
		1:
			if nx >= 950.0:
				_d29_phase = 2
			return _d29_out(1.0, false)
		2:
			if phase == "risen":
				_d29_phase = 3
				return _d29_out(-1.0, false)
			if phase == "sunk":
				_d29_phase = 6
			return _d29_out(0.0, false, true)
		3:
			if phase == "creep" or phase == "sink" or phase == "sunk":
				_d29_phase = 4
				return _d29_out(1.0, false)
			if nx <= 850.0:
				return _d29_out(0.0, false, true)
			return _d29_out(-1.0, false)
		4:
			if nx >= 950.0:
				_d29_phase = 5
			return _d29_out(1.0, false)
		5:
			if phase == "sunk":
				_d29_phase = 6
				return _d29_out(-1.0, false)
			return _d29_out(0.0, false, true)
		6:
			if on_floor and fy > 300.0 and fy <= 330.0 and nx > 875.0:
				return _d29_out(-1.0, true)
			# Climb jump thresholds (grounded, running left).
			var th := [920.0, 860.0, 810.0, 760.0, 710.0]
			var idx := int(_d29_t)
			if idx < th.size():
				if on_floor and absf(nx - th[idx]) <= 12.0:
					_d29_t += 1.0
					return _d29_out(-1.0, true)
				if nx < th[idx] - 12.0:
					return _d29_out(1.0, false)
				return _d29_out(-1.0, false)
			if on_floor and fy < 100.0 and nx > 600.0:
				# Vertical star jump: instant vx law means
				# grounded leftward input walks into corner
				# tooth in one frame (death cx634 feet84);
				# steer left only once above teeth (fy<=70).
				_d29_phase = 17
				_d29_t = 0.0
				return _d29_out(0.0, true)
			# Top tier (616-660, teeth both corners): run to
			# the wall (nx~668, assist cx_tol) before jumping, so the arc
			# clears the right corner tooth (takeoff >=684
			# clips it at feet80) and the descending assist
			# lands centre. Fix-round2 driver route.
			if on_floor and fy > 120.0 and fy < 145.0:
				if nx > 669.0:
					return _d29_out(-1.0, false)
				# Vertical boarding jump, input released:
				# held left input + instant vx walks hero
				# grounded into far tooth on assist landing.
				return _d29_out(0.0, true)
			if not on_floor and fy < 145.0 and nx > 600.0:
				return _d29_out(0.0, false)
			if nx <= 580.0 and on_floor:
				_d29_phase = 7
				return _d29_out(-1.0, true)
			return _d29_out(-1.0, false)
		18:
			_d29_t += 1.0 / 60.0
			if on_floor:
				_d29_phase = 17
				return _d29_out(-1.0, true)
			return _d29_out(-1.0, false)
		17:
			if on_floor and fy > 100.0:
				_d29_phase = 7
				_d29_t = 0.0
				return _d29_out(-1.0, false)
			if fy > 70.0 and not on_floor:
				return _d29_out(0.0, false)
			return _d29_out(-1.0, false)
		22:
			if on_floor:
				_d29_phase = 8
				return _d29_out(-1.0, true)
			if fy < 280.0:
				return _d29_out(-1.0, false)
			return _d29_out(0.0, false)
		7:
			# Descent (fix-round2): jump each left corner
			# tooth, steer past the edge, drop vertically
			# onto the next tier clear of its tooth. A
			# running jump overshoots into the next tooth
			# (measured death cx427 feet272).
			var edges := [520.0, 472.0, 422.0, 374.0]
			var tops := [182.0, 230.0, 278.0, 326.0]
			var st := int(_d29_t)
			if st >= edges.size():
				return _d29_out(-1.0, false)
			if on_floor and fy > tops[st] + 20.0:
				_d29_t += 1.0
				return _d29_out(-1.0, false)
			if on_floor:
				if nx > edges[st] + 30.0:
					return _d29_out(-1.0, false)
				return _d29_out(-1.0, true)
			if nx > edges[st] - 12.0:
				return _d29_out(-1.0, false)
			return _d29_out(0.0, false)
	if on_floor and fy < 300.0 and nx <= 550.0:
		return _d29_out(-1.0, true)
	if on_floor and fy >= 300.0 and fy < 360.0 and nx <= 440.0:
		_d29_phase = 22
		return _d29_out(0.0, true)
	return _d29_out(-1.0, false)


func _d29_l143(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Bait: turn424 (before arm440, zero blocks), bait left,
	# jump chasing spike, star jump, door.
	var spike := float(_d29_pub().get("spike_cx", 638.0))
	if _d29_nm():
		spike = 1280.0 - spike
	match _d29_phase:
		0:
			if nx >= 424.0:
				_d29_phase = 1
				return _d29_out(-1.0, false)
			return _d29_out(1.0, false)
		1:
			if nx <= 150.0:
				_d29_phase = 2
				return _d29_out(1.0, false)
			return _d29_out(-1.0, false)
		2:
			if on_floor and spike - nx <= 95.0:
				_d29_phase = 3
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		3:
			if on_floor and nx >= 595.0:
				_d29_phase = 4
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
	return _d29_out(1.0, false)


func _d29_l144(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Corridors: right/left/right/right, star jump corridor1,
	# segment drop, bottom: jump station806, jump onto station
	# 566 block, vertical jump over bottom saw, door behind it.
	var saw := float(_d29_pub().get("saw_cx", 0.0))
	if _d29_nm():
		saw = 1280.0 - saw
	match _d29_phase:
		0:
			if fy > 144.0 and fy <= 200.0:
				return _d29_out(-1.0, false)
			if fy > 200.0:
				_d29_phase = 1
				return _d29_out(-1.0, false)
			# Star (640,110) collects grounded (hero rect
			# y105-144); gap jump over saw drop column.
			return _d29_out(1.0, false)
		11:
			if not on_floor and fy < 150.0:
				return _d29_out(-1.0, false)
			if fy > 200.0:
				_d29_phase = 1
				return _d29_out(-1.0, false)
			return _d29_out(1.0, false)
		10:
			if fy > 200.0:
				_d29_phase = 1
				return _d29_out(-1.0, false)
			return _d29_out(1.0, false)
		1:
			if on_floor and nx <= 390.0:
				_d29_phase = 13
				return _d29_out(-1.0, true)
			return _d29_out(-1.0, false)
		13:
			if nx <= 220.0:
				_d29_phase = 14
			return _d29_out(-1.0, false)
		14:
			if fy > 300.0:
				_d29_phase = 2
				return _d29_out(1.0, false)
			return _d29_out(1.0, false)
		2:
			if fy > 338.0 and fy <= 400.0:
				return _d29_out(-1.0, false)
			if fy > 400.0:
				_d29_phase = 3
				return _d29_out(1.0, false)
			return _d29_out(1.0, false)
		15:
			if not on_floor and fy < 350.0:
				return _d29_out(-1.0, false)
			if fy > 400.0:
				_d29_phase = 3
				return _d29_out(1.0, false)
			return _d29_out(1.0, false)
		3:
			if fy > 460.0:
				_d29_phase = 4
				return _d29_out(-1.0, false)
			return _d29_out(1.0, false)
		4:
			if on_floor and fy > 500.0 and nx <= 885.0:
				_d29_phase = 5
				return _d29_out(-1.0, true)
			return _d29_out(-1.0, false)
		5:
			# Run left off station806, then jump left onto the
			# station566 block top (feet530). Bottom saw enters
			# as cx crosses 620 during this jump, sweeping at
			# bottom_sweep_speed 300 (NM 462): closing only
			# 57 (NM 219), so the door run stays ahead.
			if on_floor and fy > 545.0 and nx <= 625.0:
				_d29_phase = 25
				return _d29_out(-1.0, true)
			return _d29_out(-1.0, false)
		25:
			# Run left off station566, fall to the floor, run
			# under the head station (bottom528 vs hero top539)
			# to the door, ahead of the bottom saw.
			return _d29_out(-1.0, false)
	return _d29_out(-1.0, false)


func _d29_l145(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Prompt warp chain BR->BL->MR->ML->TR, exit right (UR
	# slides), loop MR->ML->TR, exit left drop UR pad, TL door.
	# Star jump on ML. No waiting (column dawdle budget).
	match _d29_phase:
		0:
			if nx < 600.0 and fy > 500.0:
				_d29_phase = 1
				return _d29_out(-1.0, false)
			return _d29_out(1.0, false)
		1:
			if fy < 500.0:
				_d29_phase = 2
				return _d29_out(1.0, false)
			if on_floor and nx <= 205.0:
				return _d29_out(-1.0, true)
			return _d29_out(-1.0, false)
		2:
			if nx < 300.0 and fy < 400.0:
				_d29_phase = 4
				return _d29_out(1.0, false)
			return _d29_out(1.0, false)
		4:
			if fy < 200.0 and nx > 900.0:
				_d29_phase = 5
				return _d29_out(1.0, false)
			if on_floor and fy > 300.0 and fy < 360.0 \
					and nx >= 220.0 and nx < 260.0:
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		5:
			if nx < 300.0 and fy < 400.0:
				_d29_phase = 6
				return _d29_out(1.0, false)
			if fy < 200.0:
				return _d29_out(1.0, false)
			if nx > 1030.0:
				return _d29_out(-1.0, false)
			return _d29_out(0.0, false)
		6:
			if fy < 200.0 and nx > 900.0:
				_d29_phase = 7
				return _d29_out(-1.0, false)
			if on_floor and fy > 300.0 and fy < 360.0 \
					and nx >= 220.0 and nx < 260.0:
				return _d29_out(1.0, true)
			return _d29_out(1.0, false)
		7:
			if fy < 200.0 and nx < 600.0:
				_d29_phase = 8
				return _d29_out(-1.0, false)
			if nx > 985.0:
				return _d29_out(-1.0, false)
			return _d29_out(0.0, false)
	return _d29_out(-1.0, false)


func _decide(level: Dictionary) -> Dictionary:
	var feet: Vector2 = _feet_pos()
	var door: Dictionary = level["door"]
	var dx: float = float(door["x"]) - feet.x
	var dir: float = 0.0
	if absf(dx) > 24.0:
		dir = signf(dx)
		_last_dir = dir
	else:
		dir = 0.0
	var facing: float = dir if dir != 0.0 else _last_dir
	var on_floor: bool = _on_floor()
	# A plan is tied to one ground approach: any air/ground transition
	# invalidates it so the next approach is re-planned from real state.
	# Landing also ends any in-flight braking. Stage 1 (S4): the
	# transition clear also resets the timed-plan state, so a stale
	# saw_runin departure cannot survive a jump or a landing.
	if _plan_prev_on_floor and not on_floor:
		_plan_active = false
		if _plan_timed_kind == "saw_runin":
			_plan_t_dep = -1.0
			_plan_timed_kind = ""
	elif not _plan_prev_on_floor and on_floor:
		_plan_active = false
		_plan_next_check_x = -1e9
		_flight_active = false
		_flight_brake_x = -1.0
		if _plan_timed_kind == "saw_runin":
			_plan_t_dep = -1.0
			_plan_timed_kind = ""
	_plan_prev_on_floor = on_floor
	# Timed-platform wait state at entry (waiting for a departure, or
	# riding a mover) must not count as blocked: velocity is ~0 in
	# both cases by design.
	var timed_waiting: bool = _plan_active and _plan_timed_kind != "" \
			and _elapsed < _plan_t_dep
	# Door 14 (fix cycle 1): the movement driver owns Door-14
	# levels BEFORE the generic mover-ride check below -- the
	# generic _mover_ride_state intercepts any hero standing on
	# a `moving` platform and returns a ride decision, which
	# bypasses the D14 driver entirely (its waypoint advance
	# never fires while riding P1 / the lift / the slider, so
	# the hero walks off the mover and dies). The D14 driver
	# knows the mover timing (rise_on_board, sink, pulse) and
	# must own the ride. Dispatched here (not with the other
	# drivers below) for that reason; the later dispatch is
	# removed.
	var d14_early: Dictionary = _d14_driver(level, feet, dir, on_floor)
	if not d14_early.is_empty():
		return d14_early
	# Door 15: the wraparound driver owns Door-15 levels BEFORE
	# the generic mover-ride check below (same reason as D14:
	# the generic check would intercept a hero standing on a
	# bar and bypass the D15 driver). Dispatched here for that
	# reason.
	var d15_early: Dictionary = _d15_driver(level, feet, dir, on_floor)
	if not d15_early.is_empty():
		return d15_early
	# Door 16: the Palace Final driver owns Door-16 levels BEFORE
	# the generic mover-ride check below (same reason as D14/D15:
	# the generic check would intercept a hero standing on a bar
	# / riding the elevator and bypass the D16 driver). Dispatched
	# here for that reason.
	var d16_early: Dictionary = _d16_driver(level, feet, dir, on_floor)
	if not d16_early.is_empty():
		return d16_early
	# Door 17: the Ball Mission driver owns Door-17 levels BEFORE
	# the generic mover-ride check below (same reason as D14-D16:
	# the generic check would intercept a hero standing on a
	# ball's ride platform and bypass the D17 driver). Dispatched
	# here for that reason.
	var d17_early: Dictionary = _d17_driver(level, feet, dir, on_floor)
	if not d17_early.is_empty():
		return d17_early
	# Door 18: the Crates Mission driver owns Door-18 levels BEFORE
	# the generic mover-ride check below (same reason as D14-D17:
	# the generic check would intercept a hero standing on a crate
	# / slab and bypass the D18 driver). Dispatched here for that
	# reason.
	var d18_early: Dictionary = _d18_driver(level, feet, dir, on_floor)
	if not d18_early.is_empty():
		return d18_early
	# Door 19: the Push B Mission driver owns Door-19 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D18: the generic check would intercept a hero
	# standing on a lift / popup / rise_slide / pit_fill and
	# bypass the D19 driver). Dispatched here for that reason.
	var d19_early: Dictionary = _d19_driver(level, feet, dir, on_floor)
	if not d19_early.is_empty():
		return d19_early
	# Door 20: the Levers Mission driver owns Door-20 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D19: the generic check would intercept a hero
	# standing on a lever and bypass the D20 driver).
	# Dispatched here for that reason.
	var d20_early: Dictionary = _d20_driver(level, feet, dir, on_floor)
	if not d20_early.is_empty():
		return d20_early
	# Door 21: the Soko Mission driver owns Door-21 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D20: the generic check would intercept a hero
	# standing on a disc / lift / climb shaft and bypass the
	# D21 driver). Dispatched here for that reason.
	var d21_early: Dictionary = _d21_driver(level, feet, dir, on_floor)
	if not d21_early.is_empty():
		return d21_early
	# Door 22: the Bomb Mission driver owns Door-22 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D21: the generic check would intercept a hero
	# standing on a product / block / bar and bypass the D22
	# driver). Dispatched here for that reason.
	var d22_early: Dictionary = _d22_driver(level, feet, dir, on_floor)
	if not d22_early.is_empty():
		return d22_early
	# Door 23: the Bullets Mission driver owns Door-23 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D22: the generic check would intercept a hero
	# standing on a pad / dash row / gap-block and bypass the
	# D23 driver). Dispatched here for that reason.
	var d23_early: Dictionary = _d23_driver(level, feet, dir, on_floor)
	if not d23_early.is_empty():
		return d23_early
	# Door 24: the Jumping Mission driver owns Door-24 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D23: the generic check would intercept a hero
	# standing on a dash row and bypass the D24 driver).
	# Dispatched here for that reason.
	var d24_early: Dictionary = _d24_driver(level, feet, dir, on_floor)
	if not d24_early.is_empty():
		return d24_early
	# Door 25: the Updown Mission driver owns Door-25 levels
	# BEFORE the generic mover-ride check below (same reason
	# as D14-D24: the generic check would intercept a hero
	# standing on a dash row and bypass the D25 driver).
	# Dispatched here for that reason.
	var d25_early: Dictionary = _d25_driver(level, feet, dir, on_floor)
	if not d25_early.is_empty():
		return d25_early
	# Door 26: the Invert Mission driver owns Door-26 levels (same
	# reason as D14-D25).
	var d26_early: Dictionary = _d26_driver(level, feet, dir, on_floor)
	if not d26_early.is_empty():
		return d26_early
	# Door 27: the Rhythm Mission driver owns Door-27 levels
	# (same reason as D14-D26).
	var d27_early: Dictionary = _d27_driver(level, feet, dir, on_floor)
	if not d27_early.is_empty():
		return d27_early
	# Door 28: the Jetpack driver owns Door-28 levels.
	var d28_early: Dictionary = _d28_driver(level, feet, dir, on_floor)
	if not d28_early.is_empty():
		return d28_early
	# Door 29: the Sharp driver owns Door-29 levels.
	var d29_early: Dictionary = _d29_driver(level, feet, dir, on_floor)
	if not d29_early.is_empty():
		return d29_early
	# Door 30: the Escape driver owns Door-30 levels.
	var d30_early: Dictionary = _d30_driver(level, feet, dir, on_floor)
	if not d30_early.is_empty():
		return d30_early
	# Door 31: the Startup driver owns Door-31 levels.
	var d31_early: Dictionary = _d31_driver(level, feet, dir, on_floor)
	if not d31_early.is_empty():
		return d31_early
	# Door 32: the Keyrun driver owns Door-32 levels.
	var d32_early: Dictionary = _d32_driver(level, feet, dir, on_floor)
	if not d32_early.is_empty():
		return d32_early
	# Riding a mover: exit by stepping off when its edge reaches
	# the next solid, by a simulated jump-off onto a mountable or
	# same-level destination past the gap (D15S2: the destination
	# sits 40 px above the mover, so the old same-level-only exit
	# never fired in 7.1 periods), or by the 2-period safety net.
	# While riding with no exit yet, WALK on the mover toward the
	# exit edge: waiting still lets the mover slide out from under
	# the hero onto a static floor lip (x~327.3 on D15S2). Riding
	# decisions stay waiting=true so the no-progress counter does
	# not kill a healthy ride (mover progress is periodic).
	var ride: Dictionary = _mover_ride_state(level, feet, on_floor, dir)
	if bool(ride.get("riding", false)):
		if _ride_since < 0.0:
			_ride_since = _elapsed
			_ride_best = feet.x * dir
			_ride_best_t = _elapsed
		if feet.x * dir > _ride_best + 1.0:
			_ride_best = feet.x * dir
			_ride_best_t = _elapsed
		if bool(ride.get("step_off", false)):
			_ride_since = -1.0
			_plan_t_exit = -1.0
			return {"dir": dir, "jump": false, "waiting": false}
		if bool(ride.get("jump_off", false)):
			_ride_since = -1.0
			_plan_t_exit = -1.0
			return {"dir": dir, "jump": true, "waiting": false}
		if _ride_jump_off(level, feet, dir, ride):
			_ride_since = -1.0
			_plan_t_exit = -1.0
			return {"dir": dir, "jump": true, "waiting": false}
		# 2-period safety net: still riding after two full mover
		# periods without progress (or past the jointly planned
		# t_exit + 0.5 s): force one mount-off attempt, then
		# re-arm. Without it D15S2 rode to the 2700-step timeout.
		var rperiod: float = float(ride.get("period", 0.0))
		var deadline: float = -1.0
		if rperiod > 0.0:
			deadline = _ride_best_t + 2.0 * rperiod
		if _plan_t_exit > 0.0:
			var exit_deadline: float = _plan_t_exit + 0.5
			deadline = exit_deadline if deadline < 0.0 \
					else minf(deadline, exit_deadline)
		if deadline > 0.0 and _elapsed >= deadline:
			var walk_to2: float = float(ride.get("walk_to", feet.x))
			var at_edge: bool = (dir > 0.0 \
						and feet.x >= walk_to2 - 20.0) \
					or (dir < 0.0 and feet.x <= walk_to2 + 20.0)
			if at_edge:
				_ride_since = -1.0
				_plan_t_exit = -1.0
				return {"dir": dir, "jump": true, "waiting": false}
			# Stage 2 pillar fix (L165): not at the edge yet --
			# a forced jump here lands in the gap (died at
			# 702.1, y770). Re-arm the net and keep walking to
			# the edge; step_off / _ride_jump_off own the exit.
			_ride_best_t = _elapsed
			_plan_t_exit = -1.0
		var walk_to: float = float(ride.get("walk_to", feet.x))
		var wdir: float = 0.0
		if walk_to - feet.x > 2.0:
			wdir = 1.0
		elif feet.x - walk_to > 2.0:
			wdir = -1.0
		return {"dir": wdir, "jump": false, "waiting": true}
	_ride_since = -1.0
	# Door 7: the spring driver owns spring stretches of the route
	# (launch points, mid-bounce steering, ferry/glider rides).
	# It returns {} when the current stretch is not spring-owned.
	var spring_dec: Dictionary = _spring_driver(level, feet, dir, on_floor)
	if not spring_dec.is_empty():
		return spring_dec
	# Door 8: the warp driver owns warp stretches of the route
	# (warp entries, teleport waits, post-exit air-steering,
	# slider/roamer waits, collapse runs). It returns {} when the
	# current stretch is not warp-owned.
	var warp_dec: Dictionary = _warp_driver(level, feet, dir, on_floor)
	if not warp_dec.is_empty():
		return warp_dec
	# Door 9: the scale driver owns Door-9 levels (growth/shrink
	# state, shrink-jumps, panel timing, stem tops, launch climbs).
	# It returns {} when the level is not a Door-9 level or the
	# current stretch is not scale-owned (the generic planner then
	# runs -- it must not jump a wide hero, see _scale_driver).
	var scale_dec: Dictionary = _scale_driver(level, feet, dir, on_floor)
	if not scale_dec.is_empty():
		return scale_dec
	# Door 10: the door driver owns Door-10 levels (the moving
	# door -- flee / train / slide / roam). It returns {} when the
	# level is not a Door-10 level or the live door state is
	# unavailable (harness mode -- the generic planner then runs,
	# record-only).
	var door_dec: Dictionary = _door_driver(level, feet, dir, on_floor)
	if not door_dec.is_empty():
		return door_dec
	# Door 11: the saw driver owns Door-11 levels (the triggered
	# saw timelines). It returns {} when the level is not a Door-11
	# level or no live saw state is available (harness mode -- the
	# generic planner then runs, record-only).
	var saw_dec: Dictionary = _saw_d11_driver(level, feet, dir, on_floor)
	if not saw_dec.is_empty():
		return saw_dec
	# Door 12: the flap driver owns Door-12 levels (the flight
	# routes). It returns {} when the level is not a Door-12
	# level (the generic planner then runs).
	var flap_dec: Dictionary = _flap_d12_driver(level, feet, dir, on_floor)
	if not flap_dec.is_empty():
		return flap_dec
	# Door 13: the gravity driver owns Door-13 levels (the flip
	# routes). It returns {} when the level is not a Door-13
	# level; on a Door-13 level it never returns {} (it owns the
	# level until the win -- a generic-planner jump would flip
	# gravity).
	var grav_dec: Dictionary = _gravity_d13_driver(level, feet, dir, on_floor)
	if not grav_dec.is_empty():
		return grav_dec
	# (Door 14 is dispatched before the generic mover-ride check
	# above, not here -- see the d14_early dispatch.)
	# Probe rect ahead.
	var probe := Rect2(
			feet.x if facing > 0.0 else feet.x - LOOKAHEAD,
			feet.y - 48.0, LOOKAHEAD, 52.0)
	var hazard_ahead: bool = false
	var timed_ahead: bool = false
	var timed_saw_ahead: bool = false
	for shape in _lethal_shapes(level):
		# Lane P: walk-under — a hazard whose bottom clears the
		# hero's head is not a jump trigger (spiked columns
		# hanging from a bar, down-spikes under a beam); the hero
		# runs under it. Jumping would rise into it.
		if _shape_bottom(shape) <= feet.y - _plan_height():
			continue
		if _shape_hits_rect(shape, probe):
			hazard_ahead = true
			# P6: a fully-landed triggered pillar never rises again,
			# so waiting for it is pointless -- the 3 s wait + forced
			# blind jump is exactly how the hero died on it (D06S1:
			# waited at ~488, forced jump into the landed wall).
			# The planner owns its jump; other timed shapes wait.
			if bool(shape.get("timed", false)) \
					and not bool(shape.get("landed", false)):
				timed_ahead = true
				# Stage 1 (§3): _lethal_shapes saw entries carry
				# {"centre", "timed"} (autopilot.gd L385-387),
				# so timed AND centre detects exactly moving
				# saws (static saws carry timed=false; spikes
				# and columns carry "rect", not "centre"). The
				# planner's lethal array (entries with a "saw"
				# key) is a DIFFERENT collection -- do not "fix"
				# this detection to look for a "saw" key here.
				if shape.has("centre"):
					timed_saw_ahead = true
	# Ground / gap / mount sensing from current platform rects.
	var rects: Array = _current_platform_rects(level)
	var ground_ahead: bool = false
	for probe_dx in [30.0, 60.0, 90.0]:
		var px: float = feet.x + facing * probe_dx
		for r in rects:
			if r.position.x <= px and px <= r.position.x + r.size.x \
					and feet.y - 6.0 <= r.position.y \
					and r.position.y <= feet.y + 14.0:
				ground_ahead = true
				break
		if ground_ahead:
			break
	var mount: bool = false
	for r in rects:
		var top: float = r.position.y
		if top < feet.y - 8.0 and top >= feet.y - _plan_max_rise(level):
			var near_edge: float = r.position.x if facing > 0.0 \
					else r.position.x + r.size.x
			var dist_edge: float = (near_edge - feet.x) * facing
			if dist_edge >= -10.0 and dist_edge <= 70.0:
				mount = true
				break
	var gap_ahead: bool = on_floor and not ground_ahead and not mount
	# Blocked (wall) detection.
	if on_floor and dir != 0.0 and not timed_waiting \
			and _player != null \
			and absf(_player.velocity.x) < 20.0:
		_blocked_frames += 1
	else:
		_blocked_frames = 0
	var blocked: bool = _blocked_frames > BLOCKED_FRAMES_JUMP
	# Timed hazard blocking safe ground: WAIT, then force a jump.
	# Stage 1 (§3): the branch must NOT nuke a saw_runin plan
	# while the hero legitimately waits for t_dep at safe ground
	# (timed_ahead is true whenever the disc swings into the probe
	# rect, i.e. every period), and the 3.0 s force-jump is DELETED
	# for moving saws -- it is a blind jump at an arbitrary phase.
	# The force-jump survives ONLY for non-saw timed shapes. While
	# a saw_runin plan waits, the guard below makes this `if` false
	# so the `else` resets _block_wait to 0.0.
	var safe_here: bool = true
	var prect: Rect2 = _player_rect()
	for shape in _lethal_shapes(level):
		if _shape_hits_rect(shape, prect):
			safe_here = false
			break
	# Stage 1 (C6 fix B): never WAIT on a stance a moving saw
	# sweeps through within one period -- waiting there traps the
	# hero until the disc returns into him (spike-d09 strategy 0
	# died waiting at 665.4 while the disc swept back to 695).
	# A stance safe only at this instant is not a waiting stance.
	# When unsafe, fall through so the planner / greedy can run
	# or jump out instead. (The saw_runin wait below is exempt:
	# its departure point was verified safe for a whole period
	# at formation.)
	var stance_unsafe: bool = false
	if timed_saw_ahead:
		for h in level["hazards"]:
			if String(h["type"]) != "saw":
				continue
			if not h.has("path") and not h.has("swing"):
				continue
			var per: float = _saw_period(h)
			if per > 0.0 and not _saw_stance_safe_period(prect, h,
					per, _elapsed):
				stance_unsafe = true
				break
	if timed_ahead and on_floor and safe_here and dir != 0.0 \
			and not stance_unsafe \
			and _plan_timed_kind != "saw_runin":
		_block_wait += 1.0 / 60.0
		if _block_wait < BLOCK_WAIT_MAX:
			_plan_active = false
			return {"dir": 0.0, "jump": false, "waiting": true}
		if timed_saw_ahead:
			return {"dir": 0.0, "jump": false, "waiting": true}
		_block_wait = 0.0
	else:
		_block_wait = 0.0
	# Stage 1 run-in wait: hold at the SAFE departure point until
	# t_dep. The hero never waits at the takeoff (it may be inside
	# the swept zone) and never waits inside the swept zone.
	if _plan_active and _plan_timed_kind == "saw_runin" \
			and _elapsed < _plan_t_dep and on_floor \
			and absf(feet.x - _plan_dep_x) <= 12.0:
		return {"dir": 0.0, "jump": false, "waiting": true}
	# Timed-platform departure: hold on safe ground until t_dep.
	if _plan_active and _plan_timed_kind != "" \
			and _plan_timed_kind != "saw_runin" \
			and _elapsed < _plan_t_dep \
			and on_floor and absf(feet.x - _plan_x) <= 12.0:
		var not_passed: bool = feet.x <= _plan_x + 0.1 if dir > 0.0 \
				else feet.x >= _plan_x - 0.1
		if not_passed:
			return {"dir": 0.0, "jump": false, "waiting": true}
	# Ballistic plan: when one holds, it owns the jump decision until
	# its takeoff point (the greedy trigger firing early is exactly
	# what mistimes chained jumps). A wall hit means the plan is stale.
	var planned_jump: bool = false
	var plan_holds: bool = false
	var wait_at_dep: bool = false
	if blocked:
		_plan_active = false
	elif on_floor and dir != 0.0:
		if _plan_active:
			if _plan_timed_kind == "saw_runin":
				# Stage 1 (S5): for a timed plan, "reached" is
				# position AND time: |feet.x - _plan_x| <= 4.05
				# AND |_elapsed - _plan_takeoff_time| <= PLAN_DT.
				# S2 (late): drop, never jump late -- the re-solve
				# searches the NEXT period. S3 (at the takeoff but
				# early): drop too; the hero must NOT wait at the
				# takeoff (it may be lethal) and must NOT jump
				# early. The re-solve runs in this same frame
				# (_recheck_due via the sentinel _plan_next_check_x).
				if _elapsed > _plan_takeoff_time + PLAN_DT:
					_plan_active = false
					_plan_timed_kind = ""
					_plan_t_dep = -1.0
				elif absf(feet.x - _plan_x) <= PLAN_KNIFE_EDGE \
						and absf(_elapsed - _plan_takeoff_time) \
								<= PLAN_DT:
					planned_jump = true
					_flight_brake_x = _plan_brake_x
					_flight_active = _plan_brake_x >= 0.0
					_plan_active = false
					_plan_timed_kind = ""
					_plan_t_dep = -1.0
					var jump_phase: float = 0.0
					if not _plan_saw.is_empty():
						jump_phase = fposmod(_elapsed,
								_saw_period(_plan_saw))
					print("SAW_RUNIN_JUMP feet.x=%.2f elapsed=%.4f "
							% [feet.x, _elapsed]
							+ "phase=%.4f" % jump_phase)
				elif (dir > 0.0 and feet.x > _plan_x + PLAN_KNIFE_EDGE) \
						or (dir < 0.0 and feet.x < _plan_x - PLAN_KNIFE_EDGE):
					# past the exec point without firing: drop, re-solve next period
					_plan_active = false
					_plan_timed_kind = ""
					_plan_t_dep = -1.0
				elif _plan_overshot(feet, dir):
					_plan_active = false
					_plan_timed_kind = ""
					_plan_t_dep = -1.0
				else:
					plan_holds = true
			elif _plan_reached(feet, dir):
				if _plan_board:
					_plan_active = false
					_plan_board = false
				else:
					planned_jump = true
					_flight_brake_x = _plan_brake_x
					_flight_active = _plan_brake_x >= 0.0
					_plan_active = false
			elif _plan_overshot(feet, dir):
				_plan_active = false
			else:
				plan_holds = true
		if not _plan_active and not planned_jump \
				and _recheck_due(feet, dir):
			var plan: Dictionary = _compute_plan(level, feet, dir)
			if bool(plan.get("ok", false)):
				_plan_x = float(plan["takeoff"])
				_plan_brake_x = float(plan.get("brake_x", -1.0))
				# Lane P: step-back plan — the takeoff is behind
				# the current stance; _decide walks back to it.
				_plan_step_back = bool(plan.get("step_back", false))
				_plan_t_dep = float(plan.get("t_dep", -1.0))
				_plan_timed_kind = str(plan.get("timed_kind", ""))
				_plan_board = bool(plan.get("board", false))
				_plan_t_exit = float(plan.get("t_exit", -1.0))
				# Stage 1: run-in plan state (defaults keep
				# dashed/mover plans unchanged).
				_plan_dep_x = float(plan.get("dep_x",
						float(plan["takeoff"])))
				_plan_takeoff_time = float(plan.get("takeoff_time",
						-1.0))
				_plan_saw = plan.get("saw", {})
				_plan_marginal = _plan_marginal \
						or bool(plan.get("marginal", false))
				_plan_blocked_by = ""
				_plan_active = true
				# Stage 2 pillar fix: log the adopted plan when
				# it is a pillar-top landing or a timed mover
				# boarding, so the verification log shows the
				# PLANNED route, not a greedy accident.
				if (float(plan.get("land_y", -1.0)) >= 0.0 \
						and absf(float(plan.get("land_y", -1.0)) \
								- feet.y) > 1.0) \
						or _plan_timed_kind == "mover":
					print("PLAN_PICK takeoff=%.2f land=(%.2f,%.2f) "
							% [float(plan["takeoff"]),
							float(plan.get("land_x", -1.0)),
							float(plan.get("land_y", -1.0))]
							+ "kind=%s t_dep=%.4f t_exit=%.4f elapsed=%.4f" % [
							_plan_timed_kind, _plan_t_dep,
							_plan_t_exit, _elapsed])
				if _plan_timed_kind == "saw_runin" \
						and _elapsed < _plan_t_dep:
					# Fresh run-in plan, still at the departure
					# point: wait here until t_dep (the wait
					# branch above owns later frames).
					wait_at_dep = true
				elif _plan_reached(feet, dir):
					if _plan_board and _plan_timed_kind != "" \
							and _elapsed < _plan_t_dep:
						# Fresh timed plan, already at the departure
						# point but t_dep not reached: wait here.
						wait_at_dep = true
					elif _plan_board:
						_plan_active = false
						_plan_board = false
					else:
						planned_jump = true
						_flight_brake_x = _plan_brake_x
						_flight_active = _plan_brake_x >= 0.0
						_plan_active = false
				else:
					plan_holds = true
			else:
				if str(plan.get("blocked_by", "")) != "":
					_plan_blocked_by = str(plan["blocked_by"])
				var recheck: float = 4.05 \
						if bool(plan.get("engaged", false)) \
						else PLAN_RECHECK_DIST
				_plan_next_check_x = feet.x + dir * recheck
	if wait_at_dep:
		return {"dir": 0.0, "jump": false, "waiting": true}
	var jump: bool = false
	if planned_jump:
		jump = true
	elif not plan_holds and on_floor:
		# Window-owned strip jump (Round 4): a strip jumps ONLY
		# when the current position lies INSIDE its applicable
		# takeoff window (the CHAIN window when chained, else the
		# single-strip window). The old `feet.x >= lo - 4.05`
		# fired one frame (one lattice step) early, assuming the
		# takeoff happens 4.05 px AFTER the decision -- but the
		# takeoff IS the decision position (D28S3V1: fired at
		# 495.0, window [498.66, 508.22]). Lattice membership is
		# the only test; there is no early fire in either
		# direction (mirrored for dir < 0).
		var strip: Dictionary = _nearest_strip(level, feet, dir)
		var strip_jump: bool = false
		var strip_hold: bool = false
		var strip_passed: bool = false
		if bool(strip.get("ok", false)):
			var win0: Dictionary = _strip_applicable_window(
					_lethal_shapes(level), strip["rect"] as Rect2,
					feet.y, dir)
			if bool(win0.get("ok", false)):
				var lo: float = float(win0["lo"])
				var hi: float = float(win0["hi"])
				if feet.x >= lo and feet.x <= hi:
					strip_jump = true
				elif (dir > 0.0 and feet.x < lo) \
						or (dir < 0.0 and feet.x > hi):
					strip_hold = true
				elif (dir > 0.0 and feet.x > hi) \
						or (dir < 0.0 and feet.x < lo):
					# Past the window's far end but not yet at
					# the strip: any jump now clips it (the
					# window is the set of takeoffs that clear).
					# The crude probe jump must not fire here
					# (D02S4V1: fired at 410.2, 2 px past the
					# window end, and died on the strip).
					strip_passed = true
		# A strip window ahead owns the jump decision even when
		# the strip sits a floor below the hero's current lip
		# (D02S4V1: the gap trigger fired jump 3 from a one-frame
		# edge-lip landing, 29 px before the window opened).
		# When the window has not opened yet and the hero can
		# drop onto solid ground below, DROP instead of jumping.
		var strip_ahead_unopened: bool = false
		if not strip_jump:
			var nx: Dictionary = _next_strip_ahead(level, feet, dir)
			if bool(nx.get("ok", false)):
				var nlo: float = float(nx["lo"])
				var nhi: float = float(nx["hi"])
				if feet.x < nlo or feet.x > nhi:
					if _drop_landing_exists(level, feet, dir):
						strip_ahead_unopened = true
		# A blocked column refuses the jump too (Round 4, task 2):
		# when the governing window is a column with no takeoff,
		# the crude probe jump would only die on the column -- the
		# planner refuses rather than jumping. Same _active_window
		# the planner uses, so the refusal is consistent.
		var column_blocked: bool = false
		var geo0: Dictionary = _plan_geometry(level, feet, dir)
		if bool(geo0.get("ok", false)):
			var aw0: Dictionary = _active_window(level, feet, dir,
					geo0["lethal"], geo0["solids"], geo0["timed"],
					_elapsed, _plan_trajectory())
			if str(aw0.get("kind", "")) == "column" \
					and not bool(aw0.get("ok", false)) \
					and str(aw0.get("blocked_by", "")) != "":
				column_blocked = true
		if strip_hold and not gap_ahead and not mount and not blocked:
			jump = false
		elif (hazard_ahead and not strip_passed \
				and not column_blocked) \
				or mount or blocked or strip_jump:
			jump = true
		elif gap_ahead:
			# Drop, don't jump: when solid ground continues
			# immediately below ahead (a step-down, D17S2V2's
			# 480->520 drop under the 800 ceiling strip), running
			# off the edge and falling is the play -- jumping
			# rises into the ceiling strip. A real pit (no drop
			# landing) still jumps.
			if strip_ahead_unopened \
					or _drop_landing_exists(level, feet, dir):
				jump = false
			else:
				jump = true
	if blocked:
		_blocked_frames = 0
	# In-flight braking for a planned shortened jump: release the stick
	# once past the brake point so the flight lands earlier in the gap.
	# Round 4 dir<0 fix: the old `feet.x >= brake_x` test is true
	# from the jump frame when moving left (feet.x only decreases),
	# so every braked leftward flight stopped instantly.
	if not on_floor and _flight_active and _flight_brake_x >= 0.0 \
			and ((_last_dir > 0.0 and feet.x >= _flight_brake_x) \
			or (_last_dir < 0.0 and feet.x <= _flight_brake_x)):
		dir = 0.0
	# Lane P: step-back plan — walk back to the takeoff (behind
	# the stance) instead of toward the door. Only on the floor
	# and only while the plan holds (jump stays false here; the
	# jump fires from _plan_reached at the takeoff).
	if _plan_active and _plan_step_back and on_floor \
			and not _plan_reached(feet, dir):
		dir = 1.0 if _plan_x > feet.x else -1.0
	return {"dir": dir, "jump": jump, "waiting": false}


# ---------------------------------------------------------------------------
# Attempts / levels
# ---------------------------------------------------------------------------

func _trap_period(level: Dictionary) -> float:
	var best: float = 2.0
	for p in level["platforms"]:
		if p.has("period"):
			best = maxf(best, float(p["period"]))
	for h in level["hazards"]:
		if h.has("period"):
			best = maxf(best, float(h["period"]))
		if h.has("swing"):
			best = maxf(best, float(h["swing"]["period"]))
	return best


func _reset_attempt_state(wait_offset: float) -> void:
	_elapsed = 0.0
	_trig_times = {}
	_collapse_trig = {}
	# Fix cycle 2 (F3): forget recorded mover trigger times and reset
	# harness mover nodes, so a retry re-arms the triggered step at
	# rest exactly like the real platform_node.gd reset_state().
	_mover_trig = {}
	for _node in _mover_nodes.values():
		var _m := _node as MovingPlatform
		if _m != null:
			_m.triggered = false
			_m.move_t = 0.0
			_m.move_done = false
			_m.elapsed = 0.0
			_m.position = _m.rest
	_block_wait = 0.0
	_blocked_frames = 0
	_best_dist = 1e9
	_noprogress = 0
	_noprogress_win_dist = 1e9
	_noprogress_win_step = 0
	_wait_remaining = wait_offset
	_has_moved_away = false
	_deaths_seen = -1
	# Door 7: spring driver state (route is rebuilt per level in
	# _play_level; the waypoint index restarts every attempt).
	_spring_wp = 0
	_spring_wp_since = 0.0
	_spring_launched = false
	_spring_ride_launched = false
	_spring_launch_pad = -1
	_spring_launch_pending = {}
	_spring_rack_target = 0.0
	_spring_rack_offset = 0.0
	_spring_rack_ever_contacted = false
	_spring_rack_return_pending = false
	_spring_rack_return_at = -1.0
	_spring_rack_passed = {}
	_spring_floor_prev = null
	_spring_air_prev = false
	# Door 8: warp driver state (route is rebuilt per level in
	# _play_level; the waypoint index restarts every attempt).
	_warp_wp = 0
	_warp_wp_since = 0.0
	_warp_was_teleporting = false
	# Door 9: scale driver state (per-level state machine; the
	# state restarts every attempt).
	_scale_state = 0
	_scale_state_since = 0.0
	_scale_jump_t = -1.0
	# Door 10: door driver state (per-level state machine; the
	# state restarts every attempt, and the L046 cycle count with
	# it -- a death restarts the runtime's attempt counter too, so
	# the two stay in sync).
	_door_state = 0
	_door_state_since = 0.0
	_door_cycles = 0
	# Door 11: saw driver state (per-level state machine; the
	# state restarts every attempt -- a death restarts the
	# runtime's saw state machines too, so the two stay in sync).
	_saw_state = 0
	_saw_state_since = 0.0
	# Door 12: flap driver state (the waypoint index restarts
	# every attempt).
	_flap_wp = 0
	_flap_last_tap = -1.0
	# Door 13: gravity driver state (the waypoint index restarts
	# every attempt).
	_grav_wp = 0
	_grav_last_tap = -1.0
	# Door 14: movement driver state (the waypoint index restarts
	# every attempt).
	_d14_wp = 0
	_d14_last_tap = -1.0
	# Door 15: wraparound driver state (the waypoint index restarts
	# every attempt).
	_d15_wp = 0
	_d15_wp_armed = false
	_d15_wp_airborne = false
	_d15_seen_settled = false
	_d15_last_tap = -1.0
	# Door 16: Palace Final driver state (the waypoint index and
	# the L077/L078/L079 phase machines restart every attempt).
	_d16_wp = 0
	_d16_wp_armed = false
	_d16_wp_airborne = false
	_d16_seen_settled = false
	_d16_last_tap = -1.0
	_d16_phase = 0
	_d16_tp_count = 0
	_d16_tp_prev = false
	_d16_wait_since = -1.0
	# Door 17: Ball Mission driver state (the phase / departure /
	# target restart every attempt).
	_d17_phase = 0
	_d17_last_tap = -1.0
	# Door 18: Crates Mission driver state (the phase machine
	# restarts every attempt).
	_d18_phase = 0
	_d18_last_tap = -1.0
	_d18_air_dir = 0.0
	_d18_returned = false
	# Door 19: Push B Mission driver state restarts every attempt.
	_d19_last_tap = -1.0
	_d19_air_dir = 0.0
	# Door 20: Levers Mission driver state restarts every attempt.
	_d20_last_tap = -1.0
	_d20_air_dir = 0.0
	_d20_b2_board_ang = -999.0
	# Door 21: Soko Mission driver state restarts every attempt.
	_d21_last_tap = -1.0
	_d21_air_dir = 0.0
	_d21_phase = 0
	_d21_l101_target = Rect2()
	_d21_l102_star_done = false
	_d22_last_tap = -1.0
	_d22_air_dir = 0.0
	_d22_phase = 0
	_d22_l107_link = -1
	_d22_l108_dodge_cx = -1.0
	_d22_l108_dodge_dir = 0.0
	_d22_l109_dodge_cx = -1.0
	_d22_l109_dodge_dir = 0.0
	_d23_last_tap = -1.0
	_d23_air_dir = 0.0
	_d23_l111_turned = false
	_d23_l113_flipped = false
	_d23_phase = 0
	_d23_prev_feet = Vector2.ZERO
	_d23_prev_vy = 0.0
	_d23_l115_launch_y = 580.0
	_d23_l115_target = {}
	_d23_l112_dropped = false
	_d24_hold_left = 0
	_d24_charging = false
	_d24_launched = false
	_d24_phase = 0
	_d24_exit_dir = 1.0
	_d24_last_row_y = 144.0
	_d25_last_tap = -1.0
	_d25_phase = 0
	_d26_last_tap = -1.0
	_d26_phase = 0
	_d26_prev_feet = Vector2.ZERO
	_d26_prev_cx = -1.0
	_d26_wait_t = -1.0
	_d26_star_jumped = false
	_d27_last_tap = -1.0
	_d27_phase = 0
	_d27_stage = 0
	_d28_phase = 0
	_d28_prev_cy = -999.0
	_d29_phase = 0
	_d29_t = 0.0
	_d30_phase = 0
	_d30_wp = 0
	_d30_prev_cy = -999.0
	_d30_jump_latched = false
	_d30_jump_cx = -1.0
	_d30_last_tap = -9.0
	_d31_wp = 0
	_d31_last_tap = -9.0
	_d32_wp = 0
	_d32_last_tap = -9.0
	_d32_air = false
	_d32_prev_nx = -9999.0
	_d32_wrapped = false
	_d28_last_state = ""
	_d28_state_t0 = 0.0
	_d25_charging = false
	_d25_hold_left = 0
	_d25_launched = false
	_d25_air_target = {}
	_d25_air_target = {}
	_d25_air_target = {}
	_d17_dep_t = -1.0
	_d17_target = 0
	_d17_prev_cy = -1.0
	_d17_star_jumped = false
	_d17_b5_board_t = -1.0
	_saw_e1_prev_x = -1.0
	# Door 9 D9-32: first-trigger latch per scale record resets
	# every attempt (a fresh attempt may use every pad again).
	_scale_used = {}
	# Door 9 D9-26: the L043 sliding panel snaps back to
	# EXTENDED on respawn (mirrors platform_node.gd reset_state).
	if _scale_panel != null and is_instance_valid(_scale_panel):
		_scale_panel.reset_panel()
	# Fix round (Lane A): the L037 drop latch, the L039 stepper
	# touch count / stand-and-drop, and the live-solid map (the
	# map itself is rebuilt by _collect_live_solids per attempt,
	# before this reset, so it is not cleared here).
	_warp_drop_dir = 0.0
	_warp_drop_key = []
	_warp_step_touches = 0
	_warp_stand_drop = false
	for _sn in _spring_nodes.values():
		var _sp: SpringPlatform = _sn as SpringPlatform
		if _sp != null:
			_sp.appeared = not _sp.spring_hidden
			_sp.boarded = false
			_sp.slid_trigger = false
			_sp.ferry_at_far = false
			_sp.rack_offset = 0.0
			_sp.ferry_state = 0
			_sp.at_far = false
			_sp.glider_state = 0
			_sp.piston_ext = 0.0
			_sp.impulsed = false
			_sp.position = _sp.rest
	_plan_active = false
	_plan_step_back = false
	_plan_brake_x = -1.0
	_plan_next_check_x = -1e9
	_plan_prev_on_floor = false
	_flight_active = false
	_flight_brake_x = -1.0
	_plan_t_dep = -1.0
	_plan_timed_kind = ""
	_plan_board = false
	_plan_t_exit = -1.0
	_plan_dep_x = 0.0
	_plan_takeoff_time = -1.0
	_plan_saw = {}
	_saw_solve_depth = 0
	_saw_last_solve_x = -1e9
	_saw_last_solve_key = ""
	_plan_blocked_by = ""
	_plan_marginal = false
	_last_blocked_by = ""
	_ride_since = -1.0
	_ride_best = -1e9
	_ride_best_t = -1.0


# Door 9: harness-only scale poll, mirroring level_runtime.gd's
# _check_scale_triggers (overlap poll + jump-triggered pocket
# zones, D9-21) and the L044 bar walking-shrink (D9-28b). Game
# mode: the real runtime owns the scale triggers; the autopilot
# only reads the hero's size. Called from _play_attempt after
# _update_springs, before _decide, so the driver sees the updated
# scale state. The poll applies the record to the HarnessPlayer;
# the growth/shrink itself runs in the player's next physics
# frame (_scale_step), exactly like the real runtime.
func _check_scale_triggers(level: Dictionary) -> void:
	if _drive_kind != "harness":
		return
	if _player == null or not is_instance_valid(_player):
		return
	var hp: HarnessPlayer = _player as HarnessPlayer
	if hp == null:
		return
	var prect: Rect2 = _player_rect()
	var jumped: bool = hp.jump_started_this_frame
	for _ri in range(_scale_records.size()):
		var d: Dictionary = _scale_records[_ri]
		# D9-32: a scale record latches on its FIRST trigger
		# per attempt (B att14: no re-growth on the return
		# walk over the right pad). Re-overlap never re-triggers.
		if _scale_used.has(_ri):
			continue
		if str(d.get("trigger", "")) == "jump_in_pocket":
			var pocket: Array = d.get("pocket", [])
			if jumped and pocket.size() == 4:
				var pr := Rect2(float(pocket[0]), float(pocket[1]),
						float(pocket[2]), float(pocket[3]))
				if pr.has_point(_player.global_position):
					_scale_used[_ri] = true
					hp.apply_scale_dict(d)
		else:
			var sr := Rect2(float(d["x"]), float(d["y"]),
					float(d["w"]), float(d["h"]))
			if prect.intersects(sr):
				_scale_used[_ri] = true
				hp.apply_scale_dict(d)
	hp.jump_started_this_frame = false
	# Door 9 D9-28b/D9-31: walking-shrink mirrors (L044 corridor
	# bar [4,340,618,48] and L043 door ledge [1056,150,220,46]
	# (rev. 6, R3-1: was [1056,152,220,42]),
	# BOTH centre-over -- D9-28b revised 29 Nov 2026: att1's
	# shrink starts at centre 492 with the 584 px body
	# overhanging the bar's right end by 162 px, and fully-over
	# is unreachable, the left wall stopping him at centre 340).
	# The wide (not tall) hero shrinks while walking the rect.
	if hp.scale_is_enlarged() and hp.scale_mode == "stretch_horizontal":
		var feet: Vector2 = _feet_pos()
		if absf(feet.y - 340.0) <= 6.0 \
				and feet.x >= 4.0 and feet.x <= 622.0:
			hp.start_scale_shrink()
		elif absf(feet.y - 150.0) <= 6.0 \
				and feet.x >= 1056.0 and feet.x <= 1276.0:
			hp.start_scale_shrink()


func _play_attempt(level: Dictionary, steps_cap: int) -> Dictionary:
	# Door 5 D7-D2: per-level super-launch config for the planner
	# (L024 only; empty = frozen jump). Set once per attempt so the
	# planner's trajectory matches the level's real physics.
	_launch_cfg = {}
	if level.has("jump_velocity") and level.has("launch_rise"):
		_launch_cfg = {"jump_velocity": float(level["jump_velocity"]),
			"launch_rise": float(level["launch_rise"])}
	var steps: int = 0
	_prev_feet_x = _feet_pos().x
	while steps < steps_cap:
		await physics_frame
		steps += 1
		_elapsed += 1.0 / 60.0
		_update_triggers(level)
		_update_springs(level)
		_check_scale_triggers(level)
		_spring_launch_pending = {}
		_update_falling_flags()
		if _check_died(level):
			print("AUTOPILOT_DIED id=%s feet=(%.1f,%.1f) elapsed=%.4f steps=%d" % [
					str(level.get("id", "?")), _feet_pos().x,
					_feet_pos().y, _elapsed, steps])
			return {"outcome": "died", "steps": steps,
					"marginal": _plan_marginal,
					"blocked_by": _plan_blocked_by}
		if _check_won(level):
			return {"outcome": "door", "steps": steps,
					"marginal": _plan_marginal,
					"blocked_by": _plan_blocked_by}
		var feet: Vector2 = _feet_pos()
		var door: Dictionary = level["door"]
		# Door 12 D12: on door_motion levels the goal is the LIVE
		# door, not the home door -- the no-progress metric must
		# track it, or a level whose door flees away from home
		# (L059's return leg, ~7 s flying away from home cx 1223
		# toward the live door at cx 73) accrues nearly the whole
		# 8 s no-progress budget while making real progress. The
		# live cx/cy come from the runtime's public vars (game
		# mode); harness mode has no runtime, so the home door
		# stands there. Gated on door_motion so the other 207
		# levels are untouched.
		var goal_cx: float = float(door["x"])
		var goal_by: float = float(door["y"])
		if level.has("door_motion"):
			var live_d: Dictionary = _door_live()
			if not live_d.is_empty():
				goal_cx = float(live_d.get("cx", goal_cx))
				goal_by = float(live_d.get("cy", goal_by))
		var dist: float = absf(goal_cx - feet.x) \
				+ absf(goal_by - feet.y) * 0.5
		if _wait_remaining > 0.0:
			_wait_remaining -= 1.0 / 60.0
			_set_drive(0.0, false)
			continue
		var decision: Dictionary = _decide(level)
		if not _spring_route.is_empty() and steps % 60 == 0:
			print("SPRING_TRACE id=%s t=%.2f feet=(%.1f,%.1f) wp=%d/%d launched=%s ride=%s floor_spring=%s dec=%s" % [
					str(level.get("id", "?")), _elapsed, feet.x, feet.y,
					_spring_wp, _spring_route.size(), str(_spring_launched),
					str(_spring_ride_launched),
					str(_spring_floor_prev != null), str(decision)])
		if not _warp_route.is_empty() and steps % 60 == 0:
			print("WARP_TRACE id=%s t=%.2f feet=(%.1f,%.1f) wp=%d/%d tp=%s dec=%s" % [
					str(level.get("id", "?")), _elapsed, feet.x, feet.y,
					_warp_wp, _warp_route.size(), str(_warp_runtime_teleporting()),
					str(decision)])
		if str(level.get("id", "")) in ["L121", "L122", "L123", "L124", "L125"] and steps % 30 == 0:
			print("D25_TRACE id=%s t=%.2f feet=(%.1f,%.1f) ph=%d floor=%s vy=%.0f dec=%s" % [
					str(level.get("id", "")), _elapsed, feet.x, feet.y,
					_d25_phase, str(_on_floor()), _vy(), str(decision)])
		if str(level.get("id", "")) in ["L061", "L062", "L063", "L064", "L065"] and steps % 60 == 0:
			print("GRAV_TRACE id=%s t=%.2f feet=(%.1f,%.1f) wp=%d flipped=%s floor=%s vy=%.0f dec=%s" % [
					str(level.get("id", "?")), _elapsed, feet.x, feet.y,
					_grav_wp, str(_grav_flipped()), str(_on_floor()),
					_vy(), str(decision)])
		if str(level.get("id", "")) in ["L066", "L067", "L068", "L069", "L070"] and steps % 30 == 0:
			var _pvx: float = 0.0
			if _player != null and is_instance_valid(_player):
				_pvx = float(_player.get("velocity").x) if _player.get("velocity") != null else 0.0
			print("D14_TRACE id=%s t=%.2f feet=(%.1f,%.1f) wp=%d/%d floor=%s vy=%.0f vx=%.0f dec=%s" % [
					str(level.get("id", "?")), _elapsed, feet.x, feet.y,
					_d14_wp, _d14_route(str(level.get("id", ""))).get("wps", []).size(),
					str(_on_floor()), _vy(), _pvx, str(decision)])
		if str(level.get("id", "")) in ["L071", "L072", "L073", "L074", "L075"] and steps % 30 == 0:
			var _pvx15: float = 0.0
			if _player != null and is_instance_valid(_player):
				_pvx15 = float(_player.get("velocity").x) if _player.get("velocity") != null else 0.0
			print("D15_TRACE id=%s t=%.2f feet=(%.1f,%.1f) wp=%d/%d floor=%s vy=%.0f vx=%.0f dec=%s" % [
					str(level.get("id", "?")), _elapsed, feet.x, feet.y,
					_d15_wp, _d15_route(str(level.get("id", ""))).get("wps", []).size(),
					str(_on_floor()), _vy(), _pvx15, str(decision)])
		if str(level.get("id", "")) in ["L076", "L077", "L078", "L079", "L080"] and steps % 30 == 0:
			var _pvx16: float = 0.0
			if _player != null and is_instance_valid(_player):
				_pvx16 = float(_player.get("velocity").x) if _player.get("velocity") != null else 0.0
			var _dcx16: float = -1.0
			var _sidx16: int = -1
			if _door_runtime != null and is_instance_valid(_door_runtime):
				_dcx16 = float(_door_runtime.get("door_cx"))
				_sidx16 = int(_door_runtime.get("_d16_slide_idx"))
			print("D16_TRACE id=%s t=%.2f feet=(%.1f,%.1f) wp=%d/%d ph=%d tp=%d door_cx=%.0f sidx=%d floor=%s vy=%.0f vx=%.0f dec=%s" % [
					str(level.get("id", "?")), _elapsed, feet.x, feet.y,
					_d16_wp, _d16_route(str(level.get("id", ""))).get("wps", []).size(),
					_d16_phase, _d16_tp_count, _dcx16, _sidx16,
					str(_on_floor()), _vy(), _pvx16, str(decision)])
		if not bool(decision.get("waiting", false)):
			if dist < _best_dist - 4.0:
				_best_dist = dist
				_noprogress = 0
			else:
				_noprogress += 1
				if _noprogress > NO_PROGRESS_LIMIT:
					return {"outcome": "no-progress", "steps": steps,
							"marginal": _plan_marginal,
							"blocked_by": _plan_blocked_by}
			# Door 12 D12: closing-window reset -- "no progress"
			# means "not closing on the goal", not "not beating
			# your record". A weave route (B/C/E fly away from the
			# door first, then back) never beats its initial best
			# distance until the final leg, so the record-low rule
			# alone fails it at 480 steps while it is flying a
			# good route (fix cycle 1: L057/L058/L060 all died
			# exactly at 482 steps). If the distance closed by
			# >= 4 px over the last 30 frames, the hero is
			# progressing. A stuck hero (distance static or
			# growing) still fails at 480 steps.
			if steps - _noprogress_win_step >= 30:
				if dist < _noprogress_win_dist - 4.0:
					_noprogress = 0
				_noprogress_win_dist = dist
				_noprogress_win_step = steps
		var drive_dir: float = float(decision["dir"])
		# Door 5 D7-D1: reversed controls -- the planner plans in
		# intended-motion space (toward the door); negate the planned
		# direction before _set_drive so the player's input-level
		# inversion flips it back to the intended motion. Covers both
		# actions and props drives with this one change. Game mode
		# only: in harness mode the autopilot drives HarnessPlayer.
		# input_dir directly (a different class with no inversion),
		# so the flip must NOT be applied there -- harness-mode D05
		# runs do not exercise the inversion.
		if _drive_kind != "harness" and bool(level.get("controls_inverted", false)):
			drive_dir = -drive_dir
		_set_drive(drive_dir, bool(decision["jump"]))
	return {"outcome": "timeout", "steps": steps,
			"marginal": _plan_marginal,
			"blocked_by": _plan_blocked_by}


# Door 30 D30 (15 Dec 2026): Escape drivers L146-L150.
# Mirror-aware: logic runs in NORMAL coordinates (nx = 1280-cx
# in nightmare, output dir flipped); runtime publishes
# d30_is_nm / d30_pub. Jump is a grounded tap except L149
# jetpack thrust (held) and L148's single LATCHED edge jump
# (Skeptic recheck3 MED: unlatched re-jumps on the right bar;
# latched jump cx + landing overlap reported by crossing probe).
var _d30_phase := 0
var _d30_wp := 0
var _d30_prev_cy := -999.0
var _d30_jump_latched := false
var _d30_jump_cx := -1.0
var _d30_dbg_n := 0
var _d30_last_tap := -9.0


func _d30_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d30_nm() -> bool:
	return bool(_d30_rt("d30_is_nm", false))


func _d30_pub() -> Dictionary:
	var p: Variant = _d30_rt("d30_pub", {})
	return p if p is Dictionary else {}


func _d30_out(ndir: float, jump: bool, waiting := false,
		pulse := true) -> Dictionary:
	# Pulse grounded jump taps (Input-edge retry in crossing
	# probe; jetpack thrust passes pulse=false).
	if jump and pulse:
		if _elapsed >= _d30_last_tap and _elapsed - _d30_last_tap < 0.06:
			jump = false
		else:
			_d30_last_tap = _elapsed
	return {"dir": -ndir if _d30_nm() else ndir,
		"jump": jump, "waiting": waiting}


func _d30_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L146", "L147", "L148", "L149", "L150"]:
		return {}
	var nx := 1280.0 - feet.x if _d30_nm() else feet.x
	if OS.get_environment("D30_DEBUG") != "":
		_d30_dbg_n += 1
		if _d30_dbg_n % 20 == 0:
			print("D30DBG ", lid, " nx=%.1f fy=%.1f ph=%d wp=%d floor=%s pub=%s"
				% [nx, feet.y, _d30_phase, _d30_wp, str(on_floor),
					str(_d30_pub())])
	match lid:
		"L146":
			return _d30_l146(nx, feet.y, on_floor)
		"L147":
			return _d30_l147(nx, feet.y, on_floor)
		"L148":
			return _d30_l148(nx, feet.y, on_floor)
		"L149":
			return _d30_l149(nx, feet.y, on_floor)
		"L150":
			return _d30_l150(nx, feet.y, on_floor)
	return {}


func _d30_block_nx() -> float:
	# Push-block left edge in NORMAL coordinates.
	var b: Variant = _d30_pub().get("block", Rect2(142, 482, 62, 48))
	if b is Rect2:
		var r: Rect2 = b
		return 1280.0 - r.end.x if _d30_nm() else r.position.x
	return 142.0


func _d30_l146(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Drop left of block, push to bump stop (468), jump block,
	# settle, jump floating block (star), drop past bump, run,
	# jump bottom rung, climb 48-steps, walk left on top segment
	# (arm fill), drop (slide), wait fill, run under wall, door.
	match _d30_phase:
		0:
			if on_floor and fy > 520.0 and nx < 150.0:
				_d30_phase = 1
			return _d30_out(-1.0, false)
		1:
			if _d30_block_nx() >= 466.0 and on_floor and fy > 520.0:
				_d30_phase = 2
			return _d30_out(1.0, false)
		2:
			if on_floor and fy > 520.0 and nx >= 430.0:
				_d30_phase = 3
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		3:
			if on_floor and absf(fy - 482.0) < 3.0:
				_d30_phase = 4
			return _d30_out(1.0, false)
		4:
			# Settle left on block top, then jump floating block.
			if on_floor and absf(fy - 482.0) < 3.0 and nx <= 488.0:
				_d30_phase = 5
				return _d30_out(1.0, true)
			if on_floor and fy > 520.0:
				_d30_phase = 2
			return _d30_out(-1.0, false)
		5:
			if on_floor and absf(fy - 434.0) < 3.0:
				_d30_phase = 6
			return _d30_out(1.0, false)
		6:
			if on_floor and fy > 520.0 and nx > 580.0:
				_d30_phase = 7
			return _d30_out(1.0, false)
		7:
			if on_floor and fy > 520.0 and nx >= 968.0:
				_d30_phase = 8
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		8:
			# Climb: straight jump on each rung top; top segment
			# fy192 hands to phase 9. Fall to floor retries.
			if on_floor and absf(fy - 192.0) < 3.0:
				_d30_phase = 9
				return _d30_out(-1.0, false)
			if on_floor and fy > 520.0:
				_d30_phase = 7
				return _d30_out(1.0, false)
			if on_floor and fy < 500.0:
				return _d30_out(0.0, true)
			return _d30_out(0.0, false)
		9:
			# Arm fill on top segment, walk left off, drop.
			if on_floor and fy > 520.0:
				_d30_phase = 10
				return _d30_out(1.0, false)
			if not bool(_d30_pub().get("fill_armed", false)) \
					and nx <= 960.0:
				return _d30_out(0.0, false, true)
			return _d30_out(-1.0, false)
		_:
			if not bool(_d30_pub().get("fill_done", false)) \
					and nx >= 1020.0:
				return _d30_out(0.0, false, true)
			return _d30_out(1.0, false)


func _d30_ball_safe(idx: int) -> bool:
	# Safe to enter ball idx zone: ball rising (u<0.5) and cy
	# already below 435, or near apex. Offsets symmetric under
	# mirror; period from pub mode (1.3 nightmare / 2.0 normal).
	var offsets := [0.5, 0.0, 0.5, 0.0, 0.5]
	var period := 1.3 if _d30_nm() else 2.0
	var ac := float(_d30_pub().get("ac", 0.0))
	var u := fposmod(ac / period + float(offsets[idx]), 1.0)
	return u >= 0.22 and u <= 0.58


func _d30_l147(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Timed ball/gap/bump crossings; wait at checkpoints until
	# the next ball is rising, jump bump1/gap1 (star)/bump2/gap2.
	match _d30_phase:
		0:
			if not _d30_ball_safe(0) and nx < 150.0:
				if nx > 105.0:
					return _d30_out(-1.0, false)
				return _d30_out(0.0, false, true)
			if on_floor and nx >= 124.0:
				_d30_phase = 1
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		1:
			if on_floor and fy > 520.0 and nx >= 275.0:
				_d30_phase = 2
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		2:
			if on_floor and nx < 450.0 and not _d30_ball_safe(1):
				if nx > 365.0 and on_floor:
					return _d30_out(-1.0, false)
				return _d30_out(0.0, false, true)
			if nx > 520.0:
				_d30_phase = 3
			return _d30_out(1.0, false)
		3:
			if on_floor and nx >= 576.0 and nx < 654.0 and not _d30_ball_safe(2):
				if nx > 585.0 and on_floor:
					return _d30_out(-1.0, false)
				return _d30_out(0.0, false, true)
			if nx > 724.0:
				_d30_phase = 4
			return _d30_out(1.0, false)
		4:
			if on_floor and nx >= 770.0 and nx < 790.0 and not _d30_ball_safe(3):
				if nx > 778.0 and on_floor:
					return _d30_out(-1.0, false)
				return _d30_out(0.0, false, true)
			if on_floor and fy > 520.0 and nx >= 790.0:
				_d30_phase = 5
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		5:
			if on_floor and nx >= 920.0 and nx < 947.0 and not _d30_ball_safe(4):
				if nx > 928.0 and on_floor:
					return _d30_out(-1.0, false)
				return _d30_out(0.0, false, true)
			if on_floor and fy > 520.0 and nx >= 947.0:
				_d30_phase = 6
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		_:
			return _d30_out(1.0, false)


func _d30_l148(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Fall-juke (spec rev2.1/2.2 + Skeptic MED): steer right
	# 0.35 s, left 0.25 s, sprint right, ONE latched edge jump
	# at nx>=1090, grounded sprint to door. No re-jump.
	var ac := float(_d30_pub().get("ac", 0.0))
	if ac < 0.35:
		return _d30_out(1.0, false)
	if ac < 0.60:
		return _d30_out(-1.0, false)
	if not _d30_jump_latched and on_floor and nx >= 1090.0:
		_d30_jump_latched = true
		_d30_jump_cx = nx
		if OS.get_environment("D30_DEBUG") != "":
			print("D30DBG L148 latched jump nx=%.1f ac=%.3f" % [nx, ac])
		return _d30_out(1.0, true)
	return _d30_out(1.0, false)


func _d30_fly(nx: float, fy: float, tx: float, ty: float, on_floor := false) -> Dictionary:
	# Jetpack PD in normal coordinates (target centre ty).
	var cy := fy - 19.5
	var vy := 0.0
	if _d30_prev_cy > -900.0:
		vy = (cy - _d30_prev_cy) * 60.0
	_d30_prev_cy = cy
	var ndir := 0.0
	if tx - nx > 3.0:
		ndir = 1.0
	elif nx - tx > 3.0:
		ndir = -1.0
	var desired_vy := clampf((ty - cy) * 4.0, -320.0, 270.0)
	# Grounded on a ledge with target below: thrust to unstick
	# (jetpack grounded hold lifts, no jump impulse).
	var thrust := vy > desired_vy + 10.0 or (on_floor and ty > cy + 20.0)
	return _d30_out(ndir, thrust, false, false)


func _d30_l149(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Jetpack snake over all 52 dots + star, then alcove slot
	# (979,355)->(979,435) over pillar, door (1064,462).
	var route := [
		[120, 120], [200, 120],
		[248, 168], [296, 168], [344, 168], [392, 168], [440, 168],
		[536, 168], [584, 168], [632, 168], [680, 168], [728, 168],
		[776, 120], [776, 360], [824, 312],
		[776, 408], [728, 408], [680, 408], [632, 408],
		[632, 456], [584, 456], [536, 456], [488, 456], [440, 456],
		[392, 456], [344, 456], [296, 456], [248, 456],
		[200, 408], [248, 408], [296, 408], [344, 408],
		[344, 504], [392, 504], [440, 504], [488, 504], [536, 504],
		[584, 504], [632, 504], [680, 456], [728, 456],
		[680, 216], [632, 216], [584, 216], [584, 264], [632, 264],
		[392, 264], [344, 264], [344, 216], [392, 216], [296, 216],
		[200, 360], [152, 312],
		[600, 360], [900, 400], [979, 355], [979, 435], [1064, 462],
	]
	if _d30_wp >= route.size():
		# Missed dots: re-run the snake (collected pass through).
		if int(_d30_pub().get("dots", 0)) < 51:
			_d30_wp = 0
		else:
			return _d30_fly(nx, fy, 1064.0, 462.0, on_floor)
	var t: Array = route[_d30_wp]
	var tx := float(t[0])
	var ty := float(t[1])
	if absf(nx - tx) <= 16.0 and absf((fy - 19.5) - ty) <= 24.0:
		_d30_wp += 1
		if _d30_wp < route.size():
			t = route[_d30_wp]
			tx = float(t[0])
			ty = float(t[1])
	return _d30_fly(nx, fy, tx, ty, on_floor)


func _d30_l150(nx: float, fy: float, on_floor: bool) -> Dictionary:
	# Five phases in order; wait out transitions. P2 (fix
	# cycle 2, H1): corridor bottom 482->434 at x424, then
	# 434->386 at x806 (two official 48 px steps, no ledge).
	# P3 ladder climb. P4/P5 band stairs: jump toward the
	# next support surface.
	var pub := _d30_pub()
	if bool(pub.get("transitioning", false)):
		_d30_wp = 0
		return _d30_out(0.0, false, true)
	var phase := int(pub.get("phase", 1))
	match phase:
		1:
			return _d30_out(1.0, false)
		2:
			if on_floor and fy > 470.0 and nx >= 380.0:
				return _d30_out(1.0, true)
			if on_floor and absf(fy - 434.0) < 3.0 and nx >= 762.0:
				return _d30_out(1.0, true)
			return _d30_out(1.0, false)
		3:
			if on_floor and fy > 470.0 and nx >= 738.0 and nx < 810.0:
				return _d30_out(1.0, true)
			if on_floor and fy < 470.0 and fy > 250.0 \
					and nx > 740.0 and nx < 830.0:
				return _d30_out(0.0, true)
			return _d30_out(1.0, false)
		4:
			if not on_floor and _d30_wp != 0:
				return _d30_out(float(_d30_wp), false)
			# [feet, trigger_nx, dir] jump table toward support.
			var table := [
				[482.0, 848.0, 1.0], [434.0, 902.0, -1.0],
				[386.0, 758.0, -1.0], [338.0, 708.0, 1.0],
				[288.0, 802.0, 1.0], [240.0, 908.0, 1.0],
				[192.0, 1002.0, 1.0],
			]
			for row in table:
				if on_floor and absf(fy - float(row[0])) < 3.0:
					var trig := float(row[1])
					var d := float(row[2])
					if (d > 0.0 and nx >= trig) \
							or (d < 0.0 and nx <= trig):
						_d30_wp = int(d)
						return _d30_out(d, true)
					return _d30_out(d, false)
			return _d30_out(1.0, false)
		_:
			if not on_floor:
				return _d30_out(1.0, false)
			var table5 := [
				[482.0, 228.0], [434.0, 372.0], [386.0, 518.0],
				[338.0, 662.0], [290.0, 802.0], [242.0, 960.0],
			]
			for row in table5:
				if on_floor and absf(fy - float(row[0])) < 3.0:
					if nx >= float(row[1]):
						return _d30_out(1.0, true)
					return _d30_out(1.0, false)
			return _d30_out(1.0, false)


# Door 31 D31 (15 Dec 2026): Startup drivers L151-L155.
# Mirror-aware: logic runs in NORMAL coordinates (nx = 1280-cx
# in nightmare, output dir flipped); runtime publishes
# d31_is_nm / d31_pub. Route: run right, grounded jump taps at
# pinned takeoffs (gap/chunk/spikes/popup-fast/block-top/mound/
# slot), carrier springs launch on contact, air-steer to
# pillar pad / final mass targets during spring flights.
var _d31_wp := 0
var _d31_last_tap := -9.0
var _d31_dbg_n := 0


func _d31_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d31_nm() -> bool:
	return bool(_d31_rt("d31_is_nm", false))


func _d31_pub() -> Dictionary:
	var p: Variant = _d31_rt("d31_pub", {})
	return p if p is Dictionary else {}


func _d31_out(ndir: float, jump: bool, waiting := false) -> Dictionary:
	if jump:
		if _elapsed >= _d31_last_tap and _elapsed - _d31_last_tap < 0.06:
			jump = false
		else:
			_d31_last_tap = _elapsed
	return {"dir": -ndir if _d31_nm() else ndir,
		"jump": jump, "waiting": waiting}


func _d31_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L151", "L152", "L153", "L154", "L155"]:
		return {}
	var nx := 1280.0 - feet.x if _d31_nm() else feet.x
	if OS.get_environment("D31_DEBUG") != "":
		_d31_dbg_n += 1
		if _d31_dbg_n % 20 == 0:
			print("D31DBG ", lid, " nx=%.1f fy=%.1f wp=%d floor=%s pub=%s"
				% [nx, feet.y, _d31_wp, str(on_floor),
					str(_d31_pub())])
	# Pinned takeoffs [cx, feet_y] in route order.
	var jumps: Array = []
	var air_target := -1.0
	match lid:
		"L151":
			jumps = [[310.0, 530.0], [460.0, 530.0],
				[785.0, 530.0], [980.0, 530.0]]
		"L152":
			jumps = [[315.0, 530.0], [405.0, 530.0],
				[625.0, 530.0]]
		"L153":
			jumps = [[380.0, 530.0], [455.0, 480.0]]
			air_target = 1077.0 if int(_d31_pub().get("launches", 0)) <= 1 else 1200.0
		"L154":
			jumps = [[155.0, 530.0], [235.0, 480.0]]
			air_target = 850.0 if int(_d31_pub().get("launches", 0)) <= 1 else 1010.0
		"L155":
			jumps = [[820.0, 530.0], [1060.0, 530.0]]
			air_target = 296.0 if int(_d31_pub().get("launches", 0)) <= 1 else 480.0
	while _d31_wp < jumps.size() \
			and nx > float(jumps[_d31_wp][0]) + 24.0:
		_d31_wp += 1
	if on_floor and _d31_wp < jumps.size():
		var tk: Array = jumps[_d31_wp]
		if nx >= float(tk[0]) and absf(feet.y - float(tk[1])) < 3.0:
			_d31_wp += 1
			return _d31_out(1.0, true)
	# Spring flight air-steer (feet above jump apex band).
	# L155 first flight overshoots pillar pad by ~38 at full
	# run: brake window sheds ~40 px of travel.
	if lid == "L155" and not on_floor and feet.y < 450.0 \
			and int(_d31_pub().get("launches", 0)) <= 1 \
			and float(_d31_pub().get("attempt_t", 0.0)) > 0.38 \
			and float(_d31_pub().get("attempt_t", 0.0)) < 0.54:
		return _d31_out(0.0, false)
	if not on_floor and feet.y < 450.0 and air_target > 0.0:
		var diff := air_target - nx
		if absf(diff) <= 8.0:
			return _d31_out(0.0, false)
		return _d31_out(signf(diff), false)
	return _d31_out(1.0, false)


# Door 32 D32 (15 Dec 2026, rev.4.1): Keyrun drivers
# L156-L160, key+star route each. Mirror-aware: logic in
# NORMAL coordinates (nx = 1280-cx in nightmare, dir flipped);
# runtime publishes d32_is_nm / d32_pub (saw/segment state).
var _d32_wp := 0
var _d32_last_tap := -9.0
var _d32_air := false
var _d32_prev_nx := -9999.0
var _d32_wrapped := false
var _d32_dbg_n := 0


func _d32_rt(key: String, default: Variant) -> Variant:
	if _door_runtime != null and is_instance_valid(_door_runtime):
		var v: Variant = _door_runtime.get(key)
		if v != null:
			return v
	return default


func _d32_nm() -> bool:
	return bool(_d32_rt("d32_is_nm", false))


func _d32_pub() -> Dictionary:
	var p: Variant = _d32_rt("d32_pub", {})
	return p if p is Dictionary else {}


func _d32_out(ndir: float, jump: bool, waiting := false) -> Dictionary:
	if jump:
		if _elapsed - _d32_last_tap < 0.12:
			jump = false
		else:
			_d32_last_tap = _elapsed
	return {"dir": -ndir if _d32_nm() else ndir,
		"jump": jump, "waiting": waiting}


func _d32_driver(level: Dictionary, feet: Vector2, dir: float,
		on_floor: bool) -> Dictionary:
	var lid: String = str(level.get("id", ""))
	if lid not in ["L156", "L157", "L158", "L159", "L160", "L161", "L162", "L163", "L164", "L165"]:
		return {}
	var nx := 1280.0 - feet.x if _d32_nm() else feet.x
	var fy := feet.y
	if _d32_prev_nx > -9000.0 and absf(nx - _d32_prev_nx) > 600.0:
		_d32_wrapped = true
	_d32_prev_nx = nx
	if OS.get_environment("D32_DEBUG") != "":
		_d32_dbg_n += 1
		if _d32_dbg_n % 20 == 0:
			print("D32DBG ", lid, " nx=%.1f fy=%.1f wp=%d floor=%s pub=%s"
				% [nx, fy, _d32_wp, str(on_floor), str(_d32_pub())])
	if not on_floor:
		_d32_air = true
	# Step lists: [kind, jx, lx, from_feet, to_feet]
	# kind: jump (takeoff jx at from_feet, steer lx, land
	# to_feet), run (to lx grounded at to_feet), fallL/fallR
	# (walk off + wrap, land to_feet), flip (jump toggle at
	# jx), wait_saw (stand until saw done), door (seek door).
	var steps: Array = []
	match lid:
		"L156", "L161":
			steps = [["jump", 280.0, 170.0, 482.0, 434.0],
				["run", 165.0, 165.0, 434.0, 434.0],
				["door", 984.0, 984.0, 434.0, 482.0]]
		"L157", "L162":
			steps = [
				["jump", 172.0, 260.0, 436.0, 388.0],
				["jump", 222.0, 300.0, 388.0, 340.0],
				["jump", 270.0, 308.0, 340.0, 292.0],
				["jump", 322.0, 500.0, 292.0, 388.0],
				["jump", 462.0, 540.0, 388.0, 340.0],
				["jump", 510.0, 548.0, 340.0, 292.0],
				["jump", 562.0, 740.0, 292.0, 388.0],
				["jump", 702.0, 780.0, 388.0, 340.0],
				["jump", 750.0, 788.0, 340.0, 292.0],
				["run", 830.0, 830.0, 292.0, 436.0],
				["run", 787.0, 787.0, 436.0, 480.0],
				["run", 735.0, 735.0, 480.0, 480.0],
				["jump", 792.0, 850.0, 480.0, 436.0],
				["jump", 892.0, 980.0, 436.0, 388.0],
				["jump", 940.0, 1020.0, 388.0, 340.0],
				["jump", 988.0, 1068.0, 340.0, 292.0],
				["jump", 1036.0, 1116.0, 292.0, 244.0],
				["jump", 1084.0, 1124.0, 244.0, 196.0],
				["door", 1223.0, 1223.0, 196.0, 436.0]]
		"L158", "L163":
			steps = [["run", 66.0, 66.0, 440.0, 480.0],
				["jump", 66.0, 160.0, 480.0, 440.0],
				["run", 250.0, 250.0, 440.0, 440.0],
				["door", 1175.0, 1175.0, 440.0, 440.0]]
		"L159", "L164":
			steps = [["flip", 71.0, 71.0, 486.0, 87.0],
				["run", 930.0, 930.0, 87.0, 87.0],
				["flip", 930.0, 930.0, 87.0, 486.0],
				["run", 1020.0, 1020.0, 486.0, 486.0],
				["flip", 1020.0, 1020.0, 486.0, 87.0],
				["run", 1230.0, 1230.0, 87.0, 87.0],
				["flip", 1230.0, 1230.0, 87.0, 486.0],
				["run", 1266.0, 1266.0, 486.0, 486.0],
				["door", 1174.0, 1174.0, 486.0, 486.0]]
		"L160", "L165":
			steps = [
				["jump", 644.0, 656.0, 580.0, 530.0],
				["fallL", 5.0, 1262.0, 530.0, 530.0],
				["run", 990.0, 990.0, 530.0, 530.0],
				["jump", 990.0, 995.0, 530.0, 482.0],
				["jump", 990.0, 995.0, 482.0, 434.0],
				["run", 305.0, 305.0, 434.0, 434.0],
				["jump", 305.0, 300.0, 434.0, 386.0],
				["jump", 305.0, 300.0, 386.0, 336.0],
				["run", 610.0, 610.0, 336.0, 336.0],
				["jump", 610.0, 610.0, 336.0, 288.0],
				["jump", 610.0, 610.0, 288.0, 240.0],
				["run", 975.0, 975.0, 240.0, 240.0],
				["jump", 975.0, 1000.0, 240.0, 192.0],
				["jump", 990.0, 1036.0, 192.0, 144.0],
				["run", 780.0, 780.0, 144.0, 144.0],
				["fallR", 1280.0, 88.0, 144.0, 144.0],
				["wait_saw", 88.0, 88.0, 144.0, 144.0],
				["fallL", 5.0, 1185.0, 144.0, 144.0],
				["run", 642.0, 642.0, 144.0, 192.0],
				["jump", 642.0, 642.0, 192.0, 192.0],
				["jump", 642.0, 560.0, 192.0, 144.0],
				["door", 308.0, 308.0, 144.0, 144.0]]
	if _d32_wp >= steps.size():
		var ddx: float = float(level["door"]["x"]) - feet.x
		return {"dir": signf(ddx) if absf(ddx) > 10.0 else 0.0,
			"jump": false, "waiting": false}
	var st: Array = steps[_d32_wp]
	var kind: String = str(st[0])
	var jx := float(st[1])
	var lx := float(st[2])
	var from_f := float(st[3])
	var to_f := float(st[4])
	# Advance checks.
	var adv := false
	if kind == "jump" or kind == "flip":
		if _d32_air and on_floor and absf(fy - to_f) < 6.0:
			adv = true
		# L159 ceiling clamp: flipped feet ~87-91, on_floor
		# may read false in gaps; accept band + past jx.
		if lid in ["L159", "L164"] and to_f < 100.0 and fy < 100.0 \
				and _d32_air:
			adv = true
	elif kind == "run":
		if absf(nx - lx) < 14.0 and absf(fy - to_f) < 10.0 \
				and (on_floor or lid in ["L159", "L164"]):
			adv = true
		# Drop runs (to_f below from_f): landing at to_f past
		# the edge advances even if nx overshot lx.
		if on_floor and to_f > from_f and absf(fy - to_f) < 6.0 \
				and _d32_air:
			adv = true
	elif kind == "fallL" or kind == "fallR":
		if _d32_wrapped and absf(fy - to_f) < 6.0:
			adv = true
		if on_floor and _d32_air and absf(fy - to_f) < 6.0 \
				and absf(nx - lx) < 220.0:
			adv = true
	elif kind == "wait_saw":
		if int(_d32_pub().get("saw_state", 0)) == 2:
			adv = true
	if adv:
		_d32_wp += 1
		_d32_air = false
		_d32_wrapped = false
		if _d32_wp >= steps.size():
			return _d32_out(0.0, false)
		st = steps[_d32_wp]
		kind = str(st[0])
		jx = float(st[1])
		lx = float(st[2])
		from_f = float(st[3])
		to_f = float(st[4])
	# Act.
	if kind == "wait_saw":
		return _d32_out(0.0, false, true)
	if kind == "door":
		# L158 rack: centre-brake over each pad (L035 law):
		# falling within 8px of a pad centre, hold still and
		# drop on it; otherwise run right.
		if lid in ["L158", "L163"] and not on_floor and fy > 440.0:
			for pc in [747.0,
					843.0, 891.0]:
				if absf(nx - pc) <= 8.0:
					return _d32_out(0.0, false)
		var tgt := lx
		var d := 0.0
		if absf(tgt - nx) > 8.0:
			d = signf(tgt - nx)
		return _d32_out(d, false)
	if kind == "fallL":
		return _d32_out(-1.0, false)
	if kind == "fallR":
		return _d32_out(1.0, false)
	if kind == "run":
		var d2 := 0.0
		if absf(lx - nx) > 6.0:
			d2 = signf(lx - nx)
		return _d32_out(d2, false)
	# jump / flip (L159 ceiling stand: is_on_floor false)
	if not on_floor and not (lid in ["L159", "L164"] and kind == "flip"
			and fy < 100.0):
		var d3 := 0.0
		if absf(lx - nx) > 6.0:
			d3 = signf(lx - nx)
		return _d32_out(d3, false)
	# Grounded: walk to takeoff, then jump toward lx.
	if absf(fy - from_f) > 8.0 and lid not in ["L159", "L164"]:
		# Wrong surface (fell short): steer to lx, jump if
		# below target surface.
		var d4 := signf(lx - nx) if absf(lx - nx) > 6.0 else 0.0
		return _d32_out(d4, fy > to_f + 8.0)
	if absf(jx - nx) > 10.0:
		return _d32_out(signf(jx - nx), false)
	var jd := 0.0
	if absf(lx - nx) > 20.0:
		jd = signf(lx - nx)
	elif lid in ["L156", "L161"]:
		jd = -1.0
	return _d32_out(jd, true)


func _validate_level_contract(level: Dictionary) -> String:
	# Unknown kind/type = hard error (LEVEL_SCHEMA.md). The runtime
	# must fail fast on these, so the autopilot must never silently
	# play such a level as if it were valid (that would risk a false
	# positive the game itself would refuse to load).
	var kinds: Dictionary = {"solid": true, "dashed": true,
			"falling": true, "tilting": true, "moving": true, "visual": true,
			"collapsing": true, "spring": true, "warp": true, "scale": true,
			"train": true, "proximity_slide": true, "drop_bar": true,
			"pillar_retract": true,
			# Door 16 D16-10 (02 Dec 2026): piston / gap_filler /
			# elevator (the runtime + checker already accept them;
			# the autopilot's contract map must match).
			"piston": true, "gap_filler": true, "elevator": true,
			# Door 17 D17-5 (03 Dec 2026): thinning (the runtime
			# + checker already accept it; the autopilot's
			# contract map must match).
			"thinning": true,
			# Door 18 D18-1 (03 Dec 2026): crate / rise_slab /
			# slide_slab / rise_bridge (the runtime + checker
			# already accept them; the autopilot's contract map
			# must match -- without them every D18 level is
			# rejected before play as unknown_kind).
			"crate": true, "rise_slab": true, "slide_slab": true,
			"rise_bridge": true,
			# Door 19 D19-1 (04 Dec 2026): lift / popup /
			# rise_slide / pit_fill (the runtime + checker
			# already accept them; the autopilot's contract map
			# must match -- without them every D19 level is
			# rejected before play as unknown_kind).
			"lift": true, "popup": true, "rise_slide": true,
			"pit_fill": true,
			# Door 20 D20-1 (05 Dec 2026): lever_slab /
			# lever_rotor / lever_square / lever_bridge /
			# lever_swing (the runtime + checker already
			# accept them; the autopilot's contract map
			# must match -- without them every D20 level is
			# rejected before play as unknown_kind).
			"lever_slab": true, "lever_rotor": true,
			"lever_square": true, "lever_bridge": true,
			"lever_swing": true,
			# Door 21 D21 (06 Dec 2026): soko_box / soko_disc /
			# soko_sweep / soko_lift / reveal_panel / climb_shaft
			# (the runtime + checker already accept them; the
			# autopilot's contract map must match -- without them
			# every D21 level is rejected before play as
			# unknown_kind).
			"soko_box": true, "soko_disc": true,
			"soko_sweep": true, "soko_lift": true,
			"reveal_panel": true, "climb_shaft": true,
			"key_cover": true,
			# Door 22 D22 (09 Dec 2026): bomb_product /
			# bomb_bar / crumble_bar (the runtime + checker
			# already accept them; the autopilot's contract
			# map must match -- without them every D22 level
			# is rejected before play as unknown_kind).
			"bomb_product": true, "bomb_bar": true,
			"crumble_bar": true,
			# Door 23 D23 (10 Dec 2026): spring_pad /
			# dash_row / proximity_gate (new platform kinds;
			# the runtime + checker already accept them).
			"spring_pad": true, "dash_row": true,
			"proximity_gate": true,
			# Door 25 D25 (11 Dec 2026): moving_gap /
			# pit_segment / popup_block / sliding_door (new
			# platform kinds; the runtime + checker already
			# accept them).
			"moving_gap": true, "pit_segment": true,
			"popup_block": true, "sliding_door": true,
			# Door 27 D27 (12 Dec 2026): beat_row /
			# blink_segment / slide_bump / pulse_bar (new
			# platform kinds; the runtime + checker already
			# accept them; the autopilot contract map must
			# match -- without them every D27 level is
			# rejected before play as unknown_kind).
			"beat_row": true, "blink_segment": true,
			"slide_bump": true, "pulse_bar": true,
			# Door 28 D28 (12 Dec 2026): descending_pillar /
			# tab_square (new platform kinds).
			"descending_pillar": true, "tab_square": true,
			"spawn_block": true, "grille": true}
	# NOTE (Round 3, item 12): dotted_line is NOT in this map on
	# purpose -- the runtime hard-errors on it (schema v3), so the
	# autopilot must reject such a level as unknown_type instead of
	# silently playing it.
	var types: Dictionary = {"spikes": true, "saw": true,
			"spiked_column": true, "hanging_pillar": true,
			# Door 16 D16-10 (02 Dec 2026): teeth_wave / spiral_trap
			# (new hazard types, NOT type `spikes` -- D16-10).
			"teeth_wave": true, "spiral_trap": true,
			# Door 17 D17-5 (03 Dec 2026): ball (new hazard type;
			# the runtime + checker already accept it).
			"ball": true,
			# Door 18 D18-1 (03 Dec 2026): saw_column / square_saw
			# (new hazard types; the runtime + checker already
			# accept them).
			"saw_column": true, "square_saw": true,
			# Door 22 D22 (09 Dec 2026): bomb_row /
			# bomb_single / bomb_block / bomb_roller (new
			# hazard types; the runtime + checker already
			# accept them).
			"bomb_row": true, "bomb_single": true,
			"bomb_block": true, "bomb_roller": true,
			# Door 23 D23 (10 Dec 2026): bullet_gun /
			# bullet_stream / bullet_volley / bullet_lane5 /
			# bullet_drift / bullet_dashrow (new hazard types;
			# the runtime + checker already accept them).
			"bullet_gun": true, "bullet_stream": true,
			"bullet_volley": true, "bullet_lane5": true,
			"bullet_drift": true, "bullet_dashrow": true,
			# Door 24 D24 (10 Dec 2026): descending_ceiling /
			# ceiling_band (new hazard types; the runtime +
			# checker already accept them).
			"descending_ceiling": true, "ceiling_band": true,
			# Door 26 D26 (11 Dec 2026): fleeing_door / slot_door /
			# warp_zone (new hazard kinds; the runtime + checker
			# already accept them; they build no node and never
			# kill -- the runtime drives them).
			"fleeing_door": true, "slot_door": true,
			"warp_zone": true,
			# Door 27 D27 (12 Dec 2026): rolling_saw /
			# rain_burst (new hazard types; the runtime +
			# checker already accept them; they build no
			# node -- the runtime drives them).
			"rolling_saw": true, "rain_burst": true,
			# Door 28 D28 (12 Dec 2026): jetpack_teeth_station /
			# circuit_saw / homing_block (runtime-driven).
			"jetpack_teeth_station": true, "circuit_saw": true,
			"homing_block": true,
			# Door 29 D29 (14 Dec 2026): sharp_carrier
			# (runtime-driven, builds no hazard node).
			"sharp_carrier": true,
			# Door 30 D30 (15 Dec 2026): escape_carrier
			# (runtime-driven, builds no hazard node).
			"escape_carrier": true,
			# Door 31 D31 (15 Dec 2026): startup_carrier
			# (runtime-driven, builds no hazard node).
			"startup_carrier": true,
			# Door 32 D32 (15 Dec 2026): keyrun_saw
			# (runtime-driven, builds no hazard node).
			"keyrun_saw": true}
	for p in level.get("platforms", []):
		if not kinds.has(str(p.get("kind", ""))):
			return "unknown_kind: " + str(p.get("kind", ""))
	for h in level.get("hazards", []):
		if not types.has(str(h.get("type", ""))):
			return "unknown_type: " + str(h.get("type", ""))
	return ""


func _play_level(level: Dictionary, mode: String, steps_cap: int,
		n_strategies: int) -> Dictionary:
	var lid: String = str(level.get("id", "?"))
	var contract_error: String = _validate_level_contract(level)
	if contract_error != "":
		return {"id": lid, "pass": false, "mode": mode, "strategy": -1,
				"steps": 0, "deaths": 0, "reason": contract_error,
				"notes": "rejected before play: unknown kind/type",
				"attempts": []}
	# Lane A (v1.0.9): rule-7 slab designation, reported per level
	# so a floating-slab run is visible in the JSON report.
	var slab_ok: bool = _main_floor_slab_ok(level)
	var slab_floating: bool = false
	var mf_idx: int = _main_floor_index(level)
	if mf_idx >= 0:
		var mf: Dictionary = (level.get("platforms", []) as Array)[mf_idx]
		slab_floating = absf(float(mf["y"]) + float(mf["h"]) - FLOOR_Y) > 4.0
	var period: float = _trap_period(level)
	var offsets: Array = [0.0, 0.25, 0.5, 0.75]
	var attempts: Array = []
	var used_mode: String = mode
	var notes: String = ""
	var deaths: int = 0
	# Re-proof flag (28 Nov 2026): --all-strategies disables the
	# early return on the first door so all 4 attempts run in one
	# process. Off by default; flag-off behaviour is identical to
	# the old loop (first door returns immediately).
	var all_strategies: bool = bool(_args.get("all_strategies", false))
	var first_pass: Dictionary = {}
	for si in range(mini(n_strategies, offsets.size())):
		var wait_offset: float = minf(float(offsets[si]) * period, 4.0)
		# D14 fix round (cycle 2, S1): L070 has NO spawn wait. The
		# hero spawns on pillar 2 (sink-on-board, 150 px/s); the
		# pillar top reaches solid bar C (y338) at t=0.65 s and the
		# physics ejects him right off the pillar (probe
		# fix-round/probes/s1-idle.log: squeeze at t=0.65, stands
		# on bar C, falls off its right edge at t=1.55, dies
		# t=2.35 at (1013.5,765.0)). Any spawn wait is lethal, and
		# it is the OFFICIAL design (the official win route rides
		# pillar 2 down and jumps to B5 at ~t=0.33 s; the 0.65 s
		# window is the level, not a defect). The route's own B1
		# wait handles the y266-bar timing, so the spawn wait is
		# not needed here. Without this, strategies 1-3 die at
		# spawn while strategy 0 (wait 0) passes.
		if str(level.get("id", "")) == "L070":
			wait_offset = 0.0
		# Build (fresh instance per attempt).
		var build_ok: bool = false
		if mode == "game" or mode == "auto":
			var res: Dictionary = await _try_game_build(level)
			if bool(res.get("ok", false)):
				build_ok = true
				used_mode = "game"
				notes = str(res.get("notes", ""))
			elif mode == "game":
				return {"id": lid, "pass": false, "mode": "blocked",
						"strategy": -1, "steps": 0, "deaths": 0,
						"reason": "blocked_no_game_builder",
						"notes": str(res.get("notes", "")),
						"attempts": attempts}
			else:
				notes = "game builder not found; harness fallback " \
						+ "(" + str(res.get("notes", "")) + ")"
				_build_harness_level(level)
				build_ok = true
				used_mode = "harness"
		else:  # harness forced
			_build_harness_level(level)
			build_ok = true
			used_mode = "harness"
		if not build_ok:
			return {"id": lid, "pass": false, "mode": used_mode,
					"strategy": si, "steps": 0, "deaths": deaths,
					"reason": "build_failed", "notes": notes,
					"attempts": attempts}
		await physics_frame
		await physics_frame
		_collect_spring_nodes(level)
		_spring_route = _spring_route_for(level)
		if not _spring_route.is_empty():
			print("SPRING_ROUTE id=%s live=%d route=%s" % [lid,
					_spring_live_nodes.size(), str(_spring_route)])
		_collect_warp_nodes(level)
		_collect_live_solids(level)
		_collect_d14_movers(level)
		_collect_d16_nodes(level)
		_collect_door_runtime()
		_collect_saw_nodes()
		_warp_route = _warp_route_for(level)
		if not _warp_route.is_empty():
			print("WARP_ROUTE id=%s live=%d route=%s" % [lid,
					_warp_live_nodes.size(), str(_warp_route)])
		_reset_attempt_state(wait_offset)
		_prev_feet_x = _feet_pos().x
		var attempt: Dictionary = await _play_attempt(level, steps_cap)
		attempt["strategy"] = si
		attempt["wait_offset"] = wait_offset
		attempts.append(attempt)
		await _teardown_level()
		if str(attempt["outcome"]) == "died":
			deaths += 1
		if str(attempt["outcome"]) == "door":
			if first_pass.is_empty():
				first_pass = attempt
			if not all_strategies:
				return {"id": lid, "pass": true, "mode": used_mode,
						"strategy": si, "steps": int(attempt["steps"]),
						"deaths": deaths, "reason": "door",
						"notes": notes, "attempts": attempts,
						"main_floor_slab": slab_ok,
						"main_floor_floating": slab_floating,
						"marginal": bool(attempt.get("marginal", false)),
						"blocked_by": str(attempt.get("blocked_by", ""))}
	if not first_pass.is_empty():
		return {"id": lid, "pass": true, "mode": used_mode,
				"strategy": int(first_pass["strategy"]),
				"steps": int(first_pass["steps"]),
				"deaths": deaths, "reason": "door",
				"notes": notes, "attempts": attempts,
				"main_floor_slab": slab_ok,
				"main_floor_floating": slab_floating,
				"marginal": bool(first_pass.get("marginal", false)),
				"blocked_by": str(first_pass.get("blocked_by", ""))}
	var last: Dictionary = attempts[attempts.size() - 1] if not attempts.is_empty() else {}
	return {"id": lid, "pass": false, "mode": used_mode,
			"strategy": -1, "steps": int(last.get("steps", 0)),
			"deaths": deaths,
			"reason": str(last.get("outcome", "failed")),
			"notes": notes, "attempts": attempts,
			"main_floor_slab": slab_ok,
			"main_floor_floating": slab_floating,
			"marginal": bool(last.get("marginal", false)),
			"blocked_by": str(last.get("blocked_by", ""))}


# ---------------------------------------------------------------------------
# Self-test (fixture levels, harness mode, determinism check)
# ---------------------------------------------------------------------------

func _fixture_path(name: String) -> String:
	if _args.has("fixtures-dir"):
		var p: String = str(_args["fixtures-dir"]) + "/" + name
		if FileAccess.file_exists(p):
			return p
	var script_path: String = get_script().resource_path
	var base: String = script_path.get_base_dir()
	for cand in [base + "/../fixtures/" + name,
			base + "/fixtures/" + name]:
		if FileAccess.file_exists(cand):
			return cand
	return ""


func _run_selftest() -> void:
	print("autopilot --selftest (harness mode)")
	var tuning_path: String = str(_args.get("tuning",
			"res://data/tuning.json"))
	var tun_data: Variant = _load_json(tuning_path)
	if tun_data == null or not (tun_data is Dictionary):
		_die("selftest needs --tuning <tuning.json>", 2)
		return
	_setup_tuning(tun_data)
	seed(int(_args.get("seed", 12345)))
	var pos_path: String = _fixture_path("positive.json")
	var imp_path: String = _fixture_path("negative_impossible.json")
	if pos_path == "" or imp_path == "":
		_die("selftest fixtures not found (pass --fixtures-dir)", 2)
		return
	var pos_data: Dictionary = _load_json(pos_path)
	var imp_data: Dictionary = _load_json(imp_path)
	var pos_level: Dictionary = pos_data["levels"][0]
	var imp_level: Dictionary = imp_data["levels"][0]
	var r1: Dictionary = await _play_level(pos_level, "harness", 2700, 4)
	var r2: Dictionary = await _play_level(pos_level, "harness", 2700, 4)
	var r3: Dictionary = await _play_level(imp_level, "harness", 2700, 4)
	print("  positive run 1: pass=%s steps=%s strategy=%s" % [
			r1["pass"], r1["steps"], r1["strategy"]])
	print("  positive run 2: pass=%s steps=%s strategy=%s" % [
			r2["pass"], r2["steps"], r2["strategy"]])
	print("  impossible: pass=%s reason=%s" % [r3["pass"], r3["reason"]])
	var ok: bool = bool(r1["pass"]) and bool(r2["pass"]) \
			and int(r1["steps"]) == int(r2["steps"]) \
			and not bool(r3["pass"])
	print("SELFTEST %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


# ---------------------------------------------------------------------------
# Entry
# ---------------------------------------------------------------------------

func _setup_tuning(tun_data: Dictionary) -> void:
	_tun = tun_data
	_player_cfg = tun_data["player"]
	# Floor/door come from the schema constants above, NOT from the
	# DEPRECATED tuning.json `control_bar` / `door` entries.


func _run() -> void:
	_parse_args()
	if bool(_args.get("selftest", false)):
		await _run_selftest()
		return
	var levels_path: String = str(_args.get("levels",
			"res://data/levels.json"))
	var tuning_path: String = str(_args.get("tuning",
			"res://data/tuning.json"))
	var mode: String = str(_args.get("mode", "auto"))
	if mode not in ["auto", "game", "harness"]:
		_die("unknown --mode %s (auto|game|harness)" % mode, 2)
		return
	var tun_data: Variant = _load_json(tuning_path)
	if tun_data == null or not (tun_data is Dictionary):
		_die("cannot load tuning.json: " + tuning_path, 2)
		return
	_setup_tuning(tun_data)
	var data: Variant = _load_json(levels_path)
	if data == null or not (data is Dictionary) \
			or not (data as Dictionary).has("levels"):
		_die("cannot load levels.json: " + levels_path, 2)
		return
	# Fail fast on version mismatch, exactly as the runtime must
	# (LEVEL_SCHEMA.md: never silently load mismatched data).
	if int((data as Dictionary).get("schema_version", -1)) != 5:
		_die("schema_version %s != frozen 5 in %s" % [
				str((data as Dictionary).get("schema_version")),
				levels_path], 2)
		return
	if int((data as Dictionary).get("tuning_version", -1)) \
			!= int(tun_data.get("tuning_version", -2)):
		_die("tuning_version mismatch between levels.json and tuning.json",
				2)
		return
	var levels: Array = (data as Dictionary)["levels"]
	if _args.has("only"):
		var wanted: Dictionary = {}
		for lid in str(_args["only"]).split(","):
			wanted[lid.strip_edges()] = true
		levels = levels.filter(func(lv: Dictionary) -> bool:
			return wanted.has(str(lv.get("id", ""))))
	if _args.has("max-levels"):
		levels = levels.slice(0, int(_args["max-levels"]))
	seed(int(_args.get("seed", 12345)))
	var sha: String = _sha256_file(levels_path)
	var results: Array = []
	var n_pass: int = 0
	for level in levels:
		var res: Dictionary = await _play_level(level, mode,
				int(_args["steps"]), int(_args["strategies"]))
		results.append(res)
		if bool(res["pass"]):
			n_pass += 1
		print("%s: %s mode=%s strategy=%s steps=%s deaths=%s reason=%s" % [
				res["id"], "PASS" if res["pass"] else "FAIL", res["mode"],
				res["strategy"], res["steps"], res["deaths"], res["reason"]])
		if bool(_args.get("all_strategies", false)):
			for a in (res.get("attempts", []) as Array):
				print("  attempt strategy=%s wait_offset=%.2f outcome=%s steps=%s" % [
						str(a.get("strategy", "?")),
						float(a.get("wait_offset", 0.0)),
						str(a.get("outcome", "?")),
						str(a.get("steps", "?"))])
	var report: Dictionary = {
		"tool": "trap-tower autopilot",
		"levels_path": levels_path,
		"levels_sha256": sha,
		"tuning_path": tuning_path,
		"level_count": results.size(),
		"passed": n_pass,
		"seed": int(_args.get("seed", 12345)),
		"steps_cap": int(_args["steps"]),
		"strategies": int(_args["strategies"]),
		"mode_requested": mode,
		"results": results,
	}
	if _args.has("out"):
		var out_path: String = str(_args["out"])
		var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "\t"))
			f.close()
			print("JSON report: " + out_path)
	print("TOTAL: %d/%d levels passed (levels.json sha256 %s)"
			% [n_pass, results.size(), sha])
	quit(0 if n_pass == results.size() else 1)
