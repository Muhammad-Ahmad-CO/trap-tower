class_name TTHazard
extends Node2D

# ONE generic trap interpreter. Behaviour comes only from the declarative
# level dict: trigger_x/delay gating, pop-up period/phase/on_time, saw
# path/swing, hanging-pillar drop trigger or periodic cycle. No hidden timers.
# Node sits at origin; all drawing uses level-space coordinates.
# dotted_line is a visual warning only and never kills.

var htype := "spikes"
var rect := Rect2()
var trap_col := Color.WHITE
var dir := "up"
var radius := 30.0
var period := 0.0
var phase := 0.0
var on_time := 0.0
var has_period := false
var trigger_x := 0.0
var has_trigger := false
# D7-8 (Door 7, 28 Nov 2026): `retract_trigger_x` (spikes only) —
# the INVERSE of trigger_x. The teeth are ON at spawn/respawn and
# retract latched OFF when the hero centre-x first crosses it (the
# B P3 strip, L032: retracts mid-jump over gap 2, 0.27-0.43 s before
# landing). Latched OFF until respawn. Mirrors
# tools/check_levels.py _check_hazard.
var retract_trigger_x := 0.0
var has_retract_trigger := false
var retracted := false
# Door 15 D15-2/D15-3 (02 Dec 2026): `exit_bottom` (spikes only)
# -- the teeth are DOWN at spawn and fire (pop up) on a bottom
# screen-edge wrap event, driven by the runtime via
# fire_exit_bottom() (the hazard never self-fires: no hero-x
# latch reads this field). Two forms: a WINDOW {trigger:
# "exit_bottom", x_min, x_max, delay_s} (fires when a bottom exit
# has centre-x inside the window; L071 slide + spikes) or a
# WRAP-COUNT {trigger: "exit_bottom", wrap_count, delay_s}
# (fires on the Nth bottom wrap of the attempt; L073 teeth +
# bottom strip). `delay_s` lives INSIDE `exit_bottom` and is NOT
# the schema `delay` field (MIN_DELAY 0.25 s does not apply to
# it). Latched ON until respawn (reset_state). Mirrors
# tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard -- the three must
# never drift.
var has_exit_bottom := false
var exit_bottom_is_window := false
var exit_bottom_x_min := 0.0
var exit_bottom_x_max := 0.0
var exit_bottom_wrap_count := 0
var exit_bottom_delay := 0.0
# Door 15 D15 (02 Dec 2026, fix round, DESIGN-SPEC rev. 4.1 §6/§7):
# `floor_wave` (L074 floor segments only) -- the spikes start DOWN
# (non-lethal, red outline trapezoids only) at load and rise when
# armed (arming is slaved to P2's retract + delay_s, driven by the
# runtime via arm_floor_wave()). `approach_trigger` (L075 bar-5
# strip) -- fires on a RIGHTWARD approach into the zone on bar 5
# (MODEL, direction-gating UNPROVEN). `stand_trigger` (L075 bar-4
# strip) -- fires after a ~0.20 s STAND in the zone, never on
# run-speed crossings. All three are spikes only. Mirrors
# tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard -- the three must
# never drift.
var has_floor_wave := false
var floor_wave_delay := 0.0
var floor_wave_duration := 2.0
var _fw_armed := false
var _fw_start := -1.0  # elapsed time the rise starts (arm + delay)
var has_approach_trigger := false
var approach_x := 0.0
var approach_dir := "right"
var approach_feet_min := 0.0
var approach_feet_max := 0.0
var has_stand_trigger := false
var stand_x_min := 0.0
var stand_x_max := 0.0
var stand_feet_y := 0.0
var stand_dwell := 0.20
var _stand_t := 0.0
# Door 18 D18-1 (03 Dec 2026): `saw_column` / `square_saw`
# (L090 only) + the optional spikes `appear_trigger` (L089 SG
# only). The column is a rigid translating column of 5 discs:
# it enters at enter_at_s, sweeps at `speed` until accel_at_s,
# then at speed2, and NEVER despawns. The square saw is a
# rotating square, hidden outside [appear_at_s, disappear_at_s].
# Both are STAGE events (stage_elapsed, not the attempt clock --
# the pop_blocks_s precedent). The appear trigger hides a spike
# strip until the hero's feet cross feet_y downward; it then
# rises to full height within APPEAR_RISE_S (draw + kill scale
# together). The SG teeth are gap-masked by the live rise-slab
# rects (set by the runtime each frame via set_d18_slab_rects):
# a tooth column whose centre x lies within a slab's live x-span
# neither draws nor kills (the official's teeth live only in the
# gaps [326,350] / [542,594] / [786,834] / [1026,1046]).
const APPEAR_RISE_S := 0.2
var saw_col_x0 := 0.0
var saw_col_y_centres: Array = []
var saw_col_enter := 0.0
var saw_col_speed := 0.0
var saw_col_speed2 := 0.0
var saw_col_accel := 0.0
var saw_col_dir := 1.0  # +1 normal (sweeps right); nightmare sets -1 via sweep_dir
var sq_size := 0.0
var sq_period := 0.0
var sq_appear := 0.0
var sq_disappear := 0.0
var has_appear_trigger := false
var appear_feet_y := 0.0
var _appear_armed := false
var _appear_t := -1.0  # elapsed time the rise started
var _appear_prev_feet_y := -1.0
var _d18_slab_rects: Array = []  # live rise_slab Rect2s (runtime)
# Door 8 D8-9 (29 Nov 2026): `retracts_with` ("shaft") -- the teeth
# retract when the W2 warp opens the shaft (L036). Driven by the
# runtime via set_retracted(), NOT by the hero-x latch above (D7-8).
# Spikes only. Mirrors tools/check_levels.py _check_hazard.
var retracts_with := ""
var delay := 0.0
# Door-9 recheck fix 1 (29 Nov 2026, F-3): `teeth_platform_colour`
# (bool, spikes only) — the Door-9 teeth are PLATFORM colour
# (#A14627), not trap colour: the official teeth sample platform
# colour on all four D09 spike hazards (DESIGN-SPEC §4, recheck
# F-3). Scoped to the four hazards that carry the field; every
# other door's teeth keep trap colour. Mirrors
# tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard.
var teeth_platform := false
# Door 26 D26: `popup` dict fields (see setup above).
var popup_mode := ""
var popup_trigger_dist := 0.0
var popup_on_time := 0.0
# Door-12 recheck fix round 2 (01 Dec 2026, R2-F2): optional
# `teeth_n` (int, spikes only) — explicit tooth count, overriding
# the shared w/14 (or h/14) divisor for THIS hazard only. The 7
# L059 side spikes carry teeth_n 3 (the official clusters are 3
# small teeth; the divisor gives 2 on h=40). Scoped to the hazards
# that carry the field; every other door's teeth keep the divisor.
# Draw-only; kills() uses the rect. Mirrors
# tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard.
# Door 15 recheck fix round 1 (G-1, 02 Dec 2026): `saw_shift` (saw
# only, L072 row) -- the five discs slide +shift_px right over
# duration_s when the hero's bottom-wrap exit centre-x falls left
# of x_max. Measured from the official video (recheck fix-round-1
# probes g1_measure.py / g1_exits.py, 15 fps t=38-81.5): the row
# sits at rest until the hero's fall column goes left of disc 4's
# rest centre x452 (720), then slides +96 px (720) over ~0.67 s
# (linear, ~143 px/s) and stays shifted until death/respawn; the
# two observed events (exits at cx 396 and 384-411, nearest
# non-shift exit 509) both fit x_max = 452, and the slide starts
# at the exit (first shifted frame 1/15 s after it). Latched per
# attempt; reset_state() clears it. Driven by the runtime via
# fire_saw_shift() from the D15 wrap event. Scoped to the hazards
# that carry the field; every other door's saws keep their own
# motion (or none). Mirrors tools/check_levels.py _check_hazard
# and godot/scripts/level_data.gd _validate_hazard (field shape
# only -- the shift is event-driven, not clocked, so the
# time-parameterised saw_centres_at mirrors keep rest positions
# by design; the live runtime gates decide the autopilot /
# crossing gates).
# `dir` (cycle 2, self-verification catch): the threshold is
# ONE-SIDED, so the mirror must FLIP it -- "exit left of x_max"
# reflects to "exit right of the mirrored x_max". Normal play
# ships dir "left" (fire iff exit_cx < x_max); nightmare mirrors
# it to dir "right" (fire iff exit_cx > x_max) with x_max 452 ->
# 828 and shift_px +96 -> -96. Shipping it as "left" without the
# flip made the NM row shift after the FIRST fall (every early
# exit is < 828) instead of at the mirrored 340-column exit --
# winnable by luck (the shifted gaps still clear), but NOT the
# true reflection. Precedent: the P1 pillar law (cx <= 80 ->
# cx >= 1200 on mirror, DESIGN-SPEC §7) and the approach_trigger
# dir flip (right -> left); the C1 directional-trigger lesson
# (platform_node.gd _trigger_fired) is the same rule: a plain
# one-sided test fires at spawn in mirrored play unless its
# sense flips with the reflection.
var has_saw_shift := false
var saw_shift_x_max := 0.0
var saw_shift_px := 0.0
var saw_shift_dur := 0.67
var saw_shift_dir := "left"
var _saw_shift_t := -1.0
var teeth_n := 0
var pitch_px := 0.0  # Door 28 pitch_px
var teeth_phase_px := 0.0  # Door 28 model round: global teeth grid phase
# Door 16 recheck fix round 1 (02 Dec 2026, rev. 4.4, R-A2): blunt-mound
# spikes (L080 bumps) — `shape: "mound"` draws a single trapezoid with a
# flat top (~18 px wide) instead of sharp triangles. "" = triangles (default).
var spike_shape := ""
# Door-12 recheck fix round 2, cycle 2 (01 Dec 2026, R2-F2): optional
# `teeth_valley_px` (float, spikes only) — valley floor of the tooth
# profile in px (720-space): the tooth is drawn as a pentagon (a
# triangle on a rectangular base strip this wide) instead of a pure
# triangle, so adjacent teeth meet at this protrusion instead of at
# the pipe edge. The official L059 clusters are a triangle wave
# with peaks ~14 px and valleys ~2-4 px (own profile probe on
# f7030/f7180); pure triangles (valley 0) measure 52 px/zone vs the
# official 78-99 even with the right count, because triangle area is
# count-invariant (0.5*h*w). Scoped to the hazards that carry the
# field (the 7 L059 side spikes, 4 px); every other door's teeth
# keep valley 0 = pure triangles. Draw-only; kills() uses the rect.
# Mirrors tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard.
# Door 15 recheck fix round 2 (02 Dec 2026, D-L075-3): optional
# `lethal_ramp_s` (float seconds, spikes only) — the kill for a
# pop-up strip is gated on a lethality ramp of this duration from
# the pop start (trigger_time + the field's own delay), NOT on the
# trigger frame. Measured from the official E1 video (fix-round-2
# probes/fr2_official_l0753.py, first-visible anchor): pop->death
# is 0.167 s central ([0.134, 0.200]) on BOTH bars -- bar-5 first
# rise f0086, death disruption f0091; bar-4 first rise f0416,
# death f0421. The old code returned the FULL strip rect from the
# trigger frame while _draw_spikes() ramped the drawn teeth over
# POP_TIME 0.1 s, so live bar-5 trig->death was 0.067 s and bar-4
# 0.017 s at the official stand position. A drawn-height-only
# ramp CANNOT fix this: the hero's body spans the strip's full
# height (feet at the base), so any partial-height lethal rect
# already intersects him -- the kill must wait for the ramp to
# complete. With lethal_ramp_s = 0.167 the drawn teeth are full
# (draw ramp 0.1 s) for the last 0.067 s before the kill lands,
# exactly the official pattern (teeth full f0089, hero intact
# through f0090, death f0091). Scoped to the hazards that carry
# the field (the 4 L073 exit_bottom strips + the 2 L075
# approach/stand strips); L071's window-form spikes carry no
# field and keep instant lethality (their D-L071-2 timing is
# carried, not re-opened). Draw-only sibling: the floor-wave
# kill already ramps (partial rect). Mirrors
# tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard.
var has_lethal_ramp := false
var lethal_ramp_s := 0.0
# Door 15 recheck fix round 2 (02 Dec 2026, D15-D7): scallop draw
# constants for the floor-wave hazards (L074 floor only). The
# official UP floor is semicircular scallops, pitch 96 px (720),
# radius 48 px (720) -- tooth-width-vs-depth fit RMS 1.4 px
# (360-space, recheck pass 2); the build drew 17 fine triangles
# per segment (pitch ~14.2 px), up to ~75 px (720) narrower at
# mid-height. Centres sit on the official global grid
# (360-space centres 10, 58, 106, 154, ... = 720-space 20, 116,
# 212, 308, ...). Drawn as semi-ellipses (x-radius 48, y-radius
# = rect height * wave progress) clipped to the segment rect, so
# the drawn edge follows the semicircle curve at every depth
# while the floor still kills by its (unchanged) rect.
const SCALLOP_PITCH := 96.0
const SCALLOP_GRID_X0 := 20.0
const SCALLOP_RADIUS := 48.0
var teeth_valley_px := 0.0
# Door 24 recheck fix round 1 (10 Dec 2026, V-5): `teeth_w_frac`
# (float 0..1, spikes only, up/down) — the fraction of each tooth
# pitch the tooth triangle spans, centred in its pitch. 1.0 (the
# default) is the shipped full-pitch triangle (every column on a
# slope); < 1 leaves flat surface between narrow teeth. Scoped to
# the 8 L118 step-top spikes (0.35: the official step tops are
# ~64% flat at the surface with narrow spikes, vs the shipped
# 6/128 flat). Draw-only; kills() uses the rect. Mirrors
# tools/check_levels.py _check_hazard and godot/scripts/
# level_data.gd _validate_hazard — the three must never drift.
var teeth_w_frac := 1.0
# Door 12 D12 (01 Dec 2026, fix cycle 3): a corridor tooth hazard
# draws NOTHING -- its visible teeth are the corridor band's edge
# (platform_node.gd `teeth_edge`); the hazard rect ([4,114,1272,12]
# / [4,600,1272,12]) stays the invisible kill zone, extending 12 px
# past the visible tooth tips, exactly as DESIGN-SPEC §6 models it
# (open gap 474 tip-to-tip is measured from these rects). Set by the
# runtime (set_door12_extras) on the two L058 teeth hazards only.
# kills() is unchanged -- this is draw-only.
var corridor_edge := false


func set_corridor_edge(v: bool) -> void:
	corridor_edge = v
	queue_redraw()
