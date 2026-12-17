class_name TTPlayer
extends CharacterBody2D

# Centre origin (position = body centre; feet = position + (0, ph/2)).
# This matches the verifier's assumption (feet = position + height/2).
# Physics values come from tuning.json (setup). No coyote time /
# jump buffer: frozen tuning sets both to 0.
#
# Schema v3 movement: INSTANT start/stop, CONSTANT run speed. Full
# speed the frame input applies, dead stop the frame it releases.
# NO acceleration ramp, NO slide. The tuning `acceleration` /
# `air_control` fields are retained in tuning.json for the autopilot
# planner simulation only; this script deliberately never reads them.
# Jump is FIXED height (no variable jump, no jump cut).

# Pure-black hero, a code constant (LEVEL_SCHEMA.md Hero): the frozen
# tuning `hero` colours are bypassed and never read.
const HERO_COL := Color(0.0, 0.0, 0.0)
# Thin light outline ONLY on the designed dark-bg palettes. Gated on the
# PALETTE (see set_background). Rev. 4.4 (S-2): the old luminance gate
# tripped on L076's INVERTED dark bg (#2E1308) and drew a 160 px white
# outline the official does not have — the inversion is not a designed
# dark bg. The palette gate reproduces the designed set exactly.
# Affected palettes (outline ON): 13, 20, 30, 35, 40. All other
# palettes: no outline. (The luminance threshold 0.15, which sat in the
# empty band between the darkest light bg (0.286, palette 3) and the
# lightest dark bg (0.061, palette 35), is retained as a fallback for
# callers that pass no palette id.)
const OUTLINE_PALETTES := [13, 20, 30, 35, 40]
const OUTLINE_LUM_THRESHOLD := 0.15
const OUTLINE_COL := Color(1.0, 1.0, 1.0)

var pw := 15.0
var ph := 39.0
var gravity := 3110.0
var jump_velocity := -570.0
var run_speed := 243.0
var max_fall := 600.0
# Door 9 scale state (29 Nov 2026, DESIGN-SPEC rev. 3 §2/§8).
# The hero's SIZE changes: pw/ph are LIVE (the collision shape is
# resized in _resize_scale()). Normal size is the tuning size
# (15x39); _base_pw/_base_ph remember it. The runtime
# (level_runtime.gd) starts effects via apply_scale_effect(); the player
# owns the growth/shrink motion, shrink-on-jump (D9-22), air
# re-jumps while wide (D9-25) and the E climb launch (D9-24).
var _base_pw := 15.0
var _base_ph := 39.0
var _scale_shape: CollisionShape2D = null
var scale_mode := ""
var scale_anchor := "centre"
var scale_rate_h := 0.0
var scale_rate_w := 0.0
var scale_rate := 0.0
var scale_cap_h := -1.0
var scale_cap_w := -1.0
var scale_shrink_rate := 1560.0
# Door 9 D9-28a (29 Nov 2026, revising D9-22): shrink-on-jump
# applies ONLY when the active scale record has shrink_on_jump
# true (spec §7 line 293: "when shrink_on_jump is true, jumping
# while scaled shrinks"). The D9-22 global rule was wrong for D:
# L044's record is false and att1 proves the D hero does NOT
# shrink on the block-climb jumps -- he stays wide through the
# climb and shrinks while WALKING on the bar (D9-28b). A/B/C/E
# records are true (E corrected by D9-29). Default true so a
# record without the flag keeps the old behaviour.
var scale_shrink_on_jump := true
var scale_launch_velocity := 0.0
var scale_launch_x0 := 0.0
var scale_launch_x1 := 0.0
var _scale_shrinking := false
var _scale_grow_w0 := 0.0
var _scale_grow_h0 := 0.0
# Door 9 D9-21: set true the frame a jump fires (floor jump,
# launch, or air re-jump); the runtime reads it for jump-triggered
# scale zones and clears it. Persists until the runtime clears it,
# so a 1-frame ordering skew only delays the trigger by 1 frame.
var jump_started_this_frame := false
# Door 5 D7-D1 (27 Nov 2026): per-level reversed controls. Set by the
# builder from the level dict's optional `controls_inverted` bool
# (L021-L025 only; default false). Applies in the non-override input
# branch only, before clampi; input_override is NEVER inverted.
var controls_inverted := false
# Door 5 D7-D2 (27 Nov 2026): per-level super-launch (L024 only).
# `launch_rise` > 0 arms the launch: on jump, velocity.y is the
# per-level `jump_velocity` and gravity is suspended until the hero has
# risen `launch_rise` px at that constant velocity (fast rise), then
# velocity.y is released to 0 and normal gravity resumes (slow fall).
# jump_velocity itself comes from the level dict when present, else
# global tuning (setup). No launch_rise = plain jump (frozen physics).
var launch_rise := 0.0
# Door 24 D24 (10 Dec 2026): variable-height super-jump (L116-L120).
# Level-level field `variable_jump` {g_px_s2, vy0_tap_px_s,
# vy0_max_px_s, tap_rise_px, max_rise_px}. CHARGE law: hold-duration
# controls the height (see the module docstring above). When the
# field is present it governs the jump ENTIRELY (launch_rise /
# jump_velocity are ignored); otherwise the frozen law applies.
var var_jump_enabled := false
var var_jump_g := 2400.0
var var_jump_vy0_tap := -310.0
var var_jump_vy0_max := -1750.0
var jump_override_held := false
var _var_charging := false
var _var_charge_t := 0.0
var _var_last_vy0 := 0.0
var _var_bounce_armed := false
var _var_bounce_just_fired := false  # D24 fix round cycle 1 (MED-1): set by the bounce branch; the ledge-disarm below must skip the frame after a bounce (see _physics_process)
const VAR_CHARGE_MAX_S := 0.7
# Door 8 D8-12 (29 Nov 2026): per-level fall gravity (px/s^2). Set by
# the builder from the level dict's optional `fall_gravity` (L036-L040
# only, shipped value 1950). 0.0 = frozen gravity (3110) for both rise
# and fall. When > 0, a FALLING hero (velocity.y > 0) falls at this
# rate; the jump RISE always uses the frozen gravity, so the rise
# stays ~52 px. Mirrors the autopilot HarnessPlayer (same sign rule).
var fall_gravity := 0.0
# Door 13 D13 (01 Dec 2026): per-level gravity flip (L061-L065
# only, DESIGN-SPEC rev. 3 §5/§6). Set by the builder from the level
# dict's optional `gravity_flip` ({"enabled", "rise_speed_px_s"}).
# A jump TOGGLES gravity (grounded or mid-air, player-timed): the
# hero rises at the frozen impulse (-570) + flipped frozen gravity
# (3110), capped at `rise_speed_px_s` (900, MODEL -- fastest
# measured mean rise 885 px/s), until he contacts a ceiling surface
# (any solid platform's underside, or the level top y52), where he
# stands upside-down and runs on it at the frozen 243 px/s (the
# CharacterBody2D `up_direction` flips, so is_on_floor() reads the
# ceiling as the floor). Jumping again flips gravity back: he falls
# under frozen gravity + terminal 600 px/s. The rise is
# surface-capped, never distance-capped; the y52 clamp below is the
# level-top surface (the official's feet-45 stand). Always assigned
# (default off): a reused player must not keep a stale flip config
# from a previous level.
var gravity_flip_enabled := false
var gravity_flip_rise_cap := 900.0
var gravity_flipped := false
# Door 26 D26 (11 Dec 2026): permanent inverted gravity (L126-L130
# only, DESIGN-SPEC rev. 3 §3.1). Set by the builder from the level
# dict's `invert` bool. The hero is upside-down for the whole level,
# gravity pulls UP, the contact point is the TOP of the bbox, and the
# jump is a downward launch (D26-12: 67 px at 300 px/s, airtime
# ~0.43 s, travel ~105 px). Always assigned (default off).
var invert_enabled := false
const INV_LAUNCH_V := 300.0
const INV_LAUNCH_RISE := 67.0
# Door 26 D26: set on an invert jump (grounded or mid-air), cleared
# by the runtime when the hero lands. The L127 door needs a JUMP
# entry (spec §3.3): walking into the slot is a fall death, not a
# win, so the runtime gates the L127 win on this flag.
var d26_jump_armed := false
# Door 12 D12 (01 Dec 2026): per-level flap mechanic (L056-L060
# only, DESIGN-SPEC rev. 3 §5/§6). Set by the builder from the level
# dict's optional `flap` ({"enabled", "fly_speed", "flap_velocity",
# "flap_rise", "apex_interval", "run_speed"}). A flap is ballistically
# the frozen jump (rise 62 px, v0 -620, g 3110) but may fire in
# mid-air with no ground check, no flap limit and no flap counter;
# horizontal velocity is capped at `fly_speed` (205) while airborne
# (243 while running on a perch). `apex_interval` is DESCRIPTIVE
# ONLY (the official's observed cadence, M9) and is NOT a runtime
# rate limit -- the official chains flaps back-to-back. Always
# assigned (default off): a reused player must not keep a stale
# flap config from a previous level.
var flap_enabled := false
var flap_fly_speed := 205.0
var flap_velocity := 620.0
# Door 28 D28-12 (12 Dec 2026): jetpack (L136-L140 only). Hold
# jump = thrust (net -2000 px/s^2), release = sink; caps rise
# -320 / sink +270 / fly +-180; grounded run stays frozen 243
# and grounded hold lifts directly (NO jump impulse, DATA-15
# MODEL). Always assigned in apply_level (default off).
var jetpack_enabled := false
var jetpack_fly_speed := 180.0
var jetpack_thrust_accel := 4000.0
var jetpack_gravity := 2000.0
var jetpack_max_rise := 320.0
var jetpack_max_fall := 270.0
var jetpack_thrusting := false
var jetpack_pack_col := Color(0, 0, 0)
var _jet_exhaust: Array = []  # [Vector2 local pos, Vector2 vel, float life]
var _jet_spawn_t := 0.0
# remembered at setup() so apply_level() can reset to it when a level
# dict carries no jump_velocity key (a reused player must not keep
# L024's -2800 on the next level).
var _default_jump_velocity := -570.0
var _default_run_speed := 243.0
var _launching := false
var _launch_left := 0.0
var _launch_end := false
# Door 16 D16-10 (02 Dec 2026): runtime-triggered zone launch
# (L078 launch_zone) -- the same constant-velocity rise as the
# D05 super-launch, but fired by the runtime on landing in the
# zone (NOT by a jump) with its own launch velocity and a
# horizontal-speed cap during the rise. `launch_vx_cap` (px/s, 0
# = no cap) bounds |velocity.x| while _launching; the cap is
# what makes the star collectible AND the top coin missed (the
# official's ~120 px/s drift, D16-DATA-5). Cleared when the
# launch ends and on reset_state().
var launch_vx_cap := 0.0
# Door 21 D21 (06 Dec 2026): climb-shaft zone (L102). The
# runtime sets `climb_shaft_zone` each frame when the hero rect
# intersects any climb_shaft zone grown by 4 px; a jump edge
# inside the zone fires a constant-velocity 48-px rise at
# `climb_speed_px_s` (300 normal, 462 NM) instead of the frozen
# jump. Airborne re-triggers chain the rises (the autopilot
# pulses jumps, one tap = one 48-px rise).
var climb_shaft_zone := false
var climb_speed_px_s := 300.0
# Door 21 D21 (06 Dec 2026): lift-push hold (L105). While the
# runtime holds this, the hero's horizontal input is forced to 0
# -- he rides the pushing box instead of running off its 44-px
# top at 243 px/s. The runtime sets it while the hero stands on
# the lift at the top pressing toward the door.
var d21_push_hold := false
# Door 20 D20-BOOST (05 Dec 2026): platform-velocity boost
# for a jump from a lever_square (L098 exit). The square's
# rotation carries the hero; its surface velocity at the hero's
# feet adds to the jump -- the vertical component to velocity.y
# (more airtime) and the horizontal component to velocity.x
# for 0.6 s (a timer, since the controller sets velocity.x
# every frame). With the D20-DATA-14 clockwise spin a hero
# above the centre gets a rightward boost (up to ~+124 px/s),
# so the hop travels at ~367 px/s like the official hero's
# (169 px in 0.7 s); a plain hop travels only ~166 px and falls
# ~40 px short of the shelf. The square sets d20_surface_vx /
# d20_surface_vy each frame (platform_node.gd). Gated to
# lever_square only, so no other level's physics changes.
var _d20_boost_vx := 0.0
var _d20_boost_left := 0.0