var plat_col := Color.WHITE
# Door 24 D24 (10 Dec 2026): `ceiling_band` block spans [[x0, x1],
# ...] in 720-space (L120 only). Parsed in setup, drawn in
# _draw_ceiling_band.
var ceiling_blocks: Array = []
# Door-11 recheck fix 3 (30 Nov 2026, saw-disc colour): `disc_platform_colour`
# (bool, saw only) — the saw DISC draws in PLATFORM colour
# (#754D39), not trap colour: the official discs sample platform
# colour on every stage (recheck pass 1 §12: official f3175 cap
# region 15,314 platform-coloured vs 142 trap-coloured px; the
# build drew them trap-coloured). Same scoped-flag pattern as
# `teeth_platform_colour` above (Door-9 F-3 precedent): a saw
# draws its disc in plat_col only when it carries the field;
# saws without it keep trap colour. The field is set on all 82
# saws in levels.json (the official colour is platform colour
# everywhere), so the effect is engine-wide but opt-in per
# entry, never a silent global change. The swing chain and the
# spikes/pillars/columns keep trap colour (their teeth never
# overlap a platform rect). Draw-only; kills() is untouched.
# Mirrors tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard.
var disc_platform := false
# Door 12 D12 (01 Dec 2026): pop_blocks_s (Stage D side spikes,
# L059 only). STAGE-clock windows [[t0, t1], ...] (seconds from
# stage entry) during which the spike is lethal AND drawn;
# outside them it is neither. Fix round 1 (01 Dec 2026, F1):
# the windows are evaluated against `stage_elapsed`, which starts
# at level load and is NEVER reset on death/respawn -- the
# official's ON blocks span death gaps (t156-157, t223-224), which
# only a stage clock reproduces. Validated upstream in
# TTLevelData.validate_level. Mirrors
# tools/check_levels.py _check_hazard.
var pop_blocks_s: Array = []
# Fix round 1 (F1): the stage clock for pop_blocks_s. Advanced in
# _physics_process alongside `elapsed` (which IS reset on retry
# by reset_state); this one is reset only in setup() (level load).
# Hazard _physics_process keeps running through the death-hold
# (only the player is frozen), so the clock spans death gaps.
var stage_elapsed := 0.0
# Door-9 recheck fix 1 (29 Nov 2026, F-2): `draw_block` ([x, y, w, h],
# spikes only) — a draw-only solid platform-colour block with a
# serrated left edge, drawn behind the teeth (L041 top-right teeth:
# the official is a solid block [1186,52,90,48], not down-triangles
# floating in air). No collision change, no hazard change — the
# kill line stays the hazard rect. Mirrors the two validators.
var draw_block := Rect2()
var has_draw_block := false
var drop_trigger_x := 0.0
var has_drop_trigger := false
# Door 16 D16-10 (02 Dec 2026): teeth-wave / spiral-trap state
# (L076 only). The wave is fired by the runtime (start_teeth_wave)
# when the hero crosses trigger_x moving right AND >= 1 death has
# occurred AND >= cooldown_s has passed since the last death (the
# runtime owns the death count; the hazard's `elapsed` IS the
# attempt clock -- reset on retry -- so the runtime reads it for
# the cooldown). The wave sweeps LEFT->RIGHT across the bar at
# sweep_speed_px_s (rev. 4.5: 455 px/s); the lethal zone is the
# FULL TRAILING region behind the front at the data rect's y/h
# (rev. 4.4: the teeth stay UP behind the front; the teeth
# protrude from the bar face, tips y336 / bases y346 -- the hero's
# head top y345 meets them, spec §6 L076). D16-NM (02 Dec 2026): the sweep direction is NOT fixed
# left->right -- in nightmare the door is on the LEFT, so the wave
# sweeps RIGHT->LEFT (toward the door). The direction is passed by
# the runtime (start_teeth_wave(dir), computed from the door
# position), so no mirror field is needed. After the sweep the
# front HOLDS at the far edge for hold_s (rev. 4.5: 0.10 s,
# teeth still up + lethal), then retracts in retract_s (hidden,
# non-lethal). The spiral materialises on every crossing of
# trigger_x IN THE DIRECTION OF ITS RECT (re-armable; the MODEL's
# att.3 hole is carried) and lives materialise_s, then vanishes;
# lethal on touch while
# materialised (its data rect IS the lethal rect: the hero's body
# y345-384 overlaps it, spec §6 L076).
var wave_sweep_speed := 0.0
var wave_trigger_x := 0.0
var wave_cooldown_s := 0.0
var wave_retract_s := 0.0
var wave_hold_s := 0.0 # rev. 4.5 cycle 2 (F-1): hold at the far edge
# before retracting (official: the front stops at x~1004 and holds
# ~0.1 s, then retracts all at once). 0.0 = no hold (old behaviour).
var _wave_state := "" # "" | "sweeping" | "holding" | "retracting"
var _wave_t := 0.0
var _wave_front_x := 0.0
var _wave_dir := 1.0 # +1 = sweep right (door right of the span), -1 = sweep left (door left)
var spiral_trigger_x := 0.0
var spiral_materialise_s := 0.0
var _spiral_t := -1.0
# (Rev. 4.4: WAVE_FRONT_HALF_W (24.0) is removed — the wave is no longer a
# 48 px front band; the teeth stay up across the full trailing region.)
var drop_speed := 700.0
var path_end := Vector2.ZERO
var has_path := false
var swing_pivot := Vector2.ZERO
var swing_arc := 0.0
var swing_period := 0.0
var has_swing := false
# Door 11 D11 (30 Nov 2026): new OPTIONAL saw fields. Defaults keep
# the current behaviour for every existing level. Mirrors
# tools/check_levels.py _check_saw_d11 and
# godot/scripts/level_data.gd _validate_saw_d11 -- the three must
# never drift. All state is reset by reset_state().
var saw_wave := "sine"
var saw_speed_out := 0.0
var saw_speed_back := 0.0
var has_speeds := false
var radius_keys: Array = []
var radius_keys_opening: Array = []
var radius_keys_crossing: Array = []
var has_radius_keys := false
var has_opening_keys := false
var has_crossing_keys := false
var has_roll := false
var roll_from_x := 0.0
var roll_from_is_trigger := false
var roll_to_x := 0.0
var roll_y := 0.0
var roll_speed := 0.0
var roll_speed_late := 0.0
var roll_late_after := 0.0
# D14 (Door 14, 01 Dec 2026): new OPTIONAL saw fields. Mirrors
# tools/check_levels.py _check_saw_d14 and
# godot/scripts/level_data.gd _validate_saw_d14 -- the three must
# never drift.
# `pulse` (L069 D disc): radius waveform in frames at 30 fps --
# grow (r_min->r_max), hold_max, shrink (r_max->r_min), hold_min,
# decay (r_min->~150 over the first 27 fr, then 150->46 over the
# rest -- MODEL shape, §7 D14-3), hold_small (at r46). Total cycle
# 745 fr = 24.83 s. Attempt-clocked (elapsed resets on death).
# `lethal_r`: the disc is lethal only while its current radius
# exceeds lethal_r (D: 28 -- non-lethal at r<=28, the win).
# `burst` (L067 B saws): periodic visibility -- on for `on`
# seconds every `period` seconds, starting at `phase` (attempt
# clock). The bursts are phase-locked to P1's period so the P1
# ride is saw-free by construction (§7 D14-8, §8 #2 MODEL).
# Roll `return: "hide"` + `reentry_s` (L068 C saw): after the
# roll reaches to_x the disc HIDES for reentry_s seconds, then
# re-enters at from_x (cycle = roll_dur + reentry_s). The
# shipped re-entry (10.3 s) is the shortest measured gap (§7
# D14-7).
var has_pulse := false
var pulse_r_min := 22.0
var pulse_r_max := 196.0
var pulse_grow_fr := 60.0
var pulse_hold_max_fr := 330.0
var pulse_shrink_fr := 15.0
var pulse_hold_min_fr := 40.0
var pulse_decay_fr := 135.0
var pulse_hold_small_fr := 165.0
var has_lethal_r := false
var lethal_r := 0.0
var has_burst := false
var burst_period := 0.0
var burst_on := 0.0
var burst_phase := 0.0
var roll_return_hide := false
var roll_reentry_s := 0.0
var has_snap := false
var snap_a := Vector2.ZERO
var snap_b := Vector2.ZERO
var snap_dwell := 0.0
var snap_switch := 0.0
var snap_start := "a"
var has_retract_feet := false
var retract_feet_y := 0.0
var retract_delay := 0.0
var has_pop_trigger := false
var pop_x_min := 0.0
var pop_x_max := 0.0
var pop_feet_y_min := 0.0
var has_shuttle := false
var shuttle_top_from := Vector2.ZERO
var shuttle_top_to := Vector2.ZERO
var shuttle_top_speed := 0.0
var shuttle_bot_from := Vector2.ZERO
var shuttle_bot_to := Vector2.ZERO
var shuttle_bot_speed := 0.0
var shuttle_handover_s := 0.0
var shuttle_spawn := Vector2.ZERO
var shuttle_spawn_cx := 0.0
var shuttle_spawn_delay := 0.0
var shuttle_respawn_delay := 0.0
var rideable := false
var has_spawn_delay := false
var spawn_delay := 0.0
var has_growth_trigger := false
var growth_trigger_dist := 0.0
# Door 17 D17-1 (03 Dec 2026): generic `lethal` flag (default true).
# The B disc and the E rideable balls carry lethal false; every
# other hazard keeps the default. Only the ball kills() branch
# consults it (all other types have their own gating).
var lethal := true
# Door 17 D17-1 (03 Dec 2026): `ball` hazard -- smooth solid disc in
# platform colour (`disc_platform_colour` always true). Modes: track
# (A: hero-cx tracking sine bounce, gravity fall after the platform
# is gone), plunge (B: gravity-bounce waveform, non-lethal -- rev. 3.5,
# F-C2/F-L082: constant-speed entry straight to the first trough, then
# gravity parabolas with NO dwells; the rev. 3.1 smoothstep waveform is
# withdrawn), bounce
# (C/E: gravity apex/trough law), drift (D: gravity vertical +
# horizontal drift with wall reversal only; ball-ball meetings are
# PASS-THROUGH, rev. 3.4 D17-D4b -- no contact test, no velocity
# change). The gravity loop is
# the NATURAL period from apex/trough/g; `period` is the measured
# nominal -- the loop uses max(period, natural), dwelling at the
# trough for the difference (D17-IMPL-1: C O dwells 0.026 s, E BOT
# 0.008 s; E TOP uses the natural 3.888 s, 0.018 s/cycle over the
# specified 3.87). Mirrors tools/check_levels.py _check_hazard
# (ball branch), godot/scripts/level_data.gd _validate_hazard and
# tools/autopilot/autopilot.gd _ball_centre_at -- the four must
# never drift.
var ball_mode := ""
var ball_apex_y := 0.0
var ball_trough_y := 0.0
var ball_g := 0.0
var ball_anchor_event := ""
var ball_anchor_at := 0.0
var ball_has_anchor := false
var ball_entry_kind := ""
var ball_entry_v := 0.0
var ball_entry_dir := 1.0
var ball_entry_apex_y := -1.0
var ball_entry_from_y := 0.0
var ball_entry_speed := 0.0
var ball_entry_until_s := 0.0
var ball_has_entry := false
var ball_hold_until := 0.0
var ball_first_apex_y := 0.0
var ball_first_trough_y := 0.0
var ball_first_trough_s := 0.0
var ball_amplitude := 0.0
var ball_period_idle := 0.0
var ball_period_roll := 0.0
var ball_rolling_apex_y := 0.0
var ball_trigger_cx := 0.0
var ball_fall_delay_s := 0.0
var ball_fall_vy0 := 0.0
var ball_fall_g := 0.0
var ball_vx := 0.0
var ball_vx_ramp_s := 0.0
var ball_vx_delay_s := 0.0
var ball_wall_cx_min := 0.0
var ball_wall_cx_max := 0.0
var ball_centre_y_up := 0.0
var ball_centre_y_down := 0.0
var ball_wave_dwell_top := 0.0
var ball_wave_plunge := 0.0
var ball_wave_dwell_bottom := 0.0
var ball_wave_return := 0.0
var ball_collapsible := false
var ball_respawn_s := 0.0
var ball_shrink_s := 0.0
var ball_rest := Vector2.ZERO
var _ball_prev_hero_x := 0.0
var _ball_activated := false
var _ball_act_t := -1.0
var _ball_act_phase := 0.0
var _ball_next_trough_at := -1.0
var _ball_trough_event := false
var _ball_cx := 0.0
var _ball_cy := 0.0
var _ball_vx := 0.0
var _ball_roll_trough_cy := 0.0
var _ball_falling := false
var _ball_fall_t := -1.0
var _ball_fall_cy0 := 0.0
var _ball_entry_phase := ""
var _ball_shrink_t := -1.0
var _ball_vanished := false
var _ball_vanish_t := -1.0
# Door 17 D17-5 (03 Dec 2026): optional `teeth_h` (float, spikes
# only) -- drawn tooth height, overriding the rect height for THIS
# hazard only. The L085 pit spikes kill over the full 108 px rect
# (death plane at the teeth tips y612) but draw 12 px teeth
# (pitch 16 via teeth_n 80). Scoped to the hazards that carry the
# field; every other door's teeth keep height = rect height.
# Draw-only; kills() uses the rect. Mirrors
# tools/check_levels.py _check_hazard and
# godot/scripts/level_data.gd _validate_hazard.
var teeth_h := 0.0
var _seq_state := "patrol"
var _seq_t := 0.0
var _seq_trigger_cx := 0.0
var _t_grow := 0.0
var _t_shrink_nominal := 0.0
var _shrink_at := 0.0
var _shrink_dur := 0.0
var _max_r := 0.0
var _last_key_r := 0.0
var _roll_from := Vector2.ZERO
var _roll_to := Vector2.ZERO
var _roll_dist := 0.0
var _crossing_t := -1.0
# Door 11 fix round 2 (M1): the C crossing grow is HERO-TRIGGERED
# (spec §6: fires when the hero's cx reaches 800 in 720), not
# clocked at t=2.44. Derived from radius_keys_crossing at setup:
# _cross_grow_start_t = first key at the minimum radius (shrink
# end, 0.47 s); _cross_grow_dur = max-key t minus last min-key t
# (0.27 s); _cross_grow_r0/r1 = min/max radius (25/204).
# _cross_side records which side the hero triggered from (+1/-1)
# so the mirrored (nightmare) level gates on the far side the
# same way: the grow fires once the hero is >= 154 px past the
# disc's rest centre on the far side (800 - 646 = 154).
var _cross_grow_start_t := 0.0
var _cross_grow_dur := 0.27
var _cross_grow_r0 := 25.0
var _cross_grow_r1 := 204.0
var _grow_started := false
var _grow_t := -1.0
var _cross_side := 0.0
# Door 11 fix round 2 (H2): the C RESPAWN dip. reset_state() is
# only ever called from TTRuntime._retry(), never at load, so a
# reset means the hero died and respawned: the disc dips to r25
# and regrows to r88 over ~1.1 s with NO spike replay (spec §5
# attempt-2). _respawn_dip_keys are derived at setup from
# radius_keys_opening: the keys from the minimum (r25) onward,
# re-based to t=0 (25 -> 50 in 0.06 s, -> 88 by 1.06 s).
var _respawned := false
var _respawn_t := 0.0
var _respawn_dip_keys: Array = []
var _retract_armed_at := -1.0
var _retracted_d11 := false
var _popped := false
var _e2_state := "waiting"
var _e2_state_t := 0.0
var _e2_spawn_armed_at := -1.0
var _prev_hero_x_d11 := 0.0
var _e2_top_dur := 0.0
var _e2_bot_dur := 0.0
var _patrol_s := 0.0
var _patrol_dir := 1.0
var _patrol_pos := Vector2.ZERO
var _patrol_speed_out := 0.0
var _patrol_speed_back := 0.0
var _path_dir := Vector2.RIGHT
var _path_leg := 0.0
var _ride_body: AnimatableBody2D = null
var _ride_shape: CollisionShape2D = null
var linked := -1
var floor_y := TTuning.FLOOR_Y

var elapsed := 0.0
var triggered := false
var trigger_time := 0.0
# Door 21 D21-20 (06 Dec 2026, rev. 5.1): `reset: "never"` --
# the L102 drop panel does NOT reset on death. setup() reads the
# field into this flag; reset_state() keeps `triggered` but sets
# `trigger_time = 0.0`, so trigger_active() is true from the
# respawn instant (the panel is DOWN at respawn). The rev. 5
# prescription (retain trigger_time) is WITHDRAWN -- a retained
# trigger_time stamped in the previous attempt's clock would make
# trigger_active() false until elapsed re-passes it (the inverse
# of the measured fact).
var no_reset_on_death := false
var prev_player_x := 0.0
var player: TTPlayer = null
var saw_rest := Vector2.ZERO
var pillar_home := Vector2.ZERO
var pillar_offset := 0.0
var pillar_dropped := false
var pillar_hanging := true
var _solid_shape: CollisionShape2D = null
# Pop-out animation clock for triggered spikes: teeth scale from 0 to
# full height over POP_TIME after the trigger activates (~0.1s, schema).
const POP_TIME := 0.1