# Touch input, written by the game node from the touch controls.
var touch_left := false
var touch_right := false
var touch_jump := false
var _jump_prev := false
# Probe/autopilot override: -2 = none (normal keyboard + touch input).
var input_override := -2
var jump_override_edge := false
var facing := 1
var run_phase := 0.0
var _dark_bg := false
var _squash := 0.0
var _sq_x := 1.0
var _sq_y := 1.0
# Lane F1 skins (VISUAL ONLY): body colour / accent / shape extras.
# Defaults are the original pure-black classic hero; apply_skin is
# called by the game node from the saved selection. The collision
# shape (pw x ph), speed and jump are never touched here.
var _skin_body := HERO_COL
var _skin_accent := Color(1, 1, 1)
var _skin_shape := "classic"


func apply_skin(skin: Dictionary) -> void:
	_skin_body = TTuning.col(str(skin.get("body", "#000000")))
	_skin_accent = TTuning.col(str(skin.get("accent", "#FFFFFF")))
	_skin_shape = str(skin.get("shape", "classic"))
	queue_redraw()
# Landing dust REMOVED (Fix 1, phone verdict 21 Nov 2026): the white
# landing puffs (code-drawn + Effekseer landing_dust.efkefc) accumulated
# into a screen-wide cloud on the user's phone. No replacement effect:
# hard landings now show squash + land sound only. Death burst (black
# squares) and door confetti are untouched.


func setup(tuning: Dictionary) -> void:
	var pl: Dictionary = tuning.get("player", {})
	pw = float(pl.get("width", 15))
	ph = float(pl.get("height", 39))
	_base_pw = pw
	_base_ph = ph
	gravity = float(pl.get("gravity", 3110.0))
	jump_velocity = float(pl.get("jump_velocity", -570.0))
	_default_jump_velocity = jump_velocity
	run_speed = float(pl.get("run_speed", 243.0))
	_default_run_speed = run_speed
	max_fall = float(pl.get("max_fall_speed", 600.0))
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(pw, ph)
	shape.shape = rect
	_scale_shape = shape
	add_child(shape)
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 6.0
	# Door 20 D20-STICK (05 Dec 2026): constant speed on slopes.
	# Without it the hero slides off the lever_square (which rocks
	# to -73.8 deg): gravity's downhill pull on a 73 deg slope is
	# ~2900 px/s^2, far stronger than the 243 px/s run, so the
	# hero slides off the edge in ~5 s even with the driver
	# correcting him back to the centre (crossing probe). With
	# constant speed the body holds its along-slope speed (0 when
	# standing still), so he rides the square instead of sliding
	# off it -- matching the official hero, who rides the square
	# for ~16 s. Flat ground (all other levels) is unaffected:
	# the along-slope speed is the run speed there.
	floor_constant_speed = true


# Door 5 D7-D1/D7-D2: per-level input/launch config, read by the builder
# from the level dict (defaults = normal controls, frozen jump).
func apply_level(level: Dictionary) -> void:
	controls_inverted = bool(level.get("controls_inverted", false))
	# Always assigned (default = tuning value from setup): a reused
	# player must not keep a stale jump_velocity from a previous level
	# (F1: L024's -2800 survived onto L021/L020 as 1283.9 px jumps).
	# Mirrors the launch_rise handling directly below.
	jump_velocity = float(level.get("jump_velocity", _default_jump_velocity))
	# Door 27 D27-12 (12 Dec 2026): L132 carries run_speed 630
	# (the D27 fast run); every other level omits it and keeps
	# the frozen 243. Always assigned (default = tuning value
	# from setup): a reused player must not keep a stale
	# run_speed from a previous level. Mirrors jump_velocity
	# directly above.
	run_speed = float(level.get("run_speed", _default_run_speed))
	# Always assigned (default 0.0): a reused player must not keep a
	# stale launch_rise from a previous level (restart probe:
	# setup + apply_level(L020) left 388.0 behind before this fix).
	launch_rise = float(level.get("launch_rise", 0.0))
	# Door 24 D24: variable-height super-jump. Present on L116-L120
	# only; governs the jump entirely when present.
	if level.has("variable_jump"):
		var vj: Dictionary = level["variable_jump"]
		var_jump_enabled = true
		var_jump_g = float(vj.get("g_px_s2", 2400.0))
		var_jump_vy0_tap = float(vj.get("vy0_tap_px_s", -310.0))
		var_jump_vy0_max = float(vj.get("vy0_max_px_s", -1750.0))
		launch_rise = 0.0
	else:
		var_jump_enabled = false
	_var_charging = false
	_var_charge_t = 0.0
	_var_last_vy0 = 0.0
	_var_bounce_armed = false
	_var_bounce_just_fired = false
	# Always assigned (default 0.0): a reused player must not keep a
	# stale fall_gravity from a previous level (D08's 1950 must not
	# leak onto a D01-D07 level after a door change).
	fall_gravity = float(level.get("fall_gravity", 0.0))
	# Door 12 D12 (01 Dec 2026): flap config (L056-L060 only).
	# Always assigned (default off).
	var flap: Dictionary = level.get("flap", {}) as Dictionary
	flap_enabled = bool(flap.get("enabled", false))
	flap_fly_speed = float(flap.get("fly_speed", 205.0))
	flap_velocity = float(flap.get("flap_velocity", 620.0))
	# Door 28 D28-12: jetpack config (L136-L140 only, always
	# assigned default off; exhaust/thrust state cleared).
	var jp: Dictionary = level.get("jetpack", {}) as Dictionary
	jetpack_enabled = bool(jp.get("enabled", false))
	jetpack_fly_speed = float(jp.get("fly_speed", 180.0))
	jetpack_thrust_accel = float(jp.get("thrust_accel", 4000.0))
	jetpack_gravity = float(jp.get("gravity", 2000.0))
	jetpack_max_rise = float(jp.get("max_rise", 320.0))
	jetpack_max_fall = float(jp.get("max_fall", 270.0))
	jetpack_thrusting = false
	_jet_exhaust.clear()
	_jet_spawn_t = 0.0
	# Door 13 D13 (01 Dec 2026): gravity-flip config (L061-L065
	# only). Always assigned (default off) and the flip state is
	# reset: a reused player must not keep a stale flip from a
	# previous level (a flipped hero on a non-flip level would
	# fall up forever).
	var gf: Dictionary = level.get("gravity_flip", {}) as Dictionary
	gravity_flip_enabled = bool(gf.get("enabled", false))
	gravity_flip_rise_cap = float(gf.get("rise_speed_px_s", 900.0))
	gravity_flipped = false
	up_direction = Vector2(0, -1)
	# Door 26 D26: permanent inversion (L126-L130 only). Unlike
	# gravity_flip the inversion is never toggled and the y52 top
	# clamp does not apply (rising off the top is death, runtime).
	invert_enabled = bool(level.get("invert", false))
	if invert_enabled:
		gravity_flipped = true
		up_direction = Vector2(0, 1)
	# Always reset: a reused player must not keep a stale scale
	# effect from a previous level (a giant from L042 must not
	# survive onto L043).
	_reset_scale()


# Door 16 D16-10 (02 Dec 2026): start a runtime-triggered
# zone launch (L078 launch_zone). The launch velocity is the
# constant rise speed (vy < 0, px/s); the rise is exactly
# `rise_px` at that speed (rise_px / -vy seconds), then velocity.y
# is released to 0 and normal gravity resumes -- the D05
# _launching mechanism, reused. `vx_cap` bounds |velocity.x|
# while launching (0 = no cap). No-op while already launching
# or dead (the runtime gates the call anyway).
func start_zone_launch(vy: float, rise_px: float, vx_cap: float) -> void:
	if _launching:
		return
	velocity.y = vy
	launch_vx_cap = vx_cap
	_launching = true
	_launch_left = rise_px
	_launch_end = false


# Door 9 scale (29 Nov 2026): start/refresh a scale effect from a
# scale node (called by the runtime on overlap). Rates/caps arrive
# in runtime units (px/s, px in 720-space). Re-triggering the same
# mode keeps growing toward the same cap (the effect is a target
# size, D9-14(b)); a different mode replaces the effect. The tiny
# hero re-grows only at a growth zone, never by jumping.
func apply_scale_effect(node: TTPlatform) -> void:
	var mode := node.scale_mode
	if mode == "":
		return
	# A pad touch never cancels an in-progress shrink: the wide
	# hero's body still overlaps the pad mid-jump (L042: pw 384
	# spans the right pad while jump-shrinking at x858), and the
	# poll re-applies the record every frame -- cancelling the
	# shrink here grows him back into the teeth and kills him.
	# Same mode = same effect already active (growing or
	# shrinking); only a DIFFERENT mode replaces the effect.
	if scale_mode == mode:
		return
	_scale_shrinking = false
	scale_mode = mode
	scale_rate_h = node.scale_rate_h
	scale_rate_w = node.scale_rate_w
	scale_rate = node.scale_rate
	scale_cap_h = node.scale_cap_h
	scale_cap_w = node.scale_cap_w
	scale_shrink_rate = node.scale_shrink_rate
	# D9-28a: carry the record's shrink_on_jump flag (the node
	# parses it; default false there -- but every Door-9 record
	# sets it explicitly, and apply_scale_effect only runs on a scale
	# record, so the flag here is always the record's value).
	scale_shrink_on_jump = node.scale_shrink_on_jump
	scale_launch_velocity = node.scale_launch_velocity
	scale_launch_x0 = node.scale_launch_x0
	scale_launch_x1 = node.scale_launch_x1
	_scale_grow_w0 = pw
	_scale_grow_h0 = ph
	# Anchors (D9-14): vertical/uniform/shrink grow from the feet
	# (feet stay planted); stretch_horizontal grows from the left
	# wall (C) or the centre (D/E-lower, the node's anchor field).
	if mode == "stretch_horizontal":
		scale_anchor = node.scale_anchor
	elif mode == "grow" and node.scale_cap_w >= 0.0:
		scale_anchor = "centre"
	else:
		scale_anchor = "feet"