func setup(d: Dictionary, color: Color, p_player: TTPlayer, p_floor_y: float, p_plat_col: Color = Color.WHITE) -> void:
	htype = str(d.get("type", "spikes"))
	trap_col = color
	plat_col = p_plat_col
	teeth_platform = bool(d.get("teeth_platform_colour", false))
	# Door 24 D24: ceiling_band block spans (L120 only).
	if d.has("blocks"):
		ceiling_blocks = (d["blocks"] as Array).duplicate()
	teeth_n = int(d.get("teeth_n", 0))
	# Door 28: pitch_px (16) tooth pitch override.
	pitch_px = float(d.get("pitch_px", 0.0))
	teeth_phase_px = float(d.get("teeth_phase_px", 0.0))
	teeth_valley_px = float(d.get("teeth_valley_px", 0.0))
	teeth_w_frac = float(d.get("teeth_w_frac", 1.0))
	spike_shape = str(d.get("shape", ""))
	disc_platform = bool(d.get("disc_platform_colour", false))
	# Door 12 D12: pop_blocks_s (Stage D side spikes, L059;
	# Door 26 recheck fix round 1: also the L128 hanging tooth)
	# -- stage-clock windows; parsed raw, validated upstream.
	# Fix round 1 (F1): the stage clock starts at level load.
	if d.has("pop_blocks_s"):
		pop_blocks_s = (d["pop_blocks_s"] as Array).duplicate()
	stage_elapsed = 0.0
	has_draw_block = d.has("draw_block")
	if has_draw_block:
		var b: Array = d["draw_block"]
		draw_block = Rect2(float(b[0]), float(b[1]), float(b[2]), float(b[3]))
	# Drawing only: saw hazards render BEHIND platforms (z 0, and
	# the builder adds them before the platforms in tree order),
	# so only the cap above a bar/floor top shows -- the official
	# look (Door 11 fix round 2, H3). z -1 is NOT usable: it draws
	# under the opaque bg ColorRect (level_builder.gd DecoRect
	# comment). Spikes / pillars / columns keep z 10 (their teeth
	# never overlap a platform rect). Draw-only; kills() is
	# untouched, and the autopilot/checker gates are geometry, not
	# pixels, so they cannot change from this.
	# Door 17 D17-1 (03 Dec 2026): balls render BEHIND platforms too
	# (z 0, builder moves them before the platforms in tree order,
	# same as saws) -- a ball dipping toward a floor/platform top
	# shows only the cap above it, the official look.
	# Door 18 D18-1 (03 Dec 2026): the saw column renders BEHIND
	# platforms too (the 5th disc's axle-hole is hidden behind the
	# floor band, the official look); the square saw keeps z 10
	# (it floats in the gap between M8 and F2, overlapping no
	# platform).
	# Door 24 recheck fix round 2 cycle 2 (SK2-2, 10 Dec 2026):
	# the descending ceiling renders BEHIND platforms too (z 0;
	# the runtime moves the node before the platforms in tree
	# order in set_d24_extras, same as the saws) -- the official
	# shows an in-band dash row's dashes unoccluded on the gold
	# below the serrated edge, while at z 10 the teeth drew on
	# top and swallowed the row (top core row 24-49% at tips 188
	# vs the official's 0.94). A tree-order move alone is a no-op
	# while the node sits at z 10, which is why the z change is
	# part of the same fix.
	z_index = 0 if htype in ["saw", "ball", "saw_column", "descending_ceiling"] else 10
	player = p_player
	floor_y = p_floor_y
	# Door 22 (09 Dec 2026): bomb hazards are inert in the
	# hazard node -- the runtime (level_runtime.gd _d22_step
	# + TTBombLayer) owns the falling bombs, landed blocks,
	# explosion squares, flashes and the roller. No draw, no
	# kill, no rect parse (bomb_block carries w/h as [min,
	# max] ranges, not a numeric rect -- D22-DATA-48).
	if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
		rect = Rect2(0, 0, 0, 0)
		return
	# Door 23 (10 Dec 2026): bullet hazards are inert in the
	# hazard node -- the runtime (level_runtime.gd _d23_step
	# + TTBulletLayer) owns the flying bullets, the guns, the
	# telegraph and the hanging guns. No draw, no kill, no
	# rect parse (bullet_volley / bullet_drift / bullet_dashrow
	# carry lane lists, not a single numeric rect).
	if htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
		rect = Rect2(0, 0, 0, 0)
		return
	# Door 28: station/circuit/homing inert here (runtime owns).
	if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
		rect = Rect2(0, 0, 0, 0)
		return
	rect = Rect2(float(d["x"]), float(d["y"]), float(d["w"]), float(d["h"]))
	dir = str(d.get("dir", "up"))
	# Door 21 D21-20 (06 Dec 2026): `reset: "never"` (L102
	# drop panel only, validated upstream in TTLevelData).
	no_reset_on_death = str(d.get("reset", "on_respawn")) == "never"
	radius = float(d.get("r", 30.0))
	has_period = d.has("period")
	period = float(d.get("period", 0.0))
	phase = float(d.get("phase", 0.0))
	on_time = float(d.get("on_time", 0.0))
	# Door 26 D26: optional `popup` dict on spikes (§10) -- the
	# pop-up timing (mode "proximity" | "periodic"). Periodic teeth
	# (L128) take period/on_time/phase from the dict; proximity
	# teeth (L127) are driven by the runtime via set_retracted().
	if d.has("popup") and typeof(d["popup"]) == TYPE_DICTIONARY:
		var _pop: Dictionary = d["popup"]
		popup_mode = str(_pop.get("mode", ""))
		popup_trigger_dist = float(_pop.get("trigger_dist_px", 0.0))
		popup_on_time = float(_pop.get("on_time_s", 0.0))
		if popup_mode == "periodic":
			period = float(_pop.get("period_s", period))
			on_time = float(_pop.get("on_time_s", on_time))
			phase = float(_pop.get("phase_s", phase))
			has_period = period > 0.0
	has_trigger = d.has("trigger_x")
	trigger_x = float(d.get("trigger_x", 0.0))
	# Door 15 D15-2/D15-3 (02 Dec 2026): parse `exit_bottom`
	# (validated upstream -- see level_data.gd _validate_hazard).
	if d.has("exit_bottom"):
		var eb: Dictionary = d["exit_bottom"]
		has_exit_bottom = true
		exit_bottom_is_window = (eb as Dictionary).has("x_min")
		exit_bottom_x_min = float(eb.get("x_min", 0.0))
		exit_bottom_x_max = float(eb.get("x_max", 0.0))
		exit_bottom_wrap_count = int(eb.get("wrap_count", 0))
		exit_bottom_delay = float(eb.get("delay_s", 0.0))
	# Door 15 D15 (fix round): parse `floor_wave` /
	# `approach_trigger` / `stand_trigger` (spikes only; validated
	# upstream in TTLevelData.validate_level).
	if d.has("floor_wave"):
		var fw: Dictionary = d["floor_wave"]
		has_floor_wave = true
		floor_wave_delay = float(fw.get("delay_s", 0.0))
		floor_wave_duration = float(fw.get("duration_s", 2.0))
	if d.has("approach_trigger"):
		var at: Dictionary = d["approach_trigger"]
		has_approach_trigger = true
		approach_x = float(at.get("x", 0.0))
		approach_dir = str(at.get("dir", "right"))
		approach_feet_min = float(at.get("feet_y_min", 0.0))
		approach_feet_max = float(at.get("feet_y_max", 0.0))
	if d.has("stand_trigger"):
		var st: Dictionary = d["stand_trigger"]
		has_stand_trigger = true
		stand_x_min = float(st.get("x_min", 0.0))
		stand_x_max = float(st.get("x_max", 0.0))
		stand_feet_y = float(st.get("feet_y", 0.0))
		stand_dwell = float(st.get("dwell_s", 0.20))
	# Door 15 recheck fix round 2 (D-L075-3): parse `lethal_ramp_s`
	# (spikes only; validated upstream -- see
	# level_data.gd _validate_hazard).
	if d.has("lethal_ramp_s"):
		has_lethal_ramp = true
		lethal_ramp_s = float(d.get("lethal_ramp_s", 0.0))
	# Door 18 D18-1 (03 Dec 2026): parse `appear_trigger`
	# (spikes only, the L089 SG), `saw_column` and `square_saw`
	# (L090 only). Validated upstream in TTLevelData.validate_level.
	if d.has("appear_trigger"):
		var apt: Dictionary = d["appear_trigger"]
		has_appear_trigger = true
		appear_feet_y = float(apt.get("feet_y", 0.0))
	if htype == "saw_column":
		saw_col_x0 = float(d.get("x0", 0.0))
		if d.has("y_centres"):
			saw_col_y_centres = (d["y_centres"] as Array).duplicate()
		saw_col_enter = float(d.get("enter_at_s", 0.0))
		saw_col_speed = float(d.get("speed", 0.0))
		saw_col_speed2 = float(d.get("speed2", 0.0))
		saw_col_accel = float(d.get("accel_at_s", 0.0))
		# The sweep direction is +1 in the shipped data (no dir
		# field); nightmare.gd sets sweep_dir -1 on the mirrored
		# column (the platform sweep_dir precedent).
		saw_col_dir = float(d.get("sweep_dir", 1.0))
	if htype == "square_saw":
		sq_size = float(d.get("size", 0.0))
		sq_period = float(d.get("period", 0.0))
		sq_appear = float(d.get("appear_at_s", 0.0))
		sq_disappear = float(d.get("disappear_at_s", 0.0))
	# Door 16 D16-10 (02 Dec 2026): parse `teeth_wave` /
	# `spiral_trap` (L076 only; validated upstream in
	# TTLevelData.validate_level). The teeth wave is runtime-fired
	# (start_teeth_wave); the spiral re-arms on every rightward
	# crossing of trigger_x (its own crossing test below).
	if htype == "teeth_wave":
		wave_sweep_speed = float(d.get("sweep_speed_px_s", 0.0))
		wave_trigger_x = float(d.get("trigger_x", 0.0))
		wave_cooldown_s = float(d.get("cooldown_s", 0.0))
		wave_retract_s = float(d.get("retract_s", 0.0))
		wave_hold_s = float(d.get("hold_s", 0.0))
	if htype == "spiral_trap":
		spiral_trigger_x = float(d.get("trigger_x", 0.0))
		spiral_materialise_s = float(d.get("materialise_s", 0.0))
	has_retract_trigger = d.has("retract_trigger_x")
	retract_trigger_x = float(d.get("retract_trigger_x", 0.0))
	retracted = false
	retracts_with = str(d.get("retracts_with", ""))
	delay = float(d.get("delay", 0.0))
	has_drop_trigger = d.has("drop_trigger_x")
	drop_trigger_x = float(d.get("drop_trigger_x", 0.0))
	drop_speed = float(d.get("drop_speed", 700.0))
	linked = int(d.get("linked", -1))
	if htype == "saw":
		saw_rest = Vector2(float(d["x"]), float(d["y"]))
		# Door 15 recheck fix round 1 (G-1): parse `saw_shift`
		# (L072 row only; validated upstream -- see
		# level_data.gd _validate_hazard).
		if d.has("saw_shift"):
			var ss: Dictionary = d["saw_shift"]
			has_saw_shift = true
			saw_shift_x_max = float(ss.get("x_max", 0.0))
			saw_shift_px = float(ss.get("shift_px", 0.0))
			saw_shift_dur = float(ss.get("duration_s", 0.67))
			# Cycle 2: `dir` is the one-sided threshold's sense
			# ("left": fire iff exit_cx < x_max; "right": fire iff
			# exit_cx > x_max). Default "left" (normal play);
			# nightmare mirrors it to "right" (see nightmare.gd).
			saw_shift_dir = str(ss.get("dir", "left"))
		if d.has("path"):
			var path: Dictionary = d["path"]
			path_end = Vector2(float(path["x2"]), float(path["y2"]))
			has_path = true
		if d.has("swing"):
			var sw: Dictionary = d["swing"]
			swing_pivot = Vector2(float(sw["pivot_x"]), float(sw["pivot_y"]))
			swing_arc = float(sw["arc_deg"])
			swing_period = float(sw["period"])
			has_swing = true
		# Door 11 D11 (30 Nov 2026): new OPTIONAL saw fields.
		saw_wave = str(d.get("wave", "sine"))
		has_speeds = d.has("speed_out") or d.has("speed_back")
		saw_speed_out = float(d.get("speed_out", 0.0))
		saw_speed_back = float(d.get("speed_back", 0.0))
		has_radius_keys = d.has("radius_keys")
		if has_radius_keys:
			radius_keys = d["radius_keys"]
			_compute_radius_key_timing()
		has_opening_keys = d.has("radius_keys_opening")
		if has_opening_keys:
			radius_keys_opening = d["radius_keys_opening"]
			# Fix round 2 (H2): respawn-dip keys = the opening keys
			# from the minimum (r25) onward, re-based to t=0.
			var min_i := 0
			var min_r := 1e9
			for i in range(radius_keys_opening.size()):
				var kr := float(radius_keys_opening[i]["r"])
				if kr < min_r:
					min_r = kr
					min_i = i
			var t0 := float(radius_keys_opening[min_i]["t"])
			_respawn_dip_keys = []
			for i in range(min_i, radius_keys_opening.size()):
				_respawn_dip_keys.append({"t": float(radius_keys_opening[i]["t"]) - t0, "r": float(radius_keys_opening[i]["r"])})
		has_crossing_keys = d.has("radius_keys_crossing")
		if has_crossing_keys:
			radius_keys_crossing = d["radius_keys_crossing"]
			# Fix round 2 (M1): hero-triggered grow parameters,
			# derived from the crossing keys (shrink end = first
			# key at the minimum radius; grow duration = max-key
			# t minus last min-key t).
			var min_r2 := 1e9
			for k in radius_keys_crossing:
				min_r2 = minf(min_r2, float(k["r"]))
			var first_min := -1.0
			var last_min := -1.0
			var max_t := -1.0
			var max_r := -1.0
			for k in radius_keys_crossing:
				var kt := float(k["t"])
				var kr2 := float(k["r"])
				if kr2 <= min_r2 + 0.001:
					if first_min < 0.0:
						first_min = kt
					last_min = kt
				if kr2 > max_r:
					max_r = kr2
					max_t = kt
			_cross_grow_start_t = first_min
			_cross_grow_dur = maxf(0.01, max_t - last_min)
			_cross_grow_r0 = min_r2
			_cross_grow_r1 = max_r
		if d.has("roll"):
			var rl: Dictionary = d["roll"]
			has_roll = true
			roll_to_x = float(rl["to_x"])
			roll_y = float(rl["y"])
			roll_speed = float(rl["speed"])
			roll_speed_late = float(rl.get("speed_late", 0.0))
			roll_late_after = float(rl.get("late_after_s", 0.0))
			# D14: roll re-entry (L068 C saw) -- `return: "hide"`
			# + `reentry_s`. Parsed here, validated upstream.
			roll_return_hide = str(rl.get("return", "")) == "hide"
			roll_reentry_s = float(rl.get("reentry_s", 0.0))
			var fx = rl.get("from_x", 0.0)
			if fx is String:
				# "trigger cx" — resolved at the trigger (A/B).
				roll_from_is_trigger = true
				roll_from_x = 0.0
			else:
				roll_from_is_trigger = false
				roll_from_x = float(fx)
			_roll_from = Vector2(roll_from_x, roll_y)
			_roll_to = Vector2(roll_to_x, roll_y)
		# D14: pulse / lethal_r / burst (parsed here, validated
		# upstream in TTLevelData.validate_level).
		if d.has("pulse"):
			var pu: Dictionary = d["pulse"]
			has_pulse = true
			pulse_r_min = float(pu.get("r_min", 22.0))
			pulse_r_max = float(pu.get("r_max", 196.0))
			pulse_grow_fr = float(pu.get("grow_fr", 60.0))
			pulse_hold_max_fr = float(pu.get("hold_max_fr", 330.0))
			pulse_shrink_fr = float(pu.get("shrink_fr", 15.0))
			pulse_hold_min_fr = float(pu.get("hold_min_fr", 40.0))
			pulse_decay_fr = float(pu.get("decay_fr", 135.0))
			pulse_hold_small_fr = float(pu.get("hold_small_fr", 165.0))
		if d.has("lethal_r"):
			has_lethal_r = true
			lethal_r = float(d["lethal_r"])
		if d.has("burst"):
			var bu: Dictionary = d["burst"]
			has_burst = true
			burst_period = float(bu.get("period", 0.0))
			burst_on = float(bu.get("on", 0.0))
			burst_phase = float(bu.get("phase", 0.0))
		if d.has("snap"):
			var sn: Dictionary = d["snap"]
			has_snap = true
			var sa: Array = sn["a"]
			var sb: Array = sn["b"]
			snap_a = Vector2(float(sa[0]), float(sa[1]))
			snap_b = Vector2(float(sb[0]), float(sb[1]))
			snap_dwell = float(sn["dwell"])
			snap_switch = float(sn["switch"])
			snap_start = str(sn.get("start", "a"))
		if d.has("retract_trigger"):
			var rt: Dictionary = d["retract_trigger"]
			has_retract_feet = true
			retract_feet_y = float(rt["feet_y"])
			retract_delay = float(d.get("retract_delay_s", 0.0))
		if d.has("pop_trigger"):
			var pt: Dictionary = d["pop_trigger"]
			has_pop_trigger = true
			pop_x_min = float(pt["x_min"])
			pop_x_max = float(pt["x_max"])
			pop_feet_y_min = float(pt["feet_y_min"])
		if d.has("shuttle_vanish"):
			var sh: Dictionary = d["shuttle_vanish"]
			has_shuttle = true
			var top: Dictionary = sh["top"]
			var bot: Dictionary = sh["bottom"]
			var tf: Array = top["from"]
			var tt: Array = top["to"]
			var bf: Array = bot["from"]
			var bt: Array = bot["to"]
			shuttle_top_from = Vector2(float(tf[0]), float(tf[1]))
			shuttle_top_to = Vector2(float(tt[0]), float(tt[1]))
			shuttle_top_speed = float(top["speed"])
			shuttle_bot_from = Vector2(float(bf[0]), float(bf[1]))
			shuttle_bot_to = Vector2(float(bt[0]), float(bt[1]))
			shuttle_bot_speed = float(bot["speed"])
			shuttle_handover_s = float(sh["handover_frames"]) / 30.0
			var sp: Array = sh["spawn"]
			shuttle_spawn = Vector2(float(sp[0]), float(sp[1]))
			var st: Dictionary = sh["spawn_trigger"]
			shuttle_spawn_cx = float(st["hero_cx_min"])
			shuttle_spawn_delay = float(st["delay_s"])
			shuttle_respawn_delay = float(st["respawn_delay_s"])
			_e2_top_dur = shuttle_top_from.distance_to(shuttle_top_to) / shuttle_top_speed if shuttle_top_speed > 0.0 else 0.0
			_e2_bot_dur = shuttle_bot_from.distance_to(shuttle_bot_to) / shuttle_bot_speed if shuttle_bot_speed > 0.0 else 0.0
		rideable = bool(d.get("rideable", false))
		has_growth_trigger = d.has("growth_trigger_dist")
		growth_trigger_dist = float(d.get("growth_trigger_dist", 0.0))
		# Triangle patrol is a STATEFUL walker (D11-13): it starts at
		# rest moving toward the path end and is interrupted by the
		# growth sequence (A/B), which freezes it. Pre-trigger it
		# agrees exactly with the checker's pure triangle function.
		if has_path and saw_wave == "triangle":
			var leg := saw_rest.distance_to(path_end)
			_path_dir = (path_end - saw_rest).normalized() if leg > 0.0 else Vector2.RIGHT
			_path_leg = leg
			if has_speeds:
				_patrol_speed_out = saw_speed_out
				_patrol_speed_back = saw_speed_back
			elif period > 0.0:
				var sp2 := 2.0 * leg / period
				_patrol_speed_out = sp2
				_patrol_speed_back = sp2
			_patrol_s = 0.0
			_patrol_dir = 1.0
			_patrol_pos = saw_rest
		# Door 17 D17-1 (03 Dec 2026): parse `ball` fields (validated
		# upstream -- see level_data.gd _validate_hazard). x/y is
		# the CENTRE at rest / load; w/h is the 2r bounding box.
	if htype == "ball":
		ball_rest = Vector2(float(d["x"]), float(d["y"]))
		ball_mode = str(d.get("mode", "bounce"))
		ball_apex_y = float(d.get("apex_y", 0.0))
		ball_trough_y = float(d.get("trough_y", 0.0))
		ball_g = float(d.get("g", 0.0))
		if d.has("anchor") and d["anchor"] != null:
			var an: Dictionary = d["anchor"]
			ball_has_anchor = true
			ball_anchor_event = str(an.get("event", "trough"))
			ball_anchor_at = float(an.get("at_s", 0.0))
		if d.has("entry") and d["entry"] != null:
			var en: Dictionary = d["entry"]
			ball_has_entry = true
			ball_entry_kind = str(en.get("kind", ""))
			ball_entry_v = float(en.get("v", 0.0))
			ball_entry_dir = -1.0 if str(en.get("dir", "down")) == "up" else 1.0
			ball_entry_apex_y = float(en.get("apex_y", -1.0))
			ball_entry_from_y = float(en.get("from_y", 0.0))
			ball_entry_speed = float(en.get("speed", 0.0))
			ball_entry_until_s = float(en.get("until_s", 0.0))
			ball_hold_until = float(en.get("hold_until_s", 0.0))
			ball_first_apex_y = float(en.get("first_apex_y", 0.0))
			ball_first_trough_y = float(en.get("first_trough_y", 0.0))
			ball_first_trough_s = float(en.get("first_trough_s", 0.0))
		ball_amplitude = float(d.get("amplitude", 0.0))
		ball_period_idle = float(d.get("period", 0.0))
		ball_period_roll = float(d.get("rolling_period", 0.0))
		ball_rolling_apex_y = float(d.get("rolling_apex_y", 0.0))
		ball_trigger_cx = float(d.get("trigger_cx", 0.0))
		ball_fall_delay_s = float(d.get("fall_delay_s", 0.0))
		ball_fall_vy0 = float(d.get("fall_vy0", 0.0))
		ball_fall_g = float(d.get("fall_g", 0.0))
		ball_vx = float(d.get("vx", 0.0))
		ball_vx_ramp_s = float(d.get("vx_ramp_s", 0.0))
		ball_vx_delay_s = float(d.get("vx_delay_s", 0.0))
		ball_wall_cx_min = float(d.get("wall_cx_min", 0.0))
		ball_wall_cx_max = float(d.get("wall_cx_max", 0.0))
		ball_centre_y_up = float(d.get("centre_y_up", 0.0))
		ball_centre_y_down = float(d.get("centre_y_down", 0.0))
		if d.has("waveform"):
			var wf: Dictionary = d["waveform"]
			ball_wave_dwell_top = float(wf.get("dwell_top", 0.0))
			ball_wave_plunge = float(wf.get("plunge", 0.0))
			ball_wave_dwell_bottom = float(wf.get("dwell_bottom", 0.0))
			ball_wave_return = float(wf.get("return", 0.0))
		ball_collapsible = bool(d.get("collapsible", false))
		ball_respawn_s = float(d.get("respawn_s", 0.0))
		ball_shrink_s = float(d.get("shrink_s", 0.0))
		_ball_cx = ball_rest.x
		_ball_cy = ball_rest.y
		_ball_vx = ball_vx
		_ball_roll_trough_cy = ball_trough_y
		_ball_entry_phase = "rise" if ball_entry_dir < 0.0 else "fall"
		if player != null:
			_ball_prev_hero_x = player.global_position.x
		rideable = bool(d.get("rideable", false))
	# Door 17 D17-4/D17-1: spawn_delay_s is setup-level, not
	# saw-only -- the D spikes carry it too (the triangle
	# patrol still reads the same fields for saws).
	has_spawn_delay = d.has("spawn_delay_s")
	spawn_delay = float(d.get("spawn_delay_s", 0.0))
	lethal = bool(d.get("lethal", true))
	teeth_h = float(d.get("teeth_h", 0.0))
	# Door 17 D17-1 (03 Dec 2026): the ride-body creation is
	# setup-level, not saw-only -- the E balls ride it too
	# (same 46x6 disc-top platform, D11-12 pattern).
	# Rideable top (D11-12): an invisible AnimatableBody2D
	# (TTPlatform carry pattern: layer 1, mask 0,
	# sync_to_physics) with a thin 46x6 rect at the disc top;
	# the hero stands on it. Disabled until the saw is visible
	# (and, for E2, not during the handover). 46 px wide (not
	# 24): the disc's top 6 px arc is ~46 px wide (the surface
	# drops 6 px at dx=23), so the platform sits on the arc;
	# a 24 px platform is too narrow -- the hero lands at
	# dx~35-39 from E2's centre (fix round 1: died at feet
	# (499,568.9), 15 px below E2's top) and falls into the
	# disc beside the platform.
	if rideable:
		_ride_body = AnimatableBody2D.new()
		_ride_body.collision_layer = 1
		_ride_body.collision_mask = 0
		_ride_body.sync_to_physics = true
		_ride_shape = CollisionShape2D.new()
		var rshape := RectangleShape2D.new()
		rshape.size = Vector2(46.0, 6.0)
		_ride_shape.shape = rshape
		_ride_shape.disabled = true
		_ride_body.add_child(_ride_shape)
		add_child(_ride_body)
	if htype == "hanging_pillar":
		pillar_home = rect.position
		var body := StaticBody2D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		_solid_shape = CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.size = rect.size
		_solid_shape.shape = rs
		body.add_child(_solid_shape)
		body.position = rect.get_center()
		add_child(body)
	if player != null:
		prev_player_x = player.global_position.x


func reset_state() -> void:
	elapsed = 0.0
	# Fix round 1 (F1): stage_elapsed is DELIBERATELY not reset
	# here -- reset_state() runs on every death/respawn (_retry),
	# and the stage clock must span death gaps.
	# Door 21 D21-20 (06 Dec 2026, rev. 5.1): when
	# no_reset_on_death is set, keep `triggered` but set
	# `trigger_time = 0.0` -- trigger_active() is then true from
	# the respawn instant (the panel is DOWN at respawn).
	if not no_reset_on_death:
		triggered = false
	trigger_time = 0.0
	retracted = false
	# Door 15 D15 (fix round): the floor wave disarms on death
	# (single-frame restore to DOWN) and the stand timer clears.
	_fw_armed = false
	_fw_start = -1.0
	_stand_t = 0.0
	# Door 16 D16-10 (02 Dec 2026): the teeth wave disarms and the
	# spiral vanishes on death/respawn (the official's wave /
	# spiral reset with the attempt).
	_wave_state = ""
	_wave_t = 0.0
	_wave_front_x = 0.0
	_wave_dir = 1.0
	_spiral_t = -1.0
	pillar_dropped = false
	pillar_offset = 0.0
	pillar_hanging = true
	# Door 11 D11: reset all saw state machines.
	_seq_state = "patrol"
	_seq_t = 0.0
	_seq_trigger_cx = 0.0
	_shrink_at = 0.0
	_crossing_t = -1.0
	# Fix round 2 (H2/M1): a reset is a RESPAWN (reset_state is
	# only called from TTRuntime._retry, never at load): the C saw
	# enters respawn-dip mode (r25 -> r88 over ~1.1 s, no spike
	# replay) and the hero-triggered grow re-arms.
	if has_opening_keys:
		_respawned = true
		_respawn_t = 0.0
	_grow_started = false
	_grow_t = -1.0
	_cross_side = 0.0
	_retract_armed_at = -1.0
	_retracted_d11 = false
	_popped = false
	_e2_state = "waiting"
	_e2_state_t = 0.0
	_e2_spawn_armed_at = -1.0
	if player != null:
		_prev_hero_x_d11 = player.global_position.x
	_patrol_s = 0.0
	_patrol_dir = 1.0
	_patrol_pos = saw_rest
	# Door 17 D17-1: reset all ball attempt state (reset_state runs
	# only from TTRuntime._retry, never at load -- the ball laws
	# restart with the attempt, like the saw state machines above).
	_ball_activated = false
	_ball_act_t = -1.0
	_ball_act_phase = 0.0
	_ball_next_trough_at = -1.0
	_ball_trough_event = false
	if player != null:
		_ball_prev_hero_x = player.global_position.x
	_ball_cx = ball_rest.x
	_ball_cy = ball_rest.y
	_ball_vx = ball_vx
	_ball_roll_trough_cy = ball_trough_y
	_ball_falling = false
	_ball_fall_t = -1.0
	_ball_fall_cy0 = 0.0
	_ball_entry_phase = "rise" if ball_entry_dir < 0.0 else "fall"
	_ball_shrink_t = -1.0
	_ball_vanished = false
	_ball_vanish_t = -1.0
	# Door 15 recheck fix round 1 (G-1): a respawn resets the saw
	# row to rest (the official's death reset: shifted at t~64,
	# rest again after the death reset at t~65-67).
	_saw_shift_t = -1.0
	# Door 18 D18-1: the appear trigger re-arms on death (the SG
	# hides again until the hero descends past feet_y); the column
	# / square saw are stage events (stage_elapsed is deliberately
	# NOT reset here, like pop_blocks_s -- they run on the stage
	# clock and do not re-enter on a respawn).
	_appear_armed = false
	_appear_t = -1.0
	_appear_prev_feet_y = -1.0
	if _ride_shape != null:
		_ride_shape.disabled = true
	if player != null:
		prev_player_x = player.global_position.x
	if _solid_shape != null:
		_solid_shape.disabled = false
		var body := _solid_shape.get_parent() as StaticBody2D
		if body != null:
			body.position = rect.get_center()
	queue_redraw()


func _physics_process(delta: float) -> void:
	elapsed += delta
	# Fix round 1 (F1): the stage clock advances with `elapsed`
	# but is never reset by reset_state(), so pop_blocks_s windows
	# span death gaps. Runs through the death-hold (only the
	# player node is frozen on death).
	stage_elapsed += delta
	if player != null:
		var px := player.global_position.x
		# Door 15 recheck fix round 1 (D-L075-1): a wrap teleport
		# moves the hero ~1280 px in one frame; the sign-change
		# crossing tests below would misread it as a crossing of
		# every trigger line between the old and new x (the bar-5
		# strip fired on every left->right wrap). A single-frame
		# |dx| above any legitimate per-frame move (max run speed
		# 243 px/s = ~4 px/frame; movers/conveyors are slower) is
		# a teleport: resync prev_player_x so the tests below see
		# no movement this frame (px == prev_player_x blocks them
		# all via their px != prev_player_x guard). The stand
		# trigger (position + dwell, not a crossing) is unaffected,
		# and a bottom wrap (x moves only by the <=48 px gap
		# drift) stays below the threshold and tracks normally.
		if absf(px - prev_player_x) > 200.0:
			prev_player_x = px
		if has_trigger and not triggered:
			if (prev_player_x - trigger_x) * (px - trigger_x) <= 0.0 and px != prev_player_x:
				triggered = true
				trigger_time = elapsed
		# D7-8: retract is the inverse latch — teeth ON at spawn,
		# latched OFF on the first crossing (either direction, so
		# mirrored play works: the sign-change test is symmetric).
		if has_retract_trigger and not retracted:
			if (prev_player_x - retract_trigger_x) * (px - retract_trigger_x) <= 0.0 and px != prev_player_x:
				retracted = true
		if has_drop_trigger and not pillar_dropped:
			if (prev_player_x - drop_trigger_x) * (px - drop_trigger_x) <= 0.0 and px != prev_player_x:
				pillar_dropped = true
				trigger_time = elapsed
		# Door 16 D16-10 (02 Dec 2026): the L076 spiral trap
		# re-materialises on EVERY crossing of trigger_x IN THE
		# DIRECTION OF ITS RECT (the MODEL's att.3 hole -- a
		# crossing with no spiral -- is carried, not modelled). The
		# sign-change test is the same as trigger_x above; the
		# direction check is the MODEL law. D16-NM: the direction
		# is derived from the data (sign(spiral rect centre -
		# trigger_x)): normal the spiral is RIGHT of the trigger
		# (centre 1105 > 840) so it fires moving right; the
		# nightmare mirror puts it LEFT (centre 175 < 440) so it
		# fires moving left. The teleport resync above (px ==
		# prev_player_x) blocks false triggers.
		if htype == "spiral_trap" and _spiral_t < 0.0:
			var sp_dir := 1.0 if rect.get_center().x >= spiral_trigger_x else -1.0
			if (prev_player_x - spiral_trigger_x) * (px - spiral_trigger_x) <= 0.0 and signf(px - prev_player_x) == sp_dir:
				_spiral_t = elapsed
				queue_redraw()
		# Door 15 D15 (fix round): bar-5 approach trigger -- fires
		# on a crossing of approach_x IN approach_dir with feet in
		# the bar-5 band (a bar-5-scoped law; the hero crosses x790
		# on bar 4 repeatedly with no pop, so the feet band is the
		# scoping). Same sign-change crossing test as trigger_x,
		# plus the approach-direction check.
		if has_approach_trigger and not triggered:
			var dir_sign := 1.0 if approach_dir == "right" else -1.0
			var feet_y := player.feet_pos().y
			if feet_y >= approach_feet_min and feet_y <= approach_feet_max \
					and (prev_player_x - approach_x) * (px - approach_x) <= 0.0 and px != prev_player_x \
					and signf(px - prev_player_x) == dir_sign:
				triggered = true
				trigger_time = elapsed
		# Door 15 D15 (fix round): bar-4 stand trigger -- fires
		# after stand_dwell seconds STATIONARY (|vx| ~ 0, on floor)
		# with cx inside the zone and feet on bar 4. Run-speed
		# crossings never accumulate (the timer resets the moment
		# the hero moves or leaves the zone).
		if has_stand_trigger and not triggered:
			var feet_y2 := player.feet_pos().y
			if player.is_on_floor() and absf(player.velocity.x) < 30.0 \
					and px >= stand_x_min and px <= stand_x_max \
					and absf(feet_y2 - stand_feet_y) <= 6.0:
				_stand_t += delta
				if _stand_t >= stand_dwell:
					triggered = true
					trigger_time = elapsed
			else:
				_stand_t = 0.0
		# Door 18 D18-1: the SG appear trigger fires when the
		# hero's feet cross feet_y downward while falling (the
		# teeth then rise over APPEAR_RISE_S). Attempt-scoped:
		# reset_state() re-arms it on death.
		if has_appear_trigger and not _appear_armed:
			var feet_y3 := player.feet_pos().y
			if _appear_prev_feet_y >= 0.0 and _appear_prev_feet_y < appear_feet_y and feet_y3 >= appear_feet_y and player.velocity.y > 0.0:
				_appear_armed = true
				_appear_t = elapsed
			_appear_prev_feet_y = feet_y3
		prev_player_x = px
	if htype == "hanging_pillar":
		_update_pillar()
	if htype == "saw":
		_update_saw_d11(delta)
	if htype == "teeth_wave":
		_update_wave(delta)
	if htype == "spiral_trap":
		_update_spiral(delta)
	if htype == "ball":
		_update_ball(delta)
	if htype == "saw" or htype == "spikes" or htype == "hanging_pillar" or htype == "teeth_wave" or htype == "spiral_trap" or htype == "ball" or htype == "saw_column" or htype == "square_saw":
		queue_redraw()


func _update_pillar() -> void:
	var drop_dist := maxf(0.0, floor_y - (pillar_home.y + rect.size.y))
	if has_drop_trigger:
		if pillar_dropped:
			pillar_offset = minf(drop_dist, drop_speed * maxf(0.0, elapsed - trigger_time))
			pillar_hanging = false
		else:
			pillar_offset = 0.0
			pillar_hanging = true
	elif has_period and period > 0.0:
		var drop_time := drop_dist / drop_speed if drop_speed > 0.0 else 0.0
		var hang_time := maxf(0.0, period - drop_time - 1.0)
		var cyc := fposmod(elapsed - phase, period)
		if cyc < hang_time:
			pillar_offset = 0.0
			pillar_hanging = true
		elif cyc < hang_time + drop_time:
			pillar_offset = drop_speed * (cyc - hang_time)
			pillar_hanging = false
		else:
			var frac := (cyc - hang_time - drop_time) / 1.0
			pillar_offset = drop_dist * (1.0 - minf(1.0, frac))
			pillar_hanging = false
	if _solid_shape != null:
		_solid_shape.disabled = not pillar_hanging
		var body := _solid_shape.get_parent() as StaticBody2D
		if body != null:
			body.position = rect.get_center() + Vector2(0, pillar_offset)


func _compute_radius_key_timing() -> void:
	# From the radius_keys list: the max radius, the last key's
	# radius (the rest radius after the sequence), the time the
	# growth first reaches max (the roll starts there), the time the
	# max hold ends (the nominal shrink start) and the shrink
	# duration. A: grow 0.27, hold to 1.53, shrink 0.1. B: grow 1.67,
	# hold to 3.1, shrink 0.3.
	_max_r = 0.0
	for k in radius_keys:
		_max_r = maxf(_max_r, float(k["r"]))
	_last_key_r = float(radius_keys[radius_keys.size() - 1]["r"])
	_t_grow = 0.0
	for k in radius_keys:
		if float(k["r"]) >= _max_r - 0.001:
			_t_grow = float(k["t"])
			break
	_t_shrink_nominal = 0.0
	for k in radius_keys:
		if float(k["r"]) >= _max_r - 0.001:
			_t_shrink_nominal = float(k["t"])
	_shrink_dur = float(radius_keys[radius_keys.size() - 1]["t"]) - _t_shrink_nominal


func _radius_keys_at(keys: Array, t: float) -> float:
	# Linear interpolation between radius keys; clamps to the first /
	# last key outside the range. Mirrors check_levels.py
	# _radius_keys_at and autopilot.gd _radius_keys_at.
	if keys.is_empty():
		return radius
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


func _roll_pos_at(t: float) -> Vector2:
	# Position along the roll after t seconds (two-phase speed for
	# C: speed, then speed_late after late_after_s; single speed
	# otherwise). Mirrors check_levels.py saw_centre_at's roll
	# handling and autopilot.gd _roll_pos_at.
	# D14: re-entry -- when `return` is "hide", after the roll
	# reaches to_x the disc hides for reentry_s and re-enters at
	# from_x (cycle = roll_dur + reentry_s). During the hide the
	# centre is reported at to_x and _saw_visible() is false.
	var total := _roll_from.distance_to(_roll_to)
	if total <= 0.0:
		return _roll_to
	if roll_return_hide and roll_reentry_s > 0.0 and roll_speed > 0.0:
		var roll_dur := total / roll_speed
		var cyc := roll_dur + roll_reentry_s
		var u := fposmod(t, cyc)
		if u >= roll_dur:
			return _roll_to
		var dist2 := roll_speed * u
		var u2 := clampf(dist2 / total, 0.0, 1.0)
		return _roll_from.lerp(_roll_to, u2)
	var dist := 0.0
	if roll_speed_late > 0.0 and roll_late_after > 0.0:
		if t <= roll_late_after:
			dist = roll_speed * t
		else:
			dist = roll_speed * roll_late_after + roll_speed_late * (t - roll_late_after)
	else:
		dist = roll_speed * t
	var u := clampf(dist / total, 0.0, 1.0)
	return _roll_from.lerp(_roll_to, u)


func _snap_centre_now() -> Vector2:
	# D snap (D11-D-1): one shared clock, dwell at the start side,
	# 0.1 s switch, dwell at the other side, switch back. Cycle =
	# 2*(dwell+switch). During a switch the MAIN centre is the
	# destination (saw_centres_now() returns both discs). Mirrors
	# check_levels.py saw_centre_at and autopilot.gd _snap_centre_at.
	var cycle := 2.0 * (snap_dwell + snap_switch)
	var u := fposmod(elapsed, cycle)
	var start_side := snap_a if snap_start == "a" else snap_b
	var other_side := snap_b if snap_start == "a" else snap_a
	if u < snap_dwell:
		return start_side
	if u < snap_dwell + snap_switch:
		return other_side
	if u < 2.0 * snap_dwell + snap_switch:
		return other_side
	return start_side


func _shuttle_centre_now() -> Vector2:
	# E2 shuttle_vanish (D11-E2-1, REVISED fix round 2, H1): top
	# leg leftward, then the disc slides BEHIND the left block and
	# is HIDDEN for the 11-frame handover (no disc, no lethality
	# at intermediate heights -- the f7905-7934 mid-height zone
	# stays flat; the f5120 "mid-handover disc" citation does not
	# exist at either coordinate reading), then the bottom disc
	# emerges from behind the block. During the handover the
	# centre is reported FROZEN at the top-leg end (320,314) --
	# the disc's position behind the block -- and _saw_visible()
	# is false there, so nothing draws and kills() returns false.
	# "waiting"/"vanished" return the spawn / bottom-end position
	# but _saw_visible() is false there.
	match _e2_state:
		"top":
			var u := clampf(_e2_state_t / _e2_top_dur, 0.0, 1.0) if _e2_top_dur > 0.0 else 1.0
			return shuttle_top_from.lerp(shuttle_top_to, u)
		"handover":
			return shuttle_top_to
		"bottom":
			var u3 := clampf(_e2_state_t / _e2_bot_dur, 0.0, 1.0) if _e2_bot_dur > 0.0 else 1.0
			return shuttle_bot_from.lerp(shuttle_bot_to, u3)
		"vanished":
			return shuttle_bot_to
		_:
			return shuttle_spawn


# Door 16 D16-10 (02 Dec 2026): a dormant saw is fully inert
# until the runtime reveals it (L079: hidden at load, appearing
# only in the reveal at 6.7 s). While dormant it is not drawn, not
# lethal, and reports its rest centre (its patrol clock still runs
# underneath; the runtime resets it at the reveal so the patrol
# starts at rest). Set/cleared by the runtime via set_dormant().
var _dormant := false


func set_dormant(v: bool) -> void:
	_dormant = v
	queue_redraw()


func is_dormant() -> bool:
	return _dormant


func _saw_visible() -> bool:
	if _dormant:
		return false
	# A saw that is not drawn is not lethal either (E1 before its
	# spawn delay, the D drop saw before it pops, the D gap saws
	# after they retract, E2 before it spawns / after a cycle ends).
	if has_spawn_delay and elapsed < spawn_delay:
		return false
	if has_pop_trigger and not _popped:
		return false
	if has_retract_feet and _retracted_d11:
		return false
	if has_shuttle and (_e2_state == "waiting" or _e2_state == "vanished"):
		return false
	# Fix round 2 (H1): during the handover the E2 disc is hidden
	# behind the left block -- no disc, no lethality.
	if has_shuttle and _e2_state == "handover":
		return false
	# D14: burst saws (L067 B) are visible only inside their on
	# window (periodic, attempt clock, phase-locked to P1).
	if has_burst and burst_period > 0.0:
		if fposmod(elapsed - burst_phase, burst_period) >= burst_on:
			return false
	# D14: a re-entering roll saw (L068 C) is hidden during the
	# re-entry gap (after it reaches to_x, before it re-enters).
	if roll_return_hide and roll_reentry_s > 0.0 and roll_speed > 0.0:
		var total := _roll_from.distance_to(_roll_to)
		var roll_dur := total / roll_speed
		var cyc := roll_dur + roll_reentry_s
		if cyc > 0.0 and fposmod(elapsed, cyc) >= roll_dur:
			return false
	return true


func _update_saw_d11(delta: float) -> void:
	# A/B growth + roll + shrink (D11-13-REVISED: ONE-SHOT per
	# attempt). The patrol freezes at the trigger centre while the
	# disc grows, rolls to to_x at 450 px/s, then shrinks at to_x
	# (shrink gated on roll completion, D11-AB-1); after the shrink
	# the patrol resumes from to_x moving inward and never re-arms.
	if has_growth_trigger:
		if _seq_state == "patrol":
			if player != null and player.global_position.distance_to(_patrol_pos) <= growth_trigger_dist:
				_seq_state = "growing"
				_seq_t = 0.0
				_seq_trigger_cx = _patrol_pos.x
		elif _seq_state == "growing":
			_seq_t += delta
			if _seq_t >= _t_grow:
				_seq_state = "rolling"
				_roll_from = Vector2(_seq_trigger_cx, roll_y)
				_roll_to = Vector2(roll_to_x, roll_y)
				_roll_dist = absf(roll_to_x - _seq_trigger_cx)
		elif _seq_state == "rolling":
			_seq_t += delta
			var roll_dur := _roll_dist / roll_speed if roll_speed > 0.0 else 0.0
			if _seq_t >= _t_grow + roll_dur:
				_seq_state = "shrinking"
				_shrink_at = maxf(_t_shrink_nominal, _seq_t)
		elif _seq_state == "shrinking":
			_seq_t += delta
			if _seq_t >= _shrink_at + _shrink_dur:
				_seq_state = "done"
				_patrol_s = (Vector2(roll_to_x, roll_y) - saw_rest).dot(_path_dir)
				var mid_s := _path_leg * 0.5
				_patrol_dir = -1.0 if _patrol_s >= mid_s else 1.0
				_patrol_pos = saw_rest + _path_dir * _patrol_s
	# C crossing (D11-C-1-REVISED fix round 2, M1): the shrink
	# fires when the hero's leading edge is within 70 px of the
	# disc's near edge at r88 (disc left 646-88=558; 558-70-7.5
	# hero half-width = 480.5).
	# Fix round 1 (D11-C-TRIG): the trigger is distance-based
	# (|hero_cx - disc_rest_cx| <= 165.5 = r88+70+7.5), NOT a
	# one-sided `hero.x >= 480.5`. The one-sided test fires at
	# spawn in nightmare (the mirrored hero starts at x1174 >=
	# 480.5), growing the disc to r204 on the ledge and killing
	# him before he moves. The distance test fires at cx480.5
	# (normal, approaching from the left) and at cx799.5
	# (nightmare, approaching from the right) -- the same 165.5 px
	# standoff from the disc's rest centre in both modes.
	# `saw_rest` is the (mirrored) rest centre from the data.
	# Fix round 2 (M1): the GROW is hero-triggered per spec §6
	# (hero cx >= 800 in 720, i.e. >= 154 px past the rest
	# centre on the far side), NOT clocked at t=2.44. The
	# official hero at cx821 survives by OUTRUNNING the grow
	# (cx886 by grow end); frozen physics permits the same
	# (243 px/s * 0.27 s = ~65 px, landing at ~865, outside the
	# 850 span). A hero who stops short of 800 never triggers
	# the grow -- the disc holds at r25 (the official's grow is
	# likewise hero-triggered, §8 #2). The roll itself stays
	# clocked from the crossing trigger (saw_centre_now).
	# Fix round 2 (H2): the respawn-dip clock advances here
	# (only while no crossing is running; the crossing timeline
	# takes over once triggered).
	if has_opening_keys:
		if _respawned and _crossing_t < 0.0:
			_respawn_t += delta
		if _crossing_t < 0.0:
			if player != null and absf(player.global_position.x - saw_rest.x) <= 165.5:
				_crossing_t = 0.0
				_cross_side = signf(player.global_position.x - saw_rest.x)
		else:
			_crossing_t += delta
			if not _grow_started and _crossing_t >= _cross_grow_start_t and player != null:
				var side := signf(player.global_position.x - saw_rest.x)
				if side != 0.0 and side == -_cross_side and absf(player.global_position.x - saw_rest.x) >= 154.0:
					_grow_started = true
					_grow_t = _crossing_t
	# D gap-saw retract (D11-D-2): when the hero's feet first reach
	# y>=578 the retract arms; after retract_delay_s (0.17 upper /
	# 0.65 lower) the saw vanishes, latched for the attempt.
	if has_retract_feet:
		if _retract_armed_at < 0.0 and player != null:
			var feet_y := player.global_position.y + 19.5
			if feet_y >= retract_feet_y:
				_retract_armed_at = elapsed
		if _retract_armed_at >= 0.0 and elapsed >= _retract_armed_at + retract_delay:
			_retracted_d11 = true
	# D drop-saw pop (D11-D-3): pops when the hero is inside the drop
	# slot (cx 814-862) AND his feet are at/below y320 (his top has
	# passed the disc's band, so the pop cannot kill him on the drop).
	if has_pop_trigger and not _popped and player != null:
		var hero_cx := player.global_position.x
		var feet_y2 := player.global_position.y + 19.5
		if hero_cx >= pop_x_min and hero_cx <= pop_x_max and feet_y2 >= pop_feet_y_min:
			_popped = true
	# E2 shuttle spawn (D11-1): spawns at the top-right 2.0 s after
	# the hero's centre-x first CROSSES the room's middle (cx 640).
	# A crossing (sign-change) test, like the trigger_x latch, so
	# the mirrored level arms the same way (the hero crosses 640
	# moving left there); a one-directional >= test would arm at
	# spawn in nightmare (hero starts at x1078 >= 640). After a
	# full cycle ends at the bottom-right it vanishes and respawns
	# at the top-right 1.0 s later (loop).
	if has_shuttle:
		if _e2_state == "waiting":
			if player != null:
				var px := player.global_position.x
				if _e2_spawn_armed_at < 0.0 and (_prev_hero_x_d11 - shuttle_spawn_cx) * (px - shuttle_spawn_cx) <= 0.0 and px != _prev_hero_x_d11:
					_e2_spawn_armed_at = elapsed
				_prev_hero_x_d11 = px
			if _e2_spawn_armed_at >= 0.0 and elapsed >= _e2_spawn_armed_at + shuttle_spawn_delay:
				_e2_state = "top"
				_e2_state_t = 0.0
		else:
			_e2_state_t += delta
			var dur := 0.0
			match _e2_state:
				"top":
					dur = _e2_top_dur
				"handover":
					dur = shuttle_handover_s
				"bottom":
					dur = _e2_bot_dur
				"vanished":
					dur = shuttle_respawn_delay
			if dur > 0.0 and _e2_state_t >= dur:
				_e2_state_t = 0.0
				match _e2_state:
					"top":
						_e2_state = "handover"
					"handover":
						_e2_state = "bottom"
					"bottom":
						_e2_state = "vanished"
					"vanished":
						_e2_state = "top"
	# Triangle patrol walker (stateful, D11-13): advances only while
	# patrolling (A/B before the trigger / after the sequence, E1
	# after its spawn delay). Clamps only at the end it is moving
	# toward, so resuming from outside the range (A to_x 1100)
	# walks in cleanly instead of teleporting to the range end.
	var patrol_active := false
	if has_path and saw_wave == "triangle":
		if has_growth_trigger:
			patrol_active = _seq_state == "patrol" or _seq_state == "done"
		elif has_spawn_delay:
			patrol_active = elapsed >= spawn_delay
		else:
			patrol_active = true
	if patrol_active:
		var sp := _patrol_speed_out if _patrol_dir > 0.0 else _patrol_speed_back
		_patrol_s += _patrol_dir * sp * delta
		if _patrol_dir > 0.0 and _patrol_s >= _path_leg:
			_patrol_s = _path_leg
			_patrol_dir = -1.0
		elif _patrol_dir < 0.0 and _patrol_s <= 0.0:
			_patrol_s = 0.0
			_patrol_dir = 1.0
		_patrol_pos = saw_rest + _path_dir * _patrol_s
	# Rideable top (D11-12): the 24x6 platform follows the disc top;
	# disabled while hidden and, for E2, during the handover (the
	# disc is hidden behind the block there: not lethal, no
	# standable surface -- fix round 2, H1).
	if _ride_body != null:
		var ride_active := _saw_visible() and not (has_shuttle and _e2_state == "handover")
		if ride_active:
			var c := saw_centre_now()
			var rnow := saw_radius_now()
			_ride_body.position = Vector2(c.x, c.y - rnow + 3.0)
			_ride_shape.disabled = false
		else:
			_ride_shape.disabled = true