# Door 9: the hero is enlarged when either dimension exceeds normal.
func scale_is_enlarged() -> bool:
	return pw > _base_pw + 0.5 or ph > _base_ph + 0.5


# Door 9: normal size is the tuning size (15x39 +-2 px, D9-16).
func scale_is_normal() -> bool:
	return absf(pw - _base_pw) <= 2.0 and absf(ph - _base_ph) <= 2.0


# Door 9 D9-28b (29 Nov 2026): start a shrink without a jump
# (the L044 bar walking-shrink -- the runtime calls this when the
# wide hero is fully over the corridor bar). No-op when not
# enlarged.
func start_scale_shrink() -> void:
	if scale_is_enlarged():
		_scale_shrinking = true


# Door 9: set the E climb launch (D9-24) for the level -- the
# runtime calls this once at setup from the level's scale records
# (the launch range is NOT the zone rect, so it cannot be polled
# from overlap).
func set_scale_launch(v: float, x0: float, x1: float) -> void:
	scale_launch_velocity = v
	scale_launch_x0 = x0
	scale_launch_x1 = x1


# Door 9: clear every scale effect and restore normal size (called
# from apply_level and reset_state).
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


# Door 9: resize the hero, keeping the anchor fixed (feet for
# vertical growth, left edge for C, centre otherwise) and resizing
# the collision shape to match (draw == collision). D9-30b (29 Nov
# 2026): a SHRINK is always centre-anchored (centre-x + feet
# fixed), regardless of the growth anchor -- the official C ledge
# shrink (f2167-2172) shows the left edge moving right, not fixed,
# and a left-anchored shrink on the 220 px ledge would pull the
# 235 px body off into the pit (he can never be fully over a
# ledge narrower than his body). The growth anchor is untouched.
func _resize_scale(new_pw: float, new_ph: float) -> void:
	var feet := global_position.y + ph * 0.5
	var left := global_position.x - pw * 0.5
	var cx := global_position.x
	pw = new_pw
	ph = new_ph
	var a := "centre" if _scale_shrinking else scale_anchor
	if a == "feet":
		global_position.y = feet - ph * 0.5
		global_position.x = cx
	elif a == "left":
		global_position.x = left + pw * 0.5
		global_position.y = feet - ph * 0.5
	else:
		global_position.x = cx
		global_position.y = feet - ph * 0.5
	if _scale_shape != null and _scale_shape.shape is RectangleShape2D:
		(_scale_shape.shape as RectangleShape2D).size = Vector2(pw, ph)


# Door 9: advance the active scale effect one physics frame.
# Growth continues after leaving the pad until the cap is reached
# (D9-14(b)); shrink-on-jump shrinks toward normal at the shrink
# rate (D9-22). Called from _physics_process before move_and_slide.
func _scale_step(delta: float) -> void:
	if _scale_shrinking:
		var step := scale_shrink_rate * delta
		var npw := maxf(pw - step, _base_pw)
		var nph := maxf(ph - step, _base_ph)
		# Width shrinks toward the centre, height toward the feet
		# (both keep the feet planted -- see _resize_scale).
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
				var nph := ph + scale_rate_h * delta
				if scale_cap_h >= 0.0:
					nph = minf(nph, scale_cap_h)
				_resize_scale(pw, nph)
		"grow_uniform":
			if scale_cap_h < 0.0 or ph < scale_cap_h:
				var nph := ph + scale_rate * delta
				if scale_cap_h >= 0.0:
					nph = minf(nph, scale_cap_h)
				# Width follows the height at ~0.85x (B win: w130
				# at h159, 360-space).
				var npw := _base_pw + 0.85 * (nph - _base_ph)
				if scale_cap_w >= 0.0:
					npw = minf(npw, scale_cap_w)
				_resize_scale(npw, nph)
		"stretch_horizontal":
			if scale_cap_w < 0.0 or pw < scale_cap_w:
				var npw := pw + scale_rate_w * delta
				if scale_cap_w >= 0.0:
					npw = minf(npw, scale_cap_w)
				_resize_scale(npw, ph)
		"shrink":
			if scale_cap_h >= 0.0 and ph > scale_cap_h:
				var nph := ph + scale_rate_h * delta
				nph = maxf(nph, scale_cap_h)
				# Width shrinks with the height (tiny 3x7 at cap).
				var npw := _base_pw * nph / _base_ph
				_resize_scale(npw, nph)
		"grow":
			if scale_cap_h >= 0.0:
				# Height-led (E upper): width stays normal.
				if ph < scale_cap_h:
					var nph := ph + scale_rate * delta
					_resize_scale(pw, minf(nph, scale_cap_h))
			elif scale_cap_w >= 0.0:
				# Width-led (E lower): height grows slightly with
				# the width (~7 px per 258 px of width, 720-space),
				# anchored to the NORMAL height -- D9-33. Anchoring
				# to the trigger height leaves the hero at ph ~21
				# at full width when he triggers while tiny (the
				# E route: shrink pad first), so the ph > 41
				# jump-shrink never fires. Anchored to normal,
				# ph ~46 at the cap and ~44 at w198, where the
				# official jump-shrink fires (f7640-7650). The
				# one-frame snap from tiny to ~39 on trigger is a
				# known minor visual artifact of this anchor.
				if pw < scale_cap_w:
					var npw := pw + scale_rate_w * delta
					npw = minf(npw, scale_cap_w)
					var nph := _base_ph + (npw - _base_pw) * 7.0 / 258.0
					_resize_scale(npw, nph)


# Called by the builder with the level background colour + palette id.
# The outline gate uses the PALETTE (rev. 4.4, S-2): only palettes
# 13/20/30/35/40 get the outline. palette_idx < 0 falls back to the
# background luminance (the old behaviour) for callers that pass no id.
func set_background(bg: Color, palette_idx: int = -1) -> void:
	if palette_idx >= 0:
		_dark_bg = palette_idx in OUTLINE_PALETTES
	else:
		_dark_bg = _rel_luminance(bg) < OUTLINE_LUM_THRESHOLD
	queue_redraw()


static func _rel_luminance(c: Color) -> float:
	var r := _lin(c.r)
	var g := _lin(c.g)
	var b := _lin(c.b)
	return 0.2126 * r + 0.7152 * g + 0.0722 * b


static func _lin(c: float) -> float:
	if c <= 0.04045:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


func _ready() -> void:
	_ensure_action("move_left", [KEY_LEFT, KEY_A])
	_ensure_action("move_right", [KEY_RIGHT, KEY_D])
	_ensure_action("jump", [KEY_SPACE, KEY_UP, KEY_W])