func saw_centre_now() -> Vector2:
	if _dormant:
		return saw_rest
	if has_snap:
		return _snap_centre_now()
	if has_shuttle:
		return _shuttle_centre_now()
	if has_opening_keys:
		if _crossing_t >= 0.0:
			return _roll_pos_at(_crossing_t)
		return saw_rest
	if has_path and period > 0.0:
		if saw_wave == "triangle":
			if has_growth_trigger:
				match _seq_state:
					"growing":
						return Vector2(_seq_trigger_cx, roll_y)
					"rolling":
						return _roll_pos_at(_seq_t - _t_grow)
					"shrinking":
						return Vector2(roll_to_x, roll_y)
					_:
						return _patrol_pos
			return _patrol_pos
		var f := 0.5 - 0.5 * cos(TAU * fposmod(elapsed, period) / period)
		return saw_rest.lerp(path_end, f)
	if has_swing and swing_period > 0.0:
		var ang := deg_to_rad(swing_arc) * 0.5 * sin(TAU * elapsed / swing_period)
		return swing_pivot + (saw_rest - swing_pivot).rotated(ang)
	# D14: a pure roll saw (roll with no path -- L068 C) rolls on
	# the attempt clock with re-entry (see _roll_pos_at). Saws
	# with a path return in the path branch above, so this only
	# catches the pure roll.
	if has_roll:
		return _roll_pos_at(elapsed)
	# Door 15 recheck fix round 1 (G-1): a plain static saw with
	# `saw_shift` (L072 row only) reports its shifted centre -- the
	# row slides right after the qualifying bottom-wrap exit.
	# saw_shift_now() is 0.0 without the field, so every other
	# plain saw is untouched.
	return saw_rest + Vector2(saw_shift_now(), 0.0)


func saw_centres_now() -> Array:
	# D11-14: during a snap switch the saw is at BOTH mounts (draw
	# both, kill both). Every other saw has exactly one centre.
	# Mirrors check_levels.py saw_centres_at and autopilot.gd
	# _saw_centres_at.
	if has_snap:
		var cycle := 2.0 * (snap_dwell + snap_switch)
		var u := fposmod(elapsed, cycle)
		var start_side := snap_a if snap_start == "a" else snap_b
		var other_side := snap_b if snap_start == "a" else snap_a
		if (u >= snap_dwell and u < snap_dwell + snap_switch) or (u >= 2.0 * snap_dwell + snap_switch and u < cycle):
			return [start_side, other_side]
		return [saw_centre_now()]
	return [saw_centre_now()]


func _pulse_radius_at(t: float) -> float:
	# D14 pulse waveform (L069 D disc), frames at 30 fps:
	# grow (r_min->r_max) -> hold_max (r_max) -> shrink
	# (r_max->r_min) -> hold_min (r_min) -> decay -> hold_small.
	# The decay is a MODEL shape (§7 D14-3, not in the dict): the
	# disc grows r_min->178 over the first 40 fr of the decay,
	# then decays 178->46 over the remaining decay frames; the
	# hold_small sits at r46 (the decay end). Total cycle 605 fr
	# = 20.17 s, then it repeats. All times are in seconds here
	# (frames / 30).
	var grow_s := pulse_grow_fr / 30.0
	var hold_max_s := pulse_hold_max_fr / 30.0
	var shrink_s := pulse_shrink_fr / 30.0
	var hold_min_s := pulse_hold_min_fr / 30.0
	var decay_s := pulse_decay_fr / 30.0
	var hold_small_s := pulse_hold_small_fr / 30.0
	var cyc := grow_s + hold_max_s + shrink_s + hold_min_s + decay_s + hold_small_s
	if cyc <= 0.0:
		return pulse_r_min
	var u := fposmod(t, cyc)
	if u < grow_s:
		var f := u / grow_s if grow_s > 0.0 else 1.0
		return lerpf(pulse_r_min, pulse_r_max, f)
	u -= grow_s
	if u < hold_max_s:
		return pulse_r_max
	u -= hold_max_s
	if u < shrink_s:
		var f2 := u / shrink_s if shrink_s > 0.0 else 1.0
		return lerpf(pulse_r_max, pulse_r_min, f2)
	u -= shrink_s
	if u < hold_min_s:
		return pulse_r_min
	u -= hold_min_s
	if u < decay_s:
		# MODEL decay shape: r_min -> 178 over the first 40 fr,
		# then 178 -> 46 over the rest (the official mid-decay
		# grows to r~180 then decays to r~46, §5 D).
		var decay_grow_s := 40.0 / 30.0
		if u < decay_grow_s:
			var f3 := u / decay_grow_s if decay_grow_s > 0.0 else 1.0
			return lerpf(pulse_r_min, 178.0, f3)
		var f4 := (u - decay_grow_s) / maxf(decay_s - decay_grow_s, 0.001)
		return lerpf(178.0, 46.0, clampf(f4, 0.0, 1.0))
	return 46.0


func saw_radius_now() -> float:
	# D14: the pulse radius (L069 D disc) -- attempt-clocked
	# waveform in frames at 30 fps (see _pulse_radius_at).
	# Mirrors check_levels.py saw_radius_at's pulse handling and
	# autopilot.gd _saw_radius_at.
	if has_pulse:
		return _pulse_radius_at(elapsed)
	# D11: the radius follows the radius_keys timeline. A/B: the
	# keys during the growth, max during the roll (the shrink is
	# gated on roll completion, D11-AB-1), a lerp max->rest during
	# the shrink, rest after. C: opening keys on the stage clock
	# (attempt 1) or the respawn dip after a retry (H2: r25 ->
	# r88 over ~1.06 s, no spike replay); crossing keys on the
	# crossing clock with the grow hero-triggered (M1: hold r25
	# until the hero is >= 154 px past the rest centre on the
	# far side, then grow to r204). Mirrors check_levels.py
	# saw_radius_at and autopilot.gd _saw_radius_at (envelope).
	if has_opening_keys:
		if _crossing_t >= 0.0:
			# Fix round 2 (M1): the grow is hero-triggered. Before
			# the shrink ends the keys run as written (88 -> 25);
			# after that the disc HOLDS at r25 until the hero is
			# >= 154 px past the rest centre on the far side
			# (cx >= 800 normal), then grows 25 -> 204 over
			# _cross_grow_dur (0.27 s) and holds at 204. The
			# checker/autopilot keep the clocked keys as their
			# envelope (D11-11 / M4: triggered timelines are
			# covered by the saw-measure probe, not the parity
			# comparison).
			if _crossing_t < _cross_grow_start_t:
				return _radius_keys_at(radius_keys_crossing, _crossing_t)
			if not _grow_started:
				return _cross_grow_r0
			var u := clampf((_crossing_t - _grow_t) / _cross_grow_dur, 0.0, 1.0)
			return lerpf(_cross_grow_r0, _cross_grow_r1, u)
		# Fix round 2 (H2): after a respawn the opening keys do
		# NOT replay (no second kill spike): the disc dips to
		# r25 and regrows to r88 over ~1.06 s (the dip keys
		# derived from the opening timeline), then holds r88
		# until the crossing trigger fires.
		if _respawned:
			return _radius_keys_at(_respawn_dip_keys, _respawn_t)
		return _radius_keys_at(radius_keys_opening, elapsed)
	if has_radius_keys:
		if _seq_state == "growing":
			return _radius_keys_at(radius_keys, _seq_t)
		if _seq_state == "rolling":
			return _max_r
		if _seq_state == "shrinking":
			var u := clampf((_seq_t - _shrink_at) / _shrink_dur, 0.0, 1.0) if _shrink_dur > 0.0 else 1.0
			return lerpf(_max_r, _last_key_r, u)
		if _seq_state == "done":
			return _last_key_r
		return radius
	return radius


func live_state() -> Dictionary:
	# Live saw state for autopilot drivers / probes (D10 pattern:
	# the driver reads the runtime, never the analytic model).
	return {
		"centre": saw_centre_now(),
		"centres": saw_centres_now(),
		"radius": saw_radius_now(),
		"seq_state": _seq_state,
		"seq_t": _seq_t,
		"crossing_t": _crossing_t,
		"e2_state": _e2_state,
		"e2_state_t": _e2_state_t,
		"visible": _saw_visible(),
		"retracted": _retracted_d11,
		"popped": _popped,
		"elapsed": elapsed,
		"respawned": _respawned,
		"respawn_t": _respawn_t,
		"grow_started": _grow_started,
		# D14: pulse / burst / roll-re-entry state for drivers.
		"has_pulse": has_pulse,
		"has_burst": has_burst,
		"roll_return_hide": roll_return_hide,
		"roll_reentry_s": roll_reentry_s,
		# Door 17: ball live state for drivers / probes.
		# Door 18: saw-column / square-saw live state.
		"saw_column_centres": saw_column_centres_now() if htype == "saw_column" else [],
		"saw_column_visible": saw_column_is_visible() if htype == "saw_column" else false,
		"square_saw_centre": Vector2(rect.position.x, rect.position.y) if htype == "square_saw" else Vector2.ZERO,
		"square_saw_visible": square_saw_is_visible() if htype == "square_saw" else false,
		"square_saw_angle": square_saw_angle_now() if htype == "square_saw" else 0.0,
		"ball_centre": ball_centre_now() if htype == "ball" else Vector2.ZERO,
		"ball_radius": ball_radius_now() if htype == "ball" else 0.0,
		"ball_visible": ball_is_visible() if htype == "ball" else false,
		"ball_activated": _ball_activated,
		"ball_falling": _ball_falling,
		"ball_vx": _ball_vx,
	}



func popup_up() -> bool:
	if not has_period or period <= 0.0:
		return true
	# A1 (user decision, 26 Nov 2026, 13:39 PKT — F-AUDIT-3 fix round 2):
	# `phase` is the ABSOLUTE first-pop time, not a modulo offset.
	# First pop at elapsed == phase, then every `period` after.
	# PRE-PHASE BEHAVIOUR (strict A1): the hazard is DOWN until its
	# first pop at `phase` — nothing is up before then. This removes
	# the wrapped early UP window [0, phase + on_time - period) that
	# the old fposmod semantics gave hazards with phase + on_time >
	# period (15 shipped popup hazards, L111-L160; the only two
	# reachable inside their windows, L157/L160, get EASIER at the
	# start, never harder). Mirrors tools/check_levels.py
	# popup_up_at() and tools/autopilot/autopilot.gd _popup_up() —
	# the three must never drift. Pillars (_update_pillar) and dashed
	# platforms keep their old modulo semantics; this change is
	# pop-up spikes only.
	if elapsed < phase:
		return false
	return fposmod(elapsed - phase, period) < on_time


func set_retracted(v: bool) -> void:
	# Door 8 D8-9: warp-driven retract (L036 shaft teeth). kills()
	# already returns false and _draw_spikes() already draws nothing
	# while retracted (D7-8); this only flips the flag. reset_state()
	# restores it (teeth ON at spawn/respawn).
	retracted = v
	queue_redraw()


# Door 15 D15-2/D15-3 (02 Dec 2026): the runtime fires a bottom
# wrap event on this hazard. Window form: fires only when the
# exit was a BOTTOM exit whose centre-x falls inside
# [x_min, x_max]. Wrap-count form: fires only when the exit was
# a BOTTOM exit and it is the Nth bottom wrap of the attempt
# (bottom_wrap_count is the runtime's per-attempt counter, reset
# on retry). Latched: a second qualifying exit does not re-fire
# (the teeth are already up). The pop itself is delayed by
# exit_bottom_delay via trigger_active().
func fire_exit_bottom(edge: String, exit_cx: float, bottom_wrap_count: int) -> void:
	if not has_exit_bottom or triggered:
		return
	if edge != "bottom":
		return
	if exit_bottom_is_window:
		if exit_cx < exit_bottom_x_min or exit_cx > exit_bottom_x_max:
			return
	else:
		if bottom_wrap_count != exit_bottom_wrap_count:
			return
	triggered = true
	trigger_time = elapsed
	queue_redraw()


# Door 15 recheck fix round 1 (G-1): the runtime fires the saw
# shift on a bottom-wrap exit. Fires only when the exit centre-x
# falls on the `dir` side of saw_shift_x_max (dir "left": exit_cx
# < x_max -- disc 4's rest centre, 452, in normal play; dir
# "right": exit_cx > x_max -- the mirrored threshold, 828, in
# nightmare). The slide itself is timed off `elapsed` via
# saw_shift_now(). Latched: a second qualifying exit does not
# re-fire (the row is already shifted). Reset per attempt by
# reset_state().
func fire_saw_shift(exit_cx: float) -> void:
	if not has_saw_shift or _saw_shift_t >= 0.0:
		return
	if saw_shift_dir == "right":
		if exit_cx <= saw_shift_x_max:
			return
	elif exit_cx >= saw_shift_x_max:
		return
	_saw_shift_t = elapsed
	queue_redraw()


func saw_shift_now() -> float:
	# Current rightward offset of the saw row (0.0 at rest, ramping
	# linearly to saw_shift_px over saw_shift_dur after the fire).
	if not has_saw_shift or _saw_shift_t < 0.0:
		return 0.0
	if saw_shift_dur <= 0.0:
		return saw_shift_px
	return saw_shift_px * clampf((elapsed - _saw_shift_t) / saw_shift_dur, 0.0, 1.0)


# Door 15 D15 (fix round): the runtime arms the floor wave when the
# P2 retract fires. The rise starts floor_wave_delay after the arm
# (the delay is slaved to P2's retract, not to load). Latched per
# attempt; reset_state() clears it (single-frame restore on death).
func arm_floor_wave() -> void:
	if not has_floor_wave or _fw_armed:
		return
	_fw_armed = true
	_fw_start = elapsed + floor_wave_delay
	queue_redraw()


func floor_wave_progress() -> float:
	# 0.0 = fully DOWN (non-lethal, outline only), 1.0 = fully UP.
	if not has_floor_wave or not _fw_armed or _fw_start < 0.0:
		return 0.0
	if floor_wave_duration <= 0.0:
		return 1.0 if elapsed >= _fw_start else 0.0
	return clampf((elapsed - _fw_start) / floor_wave_duration, 0.0, 1.0)


# Door 16 D16-10 (02 Dec 2026): the runtime fires the teeth
# wave when the hero crosses wave_trigger_x moving right AND >= 1
# death has occurred AND >= wave_cooldown_s has passed since the
# last death. The hazard owns only the sweep animation + lethality
# (the runtime owns the death count and reads this hazard's
# `elapsed` -- the attempt clock -- for the cooldown). No-op while
# already sweeping/retracting (one wave per crossing).
func start_teeth_wave(dir := 1.0) -> void:
	if htype != "teeth_wave" or _wave_state != "":
		return
	_wave_state = "sweeping"
	_wave_t = 0.0
	# D16-NM (02 Dec 2026): the sweep direction is passed by the
	# runtime (door right of the span => +1, door left => -1 --
	# the nightmare mirror puts the door on the left, so the wave
	# sweeps right->left there). The front starts at the sweep's
	# near edge and travels to the far edge.
	_wave_dir = 1.0 if dir >= 0.0 else -1.0
	_wave_front_x = rect.position.x if _wave_dir > 0.0 else rect.end.x
	queue_redraw()


func _update_wave(delta: float) -> void:
	if _wave_state == "sweeping":
		_wave_t += delta
		if _wave_dir > 0.0:
			_wave_front_x = rect.position.x + wave_sweep_speed * _wave_t
			if _wave_front_x >= rect.end.x:
				_wave_front_x = rect.end.x
				# Rev. 4.5 cycle 2 (F-1): the official front stops at
				# the span end (x~1004) and HOLDS ~0.1 s before the
				# all-at-once retract; hold there, teeth still up.
				_wave_state = "holding" if wave_hold_s > 0.0 else "retracting"
				_wave_t = 0.0
		else:
			_wave_front_x = rect.end.x - wave_sweep_speed * _wave_t
			if _wave_front_x <= rect.position.x:
				_wave_front_x = rect.position.x
				_wave_state = "holding" if wave_hold_s > 0.0 else "retracting"
				_wave_t = 0.0
	elif _wave_state == "holding":
		_wave_t += delta
		if _wave_t >= wave_hold_s:
			_wave_state = "retracting"
			_wave_t = 0.0
	elif _wave_state == "retracting":
		_wave_t += delta
		if _wave_t >= wave_retract_s:
			_wave_state = ""
			_wave_t = 0.0


func _update_spiral(delta: float) -> void:
	if _spiral_t < 0.0:
		return
	if elapsed - _spiral_t >= spiral_materialise_s:
		_spiral_t = -1.0
		queue_redraw()


# ---- Door 17 ball (D17-1) ----

func _ball_natural_half_period() -> float:
	# Rise/fall time of the gravity bounce (apex <-> trough).
	var rng := ball_trough_y - ball_apex_y
	if ball_g <= 0.0 or rng <= 0.0:
		return 0.0
	return sqrt(2.0 * rng / ball_g)


func _ball_loop_period() -> float:
	# Loop period actually run: the specified period, or the natural
	# one when it is longer (D17-IMPL-1 -- the ball dwells at the
	# trough for the difference).
	var nat := 2.0 * _ball_natural_half_period()
	return maxf(period, nat)


func _ball_gravity_cy(t: float) -> float:
	# Steady gravity loop centre y at attempt-time t, pinned by the
	# anchor (a trough at ball_anchor_at, or an apex there).
	var rng := ball_trough_y - ball_apex_y
	var t_half := _ball_natural_half_period()
	var v0 := sqrt(2.0 * ball_g * rng) if ball_g > 0.0 and rng > 0.0 else 0.0
	var per := _ball_loop_period()
	var dwell := per - 2.0 * t_half
	if ball_anchor_event == "apex":
		# Phase measured from the apex: fall (t_half), dwell at the
		# trough, rise (t_half).
		var p := fposmod(t - ball_anchor_at, per)
		if p < t_half:
			return ball_apex_y + 0.5 * ball_g * p * p
		if p < t_half + dwell:
			return ball_trough_y
		var tr := p - t_half - dwell
		return ball_trough_y - v0 * tr + 0.5 * ball_g * tr * tr
	# Phase measured from the trough: dwell at the trough, rise,
	# fall. The dwell sits FIRST (right after the anchor, while
	# the ball rests at the trough) -- the previous order (rise,
	# then dwell returning the trough) teleported the ball from
	# the apex to the trough for the dwell and back to the apex
	# for the fall (D17-5: the L083 hero died at (601, 574) at
	# 2.20 s on an O ball that the law had teleported to the
	# trough). The apex timing shifts by the dwell (<= 0.027 s
	# for C O, <= 0.008 s for E BOT, 0 for E TOP / C E) -- inside
	# tracker noise; the trough anchor itself is unchanged.
	var p2 := fposmod(t - ball_anchor_at, per)
	if p2 < dwell:
		return ball_trough_y
	if p2 < dwell + t_half:
		var pr := p2 - dwell
		return ball_trough_y - v0 * pr + 0.5 * ball_g * pr * pr
	var tf := p2 - dwell - t_half
	return ball_apex_y + 0.5 * ball_g * tf * tf


func _ball_plunge_wave(u: float) -> float:
	# One B waveform cycle measured from the BOTTOM (trough), rev. 3.5
	# (DESIGN-SPEC rev. 3.5, F-C2/F-L082): return (up, gravity), dwell-top,
	# plunge (down, gravity), dwell-bottom. u in [0, period). Both moving
	# segments are gravity parabolas, NOT smoothstep (the rev. 3.1
	# smoothstep law scored RMS 51-62 px vs the official; gravity scores
	# RMS ~3 px): the segment g is DERIVED from the span and the segment
	# duration (g = 2*span/dur^2), so the parabola starts at rest at the
	# top / arrives at rest at the top and the joins are exact. With the
	# shipped durations (return 1.00 / plunge 1.00, span 218) g = 436
	# px/s^2 -- inside the Skeptic's apex-anchored return fit (g~440,
	# RMS 2.0) and the plunge range (g~420-490). Dwells are 0.0 in the
	# shipped data; the segment structure keeps them so a nonzero dwell
	# still works. The derived-g form also scales correctly under
	# nightmare (durations x0.65 -> g x2.37, the blanket acceleration
	# rule) with no extra mirror code.
	var span := ball_centre_y_down - ball_centre_y_up
	var t0 := ball_wave_return
	var t1 := t0 + ball_wave_dwell_top
	var t2 := t1 + ball_wave_plunge
	if u < t0:
		if ball_wave_return <= 0.0:
			return ball_centre_y_up
		var g_ret := 2.0 * span / (ball_wave_return * ball_wave_return)
		var v0 := g_ret * ball_wave_return
		return ball_centre_y_down - v0 * u + 0.5 * g_ret * u * u
	if u < t1:
		return ball_centre_y_up
	if u < t2:
		var v := u - t1
		if ball_wave_plunge <= 0.0:
			return ball_centre_y_down
		var g_plg := 2.0 * span / (ball_wave_plunge * ball_wave_plunge)
		return ball_centre_y_up + 0.5 * g_plg * v * v
	return ball_centre_y_down


func _ball_plunge_cy(t: float) -> float:
	# B disc centre y at attempt-time t: linear entry descent from
	# ball_entry_from_y at ball_entry_speed until ball_entry_until_s
	# (D17-DATA-7 rev. 3.5 -- the descent runs at 456 px/s straight
	# into the FIRST TROUGH, bottom 522; the rev. 3.1 entry ran at
	# 319 px/s to the UP position), then the waveform loop from the
	# trough (the wave phase origin is the BOTTOM, so the first
	# segment after the entry is the RETURN up).
	if ball_has_entry and ball_entry_kind == "descend":
		if t < ball_entry_until_s:
			return ball_entry_from_y + ball_entry_speed * t
		return _ball_plunge_wave(fposmod(t - ball_entry_until_s, period))
	return _ball_plunge_wave(fposmod(t, period))


func _update_ball_track(delta: float) -> void:
	# A: idle sine until activation, then hero-cx tracking with a
	# rolling sine whose trough follows the thinning platform top
	# (pushed by the runtime via set_ball_roll_trough), then a
	# gravity fall once the runtime fires start_ball_fall().
	if _ball_falling:
		_ball_fall_t += delta
		var tf := _ball_fall_t
		_ball_cy = _ball_fall_cy0 + ball_fall_vy0 * tf + 0.5 * ball_fall_g * tf * tf
		return
	if not _ball_activated:
		# Idle: sine about the rest centre, apex at load (phase 0).
		var ph := TAU * elapsed / ball_period_idle
		_ball_cy = ball_rest.y - ball_amplitude * cos(ph)
		_ball_cx = ball_rest.x
		if player != null:
			var px := player.global_position.x
			# Crossing test (NOT a one-sided test): in nightmare
			# the hero spawns on the far side of the mirrored
			# trigger and a one-sided test would fire at spawn.
			if (_ball_prev_hero_x - ball_trigger_cx) * (px - ball_trigger_cx) <= 0.0 and px != _ball_prev_hero_x:
				_ball_activated = true
				_ball_act_t = elapsed
				# Rolling phase continues the idle phase
				# (cy-continuous to ~1 px: rolling mid/amp 226/36
				# vs idle 225/37).
				_ball_act_phase = fposmod(TAU * elapsed / ball_period_idle, TAU)
				# First rolling trough after activation (drives the
				# thinning trigger): next phase == PI.
				var du := fposmod(PI - _ball_act_phase, TAU) / TAU * ball_period_roll
				_ball_next_trough_at = elapsed + du
				# Snap cx to the hero (hero cx + 5, one frame).
				_ball_cx = px + 5.0
			_ball_prev_hero_x = px
		return
	# Rolling: track the hero cx; sine with the activation phase.
	if player != null:
		_ball_cx = player.global_position.x
		_ball_prev_hero_x = player.global_position.x
	var u := elapsed - _ball_act_t
	var mid := (ball_rolling_apex_y + _ball_roll_trough_cy) * 0.5
	var amp := (_ball_roll_trough_cy - ball_rolling_apex_y) * 0.5
	_ball_cy = mid - amp * cos(TAU * u / ball_period_roll + _ball_act_phase)
	# Trough event: the phase crosses PI (once per trough).
	if _ball_next_trough_at >= 0.0 and elapsed >= _ball_next_trough_at:
		_ball_trough_event = true
		_ball_next_trough_at += ball_period_roll


func _update_ball_gravity(delta: float) -> void:
	# C/D/E vertical law on the attempt clock. Entries override the
	# first cycle only; afterwards the anchor-pinned gravity loop.
	if ball_has_entry and ball_entry_kind == "constant_speed":
		if elapsed < ball_anchor_at:
			# Entry: constant-speed rise (E group) then fall, or a
			# straight fall (O group), until the anchor trough.
			if _ball_entry_phase == "rise":
				_ball_cy -= ball_entry_v * delta
				if ball_entry_apex_y >= 0.0 and _ball_cy <= ball_entry_apex_y:
					_ball_cy = ball_entry_apex_y
					_ball_entry_phase = "fall"
			else:
				_ball_cy += ball_entry_v * delta
				if _ball_cy >= ball_trough_y:
					_ball_cy = ball_trough_y
			return
		_ball_cy = _ball_gravity_cy(elapsed)
		return
	if ball_has_entry and ball_entry_kind == "hold_then_gravity":
		if elapsed < ball_hold_until:
			_ball_cy = ball_rest.y
			return
		if elapsed < ball_first_trough_s:
			# Gravity fall from rest at the spawn apex.
			var tf := elapsed - ball_hold_until
			_ball_cy = ball_rest.y + 0.5 * ball_g * tf * tf
			if _ball_cy >= ball_first_trough_y:
				_ball_cy = ball_first_trough_y
			return
		_ball_cy = _ball_gravity_cy(elapsed)
		return
	_ball_cy = _ball_gravity_cy(elapsed)


func _update_ball_drift(delta: float) -> void:
	# D: horizontal drift -- vx holds 0 until vx_delay_s, then
	# STEPS to ball_vx when vx_ramp_s is 0.0 (or ramps over
	# vx_ramp_s when it is > 0.0), then constant; wall reversal
	# at the data centres (D17-DATA-8, mirrored as points by
	# nightmare.gd). Ball-ball meetings are PASS-THROUGH
	# (DESIGN-SPEC rev. 3.4, D17-D4b): no reversal on contact --
	# the rev. 3.1-3.3 elastic reversal lived in the runtime's
	# _d17_step and is withdrawn (fix-round cycle 2). F1 fix-round (DESIGN-SPEC rev. 3.3 §3 D,
	# D17-D4): the horizontal clock does NOT start at load --
	# vx_delay_s 0.70 s (a separate value from the vertical
	# hold_until_s 0.72, though the two coincide within one
	# 30fps frame -- one release event at st ~0.70-0.72); there
	# is NO ramp (vx_ramp_s 0.0 -- the onset track refutes any
	# ramp; a step at 0.705 fits at RMS 0.31 px).
	# The vertical law is untouched. (Rev. 3.2's 0.45 + 0.5 s
	# ramp was BLOCKED and withdrawn -- wrong coefficient.)
	var dir_sign := 1.0 if _ball_vx >= 0.0 else -1.0
	var ramp := 1.0
	if ball_vx_ramp_s > 0.0:
		ramp = clampf((elapsed - ball_vx_delay_s) / ball_vx_ramp_s, 0.0, 1.0)
	elif elapsed < ball_vx_delay_s:
		ramp = 0.0
	_ball_vx = dir_sign * absf(ball_vx) * ramp
	_ball_cx += _ball_vx * delta
	if ball_wall_cx_max > ball_wall_cx_min:
		if _ball_cx <= ball_wall_cx_min:
			_ball_cx = ball_wall_cx_min
			_ball_vx = absf(_ball_vx)
		elif _ball_cx >= ball_wall_cx_max:
			_ball_cx = ball_wall_cx_max
			_ball_vx = -absf(_ball_vx)


func _update_ball(delta: float) -> void:
	# Door 17 D17-1: per-mode ball motion on the attempt clock
	# (`elapsed`, reset on retry). All modes keep _ball_cx/_ball_cy
	# as the live centre; ball_centre_now() reads them.
	if _ball_vanished:
		# Collapsible ball gone: check the respawn clock.
		if ball_respawn_s > 0.0 and elapsed >= _ball_vanish_t + ball_respawn_s:
			_ball_vanished = false
			_ball_shrink_t = -1.0
			_ball_cx = ball_rest.x
			# C3 fix-round (03 Dec 2026): the respawn centre comes
			# from the anchor law at the current attempt time, NOT
			# the data load reference -- the old ball_rest.y drew
			# one frame up to ~350 px off the law before the loop
			# took over next frame (a visible pop; ride shape stays
			# disabled this frame, so no gameplay effect either way).
			_ball_cy = _ball_gravity_cy(elapsed)
			queue_redraw()
		if _ride_shape != null:
			_ride_shape.disabled = true
		return
	match ball_mode:
		"track":
			_update_ball_track(delta)
		"plunge":
			_ball_cy = _ball_plunge_cy(elapsed)
			_ball_cx = ball_rest.x
		"bounce":
			_update_ball_gravity(delta)
		"drift":
			_update_ball_gravity(delta)
			_update_ball_drift(delta)
	# Collapsible shrink (E 445 ball): first hero touch starts the
	# shrink; the ball vanishes at the end of shrink_s and respawns
	# respawn_s later (D17-E3).
	if ball_collapsible and not _ball_vanished and _ball_shrink_t < 0.0:
		if player != null and _circle_rect(ball_centre_now(), ball_radius_now(), player.player_rect()):
			_ball_shrink_t = elapsed
	if _ball_shrink_t >= 0.0 and not _ball_vanished:
		if elapsed >= _ball_shrink_t + ball_shrink_s:
			_ball_vanished = true
			_ball_vanish_t = elapsed
	# Rideable top follows the disc top (D11-12 pattern).
	if _ride_body != null:
		if ball_is_visible() and ball_mode != "plunge":
			_ride_body.position = Vector2(_ball_cx, _ball_cy - ball_radius_now() + 3.0)
			_ride_shape.disabled = false
		else:
			_ride_shape.disabled = true


func ball_centre_now() -> Vector2:
	return Vector2(_ball_cx, _ball_cy)


func ball_radius_now() -> float:
	# Collapsible ball shrinks Ø94 -> ~60 over shrink_s, then
	# vanishes (D17-E3). Radius interpolates 47 -> 30.
	if ball_collapsible and _ball_shrink_t >= 0.0 and not _ball_vanished:
		var f := clampf((elapsed - _ball_shrink_t) / ball_shrink_s, 0.0, 1.0) if ball_shrink_s > 0.0 else 1.0
		return lerpf(radius, 30.0, f)
	return radius


# Door 18 D18-1 (03 Dec 2026): the runtime hands the SG hazard
# the live rise-slab rects each frame (gap-masking).
func set_d18_slab_rects(rects: Array) -> void:
	_d18_slab_rects = rects


# Door 18 D18-1 (03 Dec 2026): the saw column's current centre x
# (y is the data midpoint, fixed). Before enter_at_s the column is
# off-frame left at x0 (hidden -- saw_column_is_visible() is false).
func saw_column_centre_now() -> Vector2:
	if htype != "saw_column":
		return Vector2.ZERO
	var t := stage_elapsed - saw_col_enter
	if t < 0.0:
		return Vector2(saw_col_x0, rect.get_center().y)
	var span := saw_col_accel - saw_col_enter
	var d := saw_col_speed * minf(t, span) + saw_col_speed2 * maxf(0.0, t - span)
	return Vector2(saw_col_x0 + saw_col_dir * d, rect.get_center().y)


func saw_column_centres_now() -> Array:
	if htype != "saw_column" or not saw_column_is_visible():
		return []
	var c := saw_column_centre_now()
	var out: Array = []
	for yc in saw_col_y_centres:
		out.append(Vector2(c.x, float(yc)))
	return out


func saw_column_is_visible() -> bool:
	return htype == "saw_column" and stage_elapsed >= saw_col_enter


# Door 18 D18-1 (03 Dec 2026): the square saw's rotation angle
# (radians, period 0.55 s per revolution from its appearance).
func square_saw_angle_now() -> float:
	if htype != "square_saw":
		return 0.0
	return TAU * (stage_elapsed - sq_appear) / sq_period


func square_saw_is_visible() -> bool:
	return htype == "square_saw" and stage_elapsed >= sq_appear and stage_elapsed < sq_disappear


# Door 18 D18-1 (03 Dec 2026): the appear-trigger rise progress
# (0 hidden .. 1 full height), on the attempt clock.
func appear_progress() -> float:
	if not has_appear_trigger or not _appear_armed or _appear_t < 0.0:
		return 0.0
	return clampf((elapsed - _appear_t) / APPEAR_RISE_S, 0.0, 1.0)


func ball_is_visible() -> bool:
	return not _ball_vanished


func ball_trough_event() -> bool:
	# Consume-on-read: the runtime polls once per physics frame.
	var e := _ball_trough_event
	_ball_trough_event = false
	return e


func start_ball_fall() -> void:
	# A: the runtime fires this fall_delay_s after the platform is
	# gone (D17-7). One-shot per attempt; the fall is gravity from
	# the current centre (vy0 fall_vy0, g fall_g).
	if _ball_falling:
		return
	_ball_falling = true
	_ball_fall_t = 0.0
	_ball_fall_cy0 = _ball_cy


func set_ball_roll_trough(cy: float) -> void:
	# A: the runtime pushes the live rolling trough (platform top
	# - 51) each frame; the ball's rolling sine follows it.
	_ball_roll_trough_cy = cy


func set_ball_vx(v: float) -> void:
	# D: retained accessor for the live drift velocity. Under
	# rev. 3.4 pass-through (D17-D4b) the runtime no longer
	# flips vx on ball-ball meetings, so nothing calls this in
	# the shipped law; wall reversal is inside _update_ball_drift.
	_ball_vx = v


func ball_vx_now() -> float:
	return _ball_vx


func _draw_ball() -> void:
	# Door 17 D17-1: smooth solid disc in platform colour, no
	# teeth, no outline, no mount. The B disc draws its full circle
	# (the viewport clips it); a vanished collapsible ball draws
	# nothing.
	if not ball_is_visible():
		return
	var c := ball_centre_now()
	var rnow := ball_radius_now()
	draw_circle(c, rnow, plat_col)


func wave_is_sweeping() -> bool:
	return _wave_state == "sweeping" or _wave_state == "holding"


func spiral_is_visible() -> bool:
	return _spiral_t >= 0.0


func trigger_active() -> bool:
	# Door 15 D15-2/D15-3 (02 Dec 2026): an exit_bottom hazard is
	# DOWN at spawn (no trigger_x latch) and activates
	# exit_bottom_delay after the runtime fires it. The delay is
	# the field's own delay_s, NOT the schema `delay` (which is
	# 0.0 here and whose 0.25 s floor does not apply).
	if has_exit_bottom:
		return triggered and elapsed >= trigger_time + exit_bottom_delay
	# Door 15 recheck fix round 1 (G-4 / D-L075-2, 02 Dec 2026):
	# an approach/stand-gated strip is DOWN at spawn (no trigger_x
	# latch) and activates the instant its trigger fires
	# (trigger_time is stamped by the approach/stand latch in
	# _physics_process; there is no delay field on these triggers).
	# The old fallthrough (`if not has_trigger: return true`) made
	# both L075 strips UP and lethal from load -- the approach /
	# stand gating was flag-only. L071/L073 exit_bottom strips
	# (above) and every other door's plain (no-trigger) hazards
	# are unaffected: this branch only fires when the hazard
	# carries approach_trigger or stand_trigger, which no other
	# door's hazard does.
	if has_approach_trigger or has_stand_trigger:
		return triggered and elapsed >= trigger_time
	if not has_trigger:
		return true
	return triggered and elapsed >= trigger_time + delay


# Door 12 D12: a pop-blocks spike is live only inside one of its
# STAGE-clock windows (fix round 1, F1 -- was attempt-clock, which
# made 5 of 6 windows unreachable); with no pop_blocks_s it is
# always live.
func pop_active() -> bool:
	if pop_blocks_s.is_empty():
		return true
	for w in pop_blocks_s:
		var win: Array = w
		if win.size() >= 2 and stage_elapsed >= float(win[0]) and stage_elapsed < float(win[1]):
			return true
	return false


# Door 18 D18-1 (03 Dec 2026): split a spike strip rect into
# the gap sub-rects NOT covered by any live rise-slab x-span
# (the SG teeth live only in the gaps between the slabs).
func _d18_sg_gap_rects(strip: Rect2) -> Array:
	var spans: Array = []
	for sr in _d18_slab_rects:
		var r: Rect2 = sr
		spans.append(Vector2(r.position.x, r.end.x))
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array = []
	var x := strip.position.x
	for sp in spans:
		if float(sp.y) <= x:
			x = maxf(x, float(sp.y))
			continue
		if float(sp.x) > x:
			out.append(Rect2(x, strip.position.y, float(sp.x) - x, strip.size.y))
		x = maxf(x, float(sp.y))
	if x < strip.end.x:
		out.append(Rect2(x, strip.position.y, strip.end.x - x, strip.size.y))
	return out