func _ensure_action(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if InputMap.action_get_events(action).is_empty():
		for k in keys:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


func reset_state() -> void:
	_jump_prev = false
	jump_started_this_frame = false
	run_phase = 0.0
	facing = 1
	_squash = 0.0
	# Door 13 D13: a death mid-flip must not leave a stale flip
	# (a flipped hero respawning on the floor would fall up).
	gravity_flipped = false
	up_direction = Vector2(0, -1)
	# Door 26 D26: a death on an invert level must not leave the
	# hero upright (he would fall down forever); restore the
	# permanent inversion.
	if invert_enabled:
		gravity_flipped = true
		up_direction = Vector2(0, 1)
	# Door 9: a death mid-growth must not leave a stale scale
	# effect (a giant from before the death must not survive).
	_reset_scale()
	# D7-D2: a death mid-launch must not leave a stale launch armed.
	_launching = false
	_launch_left = 0.0
	_launch_end = false
	launch_vx_cap = 0.0
	# Door 24: a death mid-charge must not leave a stale charge
	# armed (a retry could launch the hero without a press).
	_var_charging = false
	_var_charge_t = 0.0
	_var_last_vy0 = 0.0
	_var_bounce_armed = false
	_var_bounce_just_fired = false
	# Door 28: death/respawn clears thrust + exhaust (jetpack
	# itself stays active, velocity zeroed by the retry).
	jetpack_thrusting = false
	_jet_exhaust.clear()
	_jet_spawn_t = 0.0


func feet_pos() -> Vector2:
	return global_position + Vector2(0, ph * 0.5)


# Door 15 D15-1 (02 Dec 2026): the effective horizontal input
# direction RIGHT NOW (-1/0/+1), WITHOUT consuming the jump edge
# and without moving anything. Mirrors the dir computation in
# _physics_process (override branch, else keyboard + touch with
# controls_inverted) so the runtime can steer the hero during the
# wrap gap while the player's physics is frozen (the gap drift:
# dir * run_speed * gap, bound +-48 px, spec §7 D15-1).
func input_dir() -> int:
	var dir := 0
	if input_override != -2:
		dir = input_override
	else:
		dir = int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left"))
		if touch_right:
			dir += 1
		if touch_left:
			dir -= 1
		if controls_inverted:
			dir = -dir
		dir = clampi(dir, -1, 1)
	return dir


func player_rect() -> Rect2:
	return Rect2(global_position - Vector2(pw * 0.5, ph * 0.5), Vector2(pw, ph))



# FIX-ROUND-4 CYCLE 1 (scratch): the live tilt (deg, absolute) of the
# lever_swing bar the hero stands on, from the previous frame's slide
# collisions; -1.0 when not standing on a swing bar. The collider is
# the bar's StaticBody2D child (non-carrying scratch bars), so the
# TTPlatform is reached via the collider's parent; the Animatable
# direct-collider case is kept for robustness.
func _d20_swing_floor_tilt() -> float:
	if not is_on_floor():
		return -1.0
	for i in range(get_slide_collision_count()):
		var col: KinematicCollision2D = get_slide_collision(i)
		if col.get_normal().y < -0.5:
			var fb: Object = col.get_collider()
			var plat: TTPlatform = null
			if fb is TTPlatform:
				plat = fb as TTPlatform
			elif fb is StaticBody2D and (fb as Node).get_parent() is TTPlatform:
				plat = (fb as Node).get_parent() as TTPlatform
			if plat != null and plat.kind == "lever_swing" and not plat.d20_sw_hubs_only:
				return absf(plat.d20_live_angle())
	return -1.0


func _physics_process(delta: float) -> void:
	var dir := 0
	var want_jump := false
	var held := false
	if input_override != -2:
		dir = input_override
		want_jump = jump_override_edge
		jump_override_edge = false
		# Door 24: the override driver can hold the button for the
		# charge law via jump_override_held.
		held = jump_override_held
	else:
		dir = int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left"))
		if touch_right:
			dir += 1
		if touch_left:
			dir -= 1
		# D7-D1: reversed controls -- flip the input direction here,
		# before clampi. Keyboard, touch buttons and the autopilot's
		# actions/props drives all flow through this branch, so all of
		# them invert together. The input_override branch above is a
		# direct direction, NOT an input, and is never inverted.
		if controls_inverted:
			dir = -dir
		dir = clampi(dir, -1, 1)
		# Door 21 D21 (06 Dec 2026): lift-push hold -- the runtime
		# forces dir 0 while the lift pushes (L105).
		if d21_push_hold:
			dir = 0
		held = Input.is_action_pressed("jump") or touch_jump
		want_jump = held and not _jump_prev
		_jump_prev = held
	if dir != 0:
		facing = dir
	# Door 28 D28-12: held jump is thrust, never a jump impulse
	# (grounded or airborne); the frozen jump chain is inert.
	if jetpack_enabled:
		want_jump = false
		jetpack_thrusting = held
	# Instant start/stop: velocity.x IS the target, every frame.
	# Door 12 D12: while airborne in flap mode the horizontal cap
	# is the fly speed (205), not the run speed (243); on a perch
	# the hero still runs at 243.
	var spd := run_speed
	if flap_enabled and not is_on_floor():
		spd = flap_fly_speed
	# Door 28: airborne (or thrust-lifting) horizontal cap is the
	# fly speed; grounded run without thrust stays frozen 243.
	if jetpack_enabled and (not is_on_floor() or held):
		spd = jetpack_fly_speed
	# Door 16 D16-10: the zone-launch vx cap bounds the horizontal
	# speed while launching (the L078 launch drifts at ~120 px/s).
	if _launching and launch_vx_cap > 0.0:
		spd = minf(spd, launch_vx_cap)
	velocity.x = float(dir) * spd
	# FIX-ROUND-4 CYCLE 1 (scratch): swing-scoped speed law. On a
	# lever_swing floor the run speed is scaled by cos(|tilt|) of
	# the bar's LIVE (logical) tilt: 243 * cos(30 deg) = 210.4 px/s
	# on the bottom run (tilt 30), 243 on the top run (tilt 0).
	# Scoped to swing floors only (tilt >= 0); every other level
	# keeps the plain run speed. NOTE: the bars never physically
	# rotate (node rotation stays 0, measured), so the floor is
	# flat and horizontal ground speed equals velocity.x here --
	# the cos factor is what lands the bottom run in 200-214.
	var _sw_tilt := _d20_swing_floor_tilt()
	if dir != 0 and _sw_tilt >= 0.0:
		velocity.x = float(dir) * spd * cos(deg_to_rad(_sw_tilt))
	# D20-BOOST: while the square-exit boost lasts, add the
	# captured surface horizontal velocity (the controller
	# would otherwise cap it at 243 and kill the boost).
	if _d20_boost_left > 0.0:
		velocity.x += _d20_boost_vx
		_d20_boost_left -= delta
		if is_on_floor():
			_d20_boost_left = 0.0
			_d20_boost_vx = 0.0
	var was_air := not is_on_floor()
	# D7-D2: super-launch -- while launching, gravity is suspended and
	# velocity.y stays at the launch velocity (constant-velocity fast
	# rise). The final frame is clamped so the total rise is exactly
	# launch_rise, then velocity.y is released to 0 after the move.
	if _launching:
		# Door 26 D26: signed step so a DOWNWARD launch (invert
		# jump, velocity.y > 0) advances the same as an upward one;
		# the upward case is unchanged (-v == absf(v) for v < 0).
		var step := absf(velocity.y) * delta
		if step >= _launch_left:
			velocity.y = signf(velocity.y) * _launch_left / delta
			_launch_left = 0.0
			_launching = false
			_launch_end = true
			launch_vx_cap = 0.0
		else:
			_launch_left -= step
	elif jetpack_enabled:
		# Door 28 D28-12 flight envelope: gravity 2000, thrust
		# 4000 (net -2000 held), caps -320/+270. Instant
		# horizontal cap above (within 2 frames by construction).
		var acc := jetpack_gravity \
			- (jetpack_thrust_accel if held else 0.0)
		velocity.y = clampf(velocity.y + acc * delta,
			-jetpack_max_rise, jetpack_max_fall)
		# Exhaust: 2-4 dark dots trailing below-behind.
		if held:
			_jet_spawn_t -= delta
			if _jet_spawn_t <= 0.0:
				_jet_spawn_t = 0.045
				_jet_exhaust.append([
					Vector2(-float(facing) * 9.0, 10.0),
					Vector2(-float(facing) * 40.0, 150.0), 0.35])
				while _jet_exhaust.size() > 4:
					_jet_exhaust.pop_front()
		for i in range(_jet_exhaust.size() - 1, -1, -1):
			var pt: Array = _jet_exhaust[i]
			pt[2] = float(pt[2]) - delta
			pt[0] = (pt[0] as Vector2) + (pt[1] as Vector2) * delta \
				- velocity * delta * 0.55
			if float(pt[2]) <= 0.0:
				_jet_exhaust.remove_at(i)
	else:
		if gravity_flipped:
			# Door 13 D13: flipped gravity pulls UP at the frozen
			# rate; the rise is capped at rise_speed_px_s (900),
			# never at the fall terminal (the fall cap applies
			# only to the flip-down fall, below).
			velocity.y = maxf(velocity.y - gravity * delta, -gravity_flip_rise_cap)
		else:
			# Door 8 D8-12 (29 Nov 2026): door-wide fall gravity -- on
			# D08 levels (fall_gravity > 0) a FALLING hero (velocity.y >
			# 0) falls at fall_gravity (1950) instead of the frozen 3110;
			# the jump RISE (velocity.y <= 0) always uses the frozen
			# gravity, so the rise stays ~52 px. fall_gravity == 0 means
			# a non-D08 level: frozen gravity for both rise and fall.
			var g := var_jump_g if var_jump_enabled else gravity
			if not var_jump_enabled and fall_gravity > 0.0 and velocity.y > 0.0:
				g = fall_gravity
			velocity.y = minf(velocity.y + g * delta, max_fall)
	# Door 7 (28 Nov 2026): a jump from a rideable spring (ferry /
	# glider) uses the spring's launch_velocity (1093 for D07,
	# Cycle 2 calibration) instead of the frozen jump (570). The floor body is the platform the hero
	# stands on (previous frame's move); the player reads it here,
	# so there is no cross-node flag timing to get stale. Contact
	# springs (static/piston/column/hanging) launch on contact in
	# platform_node.gd and never reach this branch (the hero is
	# already airborne when he would jump).
	var spring_launch := 0.0
	var d20_sq_vy := 0.0
	var d20_sq_vx := 0.0
	if is_on_floor():
		# Godot 4 has no get_floor_body(); use the last
		# move_and_slide collisions and pick the upward-normal one
		# (the autopilot's _floor_body pattern).
		for i in range(get_slide_collision_count()):
			var col: KinematicCollision2D = get_slide_collision(i)
			if col.get_normal().y < -0.5:
				var floor_body := col.get_collider()
				if floor_body is TTPlatform:
					var plat := floor_body as TTPlatform
					if plat.kind == "spring" and (plat.spring_subtype == "ferry" or plat.spring_subtype == "glider"):
						spring_launch = plat.spring_launch_velocity
					elif plat.kind == "lever_square":
						# D20-BOOST: the square's surface velocity
						# at the hero's feet (set by the platform
						# each frame) -- vy added to velocity.y
						# on jump, vx carried for 0.6 s.
						d20_sq_vy = plat.d20_surface_vy
						d20_sq_vx = plat.d20_surface_vx
				break
	# Door 24 D24: a jump press starts the CHARGE; the edge is
	# swallowed so the frozen jump chain ignores it (a second press
	# while already charging is swallowed too -- it must not fire a
	# frozen jump mid-charge). The launch happens in the charge
	# update below (on release or at full charge).
	if var_jump_enabled and want_jump and is_on_floor():
		if not _var_charging:
			_var_charging = true
			_var_charge_t = 0.0
		want_jump = false
	if want_jump and gravity_flip_enabled:
		# Door 13 D13: a jump TOGGLES gravity -- grounded or
		# mid-air, player-timed (the flip is available mid-air:
		# A att4 flips while falling). Up-flip: the frozen
		# impulse (-570); the flipped gravity then accelerates
		# the rise to the 900 cap (gravity branch above).
		# Down-flip: the mirrored impulse (+570); frozen
		# gravity + terminal 600 bring him back down. This
		# branch runs BEFORE the grounded-jump branch: on a
		# flip level a jump is ALWAYS a flip, never a plain jump.
		gravity_flipped = not gravity_flipped
		up_direction = Vector2(0, 1) if gravity_flipped else Vector2(0, -1)
		velocity.y = jump_velocity if gravity_flipped else -jump_velocity
		jump_started_this_frame = true
		TTAudio.play_jump()
	elif want_jump and invert_enabled and not _launching:
		# Door 26 D26-12: the inverted jump is a DOWNWARD launch
		# (67 px at 300 px/s, constant velocity, then flipped
		# gravity returns the hero to the stance line: airtime
		# ~0.43 s, travel ~105 px). Grounded OR mid-air: the L128
		# descent chains mid-air jumps (D12 flap precedent). The
		# jump frame itself already moves one step (INV_LAUNCH_V *
		# delta) without passing through the launch branch, so
		# charge it here (D9 launch_rise precedent) for exactly 67.
		jump_started_this_frame = true
		d26_jump_armed = true
		velocity.y = INV_LAUNCH_V
		_launching = true
		_launch_left = INV_LAUNCH_RISE - INV_LAUNCH_V * delta
		_launch_end = false
		TTAudio.play_jump()
	elif want_jump and climb_shaft_zone and not _launching:
		# Door 21 D21 (06 Dec 2026): climb-shaft rise (L102) --
		# a constant-velocity 48-px rise at climb_speed_px_s
		# (300 normal, 462 NM), replacing the frozen jump.
		# Grounded or airborne: the autopilot pulses jumps and
		# each tap is one 48-px rise, chaining the shaft climbs.
		jump_started_this_frame = true
		start_zone_launch(-climb_speed_px_s, 48.0, 0.0)
		TTAudio.play_jump()
	elif want_jump and is_on_floor():
		# Door 9 D9-22/D9-28a/D9-30: jumping while enlarged shrinks
		# toward normal at 1560 px/s -- but ONLY when the hero is
		# TALL (ph > 41) AND the active scale record has
		# shrink_on_jump true (spec §7). A merely-WIDE hero
		# (stretch_horizontal, ph 39) does NOT shrink on a floor
		# jump: the C hero jumps from the panel wide and stays
		# wide through the re-jump climb (D9-25, constant w121),
		# and the D hero stays wide through the block climb
		# (D9-28a). A tall hero (A/B/E, ph > 41) shrinks as
		# observed. The shrink starts this frame -- the jump
		# still rises with the current size.
		if scale_is_enlarged() and scale_shrink_on_jump \
				and ph > _base_ph + 2.0:
			_scale_shrinking = true
		jump_started_this_frame = true
		# D20-BOOST: carry the square's surface horizontal
		# velocity for 0.6 s of airtime.
		if d20_sq_vx != 0.0:
			_d20_boost_vx = d20_sq_vx
			_d20_boost_left = 0.6
		if spring_launch > 0.0:
			# D7 recheck fix round 1 (M3): this branch runs AFTER
			# gravity was applied this frame (line ~223), so the
			# velocity set here IS the first move — compensate the
			# other way from contact launches: -(1093 - g*dt/2) =
			# -1067.08 px/s, rise 192.1 px (official 192-196).
			# The old -1090 rose 200.2 px.
			velocity.y = -(spring_launch - gravity * delta * 0.5)
			TTAudio.play_jump()
		elif scale_launch_velocity > 0.0 \
				and global_position.x >= scale_launch_x0 \
				and global_position.x <= scale_launch_x1:
			# Door 9 D9-24 (E climb launch): jumping from the lower
			# floor inside launch_x launches at -1140 px/s
			# (~200 px rise) instead of the frozen jump.
			velocity.y = -scale_launch_velocity
			TTAudio.play_jump()
		else:
			# Door 12 D12: on a flap level even a grounded jump
			# uses the flap velocity (-620, rise 62) -- the flap
			# IS the jump in these levels.
			if flap_enabled:
				velocity.y = -flap_velocity
			else:
				# D20-BOOST: a jump from a lever_square adds the
				# square's surface vertical velocity (negative =
				# upward) to the frozen jump.
				velocity.y = jump_velocity + d20_sq_vy
			TTAudio.play_jump()
			if launch_rise > 0.0:
				_launching = true
				# The jump frame itself already rises one step
				# (-jump_velocity * delta) without passing through the
				# launch branch above, so charge it here -- otherwise the
				# total rise overshoots by exactly one step (measured
				# 434.7 px instead of 388 on the first runtime probe).
				_launch_left = launch_rise + jump_velocity * delta
	elif want_jump and flap_enabled:
		# Door 12 D12: unlimited mid-air flaps -- no ground check,
		# no flap limit, no rate limit (apex_interval is descriptive
		# only, M9). Each flap is one frozen-jump impulse (-620).
		velocity.y = -flap_velocity
		jump_started_this_frame = true
		TTAudio.play_jump()
	elif want_jump and not is_on_floor() and scale_mode == "stretch_horizontal" and pw > 100.0:
		# Door 9 D9-25 (C bounce): a wide hero can re-jump mid-air;
		# each re-jump gives the frozen ~57 px rise. Chained
		# re-jumps reproduce the progressively higher apexes.
		velocity.y = jump_velocity
		jump_started_this_frame = true
		TTAudio.play_jump()
	# Door 9: advance growth/shrink before the move (the shape
	# resize must be in place when move_and_slide runs).
	_scale_step(delta)
	# Door 24 D24: variable-jump charge + launch. Runs after the
	# frozen jump chain so the launch velocity is final, and before
	# fall_vy is read so the landing block sees the launch.
	if var_jump_enabled and _var_charging:
		if not is_on_floor():
			# Walked off a ledge while charging: cancel, no launch.
			_var_charging = false
			_var_charge_t = 0.0
		elif not held:
			# Released: launch at the current ramp value.
			var t: float = clampf(_var_charge_t / VAR_CHARGE_MAX_S, 0.0, 1.0)
			var vy0: float = var_jump_vy0_tap + (var_jump_vy0_max - var_jump_vy0_tap) * t
			velocity.y = vy0
			_var_last_vy0 = vy0
			_var_bounce_armed = true
			_var_charging = false
			_var_charge_t = 0.0
			jump_started_this_frame = true
			_squash = 0.0
			TTAudio.play_jump()
		else:
			_var_charge_t += delta
			if _var_charge_t >= VAR_CHARGE_MAX_S:
				# Full charge: launch at vy0_max.
				velocity.y = var_jump_vy0_max
				_var_last_vy0 = var_jump_vy0_max
				_var_bounce_armed = true
				_var_charging = false
				_var_charge_t = 0.0
				jump_started_this_frame = true
				_squash = 0.0
				TTAudio.play_jump()
	var fall_vy := velocity.y
	move_and_slide()
	# Door 13 D13: the level-top surface (y52) caps the rise -- the
	# hero stands upside-down on it (feet 91) when no bar/band
	# underside stops him first. The top is not a body, so the
	# clamp holds him there (velocity zeroed; gravity re-pulls him
	# up next frame and the clamp re-holds him). The clamp never
	# fires on a non-flip level (gravity_flipped is false there).
	# Door 26 D26: the y52 clamp does not apply on invert levels --
	# rising off the top is death (the runtime's top-death check).
	if gravity_flipped and not invert_enabled and global_position.y - ph * 0.5 < 52.0:
		global_position.y = 52.0 + ph * 0.5
		if velocity.y < 0.0:
			velocity.y = 0.0
	if _launch_end:
		velocity.y = 0.0
		_launch_end = false
	if was_air and is_on_floor() and fall_vy > 200.0:
		_squash = 1.0
		TTAudio.play_land()
		# Door 24 D24: auto-bounce (MEASURED §4.1). Landing with the
		# button still held re-launches immediately at the last
		# launch vy0 (dwell 0). The velocity is set after
		# move_and_slide, so the hero never stands a frame.
		# Fix round cycle 1 (10 Dec 2026, MED-1): (a) re-arm here
		# so each bounce re-arms the next (the ledge-disarm below
		# used to clear the arm one frame after every bounce, so
		# the bounce was one-shot); (b) set velocity.y to
		# _var_last_vy0 - 40.0 (one g*delta step): the next
		# frame's gravity (+40 px/s at 60 fps) brings it back to
		# _var_last_vy0, so the bounce rise equals the launch
		# rise (the uncompensated bounce was 29 px short);
		# (c) set _var_bounce_just_fired so the ledge-disarm
		# below skips the frame after the bounce.
		if var_jump_enabled and _var_bounce_armed and held:
			velocity.y = _var_last_vy0 - 40.0
			_var_bounce_armed = true
			_var_bounce_just_fired = true
			jump_started_this_frame = true
			_squash = 0.0
			TTAudio.play_jump()
		elif var_jump_enabled and is_on_floor():
			_var_bounce_armed = false
	# Door 24 D24: walking off a ledge (was on the floor, now
	# airborne, no jump this frame) disarms the auto-bounce -- the
	# hero was not jumping. (is_on_floor() is fresh here, after
	# move_and_slide.) Fix round cycle 1 (MED-1): the frame after
	# a bounce looks exactly like walking off a ledge (was_air is
	# false -- the floor state persists from the landing move --
	# and the hero is airborne), so the disarm must skip it when
	# _var_bounce_just_fired is set; the flag clears itself here.
	if var_jump_enabled and not was_air and not is_on_floor() and not jump_started_this_frame:
		if not _var_bounce_just_fired:
			_var_bounce_armed = false
		_var_bounce_just_fired = false
	if _squash > 0.0:
		_squash = maxf(0.0, _squash - delta / 0.12)
	if is_on_floor() and absf(velocity.x) > 10.0:
		run_phase += delta * absf(velocity.x) * 0.055
	queue_redraw()


# Squash mapping (DRAW-ONLY): scales the silhouette around the feet
# line so the feet stay planted; the collision shape never changes.
func _map(p: Vector2) -> Vector2:
	var feet_y := ph * 0.5
	return Vector2(p.x * _sq_x, feet_y + (p.y - feet_y) * _sq_y)


func _draw() -> void:
	# Drawn silhouette matches the collision rect (pw x ph, centre
	# origin, feet at +ph/2) at rest: head top touches -ph/2, feet
	# touch +ph/2, torso/head inside the rect width. During the run
	# cycle the legs swing past the rect sides (draw-only; the
	# collision rect never changes) so distinct leg-spread poses are
	# visible in screenshots.
	_sq_x = 1.0 + 0.22 * _squash
	_sq_y = 1.0 - 0.18 * _squash
	# Door 13 D13: upside-down on the ceiling -- rotate the pose
	# 180 degrees around the body centre (draw-only; the collision
	# rect never changes). Reset after the pose so later draws
	# (skins are inside _draw_pose) are unaffected.
	if gravity_flipped:
		draw_set_transform(Vector2.ZERO, PI, Vector2.ONE)
	# Outline pass: white on dark backgrounds (as before), and a dark
	# outline for light skins (GHOST/GOLD) on light backgrounds, so a
	# pale hero never vanishes into a pale level.
	if _dark_bg:
		_draw_pose(OUTLINE_COL, 1.5)
	elif _rel_luminance(_skin_body) > 0.6:
		_draw_pose(Color(0.10, 0.10, 0.18), 1.5)
	_draw_pose(_skin_body, 0.0)
	if gravity_flipped:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_pose(col: Color, grow: float) -> void:
	var feet_y := ph * 0.5
	# Door 9: the pose stretches with the hero (sx = pw/15, sy =
	# ph/39); the head radius stays near-normal (the official's
	# stretched hero keeps a small head on a long body).
	var sx := pw / _base_pw
	var sy := ph / _base_ph
	var head_k := clampf(minf(sx, sy), 0.3, 2.0)
	var head_r := 6.0 * head_k + grow
	var head_c := _map(Vector2(0, -feet_y + 6.0 * head_k))
	var swing := 0.0
	var air := not is_on_floor()
	if air:
		swing = 7.0 * sx
	elif absf(velocity.x) > 10.0:
		swing = sin(run_phase) * 8.0 * sx
	var hip_l := _map(Vector2(-3.0 * sx, 5.0 * sy))
	var hip_r := _map(Vector2(3.0 * sx, 5.0 * sy))
	var foot_l: Vector2
	var foot_r: Vector2
	if air:
		foot_l = _map(Vector2(-7.0 * sx, feet_y - 2.5))
		foot_r = _map(Vector2(6.0 * sx, feet_y - 4.5))
	else:
		foot_l = _map(Vector2(-3.0 * sx + swing, feet_y))
		foot_r = _map(Vector2(3.0 * sx - swing, feet_y))
	_draw_leg(hip_l, foot_l, col, (4.0 + grow * 2.0) * head_k)
	_draw_leg(hip_r, foot_r, col, (4.0 + grow * 2.0) * head_k)
	# Door 28: jetpack pack block on the back (draw-only,
	# <=10x16, trap colour) + exhaust dots while thrusting.
	if jetpack_enabled and grow == 0.0:
		var pack_c := _map(Vector2(-float(facing) * 9.0, 1.0 * sy))
		draw_rect(Rect2(pack_c - Vector2(4.0, 7.0), Vector2(8.0, 14.0)),
			jetpack_pack_col)
		for pt in _jet_exhaust:
			draw_circle(pt[0], 2.5, Color(0, 0, 0))
	var torso_tl := _map(Vector2(-5.0 * sx, -8.0 * sy))
	var torso_br := _map(Vector2(5.0 * sx, 6.0 * sy))
	var torso := Rect2(torso_tl, torso_br - torso_tl).grow(grow)
	draw_rect(torso, col)
	var shoulder := _map(Vector2(0, -4.0 * sy))
	var hand := _map(Vector2(facing * 6.0 * sx - swing * 0.6, 3.0 * sy))
	draw_line(shoulder, hand, col, (3.0 + grow * 2.0) * head_k)
	draw_circle(head_c, head_r, col)
	# Skin shape extras (DRAW-ONLY, accent colour, inside the hero
	# silhouette; the outline pass above must not draw them, so they
	# only render on the body pass, grow == 0).
	if grow == 0.0:
		if _skin_shape == "stripe":
			var s1 := _map(Vector2(-5.0 * sx, -1.0 * sy))
			var s2 := _map(Vector2(5.0 * sx, -1.0 * sy))
			draw_line(s1, s2, _skin_accent, 2.5 * head_k)
		elif _skin_shape == "cap":
			var cap_c := _map(Vector2(0, -feet_y + 4.0 * head_k))
			draw_arc(cap_c, head_r - 1.0, PI * 1.05, PI * 1.95, 12, _skin_accent, 3.0 * head_k, true)
			draw_line(_map(Vector2(-6.0 * sx, -feet_y + 5.0 * head_k)), _map(Vector2(6.0 * sx, -feet_y + 5.0 * head_k)), _skin_accent, 2.5 * head_k)
		elif _skin_shape == "horns":
			var hl := PackedVector2Array([_map(Vector2(-6.0 * sx, -feet_y + 7.0 * head_k)), _map(Vector2(-4.0 * sx, -feet_y + 1.0 * head_k)), _map(Vector2(-2.0 * sx, -feet_y + 7.0 * head_k))])
			var hr := PackedVector2Array([_map(Vector2(2.0 * sx, -feet_y + 7.0 * head_k)), _map(Vector2(4.0 * sx, -feet_y + 1.0 * head_k)), _map(Vector2(6.0 * sx, -feet_y + 7.0 * head_k))])
			draw_colored_polygon(hl, _skin_accent)
			draw_colored_polygon(hr, _skin_accent)


# Legs are drawn all the way to the foot point: Godot's draw_line
# has FLAT ends (no round cap), so the old "stop half a line-width
# short" trick ended every leg 2px above the foot point and the hero
# visibly floated 2px above every floor (measured 24 Nov 2026:
# feet=480 vs floor 482 in the L001 shot). A flat-ended line ends
# exactly at its endpoint, so drawing to the foot point lands the
# foot bottom on the collision rect's bottom edge with no overshoot
# at rest (legs are vertical then); mid-stride the flat end can dip
# ~1px below the foot point at the extreme swing, which is the
# planted foot, not a float.
func _draw_leg(hip: Vector2, foot: Vector2, col: Color, width: float) -> void:
	draw_line(hip, foot, col, width)