func kills(prect: Rect2) -> bool:
	# Door 22 (09 Dec 2026): bomb hazards never kill from the
	# hazard node -- the runtime enforces the face law
	# (DESIGN-SPEC section 4.3) in _d22_kill_step.
	if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
		return false
	# Door 23 (10 Dec 2026): bullet hazards never kill from the
	# hazard node -- the runtime enforces the bullet law
	# (DESIGN-SPEC section 4: full 44x32 rect lethal) in
	# _d23_kill_step.
	if htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
		return false
	# Door 24 (10 Dec 2026): the descending ceiling and the ceiling
	# band never kill from the hazard node -- the runtime enforces
	# the head-vs-edge law (L119) and the head-vs-y140 law (L120)
	# in _d24_kill_step.
	if htype in ["descending_ceiling", "ceiling_band"]:
		return false
	# Door 28: runtime enforces station teeth / circuit saw /
	# homing block lethality in _d28_step.
	if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
		return false
	if not trigger_active():
		return false
	if htype == "spikes":
		# D7-8: a retracted strip kills nothing (teeth are gone).
		if retracted:
			return false
		# Door 17 D17-4 (03 Dec 2026): spawn-delayed spikes (L084)
		# kill nothing before their delay (attempt clock `elapsed`
		# -- the attempt reset re-hides them, D17-IMPL-2).
		if has_spawn_delay and elapsed < spawn_delay:
			return false
		# Door 12 D12: a pop-blocks spike kills nothing outside
		# its windows.
		if not pop_active():
			return false
		if has_period and not popup_up():
			return false
		# Door 15 D15 (fix round): a floor-wave segment kills only
		# while risen (progress > 0), and only in its risen part:
		# the partial rect rises from the floor (tips y716-44*p).
		if has_floor_wave:
			var p := floor_wave_progress()
			if p <= 0.0:
				return false
			var rise_h := rect.size.y * p
			var partial := Rect2(rect.position.x, rect.end.y - rise_h, rect.size.x, rise_h)
			return partial.intersects(prect)
		# Door 15 recheck fix round 2 (D-L075-3): a strip carrying
		# `lethal_ramp_s` kills only once its lethality ramp has
		# completed (lethal_ramp_s after the pop start), and only
		# in the drawn-teeth rect (height = rect height * the draw
		# pop, which is full by then since lethal_ramp_s >
		# POP_TIME). Before the ramp completes the strip is
		# non-lethal even though teeth are already drawn -- the
		# official hero stands overlapped by full teeth for
		# ~0.067 s before dying (E1 f0089 full, f0091 death).
		if has_lethal_ramp:
			var td2 := exit_bottom_delay if has_exit_bottom else delay
			var pop_start := trigger_time + td2
			if elapsed < pop_start + lethal_ramp_s:
				return false
			var pop2 := clampf((elapsed - pop_start) / POP_TIME, 0.0, 1.0)
			var teeth_h := rect.size.y * pop2
			var teeth_rect := Rect2(rect.position.x, rect.end.y - teeth_h, rect.size.x, teeth_h)
			return teeth_rect.intersects(prect)
		# Door 18 D18-1: an appear-triggered strip kills nothing
		# before its trigger, and only in its risen part while
		# rising (the partial rect rises from the base over
		# APPEAR_RISE_S, draw + kill together). With live slab
		# rects (the L089 SG), only the gap columns kill -- a
		# tooth column whose centre x lies within a slab's live
		# x-span is masked (the official's teeth live only in the
		# gaps).
		if has_appear_trigger:
			var ap := appear_progress()
			if ap <= 0.0:
				return false
			var rise_h2 := rect.size.y * ap
			var partial2 := Rect2(rect.position.x, rect.end.y - rise_h2, rect.size.x, rise_h2)
			if _d18_slab_rects.is_empty():
				return partial2.intersects(prect)
			for gr in _d18_sg_gap_rects(partial2):
				if gr.intersects(prect):
					return true
			return false
		if not _d18_slab_rects.is_empty():
			for gr in _d18_sg_gap_rects(rect):
				if gr.intersects(prect):
					return true
			return false
		return rect.intersects(prect)
	if htype == "saw":
		if not _saw_visible():
			return false
		var rnow := saw_radius_now()
		# D14: lethal_r -- the disc is lethal only while its
		# current radius exceeds lethal_r (L069 D: non-lethal
		# at r<=28, the win -- the hero falls through the small
		# disc to the door and survives).
		if has_lethal_r and rnow <= lethal_r:
			return false
		for c in saw_centres_now():
			# D11-12-SURFACE (fix round 1, 30 Nov 2026): disc-surface
			# test, replacing the flat top+2 rule. The hero is safe
			# while his FEET are above the disc surface at his
			# horizontal offset (the surface is the circle's top arc:
			# surf_y = cy - sqrt(r^2 - dx^2)). Standing on top
			# (dx=0, feet=cy-r) is safe; dropping off the side
			# (dx=30, feet=180, surf=182.5) is safe; walking into
			# the side (feet=196, dx=20, surf=176.4) is NOT safe.
			# The 2 px tolerance covers float error at the tangent.
			# Jumping UP through the disc still kills (velocity < 0).
			if rideable and player != null:
				var feet_y := prect.end.y
				var hero_cx := prect.get_center().x
				var dx := absf(hero_cx - c.x)
				if player.velocity.y >= -1.0 and dx < rnow:
					var surf_y: float = c.y - sqrt(maxf(rnow * rnow - dx * dx, 0.0))
					if feet_y <= surf_y + 2.0:
						continue
			if _circle_rect(c, rnow, prect):
				return true
		return false
	if htype == "ball":
		# Door 17 D17-1: circle-vs-hero-rect, same as saw. A
		# vanished collapsible ball kills nothing; a non-lethal
		# ball (B disc, E rideables) never kills. Rideable balls
		# get the D11-12-SURFACE test (no lethal rideable ball
		# ships in D17 -- the law is the type's, not the level's).
		if not ball_is_visible():
			return false
		if not lethal:
			return false
		var bc := ball_centre_now()
		var br := ball_radius_now()
		if rideable and player != null:
			var feet_y2 := prect.end.y
			var hero_cx2 := prect.get_center().x
			var dx2 := absf(hero_cx2 - bc.x)
			if player.velocity.y >= -1.0 and dx2 < br:
				var surf_y2: float = bc.y - sqrt(maxf(br * br - dx2 * dx2, 0.0))
				if feet_y2 <= surf_y2 + 2.0:
					return false
		return _circle_rect(bc, br, prect)
	if htype == "saw_column":
		# Door 18 D18-1: a rigid column of 5 discs -- circle-rect
		# per disc, at the column's current centre. Hidden before
		# enter_at_s (stage clock); never despawns. Lethal (the
		# saw family -- no rideable / surface test).
		if not saw_column_is_visible():
			return false
		for c in saw_column_centres_now():
			if _circle_rect(c, radius, prect):
				return true
		return false
	if htype == "square_saw":
		# Door 18 D18-1: a rotating square -- killed as a circle
		# of r = size/2 (the inscribed circle: the proven att1
		# contact is the hero's right edge ~1094 vs the saw's left
		# edge 1098, within one frame of run motion). Hidden
		# outside [appear_at_s, disappear_at_s] (stage clock).
		if not square_saw_is_visible():
			return false
		var sc := Vector2(rect.position.x, rect.position.y)
		return _circle_rect(sc, sq_size * 0.5, prect)
	if htype == "spiked_column":
		return rect.intersects(prect)
	if htype == "hanging_pillar":
		if pillar_hanging:
			return false
		var r := Rect2(pillar_home + Vector2(0, pillar_offset), rect.size)
		return r.intersects(prect)
	if htype == "teeth_wave":
		# Lethal while sweeping AND while holding at the far edge
		# (rev. 4.5 cycle 2, F-1: the teeth stay UP during the
		# ~0.1 s hold, across the FULL TRAILING region behind the
		# front (rev. 4.4, R-B4: the teeth stay UP behind the
		# front and retract all at once at the end — the old 48 px front
		# band is withdrawn). The hero's body y345-384 overlaps the band
		# y336-350 by 5 px when the front crosses his x (spec §6 L076).
		if _wave_state != "sweeping" and _wave_state != "holding":
			return false
		var trail: Rect2
		if _wave_dir > 0.0:
			trail = Rect2(rect.position.x, rect.position.y, _wave_front_x - rect.position.x, rect.size.y)
		else:
			trail = Rect2(_wave_front_x, rect.position.y, rect.end.x - _wave_front_x, rect.size.y)
		return trail.intersects(prect)
	if htype == "spiral_trap":
		# Lethal only while materialised; the data rect IS the
		# lethal rect (the hero's body y345-384 overlaps it).
		if _spiral_t < 0.0:
			return false
		return rect.intersects(prect)
	return false


func _circle_rect(c: Vector2, r: float, r2: Rect2) -> bool:
	var dx := maxf(r2.position.x - c.x, 0.0)
	dx = maxf(dx, c.x - r2.end.x)
	var dy := maxf(r2.position.y - c.y, 0.0)
	dy = maxf(dy, c.y - r2.end.y)
	return Vector2(dx, dy).length() < r


func _draw() -> void:
	# Door 22 (09 Dec 2026): bomb hazards draw nothing here --
	# the TTBombLayer draws them (falling bombs, blocks,
	# explosion squares, flashes, roller).
	if htype in ["bomb_row", "bomb_single", "bomb_block", "bomb_roller"]:
		return
	# Door 23 (10 Dec 2026): bullet hazards draw nothing here --
	# the TTBulletLayer draws them (flying bullets, guns,
	# telegraph dashes, hanging guns).
	if htype in ["bullet_gun", "bullet_stream", "bullet_volley", "bullet_lane5", "bullet_drift", "bullet_dashrow"]:
		return
	# Door 24 D24 (10 Dec 2026): the ceiling band draws its 8
	# blue blocks; the descending ceiling draws its serration
	# teeth at the live edge (the runtime sets rect to the 8 px
	# band each frame).
	if htype == "ceiling_band":
		_draw_ceiling_band()
		return
	if htype == "descending_ceiling":
		_draw_ceiling_teeth()
		return
	if htype == "teeth_wave":
		_draw_wave()
		return
	if htype == "spiral_trap":
		_draw_spiral()
		return
	if htype == "spikes":
		# F-2: the draw-only block sits BEHIND the teeth (same
		# platform colour, so the seam is invisible); it is drawn
		# even while the teeth are gated off — it is solid level
		# geometry in the official, not part of the hazard.
		if has_draw_block:
			_draw_block()
		# Door 12 D12: a pop-blocks spike draws nothing outside
		# its windows.
		if pop_active():
			_draw_spikes()
	elif htype == "saw":
		_draw_saw()
	elif htype == "saw_column":
		_draw_saw_column()
	elif htype == "square_saw":
		_draw_square_saw()
	elif htype == "ball":
		_draw_ball()
	elif htype == "spiked_column":
		_draw_column()
	elif htype == "hanging_pillar":
		_draw_pillar()


# Door 24 D24 (10 Dec 2026): ceiling-band draw -- the 8 blue
# blocks (trap_col) from the `blocks` field, inside the hazard
# rect (y100-140). The blocks are the band's visual markers; the
# lethal rect is the full-width band (runtime, _d24_kill_step).
func _draw_ceiling_band() -> void:
	for b in ceiling_blocks:
		var pair: Array = b
		if pair.size() != 2:
			continue
		var x0 := float(pair[0])
		var x1 := float(pair[1])
		if x1 <= x0:
			continue
		draw_rect(Rect2(x0, rect.position.y, x1 - x0, rect.size.y), trap_col)


# Door 24 D24 (10 Dec 2026): descending-ceiling serration -- gold
# (plat_col) triangles rising from the live edge, tips at the
# rect top (edge - 8 px), bases at the rect bottom (the edge).
# Recheck fix round 1 (10 Dec 2026, V-3): the pass-1 teeth pointed
# DOWN (wide base at the top, tip at the edge -- gold coverage
# 87%->13% over the band); the official teeth point UP (narrow at
# the top, widening to the mass -- coverage 5%->49%, solid below
# the band). The flip alone is not enough: a full-pitch base would
# read ~87% at the band bottom vs the official ~49%, so each tooth
# is 8 px wide at the base (half the 16 px pitch, centred in its
# cell) -- coverage then rises ~3%->~47% across the band, matching
# the official profile. The runtime sets rect to the 8 px band
# each frame; at rest the band is off-screen so nothing draws.
# The triangles are drawn in level coordinates (like
# _draw_spikes), so the silhouette is serrated against the
# background below the edge.
func _draw_ceiling_teeth() -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var pitch := 16.0
	# Recheck fix round 1 cycle 1 tuning: 9 px nominal base. The
	# rasterised tooth reads ~1 px narrower than nominal at the
	# band bottom (8 px nominal read 37.7%, 10 px read 62.6% vs
	# the official ~48.6%); 9 px nominal reads ~50%.
	var tooth_w := 9.0
	var x := rect.position.x
	while x < rect.end.x:
		var x1 := minf(x + pitch, rect.end.x)
		var cx0 := x + (x1 - x - tooth_w) * 0.5
		var cx1 := cx0 + minf(tooth_w, x1 - x)
		var tip_x := (cx0 + cx1) * 0.5
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx0, rect.end.y),
			Vector2(cx1, rect.end.y),
			Vector2(tip_x, rect.position.y)]), plat_col)
		x = x1


# Door 16 D16-10 (02 Dec 2026): teeth-wave draw -- the teeth stay UP across
# the FULL TRAILING region behind the front (rev. 4.4, R-B4), as a row of
# salmon teeth (pitch 16 px, tips y339 apex / y340 rendered, bases y350) sweeping left to right.
# Nothing draws while idle or retracting (the retract is all at once, ≤0.1 s).
# Recheck fix round 2 (R2-A2, 02 Dec 2026): the official teeth are SALMON
# (the platform colour, spec §2/§7), NOT dark — and the bar's top edge in the
# swept zone is SERRATED, not flat: the salmon teeth rise from the bar with
# tips ~y340 and valleys ~y350, dark background above the tips. A bare colour
# flip would make the teeth INVISIBLE against the salmon bar, so the draw is:
# (1) the swept band y336–350 dark first (trap colour — the background above
# the teeth), then (2) salmon teeth on top, tips at y_top+3 = y339 (apex;
# renders the tip pixel at y340 — see the note at tip_y), bases at
# y_base = y350. teeth_wave is scoped to L076 only (validated upstream), so
# this draw is the type's own law — it does NOT use the spikes-only
# `teeth_platform_colour` field (a hard error on non-spikes in both
# validators); plat_col here is the Stage-A platform colour #CB7446.
func _draw_wave() -> void:
	if _wave_state != "sweeping" and _wave_state != "holding":
		return
	var x0: float
	var x1: float
	if _wave_dir > 0.0:
		x0 = rect.position.x
		x1 = _wave_front_x
	else:
		x0 = _wave_front_x
		x1 = rect.end.x
	var y_top := rect.position.y
	var y_base := rect.end.y
	# Rev. 4.7 (fix round 2 cycle 2): apex y339 — the CENTRE of the
	# official tips range (338–340, rendered first-salmon row), NOT
	# y340. An apex at y340 renders its tip pixel at y341 with the
	# 11 px-tall triangle (pixel-centre sampling: the 0.8 px-wide
	# cross-section at y340.5 misses every pixel centre), 1 px below
	# the official range; an apex at y339 renders the tip pixel at
	# y340. Bases stay y_base = y350 (rect h 14).
	var tip_y := y_top + 3.0
	draw_rect(Rect2(x0, y_top, x1 - x0, y_base - y_top), trap_col)
	var pitch := 16.0
	var x := x0
	while x < x1:
		var w := minf(pitch, x1 - x)
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, y_base), Vector2(x + w * 0.5, tip_y), Vector2(x + w, y_base)]), plat_col)
		x += pitch


# Door 16 D16-10 (02 Dec 2026): spiral-trap draw -- the warp's
# concentric-square-spiral visual (D08 reuse, see §9) in the trap
# colour, drawn only while materialised.
func _draw_spiral() -> void:
	if _spiral_t < 0.0:
		return
	var c := rect.get_center()
	var max_r := minf(rect.size.x, rect.size.y) * 0.5
	var r := max_r
	while r > 2.0:
		var s := r * 2.0
		draw_rect(Rect2(c - Vector2(s * 0.5, s * 0.5), Vector2(s, s)), trap_col, false, 2.0)
		r -= 6.0


func _draw_block() -> void:
	# F-2 (Door-9 recheck fix 1): solid platform-colour block with a
	# serrated LEFT edge — 3 prongs pointing left, matching the
	# official's jagged edge (720-space x1184-1200 on the L041
	# block [1186,52,90,48]: main slab x1200-1276 full height, three
	# 16 px prongs with tips at x1186). Draw-only: no collision,
	# no hazard function. Level-space coords (node sits at origin).
	var slab := Rect2(draw_block.position.x + 14.0, draw_block.position.y,
		draw_block.size.x - 14.0, draw_block.size.y)
	draw_rect(slab, plat_col)
	var prongs := 3
	var ph := draw_block.size.y / prongs
	for i in range(prongs):
		var y0 := draw_block.position.y + i * ph
		draw_colored_polygon(PackedVector2Array([
			Vector2(draw_block.position.x + 14.0, y0),
			Vector2(draw_block.position.x + 14.0, y0 + ph),
			Vector2(draw_block.position.x, y0 + ph * 0.5),
		]), plat_col)


func _draw_scallop(cx: float, a: float, b: float, base_y: float, col: Color) -> void:
	# One floor-wave scallop: the upper half of an ellipse centred
	# (cx, base_y), x-radius a, y-radius b, clipped to the hazard
	# rect's x-range. Arc sampled at 48 steps (smooth at 720p, tip
	# chord ~6 px at the tip row);
	# clamped arc points plus the two base corners close the
	# polygon at the base. A slice narrower than 1 px draws
	# nothing (its centre lies a full radius outside the rect).
	var x_lo := maxf(rect.position.x, cx - a)
	var x_hi := minf(rect.end.x, cx + a)
	if x_hi - x_lo < 1.0 or b <= 0.0:
		return
	var pts := PackedVector2Array()
	pts.append(Vector2(x_lo, base_y))
	var n := 48
	for j in range(n + 1):
		var ang := PI - PI * float(j) / float(n)
		var px := clampf(cx + a * cos(ang), rect.position.x, rect.end.x)
		var py := base_y - b * sin(ang)
		var p := Vector2(px, py)
		if pts.size() == 0 or p.distance_to(pts[pts.size() - 1]) > 0.01:
			pts.append(p)
	pts.append(Vector2(x_hi, base_y))
	draw_colored_polygon(pts, col)


func _draw_spikes() -> void:
	# D7-8: a retracted strip draws nothing (the teeth are gone).
	if retracted:
		return
	# Door 17 D17-4: spawn-delayed spikes draw nothing before
	# their delay (attempt clock, same as kills()).
	if has_spawn_delay and elapsed < spawn_delay:
		return
	# Door 18 D18-1: an appear-triggered strip draws nothing
	# before its trigger (same as kills()).
	if has_appear_trigger and not _appear_armed:
		return
	# Door 12 D12 (fix cycle 3): a corridor tooth draws nothing --
	# its visible teeth are the band's edge (platform_node teeth_edge).
	if corridor_edge:
		return
	# Triggered teeth are INVISIBLE before they fire (schema: no
	# trigger indicators of any kind). Once active they pop out from
	# inside the solid FAST (~0.1s): teeth scale 0 -> full height.
	# Door 15 D15-2/D15-3 (02 Dec 2026): exit_bottom teeth are
	# invisible before the runtime fires them, same as trigger_x.
	# Door 15 recheck fix round 1 (G-4 / D-L075-2): approach /
	# stand-gated teeth are invisible before their trigger fires,
	# same as trigger_x -- without this the L075 strips draw UP
	# from load.
	if (has_trigger or has_exit_bottom or has_approach_trigger or has_stand_trigger) and not trigger_active():
		return
	var up := popup_up()
	# P-D2-8 / P-EW-6 (Doors 1-3 polish, 27 Nov 2026): a periodic
	# strip draws NOTHING while down — the official shows no
	# retracted teeth at all (the old 0.25 height / 45% alpha
	# stubs are gone). kills() already returns false while down,
	# so this is draw-only; no gameplay change.
	if has_period and not up:
		return
	var h_scale := 1.0 if up else 0.25
	# Door 15 recheck fix round 1 (G-4 / D-L075-2): approach /
	# stand-gated teeth pop over POP_TIME like trigger_x teeth
	# (their delay is 0.0 -- no delay field on these triggers).
	if has_trigger or has_exit_bottom or has_approach_trigger or has_stand_trigger:
		# Door 15: the pop clock runs on the field's own delay
		# (exit_bottom_delay for exit_bottom, the schema delay
		# for trigger_x).
		var td := exit_bottom_delay if has_exit_bottom else delay
		var pop := clampf((elapsed - trigger_time - td) / POP_TIME, 0.0, 1.0)
		h_scale *= pop
		if h_scale <= 0.0:
			return
	# Door 15 D15 (fix round): floor wave -- DOWN (progress 0)
	# draws NOTHING (non-lethal); rising draws teeth at partial
	# height (h_scale = progress, tips y716-44*p).
	# Recheck fix round 1 (M-1, 02 Dec 2026): the official DOWN
	# floor is BARE background -- measured 0 px in the floor band
	# at load (1 fps f0429) and between attempts (f0458-465,
	# f0478-483); the only outlines in the band are the pillar
	# stumps and the video-chrome trapezoids (fixed positions in
	# EVERY stage, not floor geometry). The rev. 4.2 spec's "red
	# outline trapezoids only" and this function's old trapezoid
	# drawing mistook that chrome for floor geometry -- both are
	# withdrawn (spec rev. 4.3). The trap-colour zigzag the build
	# drew at load (~28k px) is gone with it.
	if has_floor_wave:
		var p := floor_wave_progress()
		if p <= 0.0:
			return
		h_scale = p
	# Door 18 D18-1: an appear-triggered strip rises to full
	# height over APPEAR_RISE_S (h_scale = progress, same as
	# kills()).
	if has_appear_trigger:
		h_scale = appear_progress()
		if h_scale <= 0.0:
			return
	var col := plat_col if teeth_platform else trap_col
	# Door-12 fix round 2, cycle 2 (R2-F2): teeth_valley_px > 0
	# draws each tooth as a pentagon — a triangle on a rectangular
	# base strip `v` wide — so adjacent teeth meet at protrusion
	# `v` instead of at the base edge (the official L059 profile:
	# peaks ~14 px, valleys ~2-4 px). v == 0 keeps the pure
	# triangle every other door draws. v is clamped to the tooth
	# protrusion and scales with the pop animation (h_scale).
	if dir == "up" or dir == "down":
		# Rev. 4.4 (R-A2): a blunt mound (L080 bumps) draws ONE trapezoid
		# with a flat top (~18 px wide, centred) instead of triangles.
		# Draw-only: kills() still uses the hazard rect, unchanged.
		if spike_shape == "mound":
			# Door 30 fix cycle 2 (M4): mound also dir down
			# (L148 ceiling tooth is a flat-bottom trapezoid,
			# measured profile); no pre-D30 mound-down exists.
			var cx := rect.get_center().x
			var half_top := 9.0
			if dir == "down":
				var bot_y := rect.position.y \
					+ rect.size.y * h_scale
				draw_colored_polygon(PackedVector2Array([
					Vector2(rect.position.x, rect.position.y),
					Vector2(rect.end.x, rect.position.y),
					Vector2(cx + half_top, bot_y),
					Vector2(cx - half_top, bot_y)]), col)
			else:
				var top_y := rect.end.y \
					- rect.size.y * h_scale
				draw_colored_polygon(PackedVector2Array([
					Vector2(rect.position.x, rect.end.y),
					Vector2(rect.end.x, rect.end.y),
					Vector2(cx + half_top, top_y),
					Vector2(cx - half_top, top_y)]), col)
			return
		# Door 26 recheck fix round 1 (11 Dec 2026, F3/F4):
		# "pill" draws a solid stadium (flat rect + a
		# semicircular end, r = w/2) and "taper" draws ONE
		# trapezoid (top width w, bottom width w/3, centred).
		# Both are draw-only: kills() still uses the hazard
		# rect, unchanged. L128 capsule (pill, dir down) and
		# hanging tooth (taper, dir down, pop_blocks_s windows).
		if spike_shape == "pill":
			var pr := rect.size.x * 0.5
			var pcx := rect.get_center().x
			var pbody := (rect.size.y - pr) * h_scale
			if dir == "down":
				draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, pbody), col)
				draw_circle(Vector2(pcx, rect.position.y + pbody), pr, col)
			else:
				draw_rect(Rect2(rect.position.x, rect.end.y - pbody, rect.size.x, pbody), col)
				draw_circle(Vector2(pcx, rect.end.y - pbody), pr, col)
			return
		if spike_shape == "taper":
			var tcx := rect.get_center().x
			var tbw := rect.size.x / 3.0
			var theight := rect.size.y * h_scale
			if dir == "down":
				draw_colored_polygon(PackedVector2Array([
					Vector2(rect.position.x, rect.position.y),
					Vector2(rect.end.x, rect.position.y),
					Vector2(tcx + tbw * 0.5, rect.position.y + theight),
					Vector2(tcx - tbw * 0.5, rect.position.y + theight)]), col)
			else:
				draw_colored_polygon(PackedVector2Array([
					Vector2(rect.position.x, rect.end.y),
					Vector2(rect.end.x, rect.end.y),
					Vector2(tcx + tbw * 0.5, rect.end.y - theight),
					Vector2(tcx - tbw * 0.5, rect.end.y - theight)]), col)
			return
		# Door 15 recheck fix round 2 (D15-D7): floor-wave hazards
		# (L074 floor segments ONLY -- the only hazards carrying
		# `floor_wave`) draw semicircular scallops, not triangles.
		# Every other door's teeth stay triangular (the official
		# teeth on L071/L072/L073/L075 are triangular). The
		# scallops are semi-ellipses (x-radius SCALLOP_RADIUS 48,
		# y-radius = rect height * h_scale, so they flatten as the
		# wave rises and are true semicircles at full rise, where
		# rect height 44 px vs radius 48 px matches the official
		# tips y672 / bases y716 within AV1 noise), centred on the
		# official global grid (SCALLOP_GRID_X0 20 + 96k) and
		# clipped to the segment rect so no scallop spills into
		# the pillar gaps. A segment narrower than one pitch
		# (S5, w48) draws NO centred scallop: the grid branch
		# below draws the clipped flanks of the flanking grid
		# teeth (centres 1172/1268), leaving a valley centred
		# ~x1224 (720) — the official S5 (recheck pass 3,
		# D15-D7b; the rev. 4.4 "single centred scallop" claim
		# was wrong). Draw-only: kills() still uses the
		# rising partial rect, unchanged.
		if has_floor_wave and dir == "up":
			var base_y := rect.end.y
			var b := rect.size.y * h_scale
			var k0 := int(floor((rect.position.x - SCALLOP_RADIUS - SCALLOP_GRID_X0) / SCALLOP_PITCH))
			var k1 := int(ceil((rect.end.x + SCALLOP_RADIUS - SCALLOP_GRID_X0) / SCALLOP_PITCH))
			for k in range(k0, k1 + 1):
				var cx := SCALLOP_GRID_X0 + SCALLOP_PITCH * float(k)
				if cx + SCALLOP_RADIUS < rect.position.x or cx - SCALLOP_RADIUS > rect.end.x:
					continue
				_draw_scallop(cx, SCALLOP_RADIUS, b, base_y, col)
			return
		# P-D2-2 (Doors 1-3 polish, 27 Nov 2026): tooth width
		# ~14 px (n = w/14) instead of int(w/18) — the official
		# strips carry 7/16/24 teeth where ours drew 5/10/15.
		# Door-12 fix round 2 (R2-F2): teeth_n overrides the
		# divisor for this hazard only (L059 side spikes: 3).
		var n := teeth_n if teeth_n > 0 else (maxi(1, int(ceil(rect.size.x / pitch_px))) if pitch_px > 0.0 else maxi(1, int(rect.size.x / 14.0)))
		var tw := rect.size.x / n
		var v := minf(teeth_valley_px * h_scale, rect.size.y * h_scale)
		# Door 17 D17-5: teeth_h overrides the drawn tooth height
		# for this hazard only (L085 pit: 12 px teeth on a 108 px
		# kill rect). Default = rect height, as before.
		var th := (teeth_h if teeth_h > 0.0 else rect.size.y) * h_scale
		# Door 17 fix cycle 2 (03 Dec 2026): a spikes rect taller
		# than its teeth (teeth_h < rect height -- the L085 pit:
		# 12 px teeth on a 108 px kill rect) is a SPIKY FLOOR,
		# not a strip: the official shows the teeth anchored at
		# the rect TOP (tips y612, bases y624) with a SOLID band
		# below them (y624-718, DESIGN-SPEC §6 D17-E1 "green band
		# y612-718, solid below y624"; lane-a GEOMETRY.md §"Spiky
		# floor"). The old code anchored the teeth at the rect
		# BOTTOM (tips y708) and drew no band -- the pit rendered
		# as a thin serrated line at the bottom edge (IoU 0.233).
		# When teeth_h < rect height, anchor the teeth at the
		# rect top (up) / bottom (down) and fill the rest of the
		# rect solid. No other shipped spike uses teeth_h, so no
		# other level changes.
		var short_teeth := teeth_h > 0.0 and teeth_h < rect.size.y
		var base_y_up := rect.position.y + th if short_teeth else rect.end.y
		var tip_y_up := rect.position.y if short_teeth else rect.end.y - th
		var base_y_down := rect.end.y - th if short_teeth else rect.position.y
		var tip_y_down := rect.end.y if short_teeth else rect.position.y + th
		if short_teeth:
			if dir == "up":
				draw_rect(Rect2(rect.position.x, rect.position.y + th, rect.size.x, rect.size.y - th), col)
			else:
				draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, rect.size.y - th), col)
		# Cycle 3 F2/G14: Door-28 pitch_px teeth in nightmare
		# anchor from the right + reverse vertex order so the
		# raster mirrors the normal-mode teeth pixel-exactly.
		# Scoped to pitch_px > 0 (D28 only); other doors unchanged.
		var d28_mirror := pitch_px > 0.0 and TTState.nightmare
		# +1 raster phase only for the full-width floor teeth
		# (L137 x0 w1280); L138 teeth (x184 w908) mirror exact
		# unshifted (measured G14 both ways, cycle 3).
		var d28_phase := 1.0 if d28_mirror and rect.position.x == 0.0 \
			and rect.size.x >= 1280.0 else 0.0
		# Model round: teeth_phase_px puts tooth spans on the
		# measured global grid (span start = phase mod pitch;
		# nightmare start = pitch - phase so the raster
		# mirrors). Scoped to pitch_px teeth carrying the
		# field (L137 floor); other D28 teeth unchanged.
		var grid_phase := teeth_phase_px > 0.0 and pitch_px > 0.0
		var grid_start := 0.0
		var grid_n := n
		if grid_phase:
			var ph := pitch_px - teeth_phase_px + 1.0 if d28_mirror else teeth_phase_px  # M4 mirror raster phase
			grid_start = rect.position.x \
				- fposmod(rect.position.x - ph, pitch_px) - pitch_px
			grid_n = n + 2
		for ii in range(grid_n):
			var i := (n - 1 - ii) if d28_mirror else ii
			# Mirror raster phase: flipped normal tips sit at
			# 8+16k (x'=1279-x), so NM grid shifts +1 px.
			var x0 := grid_start + ii * tw if grid_phase \
				else rect.position.x + i * tw + d28_phase
			# Door 18 D18-1: gap-masking -- skip a tooth whose
			# centre x lies within a live rise-slab x-span (the
			# official's SG teeth live only in the gaps).
			if not _d18_slab_rects.is_empty():
				var tcx := x0 + tw * 0.5
				var masked := false
				for sr in _d18_slab_rects:
					var r2: Rect2 = sr
					if tcx >= r2.position.x and tcx < r2.end.x:
						masked = true
						break
				if masked:
					continue
			# Door 24 recheck fix round 1 (V-5): teeth_w_frac < 1
			# narrows each tooth to a centred fraction of its
			# pitch, leaving flat surface between teeth. 1.0
			# keeps the shipped full-pitch span.
			var twf := clampf(teeth_w_frac, 0.0, 1.0)
			var tx0 := x0 + (1.0 - twf) * tw * 0.5
			var tx1 := x0 + (1.0 + twf) * tw * 0.5
			var txc := (tx0 + tx1) * 0.5
			var pts := PackedVector2Array()
			if dir == "up":
				if v > 0.0:
					pts = PackedVector2Array([Vector2(tx0, base_y_up), Vector2(tx1, base_y_up), Vector2(tx1, base_y_up - v), Vector2(txc, tip_y_up), Vector2(tx0, base_y_up - v)])
				else:
					pts = PackedVector2Array([Vector2(tx0, base_y_up), Vector2(tx1, base_y_up), Vector2(txc, tip_y_up)])
			else:
				if v > 0.0:
					pts = PackedVector2Array([Vector2(tx0, base_y_down), Vector2(tx1, base_y_down), Vector2(tx1, base_y_down + v), Vector2(txc, tip_y_down), Vector2(tx0, base_y_down + v)])
				else:
					pts = PackedVector2Array([Vector2(tx0, base_y_down), Vector2(tx1, base_y_down), Vector2(txc, tip_y_down)])
			if d28_mirror:
				pts.reverse()
			draw_colored_polygon(pts, col)
	else:
		# Door-12 fix round 2 (R2-F2): teeth_n overrides the
		# divisor for this hazard only (L059 side spikes: 3).
		var n2 := teeth_n if teeth_n > 0 else maxi(1, int(rect.size.y / 14.0))
		var th := rect.size.y / n2
		var v2 := minf(teeth_valley_px * h_scale, rect.size.x * h_scale)
		for i in range(n2):
			var y0 := rect.position.y + i * th
			var pts2 := PackedVector2Array()
			if dir == "left":
				if v2 > 0.0:
					pts2 = PackedVector2Array([Vector2(rect.end.x, y0), Vector2(rect.end.x - v2, y0), Vector2(rect.end.x - rect.size.x * h_scale, y0 + th * 0.5), Vector2(rect.end.x - v2, y0 + th), Vector2(rect.end.x, y0 + th)])
				else:
					pts2 = PackedVector2Array([Vector2(rect.end.x, y0), Vector2(rect.end.x, y0 + th), Vector2(rect.end.x - rect.size.x * h_scale, y0 + th * 0.5)])
			else:
				if v2 > 0.0:
					pts2 = PackedVector2Array([Vector2(rect.position.x, y0), Vector2(rect.position.x + v2, y0), Vector2(rect.position.x + rect.size.x * h_scale, y0 + th * 0.5), Vector2(rect.position.x + v2, y0 + th), Vector2(rect.position.x, y0 + th)])
				else:
					pts2 = PackedVector2Array([Vector2(rect.position.x, y0), Vector2(rect.position.x, y0 + th), Vector2(rect.position.x + rect.size.x * h_scale, y0 + th * 0.5)])
			draw_colored_polygon(pts2, col)


func _draw_saw() -> void:
	# Full toothed disc: outer tips sit exactly on the lethal circle
	# (centre + radius from level data, same values kills() uses).
	# Fix round 2 (H3): saw hazards are z 0 and sit before the
	# platforms in tree order, so a seated disc draws BEHIND the
	# bar/floor and only its cap shows (the official look).
	# Centre, radius and hitbox are unchanged.
	# Door 11 D11: hidden saws draw nothing (E1 before its spawn
	# delay, the D drop saw before it pops, the D gap saws after
	# they retract, E2 before it spawns / after a cycle ends); the
	# radius follows the radius_keys timeline; a snap saw draws BOTH
	# discs during a switch (D11-14).
	if not _saw_visible():
		return
	var rnow := saw_radius_now()
	var c := saw_centre_now()
	# Swing saws only: a chain from the pivot to the disc centre, so
	# the mount is visible. Drawn before the disc; static/path saws
	# are unchanged. Drawing only.
	if has_swing:
		# Chain, drawn THICK (O3 fix): a 5px spine plus link beads
		# every ~16px, so the mount reads clearly at 1x on a phone.
		# Drawing only — pivot, centre, timing, collision unchanged.
		draw_line(swing_pivot, c, trap_col, 5.0)
		var chain_len := swing_pivot.distance_to(c)
		var steps := maxi(1, int(chain_len / 16.0))
		for s in range(1, steps):
			var lp := swing_pivot.lerp(c, float(s) / float(steps))
			draw_circle(lp, 3.5, trap_col)
	var teeth := 18
	var disc_col := plat_col if disc_platform else trap_col
	for cc in saw_centres_now():
		var pts := PackedVector2Array()
		for i in range(teeth * 2):
			var ang := TAU * float(i) / float(teeth * 2)
			var rr := rnow if i % 2 == 0 else rnow * 0.78
			pts.append(cc + Vector2(cos(ang), sin(ang)) * rr)
		draw_colored_polygon(pts, disc_col)


# Door 18 D18-1 (03 Dec 2026): the saw column -- five toothed
# discs (the _draw_saw polygon law, 18 teeth) at the column's
# current centre x, one per y_centre. Hidden before enter_at_s.
# The column is z 0 and sits before the platforms in tree order,
# so a disc dipping behind the floor band draws only its cap
# (the official look: the 5th disc's axle-hole is hidden behind
# the floor band).
func _draw_saw_column() -> void:
	if not saw_column_is_visible():
		return
	var teeth := 18
	var rr := radius
	for c in saw_column_centres_now():
		var pts := PackedVector2Array()
		for i in range(teeth * 2):
			var ang := TAU * float(i) / float(teeth * 2)
			var rnow := rr if i % 2 == 0 else rr * 0.78
			pts.append(c + Vector2(cos(ang), sin(ang)) * rnow)
		draw_colored_polygon(pts, trap_col)


# Door 18 D18-1 (03 Dec 2026): the square saw -- a rotating
# square (size 42, one revolution per period) in the trap
# colour, hidden outside [appear_at_s, disappear_at_s].
func _draw_square_saw() -> void:
	if not square_saw_is_visible():
		return
	var c := Vector2(rect.position.x, rect.position.y)
	var half := sq_size * 0.5
	var a := square_saw_angle_now()
	var pts := PackedVector2Array()
	for k in range(4):
		var ang := a + TAU * float(k) / 4.0 + PI * 0.25
		pts.append(c + Vector2(cos(ang), sin(ang)) * half * sqrt(2.0))
	draw_colored_polygon(pts, trap_col)


func _draw_column() -> void:
	draw_rect(rect, trap_col)
	var n := maxi(1, int(rect.size.y / 18.0))
	var th := rect.size.y / n
	for i in range(n):
		var y0 := rect.position.y + i * th
		var ym := y0 + th * 0.5
		draw_colored_polygon(PackedVector2Array([Vector2(rect.position.x, y0), Vector2(rect.position.x, y0 + th), Vector2(rect.position.x - 10, ym)]), trap_col)
		draw_colored_polygon(PackedVector2Array([Vector2(rect.end.x, y0), Vector2(rect.end.x, y0 + th), Vector2(rect.end.x + 10, ym)]), trap_col)


func _draw_pillar() -> void:
	var top := pillar_home.y + pillar_offset
	var cx := pillar_home.x + rect.size.x * 0.5
	if pillar_hanging:
		# Cable from the HUD band edge (y=90), not from y=0, so no
		# drawn pixel enters the HUD band. Drawing only. Thickened
		# to 5px (O3 fix) so it reads at 1x on a phone.
		draw_line(Vector2(cx, 90), Vector2(cx, top), trap_col, 5.0)
	draw_rect(Rect2(pillar_home.x, top, rect.size.x, rect.size.y), trap_col)
