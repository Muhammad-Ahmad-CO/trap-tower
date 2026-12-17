class_name TTPlatform
extends AnimatableBody2D

# One node for all platform kinds, driven only by declarative level params.
# solid: static. dashed: blinking solid/faint. falling/tilting: sinks DOWN
# at a constant sink_rate px/s after stand_time (no respawn until restart) —
# fully visible descent, never a blink/vanish (Fix 2, phone verdict).
# Default sink_rate is 160 px/s; R-5 (Door-4 recheck-fix, 27 Nov 2026):
# an optional per-platform `sink_rate` (160..800, falling/tilting only)
# lets one platform sink faster — L018's dropping floor at 600 px/s
# (official ~600 px/s, measured top 342->610 in 0.5 s). 600 px/s is still
# a fully visible descent, so the v1.0.5 "sink DOWN fully" order stands.
# moving: sine round trip, carries player.

var kind := "solid"
var rect := Rect2()
var plat_col := Color.WHITE
# D11-RUNG-1 (fix round 1, 30 Nov 2026): optional per-platform
# `one_way` (bool, solid only) — a jump-through platform: the hero
# passes up through it from below and lands on it from above
# (CollisionShape2D.one_way_collision). Required for the L054 ladder
# rungs: they are spaced ~48 px apart and the hero is 39 px tall, so
# a SOLID rung leaves only ~9 px of head clearance and the hero's
# head hits the next rung's underside after rising 5 px — he can
# never get his feet onto it (proven by the debug trace). The
# official rungs are three ~4-5 px DASHES with tan gaps (non-solid),
# so one-way is more faithful than solid. No other platform sets it.
var one_way := false
# Fix 1 (audit-built-levels, 25 Nov 2026): optional per-platform `shade`
# ("#RRGGBB") — a moving step drawn in a contrasting fill instead of the
# palette platform colour. L014's step rides over masses of the SAME
# colour, so in plat_col it is pixel-invisible along its whole travel;
# the official step is a visibly darker block (#D59E26, measured s084).
# Opt-in per platform ONLY: the other 48 movers keep plat_col, so no
# tower-wide recolour and no regression outside the level that sets it.
var shade_col := Color.WHITE
var has_shade := false
var period := 0.0
# Door 29 (14 Dec 2026): sharp dashed group state. The runtime
# (d29_layer) owns group activation/latch and sets sharp_solid;
# this node only mirrors it into collision + draw (purple =
# plat_col solid, blue = sharp_blue non-solid, dash h8 at top).
# sharp_segment: L144 bar-4 falling segment, runtime-owned.
var sharp_group := ""
var sharp_solid := false
var sharp_blue := Color("#325376")
var sharp_segment := false
# Door 30 (15 Dec 2026): escape proximity dashed (L146 rungs/top
# segment; L150 ladder is layer-drawn dynamic nodes). Runtime
# (d30_layer) owns feet-only law and sets escape_solid; node
# mirrors to collision + draw (dark plat_col solid, blue
# #3B4F78 non-solid, full h8 rect, one-way from below).
var escape_prox := false
var escape_solid := false
var escape_blue := Color("#3B4F78")
var phase := 0.0
var on_time := 0.0
var stand_time := 0.0
var sink_rate := 160.0
# Door 13 D13 (01 Dec 2026): `trigger_above_px` (falling only,
# L061) -- APPROACH trigger: the platform fires when the hero
# falls toward it with feet within this many px above the top and
# centre-x over the span, with NO stand (stand_time 0.0). The
# platform then falls with frozen gravity (accelerating -- the
# measured fall is accelerating, top y243->~300 in ~8 frames),
# NOT the constant sink_rate. `_fall_vy` is the fall speed.
var trigger_above_px := 0.0
var _fall_vy := 0.0
# Door 13 D13: `drop_bar` (L064 only) -- a hanging toothed bar on
# a periodic ON 1.6 s / OFF 3.0 s trigger (MODEL; the official's
# exact trigger law is unmeasured, §8 #1). drop_s / retract_s are
# 0.13 s each way. The cycle starts RETRACTED at load (the
# official's first ON episode starts ~87 fr after stage start).
# _drop_f 0 = retracted (hidden, non-solid), 1 = extended (solid;
# the teeth hazard is lethal only while extended -- the runtime
# gates it via drop_bar_extended()). The bar slides down from /
# up into the ceiling chrome: retracted it sits one full height
# higher (bottom flush with y52).
var drop_s := 0.0
var retract_s := 0.0
var drop_on_s := 0.0
var drop_off_s := 0.0
var _drop_phase := 0.0
var _drop_state := 0  # 0 retracted, 1 dropping, 2 extended, 3 retracting
var _drop_f := 0.0
# Door 15 D15 (02 Dec 2026, fix round, DESIGN-SPEC rev. 4.1 §6/§7):
# `pillar_retract` (L074 segments only) -- a 48x146 segment hanging
# under a 48x380 hanging pillar, over a 48x142 stump. Full at load
# (top y432, bottom y578); on its hero-position trigger it retracts
# upward over retract_duration_s (0.47 s, ~300 px/s), latched until
# death reset. Trigger (MODEL law): P1 fires when cx <= trigger_x
# AND feet <= feet_max (falling re-entry); P2/P3/P4 fire when cx
# passes trigger_x in `dir` while STANDING on the named bar
# (|feet - feet_y| <= 6, on floor, cx inside feet_span). P2 is the
# wave master (the runtime arms the floor wave when it fires).
# `frame_ledges` (L075 dashed gaps only) -- two extra always-enabled
# one-way ledges per gap (top edge + tray); a cycle-less `dashed`
# (period 0.0, no cycle fields) is permanently OFF-frame with frame
# ledges only. retract_fired is polled by level_runtime.gd.
var retract_trigger_x := 0.0
var retract_dir := "<="
var retract_feet_max := -1.0  # >= 0: P1 form (fire when feet <= this)
var retract_feet_y := -1.0  # >= 0: standing form (fire near this feet)
var retract_feet_span := Vector2(-1.0, -1.0)  # standing scope [x_min, x_max]
var retract_duration_s := 0.47
var retract_wave_master := false
var retract_fired := false
var _retract_t := 0.0
var _frame_ledges := false
var _ledge_top: CollisionShape2D = null
var _ledge_tray: CollisionShape2D = null
# Door 13 D13: the D nub318 (L064 solid [636,52,24,16]) is
# EPISODIC, not static (H6): hidden while the hero stands on the
# ceiling near it (MODEL proximity-hide; the win depends on it
# being OFF f7510-7580). Identified by its exact rect (normal +
# nightmare mirror), like the D8-15 bar. The hide window is the
# spec's [318,329] (360) widened by the hero half-width + 1 frame
# of travel -- D13-NUB (see build_data_d13.py): the literal window
# is unreachable in real collision (the body hits the nub face at
# cx 628.5, 7.5 px before the spec's trigger x 636).
var _d13_nub318 := false
var _d13_nub_hidden := false
var _d13_nub_x := 0.0  # rest x of the nub318 rect (636 normal / 620 mirror)
# Door 13 fix1 (01 Dec 2026): the L061 ceiling notch P6
# [1104,52,46,48] is EPISODIC (F-1, recheck pass 1): it fades
# out in place over 4-5 frames (30 fps) starting 7 frames after
# the flipped hero first contacts the ceiling with his body
# within 160 px of the notch, and stays absent until the level
# resets. Measured (fix1, from the official 30 fps frames):
# ep1 fade f1338-1342 (flip f1318 at x482.5, ceiling contact
# f1331), ep2 fade f2564-2568 (flip f2544 at x497.5, ceiling
# contact f2557); the only other ceiling run near it (max
# cx 452.5, f2405-2468, 64 fr) does NOT trigger it, so the
# trigger gap lies in [131.5, 191.5) px (720) and 160 sits
# inside the measured interval. The return is instant
# (f1473, 0 -> 1.00 in one frame), 8 fr before the respawn
# (att5 f1481) -- a level-reset restore, not a timer: ep2
# shows no return in 167+ fr, which refutes a fixed ~131 fr
# OFF timer. "Flip + 20 fr" and "ceiling contact + 7 fr" are
# indistinguishable in both episodes (the rise is 13 fr in
# both); the latch below uses ceiling contact, the more
# direct physical reading. Identified by its exact rect
# (normal + nightmare mirror), like the D nub318 above; the
# trigger gap is measured from the notch's rest x so the
# mirror hides correctly.
var _d13_notch2 := false
var _d13_notch2_x := 0.0  # rest x of the notch2 rect (1104 normal / 130 mirror)
var _d13_notch2_latched := false
var _d13_notch2_t := -1.0  # < 0 idle; else seconds since the latch
var _d13_notch2_gone := false
var move_offset := Vector2.ZERO
var gravity := 2200.0
var elapsed := 0.0
var start_pos := Vector2.ZERO
var falling := false
var stand_timer := 0.0
var solid_now := true
var draw_enabled := true
var player: TTPlayer = null
var _shape: CollisionShape2D = null
# Schema v5 (Door 1 Option B): runtime animator for `visual` stems and
# `collapsing` sections. Display-only fields, read in setup(); the
# rest rect never changes, only the drawn rect / collision rect move.
var anim := ""
var trigger_x := 0.0
var has_trigger := false
var anim_rate := 0.0
var anim_extent := 236.0
var anim_dx := 0.0
var sweep_speed := 0.0
# P-D3-4 (Doors 1-3 polish, 27 Nov 2026): slide animator profile,
# read from the optional data field `anim_profile` on the existing
# slide anim (no new kind). "linear" = the shipped constant
# velocity; "ease_in" = accelerating (quadratic, u^2) over the same
# travel and time — the official L015 slide fits x(u)=1196-759u^2.
var anim_profile := "linear"
# P-D3-7 (Doors 1-3 polish, 27 Nov 2026): serrated edge on a slide
# block, read from the optional data field `serrated` (draw-only,
# no hazard function — the serration is a jagged edge, not teeth).
var has_serrated := false
# F-2 (Door-9 corrections, 29 Nov 2026): sawtooth on a solid floor's
# TOP edge, read from the optional data field `serrated_top`
# (draw-only, no hazard function — the L044 floor serration is
# non-lethal per DESIGN-SPEC §1 Stage D / §8; same draw-only
# precedent as `serrated` above, but on the top edge, not a slide
# block's trailing edge).
var has_serrated_top := false
# Door 21 recheck fix round 1 (06 Dec 2026): L104 spiral glyphs
# (spiral=True on `visual` rects) and L101 staircase combs
# (comb="right"/"left" + comb_amp on `visual` rects). Draw-only,
# same precedent as `serrated` above.
var has_spiral := false
var comb_side := ""
var comb_amp := 24.0
# Recheck fix round 2 (06 Dec 2026, V-1): L105 left room notch
# (lift_notch=True on the `visual` rect) -- a lift-state-driven
# visual, NOT a static rect. Draw-only, same precedent as `serrated`.
var has_lift_notch := false
# Recheck fix round 3 (09 Dec 2026, R2-A4): L105 top room notch
# (top_notch=True on the `visual` rect) -- a lift-top-driven
# tapered tab below the ceiling, NOT a static rect. Draw-only,
# same precedent as `lift_notch`.
var has_top_notch := false
# R2-5 (Door-9 recheck fix 2, 29 Nov 2026): exact-measured hanging
# draw rects, read from the optional data field `draw_hanging`
# (list of [x, y, w, h] in level coords — the L045 pocket
# serrations + shaft drip, DESIGN-SPEC §1 Stage E / §8, D9-35).
# Draw-only, platform colour, no hazard function, no collision
# change — the hero walks through that band unharmed in the video.
# Same draw-only precedent as `serrated_top` above, but the shapes
# are irregular (measured row-runs, not a regular pitch), so the
# data carries the exact rects instead of a bool.
var draw_hanging: Array = []
# Door 26 recheck fix round 1 (11 Dec 2026, F8/F5, D26-14):
# optional `draw_poly` — a list of [x, y] level-coord points
# (the L128 long bar's cut bottom-left corner, the L128 pill1
# tapered bump). When non-empty the node draws that polygon
# (platform colour) INSTEAD of its rect fill. Draw-only: the
# collision rect is unchanged. Validated upstream
# (TTLevelData.validate_level / tools/check_levels.py).
var draw_poly: Array = []
# Door 26 recheck fix round 1 (11 Dec 2026, S1, D26-13):
# optional `pillar_motion` — the L130 pillars' slide law
# ({kind: latch|excursion, home_x, slid_x, trigger_cx /
# trigger_feet_y + trigger_cx_halfwidth, speed_px_s, dwell_s}).
# Parsed here for level_runtime.gd; the node itself does not
# move (the runtime drives it via set_live_rect). Validated
# upstream (TTLevelData.validate_level / check_levels.py).
var pillar_motion: Dictionary = {}
# Door 12 D12 (01 Dec 2026, fix cycle 3): sawtooth teeth along a
# corridor band's edge -- the official L058 bands carry the teeth
# AS their edge (ceiling band solid to y100 in 720-space, teeth
# y102-112; floor band solid from y614, teeth y600-612 -- the
# band rects already include the teeth height, DESIGN-SPEC §6
# corridor_close teeth depth 12 / pitch 16). Set by the runtime
# (set_door12_extras) on the two L058 bands only: "" = plain solid
# (every other platform), "down" = teeth on the bottom edge
# (ceiling band), "up" = teeth on the top edge (floor band).
# Draw-only, platform colour, no hazard function, no collision
# change -- same precedent as `serrated_top` above. The teeth
# hazard rects ([4,114,1272,12] / [4,600,1272,12]) stay the
# (invisible) kill zones and are drawn by nothing -- see
# hazard_node.gd `corridor_edge`.
var teeth_edge := ""
# P-D3-3 + P-D3-10 (Doors 1-3 polish, 27 Nov 2026): hero-triggered
# one-way `moving` platform. When the level dict carries
# `trigger_x`, the step waits at rest until the hero approaches
# that x, then travels one-way to the far end and LATCHES there
# (no sine return); retry resets it to rest instantly.
var _move_triggered := false
var _move_t := 0.0
var _move_done := false
# D7-D1: clock-driven one-way `moving`
# variant. Optional per-platform fields on `moving` only:
# `move_mode: "oneway"`, `rest_a`, `travel`, `rest_b`, `return`
# (seconds; rest_a+travel+rest_b+return MUST equal `period`,
# validated in TTLevelData.validate_level). Profile: rest at the
# data rect for rest_a, LINEAR travel to rest+offset over `travel`
# (constant speed, as the official measures), rest at the far end
# for rest_b, LINEAR return to rest over `return`; `return` 0.0
# means an instant reset (teleport) — the phase wraps and the
# position jumps from far to rest in one frame. Absent
# `move_mode` keeps the shipped sine (every other mover in the
# tower is untouched). NOTE: this is NOT the P-D3-3 triggered
# latch — that one is hero-gated and latches; this one is
# clock-driven and periodic.
# R-4 (Door-6 recheck-fix pass 1, 28 Nov 2026): the instant reset
# does NOT carry a standing hero in the reset frame (measured:
# plat_dx +222.0, hero_dx -2.5), then the engine drags him ~+185 px
# over the next 0.25 s (delayed partial carry) — landing on-span or
# in the pit depending on his exact x, which is why B was
# uncrossable. Every teleport of a one-way mover (instant reset AND
# stepped-profile step jumps) now goes through _teleport_platform:
# the hero standing on the platform is moved by the EXACT teleport
# delta in the same frame, and the shape is disabled for that one
# physics step so the engine's delayed partial carry cannot add a
# second displacement on top. Proven by fx_carry_B/E/C.
# R-5/R-6 (same round): `move_profile: "stepped"` + `steps` N
# quantizes the travel fraction (f = floor(u*N)/N — N equal jumps
# with a dwell per step, as the official C piston rises in 48 px
# jumps); `return_mode: "hide"` keeps the platform at the far end
# for the return leg but invisible AND non-solid (full retract),
# reappearing at rest on the wrap. `pillar_to` (level y) draws the
# solid column from the mover's bottom down to that y (C: 626).
# R-1 (same round): `shed: true` splits the mover into 3x48
# segments that drop off at 1/3 and 2/3 travel (left, then right;
# ends 48 wide, restored on reset), with the shed pieces falling
# as display-only debris.
var move_mode := ""
var rest_a := 0.0
var travel := 0.0
var rest_b := 0.0
var return_dur := 0.0
var move_profile := "linear"
var steps := 0
var return_mode := "slide"
var pillar_to := 0.0
var shed := false
var _prev_f := 0.0
var _teleport_pending_reenable := false
var _hidden_now := false
var _shed_stage := 0
var _shed1_at := -1.0
var _shed2_at := -1.0
var _shed1_centre := Vector2.ZERO
var _shed2_centre := Vector2.ZERO
# D7-D2 (Door-6 recheck-fix pass 2, 28 Nov 2026): conveyor `move_mode`.
# L027 is FIVE movers (144 wide, spacing 240, load left edges
# 96/336/576/816/1056 — the 5th hides merged with the left ground at
# load, which is why both rechecks counted four), all moving together
# at conveyor_speed (~150 px/s, official), each wrapping individually
# at the ends (left edge < conveyor_lo -> += span; > conveyor_hi ->
# -= span; span = hi-lo = 1200 = 5x240). Direction is ONE latched
# value shared by all five (static): it reverses L->R when a hero
# RIDING any mover reaches conveyor_reverse_cx (centre x, 484 —
# official turnaround, measured within 1 frame at 30 fps), and stays
# +1 after the flip (no R->L reversal was observed mid-attempt in the
# whole S2 segment — recorded gap, NOT a proven absence). The hero is
# NOT carried through a wrap (the platform leaves from under him).
# conveyor_start_delay freezes all five at the load positions (~1.0 s,
# official) before motion starts. `period` is the full-loop time
# (span/speed = 8.0 s); dx/dy are 0 (the checker/autopilot read the
# rest rects, which is exactly the coverage they need: 96 px gaps).
static var conveyor_dir_shared := -1.0
var conveyor_speed := 0.0
var conveyor_lo := 0.0
var conveyor_hi := 0.0
var conveyor_dir := -1.0
var conveyor_reverse_cx := 0.0
var conveyor_start_delay := 0.0
# D7-D2: `start_delay` (oneway + conveyor) freezes a clock mover at
# rest for N seconds after load before its cycle starts (L026 A: the
# official's first rest is ~2.1 s vs the steady 1.0 s). `first_rest_a`
# + `first_period` (oneway only, L030 E) stretch ONLY the first cycle:
# rest_a' = first_rest_a, rest_b' = first_period - first_rest_a -
# travel - return. `return_sink` (oneway + return_mode "sink", L028 C):
# the first return_sink seconds of the return leg sink visibly
# (f 1.0 -> `return_sink_end`, default -0.1) with the shape still
# solid, then the rest of the return leg hides (shape disabled) at
# that f. L028 C (recheck-fix pass 4): return_sink 0.9 s,
# return_sink_end -0.567 (top 340 -> ~716, the official's smooth
# ~0.90 s sink) + hidden (~3.5 s).
var start_delay := 0.0
var first_rest_a := 0.0
var first_period := 0.0
var return_sink := 0.0
var return_sink_end := -0.1
# D7-D2 FIX (recheck-fix pass 3): hero-triggered rise (oneway only).
# `rise_on_board` = the platform rises rise_delay seconds after the
# hero BOARDS it (stands on it), not on a fixed clock. `rise_mode`:
# - "stretch" (L028 C): the phase clock FREEZES at the bottom rest
#   until the trigger fires — rise_wait_accum counts the waited wall
#   seconds (STATIC, shared with an anchored slide: at most ONE
#   stretch platform per level) and the phase is computed from
#   elapsed - rise_wait_accum. At the trigger the clock jumps forward
#   to the FIRST STEP (rest_a + travel/steps for a stepped profile,
#   rest_a otherwise — pass 4: jumping by rest_a alone left the
#   first step a full step-interval late, board+1.60 s vs the
#   official's 0.567 s); the cycle lengthens by the wait.
# - "fixed" (L030 E): the phase clock KEEPS running (teleport-down
#   stays exactly at steps-on); while untriggered the platform holds
#   at the bottom (f = 0); rise_delay after boarding it travels, then
#   holds at the TOP until the phase wraps. rest_a/rest_b/
#   first_rest_a are NOMINAL in fixed mode.
# `rise_delay` is a trigger delay and is NOT scaled in nightmare.
static var rise_wait_accum := 0.0
var rise_on_board := false
var rise_delay := 0.0
var rise_mode := ""
var _rise_triggered := false
var _rise_pending_at := -1.0
var _rise_trigger_wall := 0.0
var _prev_p := -1.0
var _hide_disabled := false
# D14 (Door 14, 01 Dec 2026): `sink_on_board` (moving oneway only).
# Pillar 2 (L070, no sink_group; rev. 3.8, fix-round 3, M3-2): the
# sink NEVER STARTS while the hero stands aboard (top pinned at rest
# for stands of any length, officially up to 102 fr); after he
# leaves, a 45-fr (1.5 s) arming timer runs (measured unboard ->
# sink 39-56 fr, median 44); re-boarding before it expires cancels
# it. When it expires with the hero off the pillar, the pillar sinks
# riderless at sink_rate to sink_max (480 px, fully below the frame)
# and STAYS down until a retry (reset_state clears _sink/_sink_arm_at).
# A hero who boards an already-sinking pillar rides it down, carried
# by the exact per-frame delta + a feet-to-top snap (carry_snap,
# M3-1); no official episode shows a mid-sink boarding. The
# rev. 3.7 "sinks while boarded, resets immediately on unboard" was
# the spec's sink-on-board model, contradicted by the video in both
# directions (no sink during 12-26 fr stands; riderless sinks in all
# 5 episodes). The staircase blocks (sink_group "E-stairs"): ONE linked group sharing a single sink
# state -- the first board of any block in an attempt arms a 148-fr
# timer (4.93 s at 30 fps, §7 D14-4); the timer runs whether or
# not the hero stays on the blocks and resets ONLY on death /
# sink_max / boarding the E left lift. Once armed the group sinks
# at sink_rate until sink_max, then teleports back to median.
# The group sink is a pure function of elapsed and the shared arm
# time (no accumulation, so node order does not matter); each block
# detects its own teleport (sink dropping to 0) and carries a
# standing rider up via _teleport_platform (§8 #13: feet y750 at
# sink_max, under the y760 death line). `sink_rate` is the existing
# member (parsed in setup, default 160.0); D14 ships 150.0.
# The E left lift is rect-identified (normal [142,560,140,42] /
# nightmare mirror [998,560,140,42], x' = 1280 - x - w); boarding
# it resets the group arm (see _oneway_step).
static var d14_stair_arm_at := -1.0
# D14 fix-round 3 (M3-2): pillar-2 unboard arming start (elapsed time
# when the hero last left the pillar; -1 = not arming). Per-node
# state, reset on retry alongside _sink (see reset_state).
var _sink_arm_at := -1.0
var sink_on_board := false
var sink_max := 0.0
var sink_group := ""
var _sink := 0.0
var _prev_sink := 0.0
var _d14_e_lift := false
# D14 FIX ROUND (cycle 1, 01 Dec 2026): `carry_snap` (stepped oneway
# only, data field, D14 lifts only). When a platform TELEPORTS while
# carrying a standing hero, the manual carry is exact -- but the
# one-frame shape disable leaves the hero embedded ~8 px below the
# new top (measured: feet 422.1 vs top 414 after step 2), and the
# engine's depenetration oscillates him (416.9 <-> 422.1) instead of
# re-attaching him, so the next step does not carry him (standing
# false) and the driver reads him as off the mover. With carry_snap
# the teleport SNAPS his feet exactly onto the new top and zeroes
# his falling velocity, and the PERSISTENT per-tick snap in
# _oneway_step keeps him there (rev. 2 -- a one-shot re-snap held
# him for one tick only, then he fell again). Scoped by the data
# field so the D06 ferry (stepped oneway, rise_on_board, no
# carry_snap) and every other platform are byte-identical.
# D14 FIX ROUND 3 (M3-1, 02 Dec 2026): carry_snap ALSO applies to
# the L070 pillar 2 sink (data field, no move_profile): the
# _oneway_step snap + continuous carry never run for sink_on_board
# platforms (the sink branch returns early), so the snap is applied
# inside _sink_step's per-node branch for carry_snap platforms --
# without it a rider on the sinking pillar lags ~0.05 px/frame,
# unboards past the 4-px standing window at ~21 fr, and is left
# floating (M3-1). The validator's carry_snap rule defaults a
# missing move_profile to "linear", so the field is legal here.
var carry_snap := false
# D7-D2: clock-driven slide (visual+slide, L028). `slide_period` /
# `slide_phase` / `slide_hold` replace the hero trigger: the slide
# extends when C is mid-rise (phase 6.53, pass 5: was 6.58, 6.4, 6.9, 7.2),
# holds 0.2 s, then COLLAPSES toward C over 0.43 s (96 px at
# SLIDE_RETRACT_RATE 222 px/s — pass 5, D-28-6; the old rigid 0.5 s
# retract slid the bar right into the block), all inside
# slide_period (12.2 s, = C's period, so the two stay in sync).
# Extend takes |dx|/anim_rate (0.5 s at 192 px/s since pass 4 —
# the official extends in ~0.50 s, not 0.40 s).
# `slide_solid` gives the visual slide a collision shape that follows
# _anim_off (the L028 bridge — the hero fell through it 4/4 before
# this fix). `slide_anchor` (pass 3) reads the phase from the stretch
# platform's frozen clock (elapsed - rise_wait_accum) instead of the
# wall clock, so the slide stays in sync with C's possibly-delayed
# cycle (without it the slide desyncs after any delayed rise).
var slide_solid := false
var slide_period := 0.0
var slide_phase := 0.0
var slide_hold := 0.0
var slide_anchor := false
# D-28-5 / D-28-6 (Door-6 recheck-fix pass 5, 28 Nov 2026).
# D-28-6: the clock slide's retract COLLAPSES toward C (its C-side
# edge stays fixed, the far edge sweeps in at SLIDE_RETRACT_RATE
# 222 px/s) instead of sliding rigidly back into the block. The
# drawn/collision rect during retract is [_slide_left,
# _slide_left + _slide_w]; during extend/hold _slide_w is the full
# width and _slide_left the extended left edge.
# D-28-5: the stepped stretch rise (L028 C) wipes each new level in
# from alternating sides at WIPE_SPEED 210 px/s, visible crossing
# the adjacent gap. _wipe_board is the elapsed time the hero first
# stood on C (board); _wipe_trel is elapsed - _wipe_board;
# _wipe_in_return stops the wipe blocks once the sink leg starts.
# The wipe is DRAW-ONLY: the collision bar still jumps full-width
# at the step landing (and the standing hero is still teleported
# with it — see _draw_wipe_blocks for why the carry is kept).
var _slide_w := 96.0
var _slide_left := 0.0
var _wipe_board := -1.0
var _wipe_trel := -1.0
var _wipe_in_return := false
const WIPE_SPEED := 210.0
const SLIDE_RETRACT_RATE := 222.0
# D7-D2: dashed startup + first cycle (L029 D, L030 E steps). The
# pass-1 +0.6 s first-cycle grace is REMOVED (proven wrong for D —
# the official's first cycle is NOT longer; it is preceded by a
# distinct startup sequence). `startup_on1/startup_on2` = the first
# on-window, `cycle0_on1/cycle0_on2` = the second on-window,
# `startup_end` = when the steady phase formula takes over (20.7 s
# for D, pass 3: was 14.6 — the last cycle-0 off IS the transition
# point, so cycle0_on2 <= startup_end). `first_on_bonus` (+0.5 s,
# E steps) lengthens ONLY the cycle-1 on-windows inside
# `first_period` (9.4 s). `off_invisible`
# draws NOTHING when off (the official's off-state dashed squares
# are pixel-invisible, 0-3 brown px/cell) — opt-in per platform,
# L029+L030 only; every other door keeps the shipped dashed outline.
var startup_on1 := -1.0
var startup_on2 := -1.0
var cycle0_on1 := -1.0
var cycle0_on2 := -1.0
var startup_end := -1.0
var first_on_bonus := 0.0
# Door 25 D25 (11 Dec 2026): `first_on_time` + `reset_on_respawn`
# (dashed only, L125 left square) + wall-teeth fields (L124 walls).
# _d25_dashed_first_cycle is true at load and clears once elapsed
# passes first_on_time, or on the first respawn (reset_state) --
# the long first cycle applies exactly once.
var d25_first_on_time := 0.0
var d25_reset_on_respawn := false
var _d25_dashed_first_cycle := true
var d25_teeth_pitch := 0.0
var d25_teeth_depth := 0.0
var off_invisible := false
# C1 fix (Option-B §14): sweep direction. +1 = normal play: the hero
# runs right, the trigger fires on hero.x >= trigger_x and the front
# sweeps left-to-right. -1 = nightmare mirror: the hero runs left, the
# trigger fires on hero.x <= trigger_x and the front sweeps
# right-to-left from the mirrored entry edge. Set ONLY by
# TTNightmare.apply() on collapsing / visual+anim platforms; never in
# shipped level files (schema stays v5, §14.3).
var sweep_dir := 1.0
var _anim_triggered := false
var _anim_t := 0.0
var _anim_done := false
var _anim_bottom := 483.0  # extend/pop: current drawn bottom (level y)
var _anim_off := 0.0  # slide: current drawn x offset from the rest rect
var _collapse_front := -1.0  # collapsing: current front x (level); -1 = at rest
# Door 7 spring (28 Nov 2026, DESIGN-SPEC rev. 2 §2/§8). One `spring`
# platform kind, six subtypes. Fields parsed in setup(), validated
# upstream in TTLevelData.validate_level. Launch: a CONTACT spring
# (static/piston/column/hanging) sets the hero's velocity.y to
# -launch_velocity when he lands on the pad. Platforms process
# BEFORE the player in tree order (player added last), so the
# player's gravity applies in the SAME frame — the gravity-first
# discrete arc the checker models. D7 recheck fix round 1 (M1):
# contact launches pre-compensate by +g*dt/2 (see _launch_contact),
# so the first move is 1067 px/s and the rise is ~192 px for the
# D07 nominal 1093 (Cycle 2 calibration from 1090, which rose
# ~191 px); the 1090 default still rises ~191 px.
# jump launches from rideable springs compensate the other way in
# player.gd. A RIDEABLE spring (ferry/glider) does NOT launch on contact — the
# hero rides it, and a jump from it uses the spring launch
# (player.spring_launch_velocity, set by the platform each frame
# the hero stands on it, read by player.gd the same frame).
var spring_subtype := ""
var spring_launch_velocity := 1090.0
var spring_extension := 0.0
var spring_stem_x := 0.0
var spring_stem_w := 0.0
# Door 23 D23 (10 Dec 2026): spring_pad / dash_row draw state.
# spring_pad: the T-pad bar IS the node rect; the stem hangs
# below it (absolute rect from the data) and the bar draws in
# the pad colour (#3E6162, DESIGN-SPEC section 6). dash_row:
# the dash segments (absolute x0/x1 pairs) draw in the dash
# colour (#214F67); the collision is the one-way bounding box
# (the D23-3 fallback), not the segments.
var _d23_pad_col := Color(0.243, 0.380, 0.384)
var _d23_stem := Rect2()
var _d23_dash_segs: Array = []
var _d23_dash_col := Color(0.129, 0.310, 0.404)
# Door 24 recheck fix round 1 (10 Dec 2026, V-4): optional
# per-row dash width / gap (px, 720-space; defaults 10/9, the
# D23-3 subdivision). L119's rows carry dash_w 8 / dash_gap 8
# (the official period is ~16 px, spec §2.4 "~8 wide"); D23 rows
# carry no fields and keep 10/9. Validated upstream in
# level_data.gd _validate_d24_fields + tools/check_levels.py.
var _d23_dash_w := 10.0
var _d23_dash_gap := 9.0
# Door 24 recheck fix round 3 (SK4-1, 10 Dec 2026): per-row dash
# fade density (1.0 = full row). Set by
# level_runtime._d24_apply_dash_visibility from the live teeth
# tips; only L119 dash rows ever leave 1.0 (L114 keeps 1.0, so its
# draw path is byte-identical). The draw branch below dithers the
# dash at this density -- a uniform alpha cannot reproduce the
# official's measured fractions (blended over the blue bg it stays
# inside the dash-colour tolerance until alpha ~0.31, then steps
# to 0; the official reads 0.35-0.45 at R+4, 0.31-0.33 at R+8).
var d24_fade := 1.0
# Door 24 recheck fix round 3 (SK4-1): deterministic integer hash
# (absolute x, y) -> [0, 1) for the dash-fade dither. Uniform and
# stable frame to frame, so the drawn-pixel fraction tracks the
# fade density exactly and the pattern never flickers as the teeth
# move.
func _d24_dither(ax: float, ay: float) -> float:
	var h := (int(ax) * 374761393 + int(ay) * 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = (h ^ (h >> 16)) & 0xffff
	return float(h) / 65536.0
var spring_stem_bottom := 0.0
var spring_hidden := false
var spring_trigger_x := 0.0
var spring_column_x := 0.0
var spring_column_w := 0.0
var spring_column_top := 0.0
var spring_rest_x := 0.0
var spring_far_x := 0.0
var spring_speed_right := 0.0
var spring_speed_left := 0.0
var spring_dock_x := 0.0
var spring_appear_x := 0.0
var spring_glide_speed := 0.0
var spring_left_x := 0.0
var spring_slide_speed := 0.0
var spring_block_x := 0.0
var spring_block_w := 0.0
var spring_block_bottom := 0.0
var spring_rack_step := 0.0
var spring_rack_speed := 0.0
var _spring_hidden_now := false  # hidden (no draw, no collision) until triggered
var _spring_appeared := false  # latched: a hidden spring has appeared
var _spring_anim_t := -1.0  # visual extend/retract clock; -1 = idle at rest
var _spring_ext := 0.0  # current visual pad extension (px up from rest top)
var _piston_state := 0  # 0 rest, 1 extending, 2 extended (hold until respawn)
var _piston_ext := 0.0  # current physical extension (px up from rest top)
var _piston_impulsed := false  # first (rest-top) launch fired this extension
var _ferry_state := 0  # 0 rest-or-merged-left, 1 going right, 2 going left, 3 teleport-hide (1 frame, respawn reset ONLY)
var _ferry_teleport_hide := false  # D7 recheck fix round 3 (M4): hide the ferry one frame on the RESPAWN reset only — never on return
var _ferry_teleport_pending := false  # respawn reset armed in reset_state(); hide starts on the next _spring_ferry_step
var _glider_state := 0  # 0 hidden, 1 gliding to dock, 2 docked
var _column_slid := false  # latched: slid left for this attempt
var _rack_bar_passed := false  # this pad's approach shift fired this attempt
var _rack_prev_lead_x := 0.0  # hero leading-edge x last frame (this node)
# Shared E-rack (all four hanging pads move together) + shared ferry
# flag (the glider appears when the ferry reaches far_x). Statics,
# like conveyor_dir_shared / rise_wait_accum above. The rack offset
# is integrated once per physics frame (rack_offset_frame guard —
# four nodes would otherwise move it 4x in one frame).
static var rack_target_shared := 0.0
static var rack_offset_shared := 0.0
static var rack_offset_frame := -1
static var rack_ever_contacted := false  # H-R1: a pad contact latches the rack (no return)
static var rack_return_pending := false  # shift fired with no prior contact; arm the return on completion
static var rack_return_at := -1.0  # elapsed time for the armed return; -1 = none
static var ferry_at_far_shared := false
const SPRING_STD_LAUNCH := 1090.0
const SPRING_RACK_MAX := 96.0
# D7 recheck fix round 3 (M4): the ferry's return endpoint — 48 px past
# rest toward the left block (pad left 276 = rest 324 - 48; stem left
# 288). Official merged-left position (recheck pass 2: Lane A column
# run merges at stem left ~144 in 360-space; Verifier pedestal ~146;
# both within tracker noise of 144). Mirrored play (nightmare) flips
# the direction via sweep_dir, so the endpoint is rest - 48*sweep_dir.
const SPRING_FERRY_RETURN_LEFT := 48.0
# D7 recheck fix round 1 (H-R1, HYPOTHESIS ONLY): the rack returns
# ~0.60 s after a shift completes ONLY if no pad contact preceded
# that shift; once the hero has contacted a pad, the rack latches
# at its current offset. Official timeline (frames-30fps): single
# return f3835-39, 0.60 s after shift 1 completed (f3817); no
# return within 2.70 s after shift 3 (contacts preceded it).
# If verification shows this does not reproduce the official
# timeline, report it as unproven — do NOT invent another rule.
const SPRING_RACK_RETURN_DELAY := 0.6
const SPRING_PAD_COL := Color(0.725, 0.333, 0.039)  # dark brown (185,85,10)
const SPRING_HILITE_COL := Color(0.98, 0.85, 0.45)  # pale-yellow top highlight
const PISTON_EXTEND_TIME := 0.6  # §8: column extends over ~0.6 s
# Door 8 warp (29 Nov 2026, DESIGN-SPEC rev. 2.1 §2/§8, decisions
# D8-1/D8-12/D8-13). A warp is a non-solid teleport pad: no collision
# shape (like `visual`, but NOT skipped -- it needs _physics_process).
# Drawn as a concentric-square spiral in platform colour.
# B floor-left exit selection (fix round, 29 Nov 2026 — REPLACES the
# D8-12 absolute-x rule, `WARP_NEAR_X_THRESHOLD := 288`, which broke
# nightmare: the mirrored rest x is 970, so the first touch at rest
# read as FAR). Near/far is selected by SLIDE PROGRESS FROM REST:
# progress = |live_left - slide_from| / |slide_to - slide_from|
# (0 at rest, 1 at the cap); NEAR if progress < 0.5, FAR if >= 0.5.
# The spec's data string ("<= ~268 near; >= ~520 far; no data for
# 270-518") stays byte-equal. Nightmare mirrors slide_from/slide_to
# as left edges, so the same formula gives the mirrored threshold
# (normal: rest 268, cap 608 -> threshold left 438; nightmare:
# rest 970, cap 630 -> threshold left 800). The autopilot mirrors
# this rule in its own `_warp_exit_points` (Lane A).
# B floor-left slide trigger (fix round 1, 29 Nov 2026 — REPLACES the
# respawn + 2.0 s timer, which was the wrong MODEL, not just a wrong
# constant: the official slide follows the hero's fall in all four
# attempts, 17-18 frames @30 fps after he leaves the left ledge
# on a STRICT sustained-rise rule (Skeptic re-measure, recheck
# pass 2: lags 17/18/18/17; the old 18-20 bracket rested on the
# looser pass-1 threshold and is superseded), while respawn->slide
# varies 1.13-2.43 s. No fixed timer can reproduce all four
# attempts. The slide starts WARP_SLIDE_FALL_LAG after the hero's
# first on-floor -> airborne transition (walk-off or jump from the
# ledge); 17.5 frames @30 fps = 0.58 s sits in the centre of the
# strict measured range (fix round 2, 29 Nov 2026 -- was 0.633 s /
# 19 frames, live 19.5, 1.5-2.5 frames above the strict range).
# The data string ("hero_falls_from_left_ledge") stays byte-equal.
const WARP_SLIDE_FALL_LAG := 0.58
# appears_when: trigger + delay before the warp/block shows.
# L039 lower warp/block (fix round 1, model REVISED 29 Nov 2026):
# both timers run from the 6th stepper touch (final slot 373),
# NOT from corridor entry -- the block appears 55/56/56 frames
# @30 fps and the warp 81/80/80 frames after the 6th touch. The
# rev. 2.3 entry-based reading is SUPERSEDED (its figures varied
# because the fall time from the 6th touch varies). Implemented as
# per-node `appear_delay` (block 1.86 s, warp 2.68 s from the
# final-slot timestamp); this const is only the fallback when a
# node has no appear_delay. L036 W3 keeps its own shorter delay
# (WARP_APPEAR_DELAY_SHAFT): it first appears ~2 frames @10 fps
# after the W2 entry = 6/7/7 frames @30 fps (0.20-0.23 s), measured
# frame-by-frame in recheck pass 2 (29 Nov 2026); 0.20 s gives live
# ~6.5 frames, inside 6/7/7. The old 0.35 s was NEVER frame-measured
# in recheck pass 1 (its "MATCH" was an unmeasured carry-over) and
# gave live 11.0 frames -- fix round 2.
const WARP_APPEAR_DELAY := 1.23
const WARP_APPEAR_DELAY_SHAFT := 0.20
# L039 collapse: lag after the hero's centre first passes a segment's
# edge in his direction of travel (right edge moving right, left edge
# moving left / in nightmare), then the segment sinks at
# WARP_COLLAPSE_SINK (gone from the corridor/lower band ~0.6 s after
# the first drop). Fix round, 29 Nov 2026: the old right-edge-only
# latch fired every segment in frame 1 in nightmare (hero spawns
# right, walks left).
const WARP_COLLAPSE_LAG := 1.3
const WARP_COLLAPSE_SINK := 300.0
# L038 mid bar retraction (Door 8 fix round, 29 Nov 2026, D8-15):
# the upper slab retracts its block-side edge 50 px (normal right
# edge 624 -> 574; mirrored left edge 656 -> 704) over
# D8_38_RETRACT_TIME once the hero's centre-x crosses
# D8_38_RETRACT_TRIGGER_X in his direction of travel (473 normal;
# 1280 - 473 = 807 mirrored). Stays retracted; resets to full on
# respawn. Skeptic's PIL numbers: edge 311 -> 287 (360-space) over
# 5 frames @30 fps (~0.17 s), trigger hero cx ~470-476 (720-space).
const D8_38_RETRACT_TIME := 0.1667  # 5 frames @30 fps
const D8_38_RETRACT_PX := 50.0
const D8_38_RETRACT_TRIGGER_X := 473.0
# E roamer: hop at most every WARP_ROAMER_HOP_TIME (D8-12: the advance
# trigger is a hypothesis -- after a floor-warp use, possibly a
# ~25-30 frame timer; 2.75 s is the 10 fps-frame reading).
const WARP_ROAMER_HOP_TIME := 2.75
var warp_subtype := ""
var warp_exit := Vector2.ZERO
var warp_exit_far := Vector2.ZERO
var warp_has_far_exit := false
var warp_opens_shaft := false
var warp_slide_from := 0.0
var warp_slide_to := 0.0
var warp_slide_speed := 0.0
var warp_slide_dir := 1.0
var warp_slide_trigger := ""
var warp_drop_speed := 0.0
var warp_drop_trigger := ""
var warp_step := 0.0
var warp_slots: Array = []
var warp_exit_offset_x := 0.0
var warp_exit_y := 0.0
var warp_advance_trigger := ""
# Shared by warp + solid (appears_when lives on both kinds).
var appear_when := ""
# Per-node appear delay (s) for hero_falls_below_corridor: the L039
# lower block appears 1.86 s and the lower warp 2.68 s after the
# stepper reaches its final slot (official: block 55/56/56 frames
# @30fps, warp 81/80/80 frames after the 6th touch). -1 = use the
# WARP_APPEAR_DELAY fallback. Read from data in setup().
var appear_delay := -1.0
# Elapsed time when the stepper first reached its final slot (-1 =
# not yet this attempt). The L039 appear timers run from here, NOT
# from the hero's corridor fall (official block/warp appear
# 55.7/80.3 frames after the 6th touch regardless of fall time).
var _warp_final_slot_at := -1.0
var _appear_hidden := false
var _appear_pending := false
var _appear_at := -1.0
var _warp_used := false
var _warp_slot := 0
var _warp_sliding := false
var _warp_dropped := false
var _warp_roam_at := -1.0
var _warp_roam_moving := false
# B floor-left slide trigger (fix round 1): elapsed time of the hero's
# most recent on-floor -> airborne transition; -1 while grounded.
var _warp_fall_t0 := -1.0
var _warp_fall_was_on_floor := false
# Door 16 D16-10 (02 Dec 2026): piston pillars (L077), sliding gap
# filler (L078), elevator (L078), sweeper warp (L078 SPB), static
# null-exit warp (L078 SPT). Parsed in setup(), validated upstream
# in TTLevelData.validate_level. The piston cycle is driven by
# `elapsed` (reset on retry, so the cycle restarts per attempt);
# the gap filler and sweeper are runtime-triggered; the elevator
# auto-cycles from load.
var piston_dir := "down"
var piston_period_s := 0.0
var piston_phase_s := 0.0
var piston_open_s := 0.0
var piston_rise_px := 0.0
var piston_drop_px := 0.0
var piston_open := false
# Door 16 recheck fix round 1 (02 Dec 2026, rev. 4.4): hero-triggered pistons
# (L077 S3/S3a) + latch freeze (S1/S2) + no-cycle (P5) + tint (P5).
# `trigger_x` (> 0) replaces the cycle: the piston stays closed until the
# runtime calls piston_trigger(); `trigger_delay_s` delays the opening after
# the trigger (S3a 0.3 s); `latch_open` keeps it open until reset (S3).
# `piston_cycle == false` disables the cycle entirely (P5, slide-driven).
# `piston_frozen` (set by the runtime when S3 opens) holds a cycling piston
# CLOSED for the rest of the attempt (the S1/S2 latch freeze).
var piston_trigger_x := 0.0
var piston_trigger_delay_s := 0.0
var piston_latch_open := false
var piston_cycle := true
var piston_tint := Color(0, 0, 0, 0) # transparent = no override
var piston_frozen := false
var _piston_triggered := false
var _piston_trigger_at := -1.0
var _piston_trigger_done := false
var gap_retract_dx := 0.0
var gap_retract_speed_px_s := 0.0
var _gap_retracting := false
var gap_retracted := false
var elev_bottom_top_y := 0.0
var elev_rise_speed_px_s := 0.0
var elev_hold_s := 0.0
var elev_park_at_top := false # rev. 4.4 (R-B6): park at the top until reset
var elev_start_on_board := false # rev. 4.4 cycle 1 (R-B6): wait at the
# Door 17 D17-6 (03 Dec 2026): `thinning` (L081 only) -- the platform
# thins symmetrically about its centreline and vanishes. thin_steps
# is [{h, at_s}] (heights, offsets from thin start); the runtime
# starts it via thin_start() at the first ball-bounce trough after
# activation. The live height drives _live_rect (draw) + the shape
# size (collision); the centre never moves.
var thin_trigger := ""
var thin_steps: Array = []
var _thin_started := false
var _thin_t := 0.0
var _thin_h := 0.0
var _thin_gone := false
# Door 18 D18-1 (03 Dec 2026): `crate` / `rise_slab` /
# `slide_slab` / `rise_bridge` (L086-L090 only) -- see setup()
# for the field parse. Crate: contact-coupled push (no
# crate-owned speed -- the push direction comes from
# player.input_dir() and the speed from player.run_speed,
# because move_and_slide zeroes velocity.x when the hero is
# blocked against the crate), an optional gravity fall at the
# push limit, an optional crumble (symmetric width loss about
# the current centre, on a global clock armed by K2's first push
# + 0.3 s), and an optional one-shot timed slide on the stage
# timer. Rise slab: ABSENT -> STUB (hero-cx trigger) ->
# EXPANDING (hero-descend trigger, 0.6 s) -> FULL -> SINKING
# (global sink, 1.25 s after the first board on any slab, 12
# px/s, no floor). Slide slab: one-shot timer law (out, hold,
# back). Rise bridge (D18-DATA-9, L090 only): ABSENT (the pit
# is open, the PT teeth exposed) -> RISING (hero-cx trigger,
# 0.15 s, top 612 -> 578) -> UP (stays, flush with the floor).
# The pedestal retract (L089 P1/P2) is driven by the runtime via
# start_pedestal_retract().
static var _d18_crumble_at := -1.0  # elapsed time the Stage C crumble starts (-1 = not armed)
static var _d18_sink_armed_at := -1.0  # elapsed time the L089 global slab sink starts (-1 = not armed)
var crate_pushable := false
var crate_push_dir := ""
var crate_push_min_x := 0.0
var crate_push_max_x := 0.0
var crate_falls := false
var crate_fall_g := 3110.0
var crate_fall_rest_y := -1.0
var crate_has_crumble := false
var crate_crumble_rate := 0.0
var crate_has_timed_slide := false
var crate_ts_at := 0.0
var crate_ts_speed := 0.0
var crate_ts_dir := ""
var crate_ts_max_x := 0.0
# Rev. 3.4 D18-17 (F-R1): rise cycle (L087 N1 only) -- stage-timer
# rise / slide / sink / re-emerge. Parsed from `rise_cycle`; the crate
# starts HIDDEN inside the band and is never pushable. The rev. 3.3
# sink+drift law (sink_dx) is DELETED -- the official notch slides
# left at constant height, then sinks vertically (see _crate_step).
var crate_has_rise_cycle := false
var crate_rc_rise_at := 0.0
var crate_rc_rise_s := 0.0
var crate_rc_slide_at := 0.0
var crate_rc_slide_s := 0.0
var crate_rc_slide_dx := 0.0
var crate_rc_sink_at := 0.0
var crate_rc_sink_s := 0.0
var crate_rc_reappear_at := 0.0
var crate_rc_reappear_s := 0.0
var _crate_rc_hidden := false  # rise-cycle crate is inside the band (invisible, non-solid)
var _crate_ts_done := false  # timed slide reached max_x (N1: then it falls)
var _crate_falling := false
var _crate_fall_vy := 0.0
var _crate_w := 0.0  # current width (crumble shrinks it)
var _crate_gone := false
var _crate_support := Vector2(-1.0, -1.0)  # crumble support span [x_min, x_max] (-1 = none; set by the runtime)
var _crate_landing_zones: Array = []  # Rect2s below the crate it can land on (set by the runtime)
var _crate_pushing := false  # the hero pushed this crate this frame
var _crate_push_hold := false  # fix round cycle 2: push hysteresis
	# latch -- true while a push is in progress, so the window
	# admits the 4.05 px post-push gap on the next frame
var slab_stub_w := 38.0
var slab_stub_trigger_x := 0.0
var slab_expand_feet_y := 376.0
var slab_expand_s := 0.6
var slab_sink_delay_s := 1.25
var slab_sink_rate := 12.0
var _slab_state := 0  # 0 absent, 1 stub, 2 expanding, 3 full
var _slab_w := 0.0  # current width
var _slab_expand_t := 0.0
var _slab_prev_hero_cx := -1.0
var _slab_prev_feet_y := -1.0
var slide_at_s := 0.0
var slide_dx := 0.0
var slide_out_s := 0.0
var slide_hold_s := 0.0
var slide_back_s := 0.0
var bridge_trigger_x := 0.0
var bridge_trigger_dir := "right"  # D18-15: only this crossing direction fires
var bridge_trigger_feet_min_y := -1.0  # D18-15: floor-run gate, feet_y must be >= this (-1 = no gate)
var bridge_trigger_delay_s := 0.0  # D18-15: delay between the qualifying crossing and the rise
var _bridge_arm_t := -1.0  # elapsed time the rise starts (-1 = not armed)
var bridge_rise_s := 0.15
var bridge_down_top_y := 612.0
var _bridge_state := 0  # 0 down/absent, 1 rising, 2 up
var _bridge_rise_t := 0.0
var _bridge_prev_hero_cx := -1.0
# Door 19 D19-1 (04 Dec 2026): lift / popup / rise_slide /
# pit_fill fields + state (validated upstream in
# TTLevelData.validate_level).
var lift_profile := ""
var lift_trigger := ""
var lift_reset := "on_retry"
var lift_accel := 0.0
var lift_v0 := 0.0
var lift_speed := 0.0
var lift_speed2 := 0.0
var lift_top_y := 0.0
var lift_pause_y := -1.0
var lift_pause_s := 0.0
var lift_carries_door := false
var lift_plateaus: Array = []
var lift_burst_gaps: Array = []
# Door 19 fix round 1 (04 Dec 2026, D19-FIX1): `trigger_zone`
# ([x0,y0,x1,y1], hero-feet zone for trigger "near" -- the E
# ledge only).
var lift_trigger_zone: Array = []
var _lift_state := 0  # 0 rest, 1 rising, 2 latched at top, 3 retracting (on_death), 4 paused (latch)
var _lift_v := 0.0  # current rise speed (accel profile)
var _lift_pause_t := 0.0
var _lift_phase2 := false  # latch lift 5: past the pause, rising at speed2
var _lift_burst := 0  # next burst index (lift 6 only)
var _lift_retracting := false  # on_death retract armed by begin_death_retract()
var popup_rise_h := 0.0
var popup_rise_v := 0.0
var popup_hold_s := 0.0
var popup_retract_v := 0.0
var popup_trigger_dist := 50.0
var _popup_state := 0  # 0 parked (hidden), 1 rising, 2 holding, 3 retracting
var _popup_t := 0.0
var _popup_armed := true  # edge-triggered re-arm: re-fires only after the hero leaves the zone
var rise_slide_rise_h := 0.0
var rise_slide_rise_v := 0.0
var rise_slide_hold_s := 0.0
var rise_slide_slide_v := 0.0
var rise_slide_dir := "right"
var rise_slide_trigger_x := 0.0
var rise_slide_trigger_dir := "left"
var rise_slide_trigger_feet_max := 0.0
# Door 19 rev. 3.5 D19-12: two-phase rise. The block rests HIDDEN
# below the walkway (rest rect top y334, inside the big mass; the
# notch is empty at rest) and SLOW-FILLS to the walkway (fill_h at
# fill_v) on the fill trigger, dwells fill_dwell_s, then the fast
# rise (existing trigger) to rect.y - fill_h - rise_h.
var rise_slide_fill_h := 0.0
var rise_slide_fill_v := 0.0
var rise_slide_fill_trigger_x := 0.0
var rise_slide_fill_trigger_dir := "left"
var rise_slide_fill_trigger_feet_max := 0.0
var rise_slide_fill_dwell_s := 0.0
var _rise_slide_state := 0  # 0 hidden rest, 1 slow filling, 2 dwelling/waiting for the fast trigger, 3 fast rising, 4 holding, 5 sliding, 6 snapping back
var _rise_slide_t := 0.0
var pit_fill_pit_rect := Rect2()
var pit_fill_fill_v := 0.0
var pit_fill_hold_s := 0.0
var pit_fill_sink_v := 0.0
var pit_fill_fill_delay := 0.0
var pit_fill_fill_feet_y := 0.0
var pit_fill_retract_x := 0.0
var pit_fill_retract_feet_max := 0.0
var _pit_fill_state := 0  # 0 parked at rest, 1 descending, 2 holding, 3 sinking (rev. 3.9 D19-27)
# Door 20 D20-1 (05 Dec 2026): lever kinds (L096-L100, rev. 3 SS4).
# lever_slab (L096): rotates about `pivot` from rest_angle_deg
# (-90) through sweep_deg (108) at omega_deg_s (25.1), rests
# rest_s (0.86; first_rest_s 1.38 after load), hold_s 0. The
# shape is the 1484x334 slab (length 1264 + tail_px 220) offset
# (522, 0) local from the pivot; the node position IS the pivot.
# The return sweep (end -> rest) runs at the same omega -- the
# official never shows it (the win lands at the +18 deg end),
# so the symmetric return is an implementation inference.
var d20_slab_pivot := Vector2.ZERO
var d20_slab_length := 0.0
var d20_slab_tail := 0.0
var d20_slab_thickness := 0.0
var d20_slab_rest_deg := -90.0
var d20_slab_sweep_deg := 0.0
var d20_slab_omega := 0.0
var d20_slab_rest_s := 0.0
var d20_slab_first_rest_s := 0.0
var d20_slab_mirrored := false  # NM: pivot x 1268, sweep -90 -> -198
var _d20_slab_angle := -90.0  # current rotation (deg)
var _d20_slab_state := 0  # 0 resting, 1 sweeping down, 2 returning up
var _d20_slab_t := 0.0  # time in the current state
var _d20_slab_first := true  # the next rest is the first (1.38 s)
# lever_rotor (L097): a bar (bar_len x bar_w) rotating about
# `pivot` at omega_deg_s (Godot rotation sign = spec sign,
# proven by probes/p5_B.json PCA). Triggered on step-on,
# delay_s then ramp_s to full speed; snaps to 0 deg on respawn.
var d20_rotor_pivot := Vector2.ZERO
var d20_rotor_omega := 0.0
var d20_rotor_bar_len := 0.0
var d20_rotor_bar_w := 0.0
var d20_rotor_disc_r := 0.0
var d20_rotor_delay_s := 0.0
var d20_rotor_ramp_s := 0.0
var _d20_rotor_angle := 0.0
var _d20_rotor_state := 0  # 0 at rest, 1 delaying, 2 ramping, 3 full speed
var _d20_rotor_t := 0.0
var _d20_rotor_omega_now := 0.0
# lever_square (L098): three entries distinguished by `part`.
# square: rotates about its centre through the rocking extrema
# (keyed to motion start), then spins continuously at
# final_spin_deg_s (-53, NO final hold -- M-2 binding). On
# respawn it rotates back to 0 deg at reset_speed_deg_s (26).
# shelf: extends left from the right mass at extend_v (15 px/s, rev. 3.1)
# to max_left (952), starting start_delay_s (2.94 s) after the square
# starts ROCKING (state 2 -- the first rocking extremum), NOT at the
# square trigger (step-on). Rev. 3.1 / DATA-13 (SF1): the old law
# (11 px/s from step-on, cap x900) was an unmeasured assumption.
# ramp: a rotated plank (from -> to) that extends on hero
# approach and retracts after the square triggers.
var d20_sq_part := ""
var d20_sq_centre := Vector2.ZERO
var d20_sq_side := 0.0
var d20_sq_extrema: Array = []
var d20_sq_final_spin := 0.0
var d20_sq_delay_s := 0.0
var d20_sq_reset_speed := 0.0
var d20_sq_shelf_extend_v := 0.0
var d20_sq_shelf_max_left := 0.0
var d20_sq_shelf_start_delay_s := 0.0  # rev. 3.1: seconds after rocking start
var d20_sq_ramp_from := Vector2.ZERO
var d20_sq_ramp_to := Vector2.ZERO
var d20_sq_ramp_thickness := 0.0
var d20_sq_ramp_trigger_cx := 0.0
var d20_sq_ramp_retract_delay_s := 0.0
var _d20_sq_angle := 0.0
var _d20_sq_prev_angle := 0.0  # previous frame's angle (deg), for the angular velocity
var d20_surface_vy := 0.0  # D20-BOOST: the square's surface vertical velocity (px/s, negative = up) at the hero's feet, set each frame the hero stands on the square; the player's jump adds it to velocity.y.
var d20_surface_vx := 0.0  # D20-BOOST: the square's surface horizontal velocity (px/s) at the hero's feet; the player's jump carries it for 0.6 s (a timer, since the controller sets velocity.x every frame). With the counterclockwise spin (spec-fix cycle 2: -53 deg/s, D20-DATA-14 closed) a hero right of the centre is carried UP (negative vy) and a hero above the centre gets a leftward boost (up to ~-124 px/s); the official hop needs no rightward boost (169 px at 243 px/s in 0.7 s, the frozen jump unassisted).
var _d20_sq_state := 0  # 0 at rest, 1 delaying, 2 rocking, 3 spinning, 4 returning
var _d20_sq_t := 0.0  # time since motion start (rocking) / since state start
var _d20_sq_extremum := 0  # next extremum index
var _d20_sq_square_node: TTPlatform = null  # the square node (shelf/ramp poll it)
var _d20_sq_shelf_left := 0.0  # current shelf left edge x
var _d20_sq_shelf_right := 0.0  # current shelf right edge x (mirrored shelf, extends right)
var _d20_sq_shelf_started := false
var _d20_sq_shelf_t := 0.0  # rev. 3.1: time since the square started rocking
var _d20_sq_ramp_len := 0.0  # current ramp length (full = present)
var _d20_sq_ramp_state := 0  # 0 present at rest, 1 rotating, 2 held, 3 retracting, 4 spent
var _d20_sq_ramp_t := 0.0
var _d20_sq_ramp_angle := 0.0  # rest direction of the bar (deg, from -> to: 0 normal, 180 NM)
var _d20_sq_ramp_cur := 0.0  # current bar tilt (deg, 0 at rest; slews to rotate_to_deg)
var _d20_sq_ramp_ext := 1.0  # +1: bar extends +x from the pivot (normal); -1: -x (NM)
var _d20_sq_ramp_full_len := 0.0
var _d20_sq_ramp_pos := Vector2.ZERO  # CYCLE 2c: authoritative bar CENTRE.
# The node itself sits at the PIVOT and never moves (slab pattern);
# the centre is kept here for the standing check. (Cycle 1 put the
# node at the bar centre and rotated it in place -- the hero rode a
# centre-pivoted bar ~70 px too low and walked off the raised end
# into the square's left face. Cycle 2 moved the centre via
# set_deferred but the rotation stuck at 0; cycle 2b deferred the
# rotation too and the position stuck at the data-rect centre.
# AnimatableBody2D sync_to_physics will not move AND rotate a node
# from _physics_process in the same frame; the pivot-origin design
# sidesteps it entirely.)
var d20_sq_ramp_rotate_to := 0.0  # final tilt (deg, data; mirrored in NM)
var d20_sq_ramp_rotate_speed := 0.0  # rotation speed (deg/s, data)
# lever_bridge (L099): a vertical bar (48x288) that slides to
# slide_target_cx at slide_v, pauses, drops drop_px in drop_s,
# holds (retract when elapsed since drop end >= hold_min_s AND
# the hero has been on the bottom floor >= hero_bottom_min_s,
# capped at hold_s), then retracts (despawns) in retract_s.
var d20_br_rest_cx := 0.0
var d20_br_slide_target_cx := 0.0
var d20_br_slide_v := 0.0
var d20_br_pause_s := 0.0
var d20_br_drop_px := 0.0
var d20_br_drop_s := 0.0
var d20_br_hold_s := 0.0
var d20_br_hold_min_s := 0.0
var d20_br_hero_bottom_min_s := 0.0
var d20_br_retract_s := 0.0
var d20_br_trigger_x := 0.0
var d20_br_trigger_dir := "left"
var d20_br_trigger_tol := 0.0
var _d20_br_state := 0  # 0 rest, 1 sliding, 2 pausing, 3 dropping, 4 holding, 5 retracting, 6 gone
var _d20_br_t := 0.0
var _d20_br_drop_end_t := 0.0  # elapsed at drop end
var _d20_br_hero_bottom_t := 0.0  # accumulated hero-on-bottom-floor time
var _d20_br_prev_hero_cx := -1.0
# lever_swing (L100): six bars (bar_len x bar_w) following the
# hero with slot offsets (formation-follow, <= track_speed_max),
# tilting to tilt_max_deg hero-driven, NO swing period. The
# hubs-only entry (bar_index -1) draws the 5 static hub discs +
# the moving (638,264) hub disc (which rides bar index 4 on the
# top run, M-10). Bars rest stacked at rest_stack_rect.
var d20_sw_bar_index := 0
var _d20_sw_pos := Vector2.ZERO  # D20-FIX20: authoritative bar pos (see _d20_swing_step)
var d20_sw_bar_count := 0
var d20_sw_hubs: Array = []
var d20_sw_bar_len := 0.0
var d20_sw_bar_w := 0.0
var d20_sw_disc_r := 0.0
var d20_sw_tilt_max := 0.0
var d20_sw_track_max := 0.0
var d20_sw_delay_s := 0.0
var d20_sw_hubs_only := false
var _d20_sw_state := 0  # 0 at rest (stacked), 1 delaying, 2 following
var _d20_sw_t := 0.0
var _d20_sw_tilt := 0.0  # current tilt (deg)
var _d20_sw_hub_pos := Vector2.ZERO  # moving hub live position (hubs entry)
var _d20_sw_hub_bar: TTPlatform = null  # bar index 4 (wired by the runtime)
var _d20_sw_static: StaticBody2D = null  # FIX-ROUND-4 CYCLE 1 (scratch): the swing bar's collision lives on this StaticBody2D child, so the bar does not carry the hero (a StaticBody2D has no platform velocity); the AnimatableBody2D parent still owns the motion law, draw and live rect, and the child follows its transform.
# Door 21 D21 (06 Dec 2026): Soko member vars. Mirrors
# tools/check_levels.py _check_platform (Soko branches) and
# godot/scripts/level_data.gd _validate_platform -- the three must
# never drift.
# soko_disc (L102): a 48x48 rolling disc (top safe, sides lethal).
# The node position is the disc CENTRE (authoritative, pushed via
# set_deferred -- D20 lesson: setting `position` on an
# AnimatableBody2D inside _physics_process does NOT stick).
var _d21_disc_dir := 0  # +1 rolls right, -1 rolls left, 0 static (pocket disc)
var _d21_disc_rolling := false
var _d21_disc_target_x := -1.0  # merge centre (runtime-set); -1 = no target
var _d21_disc_speed := 120.0  # px/s (nightmare 184.8, set by nightmare.gd)
var _d21_disc_pos := Vector2.ZERO  # authoritative centre
# soko_sweep (L103): a 192-diameter rising disc. The node position
# is the hub (centre). State: 0 waiting (restart delay), 1 phase-1
# rise (30 px/s to hub 500), 2 phase-2 rise (90 px/s to hub -96),
# 3 done at rest (no mid-attempt re-rise).
var _d21_sweep_state := 0
var _d21_sweep_t := 0.0
var _d21_sweep_hub := Vector2.ZERO  # current hub (authoritative)
var _d21_sweep_rest_hub := Vector2.ZERO
var _d21_sweep_speed1 := 30.0  # phase-1 px/s (nightmare 46.2)
var _d21_sweep_speed2 := 90.0  # phase-2 px/s (nightmare 138.6)
var _d21_sweep_restart_delay := 2.2  # s after load/respawn (UNSCALED in NM; fix round 1, Skeptic F1 -- was 5.6)
var _d21_sweep_transition_hub := 500.0  # MODEL
var _d21_sweep_fading := false  # death fade in progress
var _d21_sweep_fade_t := 0.0
# soko_lift (L105): the 44x46 lift box. The node position is the
# box CENTRE (authoritative, pushed via set_deferred). State: 0
# waiting for board, 1 rising a 48-px step, 2 holding, 3 at top.
var _d21_lift_state := 0
var _d21_lift_t := 0.0
var _d21_lift_pos := Vector2.ZERO  # authoritative centre
var _d21_lift_rest_top_y := 0.0  # rest top y (434)
var _d21_lift_steps_done := 0  # 0..6 (top at 6, top y 146)
var _d21_lift_step_px := 0.0  # px risen in the current step
var _d21_lift_rise_speed := 160.0  # px/s (nightmare 246.4)
var _d21_lift_rise_delay := 0.5  # s after board (MODEL 0.4-1.4)
var _d21_lift_hold_s := 0.4  # s between steps (MODEL 0.1-0.7)
var _d21_lift_boarded := false  # set by the runtime on board
var _d21_lift_pushing := false  # set by the runtime while pushing
var _d21_lift_push_phase := 0  # 0 pushing a burst, 1 pausing
var _d21_lift_push_t := 0.0
var _d21_lift_push_px := 0.0  # px pushed in the current burst
var _d21_lift_push_start_x := 0.0  # burst start centre-x
var _d21_lift_pushed := false  # true once the box moved right of rest
var _d21_lift_returning := false  # set by the runtime: slide back left
var _d21_lift_return_target_x := 0.0  # return centre-x (set on entering state 4)
var _d21_lift_return_dir := -1.0  # -1 slide left (normal), +1 slide right (NM)
var _d21_lift_push_dir := 1.0  # set by the runtime: +1 normal, -1 NM
var _d21_lift_push_speed := 150.0  # px/s (nightmare 231)
var _d21_lift_push_pause := 0.2  # s between bursts (MODEL 0.1-0.5)
# top-state column (L105, recheck fix round 3 cycle 2, V-R3-1 /
# F-SK9): the second dark-teal box hanging from the ceiling above
# the docked lift box -- steady rect [box_left - 48, 96, 46, 48],
# tracking the box through push + return. _d21_col_t 0..1 is the
# centre-anchored scale-in (0 -> 1 over 0.30 s once the lift's
# live top crosses 168 during its final rise step -- recheck fix
# round 3 cycle 3, Skeptic F-SK14: bracket (166,170], duration
# 0.30 s / 9 frames first-nub->full; the cycle-2 161 / 0.27 s came
# from the first 0.30-scale nub, missing the 2-4 px first nub);
# it latches at 1 until reset_state() clears it (the column
# vanishes the frame the box re-docks at rest). Draw-only, no
# collision.
var _d21_col_t := 0.0
# reveal_panel (L102): a dark cover retracting on hero proximity.
# _d21_panel_t 0 = covered, 1 = fully retracted (leftward slide --
# the right edge retreats at 600 px/s, anchored at the left edge;
# fix round 1, Skeptic F2 -- the rev. 5.1 upward collapse is
# WITHDRAWN, DESIGN-SPEC rev. 5.2 §2.2).
var _d21_panel_t := 0.0
var _d21_panel_retracting := false  # set by the runtime on proximity
var _d21_panel_speed := 600.0  # px/s (nightmare 924)
# Door 32 fix round 1 (16 Dec 2026, DATA-11): key_cover --
# platform-coloured concealment cover (role cover, non-solid,
# z16 above key/star) / appearing pendant (role pendant,
# absent at spawn, live-strip collision). _kc_f 0 = spawn
# state (covered / absent), 1 = revealed / fully in; latched;
# reset_state re-covers / removes. Slide: cover left =
# anchored left, right edge retreats; cover right = anchored
# right, left edge advances; cover down = anchored bottom,
# top edge retreats down; pendant left = anchored right,
# strip widens left; pendant right = anchored left, strip
# widens right (nightmare mirror).
var kc_role := ""
var kc_slide := ""
var kc_travel_s := 0.13
var kc_trigger: Dictionary = {}
var kc_f := 0.0
var kc_latched := false
var kc_seen := false
# lift_notch (L105, recheck fix round 2, V-1; height 17 -> 20
# recheck fix round 5, F-SK15, rev. 5.14): the left room notch
# [374,400,17,20] retracts leftward into the wall when the lift
# leaves its dock and slides back out on dock/respawn. _d21_notch_t
# 1 = fully out, 0 = fully retracted; _d21_notch_docked is set by
# the runtime every frame from the lift's docked state (state 0).
# Retract rate 1/0.10 per s; slide-out is INSTANT on dock/respawn
# (fix round 2 cycle 2, F-SK7: the official retracts over ~0.10 s,
# dense 1-frame scan s5 f0174->f0178, dark 0.99->0.64->0.31->0.10->
# 0.00, right edge 195->192->189->187->gone in 360-space; it pops
# back in one frame on re-dock, f0405 0.00 -> f0406 0.98).
# reset_state() deliberately does NOT snap _d21_notch_t: after a
# death the notch pops back in the first frame the lift re-docks.
var _d21_notch_t := 1.0
var _d21_notch_docked := true
# top_notch (L105, recheck fix round 3, R2-A4): the top room notch
# [576,96,28,18] is a tapered tab hanging below the ceiling,
# driven from the lift's LIVE TOP (runtime-set
# _d21_top_notch_short): full (t=1) while the lift top is above
# 184, snapped to a ~y100 stub (t=0) once the lift top crosses
# 184 during its final rise step. Both transitions are 1-frame
# snaps in the official (30 fps: shorten f0277->f0278, restore
# f0405->f0406), so t snaps 1<->0 with no slide rate (unlike the
# V-1 notch's 0.10 s retract). reset_state() deliberately does
# NOT snap _d21_top_notch_t: after a death the tab pops back the
# first frame the lift re-docks.
var _d21_top_notch_t := 1.0
var _d21_top_notch_short := false
# Recheck fix round 3 cycle 2 (F-SK11): the stepped taper is
# asymmetric -- the tip drifts right (tip centre 591.5 vs rect
# centre 590) -- so in nightmare the table must be mirrored
# (runtime-set from _d21_is_nm, like _d21_lift_push_dir).
var _d21_top_notch_mirrored := false
# Recheck fix round 3 cycle 3 (V-R3-2): the mirror flag is set by
# the runtime every physics frame, but the tab node drew exactly
# once -- at build, with the default mirrored=false -- because
# _d21_top_notch_step only called queue_redraw() on a t snap, so
# the NM rest tab rendered UNMIRRORED until the first ride. This
# remembers the mirrored value the node last drew with, so the
# step function can redraw the node once when the flag flips.
var _d21_top_notch_mirrored_drawn := false


var _pit_fill_t := 0.0
var _pit_fill_fill_at := -1.0  # elapsed time the fill starts (-1 = not armed)
var _pit_fill_prev_feet_y := -1.0
var sink_stop_y := -1.0  # D18-DATA-7: a falling platform stops sinking at this top y
var _sink_stopped := false
var _ped_retracting := false
var _ped_dir := ""  # "left" = right edge retreats (normal P1); "right" = left edge advances (mirrored P2)
var _ped_rate := 0.0
var _ped_left := 0.0
var _ped_w := 0.0
var _ped_gone := false
# bottom until the hero boards it, THEN rise (the elevator does not rise
# on a timer — a 120 px/s rise from t=0 is gone before the hero reaches
# it, and it never cycles back; the official hero boards it and rides it
# up, bounce peaks rising as it rises). Set by elevator_start().
var _elev_started := false
var _elev_state := "rising" # "rising" | "holding" | "parked" | "waiting"
var _elev_hold_t := 0.0
var sweeper_x_from := 0.0
var sweeper_x_to := 0.0
var sweeper_speed_px_s := 0.0
var _sweeper_parked := false
# Door 16 D16-11 (02 Dec 2026, fix): the start snap is deferred
# to _warp_sweeper_step (the body's own physics callback). This
# node is an AnimatableBody2D with sync_to_physics=true, so a
# position set from ANOTHER node's physics callback (the runtime
# calling warp_sweeper_start()) is overwritten -- the computed
# 368 read back as the old centre 662 immediately after the
# assignment, so the SPB swept from its data rect (642) instead
# of x_from (348) and was already at ~920 when the hero fell.
var _sweeper_snap := false
var _sweeper_sweeping := false
var _warp_null_exit := false
# Collapse-on-pass (solid only, L039 corridor).
var collapse_on_pass := false
# Door 12 D12 (01 Dec 2026): proximity_slide (Stage E movers) + tab
# (Stage B squares, draw-only). A proximity_slide is solid at rest
# and slides by (dx, dy) while its hero-position trigger holds,
# snapping back when it releases (travel_s up, return_s down);
# the trigger is a PLACEHOLDER for the left blocks (§8 #17
# counterexample) and a HYPOTHESIS for the right-top block (§8
# #26) -- neither is trusted as measured. The tab is drawn full
# at spawn, EXCEPT the top/bottom tabs, which are drawn retracted
# at spawn (fix round 1, F2: official f907-f1100 has top/bottom
# IN, mid FULL); the runtime draws the mid tab as its `half` rect
# at attempt_timers 4.3 s (was: hidden entirely).
var prox_dx := 0.0
var prox_dy := 0.0
var prox_trigger_kind := ""
var prox_trigger_x := 0.0
var prox_travel_s := 0.3
var prox_return_s := 0.07
var _prox_f := 0.0  # 0 rest, 1 fully slid
# Door 32 D32 (15 Dec 2026, rev.4.1 D32-10): scoped
# proximity_slide amendment. latch (L156 tab + L160 segment):
# once fired stays slid until respawn. trigger.feet_y + arm
# "after_saw_despawn" + reentry "seen_opposite_side_since_arm"
# (L160 segment only, required): fire = armed AND seen on the
# opposite side of trigger since arm (any feet) AND grounded
# feet_y+-2 at trigger. collision "after_latch_disjoint"
# (L156 tab only): shape disabled at home/spawn, enabled first
# frame after latch with hero bbox disjoint from live rect.
var prox_latch := false
var prox_latched := false
var prox_trigger_feet_y := -1.0
var prox_arm := ""
var prox_armed := false
var prox_reentry := ""
var prox_seen := false
var prox_collision := ""
var _prox_collision_on := true
var has_tab := false
var _tab_full := Rect2()
var _tab_half := Rect2()
var _tab_half_draw := false
var _tab_spawn_hidden := false
var _tab_visible := true
var _collapse_latched := false
var _collapse_drop_at := -1.0
var _collapse_dropped := false
var _collapse_sink := 0.0
# Last nonzero hero travel direction (+1 right, -1 left, 0 unknown):
# the collapse latch fires on the edge the hero passes in his
# direction of travel (fix round, 29 Nov 2026).
var _collapse_travel_dir := 0.0
# L038 mid-bar retraction state (D8-15, fix round, 29 Nov 2026).
var _d8_38_retract_bar := false
var _d8_38_triggered := false
var _d8_38_t0 := -1.0
var _d8_38_prev_hero_x := -1.0
var _d8_38_left := 0.0
var _d8_38_w := 0.0
# Door-9 scale fields (29 Nov 2026, DESIGN-SPEC rev. 3 §2/§8).
# A scale node is a non-solid trigger: no collision shape (like
# warp); the runtime polls scale_live_rect() for overlap and owns
# the hero's size state (player.gd). Rates/caps are stored here in
# RUNTIME units (rate px/s in 720-space = spec rate x60; cap px in
# 720-space = spec cap x2) so the player never converts.
var scale_mode := ""
var scale_rate_h := 0.0
var scale_rate_w := 0.0
var scale_rate := 0.0
var scale_cap_h := -1.0
var scale_cap_w := -1.0
var scale_shrink_on_jump := false
var scale_shrink_rate := 0.0
var scale_zone := false
var scale_trigger := ""
var scale_anchor := "centre"
var scale_pocket := Rect2(-1, -1, 0, 0)  # D9-21: the upper pocket
var scale_launch_velocity := 0.0
var scale_launch_x0 := 0.0
var scale_launch_x1 := 0.0
# D9-32 (29 Nov 2026, frame-proven by B att14): a scale record
# latches on its FIRST trigger per attempt -- after the B
# jump-shrink the hero walks right over the right pad with zero
# re-growth (f1574-1603). Re-overlap never re-triggers. Reset on
# respawn (reset_state below).
var scale_used := false
# L043 sliding panel state (D9-10/D9-26, 29 Nov 2026). The panel is
# the solid at its REST rect [356,534,698,186] (normal) /
# [226,534,698,186] (nightmare mirror); the runtime owns the slide
# (no new level-data field -- Door-8 L038-midbar pattern). Cycle
# after every respawn: EXTENDED 4.5 s -> REST 0.95 s -> retract at
# 250 px/s -> RETRACTED until respawn -> 1-frame snap-back.
const D9_43_PANEL_EXTENDED_S := 4.5
const D9_43_PANEL_REST_S := 0.95
const D9_43_PANEL_RETRACT_SPEED := 250.0
var _d9_43_panel := false
var _d9_43_left := 0.0
var _d9_43_w := 0.0
var _d9_43_state := 0  # 0 EXTENDED, 1 REST, 2 RETRACTING, 3 RETRACTED
# Shaft retract (solid only, L036 shaft piece -- D8-9). Driven by the
# runtime via set_retracted() when the W2 warp opens the shaft.
var retracts_with := ""
var _retracted := false
# D7 recheck fix round 1 (M2/R-4/R-5/F-8): the 610 carry+impulse
# model is refuted — the official launches from the rest pad the
# moment the hero boards (standard 1090 launch, no pad velocity
# added) and the column extends while he is airborne; the extended
# column HOLDS until respawn (no retract). The column body LEADS
# the pad during extension (F-8: official column top 214->190
# while the pad moves 262->190, 360-space) — see _draw_spring.
# Door 10 train door (30 Nov 2026, DESIGN-SPEC rev. 3.1 §6 L047).
# A train door is a solid 48x48 door assembly whose position is
# runtime-driven (level_runtime.gd owns the stepping/sink): the
# data rect is its load position only. `_live_rect` is the current
# rect while the runtime drives it (empty = at rest); set_live_rect
# moves the node + follows the collision shape (D9-43 pattern), and
# live_rect() / _draw() read it so draw, collision and drivers agree.
# The same hook drives the L049 dock (visual, translates with the
# door) and the L050 retract section (solid, shrinks from the left).
# `_train_hidden` / `_train_fade` are the pool state: a node with no
# live door yet is hidden (no draw, no collision); after
# train-complete the doors fade out (alpha 1 -> 0) before they go.
var _live_rect := Rect2()
var _train_hidden := false
var _train_fade := 1.0


func set_live_rect(r: Rect2) -> void:
	_live_rect = r
	position = r.get_center()
	if _shape != null and _shape.shape is RectangleShape2D:
		(_shape.shape as RectangleShape2D).size = r.size
		_shape.position = Vector2.ZERO
	queue_redraw()


func set_train_hidden(h: bool) -> void:
	_train_hidden = h
	if _shape != null:
		_shape.disabled = h
	queue_redraw()


func set_collision_disabled(d: bool) -> void:
	# Fix round 1 (L-6): disable the collision shape without
	# touching the draw/live rect. The L050 retract section is an
	# AnimatableBody2D with sync_to_physics, so a sliding section
	# FERRIES a hero standing on it (he rides right onto the
	# adjacent block instead of falling). Disabling the shape at
	# the retract start drops him into the hole while the visual
	# still slides away over 0.27 s. Same pattern as D6 (the
	# stepped door's shape is disabled so the engine does not
	# carry him). reset_state() re-enables the shape and restores
	# the full size on retry.
	if _shape != null:
		_shape.disabled = d


func set_train_fade(f: float) -> void:
	_train_fade = clampf(f, 0.0, 1.0)
	queue_redraw()


func setup(d: Dictionary, color: Color, p_gravity: float) -> void:
	kind = str(d.get("kind", "solid"))
	# D11-RUNG-1: optional `one_way` (bool, solid only) — validated
	# upstream (TTLevelData.validate_level) before any node is built.
	one_way = bool(d.get("one_way", false))
	# Schema v4 float fix (24 Nov 2026): optional "draw": false makes a
	# platform collision-only (no fill). The D01 walk bands use it: the
	# visible slab bottom must be y=482 (the walk line), not 498.
	draw_enabled = bool(d.get("draw", true))
	rect = Rect2(float(d["x"]), float(d["y"]), float(d["w"]), float(d["h"]))
	plat_col = color
	# Door 8 D8-15 (fix round, 29 Nov 2026): the L038 mid bar is the
	# only solid with rest rect [4,436,620,48] (normal) /
	# [656,436,620,48] (nightmare mirror) in the whole game — it is
	# identified by its rest rect, so no new level-data field is
	# needed (levels.json carries only the rest rect).
	_d8_38_retract_bar = kind == "solid" and rect.size == Vector2(620.0, 48.0) \
		and rect.position.y == 436.0 \
		and (rect.position.x == 4.0 or rect.position.x == 656.0)
	_d8_38_left = rect.position.x
	_d8_38_w = rect.size.x
	# Door 9 D9-26 (29 Nov 2026): the L043 sliding panel is the only
	# solid with rest rect [356,534,698,186] (normal) /
	# [226,534,698,186] (nightmare mirror) in the whole game -- it is
	# identified by its rest rect, so no new level-data field is
	# needed (levels.json carries only the rest rect).
	_d9_43_panel = kind == "solid" and rect.size == Vector2(698.0, 186.0) \
		and rect.position.y == 534.0 \
		and (rect.position.x == 356.0 or rect.position.x == 226.0)
	if _d9_43_panel:
		# EXTENDED at load: left edge flush with the left floor
		# piece (normal: left 336, right fixed 1054; mirrored:
		# right 944, left fixed 226).
		if rect.position.x == 356.0:
			_d9_43_left = 336.0
		else:
			_d9_43_left = 226.0
		_d9_43_w = 718.0
		_d9_43_state = 0
	if d.has("shade"):
		# Validated upstream (TTLevelData.validate_level: "#RRGGBB",
		# moving or visual) before any node is built, so this parse
		# is safe.
		shade_col = Color.html(str(d.get("shade", "")))
		has_shade = true
	# Drawing only: platforms are the bottom layer; spikes /
	# pillars / columns (z 10), the door (z 1) and the player
	# render above them. Saw hazards are z 0 and sit BEFORE the
	# platforms in tree order (Door 11 fix round 2, H3), so a
	# seated saw disc draws behind the platform and only its cap
	# shows -- the official look.
	z_index = 0
	# Fix 1b: a shaded moving step rides OVER masses drawn later in
	# tree order (L014: step is platforms[3], the masses are [6]/[7]),
	# so at z 0 the masses paint over it and the shade never reaches
	# the screen — the first render of this fix proved it (0 shade px
	# despite the fill being set). A shaded step is meant to be seen,
	# so it draws at z 1: above the masses, below hazards (z 10) and
	# the player (z 20); the door is also z 1 but is added after all
	# platforms, so it still draws above the step on a tie.
	if has_shade:
		z_index = 1
	gravity = p_gravity
	period = float(d.get("period", 0.0))
	phase = float(d.get("phase", 0.0))
	on_time = float(d.get("on_time", 0.0))
	stand_time = float(d.get("stand_time", 0.0))
	# R-5: optional per-platform sink rate (px/s); validated upstream
	# (TTLevelData.validate_level: 160..800, falling/tilting only).
	sink_rate = float(d.get("sink_rate", 160.0))
	# Door 13 D13: `trigger_above_px` (falling only, L061) +
	# `drop_bar` fields (L064 only). Parsed raw, validated upstream
	# in TTLevelData.validate_level.
	trigger_above_px = float(d.get("trigger_above_px", 0.0))
	if kind == "drop_bar":
		drop_s = float(d.get("drop_s", 0.13))
		retract_s = float(d.get("retract_s", 0.13))
		drop_on_s = float(d.get("on_s", 1.6))
		drop_off_s = float(d.get("off_s", 3.0))
	# Door 15 D15 (02 Dec 2026, fix round): `pillar_retract` (L074
	# segments only) + `frame_ledges` (L075 dashed gaps only).
	# Parsed here, validated upstream in TTLevelData.validate_level.
	# Door 16 D16-10 (02 Dec 2026): piston / gap_filler /
	# elevator fields (L077/L078 only; validated upstream in
	# TTLevelData.validate_level).
	if kind == "piston":
		piston_dir = str(d.get("dir", "down"))
		piston_period_s = float(d.get("period_s", 0.0))
		piston_phase_s = float(d.get("phase_s", 0.0))
		piston_open_s = float(d.get("open_s", 0.0))
		piston_rise_px = float(d.get("rise_px", 0.0))
		piston_drop_px = float(d.get("drop_px", 0.0))
		# Rev. 4.4 (recheck fix round 1): hero-triggered / latch / no-cycle / tint.
		piston_trigger_x = float(d.get("trigger_x", 0.0))
		piston_trigger_delay_s = float(d.get("trigger_delay_s", 0.0))
		piston_latch_open = bool(d.get("latch_open", false))
		piston_cycle = bool(d.get("cycle", true))
		if d.has("tint"):
			piston_tint = Color.html(str(d.get("tint", "#000000")))
			plat_col = piston_tint
	if kind == "gap_filler":
		gap_retract_dx = float(d.get("retract_dx", 0.0))
		gap_retract_speed_px_s = float(d.get("retract_speed_px_s", 0.0))
	if kind == "elevator":
		elev_bottom_top_y = float(d.get("bottom_top_y", 0.0))
		elev_rise_speed_px_s = float(d.get("rise_speed_px_s", 0.0))
		elev_hold_s = float(d.get("hold_s", 0.0))
		elev_park_at_top = bool(d.get("park_at_top", false))
		elev_start_on_board = bool(d.get("start_on_board", false))
		# Rev. 4.4 cycle 1 (R-B6): a board-triggered elevator waits
		# at the bottom until elevator_start() (runtime, on the
		# hero's landing). reset_state() re-arms it on retry.
		if elev_start_on_board:
			_elev_state = "waiting"
	if kind == "thinning":
		# Door 17 D17-6: parse thin_trigger + thin_steps
		# (validated upstream in TTLevelData.validate_level).
		thin_trigger = str(d.get("thin_trigger", ""))
		if d.has("thin_steps"):
			thin_steps = (d["thin_steps"] as Array).duplicate()
		_thin_h = rect.size.y
	if kind == "crate":
		# Door 18 D18-1: parse the push / fall / crumble /
		# timed-slide fields (validated upstream in
		# TTLevelData.validate_level).
		crate_pushable = bool(d.get("pushable", false))
		crate_push_dir = str(d.get("push_dir", ""))
		crate_push_min_x = float(d.get("push_min_x", 0.0))
		crate_push_max_x = float(d.get("push_max_x", 0.0))
		crate_falls = bool(d.get("falls", false))
		crate_fall_g = float(d.get("fall_g", 3110.0))
		crate_fall_rest_y = float(d.get("fall_rest_y", -1.0))
		if d.has("crumble"):
			var cr: Dictionary = d["crumble"]
			crate_has_crumble = true
			crate_crumble_rate = float(cr.get("rate_px_s", 0.0))
		if d.has("timed_slide"):
			var ts: Dictionary = d["timed_slide"]
			crate_has_timed_slide = true
			crate_ts_at = float(ts.get("at_s", 0.0))
			crate_ts_speed = float(ts.get("speed_px_s", 0.0))
			crate_ts_dir = str(ts.get("dir", ""))
			crate_ts_max_x = float(ts.get("max_x", 0.0))
		# Rev. 3.3 D18-13: rise cycle (L087 N1 only). The crate
		# starts HIDDEN inside the band (validated upstream in
		# TTLevelData.validate_level) and is never pushable.
		if d.has("rise_cycle"):
			var rc: Dictionary = d["rise_cycle"]
			crate_has_rise_cycle = true
			crate_rc_rise_at = float(rc.get("rise_at_s", 0.0))
			crate_rc_rise_s = float(rc.get("rise_s", 0.0))
			crate_rc_slide_at = float(rc.get("slide_at_s", 0.0))
			crate_rc_slide_s = float(rc.get("slide_s", 0.0))
			crate_rc_slide_dx = float(rc.get("slide_dx", 0.0))
			crate_rc_sink_at = float(rc.get("sink_at_s", 0.0))
			crate_rc_sink_s = float(rc.get("sink_s", 0.0))
			crate_rc_reappear_at = float(rc.get("reappear_at_s", 0.0))
			crate_rc_reappear_s = float(rc.get("reappear_s", 0.0))
			_crate_rc_hidden = true  # ABSENT at load
		_crate_w = rect.size.x
	if kind == "rise_slab":
		# Door 18 D18-1: parse the stub / expand / sink fields
		# (validated upstream in TTLevelData.validate_level).
		slab_stub_w = float(d.get("stub_w", 38.0))
		if d.has("stub_trigger"):
			slab_stub_trigger_x = float((d["stub_trigger"] as Dictionary).get("x", 0.0))
		if d.has("expand_trigger"):
			slab_expand_feet_y = float((d["expand_trigger"] as Dictionary).get("feet_y", 376.0))
		slab_expand_s = float(d.get("expand_s", 0.6))
		slab_sink_delay_s = float(d.get("sink_delay_s", 1.25))
		slab_sink_rate = float(d.get("sink_rate", 12.0))
		_slab_w = 0.0
		_slab_state = 0  # ABSENT at load
	if kind == "slide_slab":
		# Door 18 D18-1: parse the timer-law fields (validated
		# upstream in TTLevelData.validate_level).
		slide_at_s = float(d.get("at_s", 0.0))
		slide_dx = float(d.get("dx", 0.0))
		slide_out_s = float(d.get("out_s", 0.0))
		slide_hold_s = float(d.get("hold_s", 0.0))
		slide_back_s = float(d.get("back_s", 0.0))
	if kind == "rise_bridge":
		# Door 18 D18-DATA-9: parse the bridge fields (validated
		# upstream in TTLevelData.validate_level). The rest rect
		# is the UP position; down_top_y is the top y when
		# lowered (the pit floor level).
		if d.has("trigger"):
			var trg: Dictionary = d["trigger"]
			bridge_trigger_x = float(trg.get("x", 0.0))
			# Rev. 3.3 D18-15: direction + floor-run gate (defaults
			# keep the old behaviour for any trigger without them).
			bridge_trigger_dir = str(trg.get("dir", "right"))
			bridge_trigger_feet_min_y = float(trg.get("feet_min_y", -1.0))
		bridge_trigger_delay_s = float(d.get("trigger_delay_s", 0.0))
		bridge_rise_s = float(d.get("rise_s", 0.15))
		bridge_down_top_y = float(d.get("down_top_y", 612.0))
		_bridge_state = 0  # DOWN / ABSENT at load
		_bridge_rise_t = 0.0
		_bridge_prev_hero_cx = -1.0
	if kind == "lift":
		# Door 19 D19-1: parse the lift fields (validated upstream
		# in TTLevelData.validate_level). The data rect is the REST
		# rect; top_y is the DESTINATION top (for the downward E
		# lift 2 it is the lowest top). Profiles: accel (v0 +
		# accel, B pistons), const (fixed speed, E lifts), latch
		# (fixed speed, D lifts; lift 5 adds pause_y / pause_s /
		# speed2; lift 6 adds plateaus / burst_gaps + carries_door).
		lift_profile = str(d.get("profile", ""))
		lift_trigger = str(d.get("trigger", ""))
		lift_reset = str(d.get("reset", "on_retry"))
		lift_accel = float(d.get("accel", 0.0))
		lift_v0 = float(d.get("v0", 0.0))
		lift_speed = float(d.get("speed", 0.0))
		lift_speed2 = float(d.get("speed2", 0.0))
		lift_top_y = float(d.get("top_y", rect.position.y))
		lift_pause_y = float(d.get("pause_y", -1.0))
		lift_pause_s = float(d.get("pause_s", 0.0))
		lift_carries_door = bool(d.get("carries_door", false))
		if d.has("trigger_zone"):
			lift_trigger_zone = (d["trigger_zone"] as Array).duplicate()
		if d.has("plateaus"):
			lift_plateaus = (d["plateaus"] as Array).duplicate()
		if d.has("burst_gaps"):
			lift_burst_gaps = (d["burst_gaps"] as Array).duplicate()
		_lift_state = 0  # at rest
		_lift_v = lift_v0
	if kind == "popup":
		# Door 19 D19-1: parse the popup fields (validated upstream
		# in TTLevelData.validate_level). The data rect is the SWEPT
		# rect (risen position); at rest it is parked rise_h lower,
		# hidden inside its block.
		popup_rise_h = float(d.get("rise_h", 0.0))
		popup_rise_v = float(d.get("rise_v", 0.0))
		popup_hold_s = float(d.get("hold_s", 0.0))
		popup_retract_v = float(d.get("retract_v", 0.0))
		if d.has("trigger"):
			popup_trigger_dist = float((d["trigger"] as Dictionary).get("dist_px", 50.0))
		_popup_state = 0  # PARKED at load (hidden inside its block)
		_popup_armed = true
	if kind == "rise_slide":
		# Door 19 D19-1: parse the rise_slide fields (validated
		# upstream in TTLevelData.validate_level). The data rect
		# is the REST rect; it rises rise_h, holds, then slides
		# off in slide_dir and snaps back to rest.
		rise_slide_rise_h = float(d.get("rise_h", 0.0))
		rise_slide_rise_v = float(d.get("rise_v", 0.0))
		rise_slide_hold_s = float(d.get("hold_s", 0.0))
		rise_slide_slide_v = float(d.get("slide_v", 0.0))
		rise_slide_dir = str(d.get("slide_dir", "right"))
		if d.has("trigger"):
			var trs: Dictionary = d["trigger"]
			rise_slide_trigger_x = float(trs.get("x", 0.0))
			rise_slide_trigger_dir = str(trs.get("dir", "left"))
			rise_slide_trigger_feet_max = float(trs.get("feet_max", 0.0))
		# Door 19 rev. 3.5 D19-12: slow-fill fields (the block rests
		# hidden below the walkway and fills up to it before the
		# fast rise).
		if d.has("fill_trigger"):
			var ftrs: Dictionary = d["fill_trigger"]
			rise_slide_fill_trigger_x = float(ftrs.get("x", 0.0))
			rise_slide_fill_trigger_dir = str(ftrs.get("dir", "left"))
			rise_slide_fill_trigger_feet_max = float(ftrs.get("feet_max", 0.0))
		rise_slide_fill_h = float(d.get("fill_h", 0.0))
		rise_slide_fill_v = float(d.get("fill_v", 0.0))
		rise_slide_fill_dwell_s = float(d.get("fill_dwell_s", 0.0))
		_rise_slide_state = 0  # at rest (hidden below the walkway)
	if kind == "pit_fill":
		# Door 19 D19-1: parse the pit_fill fields (validated
		# upstream in TTLevelData.validate_level). The data rect
		# is the REST block (hidden inside the upper mass, top
		# y244 = walkway top, bottom y434 = big-mass bottom);
		# pit_rect is the pit it fills. Rev. 3.9 D19-27: the
		# block is PARKED at rest (visible, solid — it IS the
		# walkway surface over the slot) and descends rigidly.
		if d.has("pit_rect"):
			var pr: Array = d["pit_rect"]
			if pr.size() == 4:
				pit_fill_pit_rect = Rect2(float(pr[0]), float(pr[1]), float(pr[2]), float(pr[3]))
		pit_fill_fill_v = float(d.get("fill_v", 0.0))
		pit_fill_hold_s = float(d.get("hold_s", 0.0))
		pit_fill_sink_v = float(d.get("sink_v", 0.0))
		if d.has("fill_trigger"):
			var ft: Dictionary = d["fill_trigger"]
			pit_fill_fill_delay = float(ft.get("delay_s", 0.0))
			pit_fill_fill_feet_y = float(ft.get("feet_y", 0.0))
		if d.has("retract_trigger"):
			var rt: Dictionary = d["retract_trigger"]
			pit_fill_retract_x = float(rt.get("x", 0.0))
			pit_fill_retract_feet_max = float(rt.get("feet_max", 0.0))
		_pit_fill_state = 0  # PARKED at rest (rev. 3.9 D19-27)
	if kind == "lever_slab":
		# Door 20 D20-1: parse the slab fields (validated upstream
		# in TTLevelData.validate_level). The data rect is the
		# IN-FRAME rest rect [0,0,179,482] (the slab clipped to
		# the room); the node sits at `pivot` and the shape is
		# the full 1484x334 slab (length + tail_px) offset
		# (522, 0) local from the pivot.
		if d.has("pivot"):
			var pv: Array = d["pivot"]
			if pv.size() == 2:
				d20_slab_pivot = Vector2(float(pv[0]), float(pv[1]))
		d20_slab_length = float(d.get("length", 0.0))
		d20_slab_tail = float(d.get("tail_px", 0.0))
		d20_slab_thickness = float(d.get("thickness", 0.0))
		d20_slab_rest_deg = float(d.get("rest_angle_deg", -90.0))
		d20_slab_sweep_deg = float(d.get("sweep_deg", 0.0))
		d20_slab_omega = float(d.get("omega_deg_s", 0.0))
		d20_slab_rest_s = float(d.get("rest_s", 0.0))
		d20_slab_first_rest_s = float(d.get("first_rest_s", 0.0))
		d20_slab_mirrored = d20_slab_pivot.x > 640.0
		_d20_slab_angle = d20_slab_rest_deg
		_d20_slab_state = 0
		_d20_slab_t = 0.0
		_d20_slab_first = true
	if kind == "lever_rotor":
		# Door 20 D20-1: parse the rotor fields (validated
		# upstream). The data rect is the bar rest rect
		# (bar_len x bar_w centred on the pivot); the node sits
		# at the pivot.
		if d.has("pivot"):
			var pv2: Array = d["pivot"]
			if pv2.size() == 2:
				d20_rotor_pivot = Vector2(float(pv2[0]), float(pv2[1]))
		d20_rotor_omega = float(d.get("omega_deg_s", 0.0))
		d20_rotor_bar_len = float(d.get("bar_len", 0.0))
		d20_rotor_bar_w = float(d.get("bar_w", 0.0))
		d20_rotor_disc_r = float(d.get("disc_r", 0.0))
		d20_rotor_delay_s = float(d.get("delay_s", 0.0))
		d20_rotor_ramp_s = float(d.get("ramp_s", 0.0))
		_d20_rotor_angle = 0.0
		_d20_rotor_state = 0
		_d20_rotor_t = 0.0
		_d20_rotor_omega_now = 0.0
	if kind == "lever_square":
		# Door 20 D20-1: parse the square / shelf / ramp fields
		# (validated upstream). Three entries, one per moving
		# part, distinguished by `part`.
		d20_sq_part = str(d.get("part", ""))
		if d20_sq_part == "square":
			if d.has("centre"):
				var ct: Array = d["centre"]
				if ct.size() == 2:
					d20_sq_centre = Vector2(float(ct[0]), float(ct[1]))
			d20_sq_side = float(d.get("side", 0.0))
			if d.has("extrema"):
				d20_sq_extrema = (d["extrema"] as Array).duplicate()
			d20_sq_final_spin = float(d.get("final_spin_deg_s", 0.0))
			d20_sq_delay_s = float(d.get("delay_s", 0.0))
			d20_sq_reset_speed = float(d.get("reset_speed_deg_s", 0.0))
			_d20_sq_angle = 0.0
			_d20_sq_state = 0
			_d20_sq_t = 0.0
			_d20_sq_extremum = 0
		elif d20_sq_part == "shelf":
			d20_sq_shelf_extend_v = float(d.get("extend_v", 0.0))
			d20_sq_shelf_max_left = float(d.get("max_left", 0.0))
			d20_sq_shelf_start_delay_s = float(d.get("start_delay_s", 0.0))
			_d20_sq_shelf_left = rect.position.x
			_d20_sq_shelf_right = rect.position.x + rect.size.x
			_d20_sq_shelf_started = false
			_d20_sq_shelf_t = 0.0
		elif d20_sq_part == "ramp":
			# Door 20 fix round 1 (05 Dec 2026, F-LA2): the ramp is a
			# RIGID bar, visible at rest (horizontal, from -> to),
			# rotating about its pivot (`from`) at rotate_speed to
			# rotate_to_deg -- NOT a telescoping extension. The
			# official is horizontal at rest (centreline y396) and
			# rotates about its left end at ~-20.3 deg/s to -30 deg.
			if d.has("from"):
				var rf: Array = d["from"]
				if rf.size() == 2:
					d20_sq_ramp_from = Vector2(float(rf[0]), float(rf[1]))
			if d.has("to"):
				var rt2: Array = d["to"]
				if rt2.size() == 2:
					d20_sq_ramp_to = Vector2(float(rt2[0]), float(rt2[1]))
			d20_sq_ramp_thickness = float(d.get("thickness", 0.0))
			d20_sq_ramp_trigger_cx = float(d.get("trigger_cx", 0.0))
			d20_sq_ramp_retract_delay_s = float(d.get("retract_delay_s", 0.0))
			d20_sq_ramp_rotate_to = float(d.get("rotate_to_deg", 0.0))
			d20_sq_ramp_rotate_speed = float(d.get("rotate_speed_deg_s", 0.0))
			_d20_sq_ramp_full_len = d20_sq_ramp_from.distance_to(d20_sq_ramp_to)
			_d20_sq_ramp_angle = rad_to_deg(atan2(d20_sq_ramp_to.y - d20_sq_ramp_from.y, d20_sq_ramp_to.x - d20_sq_ramp_from.x))
			_d20_sq_ramp_ext = 1.0 if d20_sq_ramp_to.x >= d20_sq_ramp_from.x else -1.0
			_d20_sq_ramp_len = _d20_sq_ramp_full_len
			_d20_sq_ramp_pos = d20_sq_ramp_from + Vector2(cos(deg_to_rad(_d20_sq_ramp_angle)), sin(deg_to_rad(_d20_sq_ramp_angle))) * (_d20_sq_ramp_full_len * 0.5)
			_d20_sq_ramp_cur = 0.0
			_d20_sq_ramp_state = 0
			_d20_sq_ramp_t = 0.0
	if kind == "lever_bridge":
		# Door 20 D20-1: parse the bridge fields (validated
		# upstream). The data rect is the rest rect (the bar
		# above the frame); the node translates (no rotation).
		d20_br_rest_cx = float(d.get("rest_cx", 0.0))
		d20_br_slide_target_cx = float(d.get("slide_target_cx", 0.0))
		d20_br_slide_v = float(d.get("slide_v", 0.0))
		d20_br_pause_s = float(d.get("pause_s", 0.0))
		d20_br_drop_px = float(d.get("drop_px", 0.0))
		d20_br_drop_s = float(d.get("drop_s", 0.0))
		d20_br_hold_s = float(d.get("hold_s", 0.0))
		d20_br_hold_min_s = float(d.get("hold_min_s", 0.0))
		d20_br_hero_bottom_min_s = float(d.get("hero_bottom_min_s", 0.0))
		d20_br_retract_s = float(d.get("retract_s", 0.0))
		if d.has("trigger"):
			var trg2: Dictionary = d["trigger"]
			d20_br_trigger_x = float(trg2.get("x", 0.0))
			d20_br_trigger_dir = str(trg2.get("dir", "left"))
			d20_br_trigger_tol = float(trg2.get("tol_px", 0.0))
		_d20_br_state = 0
		_d20_br_t = 0.0
		_d20_br_drop_end_t = 0.0
		_d20_br_hero_bottom_t = 0.0
		_d20_br_prev_hero_cx = -1.0
	if kind == "lever_swing":
		# Door 20 D20-1: parse the swing fields (validated
		# upstream). One entry per bar (bar_index 0..5) plus one
		# hubs-only entry (bar_index -1, no collision). The
		# bars rest stacked at rest_stack_rect; the node sits at
		# the stack centre.
		d20_sw_bar_index = int(d.get("bar_index", 0))
		d20_sw_bar_count = int(d.get("bar_count", 0))
		if d.has("hubs"):
			d20_sw_hubs = (d["hubs"] as Array).duplicate()
		d20_sw_bar_len = float(d.get("bar_len", 0.0))
		d20_sw_bar_w = float(d.get("bar_w", 0.0))
		d20_sw_disc_r = float(d.get("disc_r", 0.0))
		d20_sw_tilt_max = float(d.get("tilt_max_deg", 0.0))
		d20_sw_track_max = float(d.get("track_speed_max", 0.0))
		d20_sw_delay_s = float(d.get("delay_s", 0.0))
		d20_sw_hubs_only = bool(d.get("hubs_only", false))
		_d20_sw_state = 0
		_d20_sw_t = 0.0
		_d20_sw_tilt = 0.0
		_d20_sw_pos = Vector2(float(d.get("x", 0.0)) + float(d.get("w", 0.0)) * 0.5, float(d.get("y", 0.0)) + float(d.get("h", 0.0)) * 0.5)
		if d20_sw_hubs_only and d20_sw_hubs.size() > 1:
			var h1: Array = d20_sw_hubs[1]
			_d20_sw_hub_pos = Vector2(float(h1[0]), float(h1[1]))

		# Door 21 D21 (06 Dec 2026): Soko parse. Speeds are data-driven
	# with frozen defaults (the nightmare transform sets the NM
	# values on the platform dicts before the nodes are built).
	if kind == "soko_disc":
		_d21_disc_speed = float(d.get("speed", 120.0))
		# Corridor discs roll toward each other at load; the pocket
		# disc is static. Identified by rest x (normal / mirrored).
		if rect.position.x == 100.0 or rect.position.x == 1132.0:
			_d21_disc_dir = 1 if rect.position.x == 100.0 else -1
			_d21_disc_rolling = true
		elif rect.position.x == 804.0 or rect.position.x == 428.0:
			_d21_disc_dir = -1 if rect.position.x == 804.0 else 1
			_d21_disc_rolling = true
		else:
			_d21_disc_dir = 0  # pocket disc [492, 576, 48, 48]
			_d21_disc_rolling = false
		_d21_disc_pos = rect.position + rect.size * 0.5
	if kind == "soko_sweep":
		_d21_sweep_speed1 = float(d.get("rise_speed_px_s", 30.0))
		_d21_sweep_speed2 = float(d.get("rise_speed2_px_s", 90.0))
		_d21_sweep_restart_delay = float(d.get("restart_delay_s", 2.2))  # fix round 1 cycle 2, F-L3: was 5.6 (refuted, rev. 5.2); all 8 live sweeps carry 2.2 in data
		_d21_sweep_transition_hub = float(d.get("transition_hub_y", 500.0))
		_d21_sweep_rest_hub = rect.position + rect.size * 0.5
		_d21_sweep_hub = _d21_sweep_rest_hub
	if kind == "soko_lift":
		_d21_lift_rise_speed = float(d.get("rise_speed_px_s", 160.0))
		_d21_lift_rise_delay = float(d.get("rise_delay_s", 0.5))
		_d21_lift_push_speed = float(d.get("push_burst_speed_px_s", 150.0))
		_d21_lift_push_pause = float(d.get("push_pause_s", 0.2))
		_d21_lift_rest_top_y = rect.position.y
		_d21_lift_pos = rect.position + rect.size * 0.5
		_d21_lift_push_start_x = _d21_lift_pos.x
	if kind == "reveal_panel":
		_d21_panel_speed = float(d.get("reveal_speed_px_s", 600.0))
	if kind == "key_cover":
		kc_role = str(d.get("role", "cover"))
		kc_slide = str(d.get("slide", "left"))
		kc_travel_s = float(d.get("travel_s", 0.13))
		kc_trigger = d.get("trigger", {})

# Door 18 D18-DATA-7: optional `sink_stop_y` (falling only,
	# the L086 P2 stops at top y376). Parsed here, validated
	# upstream in TTLevelData.validate_level.
	sink_stop_y = float(d.get("sink_stop_y", -1.0))
	# Door 18 D18-1: reset the shared statics at BUILD time, so
	# a level always starts clean (the statics persist across
	# level loads -- a player completing L088 without dying would
	# otherwise hand L089's slabs a stale sink arm, and L089's
	# completion would hand the next L088 attempt a stale crumble
	# clock). The D14-RUNTIME-2 precedent.
	if kind == "crate" or kind == "rise_slab":
		_d18_crumble_at = -1.0
		_d18_sink_armed_at = -1.0
	if kind == "pillar_retract" and d.has("pillar_retract"):
		var pr: Dictionary = d["pillar_retract"]
		retract_trigger_x = float(pr.get("trigger_x", 0.0))
		retract_dir = str(pr.get("dir", "<="))
		retract_feet_max = float(pr.get("feet_max", -1.0))
		retract_feet_y = float(pr.get("feet_y", -1.0))
		if pr.has("feet_span"):
			var fs: Array = pr["feet_span"]
			if fs.size() == 2:
				retract_feet_span = Vector2(float(fs[0]), float(fs[1]))
		retract_duration_s = float(pr.get("duration_s", 0.47))
		retract_wave_master = bool(pr.get("wave_master", false))
	if kind == "dashed":
		_frame_ledges = bool(d.get("frame_ledges", false))
		# Door 29: group-activated dashed (L145).
		sharp_group = str(d.get("sharp_group", ""))
		if sharp_group != "":
			sharp_blue = Color(str(d.get("sharp_dash_colour", "#325376")))
			sharp_solid = sharp_group == "bottom"
			solid_now = sharp_solid
		# Door 30: escape proximity dashed (cycle-less).
		escape_prox = d.has("escape_prox_feet")
		if escape_prox:
			escape_blue = Color(str(d.get("escape_dash_colour", "#3B4F78")))
			escape_solid = false
			solid_now = false
			one_way = true
	if d.has("sharp_trigger_cx"):
		sharp_segment = true
	# Door 13 D13: nub318 episodic solid -- exact rect, either
	# mode (normal [636,52,24,16] / nightmare mirror [620,52,24,16]).
	_d13_nub318 = kind == "solid" and (rect == Rect2(636, 52, 24, 16) \
		or rect == Rect2(620, 52, 24, 16))
	if _d13_nub318:
		_d13_nub_x = rect.position.x
	# Door 13 fix1: notch2 episodic solid -- exact rect, either
	# mode (normal [1104,52,46,48] / nightmare mirror
	# [130,52,46,48]). The L061 ceiling notch P6 only; no other
	# level's notch carries this behaviour.
	_d13_notch2 = kind == "solid" and (rect == Rect2(1104, 52, 46, 48) \
		or rect == Rect2(130, 52, 46, 48))
	if _d13_notch2:
		_d13_notch2_x = rect.position.x
	move_offset = Vector2(float(d.get("dx", 0.0)), float(d.get("dy", 0.0)))
	# Schema v5 animator fields. `dx` doubles as the slide offset for
	# visual+anim == "slide" (move_offset is the same value); collapsing
	# reads trigger_x / sweep_speed from the same dict.
	anim = str(d.get("anim", ""))
	trigger_x = float(d.get("trigger_x", 0.0))
	has_trigger = d.has("trigger_x")
	# D7-D1: one-way motion fields (moving only, optional; absent =
	# sine). Parsed here for the runtime; validated upstream.
	move_mode = str(d.get("move_mode", ""))
	rest_a = float(d.get("rest_a", 0.0))
	travel = float(d.get("travel", 0.0))
	rest_b = float(d.get("rest_b", 0.0))
	return_dur = float(d.get("return", 0.0))
	# R-4/R-5/R-6/R-1 (Door-6 recheck-fix pass 1): one-way options,
	# parsed here, validated upstream in TTLevelData.validate_level.
	move_profile = str(d.get("move_profile", "linear"))
	steps = int(d.get("steps", 0))
	return_mode = str(d.get("return_mode", "slide"))
	pillar_to = float(d.get("pillar_to", 0.0))
	shed = bool(d.get("shed", false))
	# D7-D2 (Door-6 recheck-fix pass 2): conveyor / one-way timing /
	# slide-clock / dashed-startup fields. Parsed here, validated
	# upstream in TTLevelData.validate_level.
	if move_mode == "conveyor":
		conveyor_speed = float(d.get("conveyor_speed", 0.0))
		conveyor_lo = float(d.get("conveyor_lo", 0.0))
		conveyor_hi = float(d.get("conveyor_hi", 0.0))
		conveyor_dir = float(d.get("conveyor_dir", -1.0))
		conveyor_reverse_cx = float(d.get("conveyor_reverse_cx", 0.0))
		conveyor_start_delay = float(d.get("conveyor_start_delay", 0.0))
		conveyor_dir_shared = conveyor_dir
	start_delay = float(d.get("start_delay", 0.0))
	first_rest_a = float(d.get("first_rest_a", 0.0))
	first_period = float(d.get("first_period", 0.0))
	return_sink = float(d.get("return_sink", 0.0))
	return_sink_end = float(d.get("return_sink_end", -0.1))
	# D7-D2 FIX (recheck-fix pass 3): hero-triggered rise (oneway
	# only, parsed here, validated upstream in
	# TTLevelData.validate_level).
	rise_on_board = bool(d.get("rise_on_board", false))
	rise_delay = float(d.get("rise_delay", 0.0))
	rise_mode = str(d.get("rise_mode", ""))
	# D14: sink_on_board (moving oneway only, parsed here,
	# validated upstream in TTLevelData.validate_level).
	# `sink_rate` is parsed above (shared member, default 160.0);
	# D14 ships 150.0.
	sink_on_board = bool(d.get("sink_on_board", false))
	sink_max = float(d.get("sink_max", 0.0))
	sink_group = str(d.get("sink_group", ""))
	# D14 fix round (cycle 1): carry snap (D14 lifts only).
	carry_snap = bool(d.get("carry_snap", false))
	# D14: the E left lift (L070) is the only rise_on_board
	# platform whose boarding resets the staircase arming timer
	# -- identified by its rest rect, normal / nightmare mirror.
	# (Rest top y560, rev. 3.3 — was y546 before the fix round.)
	_d14_e_lift = rise_on_board and (rect == Rect2(142, 560, 140, 42) \
		or rect == Rect2(998, 560, 140, 42))
	# D14-RUNTIME-2: reset the shared statics at BUILD time, so a
	# level always starts clean (the statics persist across level
	# loads -- a player completing L066 without dying would
	# otherwise hand L067's platR2 a stale rise_wait_accum and
	# desync its stretch phase). Resetting to the initial value
	# (0.0 / -1.0) is correct for every level that carries one.
	if rise_on_board and rise_mode == "stretch":
		rise_wait_accum = 0.0
	if sink_group != "":
		d14_stair_arm_at = -1.0
	slide_solid = bool(d.get("slide_solid", false))
	slide_period = float(d.get("slide_period", 0.0))
	slide_phase = float(d.get("slide_phase", 0.0))
	slide_hold = float(d.get("slide_hold", 0.0))
	slide_anchor = bool(d.get("slide_anchor", false))
	# D-28-6: the clock slide starts at its rest rect (full width).
	_slide_w = rect.size.x
	_slide_left = rect.position.x
	startup_on1 = float(d.get("startup_on1", -1.0))
	startup_on2 = float(d.get("startup_on2", -1.0))
	cycle0_on1 = float(d.get("cycle0_on1", -1.0))
	cycle0_on2 = float(d.get("cycle0_on2", -1.0))
	startup_end = float(d.get("startup_end", -1.0))
	first_on_bonus = float(d.get("first_on_bonus", 0.0))
	# Door 25 D25: dashed first-cycle fields (L125 square) + wall
	# teeth (L124 walls). Validated upstream in TTLevelData.
	d25_first_on_time = float(d.get("first_on_time", 0.0))
	d25_reset_on_respawn = bool(d.get("reset_on_respawn", false))
	_d25_dashed_first_cycle = true
	if d.has("teeth_edge"):
		teeth_edge = str(d.get("teeth_edge", ""))
	d25_teeth_pitch = float(d.get("teeth_pitch", 0.0))
	d25_teeth_depth = float(d.get("teeth_depth", 0.0))
	off_invisible = bool(d.get("off_invisible", false))
	anim_profile = str(d.get("anim_profile", "linear"))
	has_serrated = bool(d.get("serrated", false))
	has_serrated_top = bool(d.get("serrated_top", false))
	# Door 21 recheck fix round 1 (06 Dec 2026): L104 spiral glyphs
	# (spiral=True on `visual` rects) and L101 staircase combs
	# (comb="right"/"left" + comb_amp on `visual` rects).
	has_spiral = bool(d.get("spiral", false))
	comb_side = str(d.get("comb", ""))
	comb_amp = float(d.get("comb_amp", 24.0))
	# Recheck fix round 2 (V-1): L105 left room notch.
	has_lift_notch = bool(d.get("lift_notch", false))
	# Recheck fix round 3 (R2-A4): L105 top room notch.
	has_top_notch = bool(d.get("top_notch", false))
	# R2-5 (Door-9 recheck fix 2): validated upstream
	# (TTLevelData.validate_level: list of [x, y, w, h] level-coord
	# rects, solid only) before any node is built, so this parse
	# is safe.
	if d.has("draw_hanging"):
		draw_hanging = d.get("draw_hanging", [])
	# Door 26 recheck fix round 1 (F8/F5, D26-14): validated
	# upstream before any node is built, so this parse is safe.
	if d.has("draw_poly"):
		draw_poly = d.get("draw_poly", [])
	# Door 26 recheck fix round 1 (S1, D26-13): validated upstream
	# before any node is built, so this parse is safe.
	if d.has("pillar_motion"):
		pillar_motion = d.get("pillar_motion", {})
	anim_rate = float(d.get("anim_rate", 0.0))
	anim_extent = float(d.get("anim_extent", 236.0))
	anim_dx = float(d.get("dx", 0.0))
	sweep_speed = float(d.get("sweep_speed", 0.0))
	sweep_dir = float(d.get("sweep_dir", 1.0))
	# Door 7 spring fields (parsed here, validated upstream in
	# TTLevelData.validate_level). `sweep_dir` above doubles as the
	# rack direction for hanging springs (nightmare sets -1, so the
	# shared rack slides left instead of right — same mirror flag as
	# collapsing / visual+anim).
	# Door 16 D16-10/D16-11 (02 Dec 2026): the gap filler
	# snaps back (position = start_pos above); the sweeper
	# re-parks (hidden, inactive); the piston cycle restarts via
	# elapsed = 0 above; the elevator snaps to the bottom via
	# start_pos (its start_pos IS the bottom).
	_gap_retracting = false
	gap_retracted = false
	# Rev. 4.4 cycle 1 (R-B6): a board-triggered elevator starts
	# "waiting" at build (it waits at the bottom for the hero
	# to board again); a timer elevator starts "rising". The
	# RETRY re-arm is in reset_state() (D16-16), not here --
	# setup() runs once at build.
	_elev_state = "waiting" if elev_start_on_board else "rising"
	_elev_started = false
	_elev_hold_t = 0.0
	_sweeper_parked = kind == "warp" and warp_subtype == "sweeper"
	_sweeper_sweeping = false
	_sweeper_snap = false
	# Door 16 D16-11 (02 Dec 2026, fix): reset_state() never
	# re-parked the sweeper, so after a death the SPB stayed
	# un-parked (_warp_used set) and warp_sweeper_start() no-op'd
	# on the retry. Re-park it here (and clear _warp_used so the
	# warp is active again).
	if kind == "warp" and warp_subtype == "sweeper":
		_warp_used = false
	if _sweeper_parked:
		visible = false
	piston_open = false
	# Rev. 4.4: clear the trigger / latch state (S3/S3a/S1/S2) on retry.
	_piston_triggered = false
	_piston_trigger_at = -1.0
	_piston_trigger_done = false
	piston_frozen = false
	if kind == "spring":
		spring_subtype = str(d.get("subtype", ""))
		spring_launch_velocity = float(d.get("launch_velocity", SPRING_STD_LAUNCH))
		spring_extension = float(d.get("extension", 0.0))
		spring_stem_x = float(d.get("stem_x", 0.0))
		spring_stem_w = float(d.get("stem_w", 0.0))
		spring_stem_bottom = float(d.get("stem_bottom", 0.0))
		spring_hidden = bool(d.get("hidden", false))
		spring_trigger_x = float(d.get("trigger_x", 0.0))
		spring_column_x = float(d.get("column_x", 0.0))
		spring_column_w = float(d.get("column_w", 0.0))
		spring_column_top = float(d.get("column_top", 0.0))
		spring_rest_x = float(d.get("rest_x", 0.0))
		spring_far_x = float(d.get("far_x", 0.0))
		spring_speed_right = float(d.get("speed_right", 0.0))
		spring_speed_left = float(d.get("speed_left", 0.0))
		spring_dock_x = float(d.get("dock_x", 0.0))
		spring_appear_x = float(d.get("appear_x", 0.0))
		spring_glide_speed = float(d.get("glide_speed", 0.0))
		spring_left_x = float(d.get("left_x", 0.0))
		spring_slide_speed = float(d.get("slide_speed", 0.0))
		spring_block_x = float(d.get("block_x", 0.0))
		spring_block_w = float(d.get("block_w", 0.0))
		spring_block_bottom = float(d.get("block_bottom", 0.0))
		spring_rack_step = float(d.get("rack_step", 0.0))
		spring_rack_speed = float(d.get("rack_speed", 0.0))
		if str(d.get("rack", "")) == "shared":
			rack_target_shared = 0.0
			rack_offset_shared = 0.0
			rack_ever_contacted = false
			rack_return_pending = false
			rack_return_at = -1.0
			rack_offset_frame = -1
		# Hidden at spawn: the data's `hidden` (B gap-1 spring), the
		# piston (§8: hidden until trigger_x — the data carries
		# trigger_x but no hidden flag), and the glider (§8: hidden
		# until the ferry reaches far_x).
		_spring_hidden_now = spring_hidden or spring_subtype == "piston" \
			or spring_subtype == "glider"
		_spring_appeared = not _spring_hidden_now
	# Door 23 D23 (10 Dec 2026): spring_pad (T bar + stem +
	# pad colour) and dash_row (dash segments + dash colour).
	# Parsed raw, validated upstream in TTLevelData.validate_level.
	if kind == "spring_pad":
		var _st: Array = d.get("stem", [])
		if _st.size() == 4:
			_d23_stem = Rect2(float(_st[0]), float(_st[1]), float(_st[2]), float(_st[3]))
		if d.has("colour"):
			_d23_pad_col = Color.html(str(d.get("colour", "#3E6162")))
	if kind == "dash_row":
		_d23_dash_segs = (d.get("segments", []) as Array).duplicate()
		_d23_dash_w = float(d.get("dash_w", 10.0))
		_d23_dash_gap = float(d.get("dash_gap", 9.0))
		if d.has("dash_colour"):
			_d23_dash_col = Color.html(str(d.get("dash_colour", "#214F67")))
		# Door 24 recheck fix round 3 (SK4-1): a rebuilt node starts
		# at full fade; the runtime sets the live value per frame.
		d24_fade = 1.0
	_anim_bottom = rect.position.y + 1.0  # stems: 1 px drawn at spawn (483)
	# Door 8 warp fields (parsed here, validated upstream in
	# TTLevelData.validate_level). `appears_when` is shared with solid
	# (L039 lower block); `collapse_on_pass` is solid only (L039).
	if kind == "warp":
		warp_subtype = str(d.get("subtype", ""))
		# The dropper's exit is unmeasured (null in the data).
		# float(null) is a runtime error in Godot 4.3 (proven by
		# the load probe 29 Nov 2026), so read exits null-aware;
		# the dropper never teleports, (0, 0) is harmless.
		var _ex: Variant = d.get("exit_x", 0.0)
		var _ey: Variant = d.get("exit_y", 0.0)
		warp_exit = Vector2(float(_ex) if _ex != null else 0.0,
				float(_ey) if _ey != null else 0.0)
		warp_has_far_exit = d.get("exit_x_far") != null
		if warp_has_far_exit:
			var _fx: Variant = d.get("exit_x_far", 0.0)
			var _fy: Variant = d.get("exit_y_far", 0.0)
			warp_exit_far = Vector2(float(_fx) if _fx != null else 0.0,
					float(_fy) if _fy != null else 0.0)
		warp_opens_shaft = bool(d.get("opens_shaft", false))
		warp_slide_from = float(d.get("slide_from", 0.0))
		warp_slide_to = float(d.get("slide_to", 0.0))
		warp_slide_speed = float(d.get("slide_speed", 0.0))
		warp_slide_dir = -1.0 if str(d.get("slide_dir", "right")) == "left" else 1.0
		warp_slide_trigger = str(d.get("slide_trigger", ""))
		warp_drop_speed = float(d.get("drop_speed", 0.0))
		warp_drop_trigger = str(d.get("drop_trigger", ""))
		warp_step = float(d.get("step", 0.0))
		warp_slots = (d.get("slots", []) as Array).duplicate()
		warp_exit_offset_x = float(d.get("exit_offset_x", 0.0))
		# Door 16 D16-11/D16-12 (02 Dec 2026): the SPB sweeper's
		# path + speed; the SPT static warp's null exits (no
		# numeric exit was ever observed; none is invented).
		if warp_subtype == "sweeper":
			var _sp: Variant = d.get("path", {})
			if typeof(_sp) == TYPE_DICTIONARY:
				sweeper_x_from = float((_sp as Dictionary).get("x_from", 0.0))
				sweeper_x_to = float((_sp as Dictionary).get("x_to", 0.0))
			sweeper_speed_px_s = float(d.get("speed_px_s", 0.0))
			_sweeper_parked = true
		if warp_subtype == "static" and d.get("exit_x") == null and d.get("exit_y") == null:
			_warp_null_exit = true
		warp_exit_y = float(_ey) if _ey != null else 0.0
		warp_advance_trigger = str(d.get("advance_trigger", ""))
	appear_when = str(d.get("appears_when", ""))
	appear_delay = float(d.get("appear_delay", -1.0))
	# Door 9 scale fields (parsed here, validated upstream in
	# TTLevelData.validate_level). Spec units are 360-space
	# px/frame @30 fps; converted here to runtime units (rate
	# x60 = px/s in 720-space; cap x2 = px in 720-space).
	if kind == "scale":
		scale_mode = str(d.get("mode", ""))
		scale_rate_h = float(d.get("rate_h", 0.0)) * 60.0
		scale_rate_w = float(d.get("rate_w", 0.0)) * 60.0
		scale_rate = float(d.get("rate", 0.0)) * 60.0
		scale_cap_h = float(d["cap_h"]) * 2.0 if d.get("cap_h") != null else -1.0
		scale_cap_w = float(d["cap_w"]) * 2.0 if d.get("cap_w") != null else -1.0
		scale_shrink_on_jump = bool(d.get("shrink_on_jump", false))
		var _sr: Variant = d.get("shrink_rate_h", d.get("shrink_rate_w", 26.0))
		scale_shrink_rate = float(_sr) * 60.0
		scale_zone = bool(d.get("zone", false))
		scale_trigger = str(d.get("trigger", ""))
		scale_anchor = str(d.get("anchor", "centre"))
		# D9-21: the upper pocket rect (720-space) -- the
		# jump-triggered zone fires when the hero jumps with his
		# centre inside it (the transcribed zone rect itself can
		# never overlap the airborne hero).
		var _pk: Variant = d.get("pocket", null)
		if typeof(_pk) == TYPE_ARRAY and (_pk as Array).size() == 4:
			scale_pocket = Rect2(float(_pk[0]), float(_pk[1]), float(_pk[2]), float(_pk[3]))
		scale_launch_velocity = float(d.get("launch_velocity", 0.0))
		var _lx: Variant = d.get("launch_x", null)
		if typeof(_lx) == TYPE_ARRAY and (_lx as Array).size() == 2:
			scale_launch_x0 = float(_lx[0])
			scale_launch_x1 = float(_lx[1])
	# Door 12 D12 (01 Dec 2026): proximity_slide (Stage E) +
	# tab (Stage B squares, draw-only). Parsed here, validated
	# upstream in TTLevelData.validate_level.
	if kind == "proximity_slide":
		prox_dx = float(d.get("dx", 0.0))
		prox_dy = float(d.get("dy", 0.0))
		prox_travel_s = float(d.get("travel_s", 0.3))
		prox_return_s = float(d.get("return_s", 0.07))
		prox_latch = bool(d.get("latch", false))
		prox_arm = str(d.get("arm", ""))
		prox_reentry = str(d.get("reentry", ""))
		prox_collision = str(d.get("collision", ""))
		var _tr: Variant = d.get("trigger", {})
		if typeof(_tr) == TYPE_DICTIONARY:
			prox_trigger_kind = str((_tr as Dictionary).get("kind", ""))
			prox_trigger_x = float((_tr as Dictionary).get("x", 0.0))
			if (_tr as Dictionary).has("feet_y"):
				prox_trigger_feet_y = float((_tr as Dictionary)["feet_y"])
	var _tb: Variant = d.get("tab", null)
	if typeof(_tb) == TYPE_DICTIONARY:
		var _tf: Variant = (_tb as Dictionary).get("full", null)
		if typeof(_tf) == TYPE_ARRAY and (_tf as Array).size() == 4:
			_tab_full = Rect2(float(_tf[0]), float(_tf[1]), float(_tf[2]), float(_tf[3]))
			has_tab = true
		# Fix round 1 (F2): the `half` rect is the mid tab's
		# 4.3 s state (official f1252: full->half), no longer
		# unmodelled. Parsed raw, validated upstream.
		var _th: Variant = (_tb as Dictionary).get("half", null)
		if typeof(_th) == TYPE_ARRAY and (_th as Array).size() == 4:
			_tab_half = Rect2(float(_th[0]), float(_th[1]), float(_th[2]), float(_th[3]))
	collapse_on_pass = bool(d.get("collapse_on_pass", false))
	retracts_with = str(d.get("retracts_with", ""))
	_appear_hidden = appear_when != ""
	_warp_slot = 0
	position = rect.get_center()
	start_pos = position
	# Door 16 D16-10 (02 Dec 2026): the elevator's data rect is
	# its TOP position (top y230); it starts at the BOTTOM (top y
	# = bottom_top_y, 496) and rises from there. Override start_pos
	# so reset_state() also snaps it to the bottom.
	if kind == "elevator":
		position = Vector2(rect.get_center().x, elev_bottom_top_y + rect.size.y * 0.5)
		start_pos = position
	# Door 16 D16-11 (02 Dec 2026): the SPB sweeper is PARKED
	# (hidden) at load; the runtime starts it at x_from when the
	# super-launch fires. Hidden like an appears_when node.
	if kind == "warp" and warp_subtype == "sweeper":
		visible = false
	# Schema v4: `visual` has no collision shape at all (drawn mass only).
	# D7-D2 exception: visual+slide with `slide_solid` (L028 bridge)
	# DOES get a shape — it follows _anim_off in _slide_clock_step so
	# the hero can stand on the extended bridge.
	# Door 8: `warp` has no collision shape either (a teleport pad is
	# entered by overlap, not by standing on it) -- but unlike visual
	# it is NOT skipped in _physics_process (it owns its motion).
	# Door 9: `scale` has no collision shape either (a trigger pad /
	# zone is entered by overlap, not by standing on it).
	# Door 20 D20-1 (05 Dec 2026): `lever_slab` has no collision
	# shape either -- the hero runs UNDER it (his head-top
	# enters the slab's visual rect on the win run, per the
	# official track), so a solid slab would block him before
	# the door. The slab is a crush-only hazard: the crush is
	# enforced by _d20_crush_step in level_runtime.gd (head-
	# centre in the long arm), which reads the slab's live
	# angle + pivot and needs no shape.
	# FIX-ROUND-4 CYCLE 1 (scratch): a non-hubs lever_swing bar gets
	# NO shape on the AnimatableBody2D itself (its motion would be
	# reported as platform velocity and carry the hero, VB-1).
	# Its collision lives on a StaticBody2D child instead (below).
	# Door 22 (09 Dec 2026): `bomb_bar` has no collision shape
	# either -- the hero runs UNDER it (his head-top never
	# reaches the bar: feet 484, jump rise 57, head max 388
	# vs bar bottom 370), and the bombs that hit it are
	# runtime-managed, not physics bodies. The ceiling
	# crumble_bar (carrying `ceiling_bar`) is visual only,
	# no collision, per DESIGN-SPEC section 2.5; the gapped
	# crumble bars keep their shapes (the hero stands on them).
	# Door 23 (10 Dec 2026): `spring_pad` has no collision shape
	# either -- it is a launch TRIGGER, not a standable surface
	# (the hero falls THROUGH the bar before the kick,
	# DESIGN-SPEC section 4; the runtime fires the launch when
	# his feet cross the bar-top plane). `proximity_gate` has no
	# shape either -- it is not solid (solid_while_present is
	# unproven, DESIGN-SPEC section 6.4). `dash_row` KEEPS its
	# one-way bounding-box shape (the D23-3 fallback: a
	# continuous thin platform with the dashes drawn on top).
	if (kind == "visual" and not slide_solid) or kind == "warp" or kind == "scale" or kind == "lever_slab" or kind == "lever_swing" or kind == "reveal_panel" or kind == "climb_shaft" or kind == "soko_sweep" or kind == "bomb_bar" or (kind == "crumble_bar" and d.has("ceiling_bar")) or kind == "spring_pad" or kind == "proximity_gate" or (kind == "key_cover" and kc_role == "cover"):
		_shape = null
	else:
		_shape = CollisionShape2D.new()
		# D21-DATA-20 (reverted): a circle shape pushes the
		# hero down-right off the pair (the circle normal
		# opposes his leftward boarding); the 48x48 rect is
		# restored. Boarding is by a tight jump from the
		# pair's edge (driver phase 2, board +8 px, tol 4).
		var rs := RectangleShape2D.new()
		rs.size = rect.size
		_shape.shape = rs
		# D11-RUNG-1: a one-way platform lets the hero jump up
		# through it from below and land on it from above.
		if one_way:
			_shape.one_way_collision = true
		add_child(_shape)
		collision_layer = 1
		collision_mask = 0
	if kind == "lever_swing" and not d20_sw_hubs_only:
		# Non-carrying swing bar: the StaticBody2D child carries
		# the exact baseline collision rect (276x24, the data rect
		# size the Animatable shape used) and follows the parent's
		# position/rotation through the scene tree, so draw, live
		# rect and the motion law are unchanged. A StaticBody2D
		# reports no platform velocity (constant_linear_velocity
		# stays 0), so the hero is not ferried; lift on the climb
		# comes only from penetration push + his own run.
		_d20_sw_static = StaticBody2D.new()
		_d20_sw_static.collision_layer = 1
		_d20_sw_static.collision_mask = 0
		var _sw_shape := CollisionShape2D.new()
		var _sw_rs := RectangleShape2D.new()
		_sw_rs.size = rect.size
		_sw_shape.shape = _sw_rs
		_d20_sw_static.add_child(_sw_shape)
		add_child(_d20_sw_static)
	# D7-D2 FIX (pass 3): hero-trigger state starts untriggered. The
	# stretch platform also resets the shared wait accumulator (the
	# slide anchor reads it — C is set up before the slide, idx 5 < 6,
	# and a rebuild re-runs setup, so the accumulator never carries
	# a stale wait across levels).
	_rise_triggered = false
	_rise_pending_at = -1.0
	_rise_trigger_wall = 0.0
	_prev_p = -1.0
	# Door 7 glider: the data `x` is the DOCKED rect; the node starts
	# at appear_x (hidden) and glides to the dock. Override the rest
	# position here so start_pos / reset_state() use appear_x. A
	# hidden spring starts with its collision shape disabled.
	if kind == "spring" and spring_subtype == "glider":
		position.x = spring_appear_x + rect.size.x * 0.5
		start_pos = position
	if kind == "spring" and _spring_hidden_now and _shape != null:
		_shape.disabled = true
	# Door 8: an appears_when platform starts hidden (shape disabled
	# + invisible) until the runtime fires appear_now() (L039 lower
	# block; warps have no shape, so only the draw is hidden for them).
	if _appear_hidden and _shape != null:
		_shape.disabled = true
	if kind == "key_cover" and kc_role == "pendant" and _shape != null:
		_shape.disabled = true
	if rise_on_board and rise_mode == "stretch":
		rise_wait_accum = 0.0
	# Door 9 D9-26: the sliding panel starts EXTENDED at load (the
	# shape is built at the REST rect above -- apply the extended
	# span now so draw and collision agree from frame 0).
	if _d9_43_panel:
		_apply_d9_43_shape()
	# Door 13 D13: the drop_bar starts RETRACTED at load (its
	# cycle state 0, OFF) -- the shape is built at the data rect
	# above, so move it one full height up now and disable it, so
	# draw and collision agree from frame 0 (no 1-frame extended
	# flash; the official's first ON episode starts ~87 fr after
	# stage start).
	if kind == "drop_bar":
		_drop_state = 0
		_drop_phase = 0.0
		_drop_f = 0.0
		position.y = start_pos.y - rect.size.y
		_retracted = true
		if _shape != null:
			_shape.disabled = true
	# Door 15 D15: frame ledges -- two extra always-enabled one-way
	# shapes per gap: top ledge [gap_x, gap_y, gap_w, 2] (stand feet
	# = bar top) and tray [gap_x, gap_y+gap_h+2, gap_w, 2] (stand
	# feet = gap bottom + 2). Relative to the node centre (the gap
	# centre): top at y 1 - h/2, tray at y h/2 + 3. One-way, so the
	# hero jumps UP THROUGH them from below and is caught falling
	# from above; the main dashed shape stays OFF-frame.
	if _frame_ledges:
		_ledge_top = CollisionShape2D.new()
		var rs_top := RectangleShape2D.new()
		rs_top.size = Vector2(rect.size.x, 2.0)
		_ledge_top.shape = rs_top
		_ledge_top.one_way_collision = true
		_ledge_top.position = Vector2(0.0, 1.0 - rect.size.y * 0.5)
		add_child(_ledge_top)
		_ledge_tray = CollisionShape2D.new()
		var rs_tray := RectangleShape2D.new()
		rs_tray.size = Vector2(rect.size.x, 2.0)
		_ledge_tray.shape = rs_tray
		_ledge_tray.one_way_collision = true
		_ledge_tray.position = Vector2(0.0, rect.size.y * 0.5 + 3.0)
		add_child(_ledge_tray)
	# Door 15 D15: a cycle-less dashed (period 0.0, no cycle fields)
	# starts OFF-frame -- the main shape is disabled from frame 0,
	# so draw and collision agree (the frame ledges above are the
	# only standable parts).
	if kind == "dashed" and period <= 0.0 and sharp_group == "" and not escape_prox:
		solid_now = false
		if _shape != null:
			_shape.disabled = true
	if sharp_group != "":
		solid_now = sharp_solid
		if _shape != null:
			_shape.disabled = not sharp_solid
	if prox_collision == "after_latch_disjoint" and _shape != null:
		# Door 32 D32: tab home contains the spawn hero; shape
		# stays disabled until latch + disjoint (see _prox_step).
		_shape.disabled = true
		_prox_collision_on = false
	if escape_prox:
		solid_now = escape_solid
		if _shape != null:
			_shape.disabled = not escape_solid
			_shape.one_way_collision = true
	# Door 18 D18-1: a rise slab starts ABSENT at load (hidden +
	# non-solid) until its stub trigger fires -- the shape is built
	# at the data rect above, so hide + disable it now, so draw and
	# collision agree from frame 0 (no 1-frame full-slab flash; the
	# official's slabs are absent until the hero crosses x446).
	if kind == "rise_slab":
		visible = false
		if _shape != null:
			_shape.disabled = true
	# Door 18 D18-DATA-9: the pit bridge starts DOWN / ABSENT at
	# load (the pit is open, the PT teeth exposed) -- park the
	# node at its lowered position so the first rise frame starts
	# there, not at the rest rect (no 1-frame filled-pit flash;
	# the official's pit is open at load).
	if kind == "rise_bridge":
		position.y = start_pos.y + (bridge_down_top_y - rect.position.y)
		visible = false
		if _shape != null:
			_shape.disabled = true
	# Door 19 D19-1: a popup starts PARKED at load (hidden inside
	# its block, top = data top + rise_h) -- park the node there so
	# the first rise frame starts there, not at the swept rect (no
	# 1-frame risen-popup flash; the official's popups are hidden
	# at load). Rev. 3.9 D19-27: a pit_fill starts PARKED at load
	# (visible, solid — it IS the walkway surface over the slot),
	# so draw and collision agree from frame 0.
	if kind == "popup":
		position.y = start_pos.y + popup_rise_h
		visible = false
		if _shape != null:
			_shape.disabled = true
	if kind == "pit_fill":
		# Rev. 3.9 D19-27: PARKED at rest (visible, solid) —
		# it IS the walkway surface over the slot. (Was:
		# ABSENT at load, pit open.)
		visible = true
		if _shape != null:
			_shape.disabled = false
		# Door 20 D20-1: lever load overrides (the generic shape /
	# position above is the data rect, which is the SEED rect
	# for the levers, not the live geometry).
	if kind == "lever_slab":
		# The node sits AT the pivot (not the rest rect centre)
		# and rotates about it; the shape is the full slab
		# (length + tail_px) offset from the pivot (the arm
		# direction is local +x; the mirror flips the offset).
		# Door 20 fix round 1 (F-M1): the slab draws ABOVE the main
		# door (door z 1, player z 20) so it occludes the door at
		# rest, as in the official -- the door must not show through
		# the slab. Same platform green, so the floor overlap is
		# invisible; the player still draws above the slab.
		z_index = 2
		position = d20_slab_pivot
		start_pos = position
		rotation = deg_to_rad(_d20_slab_angle)
		if _shape != null and _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = Vector2(d20_slab_length + d20_slab_tail, d20_slab_thickness)
			var _off := (d20_slab_length - d20_slab_tail) * 0.5
			if d20_slab_mirrored:
				_off = -_off
			_shape.position = Vector2(_off, 0.0)
	if kind == "lever_rotor":
		# The node sits AT the pivot (the rest rect is already
		# centred on it); the shape is the bar, centred.
		position = d20_rotor_pivot
		start_pos = position
	if kind == "lever_square" and d20_sq_part == "ramp":
		# Door 20 fix round 1 (F-LA2): the ramp is PRESENT at load
		# (rigid horizontal bar, full length, solid) -- it no
		# longer starts hidden. _apply_ramp_geometry puts the node
		# at the bar centre for the current tilt (0 at rest).
		# CYCLE 2c: the node sits AT the pivot (like the slab) and
		# never moves; apply() only offsets the shape and sets the
		# rotation. start_pos is the pivot, so the generic reset
		# snaps the node back to the pivot, not the bar centre.
		position = d20_sq_ramp_from
		start_pos = position
		_d20_apply_ramp_geometry()
		rotation = deg_to_rad(_d20_sq_ramp_cur)
		visible = true
		if _shape != null:
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(_d20_sq_ramp_full_len, d20_sq_ramp_thickness)
			_shape.disabled = false

	_live_rect = Rect2() if kind != "pit_fill" else Rect2(rect.position, rect.size)
	sync_to_physics = true


func reset_state() -> void:
	# D7 recheck fix round 3 (M4): capture the ferry's position BEFORE
	# the generic reset below snaps it to start_pos (rest) — the
	# respawn teleport is armed only if the ferry had actually moved.
	var _pre_reset_x := position.x
	elapsed = 0.0
	# Door 25 D25: the L125 square's long first cycle applies
	# exactly once -- a respawn restarts the phase at ON for
	# on_time only (episodes 2-3). Scoped to dashed platforms
	# carrying first_on_time (L125 only).
	if kind == "dashed" and d25_first_on_time > 0.0:
		_d25_dashed_first_cycle = false
	falling = false
	stand_timer = 0.0
	_fall_vy = 0.0
	solid_now = true
	rotation = 0.0
	position = start_pos
	# Door 13 D13: the nub318 restarts present (its hide is
	# live-evaluated, never latched). The drop_bar retracted state
	# is re-applied at the END of reset_state (the generic reset
	# below re-enables the shape).
	_d13_nub_hidden = false
	if _d13_nub318:
		_retracted = false
		if _shape != null:
			_shape.disabled = false
	# Door 13 fix1: the notch2 restarts present (its fade is
	# latched, and the latch clears here -- the official's
	# return f1473 is a level-reset restore, 8 fr before the
	# respawn). The generic reset below re-enables the shape;
	# the fade alpha is restored with it.
	_d13_notch2_latched = false
	_d13_notch2_t = -1.0
	_d13_notch2_gone = false
	if _d13_notch2:
		modulate = Color(1, 1, 1, 1)
	# Door 12 D12: proximity_slide returns to rest, the tab
	# returns to its spawn state on respawn (full for the mid tab,
	# retracted for a spawn-hidden top/bottom tab).
	_prox_f = 0.0
	prox_latched = false
	prox_armed = false
	prox_seen = false
	_tab_visible = not _tab_spawn_hidden
	_tab_half_draw = false
	if _shape != null:
		_shape.disabled = false
		if prox_collision == "after_latch_disjoint":
			_shape.disabled = true
			_prox_collision_on = false
		# Collapsing: restore the full collision rect AND the shape
		# child offset (retry reset is instant, <= 0.1 s, measured §1.1).
		_shape.position = Vector2.ZERO
		if kind == "collapsing" and _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = rect.size
	# Schema v5 animator: instant reset to the spawn state, same frame.
	_anim_triggered = false
	_anim_t = 0.0
	_anim_done = false
	_anim_bottom = rect.position.y + 1.0
	_anim_off = 0.0
	_collapse_front = -1.0
	# D-28-5/D-28-6: a retry restores the clock slide to its rest
	# rect (full width, shape re-enabled) and clears the wipe cycle.
	_slide_w = rect.size.x
	_slide_left = rect.position.x
	if _shape != null and slide_solid and slide_period > 0.0:
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = rect.size
		_shape.position = Vector2.ZERO
		_shape.disabled = false
	_wipe_board = -1.0
	_wipe_trel = -1.0
	_wipe_in_return = false
	# P-D3-3 + P-D3-10: a triggered moving step resets to rest.
	_move_triggered = false
	_move_t = 0.0
	_move_done = false
	# R-4/R-1 (Door-6 recheck-fix pass 1): one-way teleport + shed state.
	_prev_f = 0.0
	_teleport_pending_reenable = false
	_hidden_now = false
	_hide_disabled = false
	# D7-D2 FIX (pass 3): a retry restarts the hero trigger (the
	# platform waits at the bottom again); the stretch platform also
	# resets the shared wait accumulator.
	_rise_triggered = false
	_rise_pending_at = -1.0
	_rise_trigger_wall = 0.0
	_prev_p = -1.0
	if rise_on_board and rise_mode == "stretch":
		rise_wait_accum = 0.0
	# D14: a retry resets the sink state. The group arm is shared;
	# every sink node resets it to the same value, so the order
	# does not matter (same pattern as rise_wait_accum above).
	if sink_on_board:
		_sink = 0.0
		_prev_sink = 0.0
		_sink_arm_at = -1.0
		if sink_group != "":
			d14_stair_arm_at = -1.0
	# D7-D2: a retry restarts the conveyor moving LEFT (the official
	# reloads always restart moving left) — reset the shared latch.
	if move_mode == "conveyor":
		conveyor_dir_shared = conveyor_dir
	_shed_stage = 0
	_shed1_at = -1.0
	_shed2_at = -1.0
	# Door 7 spring: reset to the rest state (positions, hidden /
	# visible, rack, ferry flag). The shared statics are reset here
	# too (every spring node resets them to the same values, so the
	# order does not matter). The generic reset above already put
	# position back to start_pos (appear_x for the glider, rest for
	# every other subtype); the piston's vertical offset is cleared
	# via _piston_ext = 0. A hidden spring's shape is re-disabled
	# (the generic reset above re-enabled it).
	if kind == "spring":
		_spring_hidden_now = spring_hidden or spring_subtype == "piston" \
			or spring_subtype == "glider"
		_spring_appeared = not _spring_hidden_now
		_spring_anim_t = -1.0
		_spring_ext = 0.0
		_piston_state = 0
		_piston_ext = 0.0
		_piston_impulsed = false
		# D7 recheck fix round 3 (M4): the respawn reset is the ONLY
		# teleport. If the ferry had moved from rest (at far, mid-
		# return, or merged-left), arm it: state 2 + pending makes
		# the next _spring_ferry_step enter state 3 (hidden exactly
		# one frame, shape disabled) and the frame after that state 3
		# puts it back at rest — matching the official's f2591 (one
		# frame with no pedestal, 0.30 s before the hero reappears).
		# Arming pending — not hiding directly — is what makes the
		# hide last exactly one rendered frame: reset_state runs
		# inside _retry, before the next physics frame, so a direct
		# hide here would be cleared by state 3 before any render.
		# At rest there is nothing to teleport, so no hide.
		if spring_subtype == "ferry" \
				and not is_equal_approx(_pre_reset_x, spring_rest_x + rect.size.x * 0.5):
			_ferry_state = 2
			_ferry_teleport_pending = true
		else:
			_ferry_state = 0
			_ferry_teleport_pending = false
		_ferry_teleport_hide = false
		_glider_state = 0
		_column_slid = false
		_rack_bar_passed = false
		_rack_prev_lead_x = 0.0
		rack_target_shared = 0.0
		rack_offset_shared = 0.0
		rack_ever_contacted = false
		rack_return_pending = false
		rack_return_at = -1.0
		rack_offset_frame = -1
		ferry_at_far_shared = false
		if _shape != null:
			_shape.disabled = _spring_hidden_now
	# Door 8: warp / collapse / appear reset -- everything resets on
	# respawn (warps to rest, consumed warps return, shaft closes,
	# collapse restores, roamer/dropper/slider to rest). The generic
	# reset above already put position back to start_pos (rest for
	# every subtype) and re-enabled the shape; a hidden platform's
	# shape is re-disabled here.
	if kind == "warp" or appear_when != "" or collapse_on_pass or retracts_with != "" or _d8_38_retract_bar:
		_appear_hidden = appear_when != ""
		_appear_pending = false
		_appear_at = -1.0
		_warp_used = false
		_warp_slot = 0
		_warp_final_slot_at = -1.0
		_warp_sliding = false
		_warp_dropped = false
		_warp_roam_at = -1.0
		_warp_roam_moving = false
		_warp_fall_t0 = -1.0
		_warp_fall_was_on_floor = false
		_collapse_latched = false
		_collapse_drop_at = -1.0
		_collapse_dropped = false
		_collapse_sink = 0.0
		_collapse_travel_dir = 0.0
		_retracted = false
		# D8-15: the mid bar restores to its full rest rect on
		# respawn (full at spawn, retracts again per attempt).
		_d8_38_triggered = false
		_d8_38_t0 = -1.0
		_d8_38_prev_hero_x = -1.0
		_d8_38_left = rect.position.x
		_d8_38_w = rect.size.x
		_apply_d8_38_shape()
		if _shape != null:
			_shape.disabled = _appear_hidden
			_shape.position = Vector2.ZERO if not _d8_38_retract_bar else _shape.position
	# Door 9 D9-26: the sliding panel snaps back to EXTENDED in
	# 1 frame on respawn (the official's snap-back is instant).
	if _d9_43_panel:
		_d9_43_state = 0
		if rect.position.x == 356.0:
			_d9_43_left = 336.0
		else:
			_d9_43_left = 226.0
		_d9_43_w = 718.0
		_apply_d9_43_shape()
		queue_redraw()
	# Door 9 D9-32: a scale record's first-trigger latch resets
	# on respawn (a fresh attempt may use every pad again).
	scale_used = false
	# Door 10: a runtime-driven live rect snaps back to its data
	# rect on respawn (train doors to their load slots, the L050
	# retract section to full width, the L049 dock to the home
	# door). The generic reset above already restored position to
	# start_pos; restore the shape size here (the node moves, so
	# the shape offset stays zero).
	if _live_rect.size.x > 0.0:
		_live_rect = Rect2()
		if _shape != null:
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = rect.size
			_shape.position = Vector2.ZERO
	# Door 17 D17-6: a thinning platform restarts at full height,
	# visible, unstarted on respawn (the _live_rect restore above
	# already restored the shape size).
	if kind == "thinning":
		_thin_started = false
		_thin_t = 0.0
		_thin_h = rect.size.y
		_thin_gone = false
		visible = true
	# Door 18 D18-1: crates / rise slabs / slide slabs restart at
	# rest on respawn (the generic reset above already restored
	# position to start_pos and re-enabled the shape; the
	# _live_rect restore above cleared the live rect AND the shape
	# size -- EXCEPT when the crate despawned: a despawn empties
	# _live_rect, so that restore is skipped and the shrunk shape
	# survives the retry (fix round cycle 1, 03 Dec 2026 -- see the
	# `crate` branch below, which restores it unconditionally).
	# The shared statics are reset here too (every
	# D18 node resets them to the same values, so the order does
	# not matter -- the D14 sink-arm precedent). The pedestal
	# retract restores to full width + visible (it is identified by
	# a shrunk _ped_w -- only a retracted pedestal has one).
	_d18_crumble_at = -1.0
	_d18_sink_armed_at = -1.0
	if kind == "crate":
		_crate_falling = false
		_crate_fall_vy = 0.0
		_crate_w = rect.size.x
		_crate_gone = false
		_crate_pushing = false
		_crate_push_hold = false
		_crate_ts_done = false
		visible = true
		# Rev. 3.3 D18-13: a rise-cycle crate restarts HIDDEN
		# inside the band (top 340 -- the band top; the crate
		# spans 340-388, fully inside the band 340-434) and
		# rises on the stage timer; a plain crate restarts
		# visible at rest.
		if crate_has_rise_cycle:
			_crate_rc_hidden = true
			position.y = start_pos.y + (340.0 - rect.position.y)
			visible = false
			if _shape != null:
				_shape.disabled = true
			_live_rect = Rect2()
		else:
			_crate_rc_hidden = false
		# Fix round cycle 1 (03 Dec 2026, L088 NM): restore the
		# collision shape to the full rest rect UNCONDITIONALLY.
		# The generic _live_rect restore above only runs when
		# _live_rect is non-empty, but a crate that despawned
		# (crumbled to zero, or crumble-fell below the frame)
		# empties _live_rect on despawn -- so the retry kept the
		# shrunk shape (trace cycle 0: K10 67.3 px wide, K2
		# 0.0 px wide after reset, while _crate_w read 192.0).
		# The hero then pushed/ran on the LOGICAL 192 px crate
		# while the PHYSICAL top was a 67 px sliver: the K10
		# landing missed it, every hop head-bonked on K8 and
		# walked off the sliver, and the retries died
		# identically at t=1.97 s. Clearing _live_rect too (a
		# mid-crumble death leaves the shrunk rect in it) keeps
		# live_rect() on the position-based rest rect.
		_live_rect = Rect2()
		if _shape != null:
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = rect.size
			_shape.position = Vector2.ZERO
	if kind == "rise_slab":
		_slab_state = 0
		_slab_w = 0.0
		_slab_expand_t = 0.0
		_slab_prev_hero_cx = -1.0
		_slab_prev_feet_y = -1.0
		visible = false
		if _shape != null:
			_shape.disabled = true
	if kind == "rise_bridge":
		_bridge_state = 0
		_bridge_rise_t = 0.0
		_bridge_arm_t = -1.0
		_bridge_prev_hero_cx = -1.0
		position.y = start_pos.y + (bridge_down_top_y - rect.position.y)
		visible = false
		if _shape != null:
			_shape.disabled = true
	# Door 19 D19-1/D19-7: lifts / popups / rise_slides / pit_fills
	# restart at rest on respawn (the generic reset above already
	# restored position to start_pos and re-enabled the shape; the
	# _live_rect restore above cleared the live rect AND the shape
	# size/offset -- EXCEPT when the node was absent (popup parked /
	# pit_fill absent empty _live_rect), so the shape state is
	# re-asserted per kind below, D18 fix-round lesson: a
	# despawned/absent node must restore its collision shape
	# unconditionally on retry). A D lift's on_death retract
	# animates during the death hold (begin_death_retract); the
	# snap here is its final state. A popup re-parks hidden inside
	# its block; a pit_fill re-parks at rest (rev. 3.9 D19-27:
	# the pit is COVERED again, not open).
	if kind == "lift":
		_lift_state = 0
		_lift_v = lift_v0
		_lift_pause_t = 0.0
		_lift_phase2 = false
		_lift_burst = 0
		_lift_retracting = false
	if kind == "popup":
		_popup_state = 0
		_popup_t = 0.0
		_popup_armed = true
		position.y = start_pos.y + popup_rise_h
		visible = false
		if _shape != null:
			_shape.disabled = true
	if kind == "rise_slide":
		_rise_slide_state = 0
		_rise_slide_t = 0.0
	if kind == "pit_fill":
		# Rev. 3.9 D19-27: re-PARK at rest (visible, solid,
		# live rect = the rest rect).
		_pit_fill_state = 0
		_pit_fill_t = 0.0
		_pit_fill_fill_at = -1.0
		_pit_fill_prev_feet_y = -1.0
		visible = true
		_live_rect = Rect2(rect.position, rect.size)
		if _shape != null:
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = rect.size
			_shape.position = Vector2.ZERO
			_shape.disabled = false
	# Door 20 D20-1: lever resets on respawn.
	if kind == "lever_slab":
		_d20_slab_angle = d20_slab_rest_deg
		_d20_slab_state = 0
		_d20_slab_t = 0.0
		_d20_slab_first = true
		rotation = deg_to_rad(_d20_slab_angle)
	if kind == "lever_rotor":
		_d20_rotor_angle = 0.0
		_d20_rotor_state = 0
		_d20_rotor_t = 0.0
		_d20_rotor_omega_now = 0.0
		rotation = 0.0
	if kind == "lever_square":
		if d20_sq_part == "square":
			# Rotate back to 0 deg at reset_speed (26 deg/s)
			# during the respawn -- NOT a snap (the spec's
			# reset is a rotation, so the retry boards a
			# square that is still returning). The generic
			# reset above zeroed `rotation`; restore it from
			# the member angle so the return is visible.
			if _d20_sq_state != 0:
				_d20_sq_state = 4
				_d20_sq_t = 0.0
				rotation = deg_to_rad(_d20_sq_angle)
		elif d20_sq_part == "shelf":
			_d20_sq_shelf_left = rect.position.x
			_d20_sq_shelf_right = rect.position.x + rect.size.x
			_d20_sq_shelf_started = false
			_d20_sq_shelf_t = 0.0
			_live_rect = Rect2()
			if _shape != null and _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = rect.size
		elif d20_sq_part == "ramp":
			# Door 20 fix round 1 (F-LA2): the ramp rests PRESENT
			# (rigid horizontal bar) -- reset restores the rest
			# tilt 0, full length, visible and solid.
			_d20_sq_ramp_len = _d20_sq_ramp_full_len
			_d20_sq_ramp_cur = 0.0
			_d20_sq_ramp_state = 0
			_d20_sq_ramp_t = 0.0
			visible = true
			_d20_apply_ramp_geometry()
			if _shape != null:
				if _shape.shape is RectangleShape2D:
					(_shape.shape as RectangleShape2D).size = Vector2(_d20_sq_ramp_full_len, d20_sq_ramp_thickness)
				_shape.disabled = false
	if kind == "lever_bridge":
		_d20_br_state = 0
		_d20_br_t = 0.0
		_d20_br_drop_end_t = 0.0
		_d20_br_hero_bottom_t = 0.0
		_d20_br_prev_hero_cx = -1.0
		visible = true
		if _shape != null:
			_shape.disabled = false
	if kind == "lever_swing":
		if d20_sw_hubs_only:
			if d20_sw_hubs.size() > 1:
				var h1b: Array = d20_sw_hubs[1]
				_d20_sw_hub_pos = Vector2(float(h1b[0]), float(h1b[1]))
		else:
			_d20_sw_state = 0
			_d20_sw_t = 0.0
			_d20_sw_tilt = 0.0
			_d20_sw_pos = start_pos
			# D20-FIX23 (fix cycle 2, 05 Dec 2026): push the reset
			# position via set_deferred (same sync_to_physics
			# issue as FIX22 -- the generic `position = start_pos`
			# direct set does not take effect). Without this the
			# bars stay spread at the top run after a death and
			# the respawned hero (108,540) has no bar under him:
			# instant death at 0.4 s (attempts 2-4).
			set_deferred("position", start_pos)
			rotation = 0.0

	# Door 21 D21 (06 Dec 2026): Soko resets on respawn.
	if kind == "soko_disc":
		_d21_disc_pos = start_pos
		_d21_disc_rolling = _d21_disc_dir != 0
		set_deferred("position", start_pos)
	if kind == "soko_sweep":
		_d21_sweep_state = 0
		_d21_sweep_t = 0.0
		_d21_sweep_hub = _d21_sweep_rest_hub
		_d21_sweep_fading = false
		_d21_sweep_fade_t = 0.0
		modulate = Color(1, 1, 1, 1)
		set_deferred("position", _d21_sweep_rest_hub)
	if kind == "soko_lift":
		_d21_lift_state = 0
		_d21_lift_t = 0.0
		_d21_lift_pos = start_pos
		_d21_lift_steps_done = 0
		_d21_lift_step_px = 0.0
		_d21_lift_boarded = false
		_d21_lift_pushing = false
		_d21_lift_push_dir = 1.0
		_d21_lift_pushed = false
		_d21_lift_returning = false
		# Recheck fix round 3 cycle 2 (V-R3-1 / F-SK9): the
		# top-state column latches at full scale once grown, so
		# it MUST clear on reset -- otherwise it would render
		# above the box at rest after a death mid-push/return
		# (unlike _d21_notch_t, which re-snaps from the docked
		# flag every frame, the column has no decay branch).
		_d21_col_t = 0.0
		if _shape != null:
			_shape.disabled = false
		_d21_lift_push_phase = 0
		_d21_lift_push_t = 0.0
		_d21_lift_push_px = 0.0
		_d21_lift_push_start_x = start_pos.x
		set_deferred("position", start_pos)
	if kind == "reveal_panel":
		_d21_panel_t = 0.0
		_d21_panel_retracting = false
	if kind == "key_cover":
		kc_f = 0.0
		kc_latched = false
		kc_seen = false
		if _shape != null:
			_shape.disabled = true
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = rect.size
			_shape.position = Vector2.ZERO
		queue_redraw()

	_sink_stopped = false
	if _ped_retracting or _ped_w < rect.size.x or _ped_gone:
		_ped_retracting = false
		_ped_dir = ""
		_ped_rate = 0.0
		_ped_left = rect.position.x
		_ped_w = rect.size.x
		_ped_gone = false
		visible = true
		if _shape != null:
			_shape.position = Vector2.ZERO
	# Door 10: a pooled train door returns to visible + opaque on
	# respawn (the runtime re-hides the nodes with no live door).
	_train_hidden = false
	_train_fade = 1.0
	if _shape != null and shed:
		# Restore the full collision span (a retry mid-shed leaves a
		# shrunk shape behind otherwise).
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = rect.size
		_shape.position = Vector2.ZERO
	# Door 13 D13: re-apply the drop_bar retracted state LAST --
	# the generic reset above re-enabled the shape (and the Door-8
	# block cleared _retracted); the bar restarts RETRACTED on
	# every attempt (its load state), position one full height up,
	# hidden, non-solid. _drop_step re-asserts it every frame.
	if kind == "drop_bar":
		_drop_state = 0
		_drop_phase = 0.0
		_drop_f = 0.0
		position.y = start_pos.y - rect.size.y
		_retracted = true
		if _shape != null:
			_shape.disabled = true
	# Door 15 D15: a retry restores the retract segment to FULL
	# (the generic reset above already cleared _live_rect and
	# restored the shape size/position) and re-applies the
	# cycle-less dashed OFF state LAST (the generic reset above
	# re-enabled the shape).
	if kind == "pillar_retract":
		retract_fired = false
		_retract_t = 0.0
	if kind == "dashed" and period <= 0.0 and sharp_group == "" and not escape_prox:
		solid_now = false
		if _shape != null:
			_shape.disabled = true
	if sharp_group != "":
		# Door 29: bottom group always solid; mid/top blue at
		# respawn (runtime re-asserts every frame too).
		sharp_solid = sharp_group == "bottom"
		solid_now = sharp_solid
		if _shape != null:
			_shape.disabled = not sharp_solid
	if escape_prox:
		escape_solid = false
		solid_now = false
		if _shape != null:
			_shape.disabled = true
			_shape.one_way_collision = true
	# Door 16 D16-11 (02 Dec 2026, fix): the gap filler + SPB
	# sweeper MUST reset on retry, not just at build (setup()).
	# reset_state() snaps position back to start_pos (the filler
	# returns to its filled slot) but never cleared the flags, so
	# after a death the filler sat filled with gap_retracted=true
	# and gap_retract() early-returned forever -- the hero stood
	# on the un-retracted filler at x621 and the level deadlocked
	# (L078 NM crossings timeout, 02 Dec 2026). Likewise the
	# sweeper: setup() parks it, but a retry left _sweeper_parked
	# false (and _warp_used was the only flag the Door-8 block
	# cleared), so warp_sweeper_start() no-op'd and the SPB never
	# swept again on the retry. Clear + re-park both here.
	if kind == "gap_filler":
		_gap_retracting = false
		gap_retracted = false
	if kind == "warp" and warp_subtype == "sweeper":
		_sweeper_parked = true
		_sweeper_sweeping = false
		_sweeper_snap = false
		visible = false
	# Door 16 D16-16 (03 Dec 2026, fix round 2 cycle 2): the elevator
	# MUST re-arm on retry, not just at build (setup()). reset_state()
	# snapped position back to start_pos (the bottom) but never cleared
	# the flags, so after a death the elevator sat at the bottom with
	# _elev_state="parked" and _elev_started=true -- elevator_start()
	# no-op'd forever and the hero could not board (L078 unwinnable
	# without leaving to the map). If the death was mid-rise it kept
	# rising and parked at the top instead. Same class as the D16-11
	# sweeper/filler bug above. Mirror setup(): a board-triggered
	# elevator re-arms to "waiting", a timer elevator restarts
	# "rising"; clear the hold timer too. With the state "waiting",
	# _elevator_step() early-returns, so the start_pos snap sticks
	# (an AnimatableBody2D snap is overwritten by a "rising" step --
	# the mid-rise failure shape). L078's elevator is the game's
	# ONLY elevator (kind == "elevator" appears once in 165 levels),
	# so no other level's behaviour can change here.
	if kind == "elevator":
		_elev_state = "waiting" if elev_start_on_board else "rising"
		_elev_started = false
		_elev_hold_t = 0.0
	queue_redraw()


func _trigger_fired() -> bool:
	# C1 fix (Option-B §14): directional trigger. A plain `>=` test
	# fires at spawn in mirrored play (mirrored spawn x >= every
	# mirrored trigger), starting the sweep before the hero moves and
	# firing every stem at spawn. +1: hero approaches from the left;
	# -1: hero approaches from the right.
	if player == null:
		return false
	if sweep_dir < 0.0:
		return player.feet_pos().x <= trigger_x
	return player.feet_pos().x >= trigger_x


func _anim_step(delta: float) -> void:
	# Schema v5 stem animator (visual only, display-only, no collision).
	if not _anim_triggered:
		if _trigger_fired():
			_anim_triggered = true
			_anim_t = 0.0
			if anim == "pop":
				_anim_bottom = 719.0
				_anim_done = true
				queue_redraw()
		return
	if _anim_done:
		return
	_anim_t += delta
	if anim == "extend":
		# R2 (Door 6, 28 Nov 2026): the extend base is the stem's own
		# top + 1 px, NOT the hardcoded 483.0 — shipped stems sit at
		# y=482 so 482+1=483 (backward-compatible), but Door 6's C
		# stem sits at y=340 and must grow from 341 to 341+285=626.
		var extend_base := rect.position.y + 1.0
		_anim_bottom = extend_base + minf(anim_rate * _anim_t, anim_extent)
		if _anim_bottom >= extend_base + anim_extent:
			_anim_done = true
	elif anim == "slide":
		# P-D3-4: ease-in profile (same travel, same total time).
		# u = 0..1 over the slide; linear keeps the shipped
		# constant velocity, ease_in squares it (accelerating,
		# x(u) = rest - 759u^2 for the L015 slide).
		var u := clampf(anim_rate * _anim_t / absf(anim_dx), 0.0, 1.0)
		var f := u * u if anim_profile == "ease_in" else u
		_anim_off = anim_dx * f
		if u >= 1.0:
			_anim_done = true
	elif anim == "collapse":
		# Section visual: the dropped column widens with the front.
		# Mirrored (-1): the front starts at the right edge and
		# sweeps left, so the dropped column is [front, end].
		if sweep_dir < 0.0:
			_collapse_front = maxf(rect.end.x - sweep_speed * _anim_t,
					rect.position.x)
			if _collapse_front <= rect.position.x:
				_anim_done = true
		else:
			_collapse_front = minf(rect.position.x + sweep_speed * _anim_t,
					rect.end.x)
			if _collapse_front >= rect.end.x:
				_anim_done = true
	queue_redraw()


# Door 12 D12: proximity_slide step (Stage E). The trigger is a
# live hero-position test (hero_cx_le / hero_cx_ge against
# trigger_x, evaluated every frame from the player's centre x,
# so it mirrors by the runtime's mirror of trigger_x + kind).
# While it holds, the block slides toward (dx, dy) over travel_s;
# when it releases it snaps back over return_s. The node moves,
# so live_rect() + the collision shape follow automatically.
func prox_f() -> float:
	return _prox_f


func arm_saw_despawn() -> void:
	# Door 32 D32: saw despawn arms the segment; seen starts
	# false regardless of hero position this frame.
	if prox_arm == "after_saw_despawn":
		prox_armed = true
		prox_seen = false


func _prox_step(delta: float) -> void:
	var holds := false
	if player != null:
		var hx := player.feet_pos().x
		var feet := player.feet_pos().y
		# Door 32 re-entry seen flag: any feet, after arm only.
		if prox_armed and not prox_seen \
				and prox_reentry == "seen_opposite_side_since_arm":
			if prox_trigger_kind == "hero_cx_le" and hx > prox_trigger_x:
				prox_seen = true
			elif prox_trigger_kind == "hero_cx_ge" and hx < prox_trigger_x:
				prox_seen = true
		if prox_trigger_kind == "hero_cx_le":
			holds = hx <= prox_trigger_x
		elif prox_trigger_kind == "hero_cx_ge":
			holds = hx >= prox_trigger_x
		if holds and prox_trigger_feet_y >= 0.0:
			holds = player.is_on_floor() \
				and absf(feet - prox_trigger_feet_y) <= 2.0
		if holds and prox_arm != "" and not prox_armed:
			holds = false
		if holds and prox_reentry != "" and not prox_seen:
			holds = false
		if holds and prox_latch:
			prox_latched = true
	if prox_latch and prox_latched:
		holds = true
	var target := 1.0 if holds else 0.0
	var rate := 1.0 / prox_travel_s if holds else 1.0 / prox_return_s
	if rate <= 0.0:
		rate = 1.0
	_prox_f = move_toward(_prox_f, target, rate * delta)
	position = start_pos + Vector2(prox_dx, prox_dy) * _prox_f
	# Door 32 deferred collision enable (tab): first frame
	# after latch on which hero bbox is disjoint (touching
	# counts) from the live tab rect.
	if prox_collision == "after_latch_disjoint" \
			and not _prox_collision_on and prox_latched \
			and player != null and _shape != null:
		var hx2 := player.feet_pos().x
		var feet2 := player.feet_pos().y
		var lr := Rect2(position - rect.size * 0.5, rect.size)
		var disjoint: bool = hx2 + 7.5 <= lr.position.x \
			or hx2 - 7.5 >= lr.end.x \
			or feet2 <= lr.position.y \
			or feet2 - 39.0 >= lr.end.y
		if disjoint:
			_shape.disabled = false
			_prox_collision_on = true
	queue_redraw()


# Door 12 D12: the runtime draws the mid tab as its `half` rect
# at attempt_timers 4.3 s (Stage B retract, fix round 1 F2 --
# was set_tab_visible(false): hidden entirely) and draws the
# top/bottom tabs retracted from spawn (set_tab_spawn_hidden).
# reset_state() restores the spawn state.
func set_tab_half() -> void:
	_tab_half_draw = true
	queue_redraw()


func set_tab_spawn_hidden() -> void:
	_tab_spawn_hidden = true
	_tab_visible = false
	queue_redraw()


func set_tab_visible(v: bool) -> void:
	_tab_visible = v
	queue_redraw()


func set_teeth_edge(edge: String) -> void:
	teeth_edge = edge
	queue_redraw()


# Door 32 fix round 1 (DATA-11): key_cover live rect in level
# coordinates. Cover f=0 full, f=1 empty; pendant f=0 empty,
# f=1 full.
func _kc_live_rect() -> Rect2:
	var r := rect
	if kc_role == "pendant":
		if kc_f <= 0.0:
			return Rect2()
		if kc_slide == "right":
			return Rect2(r.position, Vector2(r.size.x * kc_f, r.size.y))
		return Rect2(Vector2(r.end.x - r.size.x * kc_f, r.position.y),
			Vector2(r.size.x * kc_f, r.size.y))
	if kc_f >= 1.0:
		return Rect2()
	if kc_slide == "right":
		return Rect2(Vector2(r.position.x + r.size.x * kc_f, r.position.y),
			Vector2(r.size.x * (1.0 - kc_f), r.size.y))
	if kc_slide == "down":
		return Rect2(Vector2(r.position.x, r.position.y + r.size.y * kc_f),
			Vector2(r.size.x, r.size.y * (1.0 - kc_f)))
	return Rect2(r.position, Vector2(r.size.x * (1.0 - kc_f), r.size.y))


func kc_state() -> Dictionary:
	return {"role": kc_role, "f": kc_f, "latched": kc_latched,
		"seen": kc_seen, "live": _kc_live_rect()}


func _kc_triggered() -> bool:
	if player == null:
		return false
	var feet := player.feet_pos()
	var bbox := Rect2(feet.x - 7.5, feet.y - 39.0, 15.0, 39.0)
	# Entry fallback (covers): direct entry reveals before an
	# invisible key can be collected.
	if kc_role == "cover" and bbox.intersects(rect):
		return true
	var tk := str(kc_trigger.get("kind", ""))
	if tk == "zone":
		var z := Rect2(float(kc_trigger.get("x", 0.0)),
			float(kc_trigger.get("y", 0.0)),
			float(kc_trigger.get("w", 0.0)),
			float(kc_trigger.get("h", 0.0)))
		return bbox.intersects(z)
	if tk == "crossing":
		var tx := float(kc_trigger.get("x", 0.0))
		if str(kc_trigger.get("dir", "left")) == "left":
			if feet.x > tx:
				kc_seen = true
			return kc_seen and feet.x <= tx
		if feet.x < tx:
			kc_seen = true
		return kc_seen and feet.x >= tx
	if tk == "wall_rise":
		if bbox.position.y > float(kc_trigger.get("top_max", 0.0)):
			return false
		if kc_trigger.has("x_min"):
			return feet.x >= float(kc_trigger["x_min"])
		return feet.x <= float(kc_trigger.get("x_max", 0.0))
	return false


func _kc_step(delta: float) -> void:
	if not kc_latched and _kc_triggered():
		kc_latched = true
	if kc_latched and kc_f < 1.0:
		var rate := 1.0 / kc_travel_s if kc_travel_s > 0.0 else 1.0
		kc_f = minf(1.0, kc_f + rate * delta)
	if kc_role == "pendant" and _shape != null:
		var lr := _kc_live_rect()
		if lr.size.x <= 0.0:
			_shape.disabled = true
		else:
			_shape.disabled = false
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = lr.size
			_shape.position = lr.get_center() - start_pos
	queue_redraw()


func _move_step(delta: float) -> void:
	# P-D3-3 + P-D3-10: hero-triggered one-way `moving` platform.
	# Waits at rest until the hero approaches trigger_x (the
	# directional _trigger_fired test, same as the visual stems),
	# then travels to the far end and LATCHES — no sine return.
	# The travel profile is the first half of the shipped sine
	# (f = 0.5-0.5*cos(pi*u)) over duration period/2, so the
	# position during travel is identical to the old clock-driven
	# step's first half-swing; only the start is gated and the
	# return is removed. Retry resets to rest (reset_state).
	# Checker/autopilot mirror: trigger_x + one-way latch, travel
	# time period/2 from the trigger crossing.
	if not _move_triggered:
		if _trigger_fired():
			_move_triggered = true
			_move_t = 0.0
		return
	if _move_done:
		position = start_pos + move_offset
		return
	_move_t += delta
	var dur := period * 0.5 if period > 0.0 else 4.0
	var u := clampf(_move_t / dur, 0.0, 1.0)
	var f := 0.5 - 0.5 * cos(PI * u)
	position = start_pos + move_offset * f
	if u >= 1.0:
		_move_done = true
		position = start_pos + move_offset
	queue_redraw()


func _collapse_step(delta: float) -> void:
	# Schema v5 collapsing walk platform: shrink the collision rect
	# from the ENTRY edge at sweep_speed once the hero-x passes
	# trigger_x. Normal (+1): entry = left edge, front sweeps right,
	# solid rect [front, x+w]. Mirrored (-1): entry = right edge,
	# front sweeps left, solid rect [x, front]. The mirrored race is
	# the exact mirror image of the normal race (§14.2: margins
	# 0.38 s / 0.42 s in both directions).
	if not _anim_triggered:
		if _trigger_fired():
			_anim_triggered = true
			_anim_t = 0.0
			_collapse_front = rect.end.x if sweep_dir < 0.0 else rect.position.x
		return
	if _anim_done:
		return
	_anim_t += delta
	var w := 0.0
	var centre_x := 0.0
	if sweep_dir < 0.0:
		_collapse_front = maxf(rect.end.x - sweep_speed * _anim_t,
				rect.position.x)
		w = _collapse_front - rect.position.x
		centre_x = rect.position.x + w * 0.5
	else:
		_collapse_front = minf(rect.position.x + sweep_speed * _anim_t,
				rect.end.x)
		w = rect.end.x - _collapse_front
		centre_x = _collapse_front + w * 0.5
	if w <= 0.0:
		_anim_done = true
		if _shape != null:
			_shape.disabled = true
	else:
		# Keep the BODY node at start_pos and move only the shape
		# child inside it. Moving the AnimatableBody2D node right
		# with sync_to_physics on turned the drop into a conveyor:
		# the engine carries any standing body at the node's
		# velocity, so the hero was belted to safety at 333 px/s
		# (race margins inflated to 0.75/0.95 s, held-still never
		# died). A shape child moving inside a stationary body
		# imparts no platform velocity — the floor just vanishes
		# under the hero, which is the mechanic.
		if _shape != null:
			_shape.position = Vector2(centre_x - start_pos.x, 0.0)
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(w, rect.size.y)
	queue_redraw()


func _spring_appear() -> void:
	# A hidden spring becomes visible + solid (latched until reset).
	_spring_hidden_now = false
	_spring_appeared = true
	if _shape != null:
		_shape.disabled = false
	queue_redraw()


func _launch_contact(launch_v: float, delta: float) -> void:
	# Contact launch (D7 recheck fix round 1, M1): platforms run
	# BEFORE the player, so the player's gravity applies in the same
	# frame and shaves g*dt off the first move. Pre-compensate by
	# +g*dt/2, so the first move is -(launch_v - g*dt/2): for the
	# D07 nominal 1093 at g=3110 that is -1067.08 px/s, rise 192.1
	# px (official 188-194 / 192-194). Cycle 2 calibration: the
	# 1090 nominal rose 191.0 px, 0.9 px below the 192 lower bound
	# of the gap-1 / piston / ferry ranges; 1090 was an unmeasured
	# guess from the original build, and Lane A's rise brackets
	# meet at 192, so the nominal is 1093 for D07 (data). Discrete-
	# arc simulation verified 28 Nov 2026: first-move 1067.08 ->
	# rise 192.06; 1064.08 -> 191.01; 1038.17 -> 181.94 (the old
	# uncompensated value); 1090.0 -> 200.11 (the jump-branch value).
	player.velocity.y = -(launch_v + gravity * delta * 0.5)
	_spring_anim_t = 0.0


func _spring_contact_step(delta: float) -> void:
	# Shared by static / column / hanging: launch on contact. The
	# hero lands on the pad (standing, falling or settled) and is
	# launched at launch_velocity. Fires once per landing: after the
	# launch velocity.y < 0, so it cannot re-fire until he lands
	# again. The visual extend/retract animation starts on contact.
	# D7 recheck fix round 1: the launch is gravity-compensated
	# (see _launch_contact, M1). Rack shifts NO LONGER fire here —
	# they fire on approach in _spring_hanging_step; a contact only
	# records rack_ever_contacted (H-R1 latch).
	if _player_standing() and player.velocity.y >= 0.0:
		_launch_contact(spring_launch_velocity, delta)
		if spring_subtype == "hanging":
			rack_ever_contacted = true
		queue_redraw()


func _spring_static_step(delta: float) -> void:
	_spring_contact_step(delta)


func _spring_piston_step(delta: float) -> void:
	# State machine: rest -> extending -> extended (HOLD until
	# respawn). D7 recheck fix round 1 (M2/R-4/R-5): the official
	# does NOT carry the hero — the first launch is a standard
	# launch from the rest top the moment the hero boards (no pad
	# velocity added), at the pad's launch_velocity (1093 for D07,
	# Cycle 2 calibration), and the column extends while he is
	# airborne. A re-contact (extended top, or mid-extension)
	# launches at the same velocity. The extended column HOLDS
	# until respawn; there is no retract (old state 3 removed).
	var standing := _player_standing()
	match _piston_state:
		0:  # rest: wait for the hero to board; launch at once.
			if standing:
				_launch_contact(spring_launch_velocity, delta)
				_piston_state = 1
				_piston_impulsed = true
		1:  # extending: rise at extension/0.6 s; hero already airborne.
			_piston_ext = minf(spring_extension,
				_piston_ext + (spring_extension / PISTON_EXTEND_TIME) * delta)
			position.y = start_pos.y - _piston_ext
			if standing and player.velocity.y >= 0.0:
				# Fell back onto the pad mid-extension: re-launch.
				_launch_contact(spring_launch_velocity, delta)
			if _piston_ext >= spring_extension:
				_piston_state = 2
		2:  # extended: hold until respawn. Re-contact launches at launch_velocity.
			position.y = start_pos.y - spring_extension
			if standing and player.velocity.y >= 0.0:
				_launch_contact(spring_launch_velocity, delta)
	queue_redraw()


func _spring_ferry_step(delta: float) -> void:
	# Board at rest -> travel right to far_x -> reverse left past
	# rest to the merged-left endpoint -> stay there. The hero rides
	# (carried); a jump from the ferry uses the spring launch
	# (player.gd floor-body check).
	# far_x / rest_x are left edges; position.x is the centre.
	match _ferry_state:
		0:  # rest or merged-left: wait to be boarded.
			if _player_standing():
				_ferry_state = 1
		1:  # going right toward far_x.
			# FIX 28 Nov 2026 (nightmare teleport bug): the old
			# minf(far, x + speed*dt) snaps the ferry to far_x in
			# ONE frame in nightmare, where far_x < rest_x — the
			# hero riding it teleports across the pit and the NM
			# crossing 'passes' in 1.53 s. move_toward is
			# direction-aware, so both orientations travel at
			# speed_right and arrive only by travelling.
			position.x = move_toward(position.x,
				spring_far_x + rect.size.x * 0.5,
				spring_speed_right * delta)
			if is_equal_approx(position.x, spring_far_x + rect.size.x * 0.5):
				ferry_at_far_shared = true
				_ferry_state = 2
		2:  # going left back past rest to the merged-left endpoint, and stay.
			# D7 recheck fix round 3 (M4): recheck pass 2 (Lane A +
			# Verifier + Skeptic) proved the official winning
			# playthrough slides back continuously to the
			# returned-left position and STAYS there (merged-left:
			# pad left 276, stem left 288, overlapping the left
			# block); the teleport (exactly one 30 fps frame with no
			# pedestal, f2591) is the RESPAWN reset, not part of the
			# return. The old snap-to-rest + 1-frame hide at the end
			# of EVERY return was built on the pass-1 misreading.
			# No snap, no hide here: the leg ends by arriving.
			if _ferry_teleport_pending:
				# Respawn reset armed in reset_state(): hide for
				# exactly one frame starting now (state 3).
				_ferry_teleport_pending = false
				_ferry_state = 3
				_ferry_teleport_hide = true
				if _shape != null:
					_shape.disabled = true
			else:
				var return_cx := spring_rest_x \
					- SPRING_FERRY_RETURN_LEFT * sweep_dir \
					+ rect.size.x * 0.5
				position.x = move_toward(position.x,
					return_cx,
					spring_speed_left * delta)
				if is_equal_approx(position.x, return_cx):
					ferry_at_far_shared = false
					_ferry_state = 0
		3:  # teleport-hide frame (respawn reset only): invisible + non-solid for one frame.
			_ferry_state = 0
			_ferry_teleport_hide = false
			ferry_at_far_shared = false
			if _shape != null:
				_shape.disabled = false
			position.x = spring_rest_x + rect.size.x * 0.5
	queue_redraw()


func _spring_glider_step(delta: float) -> void:
	# Hidden until the ferry reaches far_x; then appear at appear_x
	# and glide right to dock_x, and stay.
	match _glider_state:
		0:
			if ferry_at_far_shared:
				_spring_appear()
				_glider_state = 1
		1:
			# FIX 28 Nov 2026 (nightmare teleport bug): same
			# minf snap as the ferry — in nightmare dock_x <
			# appear_x, so the glider teleported to the dock in
			# one frame and carried the hero with it. move_toward
			# travels at glide_speed in either orientation.
			position.x = move_toward(position.x,
				spring_dock_x + rect.size.x * 0.5,
				spring_glide_speed * delta)
			if is_equal_approx(position.x, spring_dock_x + rect.size.x * 0.5):
				_glider_state = 2
		2:
			position.x = spring_dock_x + rect.size.x * 0.5
	queue_redraw()


func _spring_column_step(delta: float) -> void:
	# Slides LEFT to left_x when the hero enters the shaft (D7
	# recheck fix round 1 R-8: official trigger feet ~270 OBSERVED
	# at slide start, was 400). The code threshold is 253, not
	# 270: the probe's frame lag is +17 px (measured on the
	# baseline: threshold 400 -> observed feet 417), so a 270
	# threshold would show the slide starting at observed feet
	# ~287. The 253 threshold reproduces Lane A's observed ~270.
	# Stays LEFT for the attempt; resets RIGHT on respawn.
	if not _column_slid and player != null and player.feet_pos().y > 253.0:
		_column_slid = true
	if _column_slid:
		var target_x := spring_left_x + rect.size.x * 0.5
		# FIX 28 Nov 2026 (nightmare teleport bug): the old
		# maxf(target, x - speed*dt) snaps the column to left_x
		# in one frame in nightmare, where left_x > rest_x.
		# move_toward slides at slide_speed either way.
		position.x = move_toward(position.x, target_x,
			spring_slide_speed * delta)
	_spring_contact_step(delta)
	queue_redraw()


func _spring_hanging_step(delta: float) -> void:
	_spring_contact_step(delta)
	# Shared rack (D7 recheck fix round 1, R-1/R-2/R-3): shifts fire
	# when the AIRBORNE hero first reaches the NEXT pad's bar (its
	# base position), NOT per bounce-contact. Each pad fires once
	# per attempt (_rack_bar_passed). The per-frame step gate (24 px)
	# keeps spawn/teleport jumps from counting as "reaching" a bar:
	# real approaches move <= ~5 px/frame. The bar is the pad's base
	# left edge (normal play) or right edge (mirrored play).
	# KNOWN DEVIATION (pad-2 anomaly, 28 Nov 2026): the official
	# fires at pads 1, 3, 4 but NOT at pad 2. No velocity/rising/
	# centre gate separates pad 2 from the firing crossings, so
	# this rule fires at pads 1, 2, 3 in-game (capped at +96) —
	# one shift early. The end state (+96 latched) still matches
	# the official. (Fix round 2, 29 Nov 2026, F-7: the "~56 vs
	# ~120 px/s" crossing speeds formerly cited here were dropped
	# — no preserved raw source; the shift-table evidence stands.)
	if player != null:
		var lead := player.feet_pos().x + player.pw * 0.5 * sweep_dir
		var step := lead - _rack_prev_lead_x
		if not _rack_bar_passed and not player.is_on_floor() \
				and absf(step) <= 24.0:
			var bar := rect.position.x
			if sweep_dir < 0.0:
				bar = rect.position.x + rect.size.x
			if (_rack_prev_lead_x - bar) * sweep_dir < 0.0 \
					and (lead - bar) * sweep_dir >= 0.0:
				_rack_bar_passed = true
				rack_target_shared = minf(SPRING_RACK_MAX,
					rack_target_shared + spring_rack_step)
				# H-R1 (HYPOTHESIS ONLY): arm the return only if no
				# pad contact preceded this shift, and only if no
				# return is already scheduled.
				if not rack_ever_contacted and rack_return_at < 0.0:
					rack_return_pending = true
		_rack_prev_lead_x = lead
	# Shared rack: integrate the offset toward the target once per
	# physics frame (frame guard — four nodes would move it 4x).
	# H-R1 return: 0.60 s after an armed shift completes, the target
	# returns to 0 (the offset slides back at rack_speed).
	var frame := Engine.get_physics_frames()
	if rack_offset_frame != frame:
		rack_offset_frame = frame
		if rack_return_pending \
				and rack_offset_shared == rack_target_shared:
			rack_return_at = elapsed + SPRING_RACK_RETURN_DELAY
			rack_return_pending = false
		if rack_return_at >= 0.0 and elapsed >= rack_return_at:
			rack_target_shared = 0.0
			rack_return_at = -1.0
		if rack_offset_shared != rack_target_shared:
			rack_offset_shared = move_toward(rack_offset_shared,
				rack_target_shared, spring_rack_speed * delta)
	# All four pads ride the shared offset (sweep_dir flips it in
	# nightmare, so the rack slides left instead of right).
	position.x = start_pos.x + rack_offset_shared * sweep_dir
	queue_redraw()


func _spring_step(delta: float) -> void:
	# Door 7 spring behaviour (DESIGN-SPEC rev. 2 §8). Dispatch by
	# subtype. Platforms process BEFORE the player in tree order,
	# so a launch velocity set here gets the player's gravity
	# applied in the same frame — contact launches pre-compensate
	# (see _launch_contact, M1).
	if player == null:
		return
	# Hidden springs appear on their trigger (static/piston: the
	# hero-x passes trigger_x, directional via _trigger_fired, so
	# mirrored play works). The glider does NOT return early here —
	# its own step handles its appearance (ferry_at_far_shared),
	# so it must reach the subtype dispatch below.
	if _spring_hidden_now:
		if spring_subtype != "glider" and has_trigger and _trigger_fired():
			_spring_appear()
		if _spring_hidden_now and spring_subtype != "glider":
			return
	match spring_subtype:
		"static":
			_spring_static_step(delta)
		"piston":
			_spring_piston_step(delta)
		"ferry":
			_spring_ferry_step(delta)
		"glider":
			_spring_glider_step(delta)
		"column":
			_spring_column_step(delta)
		"hanging":
			_spring_hanging_step(delta)
	# Visual extend/retract animation (contact springs): extend
	# over ~0.1 s, retract over ~0.2 s. The pad's COLLISION stays
	# at the rest rect — the extension is visual only (C-5: the
	# extension is NOT added to the rise). The piston's physical
	# extension is _piston_ext, not this.
	if _spring_anim_t >= 0.0:
		_spring_anim_t += delta
		if _spring_anim_t < 0.1:
			_spring_ext = spring_extension * (_spring_anim_t / 0.1)
		elif _spring_anim_t < 0.3:
			_spring_ext = spring_extension * (1.0 - (_spring_anim_t - 0.1) / 0.2)
		else:
			_spring_ext = 0.0
			_spring_anim_t = -1.0
		queue_redraw()


func _draw_spring() -> void:
	# Door 7 spring visual (§8): dark-brown pad (185,85,10) with a
	# pale-yellow top highlight, on a platform-colour stem/block.
	# The pad is a separate drawn element from the stem.
	if _spring_hidden_now or _ferry_teleport_hide:
		return
	var w := rect.size.x
	var h := rect.size.y
	# Pad top in local coords: rest top (-h/2) minus the extension
	# (visual for static/hanging, physical for the piston).
	# D7 recheck fix round 1 (R-B1): for the piston the NODE already
	# moves up by _piston_ext, so the draw must NOT subtract it
	# again (old code drew the pad at rest_top - 2*ext, y236).
	var ext := _spring_ext
	if spring_subtype == "piston":
		ext = 0.0
	var pad_top := -h * 0.5 - ext
	var pad := Rect2(Vector2(-w * 0.5, pad_top), Vector2(w, h))
	# Stem/block below the pad (platform colour). Its local left
	# edge is its offset from the pad's rest left edge, so it rides
	# with the pad when the spring moves (ferry/column/rack).
	var stem_top := pad_top + h
	var stem_bottom_l := 0.0
	var stem_left := 0.0
	var stem_w := 0.0
	# F1 neck (fix round 4): narrow platform-coloured stem between
	# the pad bottom and the column body top; only the "column"
	# branch sets it. Drawn in platform colour (plat_col), NOT
	# pad colour — the old fix-round-3 pad-coloured full-width
	# neck was the F1 deviation itself.
	var neck_top := 0.0
	var neck_bottom := 0.0
	var neck_left := 0.0
	var neck_w := 0.0
	match spring_subtype:
		"static":
			stem_left = -w * 0.5 + (spring_stem_x - rect.position.x)
			stem_w = spring_stem_w
			stem_bottom_l = spring_stem_bottom - position.y
		"piston":
			# Tall column left of the pad, from the pad top down to
			# the pit floor; it grows as the piston extends.
			# D7 recheck fix round 1 (F-8): during extension the
			# column body LEADS the pad — official column top moves
			# 214->190 (360-space) while the pad moves 262->190,
			# so the lead shrinks 96->0 px (720-space) as the pad
			# rises: lead = 96*(1 - ext/144). At rest (state 0)
			# there is no lead: the column is flush with/behind
			# the P3 top and invisible above the pad (PIL probe,
			# frames-30fps t45.97-47.50: no pixels at y190-214).
			stem_left = -w * 0.5 + (spring_column_x - rect.position.x)
			stem_w = spring_column_w
			stem_bottom_l = TTuning.FLOOR_Y - position.y
			stem_top = pad_top
			if _piston_state != 0 and spring_extension > 0.0:
				var lead := 96.0 * (1.0 - _piston_ext / spring_extension)
				stem_top = pad_top - lead
		"ferry":
			stem_left = -w * 0.5 + (spring_stem_x - rect.position.x)
			stem_w = spring_stem_w
			stem_bottom_l = spring_stem_bottom - position.y
		"glider":
			# Short mount block under the pad centre (no support to
			# the pit floor).
			stem_left = -12.0
			stem_w = 24.0
			stem_bottom_l = stem_top + 28.0
		"column":
			stem_left = -w * 0.5 + (spring_column_x - rect.position.x)
			stem_w = spring_column_w
			stem_bottom_l = TTuning.FLOOR_Y - position.y
			# D7 recheck fix round 4 (F1): the column body starts at
			# spring_column_top (532), 4 px below the pad bottom
			# (528). The 4 px strip between pad bottom and body top
			# is a NARROW platform-coloured stem, 10 px wide
			# (720-space = the official's 5 px stem at 360-space),
			# centred on the column, with background beside it —
			# the official has a thin stem in yellow, NOT a solid
			# dark-brown band (pass-3 Skeptic F1; the fix-round-3
			# full-width pad-coloured neck is refuted by the
			# official itself). The body's silhouette top is y266
			# (360-space) = 532; y268 = 536 remains the flat-region
			# top (first uniformly-platform row). The 2-row bevel
			# shading at y266-267 is NOT reproduced (flat platform
			# instead) — accepted sub-threshold shade detail.
			# Collision UNCHANGED (draw-only): the pad rect is the
			# only collision; column_top feeds this draw only.
			if spring_column_top > 0.0:
				stem_top = spring_column_top - position.y
				neck_left = stem_left + (stem_w - 10.0) * 0.5
				neck_w = 10.0
				neck_top = pad_top + h
				neck_bottom = stem_top
		"hanging":
			stem_left = -w * 0.5 + (spring_block_x - rect.position.x)
			stem_w = spring_block_w
			stem_bottom_l = spring_block_bottom - position.y
	if stem_w > 0.0 and stem_bottom_l > stem_top:
		draw_rect(Rect2(Vector2(stem_left, stem_top),
			Vector2(stem_w, stem_bottom_l - stem_top)), plat_col)
	if neck_w > 0.0 and neck_bottom > neck_top:
		draw_rect(Rect2(Vector2(neck_left, neck_top),
			Vector2(neck_w, neck_bottom - neck_top)), plat_col)
	draw_rect(pad, SPRING_PAD_COL)
	draw_rect(Rect2(Vector2(pad.position.x, pad.position.y),
		Vector2(w, 2.0)), SPRING_HILITE_COL)


# Door 15 D15 (02 Dec 2026, fix round): pillar_retract motion.
# Trigger (MODEL hero-position law, DESIGN-SPEC rev. 4.1 §6 D):
# P1 (feet_max form): cx <= trigger_x AND feet <= feet_max -- the
# falling re-entry. P2/P3/P4 (feet_y form): cx past trigger_x in
# `dir` while STANDING on the named bar (|feet - feet_y| <= 6, on
# floor, cx inside feet_span). On fire the segment retracts upward
# (top stays y432, bottom rises to y432) over duration_s (~300
# px/s), latched until reset_state. The node centre rises by half
# the shrunk amount so the live rect stays top-anchored; _live_rect
# drives both the draw and live_rect().
func _retract_step(delta: float) -> void:
	if not retract_fired:
		if player != null and is_instance_valid(player):
			var cx: float = player.feet_pos().x
			var feet: float = player.feet_pos().y
			var dir_ok := (cx <= retract_trigger_x) if retract_dir == "<=" else (cx >= retract_trigger_x)
			var feet_ok := false
			if retract_feet_max >= 0.0:
				feet_ok = feet <= retract_feet_max
			elif retract_feet_y >= 0.0:
				feet_ok = player.is_on_floor() and absf(feet - retract_feet_y) <= 6.0 \
					and (retract_feet_span.x < 0.0 or (cx >= retract_feet_span.x and cx <= retract_feet_span.y))
			if dir_ok and feet_ok:
				retract_fired = true
				_retract_t = 0.0
	if retract_fired and _retract_t < retract_duration_s:
		_retract_t = minf(_retract_t + delta, retract_duration_s)
		var p := _retract_t / retract_duration_s
		var full_h := rect.size.y
		var new_h := full_h * (1.0 - p)
		position.y = start_pos.y - full_h * p * 0.5
		_live_rect = Rect2(rect.position.x, rect.position.y, rect.size.x, new_h)
		if _shape != null:
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(rect.size.x, maxf(new_h, 0.0))
			_shape.disabled = new_h < 1.0
		queue_redraw()


func _physics_process(delta: float) -> void:
	elapsed += delta
	# Door 8: appears_when (solid + warp) -- a pending appear
	# completes after WARP_APPEAR_DELAY, even during death-hold
	# (the runtime polls the trigger while the hero is dead, so the
	# L039 lower warp/block can first appear after the hero's death).
	if _appear_pending and _appear_at >= 0.0 and elapsed >= _appear_at:
		_appear_pending = false
		_appear_hidden = false
		if _shape != null:
			_shape.disabled = false
		queue_redraw()
	# Door 8: collapse-on-pass (solid, L039 corridor).
	if collapse_on_pass:
		_d8_collapse_step(delta)
	# Door 8 D8-15: L038 mid-bar retraction (solid, upper slab).
	if _d8_38_retract_bar:
		_d8_38_step(delta)
	# Door 9 D9-26: L043 sliding panel (solid, bottom floor).
	if _d9_43_panel:
		_d9_43_panel_step(delta)
	# Door 18 D18-1: the L089 rest pedestal retracts to zero width
	# after the door teleports (driven by the runtime via
	# start_pedestal_retract).
	if _ped_retracting:
		_pedestal_step(delta)
	# Door 13 D13: drop_bar cycle + nub318 episodic hide (both
	# run every frame; the drop_bar owns its own position/shape,
	# the nub only its hidden flag).
	if kind == "drop_bar":
		_drop_step(delta)
	if _d13_nub318:
		_d13_nub_step()
	# Door 13 fix1: notch2 episodic fade (L061 only).
	if _d13_notch2:
		_d13_notch2_step(delta)
	if kind == "warp":
		_warp_step(delta)
		return
	if sharp_group != "":
		# Door 29: runtime owns group state; mirror to collision.
		if solid_now != sharp_solid:
			solid_now = sharp_solid
			if _shape != null:
				_shape.disabled = not sharp_solid
			queue_redraw()
		return
	if sharp_segment:
		return  # Door 29: runtime owns the bar-4 segment
	if escape_prox:
		# Door 30: runtime owns proximity state; mirror it.
		if solid_now != escape_solid:
			solid_now = escape_solid
			if _shape != null:
				_shape.disabled = not escape_solid
			queue_redraw()
		return
	if kind == "scale":
		return  # Door 9: a scale node is inert -- the runtime polls
		# scale_live_rect() for overlap and owns the hero's size.
	if kind == "visual":
		if has_lift_notch:
			# Recheck fix round 2 (V-1): the L105 notch animates
			# from the lift's docked state (runtime-set).
			_d21_notch_step(delta)
		if has_top_notch:
			# Recheck fix round 3 (R2-A4): the L105 top notch
			# snaps full/stub from the lift's live top
			# (runtime-set _d21_top_notch_short).
			_d21_top_notch_step(delta)
		if anim != "":
			if slide_solid and anim == "slide" and slide_period > 0.0:
				_slide_clock_step(delta)
			else:
				_anim_step(delta)
		return  # schema v4: no collision, no behaviour (slide_solid excepted)
	if kind == "collapsing":
		_collapse_step(delta)
		return
	if kind == "pillar_retract":
		_retract_step(delta)
		return
	if kind == "piston":
		_piston_step()
		return
	if kind == "gap_filler":
		_gap_step(delta)
		return
	if kind == "elevator":
		_elevator_step(delta)
		return
	if kind == "thinning":
		_thin_step(delta)
		return
	if kind == "crate":
		_crate_step(delta)
		return
	if kind == "rise_slab":
		_rise_slab_step(delta)
		return
	if kind == "slide_slab":
		_slide_slab_step(delta)
		return
	if kind == "rise_bridge":
		_rise_bridge_step(delta)
		return
	if kind == "lift":
		_lift_step(delta)
		return
	if kind == "popup":
		_popup_step(delta)
		return
	if kind == "rise_slide":
		_rise_slide_step(delta)
		return
	if kind == "pit_fill":
		_pit_fill_step(delta)
		return
	if kind == "lever_slab":
		_d20_slab_step(delta)
		return
	if kind == "lever_rotor":
		_d20_rotor_step(delta)
		return
	if kind == "lever_square":
		if d20_sq_part == "square":
			_d20_square_step(delta)
		elif d20_sq_part == "shelf":
			_d20_shelf_step(delta)
		elif d20_sq_part == "ramp":
			_d20_ramp_step(delta)
		return
	if kind == "lever_bridge":
		_d20_bridge_step(delta)
		return
	if kind == "lever_swing":
		if d20_sw_hubs_only:
			_d20_hub_step(delta)
		else:
			_d20_swing_step(delta)
		return
	if kind == "soko_disc":
		_d21_disc_step(delta)
		return
	if kind == "soko_sweep":
		_d21_sweep_step(delta)
		return
	if kind == "soko_lift":
		_d21_lift_step(delta)
		return
	if kind == "reveal_panel":
		_d21_panel_step(delta)
		return
	if kind == "key_cover":
		_kc_step(delta)
		return


	if kind == "dashed" and period <= 0.0:
		# Door 15 D15: cycle-less dashed (L075 only) -- permanently
		# OFF-frame; the frame ledges are separate always-enabled
		# one-way children. Re-assert every frame (reset_state
		# re-enables the shape generically).
		solid_now = false
		if _shape != null:
			_shape.disabled = true
		return
	if kind == "dashed" and period > 0.0:
		# D7-D2 (Door-6 recheck-fix pass 2): the pass-1 first-cycle
		# grace (+0.6 s) is REMOVED — recheck pass 2 proved it wrong
		# for D (the official's first cycle is NOT longer; it is
		# preceded by a distinct startup sequence). The load flash
		# (all solid < 0.6 s) STAYS: it is part of D's startup
		# (flash 0-0.6, all off 0.6-1.3). A dashed platform with
		# startup fields uses its two explicit pre-steady windows
		# until startup_end, then the plain phase formula. Pass 3:
		# startup_end = 20.7 (the last cycle-0 off), so the plain
		# formula is continuous there for every cell — c0/c1 off,
		# c3 on, c4 off at 20.7 in both branches; c2's plain window
		# [17.6, 21.1) shows only its [20.7, 21.1) tail (the windows
		# branch masks the rest). No official trace exists past
		# dt ~17 to confirm the tail (the official's first attempt
		# died ~16-17 s; the [20.0, 20.7) on in the video is a reload
		# flash, not a timer window) — recorded in the pass-3 report,
		# not hidden. A dashed
		# platform with first_period/first_on_bonus (E steps) runs
		# its first cycle long (9.4 s) with +0.5 s on-windows, then
		# the steady cycles — whose phase is relative to
		# first_period (the steady cycle starts when the first cycle
		# ENDS, not at elapsed == period; without the shift the
		# cycle-2 on-window is 1.7 s instead of 2.7 s — caught by
		# the gx_motion probe, 28 Nov 2026). Both are pure cycle-1
		# deviations; the checker/autopilot plain model stays valid
		# as the conservative steady-state model.
		var plain_cyc := fposmod(elapsed - phase, period)
		var plain_solid := plain_cyc < on_time
		if d25_first_on_time > 0.0 and _d25_dashed_first_cycle:
			# Door 25 D25 (L125 left square): the first cycle
			# after level load is ON for first_on_time (6.50 s,
			# MEASURED). Once elapsed passes it the flag clears
			# forever and the plain formula runs (ON 2.67 s per
			# 13.0 s period, MODEL). The load flash (elapsed <
			# 0.6) is subsumed: the square is solid throughout
			# the first cycle.
			if elapsed < d25_first_on_time:
				solid_now = true
			else:
				_d25_dashed_first_cycle = false
				solid_now = elapsed < 0.6 or plain_solid
		elif startup_end >= 0.0 and elapsed < startup_end:
			solid_now = elapsed < 0.6 \
				or (elapsed >= startup_on1 and elapsed < startup_on2) \
				or (elapsed >= cycle0_on1 and elapsed < cycle0_on2)
		elif first_period > 0.0 and elapsed < first_period:
			solid_now = elapsed < 0.6 \
				or fposmod(elapsed - phase, first_period) < on_time + first_on_bonus
		elif first_period > 0.0:
			solid_now = elapsed < 0.6 \
				or fposmod(elapsed - first_period - phase, period) < on_time
		else:
			solid_now = elapsed < 0.6 or plain_solid
		_shape.disabled = not solid_now
		queue_redraw()
	elif kind == "falling" or kind == "tilting":
		if not falling:
			# Door 13 D13: approach trigger (L061 only) -- fires
			# when the hero falls toward the platform, feet within
			# trigger_above_px above the top, centre-x over the
			# span, with NO stand. Checked before the stand test:
			# the hero never stands on this platform (0 stands in
			# any official attempt).
			if trigger_above_px > 0.0 and _player_approaching():
				falling = true
			elif _player_standing():
				stand_timer += delta
				if stand_timer >= stand_time:
					falling = true
			else:
				stand_timer = 0.0
		if falling:
			if trigger_above_px > 0.0:
				# Door 13 D13: an approach-triggered fall
				# accelerates under frozen gravity (the measured
				# fall is accelerating, not the constant sink).
				# D14 fix-round 1 (M-18): clamp the fall far below
				# the frame (y 2000) — the section never resets
				# until a level retry, but its y must stay bounded
				# (was 3,824,606 at t=60 with no floor or reset).
				if position.y < 2000.0:
					_fall_vy += gravity * delta
					position.y = minf(position.y + _fall_vy * delta, 2000.0)
			else:
				# Fix 2 (phone verdict): constant sink DOWN at sink_rate —
				# no acceleration, no gravity fall. The floor stays visible
				# the whole way down and is gone only once it has sunk
				# below the play area; it never blinks out and back.
				# Default 160 px/s; R-5 lets one platform sink faster
				# (L018: 600 px/s, still a fully visible descent).
				# Door 18 D18-DATA-7: the L086 P2 stops sinking at
				# sink_stop_y 376 (6 px above the playfield bottom)
				# and stays solid there.
				if not _sink_stopped:
					position.y += sink_rate * delta
					if sink_stop_y >= 0.0 and position.y - rect.size.y * 0.5 >= sink_stop_y:
						position.y = sink_stop_y + rect.size.y * 0.5
						_sink_stopped = true
			if kind == "tilting":
				rotation += delta * 0.9
			# Disable collision once the platform top has fallen past
			# the fall-death line (the player is already dead by
			# then); v2 used 660.0 against the old 640 death line.
			if position.y - rect.size.y * 0.5 > TTuning.FALL_DEATH_Y:
				_shape.disabled = true
			queue_redraw()
	elif kind == "moving" and period > 0.0:
		if has_trigger:
			_move_step(delta)
		elif move_mode == "oneway":
			_oneway_step(delta)
		elif move_mode == "conveyor":
			_conveyor_step(delta)
	elif kind == "proximity_slide":
		_prox_step(delta)
	elif kind == "spring":
		_spring_step(delta)


# Door 8: collapse-on-pass (solid, L039 corridor). Latch when the
# hero's centre first passes the segment's edge IN HIS DIRECTION OF
# TRAVEL — right edge moving right, left edge moving left (nightmare:
# the hero spawns right and walks left, so the old right-edge-only
# latch fired every segment in frame 1 and the floor vanished).
# The direction is the hero's last nonzero velocity.x sign (0 =
# unknown yet — no latch before the hero first moves); drop after
# WARP_COLLAPSE_LAG; sink at WARP_COLLAPSE_SINK. The segment stays
# SOLID while it sinks, so a hero standing on it when it drops
# RIDES it down at the sink rate (300 px/s) — official win attempt:
# seg8 sinks at exactly 5 px/frame @30fps and the hero's feet track
# it, arriving at the lower block (6th touch + 61 frames @30fps)
# 5.3 frames AFTER the block appears (6th + 55.7). The earlier
# shape-disable at drop start ("so the hero free-falls instead of
# riding it down") was WRONG vs the video: the free-falling hero
# reaches block height 6 frames @60fps BEFORE the block appears
# and dies — L039 was unwinnable. A hero who falls onto an
# already-dropped segment lands on it and rides it down to the
# bottom (death either way: no floor below except the lower block
# at x528-624). The segment keeps sinking visibly as debris; the
# hero is left standing on the lower block when the segment sinks
# past y580 (block top). collapse_on_pass is L039-only.
# HEIGHT GATE (fix round, 29 Nov 2026, Lane R2, cycle 3): the latch
# fires ONLY while the hero is at corridor level — his FEET (via
# player.feet_pos(), i.e. centre + ph/2 = centre + 19.5; ph = 39 in
# player.gd, global_position is the centre) must be at or above the
# segment's bottom (rect.end.y) plus a small landing-snap tolerance
# (WARP_COLLAPSE_HEIGHT_TOL). Without it, walking left on the lower
# block 240 px below the corridor (feet ~580 vs segment bottom 388)
# latched segment 9 on its left edge and dropped it 1.3 s later,
# killing the hero 0.23 s after the lower-warp exit. The band is
# derived from the segment's own rect — no hardcoded level/segment
# numbers. A hero jumping on the corridor (feet up to ~57 px above
# the floor) and a hero walking the corridor in nightmare (feet
# ~340) both still latch; a hero below the corridor never does.
const WARP_COLLAPSE_HEIGHT_TOL := 8.0
func _d8_collapse_step(delta: float) -> void:
	if not _collapse_latched and player != null:
		if player.velocity.x != 0.0:
			_collapse_travel_dir = signf(player.velocity.x)
		var feet_y := player.feet_pos().y
		var at_corridor_level := feet_y <= rect.end.y + WARP_COLLAPSE_HEIGHT_TOL
		if at_corridor_level and _collapse_travel_dir > 0.0 and player.global_position.x > rect.end.x:
			_collapse_latched = true
			_collapse_drop_at = elapsed + WARP_COLLAPSE_LAG
		elif at_corridor_level and _collapse_travel_dir < 0.0 and player.global_position.x < rect.position.x:
			_collapse_latched = true
			_collapse_drop_at = elapsed + WARP_COLLAPSE_LAG
	if _collapse_latched and not _collapse_dropped and _collapse_drop_at >= 0.0 and elapsed >= _collapse_drop_at:
		_collapse_dropped = true
		# Fix round 1 (F-4c, 29 Nov 2026): the shape stays ENABLED
		# while the segment sinks — a standing hero rides it down
		# at WARP_COLLAPSE_SINK (official win attempt, see the
		# header comment). Disabling it here made the hero
		# free-fall and die before the lower block appeared.
	if _collapse_dropped:
		_collapse_sink += WARP_COLLAPSE_SINK * delta
		position.y = start_pos.y + _collapse_sink
		queue_redraw()


# Door 8 D8-15: L038 mid-bar retraction (solid, upper slab). The
# trigger is the hero's centre-x CROSSING the trigger line (473
# normal; 1280 - 473 = 807 mirrored — the bar's rest left is 4
# normal, 656 mirrored) in either direction; the crossing test uses
# the previous frame's hero x, so a hero placed past the line
# without crossing it does not fire it. Once triggered, the
# block-side edge sweeps in 50 px over D8_38_RETRACT_TIME (5 frames
# @30 fps): normal left edge fixed, right edge 624 -> 574;
# mirrored right edge fixed, left edge 656 -> 704. The collision
# shape follows the live span (same stationary-body / moving-shape
# technique as _slide_clock_step); the draw follows it too.
func _d8_38_step(delta: float) -> void:
	if player == null:
		return
	var hx := player.global_position.x
	if not _d8_38_triggered:
		if _d8_38_prev_hero_x >= 0.0 and hx != _d8_38_prev_hero_x:
			var trig := D8_38_RETRACT_TRIGGER_X if rect.position.x < 100.0 \
				else 1280.0 - D8_38_RETRACT_TRIGGER_X
			if (_d8_38_prev_hero_x - trig) * (hx - trig) <= 0.0:
				_d8_38_triggered = true
				# Fix round 1 (F-11): backdate t0 one frame so the
				# first 5 px step lands in the detection frame
				# itself (the old code set t0 = elapsed and
				# returned here, so the first visible move came
				# 2 frames @60 fps late, hero cx 484 vs the
				# official 467-479 trigger band).
				_d8_38_t0 = elapsed - delta
		_d8_38_prev_hero_x = hx
		if not _d8_38_triggered:
			return
	if _d8_38_t0 < 0.0:
		return
	var u := clampf((elapsed - _d8_38_t0) / D8_38_RETRACT_TIME, 0.0, 1.0)
	var shrink := D8_38_RETRACT_PX * u
	_d8_38_w = rect.size.x - shrink
	# Anchor the far edge: left edge fixed in normal play, right
	# edge fixed in mirrored play; the block-side edge sweeps in.
	if rect.position.x < 100.0:
		_d8_38_left = rect.position.x
	else:
		_d8_38_left = rect.position.x + shrink
	_apply_d8_38_shape()
	queue_redraw()


func _apply_d8_38_shape() -> void:
	if not _d8_38_retract_bar:
		return
	if _shape != null:
		_shape.position = Vector2(_d8_38_left + _d8_38_w * 0.5 - start_pos.x, 0.0)
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = Vector2(_d8_38_w, rect.size.y)


# Door 9 D9-26: L043 sliding panel cycle. Clock-driven after every
# respawn: EXTENDED (pit closed, left edge flush with the left floor
# piece) for D9_43_PANEL_EXTENDED_S -> REST (the data rect, 10 px pit)
# for D9_43_PANEL_REST_S -> retract at D9_43_PANEL_RETRACT_SPEED to
# RETRACTED (gap x168-263 in 360-space) -> latched until respawn.
# The far edge stays fixed (right edge normal, left edge mirrored).
func _d9_43_panel_step(delta: float) -> void:
	if _d9_43_state == 0:
		if elapsed >= D9_43_PANEL_EXTENDED_S:
			_d9_43_state = 1
			_d9_43_to_rest()
	elif _d9_43_state == 1:
		if elapsed >= D9_43_PANEL_EXTENDED_S + D9_43_PANEL_REST_S:
			_d9_43_state = 2
	elif _d9_43_state == 2:
		var step := D9_43_PANEL_RETRACT_SPEED * delta
		if rect.position.x == 356.0:
			# Normal: left edge sweeps right, right edge fixed 1054.
			_d9_43_left = minf(_d9_43_left + step, 530.0)
			_d9_43_w = 1054.0 - _d9_43_left
			if _d9_43_left >= 530.0:
				_d9_43_state = 3
		else:
			# Mirrored: right edge sweeps left, left edge fixed 226.
			var right := _d9_43_left + _d9_43_w
			right = maxf(right - step, 750.0)
			_d9_43_w = right - _d9_43_left
			if right <= 750.0:
				_d9_43_state = 3
		_apply_d9_43_shape()
		queue_redraw()


func _d9_43_to_rest() -> void:
	if rect.position.x == 356.0:
		_d9_43_left = 356.0
		_d9_43_w = 698.0
	else:
		_d9_43_left = 226.0
		_d9_43_w = 698.0
	_apply_d9_43_shape()
	queue_redraw()


func _apply_d9_43_shape() -> void:
	if not _d9_43_panel:
		return
	if _shape != null:
		_shape.position = Vector2(_d9_43_left + _d9_43_w * 0.5 - start_pos.x, 0.0)
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = Vector2(_d9_43_w, rect.size.y)


# Live rect of this platform in world space: the drawn/collision
# span right now (the D8-15 bar shrinks; collapse segments sink
# with position). Drivers (crossing probe, autopilot) should read
# this, not the data rect, for the retracting bar.
# Door 20 D20-1 (05 Dec 2026): lever step functions + helpers.
# The live rect of a rotating lever is the rotated AABB of its
# current rect (the autopilot / crossing probe read it).
func _d20_aabb_of_rotated(corners: Array, pivot: Vector2, angle_deg: float) -> Rect2:
	var r := deg_to_rad(angle_deg)
	var c := cos(r)
	var s := sin(r)
	var min_x := INF
	var min_y := INF
	var max_x := -INF
	var max_y := -INF
	for corner in corners:
		var local: Vector2 = corner
		var wx := pivot.x + local.x * c - local.y * s
		var wy := pivot.y + local.x * s + local.y * c
		min_x = minf(min_x, wx)
		min_y = minf(min_y, wy)
		max_x = maxf(max_x, wx)
		max_y = maxf(max_y, wy)
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


# Whether the hero is standing on a rotated bar's top edge
# (local t = -half_w, within 5 px; local s within the bar).
func _d20_standing_on_edge(pivot: Vector2, angle_deg: float, half_len: float, half_w: float) -> bool:
	if player == null:
		return false
	if not player.is_on_floor():
		return false
	var feet := player.feet_pos()
	var r := deg_to_rad(angle_deg)
	var c := cos(r)
	var s := sin(r)
	var dx := feet.x - pivot.x
	var dy := feet.y - pivot.y
	var local_s := dx * c + dy * s
	var local_t := -dx * s + dy * c
	if absf(local_t + half_w) > 5.0:
		return false
	return local_s >= -half_len and local_s <= half_len


# The lever standing check (the generic _player_standing uses
# the axis-aligned rect, which is wrong for the rotating levers).
func _d20_standing() -> bool:
	if player == null:
		return false
	if not player.is_on_floor():
		return false
	if kind == "lever_rotor":
		return _d20_standing_on_edge(d20_rotor_pivot, _d20_rotor_angle, d20_rotor_bar_len * 0.5, d20_rotor_bar_w * 0.5)
	if kind == "lever_square":
		if d20_sq_part == "square":
			return _d20_standing_on_edge(d20_sq_centre, _d20_sq_angle, d20_sq_side * 0.5, d20_sq_side * 0.5)
		if d20_sq_part == "shelf":
			var feet := player.feet_pos()
			var sr := _live_rect if _live_rect.size.x > 0.0 else Rect2(rect.position, rect.size)
			return absf(feet.y - 384.0) <= 5.0 and feet.x >= sr.position.x and feet.x <= sr.end.x
		if d20_sq_part == "ramp":
			return _d20_standing_on_edge(_d20_sq_ramp_pos, _d20_sq_ramp_cur, _d20_sq_ramp_len * 0.5, d20_sq_ramp_thickness * 0.5)
		return false
	if kind == "lever_bridge":
		var feet2 := player.feet_pos()
		return absf(feet2.y - (position.y - rect.size.y * 0.5)) <= 5.0 and feet2.x >= position.x - 24.0 and feet2.x <= position.x + 24.0
	if kind == "lever_swing":
		if d20_sw_hubs_only:
			return false
		return _d20_standing_on_edge(position, _d20_sw_tilt, d20_sw_bar_len * 0.5, d20_sw_bar_w * 0.5)
	return false


func _d20_slab_corners() -> Array:
	var lo := -d20_slab_tail
	var hi := d20_slab_length
	if d20_slab_mirrored:
		lo = -d20_slab_length
		hi = d20_slab_tail
	var hw := d20_slab_thickness * 0.5
	return [Vector2(lo, -hw), Vector2(hi, -hw), Vector2(hi, hw), Vector2(lo, hw)]


func _d20_slab_step(delta: float) -> void:
	var end_deg := d20_slab_rest_deg + d20_slab_sweep_deg if not d20_slab_mirrored else d20_slab_rest_deg - d20_slab_sweep_deg
	if _d20_slab_state == 0:
		_d20_slab_t += delta
		var rest_dur := d20_slab_first_rest_s if _d20_slab_first else d20_slab_rest_s
		if _d20_slab_t >= rest_dur:
			_d20_slab_state = 1
			_d20_slab_t = 0.0
			_d20_slab_first = false
	elif _d20_slab_state == 1:
		# D20-FIX1 (05 Dec 2026): the sweep uses omega's sign
		# directly -- the mirror NEGATES omega (25.1 -> -25.1),
		# so a direction multiplier here DOUBLE-negates it and
		# the mirrored slab sweeps the WRONG way (+25.1 deg/s
		# instead of -25.1, proven by debug_l096.gd: the NM
		# angle rose to +88.6 deg instead of falling to -198).
		# The rotor / square steps already use omega directly.
		_d20_slab_angle += d20_slab_omega * delta
		if (not d20_slab_mirrored and _d20_slab_angle >= end_deg) or (d20_slab_mirrored and _d20_slab_angle <= end_deg):
			_d20_slab_angle = end_deg
			_d20_slab_state = 2
			_d20_slab_t = 0.0
	elif _d20_slab_state == 2:
		# Door 20 fix round 1 (F-M4): the return is a SNAP to
		# vertical in ONE frame (spec `speed_profile:
		# constant_then_snap`, cycle ~5.20 s) -- the video proves
		# it (+18 deg -> -90 deg within 0.07-0.1 s). The old
		# 4.30 s return sweep at -omega is refuted; its comment
		# ("the official never shows it") was wrong. The snap
		# lands the same frame the sweep ends, so the crush
		# timing (during the sweep-up, t ~= 5.15 s) is unchanged.
		_d20_slab_angle = d20_slab_rest_deg
		_d20_slab_state = 0
		_d20_slab_t = 0.0
	rotation = deg_to_rad(_d20_slab_angle)
	queue_redraw()


func _d20_rotor_step(delta: float) -> void:
	if _d20_rotor_state == 0:
		if _d20_standing_on_edge(d20_rotor_pivot, _d20_rotor_angle, d20_rotor_bar_len * 0.5, d20_rotor_bar_w * 0.5):
			_d20_rotor_state = 1
			_d20_rotor_t = 0.0
	elif _d20_rotor_state == 1:
		_d20_rotor_t += delta
		if _d20_rotor_t >= d20_rotor_delay_s:
			_d20_rotor_state = 2
			_d20_rotor_t = 0.0
	elif _d20_rotor_state == 2:
		_d20_rotor_t += delta
		var f := clampf(_d20_rotor_t / maxf(d20_rotor_ramp_s, 0.001), 0.0, 1.0)
		_d20_rotor_omega_now = d20_rotor_omega * f
		_d20_rotor_angle += _d20_rotor_omega_now * delta
		if f >= 1.0:
			_d20_rotor_state = 3
	elif _d20_rotor_state == 3:
		_d20_rotor_angle += d20_rotor_omega * delta
	rotation = deg_to_rad(_d20_rotor_angle)
	queue_redraw()


func _d20_square_step(delta: float) -> void:
	if _d20_sq_state == 0:
		if _d20_standing_on_edge(d20_sq_centre, _d20_sq_angle, d20_sq_side * 0.5, d20_sq_side * 0.5):
			_d20_sq_state = 1
			_d20_sq_t = 0.0
	elif _d20_sq_state == 1:
		_d20_sq_t += delta
		if _d20_sq_t >= d20_sq_delay_s:
			_d20_sq_state = 2
			_d20_sq_t = 0.0
			_d20_sq_extremum = 0
	elif _d20_sq_state == 2:
		_d20_sq_t += delta
		var keys: Array = [[0.0, 0.0]]
		for e in d20_sq_extrema:
			keys.append(e)
		var last_t := float(keys[keys.size() - 1][1])
		if _d20_sq_t >= last_t:
			_d20_sq_angle = float(keys[keys.size() - 1][0])
			_d20_sq_state = 3
			_d20_sq_t = 0.0
		else:
			for i in range(keys.size() - 1):
				var t0 := float(keys[i][1])
				var t1 := float(keys[i + 1][1])
				if _d20_sq_t >= t0 and _d20_sq_t < t1:
					var a0 := float(keys[i][0])
					var a1 := float(keys[i + 1][0])
					var f := (_d20_sq_t - t0) / maxf(t1 - t0, 0.001)
					_d20_sq_angle = a0 + (a1 - a0) * f
					break
	elif _d20_sq_state == 3:
		_d20_sq_angle += d20_sq_final_spin * delta
	elif _d20_sq_state == 4:
		var a := fposmod(_d20_sq_angle + 180.0, 360.0) - 180.0
		if absf(a) <= d20_sq_reset_speed * delta:
			_d20_sq_angle = 0.0
			_d20_sq_state = 0
			_d20_sq_t = 0.0
		else:
			_d20_sq_angle = a - signf(a) * d20_sq_reset_speed * delta
	rotation = deg_to_rad(_d20_sq_angle)
	# D20-BOOST: the surface vertical velocity at the hero's
	# feet, for the exit-hop boost. omega (rad/s) is the angle
	# change this frame; the tangential velocity of a point at
	# offset r from the centre is omega * (-r.y, r.x), so the
	# vertical component is omega * r.x. During the
	# counterclockwise spin (omega < 0) a hero right of the
	# centre (r.x > 0) is carried UP (negative vy). Only set
	# while the hero stands on this square; zero otherwise
	# (so a jump from elsewhere gets no boost).
	if delta > 0.0:
		var omega := deg_to_rad(_d20_sq_angle - _d20_sq_prev_angle) / delta
		_d20_sq_prev_angle = _d20_sq_angle
		if kind == "lever_square" and d20_sq_part == "square" and player != null and _d20_standing():
			var rx := player.feet_pos().x - position.x
			var ry := player.feet_pos().y - position.y
			d20_surface_vy = omega * rx
			d20_surface_vx = -omega * ry
		else:
			d20_surface_vy = 0.0
			d20_surface_vx = 0.0
	queue_redraw()


func _d20_shelf_step(delta: float) -> void:
	# Rev. 3.1 (SF1 / DATA-13): the shelf starts start_delay_s AFTER
	# the square starts ROCKING (square state >= 2), i.e. at the first
	# rocking extremum — NOT at the square trigger (step-on, state 1).
	# The timer accumulates only while the square is rocking-or-later,
	# so it measures time since rocking start; it resets with the shelf
	# on respawn (see the shelf reset branch).
	if not _d20_sq_shelf_started:
		if _d20_sq_square_node != null and _d20_sq_square_node.d20_live_state() >= 2:
			_d20_sq_shelf_t += delta
			if _d20_sq_shelf_t >= d20_sq_shelf_start_delay_s:
				_d20_sq_shelf_started = true
	if not _d20_sq_shelf_started:
		return
	# The shelf extends LEFT from the right mass (normal) or
	# RIGHT from the left mass (nightmare mirror, rest rect at
	# x2). The direction is read from the rest rect, so no new
	# data field is needed; the cap is max_left (normal) or
	# 1280 - max_left (mirrored, the right edge).
	if rect.position.x > 640.0:
		if _d20_sq_shelf_left > d20_sq_shelf_max_left:
			_d20_sq_shelf_left = maxf(_d20_sq_shelf_left - d20_sq_shelf_extend_v * delta, d20_sq_shelf_max_left)
			var w := 1278.0 - _d20_sq_shelf_left
			position = Vector2(_d20_sq_shelf_left + w * 0.5, rect.position.y + rect.size.y * 0.5)
			_live_rect = Rect2(_d20_sq_shelf_left, rect.position.y, w, rect.size.y)
			if _shape != null and _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(w, rect.size.y)
			queue_redraw()
	else:
		var cap_right := 1280.0 - d20_sq_shelf_max_left
		if _d20_sq_shelf_right < cap_right:
			_d20_sq_shelf_right = minf(_d20_sq_shelf_right + d20_sq_shelf_extend_v * delta, cap_right)
			var w2 := _d20_sq_shelf_right - 2.0
			position = Vector2(2.0 + w2 * 0.5, rect.position.y + rect.size.y * 0.5)
			_live_rect = Rect2(2.0, rect.position.y, w2, rect.size.y)
			if _shape != null and _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(w2, rect.size.y)
			queue_redraw()


func _d20_apply_ramp_geometry() -> void:
	# Door 20 fix round 1 (F-LA2) + cycle 2c: PIVOT ORIGIN, mirroring
	# the slab (which sits AT its pivot and rotates about it). The
	# node NEVER moves -- it sits at `from` for its whole life, set
	# once in setup -- and only `rotation` animates (a direct set,
	# proven for the rotor/slab/swing). The shape and the draw rect
	# are offset from the pivot along local +x (flipped by ext in
	# NM), so the bar rotates rigidly about its left end with no
	# telescoping. This drops the cycle-2 centre-origin design,
	# which fought the AnimatableBody2D sync_to_physics transform
	# sync: with a moving centre, deferred position moved but the
	# direct rotation stuck at 0 (cycle 2), and deferring rotation
	# as well stuck the position at the data-rect centre (cycle 2b).
	# _d20_sq_ramp_pos stays as the AUTHORITATIVE bar centre (for
	# the standing check, which wants the centre, not the pivot).
	var ang := deg_to_rad(_d20_sq_ramp_cur)
	var dir := Vector2(cos(ang), sin(ang)) * _d20_sq_ramp_ext
	_d20_sq_ramp_pos = d20_sq_ramp_from + dir * (_d20_sq_ramp_len * 0.5)
	if _shape != null and _shape.shape is RectangleShape2D:
		(_shape.shape as RectangleShape2D).size = Vector2(_d20_sq_ramp_len, d20_sq_ramp_thickness)
		_shape.position = Vector2(_d20_sq_ramp_ext * _d20_sq_ramp_len * 0.5, 0.0)
	var hw := d20_sq_ramp_thickness * 0.5
	var x1 := _d20_sq_ramp_ext * _d20_sq_ramp_len
	_live_rect = _d20_aabb_of_rotated([Vector2(0.0, -hw), Vector2(x1, -hw), Vector2(x1, hw), Vector2(0.0, hw)], d20_sq_ramp_from, _d20_sq_ramp_cur)
	rotation = deg_to_rad(_d20_sq_ramp_cur)


func _d20_ramp_step(delta: float) -> void:
	# Door 20 fix round 1 (F-LA2): rigid rotation, not extension.
	# 0 present at rest (horizontal, solid) -- the trigger only
	# starts the rotation; 1 rotating to rotate_to_deg at
	# rotate_speed_deg_s; 2 held there; 3 retracting (rotate back
	# to 0 after retract_delay_s); 4 spent (present, no re-trigger
	# until a respawn reset -- the hero is already past it).
	if _d20_sq_ramp_state == 0:
		if player != null and player.feet_pos().x >= d20_sq_ramp_trigger_cx:
			_d20_sq_ramp_state = 1
			_d20_sq_ramp_t = 0.0
	elif _d20_sq_ramp_state == 1:
		var dir1 := signf(d20_sq_ramp_rotate_to - _d20_sq_ramp_cur)
		_d20_sq_ramp_cur += dir1 * d20_sq_ramp_rotate_speed * delta
		if (dir1 > 0.0 and _d20_sq_ramp_cur >= d20_sq_ramp_rotate_to) or (dir1 < 0.0 and _d20_sq_ramp_cur <= d20_sq_ramp_rotate_to) or dir1 == 0.0:
			_d20_sq_ramp_cur = d20_sq_ramp_rotate_to
			_d20_sq_ramp_state = 2
			_d20_sq_ramp_t = 0.0
		_d20_apply_ramp_geometry()
	elif _d20_sq_ramp_state == 2:
		if _d20_sq_square_node != null and _d20_sq_square_node.d20_square_triggered():
			_d20_sq_ramp_state = 3
			_d20_sq_ramp_t = 0.0
	elif _d20_sq_ramp_state == 3:
		_d20_sq_ramp_t += delta
		if _d20_sq_ramp_t >= d20_sq_ramp_retract_delay_s:
			var dir3 := signf(0.0 - _d20_sq_ramp_cur)
			_d20_sq_ramp_cur += dir3 * d20_sq_ramp_rotate_speed * delta
			if (dir3 > 0.0 and _d20_sq_ramp_cur >= 0.0) or (dir3 < 0.0 and _d20_sq_ramp_cur <= 0.0) or dir3 == 0.0:
				_d20_sq_ramp_cur = 0.0
				_d20_sq_ramp_state = 4
			_d20_apply_ramp_geometry()
	queue_redraw()

func _d20_bridge_step(delta: float) -> void:
	if _d20_br_state == 0:
		if player != null:
			var cx := player.feet_pos().x
			if _d20_br_prev_hero_cx >= 0.0:
				# D20-FIX18 (fix cycle 2, 05 Dec 2026): the trigger
				# MUST respect d20_br_trigger_dir. The original code
				# hardcoded moving_left, so in NM (dir "right") the
				# bridge never fired and the hero waited at x466 for
				# 60 s (crossing probe: NM timeout). Normal (dir
				# "left") fires on cx <= trigger_x + tol moving left;
				# NM fires on cx >= trigger_x - tol moving right.
				if d20_br_trigger_dir == "right":
					var moving_right := cx > _d20_br_prev_hero_cx
					if moving_right and cx >= d20_br_trigger_x - d20_br_trigger_tol:
						_d20_br_state = 1
						_d20_br_t = 0.0
				else:
					var moving_left := cx < _d20_br_prev_hero_cx
					if moving_left and cx <= d20_br_trigger_x + d20_br_trigger_tol:
						_d20_br_state = 1
						_d20_br_t = 0.0
			_d20_br_prev_hero_cx = cx
	elif _d20_br_state == 1:
		var target_x := d20_br_slide_target_cx
		var step := d20_br_slide_v * delta
		if absf(target_x - position.x) <= step:
			position.x = target_x
			_d20_br_state = 2
			_d20_br_t = 0.0
		else:
			position.x += signf(target_x - position.x) * step
	elif _d20_br_state == 2:
		_d20_br_t += delta
		if _d20_br_t >= d20_br_pause_s:
			_d20_br_state = 3
			_d20_br_t = 0.0
	elif _d20_br_state == 3:
		_d20_br_t += delta
		var f := clampf(_d20_br_t / maxf(d20_br_drop_s, 0.001), 0.0, 1.0)
		position.y = start_pos.y + d20_br_drop_px * f
		if f >= 1.0:
			_d20_br_state = 4
			_d20_br_t = 0.0
			_d20_br_drop_end_t = elapsed
	elif _d20_br_state == 4:
		_d20_br_t += delta
		if player != null and player.is_on_floor():
			var feet := player.feet_pos()
			# D20-FIX18 (fix cycle 2, 05 Dec 2026): the bottom-floor
			# check must be mirror-aware. Normal: the pit is
			# x902-1238, so on-bottom is feet.x < 902. NM: the pit
			# mirrors to x42-378, so on-bottom is feet.x > 378.
			# The mirror is read from the bridge rest_cx (782
			# normal, 498 NM). Without this the NM hold timer never
			# accumulates while the hero is on the right half of
			# the NM bottom floor (x902-1280).
			var on_bottom := feet.y > 530.0 and (feet.x < 902.0 if d20_br_rest_cx > 640.0 else feet.x > 378.0)
			if on_bottom:
				_d20_br_hero_bottom_t += delta
		var since_drop := elapsed - _d20_br_drop_end_t
		if (since_drop >= d20_br_hold_min_s and _d20_br_hero_bottom_t >= d20_br_hero_bottom_min_s) or since_drop >= d20_br_hold_s:
			_d20_br_state = 5
			_d20_br_t = 0.0
	elif _d20_br_state == 5:
		_d20_br_t += delta
		var f2 := clampf(_d20_br_t / maxf(d20_br_retract_s, 0.001), 0.0, 1.0)
		position.y = start_pos.y + d20_br_drop_px * (1.0 - f2)
		if f2 >= 1.0:
			_d20_br_state = 6
			visible = false
			if _shape != null:
				_shape.disabled = true
	queue_redraw()


# The E route (canonical / normal frame): the stack centre
# (138,549) -> right along the bottom (1100,549) -> up the
# right side (1100,252) -> left along the top (138,252).
# Total length 2221. The formation follows the hero's route
# position s (the projection of his feet onto the polyline).
# Rev. 3.2 / DATA-19 (spec-fix round, SF2, REVERTED): the bottom
# run was moved to y553 to match the corrected stack centre
# (553), but that regressed the L100 crossing (7/10, 3 new deaths
# at x1004-1014 — the hero outruns the bars on the longer climb);
# the route stays at y549, inside the spec's stated bottom-run
# range y~534-554. The bars rest at centre 553 (the stack rect)
# and step 4 px onto the route when they start moving.
func _d20_swing_route_s(p: Vector2) -> float:
	var pts := [Vector2(138, 549), Vector2(1100, 549), Vector2(1100, 252), Vector2(138, 252)]
	var best_s := 0.0
	var best_d := INF
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ab := b - a
		var len2 := ab.length_squared()
		var t := 0.0
		if len2 > 0.001:
			t = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		var closest := a + ab * t
		var d := p.distance_to(closest)
		if d < best_d:
			best_d = d
			best_s = acc + ab.length() * t
		acc += ab.length()
	return best_s


func _d20_swing_route_point(s: float) -> Vector2:
	var pts := [Vector2(138, 549), Vector2(1100, 549), Vector2(1100, 252), Vector2(138, 252)]
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg := (b - a).length()
		if s <= acc + seg:
			var f := (s - acc) / maxf(seg, 0.001)
			return a + (b - a) * f
		acc += seg
	return pts[pts.size() - 1]


func _d20_swing_phase(s: float) -> int:
	if s < 962.0:
		return 0  # bottom run
	if s < 1259.0:
		return 1  # climbing
	return 2  # top run


func _d20_swing_step(delta: float) -> void:
	if _d20_sw_state == 0:
		if player != null and player.is_on_floor():
			var feet := player.feet_pos()
			# D20-FIX21 (fix cycle 2, 05 Dec 2026): the trigger must
			# use the node's own rest rect (mirror-aware). The old
			# code hardcoded feet.x in [0,276] (the NORMAL stack);
			# in NM the stack is [1004,541,276,24], so the bars
			# never triggered and the hero waited at spawn for 60 s.
			if absf(feet.y - rect.position.y) <= 5.0 and feet.x >= rect.position.x and feet.x <= rect.position.x + rect.size.x:
				_d20_sw_state = 1
				_d20_sw_t = 0.0
	elif _d20_sw_state == 1:
		_d20_sw_t += delta
		if _d20_sw_t >= d20_sw_delay_s:
			_d20_sw_state = 2
			_d20_sw_t = 0.0
	elif _d20_sw_state == 2:
		if player != null:
			var mirrored := rect.position.x > 640.0
			var feet2 := player.feet_pos()
			var hx := feet2.x
			if mirrored:
				hx = 1280.0 - hx
			var s_hero := _d20_swing_route_s(Vector2(hx, feet2.y))
			var phase := _d20_swing_phase(s_hero)
			# Door 20 fix round 2 cycle 3 (F-SK1, Skeptic F1):
			# the cycle-2 motion override (hx>900, feet.y<520)
			# FALSE-TRIGGERED on the bottom run -- it started
			# the reversal at t~3.33 (route s~800, hero running
			# right, on_floor), while the official holds +30 deg
			# until the corner (vt 194, s~962). Phase 1 now
			# starts ONLY from the route phase (s>=962, the
			# corner, t~3.65) -- a genuine climb start. The
			# projection still flips to the top run too early
			# (feet y~339-350, mid-climb), so phase 1 is
			# EXTENDED until the hero is along the top run
			# (s>=1400, t~4.20); the extension requires
			# phase==2 (s>=1259), so it cannot fire on the
			# bottom run. Window ~0.55 s, so the phase-1 rate
			# is 120 deg/s (60 deg in 0.50 s): the tilt reaches
			# -30 deg at t~4.15 and holds ~5 frames. The rate
			# exceeds the video's 60-100 deg/s runtime-scaled
			# bound by ~20% -- forced by the runtime climb
			# (~0.58 s) being ~2.5x the official climb (~1.5 s);
			# the mid-climb tilt lags the official by up to
			# ~30 deg at s~1100, a disclosed consequence of the
			# faster climb (see REPORT). hx is already mirrored,
			# so the same law holds in NM (climb target +30
			# there). NOTE: phase also selects tilt_rate and
			# gates the F-LA1 12 px offset (not only the tilt
			# target) -- but the offset is ON in both phase 1
			# and phase 2, so this extension does not move it.
			if phase == 2 and s_hero < 1400.0:
				phase = 1
			var tilt_target := 0.0
			if phase == 0:
				tilt_target = d20_sw_tilt_max
			elif phase == 1:
				tilt_target = -d20_sw_tilt_max
			if mirrored:
				tilt_target = -tilt_target
			# Door 20 fix round 2 cycle 3 (F-SK1): the climb
			# transition slews at 120 deg/s, the others at
			# 30 deg/s. The video proves the climb tilt reaches
			# ~-28.5 deg and HOLDS it (vt 195.3-196.9). The
			# genuine phase-1 window (corner s>=962 to top-run
			# s>=1400) is only ~0.55 s, so 90 deg/s cannot
			# finish the 60 deg swing (it reaches only ~-21 deg);
			# 120 deg/s reaches -30 deg at t~4.15 and holds
			# ~5 frames. The 0 -> +30 and -30 -> 0 transitions
			# take ~1 s at 30 deg/s, as in the official; only
			# the climb swing needs the faster rate.
			var tilt_rate := 30.0
			if phase == 1:
				tilt_rate = 120.0
			if absf(tilt_target - _d20_sw_tilt) <= tilt_rate * delta:
				_d20_sw_tilt = tilt_target
			else:
				_d20_sw_tilt += signf(tilt_target - _d20_sw_tilt) * tilt_rate * delta
			var slot := (float(d20_sw_bar_index) - (float(d20_sw_bar_count) - 1.0) * 0.5) * 140.0
			var s_target := s_hero + slot
			if mirrored:
				s_target = s_hero - slot
			s_target = clampf(s_target, 0.0, 2221.0)
			var target := _d20_swing_route_point(s_target)
			if mirrored:
				target.x = 1280.0 - target.x
			# Door 20 fix round 1 (F-LA1): the ROUTE is the hero's
			# FEET path (top surfaces), not the bar-centre path --
			# the official puts the bars' TOP surfaces on the route
			# (settled top-band centre y264-265, bar centres 12 px
			# below the feet). Offset the bar centre half a bar
			# width (12 px) below the route point along the bar's
			# own normal, so the top surface sits on the route at
			# any tilt. The offset is applied AFTER the mirror
			# (and uses the already-mirrored tilt), so its x sign
			# is correct in both modes. Rest/stack positions are
			# untouched (state 2 only); the hero's feet then rest
			# at y252 on the top run, as in the official, instead
			# of y240.
			# CYCLE 2d: the offset applies ONLY on the climb (phase 1)
			# and the top run (phase 2) -- NOT on the bottom run
			# (phase 0). The F-LA1 measurement is the settled TOP
			# band (centre y264-265); the offset is correct there.
			# But on the bottom run it drops the walkway bars 12 px
			# below the hero's feet as they spread, so he loses the
			# stationary bars 0-2 (their tops fall from 541 to 547),
			# lands on a spreading bar (3-5), and is ferried right
			# at 243 px/s ON TOP of his 243 px/s walk -- 486 px/s,
			# outrunning the 243-capped walkway and falling off its
			# front edge at x~720 (ride probe, offset on: death
			# t=2.68 x845; offset off: 243 px/s, walkway ahead,
			# bottom run clean). Phase 0 keeps the recheck-1
			# geometry (tops 12 px above the route), which the
			# bottom run crosses fine; the climb jumps and the top
			# run keep the corrected tops-on-route geometry.
			if phase != 0:
				var _off := Vector2(-sin(deg_to_rad(_d20_sw_tilt)), cos(deg_to_rad(_d20_sw_tilt))) * (d20_sw_bar_w * 0.5)
				target += _off
			# Door 20 fix round 4 cycle 3 (R-F4-2): top-run catch-up
			# cap. Cause (measured, cycle 3): at the climb->top
			# corner the hero (39 px tall) rises on the climbing
			# bar into the slot under the already-arrived top-run
			# bar -- the slot narrows from ~38.5 px at first
			# contact (t~7.02, diag) to ~13 px (NM stand log) as
			# the climbing bar rises, so the hero is squeezed
			# between two conflicting contacts for ~34 frames and
			# the release is the solver's minimum-separation
			# ejection, which flips up/down on the solver's hidden
			# contact-history state (the sequence ride runs one
			# physics frame ahead of the standalone ride from
			# level entry -- cross row 0 == diag row 1 bit-exact --
			# and the first divergence is a 2.81 px feet-y split
			# at t=7.233 with every logged variable bit-identical).
			# The top-run bar parks over the hero because at the
			# 243 px/s data cap it lags its route target by ~240
			# px through the climb (the target jumps ~223 px when
			# the hero's route projection flips to the top segment
			# at t~6.62). A bar whose target is already on the top
			# run may therefore chase it at 1.5x the data cap
			# (364.5 px/s) so it catches its target and tracks it
			# ~210 px ahead of the hero's route-s -- i.e. clear of
			# the hero's x -- before his head reaches the top-run
			# band. The cap only matters while a bar lags its
			# target; once caught up it moves at the target's own
			# speed (~243 px/s), so the bottom run (targets in
			# phase 0/1, cap 243), the tilt law, the cos law and
			# the F-SK1 hold are untouched. Data untouched
			# (track_speed_max stays 243 in levels.json).
			var _sw_cap := d20_sw_track_max
			if s_target >= 1259.0:
				_sw_cap = d20_sw_track_max * 1.5
			var max_step := _sw_cap * delta
			# Door 20 fix round 4 cycle 3 (R-F4-2, slot guard):
			# the cap raise alone does NOT close the wedge -- the
			# scratch sequence ride still dies (attempt 1,
			# t=8.68, x=869.6, feet=765.9): the climbing bar also
			# rises faster once its target enters the top run, so
			# the penetration grows faster and the down-ejection
			# fires at t~7.18, before the top-run bar clears the
			# hero. So while the hero stands on THIS bar and a
			# top-run bar blocks his rise (its bottom edge below
			# his head), hold this bar's target down so the slot
			# between its top and the blocking bar's bottom never
			# drops below 39 + 8 px: the hero is never squeezed,
			# no penetration builds, no ejection fires. The hold
			# releases by itself once the top-run bar (racing at
			# the 1.5x cap, ~2 px/frame faster than the hero's
			# walk) clears the hero's x -- the cap raise is what
			# guarantees the release; without it the hold would
			# deadlock. Scoped to lever_swing only (this function
			# runs for no other kind), to the bar under the hero,
			# and to the transition band (a blocking bar above the
			# hero can only exist there: on the bottom/top runs no
			# other bar's centre is above the hero's feet).
			# NOTE: this clamp must run BEFORE `to` is computed
			# from `target` below -- it edits the target.
			if player != null and player.is_on_floor():
				var _feet := player.feet_pos()
				var _my_top := _d20_sw_pos.y - d20_sw_bar_w * 0.5
				if _feet.x >= _d20_sw_pos.x - d20_sw_bar_len * 0.5 and _feet.x <= _d20_sw_pos.x + d20_sw_bar_len * 0.5 and _feet.y >= _my_top - 6.0 and _feet.y <= _my_top + 30.0:
					var _min_bottom := -1.0
					var _rt := get_parent()
					var _siblings: Array = []
					if _rt != null:
						var _plats: Variant = _rt.get("platforms")
						if _plats != null:
							_siblings = _plats as Array
						if _siblings.is_empty():
							_siblings = _rt.get_children()
					for _pn in _siblings:
						if _pn == self or _pn == null or not is_instance_valid(_pn):
							continue
						if str((_pn as Object).get("kind")) != "lever_swing":
							continue
						if bool((_pn as Object).get("d20_sw_hubs_only")):
							continue
						var _c: Vector2 = (_pn as Object).position
						var _hl := float((_pn as Object).get("d20_sw_bar_len")) * 0.5
						if _c.x - _hl >= _feet.x + 7.5 or _c.x + _hl <= _feet.x - 7.5:
							continue
						if _c.y >= _feet.y:
							continue
						var _bot := _c.y + d20_sw_bar_w * 0.5
						if _bot <= _feet.y - 39.0 - 4.0:
							continue
						if _min_bottom < 0.0 or _bot < _min_bottom:
							_min_bottom = _bot
					if _min_bottom > 0.0 and _feet.y - _min_bottom < 47.0:
						target.y = maxf(target.y, _min_bottom + 59.0)
			var to := target - _d20_sw_pos
			var dist := to.length()
			# D20-FIX20 (fix cycle 2, 05 Dec 2026, revised):
			# compute from and update _d20_sw_pos (the
			# authoritative position), then push it to `position`.
			# Reading `position` to compute `to` is stale by one
			# physics frame (sync_to_physics), so every frame
			# recomputed from the ORIGINAL position and re-applied
			# the same +4.05 px -- the bars never accumulated
			# movement (SWDBG2). The member var is authoritative.
			if dist <= max_step:
				_d20_sw_pos = target
			elif dist > 0.001:
				_d20_sw_pos += to / dist * max_step
			# D20-FIX22 (fix cycle 2, 05 Dec 2026): push the
			# authoritative position via set_deferred. A direct
			# `position = ...` inside _physics_process does NOT
			# update the node's `position` property for these
			# AnimatableBody2D nodes (SWDBG3: pos stayed (138,549)
			# while _d20_sw_pos reached (488,549); a direct set
			# OUTSIDE _physics_process DID stick). set_deferred
			# applies the set at idle time, where the physics
			# server picks it up on the next step.
			set_deferred("position", _d20_sw_pos)
			rotation = deg_to_rad(_d20_sw_tilt)
	queue_redraw()


func _d20_hub_step(_delta: float) -> void:
	# The moving hub rides bar index 4 when it is on the top
	# run (centre y < 400), else it stays at its data position
	# (M-10).
	if _d20_sw_hub_bar != null and is_instance_valid(_d20_sw_hub_bar):
		var bp: Vector2 = _d20_sw_hub_bar.position
		if bp.y < 400.0:
			_d20_sw_hub_pos = bp
		else:
			if d20_sw_hubs.size() > 1:
				var h1: Array = d20_sw_hubs[1]
				_d20_sw_hub_pos = Vector2(float(h1[0]), float(h1[1]))
	queue_redraw()


# Door 20 getters (the autopilot / crossing probe / runtime read
# live lever state through these, never through the data dict).
func d20_live_angle() -> float:
	if kind == "lever_slab":
		return _d20_slab_angle
	if kind == "lever_rotor":
		return _d20_rotor_angle
	if kind == "lever_square" and d20_sq_part == "square":
		return _d20_sq_angle
	if kind == "lever_swing" and not d20_sw_hubs_only:
		return _d20_sw_tilt
	return 0.0


func d20_live_state() -> int:
	if kind == "lever_slab":
		return _d20_slab_state
	if kind == "lever_rotor":
		return _d20_rotor_state
	if kind == "lever_square":
		if d20_sq_part == "square":
			return _d20_sq_state
		if d20_sq_part == "shelf":
			return 1 if _d20_sq_shelf_started else 0
		return _d20_sq_ramp_state
	if kind == "lever_bridge":
		return _d20_br_state
	if kind == "lever_swing":
		return _d20_sw_state
	return 0


func d20_get_slab_pivot() -> Vector2:
	return d20_slab_pivot


func d20_square_triggered() -> bool:
	return kind == "lever_square" and d20_sq_part == "square" and _d20_sq_state >= 1


func set_d20_square(node: TTPlatform) -> void:
	_d20_sq_square_node = node


func set_d20_hub_bar(bar: TTPlatform) -> void:
	_d20_sw_hub_bar = bar

func live_rect() -> Rect2:
	# Door 20 D20-1: the live rect of a rotating lever is the
	# rotated AABB of its current rect.
	if kind == "lever_slab":
		return _d20_aabb_of_rotated(_d20_slab_corners(), d20_slab_pivot, _d20_slab_angle)
	if kind == "lever_rotor":
		var _hl := d20_rotor_bar_len * 0.5
		var _hw := d20_rotor_bar_w * 0.5
		return _d20_aabb_of_rotated([Vector2(-_hl, -_hw), Vector2(_hl, -_hw), Vector2(_hl, _hw), Vector2(-_hl, _hw)], d20_rotor_pivot, _d20_rotor_angle)
	if kind == "lever_square":
		if d20_sq_part == "square":
			var _hs := d20_sq_side * 0.5
			return _d20_aabb_of_rotated([Vector2(-_hs, -_hs), Vector2(_hs, -_hs), Vector2(_hs, _hs), Vector2(-_hs, _hs)], d20_sq_centre, _d20_sq_angle)
		if d20_sq_part == "shelf":
			if _live_rect.size.x > 0.0:
				return _live_rect
			return Rect2(rect.position, rect.size)
		if d20_sq_part == "ramp":
			if _d20_sq_ramp_len <= 0.0:
				return Rect2()
			return _live_rect
		return Rect2()
	if kind == "lever_bridge":
		if _d20_br_state == 6:
			return Rect2()
		return Rect2(position - rect.size * 0.5, rect.size)
	if kind == "lever_swing" and not d20_sw_hubs_only:
		var _bl := d20_sw_bar_len * 0.5
		var _bw := d20_sw_bar_w * 0.5
		return _d20_aabb_of_rotated([Vector2(-_bl, -_bw), Vector2(_bl, -_bw), Vector2(_bl, _bw), Vector2(-_bl, _bw)], position, _d20_sw_tilt)

	# Door 21 D21 (06 Dec 2026): Soko live rects.
	# soko_sweep: the 192x192 rect centred on the hub.
	if kind == "soko_sweep":
		return Rect2(position - Vector2(96.0, 96.0), Vector2(192.0, 192.0))
	# reveal_panel: the current (shrinking) drawn rect -- leftward
	# slide, anchored at the left edge (fix round 1, Skeptic F2).
	if kind == "reveal_panel":
		var _pw2 := rect.size.x * (1.0 - _d21_panel_t)
		if _pw2 <= 0.0:
			return Rect2()
		return Rect2(position - rect.size * 0.5, Vector2(_pw2, rect.size.y))
	if kind == "key_cover":
		return _kc_live_rect()

	# Door 18 D18-1: a despawned crate, an ABSENT rise slab, a
	# DOWN pit bridge and a fully retracted pedestal have no live
	# rect.
	if kind == "crate" and _crate_gone:
		return Rect2()
	# Rev. 3.3 D18-13: a rise-cycle crate inside the band has no
	# live rect (invisible, non-solid).
	if kind == "crate" and _crate_rc_hidden:
		return Rect2()
	if kind == "rise_slab" and _slab_state == 0:
		return Rect2()
	if kind == "rise_bridge" and _bridge_state == 0:
		return Rect2()
	# Door 19 D19-1: a PARKED popup has no live rect (invisible,
	# non-solid). Rev. 3.9 D19-27: a PARKED pit_fill HAS a live
	# rect (visible, solid — it is the walkway surface over the
	# slot), so it falls through to _live_rect / the position
	# rect below.
	if kind == "popup" and _popup_state == 0:
		return Rect2()
	if _ped_gone:
		return Rect2()
	# Door 17 D17-6: a vanished thinning platform has no live rect.
	if kind == "thinning" and _thin_gone:
		return Rect2()
	if _live_rect.size.x > 0.0:
		return _live_rect
	if _d9_43_panel:
		return Rect2(_d9_43_left, rect.position.y, _d9_43_w, rect.size.y)
	if _d8_38_retract_bar:
		return Rect2(_d8_38_left, rect.position.y, _d8_38_w, rect.size.y)
	return Rect2(position - rect.size * 0.5, rect.size)


# D14 fix-round 1 (M-6): whether this platform is currently in its
# hide leg (return_mode "hide") — invisible and non-solid. Drivers
# (crossing probe, autopilot) query this live to gate boarding the
# episodic platR (L067), whose presence is a timing gate.
func is_hidden_now() -> bool:
	return _hidden_now


# Door 9: a scale node's live rect is its data rect (scale nodes
# never move); the runtime polls this for trigger overlap.
func scale_live_rect() -> Rect2:
	return Rect2(position - rect.size * 0.5, rect.size)


# Door 8: warp motion state machine. The runtime polls
# warp_live_rect() for overlap and calls on_teleport_used() on use;
# the node owns only its own motion + exit computation.
func _warp_step(delta: float) -> void:
	match warp_subtype:
		"slider":
			_warp_slider_step(delta)
		"dropper":
			_warp_dropper_step(delta)
		"roamer":
			_warp_roamer_step(delta)
		"sweeper":
			_warp_sweeper_step(delta)
		# static / stepper / consumer: no motion of their own.
		# (The stepper's slot advance happens in on_teleport_used.)
	queue_redraw()


func _warp_slider_step(delta: float) -> void:
	if not _warp_sliding:
		if warp_slide_trigger == "hero_falls_from_left_ledge" and player != null:
			# Fix round 1 (F-3): stamp the hero's first airborne
			# frame after being on the floor (walk-off or jump from
			# the ledge). While grounded the stamp stays clear, so
			# a later fall re-stamps it; once sliding starts this
			# no longer runs. Direction-agnostic, so it mirrors
			# (nightmare hero walks left off the right ledge).
			var on_floor := player.is_on_floor()
			if on_floor:
				_warp_fall_t0 = -1.0
			elif _warp_fall_was_on_floor and _warp_fall_t0 < 0.0:
				_warp_fall_t0 = elapsed
			_warp_fall_was_on_floor = on_floor
		if _warp_slide_triggered():
			_warp_sliding = true
	if _warp_sliding:
		var half_w := rect.size.x * 0.5
		var cur_left := position.x - half_w
		var nxt := cur_left + warp_slide_dir * warp_slide_speed * delta
		if warp_slide_dir > 0.0:
			nxt = minf(nxt, warp_slide_to)
		else:
			nxt = maxf(nxt, warp_slide_to)
		position.x = nxt + half_w


func _warp_slide_triggered() -> bool:
	if warp_slide_trigger == "hero_falls_from_left_ledge":
		# Fix round 1 (F-3): hero-fall + WARP_SLIDE_FALL_LAG (~17.5
		# frames @30 fps; fix round 2 retuned 0.633 -> 0.58 s).
		# _warp_slider_step on the hero's on-floor -> airborne
		# transition; -1 means the hero has not left a floor yet.
		if _warp_fall_t0 < 0.0:
			return false
		return elapsed - _warp_fall_t0 >= WARP_SLIDE_FALL_LAG
	if player == null:
		return false
	if warp_slide_trigger == "hero_falling_right_region":
		# B floor-right: the hero falls in the right region (centre
		# x >= 920, feet y >= 190 -- 360-space cx ~460, feet ~95).
		# MIRROR (fix round 1, cycle 2, 29 Nov 2026): this trigger
		# is used ONLY by right-sliders, so in nightmare the warp
		# slides left (warp_slide_dir < 0) and the region mirrors
		# to x <= 1280 - 920 = 360. Without it the warp never slides
		# in nightmare and the L038 NM hero slides down the pillar
		# face past the stationary warp to his death (gates: L038
		# NM died 4x at (222.9,766.3)).
		var _in_region: bool = player.global_position.x >= 920.0 if warp_slide_dir > 0.0 else player.global_position.x <= 360.0
		return not player.is_on_floor() and player.velocity.y > 0.0 \
			and _in_region and player.feet_pos().y >= 190.0
	if warp_slide_trigger == "hero_falling_right_side":
		# C floor-right: the hero falls on the right side (centre
		# x >= 872, feet y >= 200 -- 360-space cx ~436, feet ~100).
		# MIRROR: same as hero_falling_right_region -- nightmare
		# slides left, so the region mirrors to x <= 1280 - 872
		# = 408. (This is the trigger that killed L038 NM: the
		# warp never slid, the pillar face channelled the hero
		# past it and 0.1 px past the slab edge.)
		var _in_side: bool = player.global_position.x >= 872.0 if warp_slide_dir > 0.0 else player.global_position.x <= 408.0
		return not player.is_on_floor() and player.velocity.y > 0.0 \
			and _in_side and player.feet_pos().y >= 200.0
	if warp_slide_trigger == "hero_on_upper_slab_walking_left":
		# C upper: the hero walks left on the slab just below the
		# warp (feet within 60 px below the warp top), to the right
		# of the warp centre. The warp slides left to slide_to and
		# waits there; the hero chases it to the end.
		if not player.is_on_floor() or player.velocity.x >= 0.0:
			return false
		if player.global_position.x <= position.x:
			return false
		var top := position.y - rect.size.y * 0.5
		var feet_y := player.feet_pos().y
		return feet_y >= top and feet_y <= top + 60.0
	return false


func _warp_dropper_step(delta: float) -> void:
	if _warp_dropped:
		position.y += warp_drop_speed * delta
		return
	if player == null:
		return
	# Flee when the hero falls near it (D8-13(a): pure decoy, never
	# entered). Hero airborne + falling, centre within 60 px of the
	# warp centre, feet at or below y212 (720-space; 106 in 360, the
	# middle of the official 103-112 bracket at drop start — the old
	# 180 fired ~2 frames @30 fps early, Skeptic F-10).
	# It flees at 900 px/s -- faster than the hero's max fall (600) --
	# so the hero can never catch it.
	if not player.is_on_floor() and player.velocity.y > 0.0 \
			and absf(player.global_position.x - position.x) <= 60.0 \
			and player.feet_pos().y >= 212.0:
		_warp_dropped = true
		position.y += warp_drop_speed * delta


func _warp_roamer_step(delta: float) -> void:
	# Hop to the next slot when told (floor-warp use) or on the timer
	# (D8-12: the advance trigger is a hypothesis -- after a
	# floor-warp use, possibly a ~2.75 s timer).
	if _warp_roam_at < 0.0:
		_warp_roam_at = elapsed + WARP_ROAMER_HOP_TIME
	if elapsed >= _warp_roam_at:
		_warp_roam_advance()
		_warp_roam_at = elapsed + WARP_ROAMER_HOP_TIME
	if _warp_roam_moving:
		var target_x := float(warp_slots[_warp_slot]) + rect.size.x * 0.5
		var step := warp_slide_speed * delta
		var dx := target_x - position.x
		if absf(dx) <= step:
			position.x = target_x
			_warp_roam_moving = false
		else:
			position.x += signf(dx) * step


func _warp_roam_advance() -> void:
	if warp_slots.is_empty():
		return
	_warp_slot = (_warp_slot + 1) % warp_slots.size()
	_warp_roam_moving = true


# Door 16 D16-10 (02 Dec 2026): piston cycle step. Rev. 4.4 (recheck fix
# round 1): three laws, by data. (1) CYCLING pistons (S1/S2/P4) use the
# fposmod law — the cycle position is fposmod(elapsed - phase_s, period_s)
# and the piston is in its MOVED (open) state during the first open_s of
# each cycle: a DOWN piston drops by drop_px (opening a slot in the bar);
# the UP piston (P4) rises by rise_px (blocking the walk above the bar).
# The transition is instant at the cycle boundary (a slot opens/closes);
# the hero never stands on a piston while it moves. (2) HERO-TRIGGERED
# pistons (S3/S3a, `trigger_x` > 0) have NO cycle: they stay closed until
# the runtime calls piston_trigger(), open after `trigger_delay_s`, and
# either latch open until reset (`latch_open`, S3) or open for `open_s`
# then close once (S3a). (3) `piston_cycle == false` (P5) disables the
# step entirely — the piston moves only with the door slide. The latch
# FREEZE (`piston_frozen`, set by the runtime when S3 opens) holds a
# cycling piston CLOSED for the rest of the attempt (S1/S2). `piston_open`
# is the live state the autopilot + probes read. The node position follows
# the state, so live_rect() is always current.
func _piston_step() -> void:
	if not piston_cycle:
		return
	if piston_frozen:
		if piston_open:
			piston_open = false
			position.y = start_pos.y
			queue_redraw()
		return
	if piston_trigger_x > 0.0:
		if not _piston_triggered or _piston_trigger_done:
			return
		var open_at := _piston_trigger_at + piston_trigger_delay_s
		if elapsed < open_at:
			return
		if not piston_open:
			piston_open = true
			var off := -piston_rise_px if piston_dir == "up" else piston_drop_px
			position.y = start_pos.y + off
			queue_redraw()
		if piston_latch_open:
			return
		if elapsed >= open_at + piston_open_s:
			piston_open = false
			position.y = start_pos.y
			_piston_trigger_done = true
			queue_redraw()
		return
	if piston_period_s <= 0.0:
		return
	var cyc := fposmod(elapsed - piston_phase_s, piston_period_s)
	var open_now := cyc < piston_open_s
	if open_now == piston_open:
		return
	piston_open = open_now
	var off2 := 0.0
	if piston_open:
		off2 = -piston_rise_px if piston_dir == "up" else piston_drop_px
	position.y = start_pos.y + off2
	queue_redraw()


# Rev. 4.4: the runtime triggers a hero-triggered piston (S3/S3a) when the
# hero crosses its trigger_x. Stamps the attempt clock; the node applies
# `trigger_delay_s` itself. No-op if already triggered or not a trigger
# piston.
func piston_trigger() -> void:
	if piston_trigger_x <= 0.0 or _piston_triggered:
		return
	_piston_triggered = true
	_piston_trigger_at = elapsed


# Rev. 4.4: the runtime freezes a cycling piston CLOSED (S1/S2 when S3
# opens — the win-window latch). Cleared on reset.
func piston_set_frozen(f: bool) -> void:
	piston_frozen = f


func piston_is_open() -> bool:
	return piston_open


# Door 16 D16-10 (02 Dec 2026): gap-filler retract step. The
# filler is present (solid, filling the gap) at load; the runtime
# calls gap_retract() when the hero lands on the left bar, and
# the filler slides right by retract_dx at retract_speed_px_s
# (~0.16 s). It snaps back on death/respawn via reset_state()
# (position = start_pos). `gap_retracted` is the live state the
# autopilot + probes read.
func gap_retract() -> void:
	if gap_retracted or _gap_retracting:
		return
	_gap_retracting = true


func _gap_step(delta: float) -> void:
	if not _gap_retracting:
		return
	var target_x := start_pos.x + gap_retract_dx
	var step := gap_retract_speed_px_s * delta
	if position.x + step >= target_x:
		position.x = target_x
		_gap_retracting = false
		gap_retracted = true
	else:
		position.x += step
	queue_redraw()


# Door 16 D16-10 (02 Dec 2026): elevator cycle step. The elevator
# starts at the BOTTOM (top y = bottom_top_y) and rises at
# rise_speed_px_s to the TOP (the data rect, top y230, 10 px
# above the bar tops), holds hold_s, then SNAPS back to the
# bottom and repeats (~8.4 s cycle). It is an AnimatableBody2D,
# so a standing hero rides it up. The snap is instant (the
# official resets the same way); a hero standing on it at the
# snap falls to the bottom (the official's reset is unobserved
# with a rider, so no carry-through is modelled).
# Rev. 4.4 (R-B6): with `park_at_top` the elevator PARKS at the top
# until death/reset (no hold/reset cycle) — the official is observed
# parked at the top for ~13 s with no reset.
func _elevator_step(delta: float) -> void:
	if elev_rise_speed_px_s <= 0.0:
		return
	# Rev. 4.4 cycle 1 (R-B6): "waiting" = board-triggered, not yet
	# boarded — stay at the bottom. elevator_start() (runtime, on
	# the hero's landing) flips it to "rising".
	if _elev_state == "waiting":
		return
	if _elev_state == "rising":
		var top_y := rect.position.y
		var step := elev_rise_speed_px_s * delta
		if position.y - step <= top_y + rect.size.y * 0.5:
			position.y = top_y + rect.size.y * 0.5
			if elev_park_at_top:
				_elev_state = "parked"
			else:
				_elev_state = "holding"
				_elev_hold_t = 0.0
		else:
			position.y -= step
	elif _elev_state == "parked":
		return
	elif _elev_state == "holding":
		_elev_hold_t += delta
		if _elev_hold_t >= elev_hold_s:
			position.y = start_pos.y
			_elev_state = "rising"
	queue_redraw()


# Rev. 4.4 cycle 1 (R-B6): start a board-triggered elevator. Called
# by the runtime when the hero lands on it. No-op once started, and
# no-op for a timer elevator (already rising).
func elevator_start() -> void:
	if not elev_start_on_board or _elev_started:
		return
	_elev_started = true
	if _elev_state == "waiting":
		_elev_state = "rising"


# Door 17 D17-6 (03 Dec 2026): thinning platform (L081 only). The
# runtime starts it via thin_start() at the first ball-bounce
# trough after activation; the platform then steps through
# thin_steps (heights, offsets from thin start), thinning
# symmetrically about its centreline (the centre never moves --
# only the height changes), and vanishes at the h0 step. The live
# height drives _live_rect (draw, via live_rect()/_draw()) and the
# collision shape size, so draw and collision always agree.
func thin_start() -> void:
	if kind != "thinning" or _thin_started:
		return
	_thin_started = true
	_thin_t = 0.0


func thin_is_gone() -> bool:
	return _thin_gone


func thin_live_top() -> float:
	# Live top y (centre - h/2). At rest this is the data top.
	return rect.get_center().y - _thin_h * 0.5


func _thin_step(delta: float) -> void:
	if not _thin_started or _thin_gone:
		return
	_thin_t += delta
	# Current step: the last {h, at_s} with at_s <= _thin_t, else
	# the rest height. Steps are ascending in at_s by validation.
	var h := rect.size.y
	for s in thin_steps:
		var sd: Dictionary = s
		if _thin_t >= float(sd.get("at_s", 0.0)):
			h = float(sd.get("h", 0.0))
	if h <= 0.0:
		_thin_gone = true
		_live_rect = Rect2()
		visible = false
		if _shape != null:
			_shape.disabled = true
		queue_redraw()
		return
	if h != _thin_h:
		_thin_h = h
		_live_rect = Rect2(rect.position.x, rect.get_center().y - h * 0.5, rect.size.x, h)
		if _shape != null and _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = Vector2(rect.size.x, h)
		queue_redraw()


# Door 18 D18-1 (03 Dec 2026): K2 is the Stage C top crate -- the
# crumble trigger source -- identified by its rest rect, either
# mode (the D13 nub318 exact-rect precedent).
func _d18_is_k2() -> bool:
	return rect == Rect2(638, 144, 192, 48) or rect == Rect2(450, 144, 192, 48)


# Door 18 D18-1 (03 Dec 2026): the runtime hands a crumbling crate
# its support span [x_min, x_max] (the platform it rests on) and
# the landing zones below it (platform rects its remnant can land
# on if it falls off the support). Set at build by set_d18_extras.
func set_d18_crate_support(support_span: Vector2, landing_zones: Array) -> void:
	_crate_support = support_span
	_crate_landing_zones = landing_zones


# Door 18 D18-1 (03 Dec 2026): whether the hero pushed this crate
# on the current frame (the runtime polls it for the K2 crumble
# arm -- a push is also visible via _d18_crumble_at, but the
# explicit flag keeps the trigger legible).
func crate_is_pushing() -> bool:
	return _crate_pushing


# Rev. 3.5 D18-18 (F-R2): the rise-cycle slide pushes a pushable
# crate in its path at the slide speed while in contact, until
# flush (the crate's contact edge meets this crate's leading
# edge). Called ONLY from the slide phase of the rise-cycle
# block, with this crate's fresh offset (rc_off is a pure
# function of the attempt clock, so the NEW span below is
# computed locally -- never from a position read-back, which
# lags one frame on an AnimatableBody2D). Any sibling crate
# that is pushable, vertically overlapping, and whose span
# intersects this crate's new span is moved by the per-frame
# slide delta (slide_dx / slide_s * delta), clamped to its
# push_min/max_x and gated by push_dir -- the same
# contact-coupled push the hero push below uses, with the
# slider as the pusher instead of the hero. The pushed crate
# then pushes the hero through the existing moving-platform
# physics (an AnimatableBody2D moving into the hero shoves
# him, as the win-trace N1->hero shove already proves). There
# is NO absolute flush clamp: a crate already past flush
# (e.g. S1 pushed to 718, overlapping this crate's rest span)
# is dragged at slide speed while the spans overlap and stops
# when the overlap ends; the flush stop emerges in the
# official configuration because the crate tracks the leading
# edge at the same speed and the slide stops at flush. Only
# the SIBLING's position.x moves here (its y never changes);
# this node's own single combined position write stays
# intact. Nightmare needs no mirror: the same law runs on the
# mirrored data (slide_dx +150 pushes right at the mirrored
# speed, push_min/max_x already mirror as a pair).
func _rc_slide_push(delta: float, rc_off: Vector2) -> void:
	if crate_rc_slide_dx == 0.0:
		return
	var parent := get_parent()
	if parent == null:
		return
	var step := crate_rc_slide_dx / maxf(crate_rc_slide_s, 0.001) * delta
	var n1_left := start_pos.x + rc_off.x - rect.size.x * 0.5
	var n1_right := n1_left + rect.size.x
	var n1_top := start_pos.y + rc_off.y - rect.size.y * 0.5
	var n1_bottom := n1_top + rect.size.y
	for c in parent.get_children():
		if c == self or not (c is TTPlatform):
			continue
		var sib := c as TTPlatform
		if sib.kind != "crate" or not sib.crate_pushable:
			continue
		if step < 0.0 and sib.crate_push_dir != "left" and sib.crate_push_dir != "both":
			continue
		if step > 0.0 and sib.crate_push_dir != "right" and sib.crate_push_dir != "both":
			continue
		var sr := sib.live_rect()
		if sr.size.x <= 0.0:
			continue
		# Vertical overlap (same margins as the hero-push test).
		if sr.position.y >= n1_bottom - 2.0 or sr.end.y <= n1_top + 2.0:
			continue
		# Horizontal overlap with the slider's NEW span (touch
		# counts: the contact frame is the first frame the
		# leading edge reaches the crate's contact edge).
		if sr.position.x > n1_right + 0.01 or sr.end.x < n1_left - 0.01:
			continue
		var new_left := clampf(sr.position.x + step, sib.crate_push_min_x, sib.crate_push_max_x)
		sib.position.x = new_left + sr.size.x * 0.5


# Door 18 D18-1 (03 Dec 2026): crate motion -- contact-coupled
# push, gravity fall at the push limit, crumble, timed slide.
func _crate_step(delta: float) -> void:
	if _crate_gone:
		return
	# Rev. 3.4 D18-17 (F-R1): rise cycle (L087 N1 only) -- a pure
	# function of the attempt clock. Hidden at load (inside the
	# band, top 340); rises to the rest rect over rise_s; sits
	# until slide_at_s; slides horizontally by slide_dx at
	# CONSTANT height over slide_s (top stays y290); sits flush
	# against S1 until sink_at_s; sinks VERTICALLY back into the
	# band over sink_s; stays hidden until reappear_at_s; the x
	# resets to the rest rect while hidden (unobservable), so the
	# re-rise is vertical at the settled x over reappear_s; sits
	# at rest until the timed slide. While hidden the crate is
	# invisible, non-solid and has no live rect, and it cannot
	# be pushed (early return). Skipped once falling -- the fall
	# owns position.y from then on.
	# F-R1 FIX: the old block wrote position.x and then
	# position.y as two component writes -- but `position.y =`
	# is a full-vector set that reads back the stale (pre-move)
	# x (AnimatableBody2D sync_to_physics one-frame lag) and
	# re-writes it, clobbering the x-write in the same frame, so
	# the sink drift never reached the screen (live-rect x stuck
	# at 710.0 through the sink). Same class as the cycle-1
	# slide/fall ordering defect (fixed by moving the slide block
	# after the fall block so the slide, the x-owner, writes
	# last). Here the fix is a SINGLE combined position write --
	# the x-owner writes once, never in two steps.
	if crate_has_rise_cycle and not _crate_falling:
		var rc_hidden := false
		var rc_sliding := false  # Rev. 3.5 D18-18 (F-R2): slide phase pushes crates
		var rc_off := Vector2.ZERO
		var hide_dy := 340.0 - rect.position.y  # 50: centre offset while fully inside the band
		if elapsed < crate_rc_rise_at:
			rc_hidden = true
			rc_off = Vector2(0.0, hide_dy)
		elif elapsed < crate_rc_rise_at + crate_rc_rise_s:
			var f := (elapsed - crate_rc_rise_at) / maxf(crate_rc_rise_s, 0.001)
			rc_off = Vector2(0.0, hide_dy * (1.0 - f))
		elif elapsed < crate_rc_slide_at:
			rc_off = Vector2.ZERO
		elif elapsed < crate_rc_slide_at + crate_rc_slide_s:
			var f1 := (elapsed - crate_rc_slide_at) / maxf(crate_rc_slide_s, 0.001)
			rc_off = Vector2(crate_rc_slide_dx * f1, 0.0)
			rc_sliding = true
		elif elapsed < crate_rc_sink_at:
			rc_off = Vector2(crate_rc_slide_dx, 0.0)
		elif elapsed < crate_rc_sink_at + crate_rc_sink_s:
			var f2 := (elapsed - crate_rc_sink_at) / maxf(crate_rc_sink_s, 0.001)
			rc_off = Vector2(crate_rc_slide_dx, hide_dy * f2)
		elif elapsed < crate_rc_reappear_at:
			rc_hidden = true
			# x resets to the rest rect while hidden: the
			# official re-rise is vertical at the settled x
			# (B f0358-f0362, rising run x356-378 in 360), so
			# the re-rise must not carry the slid x with it.
			rc_off = Vector2(0.0, hide_dy)
		elif elapsed < crate_rc_reappear_at + crate_rc_reappear_s:
			var f3 := (elapsed - crate_rc_reappear_at) / maxf(crate_rc_reappear_s, 0.001)
			rc_off = Vector2(0.0, hide_dy * (1.0 - f3))
		else:
			rc_off = Vector2.ZERO
		_crate_rc_hidden = rc_hidden
		# The timed slide owns position.x once it starts (the
		# cycle offset is ZERO by then, so this gate only
		# matters to stop the cycle resetting the slid x).
		# Single combined write (F-R1 fix -- see above): never
		# write position.x and position.y in two steps.
		if not crate_has_timed_slide or elapsed < crate_ts_at:
			position = Vector2(start_pos.x + rc_off.x, start_pos.y + rc_off.y)
		else:
			# Timed slide owns x (it writes after this block);
			# y is at rest here (rc_off is ZERO past reappear).
			# The read-back x is the last synced slid x, which
			# the slide block overwrites again below anyway.
			position.y = start_pos.y + rc_off.y
		if rc_hidden:
			_live_rect = Rect2()
			visible = false
			if _shape != null:
				_shape.disabled = true
		else:
			visible = true
			if _shape != null:
				_shape.disabled = false
		if rc_hidden:
			queue_redraw()
			return
		# Rev. 3.5 D18-18 (F-R2): the slide pushes a pushable
		# crate in its path at the slide speed while in contact
		# (until flush). Runs only in the slide phase above --
		# the flush dwell, the sink and the timed slide do NOT
		# push. This node's own single combined position write
		# above stays intact; only SIBLING positions move here.
		if rc_sliding:
			_rc_slide_push(delta, rc_off)
	# Crumble: shrink symmetrically about the current centre once
	# the global clock has started (all five Stage C uppers carry
	# it; the clock is armed by K2's first push + 0.3 s). Runs
	# while falling too -- a remnant keeps crumbling as it drops.
	if crate_has_crumble and _d18_crumble_at >= 0.0 and elapsed >= _d18_crumble_at:
		_crate_w = maxf(0.0, _crate_w - crate_crumble_rate * delta)
		if _crate_w <= 0.0:
			_crate_gone = true
			_live_rect = Rect2()
			visible = false
			if _shape != null:
				_shape.disabled = true
			queue_redraw()
			return
		_live_rect = Rect2(position.x - _crate_w * 0.5, position.y - rect.size.y * 0.5, _crate_w, rect.size.y)
		if _shape != null and _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = Vector2(_crate_w, rect.size.y)
		# Crumble-fall: the remnant drops when its span no longer
		# overlaps its support's span.
		if _crate_support.x >= 0.0 and not _crate_falling:
			var l2 := position.x - _crate_w * 0.5
			var r2 := position.x + _crate_w * 0.5
			if r2 <= _crate_support.x or l2 >= _crate_support.y:
				_crate_falling = true
				_crate_fall_vy = 0.0
	if _crate_falling:
		var prev_bottom := position.y + rect.size.y * 0.5
		_crate_fall_vy += crate_fall_g * delta
		position.y += _crate_fall_vy * delta
		var new_bottom := position.y + rect.size.y * 0.5
		if crate_fall_rest_y >= 0.0 and new_bottom >= crate_fall_rest_y + rect.size.y:
			position.y = crate_fall_rest_y + rect.size.y * 0.5
			_crate_falling = false
			_crate_fall_vy = 0.0
		else:
			# Landing zones (crumble-fall): land on the first zone
			# top the bottom crosses with span overlap.
			for z in _crate_landing_zones:
				var zr: Rect2 = z
				var l := position.x - _crate_w * 0.5
				var r := position.x + _crate_w * 0.5
				if prev_bottom <= zr.position.y and new_bottom >= zr.position.y and r > zr.position.x and l < zr.end.x:
					position.y = zr.position.y - rect.size.y * 0.5
					_crate_falling = false
					_crate_fall_vy = 0.0
					break
			if _crate_falling and new_bottom > 720.0:
				# No rest and no landing: despawn below the frame.
				_crate_gone = true
				_live_rect = Rect2()
				visible = false
				if _shape != null:
					_shape.disabled = true
		# A crumbling crate keeps its live width while falling.
		if _live_rect.size.x > 0.0:
			_live_rect = Rect2(position.x - _crate_w * 0.5, position.y - rect.size.y * 0.5, _crate_w, rect.size.y)
		queue_redraw()
		return
	# Timed slide (L087 N1 only): one-shot stage-timer law on the
	# attempt clock -- slides at speed_px_s in dir until the left
	# edge reaches max_x, then rests there (the fall post-win is
	# the `falls` law above, not a slide-back). This block MUST
	# run AFTER the fall block: this node is an AnimatableBody2D
	# (sync_to_physics), so a position read in the same frame
	# returns the pre-move value -- and the fall block's
	# `position.y += ...` is a full-vector set that would clobber
	# the slide's x-write with the stale x every frame (the slide
	# would pin one frame short of max_x forever: observed
	# 900.67, not 904). The slide (x-owner) writes last, so its
	# x sticks; the fall (y-owner) reads the previous frame's x,
	# which is correct. On the slide-completion frame the fall's
	# first step is deferred by one frame (0.017 s).
	if crate_has_timed_slide and elapsed >= crate_ts_at:
		var left := position.x - _crate_w * 0.5
		if crate_ts_dir == "right" and left < crate_ts_max_x:
			# Rev. 3.3 D18-13: once the slide reaches max_x the
			# notch falls off the platform end (post-win) -- the
			# old code never set _crate_falling here, so a
			# never-pushed N1 rested at max_x forever. The
			# completion check MUST use the locally computed
			# new_left, not a position.x read-back (same
			# one-frame-lag reason; the push-drop below already
			# uses the local new_left).
			var new_left := minf(left + crate_ts_speed * delta, crate_ts_max_x)
			position.x = new_left + _crate_w * 0.5
			if new_left >= crate_ts_max_x - 0.01 and not _crate_ts_done:
				_crate_ts_done = true
				if crate_falls:
					_crate_falling = true
					_crate_fall_vy = 0.0
		elif crate_ts_dir == "left" and left > crate_ts_max_x:
			var new_left2 := maxf(left - crate_ts_speed * delta, crate_ts_max_x)
			position.x = new_left2 + _crate_w * 0.5
			if new_left2 <= crate_ts_max_x + 0.01 and not _crate_ts_done:
				_crate_ts_done = true
				if crate_falls:
					_crate_falling = true
					_crate_fall_vy = 0.0
	# Push: the hero's contact couples the crate at hero speed.
	# The direction comes from player.input_dir() and the speed
	# from player.run_speed -- move_and_slide zeroes velocity.x
	# when the hero is blocked against the crate, so velocity.x
	# cannot be the push signal. The hero must be grounded, his
	# side edge within [-4, +10] px of the crate's push-side edge
	# to START a push (fix round cycle 2: once pushing, the
	# window admits the 4.05 px post-push gap -- see below),
	# his feet below the crate top + 8 (not standing on it) and
	# his head above the crate bottom - 2.
	_crate_pushing = false
	var push_hold := _crate_push_hold
	_crate_push_hold = false
	if crate_pushable and player != null and player.is_on_floor():
		var dir_sign := 0.0
		var hero_edge := 0.0
		var crate_edge := 0.0
		var in_dir := player.input_dir()
		if (crate_push_dir == "right" or crate_push_dir == "both") and in_dir > 0:
			dir_sign = 1.0
			hero_edge = player.global_position.x + 7.5
			crate_edge = position.x - _crate_w * 0.5
		if dir_sign == 0.0 and (crate_push_dir == "left" or crate_push_dir == "both") and in_dir < 0:
			dir_sign = -1.0
			hero_edge = player.global_position.x - 7.5
			crate_edge = position.x + _crate_w * 0.5
		if dir_sign != 0.0:
			var feet_y := player.feet_pos().y
			var top := position.y - rect.size.y * 0.5
			var bottom := position.y + rect.size.y * 0.5
			# Fix round cycle 2 (03 Dec 2026, L088 NM): push
			# hysteresis. The platform step runs before the
			# player step and reads the hero's end-of-previous-
			# frame position, so after a push frame the gap it
			# sees is the full per-frame step (243 px/s / 60 fps
			# = 4.05 px) -- just outside the -4.0 start slack.
			# The push therefore fired only on alternate frames
			# (trace cycle 1: K2 advanced ~122 px/s, 29 push
			# frames in 56; the hero and the crate took turns
			# moving), and the extra ~0.42 s of push time let
			# the NM crumble (49.23 px/s) shrink K5 to its
			# crumble-fall threshold (w 96, support K6 [374,422])
			# ~0.13 s before the hero's K2->K5 landing -- K5
			# fell away under him. Starting a push still needs
			# the hero within 4 px (touching -- no ghost push
			# from a distance), but once pushing, the window
			# admits the 4.05 px post-push gap, so the push runs
			# every frame at full hero speed.
			var push_slack := 4.0
			if push_hold:
				push_slack = 8.0
			if hero_edge >= crate_edge - push_slack and hero_edge <= crate_edge + 10.0 and feet_y > top + 8.0 and feet_y - 39.0 < bottom - 2.0:
				_crate_pushing = true
				_crate_push_hold = true
				# K2's first push arms the Stage C crumble clock.
				if crate_has_crumble and _d18_crumble_at < 0.0 and _d18_is_k2():
					_d18_crumble_at = elapsed + 0.3
				var new_left := position.x - _crate_w * 0.5 + dir_sign * player.run_speed * delta
				new_left = clampf(new_left, crate_push_min_x, crate_push_max_x)
				position.x = new_left + _crate_w * 0.5
				# At the push-direction limit with falls: drop.
				if crate_falls:
					if (crate_push_dir == "right" and new_left >= crate_push_max_x - 0.01) or (crate_push_dir == "left" and new_left <= crate_push_min_x + 0.01) or (crate_push_dir == "both" and (new_left >= crate_push_max_x - 0.01 or new_left <= crate_push_min_x + 0.01)):
						_crate_falling = true
						_crate_fall_vy = 0.0
	queue_redraw()


# Door 18 D18-1 (03 Dec 2026): apply the rise slab's live shape
# (stub / expanding / full width, current sunk top). ABSENT hides
# the slab and disables its shape.
func _apply_slab_shape() -> void:
	if _slab_state == 0:
		_live_rect = Rect2()
		visible = false
		if _shape != null:
			_shape.disabled = true
		return
	visible = true
	_live_rect = Rect2(position.x - _slab_w * 0.5, position.y - rect.size.y * 0.5, _slab_w, rect.size.y)
	if _shape != null:
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = Vector2(_slab_w, rect.size.y)
		_shape.disabled = false


# Door 18 D18-1 (03 Dec 2026): whether the hero stands on this
# rise slab's LIVE rect (feet within 4 px of the live top, cx
# over the live span) -- the shared _player_standing() uses the
# data width and would board a stub from beside it.
func _d18_slab_standing() -> bool:
	if player == null or not player.is_on_floor():
		return false
	var lr := live_rect()
	if lr.size.x <= 0.0:
		return false
	if absf(player.feet_pos().y - lr.position.y) > 4.0:
		return false
	return player.global_position.x >= lr.position.x and player.global_position.x <= lr.end.x


# Door 18 D18-1 (03 Dec 2026): rise-slab state machine -- ABSENT
# -> STUB (hero-cx sign-change crossing of stub_trigger.x) ->
# EXPANDING (hero's feet cross expand feet_y downward while
# falling, 0.6 s linear symmetric growth) -> FULL -> SINKING
# (global sink, 1.25 s after the FIRST board on any slab, 12
# px/s, no floor -- all three together).
func _rise_slab_step(delta: float) -> void:
	if player == null:
		return
	var hero_cx := player.global_position.x
	var feet_y := player.feet_pos().y
	if _slab_state == 0 and _slab_prev_hero_cx >= 0.0:
		if (_slab_prev_hero_cx < slab_stub_trigger_x and hero_cx >= slab_stub_trigger_x) or (_slab_prev_hero_cx > slab_stub_trigger_x and hero_cx <= slab_stub_trigger_x):
			_slab_state = 1
			_slab_w = slab_stub_w
			_apply_slab_shape()
			queue_redraw()
	_slab_prev_hero_cx = hero_cx
	if _slab_state == 1:
		if _slab_prev_feet_y >= 0.0 and _slab_prev_feet_y < slab_expand_feet_y and feet_y >= slab_expand_feet_y and player.velocity.y > 0.0:
			_slab_state = 2
			_slab_expand_t = 0.0
	_slab_prev_feet_y = feet_y
	if _slab_state == 2:
		_slab_expand_t += delta
		var f := clampf(_slab_expand_t / slab_expand_s, 0.0, 1.0)
		_slab_w = slab_stub_w + (rect.size.x - slab_stub_w) * f
		if f >= 1.0:
			_slab_state = 3
			_slab_w = rect.size.x
		_apply_slab_shape()
		queue_redraw()
	# Boarding: the first board on ANY slab arms the global sink.
	if _slab_state >= 1 and _d18_sink_armed_at < 0.0 and _d18_slab_standing():
		_d18_sink_armed_at = elapsed + slab_sink_delay_s
	# Global sink: all three sink together at sink_rate, no floor.
	if _d18_sink_armed_at >= 0.0 and elapsed >= _d18_sink_armed_at and _slab_state >= 1:
		position.y += slab_sink_rate * delta
		_apply_slab_shape()
		queue_redraw()


# Door 18 D18-1 (03 Dec 2026): slide-slab one-shot timer law on
# the attempt clock -- out over out_s, hold, back over back_s,
# then rest forever.
func _slide_slab_step(_delta: float) -> void:
	var t := elapsed
	var off := 0.0
	if t < slide_at_s:
		off = 0.0
	elif t < slide_at_s + slide_out_s:
		off = slide_dx * (t - slide_at_s) / slide_out_s
	elif t < slide_at_s + slide_out_s + slide_hold_s:
		off = slide_dx
	elif t < slide_at_s + slide_out_s + slide_hold_s + slide_back_s:
		var u := (t - slide_at_s - slide_out_s - slide_hold_s) / slide_back_s
		off = slide_dx * (1.0 - u)
	else:
		off = 0.0
	position.x = start_pos.x + off
	queue_redraw()


# Door 18 D18-DATA-9 (03 Dec 2026), gated rev. 3.3 D18-15
# (F-B3): pit-bridge state machine -- DOWN (absent, the pit is
# open and the PT teeth are exposed) -> RISING -> UP (stays,
# flush with the floor). The trigger fires ONLY on a crossing
# of trigger.x in trigger_dir WHILE the hero is on the floor
# run (feet_y >= trigger_feet_min_y), and the rise starts
# trigger_delay_s after that crossing -- the early leftward
# M8-descent crossing, the M7 rightward crossing (feet ~388)
# and the old leftward M4 crossing must NOT raise it. The
# shape is the full rest rect and follows the node position;
# it is disabled while DOWN so the hero cannot stand on a
# hidden bridge.
func _apply_bridge_shape() -> void:
	if _bridge_state == 0:
		_live_rect = Rect2()
		visible = false
		if _shape != null:
			_shape.disabled = true
		return
	visible = true
	_live_rect = Rect2(position - rect.size * 0.5, rect.size)
	if _shape != null:
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = rect.size
		_shape.disabled = false


func _rise_bridge_step(delta: float) -> void:
	if player == null:
		return
	var hero_cx := player.global_position.x
	if _bridge_state == 0 and _bridge_prev_hero_cx >= 0.0:
		# Rev. 3.3 D18-15: direction + floor-run gate. Only the
		# qualifying crossing ARMS the rise; the bridge stays
		# DOWN until trigger_delay_s after it.
		var crossed := false
		if bridge_trigger_dir == "right":
			crossed = _bridge_prev_hero_cx < bridge_trigger_x and hero_cx >= bridge_trigger_x
		else:
			crossed = _bridge_prev_hero_cx > bridge_trigger_x and hero_cx <= bridge_trigger_x
		if crossed:
			var feet_y := player.feet_pos().y
			if bridge_trigger_feet_min_y < 0.0 or feet_y >= bridge_trigger_feet_min_y:
				_bridge_arm_t = elapsed + bridge_trigger_delay_s
	_bridge_prev_hero_cx = hero_cx
	if _bridge_state == 0 and _bridge_arm_t >= 0.0 and elapsed >= _bridge_arm_t:
		_bridge_state = 1
		_bridge_rise_t = 0.0
		_bridge_arm_t = -1.0
		_apply_bridge_shape()
		queue_redraw()
	if _bridge_state == 1:
		_bridge_rise_t += delta
		var f := clampf(_bridge_rise_t / bridge_rise_s, 0.0, 1.0)
		position.y = start_pos.y + (bridge_down_top_y - rect.position.y) * (1.0 - f)
		if f >= 1.0:
			_bridge_state = 2
			position.y = start_pos.y
		_apply_bridge_shape()
		if _bridge_state == 2:
			# D18-DATA-9 fix (03 Dec 2026): the `position` read
			# inside _apply_bridge_shape lags one physics frame
			# (AnimatableBody2D sync_to_physics), so the live
			# rect freezes 3.78 px low (top 581.78) once the
			# rise stops calling it -- and the driver's
			# bridge-up check (top <= 578) never fires. Pin
			# the live rect to the rest rect on completion.
			_live_rect = Rect2(rect.position, rect.size)
		queue_redraw()


# Door 19 D19-1 (04 Dec 2026): pin the live rect to the current
# position (the D18 bridge lesson: the position read lags one
# physics frame, so the live rect freezes low once the motion
# stops calling this). The shape is restored to the full rect
# size and re-enabled.
func _apply_d19_shape() -> void:
	_live_rect = Rect2(position - rect.size * 0.5, rect.size)
	visible = true
	if _shape != null:
		if _shape.shape is RectangleShape2D:
			(_shape.shape as RectangleShape2D).size = rect.size
		_shape.position = Vector2.ZERO
		_shape.disabled = false


# Door 19 D19-3: live top y (the runtime carries the L094 door on
# lift 6's top). Position-based, like live_rect().
func lift_live_top() -> float:
	return position.y - rect.size.y * 0.5


# Door 19 D19-7: arm the on_death animated retract (called by the
# runtime from _die()). A no-op for on_retry lifts and for lifts
# already at rest. The retract runs in _lift_step during the death
# hold (platform nodes keep stepping while dead); reset_state()
# snaps to rest as the final state.
func begin_death_retract() -> void:
	if kind != "lift" or lift_reset != "on_death":
		return
	if _lift_retracting:
		return
	var cur_top := position.y - rect.size.y * 0.5
	if absf(cur_top - rect.position.y) < 0.5:
		return  # already at rest
	_lift_retracting = true


# Door 19 D19-1: whether the lift's trigger holds (state 0 only).
# "stand" fires when the hero stands on the lift. "proximity"
# (D latch lifts) fires on standing, or when the hero walks the
# lower floor (feet at the lift's rest top) within 70 px of its
# span -- the official lift rises as he approaches the gap.
# "near" (fix round 1, E ledge only) fires when the hero's feet
# are inside trigger_zone -- the hero riding lift 2 down past
# feet 280. Standing on the lift fires for every trigger (the
# hero standing on the ledge while it descends must not stall it).
func _lift_triggered() -> bool:
	if player == null:
		return false
	if _player_standing():
		return true
	if lift_trigger == "near":
		if lift_trigger_zone.size() != 4:
			return false
		var f := player.feet_pos()
		return f.x >= float(lift_trigger_zone[0]) \
			and f.x <= float(lift_trigger_zone[2]) \
			and f.y >= float(lift_trigger_zone[1]) \
			and f.y <= float(lift_trigger_zone[3])
	if lift_trigger != "proximity":
		return false
	if not player.is_on_floor():
		return false
	if absf(player.feet_pos().y - rect.position.y) > 6.0:
		return false
	var cx := player.global_position.x
	return cx >= position.x - rect.size.x * 0.5 - 70.0 \
		and cx <= position.x + rect.size.x * 0.5 + 70.0


# Door 19 D19-1: lift motion. The data rect is the rest rect;
# top_y is the destination top. accel: v0 + accel until the top
# reaches top_y, then latch. const: fixed speed to top_y, then
# latch. latch: fixed speed to top_y, then latch; lift 5 pauses
# pause_s at pause_y (then speed2 to top_y). Lift 6 (carries_door)
# bursts between plateaus on the hero-in-gap trigger instead.
func _lift_step(delta: float) -> void:
	if _lift_retracting:
		# on_death animated retract during the death hold: sink
		# back to rest at the lift's fastest rise speed.
		var rest_top := rect.position.y
		var cur_top := position.y - rect.size.y * 0.5
		var rspd := maxf(lift_speed, lift_speed2)
		if lift_profile == "accel":
			rspd = 300.0
		var rstep := rspd * delta
		if cur_top + rstep >= rest_top:
			position.y = rest_top + rect.size.y * 0.5
			_lift_retracting = false
			_lift_state = 0
			_lift_v = lift_v0
			_lift_pause_t = 0.0
		else:
			position.y += rstep
		_apply_d19_shape()
		queue_redraw()
		return
	if lift_carries_door:
		_lift6_step(delta)
		return
	if _lift_state == 2:
		return  # latched at the top
	if _lift_state == 4:
		# latch pause (lift 5): hold pause_s at pause_y, then
		# resume at speed2.
		_lift_pause_t += delta
		if _lift_pause_t >= lift_pause_s:
			_lift_state = 1
			_lift_pause_t = 0.0
			_lift_phase2 = true
		return
	if _lift_state == 0:
		if not _lift_triggered():
			return
		_lift_state = 1
		_lift_v = lift_v0
		_lift_phase2 = false
	# state 1: rising toward top_y.
	var top := position.y - rect.size.y * 0.5
	var dest := lift_top_y
	if lift_profile == "accel":
		_lift_v += lift_accel * delta
		var astep := _lift_v * delta
		if top - astep <= dest:
			position.y = dest + rect.size.y * 0.5
			_lift_state = 2
			_lift_v = 0.0
		else:
			position.y -= astep
	else:
		var spd := lift_speed2 if _lift_phase2 else lift_speed
		var dir := -1.0 if dest < top else 1.0
		var sstep := spd * delta
		if dir < 0.0:
			if not _lift_phase2 and lift_pause_y >= 0.0 and top - sstep <= lift_pause_y and top > lift_pause_y:
				position.y = lift_pause_y + rect.size.y * 0.5
				_lift_state = 4
				_lift_pause_t = 0.0
			elif top - sstep <= dest:
				position.y = dest + rect.size.y * 0.5
				_lift_state = 2
			else:
				position.y -= sstep
		else:
			if top + sstep >= dest:
				position.y = dest + rect.size.y * 0.5
				_lift_state = 2
			else:
				position.y += sstep
	_apply_d19_shape()
	queue_redraw()


# Door 19 D19-1 (lift 6 only): three bursts between plateaus,
# keyed to the hero down in a burst gap (feet near the lower
# floor, cx in the gap window). Burst k moves the lift from
# plateau k-1 to plateau k at speed; after the last burst it
# latches at the final plateau (the door's risen position).
func _lift6_step(delta: float) -> void:
	if _lift_state == 2:
		return  # latched at the final plateau
	if _lift_state == 1:
		var target := float(lift_plateaus[_lift_burst])
		var cur_top := position.y - rect.size.y * 0.5
		var step := lift_speed * delta
		if cur_top - step <= target:
			position.y = target + rect.size.y * 0.5
			_lift_burst += 1
			if _lift_burst >= lift_plateaus.size():
				_lift_state = 2
			else:
				_lift_state = 0
		else:
			position.y -= step
		_apply_d19_shape()
		queue_redraw()
		return
	# state 0: waiting for the next burst trigger.
	if _lift_burst >= lift_plateaus.size() or _lift_burst >= lift_burst_gaps.size():
		_lift_state = 2
		return
	if player == null:
		return
	var gap: Array = lift_burst_gaps[_lift_burst]
	var cx := player.global_position.x
	var feet := player.feet_pos().y
	if cx >= float(gap[0]) and cx <= float(gap[1]) and feet >= 560.0:
		_lift_state = 1


# Door 19 D19-1: popup motion. Parked (hidden inside its block)
# at load; rises at rise_v on the proximity trigger, holds
# hold_s, retracts at retract_v, then parks again. Edge-triggered
# re-arm: it re-fires only after the hero leaves the zone (a MODEL
# choice, not measured) -- otherwise the hero waiting at its face
# would re-trigger it forever.
func _popup_step(delta: float) -> void:
	if player == null:
		return
	var hero_rect := player.player_rect()
	var in_zone := hero_rect.grow(popup_trigger_dist).intersects(Rect2(rect.position, rect.size))
	if _popup_state == 0:
		if not in_zone:
			_popup_armed = true
		if _popup_armed and in_zone and player.feet_pos().y >= 280.0 and player.feet_pos().y <= 420.0:
			_popup_state = 1
			_popup_t = 0.0
			_popup_armed = false
			_apply_d19_shape()
			queue_redraw()
		return
	if _popup_state == 1:
		var target := rect.position.y
		var step := popup_rise_v * delta
		if position.y - step <= target + rect.size.y * 0.5:
			position.y = target + rect.size.y * 0.5
			_popup_state = 2
			_popup_t = 0.0
		else:
			position.y -= step
		_apply_d19_shape()
		queue_redraw()
		return
	if _popup_state == 2:
		_popup_t += delta
		if _popup_t >= popup_hold_s:
			_popup_state = 3
		return
	if _popup_state == 3:
		var parked := rect.position.y + popup_rise_h
		var step2 := popup_retract_v * delta
		if position.y + step2 >= parked + rect.size.y * 0.5:
			position.y = parked + rect.size.y * 0.5
			_popup_state = 0
			visible = false
			if _shape != null:
				_shape.disabled = true
			_live_rect = Rect2()
		else:
			position.y += step2
			_apply_d19_shape()
		queue_redraw()
		return


# Door 19 D19-1: rise_slide motion. Rests on the walkway; rises
# rise_h on the hero-cx trigger (hero moving in trigger dir, past
# trigger x, feet in the walkway band), holds hold_s, slides off
# in slide_dir until it clears the frame, then ~0.5 s later snaps
# back to rest (the cycle repeats -- the official has 3 rises per
# stage). The trigger is a LEVEL condition, not an edge: it fires
# on the crossing from spawn AND when the hero resumes moving
# after waiting past the trigger x.
# Door 19 D19-1 (rev. 3.5 D19-12): rise_slide motion, two-phase.
# The block rests HIDDEN below the walkway (the notch is empty,
# teeth visible). On the fill trigger (hero cx past fill_x moving
# left, feet <= fill_feet_max) it SLOW-FILLS at fill_v from the
# rest top to the walkway (rect.y - fill_h), dwells fill_dwell_s,
# then — once the fast-rise trigger (hero cx past trigger_x
# moving left, feet <= trigger_feet_max) also holds — FAST-RISES
# at rise_v to rect.y - fill_h - rise_h, holds hold_s, slides
# off in slide_dir, then snaps back to rest after 0.5 s.
func _rise_slide_step(delta: float) -> void:
	if player == null:
		return
	if _rise_slide_state == 0:
		var cx := player.global_position.x
		var feet := player.feet_pos().y
		var moving := player.velocity.x < -10.0 if rise_slide_fill_trigger_dir == "left" else player.velocity.x > 10.0
		var past := cx <= rise_slide_fill_trigger_x if rise_slide_fill_trigger_dir == "left" else cx >= rise_slide_fill_trigger_x
		if moving and past and feet <= rise_slide_fill_trigger_feet_max:
			_rise_slide_state = 1
			_rise_slide_t = 0.0
			_apply_d19_shape()
			queue_redraw()
		return
	if _rise_slide_state == 1:
		var target := rect.position.y - rise_slide_fill_h
		var step := rise_slide_fill_v * delta
		if position.y - step <= target + rect.size.y * 0.5:
			position.y = target + rect.size.y * 0.5
			_rise_slide_state = 2
			_rise_slide_t = 0.0
		else:
			position.y -= step
		_apply_d19_shape()
		queue_redraw()
		return
	if _rise_slide_state == 2:
		_rise_slide_t += delta
		if _rise_slide_t < rise_slide_fill_dwell_s:
			return
		var cx2 := player.global_position.x
		var feet2 := player.feet_pos().y
		var moving2 := player.velocity.x < -10.0 if rise_slide_trigger_dir == "left" else player.velocity.x > 10.0
		var past2 := cx2 <= rise_slide_trigger_x if rise_slide_trigger_dir == "left" else cx2 >= rise_slide_trigger_x
		if moving2 and past2 and feet2 <= rise_slide_trigger_feet_max:
			_rise_slide_state = 3
			_rise_slide_t = 0.0
		return
	if _rise_slide_state == 3:
		var target2 := rect.position.y - rise_slide_fill_h - rise_slide_rise_h
		var step2 := rise_slide_rise_v * delta
		if position.y - step2 <= target2 + rect.size.y * 0.5:
			position.y = target2 + rect.size.y * 0.5
			_rise_slide_state = 4
			_rise_slide_t = 0.0
		else:
			position.y -= step2
		_apply_d19_shape()
		queue_redraw()
		return
	if _rise_slide_state == 4:
		_rise_slide_t += delta
		if _rise_slide_t >= rise_slide_hold_s:
			_rise_slide_state = 5
		return
	if _rise_slide_state == 5:
		var dir := 1.0 if rise_slide_dir == "right" else -1.0
		position.x += dir * rise_slide_slide_v * delta
		if (dir > 0.0 and position.x - rect.size.x * 0.5 > 1280.0) \
				or (dir < 0.0 and position.x + rect.size.x * 0.5 < 0.0):
			_rise_slide_state = 6
			_rise_slide_t = 0.0
		_apply_d19_shape()
		queue_redraw()
		return
	if _rise_slide_state == 6:
		_rise_slide_t += delta
		if _rise_slide_t >= 0.5:
			position = start_pos
			_rise_slide_state = 0
			_rise_slide_t = 0.0
			_apply_d19_shape()
			queue_redraw()
		return


# Door 19 D19-1 (rev. 3.9 D19-27): pit_fill motion — a RIGID block
# PARKED at rest inside the upper mass (top y244 = walkway top,
# bottom y434 = big-mass bottom; it IS the walkway surface over the
# slot). The descent trigger is the hero's feet first crossing
# fill_feet_y (y250 — walking off the top walkway, starting the
# drop) + fill_delay (0.0); the block then descends rigidly at
# fill_v to the pit (top y530), holds, and sinks away rigidly at
# sink_v when the hero is on/over it (cx past retract_x, feet <=
# retract_feet_max). The retract side is inferred from the trigger
# x relative to the pit centre (the nightmare mirror flips it with
# the rect).
func _pit_fill_step(delta: float) -> void:
	if player == null:
		return
	if _pit_fill_state == 0:
		var feet := player.feet_pos().y
		if _pit_fill_prev_feet_y >= 0.0 and _pit_fill_prev_feet_y < pit_fill_fill_feet_y and feet >= pit_fill_fill_feet_y:
			_pit_fill_fill_at = elapsed + pit_fill_fill_delay
		_pit_fill_prev_feet_y = feet
		if _pit_fill_fill_at >= 0.0 and elapsed >= _pit_fill_fill_at:
			_pit_fill_state = 1
			_pit_fill_t = 0.0
			_pit_fill_fill_at = -1.0
			_apply_d19_shape()
			queue_redraw()
		return
	if _pit_fill_state == 1:
		position.y += pit_fill_fill_v * delta
		var top := position.y - rect.size.y * 0.5
		if top >= float(pit_fill_pit_rect.position.y):
			# Clamp to the filled top (pit top y530) — the descent
			# ends exactly there, not one frame past it.
			position.y = float(pit_fill_pit_rect.position.y) + rect.size.y * 0.5
			_pit_fill_state = 2
			_pit_fill_t = 0.0
		_apply_d19_shape()
		queue_redraw()
		return
	if _pit_fill_state == 2:
		var cx := player.global_position.x
		var feet2 := player.feet_pos().y
		var pit_cx := rect.get_center().x
		var retract_met := cx >= pit_fill_retract_x if pit_fill_retract_x >= pit_cx else cx <= pit_fill_retract_x
		if retract_met and feet2 <= pit_fill_retract_feet_max:
			_pit_fill_state = 3
			_pit_fill_t = 0.0
		return
	if _pit_fill_state == 3:
		position.y += pit_fill_sink_v * delta
		var top := position.y - rect.size.y * 0.5
		if top >= float(pit_fill_pit_rect.end.y) + 10.0:
			# Sunk clear of the pit (top >= pit bottom + 10, i.e.
			# top 620 — the same threshold the old model reached
			# via the filled block's bottom) — restore to the
			# PARKED rest (visible, solid), not to an absent state.
			_pit_fill_state = 0
			position = start_pos
			_apply_d19_shape()
		else:
			_apply_d19_shape()
		queue_redraw()
		return


# Door 19 D19-1: _apply_pit_fill_shape (top-anchored grow-down)
# was DELETED in rev. 3.9 (D19-27) — the fill is a rigid
# descending block now, and the generic _apply_d19_shape()
# handles all states (the node moves with the block).


# Door 18 D18-1 (03 Dec 2026): start the L089 rest pedestal
# retract (called by the runtime after the door teleports).
# `dir` "left" = the right edge retreats leftward (normal P1);
# "right" = the left edge advances rightward (mirrored P2).
func start_pedestal_retract(dir: String, rate: float) -> void:
	if _ped_retracting or _ped_gone:
		return
	_ped_retracting = true
	_ped_dir = dir
	_ped_rate = rate
	_ped_left = rect.position.x
	_ped_w = rect.size.x


# Door 18 D18-1 (03 Dec 2026): the pedestal retracts progressively
# to ZERO width from its centre-facing edge.
func _pedestal_step(delta: float) -> void:
	if not _ped_retracting:
		return
	_ped_w = maxf(0.0, _ped_w - _ped_rate * delta)
	if _ped_dir == "right":
		_ped_left = rect.end.x - _ped_w
	if _ped_w <= 0.0:
		_ped_retracting = false
		_ped_gone = true
		_live_rect = Rect2()
		visible = false
		if _shape != null:
			_shape.disabled = true
	else:
		_live_rect = Rect2(_ped_left, rect.position.y, _ped_w, rect.size.y)
		if _shape != null:
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(_ped_w, rect.size.y)
			# The shape is centred on the node; the live rect's
			# centre has shifted, so offset the shape to match.
			_shape.position = Vector2(_ped_left + _ped_w * 0.5 - position.x, 0.0)
			_shape.disabled = false
	queue_redraw()


# Door 16 D16-11 (02 Dec 2026): sweeper warp motion. Parked
# (hidden, inactive) at load; the runtime calls
# warp_sweeper_start() when the super-launch fires, and the SPB
# appears at x_from and sweeps right along the bottom of the gap
# (y = the data rect y, 632) at speed_px_s to x_to, then exits
# (hidden, inactive). The exit law is (touch_x + 60, 348) via
# warp_exit_point() (stepper-like).
func warp_sweeper_start() -> void:
	if not _sweeper_parked:
		return
	_sweeper_parked = false
	_sweeper_sweeping = true
	# Door 16 D16-11 (02 Dec 2026, fix): do NOT set position.x
	# here -- this runs in the RUNTIME's physics callback and the
	# body's sync_to_physics overwrites it (368 read back as 662).
	# Arm the snap; _warp_sweeper_step (the body's own physics
	# callback) snaps to x_from on its first run.
	_sweeper_snap = true
	visible = true
	queue_redraw()


func _warp_sweeper_step(delta: float) -> void:
	if not _sweeper_sweeping:
		return
	# Door 16 D16-11 (02 Dec 2026, fix): work from a LOCAL x, not
	# a re-read of position.x. This body has sync_to_physics=true,
	# so a position set reads back STALE in the same frame (368
	# read back as 662); the old code snapped to 368 then read the
	# stale 662 and stepped it to 664.5, overwriting the snap, so
	# the SPB swept from its data rect (642) instead of x_from.
	var cur_x := position.x
	if _sweeper_snap:
		_sweeper_snap = false
		cur_x = sweeper_x_from + rect.size.x * 0.5
	var target_x := sweeper_x_to + rect.size.x * 0.5
	# D16-NM fix (02 Dec 2026): the sweep direction is TOWARD
	# x_to, not always right. The old code stepped +speed every
	# frame, which is correct in normal mode (x_from 348 < x_to
	# 950) but in nightmare mode (x_from 932 > x_to 330) the
	# "cur_x + step >= target_x" test was true on the FIRST frame
	# (932 > 330), so the SPB teleported straight to x_to and
	# deactivated -- it never swept, and the hero fell through
	# the gap untouched (L078 NM crossings: 4 deaths at x631.9,
	# tp=0). Derive the direction from x_from vs x_to.
	var sdir := signf(target_x - cur_x)
	if sdir == 0.0:
		sdir = 1.0
	var step := sweeper_speed_px_s * delta * sdir
	if (sdir > 0.0 and cur_x + step >= target_x) or (sdir < 0.0 and cur_x + step <= target_x):
		position.x = target_x
		_sweeper_sweeping = false
		_warp_used = true
		visible = false
	else:
		position.x = cur_x + step
	queue_redraw()


# Door 8: runtime-facing warp API (called by TTRuntime).
func warp_live_rect() -> Rect2:
	return Rect2(position - rect.size * 0.5, rect.size)


func warp_is_active() -> bool:
	if kind != "warp":
		return false
	if _appear_hidden or _warp_used or _warp_dropped:
		return false
	# Door 16 D16-11: the SPB sweeper is inactive while parked
	# (hidden at load until the runtime starts it) and after it
	# has swept off (exited at x_to).
	if _sweeper_parked:
		return false
	# Door 16 D16-12: the SPT static warp has null exits (never
	# observed); it is a visual portal only and never teleports.
	if _warp_null_exit:
		return false
	return true


func warp_exit_point() -> Vector2:
	if warp_subtype == "sweeper":
		# Exit is relative to the live centre (the SPB moves):
		# (touch_x + exit_offset_x, exit_y) -- the warp law
		# (D16-DATA-3).
		return Vector2(position.x + warp_exit_offset_x, warp_exit_y)
	if warp_subtype == "stepper":
		# Exit is relative to the slot the hero TOUCHED (the
		# pre-advance centre): the slot advances only after the
		# exit is read (the runtime calls this before
		# on_teleport_used()).
		return Vector2(position.x + warp_exit_offset_x, warp_exit_y)
	if warp_has_far_exit:
		# B floor-left: near/far by SLIDE PROGRESS FROM REST (fix
		# round, 29 Nov 2026 — see the const comment above):
		# progress = |live_left - slide_from| / |slide_to -
		# slide_from|; NEAR if progress < 0.5, FAR if >= 0.5.
		# slide_from/slide_to are the node's own (mirrored in
		# nightmare) fields — no hardcoded threshold.
		var left := position.x - rect.size.x * 0.5
		var span := absf(warp_slide_to - warp_slide_from)
		var progress := 0.0
		if span > 0.0:
			progress = absf(left - warp_slide_from) / span
		if progress < 0.5:
			return warp_exit
		return warp_exit_far
	return warp_exit


func on_teleport_used() -> void:
	if warp_subtype == "consumer":
		# Disappears for the attempt (returns on respawn).
		_warp_used = true
		_appear_hidden = true
		queue_redraw()
	elif warp_subtype == "stepper":
		# Advance to the next slot (clamped at the last: the hero
		# walks to the door from there). The exit was already read
		# from the pre-advance centre.
		if _warp_slot < warp_slots.size() - 1:
			_warp_slot += 1
			position.x = float(warp_slots[_warp_slot]) + rect.size.x * 0.5
			queue_redraw()
		# Fix round 1 (F-4 revised): stamp the first arrival at the
		# final slot — the L039 lower block/warp appear timers run
		# from here (official: block 55/56/56, warp 81/80/80 frames
		# @30fps after the 6th touch).
		if _warp_slot >= warp_slots.size() - 1 and _warp_final_slot_at < 0.0:
			_warp_final_slot_at = elapsed


func warp_stepper_at_final_slot() -> bool:
	# Fix round 1 (F-9): the L039 lower warp/block appear only once
	# the corridor (stepper) warp has reached its final slot — the 3
	# official appearances are all at slot 373 (final, after 6
	# touches); the 3 early falls (slot 134, after 1 touch) show no
	# appearance within 150 frames. No fall was ever observed at an
	# intermediate slot, so the final slot is the honest gate.
	return warp_subtype == "stepper" and not warp_slots.is_empty() \
		and _warp_slot >= warp_slots.size() - 1


func warp_final_slot_at() -> float:
	# Elapsed time of the first arrival at the final slot (-1 if
	# not yet this attempt). The runtime passes it as the origin
	# for the L039 lower block/warp appear timers (F-4 revised).
	return _warp_final_slot_at


func appear_now(origin_at := -1.0) -> void:
	if appear_when == "" or not _appear_hidden or _appear_pending:
		return
	_appear_pending = true
	# Fix round 1 (F-4 revised): the L039 lower block/warp appear
	# 1.86 s / 2.68 s after the stepper's final slot (per-node
	# appear_delay, origin = the final-slot timestamp the runtime
	# passes in). The L036 W3 shaft warp keeps 0.20 s (official:
	# first seen ~2 frames @10 fps after the W2 entry = 6/7/7 frames
	# @30 fps; fix round 2 -- the old 0.35 s gave live 11.0 frames).
	# Without a per-node delay the 1.23 s WARP_APPEAR_DELAY fallback applies.
	if appear_when == "hero_falls_below_corridor":
		var delay := appear_delay if appear_delay > 0.0 else WARP_APPEAR_DELAY
		var origin := origin_at if origin_at >= 0.0 else elapsed
		_appear_at = origin + delay
	else:
		_appear_at = elapsed + WARP_APPEAR_DELAY_SHAFT


func warp_advance_roamer() -> void:
	# Called by the runtime when a floor warp is used (E): the
	# roamer hops to its next slot, and the hop timer restarts.
	_warp_roam_advance()
	_warp_roam_at = elapsed + WARP_ROAMER_HOP_TIME


func set_retracted(v: bool) -> void:
	# Door 8 D8-9: shaft retract (L036 shaft piece). The shape is
	# disabled while retracted (the hero falls through the open
	# shaft); _draw() already draws nothing while _retracted.
	# reset_state() restores it (shaft closed at spawn/respawn).
	_retracted = v
	if _shape != null:
		_shape.disabled = v
	queue_redraw()


func _slide_clock_step(_delta: float) -> void:
	# D7-D2: clock-driven slide (L028 bridge). The slide extends when
	# C is mid-rise (slide_phase), holds slide_hold, retracts — all inside
	# slide_period, so it repeats in sync with C every cycle. Extend
	# takes |anim_dx|/anim_rate (0.5 s at 192 px/s).
	# The shape child follows the drawn rect (same stationary-body /
	# moving-shape technique as _collapse_step: no platform velocity
	# is imparted, the floor just slides away under the hero — which
	# is why the crossing driver walks right promptly after landing).
	# Pass 3: an ANCHORED slide (slide_anchor) reads its phase from
	# the stretch platform's frozen clock (elapsed - rise_wait_accum),
	# so it stays in sync with C's possibly-delayed cycle — without
	# it the slide desyncs after any delayed rise. Unanchored slides
	# keep the plain wall clock.
	# D-28-6 (recheck-fix pass 5): the retract COLLAPSES toward C —
	# its C-side edge stays fixed and the far edge sweeps in at
	# SLIDE_RETRACT_RATE (222 px/s, 0.43 s for 96 px), NOT a rigid
	# bar sliding back into the block (the old 0.50 s rigid retract
	# cleared the gap leftmost-first; the official clears it
	# rightmost-first, the bar sitting on the C side mid-retract).
	var p := fposmod(elapsed - rise_wait_accum, slide_period) if slide_anchor else fposmod(elapsed, slide_period)
	var ext := absf(anim_dx) / anim_rate if anim_rate > 0.0 else 0.4
	var ret := absf(anim_dx) / SLIDE_RETRACT_RATE if anim_rate > 0.0 else 0.4
	var off := 0.0
	var w := rect.size.x
	var left := rect.position.x
	if p >= slide_phase and p < slide_phase + ext:
		off = anim_dx * (p - slide_phase) / ext
		left = rect.position.x + off
	elif p >= slide_phase + ext and p < slide_phase + ext + slide_hold:
		off = anim_dx
		left = rect.position.x + off
	elif p >= slide_phase + ext + slide_hold and p < slide_phase + ext + slide_hold + ret:
		# Collapse toward C: _anim_off stays at full extension (the
		# C-side edge does not move); only the width shrinks, from
		# the far edge. Normal (dx < 0): left edge fixed at
		# rest_left + dx (720). Mirrored (dx > 0): right edge fixed
		# at rest_right + dx (560).
		off = anim_dx
		var u := (p - slide_phase - ext - slide_hold) / ret
		w = rect.size.x * (1.0 - u)
		if anim_dx < 0.0:
			left = rect.position.x + anim_dx
		else:
			left = rect.position.x + anim_dx + rect.size.x - w
	_anim_off = off
	_slide_w = w
	_slide_left = left
	if _shape != null:
		if w <= 0.5:
			_shape.disabled = true
		else:
			_shape.disabled = false
			_shape.position = Vector2(left + w * 0.5 - start_pos.x, 0.0)
			if _shape.shape is RectangleShape2D:
				(_shape.shape as RectangleShape2D).size = Vector2(w, rect.size.y)
	queue_redraw()


func _conveyor_step(delta: float) -> void:
	# D7-D2: L027 conveyor. All five movers share one latched
	# direction (conveyor_dir_shared): they move together at
	# conveyor_speed and each wraps individually at the ends
	# (left edge < lo -> += span; > hi -> -= span). The wrap goes
	# through _teleport_platform with carry_hero=false: the hero is
	# NOT carried (the platform leaves from under him — the
	# official's hero never rides through a wrap), and the shape is
	# disabled for one step so the engine's delayed drag cannot fling
	# him by the wrap delta. The direction reverses L->R when a hero
	# RIDING this mover reaches conveyor_reverse_cx (centre x); after
	# the flip it stays +1 (no R->L reversal observed — recorded gap).
	# Positions are node CENTRES; lo/hi are data LEFT edges, so the
	# wrap bounds shift by half the width.
	if _teleport_pending_reenable:
		_teleport_pending_reenable = false
		if _shape != null:
			_shape.disabled = false
	if elapsed < conveyor_start_delay:
		return  # frozen at the load positions
	var dir := conveyor_dir_shared
	if dir < 0.0 and _player_standing() and player != null \
			and player.feet_pos().x <= conveyor_reverse_cx:
		conveyor_dir_shared = 1.0
		dir = 1.0
	var half_w := rect.size.x * 0.5
	var span := conveyor_hi - conveyor_lo
	var nx := position.x + dir * conveyor_speed * delta
	var wrapped := false
	if nx < conveyor_lo + half_w:
		nx += span
		wrapped = true
	elif nx > conveyor_hi + half_w:
		nx -= span
		wrapped = true
	if wrapped:
		_teleport_platform(Vector2(nx, position.y), false)
	else:
		position = Vector2(nx, position.y)
	queue_redraw()


func _sink_step(delta: float) -> void:
	# D14 sink-on-board (L070). Two behaviours, both driven here
	# (the oneway clock is nominal for these platforms: dx/dy are
	# 0, so the clock would hold them at rest -- the sink is the
	# only motion).
	if sink_group != "":
		# Linked group (the five staircase blocks): arm on the
		# FIRST board of any block in the attempt; the timer runs
		# whether or not the hero stays on the blocks.
		if d14_stair_arm_at < 0.0 and _player_standing():
			d14_stair_arm_at = elapsed
		var sink := 0.0
		if d14_stair_arm_at >= 0.0:
			# D14 fix-round 1 (M-15): arming is 148 fr (4.93 s),
			# measured first-board -> sink (f15164 -> f15312);
			# the shipped 5.0 s was 2 fr late.
			sink = clampf(sink_rate * (elapsed - d14_stair_arm_at - 148.0 / 30.0),
					0.0, sink_max)
		# Sink_max reached: cycle reset (arm off, sink 0). The
		# teleport below carries a standing rider up to median.
		if sink >= sink_max:
			d14_stair_arm_at = -1.0
			sink = 0.0
		var target := start_pos + Vector2(0.0, sink)
		if sink < _prev_sink:
			# A reset/teleport happened (sink dropped): carry a
			# standing rider up by the teleport delta. Each block
			# detects its own teleport, so the carry does not
			# depend on node order -- only the block the hero
			# stands on carries him.
			_teleport_platform(target)
		else:
			position = target
		_prev_sink = sink
		return
	# Pillar 2 (per-node sink): D14 fix-round 3, rev. 3.8 (M3-1/M3-2).
	# Law (DESIGN-SPEC rev. 3.8 §7 D14-4, measured from the official
	# video, fix-round3/probes/m32_pillar2_scan.csv + m32_analyse.py):
	# the sink NEVER STARTS while the hero stands aboard (top pinned
	# at rest for stands of any length, officially up to 102 fr);
	# after he leaves, a 45-fr (1.5 s) arming timer runs (measured
	# unboard -> sink 39-56 fr, median 44); re-boarding before it
	# expires cancels the timer. When it expires with the hero off
	# the pillar, the pillar sinks riderless at sink_rate to sink_max
	# (480 px, fully below the frame) and STAYS down until a retry
	# (reset_state clears _sink/_sink_arm_at) -- no auto-return, no
	# reset on unboard. A hero who boards an ALREADY-SINKING pillar
	# rides it down: the sink continues and the rider is carried by
	# the exact per-frame delta + a snap of his feet to the new top
	# (carry_snap, M3-1). The _oneway_step snap + continuous carry
	# never run for sink platforms (the sink branch returns early),
	# so both are applied here -- without them the rider lags
	# ~0.05 px/frame, unboards past the 4-px standing window at
	# ~21 fr, and is left floating (M3-1, old law). No official
	# episode shows a mid-sink boarding, so the ride-down is the
	# carry rule, not a measured episode.
	if _player_standing():
		_sink_arm_at = -1.0
		if _sink > 0.0:
			var _old_y := position.y
			_sink = minf(_sink + sink_rate * delta, sink_max)
			position = start_pos + Vector2(0.0, _sink)
			_prev_sink = _sink
			if carry_snap and player != null and player.velocity.y >= 0.0:
				player.global_position += Vector2(0.0, position.y - _old_y)
				if player.velocity.y > 0.0:
					player.velocity.y = 0.0
				var _new_top := position.y - rect.size.y * 0.5
				player.global_position.y += _new_top - player.feet_pos().y
				if player.velocity.y > 0.0:
					player.velocity.y = 0.0
		return
	# Once a sink has STARTED it runs to sink_max without pause:
	# the 45-fr arming gates only the start from rest. (A mid-sink
	# jump-off must not freeze the pillar mid-air -- every official
	# sink is a continuous 97-98 fr run.)
	if _sink > 0.0:
		_sink = minf(_sink + sink_rate * delta, sink_max)
		position = start_pos + Vector2(0.0, _sink)
		_prev_sink = _sink
		return
	if _sink_arm_at < 0.0:
		_sink_arm_at = elapsed
	if elapsed - _sink_arm_at >= 45.0 / 30.0:
		_sink = minf(_sink + sink_rate * delta, sink_max)
		position = start_pos + Vector2(0.0, _sink)
		_prev_sink = _sink


func _oneway_step(_delta: float) -> void:
	# D14: sink_on_board platforms are driven by the sink logic,
	# not the oneway clock -- branch before the clock.
	if sink_on_board:
		_sink_step(_delta)
		return
	# R-4 (Door-6 recheck-fix pass 1): every teleport of a one-way
	# mover goes through _teleport_platform (exact manual carry of
	# a standing hero + one-frame shape disable). The plain
	# `position = ...` assignment is used only for continuous motion.
	# D7-D2 (pass 2): start_delay freezes the mover at rest for N
	# seconds after load (L026 A: first rest ~2.1 s vs steady 1.0 s);
	# first_period/first_rest_a stretch ONLY the first cycle (L030 E:
	# rest_a' = first_rest_a, rest_b' = first_period - first_rest_a
	# - travel - return). `start_delay` shifts the phase AFTER the
	# freeze, so the first rest is start_delay + rest_a.
	var eff_period := period
	var eff_rest_a := rest_a
	var eff_rest_b := rest_b
	var phase_shift := 0.0
	if first_period > 0.0 and elapsed < first_period:
		eff_period = first_period
		eff_rest_a = first_rest_a
		eff_rest_b = first_period - first_rest_a - travel - return_dur
	elif first_period > 0.0:
		# Steady cycles after the long first cycle: the phase is
		# relative to first_period (the steady cycle starts when the
		# first cycle ENDS; without the shift the cycle-2 bottom
		# rest is 1.95 s instead of 3.95 s — caught by the gx_motion
		# probe, 28 Nov 2026).
		phase_shift = first_period
	var p := fposmod(elapsed - phase_shift, eff_period)
	if start_delay > 0.0:
		if elapsed < start_delay:
			p = 0.0
		else:
			p = fposmod(elapsed - start_delay, period)
	# D7-D2 FIX (recheck-fix pass 3): hero-triggered rise — see the
	# member comment above rise_on_board for the two modes. The wrap
	# test (p < _prev_p) reads the FINAL phase of the previous frame:
	# for stretch that is the frozen clock, for fixed the wall clock.
	if rise_on_board and rise_mode == "stretch":
		# The phase clock is (elapsed - rise_wait_accum): recompute p
		# from the frozen clock BEFORE deciding whether to wait (the
		# wall-clock p keeps advancing during a wait and would pass
		# rest_a after 2.2 s, ending the freeze on the clock).
		p = fposmod(elapsed - phase_shift - rise_wait_accum, eff_period)
		if not _rise_triggered and p < eff_rest_a:
			rise_wait_accum += _delta
			p = fposmod(elapsed - phase_shift - rise_wait_accum, eff_period)
			if _player_standing():
				if _rise_pending_at < 0.0:
					_rise_pending_at = elapsed
					# D-28-5: board time for the wipe clock — the
					# first slide-in block starts crossing the gap
					# on boarding, 0.55 s before the first landing.
					_wipe_board = elapsed
				elif elapsed - _rise_pending_at >= rise_delay:
					# Fire: jump the clock forward to the FIRST STEP
					# (rest_a + travel/steps for a stepped profile):
					# the official's first step LANDS at rise-start
					# (board+0.55 s), not one step-interval later
					# (pass 4, D-28-2: board->first-step was 1.60 s
					# vs official 0.567 s). A linear profile keeps
					# the old rest_a jump (travel starts now).
					var first_step := eff_rest_a
					if move_profile == "stepped" and steps >= 2 and travel > 0.0:
						first_step = eff_rest_a + travel / float(steps)
					rise_wait_accum -= first_step
					_rise_triggered = true
					_rise_pending_at = -1.0
					p = fposmod(elapsed - phase_shift - rise_wait_accum, eff_period)
			else:
				_rise_pending_at = -1.0
				# D-28-5: stepped off before the fire — no board,
				# no wipe cycle.
				_wipe_board = -1.0
				_wipe_trel = -1.0
		# Phase wrap (on the frozen clock): a new cycle starts, wait again.
		if _prev_p >= 0.0 and p < _prev_p:
			_rise_triggered = false
			_wipe_board = -1.0
			_wipe_trel = -1.0
			_wipe_in_return = false
	elif rise_on_board and rise_mode == "fixed":
		# The phase clock keeps running; the wrap ends the triggered
		# rise (the platform teleports down with a standing hero via
		# the drop test below). Arming resets at the wrap.
		if _prev_p >= 0.0 and p < _prev_p:
			_rise_triggered = false
			_rise_pending_at = -1.0
		if not _rise_triggered:
			if _player_standing():
				if _rise_pending_at < 0.0:
					_rise_pending_at = elapsed
				elif elapsed - _rise_pending_at >= rise_delay:
					_rise_triggered = true
					_rise_trigger_wall = elapsed
					_rise_pending_at = -1.0
			else:
				_rise_pending_at = -1.0
	var in_return := p >= eff_rest_a + travel + eff_rest_b
	var in_sink := return_mode == "sink" and in_return \
		and (p - eff_rest_a - travel - eff_rest_b) < return_sink
	var in_return_hide := (return_mode == "hide" and in_return) \
		or (return_mode == "sink" and in_return and not in_sink)
	if rise_on_board and rise_mode == "fixed":
		# The platform is visible at the bottom (untriggered) or at
		# the top (triggered) — never in a return/hide leg: the
		# return IS the phase wrap (return 0.0, instant reset).
		in_return = false
		in_sink = false
		in_return_hide = false
	# D-28-5: wipe clock follows board time (not the phase clock —
	# the phase jumps at the fire, so the gap-crossing segment
	# before the first landing has no phase representation).
	if rise_on_board and rise_mode == "stretch" and _wipe_board >= 0.0:
		_wipe_trel = elapsed - _wipe_board
		_wipe_in_return = in_return
	else:
		_wipe_trel = -1.0
		_wipe_in_return = false
	_hidden_now = in_return_hide
	# D7-D2 FIX (pass-2 probe gx_precheck, 28 Nov 2026): the pass-1
	# hide leg NEVER re-enabled the shape — _teleport_pending_reenable
	# is set only by a STANDING teleport, and the hero is never
	# standing on a hidden platform, so after the first hide leg C
	# stayed non-solid forever (measured: still disabled at t=12/14/
	# 20/24, cycles 2-3 bottom rest) — a softlock on a missed jump.
	# The hide leg now records _hide_disabled, and the shape is
	# re-enabled here the moment the hide leg ends.
	if not in_return_hide:
		if _teleport_pending_reenable:
			_teleport_pending_reenable = false
			if _shape != null:
				_shape.disabled = false
		if _hide_disabled:
			_hide_disabled = false
			if _shape != null:
				_shape.disabled = false
	# D14 fix round (cycle 1, rev. 2; story corrected cycle 3):
	# PERSISTENT carry snap. The one-shot re-snap (rev. 1) held the
	# hero exactly on the top for one tick (feet 414.0 at t=12.517)
	# but he fell again the next tick (416.9, then 422.1) and the
	# flag was spent, so the ride still failed. The engine does not
	# re-attach a rider after the shape-disable frame -- is_on_floor
	# stays false even with his feet exactly on the top -- so the
	# snap must run EVERY tick while he rides a carry_snap platform.
	# What the snap IS: a BOUND, not the ride -- each tick resets him
	# to the top and prevents the embedding growing past 12 px
	# (without it, rev. 1 showed the hero falls away). The rev-3
	# standing override in _teleport_platform is the load-bearer for
	# the step carry (422.1 inside [top-1, top+12]). At the L066
	# step-2 dwell (top 414) the sampled feet sit 416.9-422.1, NOT
	# from generic physics: the gap between the step-2 top (414) and
	# the overhead bar's bottom (386) is 28 px while the hero is
	# 39 px tall, so his head clips 2.9-8.1 px into the solid bar and
	# the bar's depenetration pushes him down post-snap (a ~0.75 s
	# visual head-clip, recheck item). At the step-3 teleport he does
	# NOT ride to the step-3 top (378): _teleport_platform normalizes
	# feet exactly onto the new top, erasing the pre-teleport
	# embedding, and the body then overlaps the bar by 36 px -- MTV
	# up 36 vs down 47, so the engine ejects him UP onto the bar
	# (feet 342.5) with an 11 px margin, phase-independent; he walks
	# left on the bar to the door. Gated only by the data field and
	# the geometry (feet at or up to 12 px below the top, centre over
	# the span, not rising) -- a hero who jumped (vy<0), walked off
	# (x outside the span), or fell past (feet >12 px below the top)
	# is not snapped.
	if carry_snap and _shape != null and not _shape.disabled \
			and player != null and player.velocity.y >= 0.0:
		var _top := position.y - rect.size.y * 0.5
		var _feet := player.feet_pos()
		if _feet.y >= _top - 1.0 and _feet.y <= _top + 12.0 \
				and _feet.x >= position.x - rect.size.x * 0.5 - 4.0 \
				and _feet.x <= position.x + rect.size.x * 0.5 + 4.0:
			player.global_position.y += _top - _feet.y
			if player.velocity.y > 0.0:
				player.velocity.y = 0.0
	var f_new := _oneway_f(p, eff_rest_a, eff_rest_b)
	if rise_on_board and rise_mode == "fixed":
		# Untriggered: hold at the bottom whatever the phase says.
		# Triggered: travel (rise_delay after boarding) then hold at
		# the TOP until the phase wraps — the top rest absorbs the
		# slack. The wrap itself is the return: f drops 1 -> 0 and
		# the drop test below teleports the platform (carrying a
		# standing hero) down.
		if not _rise_triggered:
			f_new = 0.0
		else:
			var tp := elapsed - _rise_trigger_wall
			var u := clampf(tp / travel, 0.0, 1.0) if travel > 0.0 else 1.0
			if move_profile == "stepped" and steps >= 2:
				f_new = floor(u * float(steps)) / float(steps)
			else:
				f_new = u
	var tele := false
	# Instant reset wrap: f drops by more than half the range in one
	# frame (return 0.0, or the end of a hide leg). D7-D2: the old
	# test (_prev_f > 0.5 and f_new < 0.5) ALSO fired when f crossed
	# 0.5 smoothly — the sink return (f 1.0 -> -0.1) and a slide
	# return both cross it — a spurious one-frame shape disable for a
	# standing hero. The drop test only fires on a genuine teleport.
	if _prev_f - f_new > 0.5:
		tele = true
	# Stepped profile: the quantized f jumps by exactly 1/steps per
	# step; dwells have Δf == 0, so any jump > half a step is a
	# teleport of one whole step.
	if move_profile == "stepped" and steps >= 2 and absf(f_new - _prev_f) > 0.5 / float(steps):
		tele = true
	var target := start_pos + move_offset * f_new
	if tele:
		_teleport_platform(target)
	else:
		# D14 fix round (cycle 1, rev. 3.5): CONTINUOUS carry for
		# a carry_snap platform. The plain `position = target`
		# assignment relies on the engine's floor carry, which
		# moves a rider at only ~50 px/s on a 90 px/s linear rise
		# (measured L070 E lift, cycle 1) -- the rider falls
		# behind ~0.2 px/frame and drops off once he exits the
		# per-tick snap's 12-px window. A stepped mover does not
		# need this (its steps teleport via _teleport_platform,
		# which carries the rider by the exact delta). For a
		# carry_snap platform in continuous motion, move a
		# standing rider by the platform's exact per-frame delta,
		# so he tracks it 1:1. Gated by the same window as the
		# per-tick snap (feet at or up to 12 px below the top,
		# centre over the span) -- a hero who jumped, walked off,
		# or fell past is not carried.
		if carry_snap and player != null:
			var _ctop := position.y - rect.size.y * 0.5
			var _cfeet := player.feet_pos()
			if _cfeet.y >= _ctop - 1.0 and _cfeet.y <= _ctop + 12.0 \
					and _cfeet.x >= position.x - rect.size.x * 0.5 - 4.0 \
					and _cfeet.x <= position.x + rect.size.x * 0.5 + 4.0:
				player.global_position += target - position
				if player.velocity.y > 0.0:
					player.velocity.y = 0.0
		position = target
	_prev_f = f_new
	if in_return_hide:
		# Full retract: invisible AND non-solid for the return leg.
		if _shape != null:
			_shape.disabled = true
			_hide_disabled = true
	if shed:
		_update_shed(p)
	if pillar_to > 0.0 or (shed and (_shed1_at >= 0.0 or _shed2_at >= 0.0)):
		# The drawn pillar height and the falling shed pieces change
		# in local coords every frame, so the node must redraw (a
		# plain position change does not re-run _draw).
		queue_redraw()
	# D14: boarding the E left lift resets the staircase arming
	# timer (he has left the staircase for good, §7 D14-4 rule
	# iii). Idempotent -- it fires every frame he stands on the
	# lift. Guarded by _d14_e_lift so no other oneway platform
	# touches the group state.
	if _d14_e_lift and _player_standing():
		d14_stair_arm_at = -1.0
	# D7-D2 FIX (pass 3): remember this frame's FINAL phase for the
	# next frame's wrap test (p < _prev_p) in the trigger logic above.
	_prev_p = p


func _teleport_platform(target: Vector2, carry_hero := true) -> void:
	# R-4: move the platform to `target` in one frame WITHOUT
	# imparting a partial/delayed carry to a standing hero. The
	# engine does not carry a hero on an instant teleport (measured
	# hero_dx -2.5 vs plat_dx +222, then a delayed ~+185 px drag
	# over 0.25 s), so the hero is moved here by the EXACT delta —
	# his relative position on the platform is preserved — and the
	# shape is disabled for this one physics step so the engine's
	# delayed carry cannot add a second displacement on top. The
	# shape is re-enabled at the top of the next _oneway_step.
	# D7-D2: `carry_hero=false` (conveyor wrap) moves the platform
	# WITHOUT the hero — the platform leaves from under him (the
	# official's hero never rides through a wrap). The shape is
	# still disabled for one step when he stands on it: without
	# that, the delayed drag would fling him by ~the wrap delta.
	var delta_pos: Vector2 = target - position
	var standing := _player_standing()
	# D14 FIX ROUND (cycle 1, rev. 3): carry_snap standing override.
	# The per-tick snap holds the rider's feet exactly on the top,
	# but `is_on_floor()` stays false after the shape-disable frame
	# (the engine never re-attaches him), so `_player_standing()`
	# reads false at the NEXT step and this teleport leaves him
	# behind -- measured L066 step 3 (t=8.283): standing=false,
	# platform rose 414->378, hero fell from 414. For a carry_snap
	# platform the feet-on-top GEOMETRY is the standing test (same
	# bounds as the per-tick snap: feet at or up to 12 px below the
	# top, centre over the span, not rising). Scoped to carry_snap
	# only -- every other platform keeps the is_on_floor gate.
	if carry_snap and not standing and player != null \
			and player.velocity.y >= 0.0:
		var _top0 := position.y - rect.size.y * 0.5
		var _f0 := player.feet_pos()
		if _f0.y >= _top0 - 1.0 and _f0.y <= _top0 + 12.0 \
				and player.global_position.x >= position.x - rect.size.x * 0.5 \
				and player.global_position.x <= position.x + rect.size.x * 0.5:
			standing = true
	# D14 FIX ROUND (cycle 1, rev. 5; gated to carry_snap in cycle 2,
	# S4): do NOT carry a hero whose feet are ABOVE this platform's
	# top -- he is standing on a HIGHER platform that sits within
	# _player_standing()'s symmetric 4-px tolerance of this top, and
	# the teleport would drag him down with it. Measured L070 rev. 5:
	# the E lift's return teleport (top 100 -> rest 560) carried the
	# hero who had hopped onto the top-left bar (feet 98, 2 px above
	# the lift's top) down to 560. Feet at or below the top (sunk up
	# to 12 px, the snap bound) still count as standing. Gated to
	# carry_snap: the guard was written for the L070 drag case (a
	# carry_snap platform); every other platform keeps the
	# pre-cycle-1 behaviour (no guard).
	if carry_snap and standing and player != null:
		var _top1 := position.y - rect.size.y * 0.5
		if player.feet_pos().y < _top1 - 1.0:
			standing = false
	if standing and _shape != null:
		_shape.disabled = true
		_teleport_pending_reenable = true
	position = target
	if standing and carry_hero and player != null:
		player.global_position += delta_pos
		if carry_snap:
			# D14 fix round (cycle 1): snap the rider exactly onto
			# the new top and kill any falling velocity, so the
			# shape-disable frame cannot leave him embedded below
			# the top. The persistent per-tick snap in _oneway_step
			# keeps him there (rev. 2).
			var new_top := target.y - rect.size.y * 0.5
			player.global_position.y += new_top - player.feet_pos().y
			if player.velocity.y > 0.0:
				player.velocity.y = 0.0
	queue_redraw()


func _update_shed(p: float) -> void:
	# R-1: 3x48 segments. Stage 0 = full 144 (rest_a + start of
	# travel); stage 1 = left 48 shed at 1/3 travel (span [48,144]);
	# stage 2 = right 48 shed at 2/3 travel (span [48,96], 48 wide).
	# Restored to full on reset (p wraps to rest_a -> stage 0).
	var stage := 0
	if p >= rest_a and travel > 0.0:
		var u := clampf((p - rest_a) / travel, 0.0, 1.0)
		if u >= 2.0 / 3.0:
			stage = 2
		elif u >= 1.0 / 3.0:
			stage = 1
	if stage != _shed_stage:
		if stage == 1 and _shed_stage == 0:
			# Left piece sheds: its world centre at the shed moment.
			_shed1_centre = Vector2(position.x - 48.0, position.y)
			_shed1_at = elapsed
		if stage == 2 and _shed_stage == 1:
			_shed2_centre = Vector2(position.x + 48.0, position.y)
			_shed2_at = elapsed
		if stage == 0:
			_shed1_at = -1.0
			_shed2_at = -1.0
		_shed_stage = stage
		_apply_shed_shape()
		queue_redraw()


func _apply_shed_shape() -> void:
	# Collision span follows the drawn span (shape child offset,
	# same technique as _collapse_step: the body keeps moving, only
	# the shape child shrinks — no platform velocity is imparted by
	# the shrink itself).
	if _shape == null or not (_shape.shape is RectangleShape2D):
		return
	var rs: RectangleShape2D = _shape.shape
	if _shed_stage == 0:
		rs.size = rect.size
		_shape.position = Vector2.ZERO
	elif _shed_stage == 1:
		rs.size = Vector2(96.0, rect.size.y)
		_shape.position = Vector2(24.0, 0.0)
	else:
		rs.size = Vector2(48.0, rect.size.y)
		_shape.position = Vector2.ZERO


func _oneway_f(p: float, ra: float, rb: float) -> float:
	# D7-D1 profile: f = 0 at the data rect, f = 1 at rest+offset.
	# ra (f=0) -> linear travel to f=1 over `travel` -> rb
	# (f=1) -> linear return to f=0 over `return_dur`. A 0.0 return
	# is an instant reset: the phase wraps at period and f jumps
	# 1 -> 0 in one frame (the return leg has zero duration, so
	# this branch is never entered with p in it).
	# R-5 (Door-6 recheck-fix pass 1): `move_profile == "stepped"`
	# quantizes the travel fraction (f = floor(u*steps)/steps — one
	# whole-step jump per dwell, as the official C piston rises in
	# 48 px jumps). R-6: `return_mode == "hide"` holds f at 1.0 for
	# the whole return leg (the platform stays at the far end,
	# invisible and non-solid — see _oneway_step — and reappears at
	# rest on the wrap).
	# D7-D2 (pass 2): `ra`/`rb` are the EFFECTIVE rests for this
	# cycle (first-cycle overrides from _oneway_step); `return_mode
	# == "sink"` sinks visibly for the first `return_sink` seconds
	# of the return leg (f 1.0 -> `return_sink_end`, default -0.1 —
	# L028 C pass 4: -0.567, top 340 -> ~716, pillar visibly
	# shortening, shape still solid) and then holds f at
	# `return_sink_end`, hidden, for the rest of the return leg.
	if p < ra:
		return 0.0
	if travel > 0.0 and p < ra + travel:
		var u := (p - ra) / travel
		if move_profile == "stepped" and steps >= 2:
			return floor(u * float(steps)) / float(steps)
		return u
	if p < ra + travel + rb:
		return 1.0
	if return_dur > 0.0:
		if return_mode == "hide":
			return 1.0
		if return_mode == "sink":
			var rt := p - ra - travel - rb
			if rt < return_sink:
				return 1.0 - (1.0 - return_sink_end) * (rt / return_sink)
			return return_sink_end
		return 1.0 - (p - ra - travel - rb) / return_dur
	return 0.0


# Door 13 D13: the drop_bar cycle (L064 only). Periodic trigger
# (MODEL): retracted `off_s`, dropping `drop_s`, extended `on_s`,
# retracting `retract_s`, repeating from retracted at load. The bar
# slides down from / up into the ceiling chrome: its rest
# (extended) rect is the data rect; retracted it sits one full
# height higher (bottom flush with y52, hidden in the chrome).
# Draw + collision follow the live position (live_rect reads
# position); while fully retracted the node draws nothing and its
# shape is disabled. The teeth hazard's lethality is gated by the
# runtime via drop_bar_extended() (teeth lethal only while fully
# extended -- during the 0.13 s drop/retract legs the teeth have
# not yet reached / have already left the ceiling path).
func _drop_step(delta: float) -> void:
	_drop_phase += delta
	match _drop_state:
		0:  # retracted (OFF)
			_drop_f = 0.0
			if _drop_phase >= drop_off_s:
				_drop_state = 1
				_drop_phase = 0.0
		1:  # dropping
			_drop_f = clampf(_drop_phase / drop_s, 0.0, 1.0) if drop_s > 0.0 else 1.0
			if _drop_phase >= drop_s:
				_drop_state = 2
				_drop_phase = 0.0
				_drop_f = 1.0
		2:  # extended (ON)
			_drop_f = 1.0
			if _drop_phase >= drop_on_s:
				_drop_state = 3
				_drop_phase = 0.0
		3:  # retracting
			_drop_f = 1.0 - (clampf(_drop_phase / retract_s, 0.0, 1.0) if retract_s > 0.0 else 1.0)
			if _drop_phase >= retract_s:
				_drop_state = 0
				_drop_phase = 0.0
				_drop_f = 0.0
	position.y = start_pos.y - (1.0 - _drop_f) * rect.size.y
	var hidden := _drop_f <= 0.0
	_retracted = hidden
	if _shape != null:
		_shape.disabled = hidden
	queue_redraw()


# Door 13 D13: true only while the drop_bar is FULLY extended
# (the teeth are lethal only then). Read by the runtime
# (level_runtime.gd _d13_step) and the autopilot's lethal model.
func drop_bar_extended() -> bool:
	return kind == "drop_bar" and _drop_state == 2


# Door 13 D13: the nub318 episodic hide (L064 only). Hidden while
# the flipped hero is on (or rising to) the ceiling with centre-x
# in [nub_x - 16, nub_x + 40] (720) -- the spec's [318,329] (360)
# widened by the hero half-width + 1 frame of travel (D13-NUB).
# The window is derived from the nub's rest x, so the nightmare
# mirror (nub x620, window [604,660]) hides correctly -- a
# hardcoded [620,676] would wall the mirrored hero off at cx 612.5
# before the hide ever fires. Feet < 200 keeps the hide to the
# ceiling zone: a floor hero walking below never hides it, and a
# hero flipping down re-shows it only once his body is clear of
# the nub (feet 200 = body y161-200, the nub ends at y68).
# Live-evaluated every frame, never latched.
func _d13_nub_step() -> void:
	var hide := false
	if player != null and player.gravity_flipped:
		var cx := player.global_position.x
		hide = cx >= _d13_nub_x - 16.0 and cx <= _d13_nub_x + 40.0 \
				and player.feet_pos().y < 200.0
	if hide != _d13_nub_hidden:
		_d13_nub_hidden = hide
		_retracted = hide
		if _shape != null:
			_shape.disabled = hide
		queue_redraw()


# Door 13 fix1: the L061 notch2 episodic fade (F-1). Latched
# on first ceiling contact near the notch: the flipped hero
# settled on the ceiling (feet <= 96, |vy| < 50 -- the
# autopilot's settled definition) with the horizontal gap
# between his body and the notch <= 160 px (720). The fade
# starts 7/30 s after the latch and runs 4/30 s (alpha 1 -> 0);
# at the end the notch is gone (shape disabled, draw skipped
# via _retracted) until the level resets. The latch persists
# through the hero leaving the ceiling (ep2 fades while he
# falls at x497.5, 3 fr after leaving it) -- only a reset
# clears it. During the fade the collision stays live (the
# official hero never touches the notch while it fades); it is
# disabled only when the fade completes.
func _d13_notch2_step(delta: float) -> void:
	if _d13_notch2_gone:
		return
	if not _d13_notch2_latched:
		if player == null or not player.gravity_flipped:
			return
		var feet := player.feet_pos()
		if feet.y > 96.0 or absf(player.velocity.y) >= 50.0:
			return
		var cx := player.global_position.x
		var gap := maxf(_d13_notch2_x - (cx + 7.5), \
				(cx - 7.5) - (_d13_notch2_x + 46.0))
		if gap > 160.0:
			return
		_d13_notch2_latched = true
		_d13_notch2_t = 0.0
		return
	_d13_notch2_t += delta
	var fade_delay := 7.0 / 30.0
	var fade_dur := 4.0 / 30.0
	if _d13_notch2_t < fade_delay:
		return
	var u := (_d13_notch2_t - fade_delay) / fade_dur
	if u >= 1.0:
		_d13_notch2_gone = true
		_retracted = true
		if _shape != null:
			_shape.disabled = true
		modulate = Color(1, 1, 1, 1)
		queue_redraw()
		return
	modulate = Color(1, 1, 1, 1.0 - u)
	queue_redraw()


# Door 13 D13: the L061 falling platform's approach trigger --
# the hero falls TOWARD the platform (velocity.y > 0) with feet
# within trigger_above_px above the top and centre-x over the
# span. A hero rising past it, standing beside it, or walking
# under it never fires it.
func _player_approaching() -> bool:
	if player == null:
		return false
	if player.velocity.y <= 0.0:
		return false
	var feet_y := player.feet_pos().y
	var top := position.y - rect.size.y * 0.5
	if feet_y > top or feet_y < top - trigger_above_px:
		return false
	var cx := player.global_position.x
	return cx >= position.x - rect.size.x * 0.5 \
		and cx <= position.x + rect.size.x * 0.5


func _player_standing() -> bool:
	# Door 20 D20-1: the generic standing check uses the
	# axis-aligned rect, which is wrong for the rotating levers.
	if kind == "lever_slab" or kind == "lever_rotor" or kind == "lever_square" or kind == "lever_bridge" or kind == "lever_swing":
		return _d20_standing()

	if player == null:
		return false
	if not player.is_on_floor():
		return false
	var top := position.y - rect.size.y * 0.5
	if absf(player.feet_pos().y - top) > 4.0:
		return false
	return player.global_position.x >= position.x - rect.size.x * 0.5 and player.global_position.x <= position.x + rect.size.x * 0.5


func _draw() -> void:
	if not draw_enabled:
		return  # schema v4: collision-only platform ("draw": false)
	# Door 8: an appears_when platform/warp draws nothing until it
	# has appeared (L036 W3, L039 lower warp + block); a retracted
	# shaft piece draws nothing while the shaft is open (L036).
	if _appear_hidden or _retracted:
		return
	# Door 18 D18-1: an ABSENT rise slab draws nothing (it has not
	# appeared yet); a DOWN pit bridge draws nothing (the pit is
	# open); a fully retracted pedestal draws nothing.
	if (kind == "rise_slab" and _slab_state == 0) or (kind == "rise_bridge" and _bridge_state == 0) or _ped_gone:
		return
	# Door 19 D19-1: a PARKED popup draws nothing (hidden inside
	# its block). Rev. 3.9 D19-27: a PARKED pit_fill DRAWS (it
	# is the walkway surface over the slot).
	if kind == "popup" and _popup_state == 0:
		return
	if kind == "warp":
		_draw_warp()
		return
	if kind == "spring":
		_draw_spring()
		return
	if kind == "scale":
		# Door 9: a pad draws as a platform-coloured floor block
		# (the protrusion is the only visual cue); a zone
		# (`zone: true`) is invisible -- no pad, no marker.
		if not scale_zone:
			draw_rect(Rect2(-rect.size * 0.5, rect.size), plat_col)
		return
	# Door 21 D21 (06 Dec 2026): Soko draws.
	# climb_shaft is a zone only -- it draws nothing (pale air).
	if kind == "climb_shaft":
		return
	# soko_disc draws as a circle (Ø48) on its 48x48 rect shape.
	if kind == "soko_disc":
		draw_circle(Vector2.ZERO, rect.size.x * 0.5, plat_col)
		return
	# Door 22 (09 Dec 2026): bomb_product draws as a round pot
	# (circle + neck + darker rim #316968, DESIGN-SPEC section
	# 6, draw only) on its rect -- the pot sits on the rect
	# bottom (its landing surface), the neck fills the rest.
	if kind == "bomb_product":
		var _r := rect.size.x * 0.5
		var _cy := rect.size.y * 0.5 - _r
		var _neck_h := rect.size.y - 2.0 * _r
		if _neck_h > 0.0:
			draw_rect(Rect2(-_r, -rect.size.y * 0.5, 2.0 * _r, _neck_h + 4.0), plat_col)
		draw_circle(Vector2(0, _cy), _r, plat_col)
		draw_arc(Vector2(0, _cy), _r - 2.0, 0.0, TAU, 4.0, Color(0.192, 0.412, 0.408))
		return
	# Door 23 (10 Dec 2026): spring_pad draws the T -- the bar
	# (the node rect) in the pad colour #3E6162, the stem below
	# it in plat_col (DESIGN-SPEC section 6). dash_row draws
	# its dash segments in the dash colour #214F67 (the
	# collision is the one-way bounding box, D23-3 fallback).
	# Local coords are centred on the node (position = rect
	# centre); the stem / segments are absolute, so they are
	# offset by the centre here.
	if kind == "spring_pad":
		draw_rect(Rect2(-rect.size.x * 0.5, -rect.size.y * 0.5, rect.size.x, rect.size.y), _d23_pad_col)
		if _d23_stem.size.x > 0.0:
			var _sc := rect.get_center()
			draw_rect(Rect2(_d23_stem.position.x - _sc.x, _d23_stem.position.y - _sc.y, _d23_stem.size.x, _d23_stem.size.y), plat_col)
		return
	if kind == "dash_row":
		var _dc := rect.get_center()
		for _sg in _d23_dash_segs:
			var _sd: Dictionary = _sg
			var _x0 := float(_sd.get("x0", 0.0))
			var _x1 := float(_sd.get("x1", 0.0))
			# D23-3 (rev. 5 fix round 2, Skeptic F4): the official
			# rows are dashes (8-12 px, gaps 8-10 px), not solid
			# lines -- subdivide each segment span into dashes
			# with gaps (10/9 by default; L119 rows carry 8/8,
			# recheck fix round 1 V-4). Collision is unchanged
			# (the full rect, one-way).
			var _dx := _x0
			while _dx < _x1:
				var _dw := minf(_d23_dash_w, _x1 - _dx)
				if d24_fade >= 1.0:
					draw_rect(Rect2(_dx - _dc.x, -rect.size.y * 0.5, _dw, rect.size.y), _d23_dash_col)
				else:
					# SK4-1 (fix round 3): per-pixel dither -- draw
					# the dash as 1 px strips, keeping the fraction
					# d24_fade of the pixels (hash of ABSOLUTE x/y,
					# so the pattern is stable while the density
					# moves with the live teeth tips). At game scale
					# this reads as a uniformly fainter row, and the
					# measured dash fraction tracks the density.
					var _sx := _dx
					while _sx < _dx + _dw:
						for _ry in range(int(rect.size.y)):
							if _d24_dither(_sx, rect.position.y + float(_ry)) < d24_fade:
								draw_rect(Rect2(_sx - _dc.x, -rect.size.y * 0.5 + float(_ry), 1.0, 1.0), _d23_dash_col)
						_sx += 1.0
				_dx += _d23_dash_w + _d23_dash_gap
		return
	# soko_sweep draws as a giant circle (Ø192) with a pale hub hole.
	if kind == "soko_sweep":
		draw_circle(Vector2.ZERO, rect.size.x * 0.5, plat_col)
		# Pale hub hole (palette 64 bg #C1D58E).
		draw_circle(Vector2.ZERO, 24.0, Color(0.757, 0.835, 0.557))
		return
	# reveal_panel draws its current (shrinking) rect -- leftward
	# slide, anchored at the left edge (fix round 1, Skeptic F2).
	if kind == "reveal_panel":
		var _pw := rect.size.x * (1.0 - _d21_panel_t)
		if _pw > 0.0:
			draw_rect(Rect2(-rect.size.x * 0.5, -rect.size.y * 0.5, _pw, rect.size.y), plat_col)
		return
	if kind == "key_cover":
		var _kr := _kc_live_rect()
		if _kr.size.x > 0.0 and _kr.size.y > 0.0:
			draw_rect(Rect2(_kr.position - start_pos, _kr.size), plat_col)
		return

	if kind == "train":
		_draw_train()
		return
	# Door 18 D18-1: the retracting pedestal draws at its live
	# (asymmetric) rect -- the generic centred draw below would
	# centre it on the node and be wrong by up to half the
	# retracted width.
	if _ped_retracting and _live_rect.size.x > 0.0:
		draw_rect(Rect2(Vector2(_live_rect.position.x - start_pos.x, -rect.size.y * 0.5), _live_rect.size), plat_col)
		return
	# Door 19 D19-1 (rev. 3.9 D19-27): the pit_fill draw branch
	# was REMOVED — the block is rigid and the node moves with
	# it, so the generic centred draw below is exact in every
	# state (parked, descending, holding, sinking).
	# Door 10: a runtime-driven live rect draws at its live size
	# (the L050 retract section shrinks; train doors keep 48x48,
	# so their local draw is unchanged by the move).
	# Door 20 D20-1: lever draws (local space; the node is at
	# the pivot / centre and rotated by the step).
	if kind == "lever_slab":
		var _lo := -d20_slab_tail
		var _hi := d20_slab_length
		if d20_slab_mirrored:
			_lo = -d20_slab_length
			_hi = d20_slab_tail
		draw_rect(Rect2(_lo, -d20_slab_thickness * 0.5, _hi - _lo, d20_slab_thickness), plat_col)
		return
	if kind == "lever_rotor":
		draw_rect(Rect2(-d20_rotor_bar_len * 0.5, -d20_rotor_bar_w * 0.5, d20_rotor_bar_len, d20_rotor_bar_w), plat_col)
		# The pivot disc (r24, platform colour -- the official
		# shows no colour difference at the pivot; the disc is
		# the axle marker).
		draw_circle(Vector2.ZERO, d20_rotor_disc_r, plat_col)
		return
	if kind == "lever_square":
		if d20_sq_part == "square":
			draw_rect(Rect2(-d20_sq_side * 0.5, -d20_sq_side * 0.5, d20_sq_side, d20_sq_side), plat_col)
			return
		if d20_sq_part == "shelf":
			var _ds2 := _live_rect.size if _live_rect.size.x > 0.0 else rect.size
			draw_rect(Rect2(-_ds2 * 0.5, _ds2), plat_col)
			return
		if d20_sq_part == "ramp":
			if _d20_sq_ramp_len <= 0.0:
				return
			# CYCLE 2c: pivot-origin draw (node at the pivot, bar
			# extends local +x, flipped by ext in NM) -- mirrors
			# the slab's lo/hi rect.
			draw_rect(Rect2(minf(0.0, _d20_sq_ramp_ext * _d20_sq_ramp_len), -d20_sq_ramp_thickness * 0.5, _d20_sq_ramp_len, d20_sq_ramp_thickness), plat_col)
			return
		return
	if kind == "lever_bridge":
		if _d20_br_state == 6:
			return
		draw_rect(Rect2(-rect.size.x * 0.5, -rect.size.y * 0.5, rect.size.x, rect.size.y), plat_col)
		return
	if kind == "lever_swing":
		if d20_sw_hubs_only:
			# The 6 hub discs (5 static + the moving hub, M-10).
			for i in range(d20_sw_hubs.size()):
				var hub: Array = d20_sw_hubs[i]
				var hp := Vector2(float(hub[0]), float(hub[1]))
				if i == 1:
					hp = _d20_sw_hub_pos
				draw_circle(hp - position, d20_sw_disc_r, plat_col)
			return
		draw_rect(Rect2(-d20_sw_bar_len * 0.5, -d20_sw_bar_w * 0.5, d20_sw_bar_len, d20_sw_bar_w), plat_col)
		return

	var _ds := _live_rect.size if _live_rect.size.x > 0.0 else rect.size
	var r := Rect2(-_ds * 0.5, _ds)
	# Schema v5 animator draws (current animated rect, not the data rect).
	if kind == "visual" and anim != "":
		if anim == "extend" or anim == "pop":
			# _anim_bottom is 483 at spawn (1 px sliver) and grows after
			# the trigger, so this branch serves both states.
			# Stems grow down from the slab: top stays 482, bottom moves.
			var top_l := rect.position.y - start_pos.y
			var bot_l := _anim_bottom - start_pos.y
			draw_rect(Rect2(Vector2(-rect.size.x * 0.5, top_l),
					Vector2(rect.size.x, bot_l - top_l)), plat_col)
			return
		if anim == "slide":
			if slide_period > 0.0:
				# D-28-6: clock-driven slide draws its current
				# [_slide_left, _slide_left + _slide_w] rect — during
				# the collapse retract the width shrinks from the far
				# edge while the C-side edge stays fixed.
				draw_rect(Rect2(Vector2(_slide_left - start_pos.x,
						-rect.size.y * 0.5), Vector2(_slide_w, rect.size.y)), plat_col)
			else:
				draw_rect(Rect2(Vector2(-rect.size.x * 0.5 + _anim_off,
						-rect.size.y * 0.5), rect.size), plat_col)
			if has_serrated:
				_draw_serrated_edge()
			return
		if anim == "collapse" and _collapse_front >= 0.0:
			# Two rects: still-standing slab face + dropped column.
			# Normal (+1): dropped [x, front], standing [front, end].
			# Mirrored (-1): dropped [front, end], standing [x, front].
			var cx := start_pos.x
			var cy := start_pos.y
			var stand: Rect2
			var drop: Rect2
			if sweep_dir < 0.0:
				stand = Rect2(Vector2(rect.position.x - cx,
						rect.position.y - cy),
						Vector2(_collapse_front - rect.position.x, 238.0))
				drop = Rect2(Vector2(_collapse_front - cx,
						rect.position.y - cy),
						Vector2(rect.end.x - _collapse_front, 475.0))
			else:
				stand = Rect2(Vector2(_collapse_front - cx,
						rect.position.y - cy),
						Vector2(rect.end.x - _collapse_front, 238.0))
				drop = Rect2(Vector2(rect.position.x - cx,
						rect.position.y - cy),
						Vector2(_collapse_front - rect.position.x, 475.0))
			if stand.size.x > 0.0:
				draw_rect(stand, plat_col)
			if drop.size.x > 0.0:
				draw_rect(drop, plat_col)
			return
	if kind == "collapsing":
		# Walk surface: shrinking slab-top rect — [front, x+w] normal,
		# [x, front] mirrored (solid ground ahead of the front).
		if _collapse_front >= 0.0:
			if sweep_dir < 0.0:
				var w2 := _collapse_front - rect.position.x
				if w2 > 0.0:
					draw_rect(Rect2(Vector2(rect.position.x - start_pos.x,
							-rect.size.y * 0.5), Vector2(w2, rect.size.y)),
							plat_col)
			else:
				var w2 := rect.end.x - _collapse_front
				if w2 > 0.0:
					draw_rect(Rect2(Vector2(_collapse_front - start_pos.x,
							-rect.size.y * 0.5), Vector2(w2, rect.size.y)),
							plat_col)
			return
	if sharp_group != "":
		# Door 29 fix-round1: visual dash h6 at the segment top
		# (collision h16); purple plat_col when solid, blue when
		# not. Official dash measured h6 (3 rows at 360), on10 /
		# off6 (pitch16), centred on the segment so
		# the pattern mirrors exactly (G14).
		var dcol := plat_col if sharp_solid else sharp_blue
		var centre := r.get_center().x
		var dx := centre - 5.0
		while dx > r.position.x:
			dx -= 16.0
		while dx < r.end.x:
			var x0 := maxf(dx, r.position.x)
			var x1 := minf(dx + 10.0, r.end.x)
			if x1 > x0:
				draw_rect(Rect2(x0, r.position.y, x1 - x0, 6.0), dcol)
			dx += 16.0
		return
	if escape_prox:
		# Door 30 fix cycle 2 (M4): official rungs/top segment
		# are DASHED units, not solid bars (fresh n120/n300/
		# n444 runs: dash on12 / off4 / pitch16, full h8).
		# Centre-anchored so the pattern mirrors exactly
		# (G14); collision rect unchanged. Dark solid /
		# blue non-solid.
		var ecol := plat_col if escape_solid else escape_blue
		var ecentre := r.get_center().x
		var edx := ecentre - 6.0
		while edx > r.position.x:
			edx -= 16.0
		while edx < r.end.x:
			var ex0 := maxf(edx, r.position.x)
			var ex1 := minf(edx + 12.0, r.end.x)
			if ex1 > ex0:
				draw_rect(Rect2(ex0, r.position.y,
					ex1 - ex0, r.size.y), ecol)
			edx += 16.0
		return
	if kind == "dashed" and not solid_now:
		# D7-D2: off_invisible (L029 D + L030 E steps) draws NOTHING
		# when off — the official's off-state dashed squares are
		# pixel-invisible (0-3 brown px/cell). Every other door keeps
		# the shipped faint fill + dashed outline.
		if not off_invisible:
			var faint := plat_col
			faint.a = 0.25
			draw_rect(r, faint)
			_draw_dashed_rect(r, plat_col)
	else:
		# R-6 (Door-6 recheck-fix pass 1): a retracting platform
		# draws nothing during its hide leg.
		if _hidden_now:
			return
		# R-1/R-5 (same round): a shedding mover draws only its
		# remaining span (+ falling shed pieces); a pillar mover
		# draws its column from the mover's bottom down to pillar_to.
		if kind == "moving" and shed:
			_draw_shed_span()
			_draw_shed_pieces()
			_draw_pillar()
			return
		if kind == "moving" and pillar_to > 0.0:
			# D-28-5: while the CURRENT step's wipe is active, the
			# bar itself IS the sliding block — draw it clipped to
			# the wipe span, not full-width (a full bar underneath
			# would hide the staircase: the shaft tread would read
			# 100% from the landing on, and only the gap bar would
			# show). The pillar below stays full-width, so the
			# shape is a staircase: partial tread + full column.
			var cur_rect := _wipe_rect(_current_step())
			if cur_rect.size.x > 0.0:
				if has_shade:
					draw_rect(cur_rect, shade_col)
				else:
					draw_rect(cur_rect, plat_col)
			elif has_shade:
				draw_rect(r, shade_col)
			else:
				draw_rect(r, plat_col)
			_draw_pillar()
			_draw_wipe_blocks()
			return
		# Schema v3: falling/tilting draw IDENTICALLY to solid at rest —
		# same fill, no seam, no outline, no marker, no colour difference.
		# The floor lies. Tilt/rotation only AFTER triggering (in
		# _physics_process, once falling); nothing marks the platform
		# before it fires.
		# Door 26 recheck fix round 1 (F8/F5, D26-14): a
		# `draw_poly` platform draws the polygon instead of its
		# rect fill (the L128 long bar's cut corner, the pill1
		# tapered bump). Draw-only: collision is the rect.
		if not draw_poly.is_empty():
			_draw_poly()
			return
		# EXCEPTION (Fix 1, audit-built-levels): a `moving` platform
		# with an explicit `shade` draws in that shade — it is a
		# travelling step, not a floor that lies, and the official
		# step is a visibly darker block against the mass it rides over.
		if _d9_43_panel:
			# D9-26: draw the live span, not the data rect; the
			# 12x5 tab rides on the panel's top edge while
			# RETRACTED (f2100: x342-353, y262-266 in 360-space =
			# x684-708, y524-534 in 720-space).
			draw_rect(Rect2(Vector2(_d9_43_left - start_pos.x,
					-rect.size.y * 0.5), Vector2(_d9_43_w, rect.size.y)), plat_col)
			if _d9_43_state == 3:
				var _tab_x := _d9_43_left + 154.0 - start_pos.x if rect.position.x == 356.0 \
					else _d9_43_left + _d9_43_w - 178.0 - start_pos.x
				draw_rect(Rect2(Vector2(_tab_x, -rect.size.y * 0.5 - 10.0),
						Vector2(24.0, 10.0)), plat_col)
		elif _d8_38_retract_bar:
			# D8-15: draw the live (possibly retracted) span, not
			# the data rect.
			draw_rect(Rect2(Vector2(_d8_38_left - start_pos.x,
					-rect.size.y * 0.5), Vector2(_d8_38_w, rect.size.y)), plat_col)
		elif kind == "moving" and has_shade:
			draw_rect(r, shade_col)
		elif kind == "visual" and has_shade:
			# Door 24 D24: a shaded visual draws in the shade
			# colour (the L116 pillar shafts, the L117/L118
			# notches and the L119 blue bar are blue #27498D
			# visuals on the gold mass). The notch/shaft rects
			# are decoration only (visual kind, no collision).
			draw_rect(r, shade_col)
		elif kind == "visual" and has_lift_notch:
			# Recheck fix round 2 (V-1): L105 left room notch --
			# drawn at _d21_notch_t of its full 17 px width,
			# anchored at the left (wall) edge, so it retracts
			# leftward into the wall as t -> 0. Local coords: the
			# node is centred on the rect.
			var _nw := rect.size.x * _d21_notch_t
			if _nw > 0.0:
				draw_rect(Rect2(Vector2(-rect.size.x * 0.5, -rect.size.y * 0.5),
						Vector2(_nw, rect.size.y)), plat_col)
		elif kind == "visual" and has_top_notch:
			# Recheck fix round 3 (R2-A4): L105 top room notch --
			# tapered tab below the ceiling, drawn as a polygon
			# (see _draw_top_notch); _d21_top_notch_t selects
			# the full tab (1) or the ~y100 stub (0).
			_draw_top_notch()
		elif kind == "visual" and has_spiral:
			# Door 21 recheck fix round 1 (F-R1-1): L104 spiral
			# glyph -- pale square with mid-green concentric-square
			# spiral lines (replaces the fill entirely).
			_draw_spiral(r)
		elif teeth_edge != "":
			_draw_teeth_edge(r)
		else:
			draw_rect(r, plat_col)
			if comb_side != "":
				# Door 21 recheck fix round 1 (R1-A4): L101
				# staircase comb -- saw-teeth on the mass edge.
				_draw_comb_edge()
		# Recheck fix round 3 cycle 2 (V-R3-1 / F-SK9): the L105
		# top-state column -- a second dark-teal box hanging from
		# the ceiling above the docked lift box. Drawn by the lift
		# node itself so it tracks the box exactly through the
		# push + return slide (its local rect is recomputed from
		# the authoritative _d21_lift_pos every redraw; the node
		# redraws every physics frame). Steady global rect
		# [box_left - 48, 96, 46, 48], centre-anchored scale
		# _d21_col_t about (box_cx -/+ 47, 120): the column sits
		# on the ANTI-push side (left normal, right in nightmare
		# -- _d21_lift_push_dir is runtime-set, +1 / -1; the
		# mirrored steady rect is [box_left + 46, 96, 46, 48]).
		# Draw-only, no collision; invisible at rest (t = 0).
		if kind == "soko_lift" and _d21_col_t > 0.0:
			var _col_cx := -47.0 * _d21_lift_push_dir
			var _col_cy := 120.0 - _d21_lift_pos.y
			var _col_w := 46.0 * _d21_col_t
			var _col_h := 48.0 * _d21_col_t
			draw_rect(Rect2(Vector2(_col_cx - _col_w * 0.5, _col_cy - _col_h * 0.5),
					Vector2(_col_w, _col_h)), plat_col)
		# Door 16 fix round 3 (R3-A1, 03 Dec 2026): the UP piston
		# (L077 P4, the tower's only dir=="up" piston) rises ABOVE
		# the bar, but the builder splits the bar into the segments
		# BETWEEN the piston columns, so no bar segment exists under
		# any piston column — the piston node itself draws its own
		# 48x240 rect. When P4 rises 96 px the vacated lower 96 px
		# of its column (level [960,432,48,96]) shows the salmon
		# background: a notch in the bar's underside. Draw the
		# vacated strip in the bar colour while the piston is up
		# (local rect directly below the body: y +h/2 .. +h/2+rise).
		# Draw-only: the strip is inside the bar body below the walk
		# top, flanked by solid segments — no collision change.
		# Down-pistons are untouched: their vacated area IS the
		# intended slot.
		if kind == "piston" and piston_dir == "up" and piston_open and piston_rise_px > 0.0:
			draw_rect(Rect2(Vector2(-rect.size.x * 0.5, rect.size.y * 0.5),
					Vector2(rect.size.x, piston_rise_px)), plat_col)
		# Door 19 rev. 3.5 D19-9 (HIGH-1): a LATCHED D lift (lifts
		# 1/3/6, L094) is a full column — the official's gaps are
		# dark from the lift top down to the play-area bottom
		# y622. The data rect is a fixed-height block, so when
		# latched its bottom is above y622 (lifts 1/3: y336; lift
		# 6 at its higher plateaus: y574/y478). Draw the extension
		# from the block's bottom to y622 in the platform colour.
		# Draw-only: the mint shaft is below the play surface, no
		# collision change. Lift 5 is excluded (lift_pause_y >= 0
		# — it never latches, it exits the frame). Lift 6's
		# plateaus count too: it waits at a plateau in state 0
		# with _lift_burst > 0, and latches at the final plateau
		# in state 2. While rising (state 1) no extension — the
		# shaft below the moving block stays mint.
		if kind == "lift" and lift_profile == "latch" and lift_pause_y < 0.0:
			var _parked := _lift_state == 2 \
				or (lift_carries_door and _lift_burst > 0 and _lift_state == 0)
			var _bot := position.y + rect.size.y * 0.5
			if _parked and _bot < 622.0:
				draw_rect(Rect2(Vector2(-rect.size.x * 0.5, rect.size.y * 0.5),
						Vector2(rect.size.x, 622.0 - _bot)), plat_col)
		# F-2 (Door-9 corrections): the L044 floor sawtooth rides
		# on the floor's top edge, drawn after the main fill, same
		# colour. Draw-only: no collision change, no hazard.
		if kind == "solid" and has_serrated_top:
			_draw_serrated_top()
		# R2-5 (Door-9 recheck fix 2): the L045 pocket serrations
		# + shaft drip hang below their host rects, drawn after
		# the main fill, same colour. Draw-only: no collision
		# change, no hazard.
		if kind == "solid" and not draw_hanging.is_empty():
			_draw_hanging()
		# Door 12 D12: the Stage B tab rides on the square's
		# side (level coords -> local: node origin is the rect
		# centre). Draw-only; no collision change. The mid tab
		# draws its `half` rect after the 4.3 s retract
		# (set_tab_half); a spawn-hidden top/bottom tab draws
		# nothing (set_tab_spawn_hidden).
		if has_tab and _tab_visible:
			var _tr := _tab_half if (_tab_half_draw and _tab_half.size.x > 0.0) else _tab_full
			draw_rect(Rect2(_tr.position - position, _tr.size), plat_col)


func _draw_train() -> void:
	# Door 10: a train door draws as the TTDoor assembly (dark frame
	# 48x48 + grey panel 32x40, panel base on the bottom edge) in
	# local coords (node centre = rect centre, so the base is
	# +24 local y). Same geometry as door_node.gd, same colours.
	# A pooled node with no live door yet draws nothing; after
	# train-complete the doors fade out (alpha 1 -> 0).
	if _train_hidden or _train_fade <= 0.0:
		return
	var fr := 24.0
	var fc := Color(0.25, 0.25, 0.25)
	fc.a *= _train_fade
	draw_circle(Vector2(0, 0), fr, fc)
	draw_rect(Rect2(Vector2(-fr, 0), Vector2(48.0, 24.0)), fc)
	var pr := 16.0
	var pc := Color(0.78, 0.78, 0.78)
	pc.a *= _train_fade
	draw_circle(Vector2(0, 0), pr, pc)
	draw_rect(Rect2(Vector2(-pr, 0), Vector2(32.0, 24.0)), pc)


func _draw_warp() -> void:
	# Door 8: concentric-square spiral in platform colour (~21x20 px
	# in 360-space, floating, never attached). Hidden while waiting
	# to appear or after being consumed; the dropper keeps drawing
	# while it flees (it leaves the screen on its own).
	if _appear_hidden or _warp_used:
		return
	var s := rect.size
	for f in [1.0, 0.78, 0.56, 0.34]:
		var w: float = s.x * f
		var h: float = s.y * f
		draw_rect(Rect2(Vector2(-w * 0.5, -h * 0.5), Vector2(w, h)), plat_col, false, 2.0)  # fix-round1: outline2 rings w/ gaps (was sharp 4)
	draw_rect(Rect2(Vector2(-3.0, -3.0), Vector2(6.0, 6.0)), plat_col)


func _draw_shed_span() -> void:
	# R-1: the live span only — stage 0 full 144, stage 1 [48,144]
	# (local x -24..+72), stage 2 middle 48 (local x -24..+24).
	var span: Rect2
	if _shed_stage == 0:
		span = Rect2(Vector2(-rect.size.x * 0.5, -rect.size.y * 0.5), rect.size)
	elif _shed_stage == 1:
		span = Rect2(Vector2(-24.0, -rect.size.y * 0.5), Vector2(96.0, rect.size.y))
	else:
		span = Rect2(Vector2(-24.0, -rect.size.y * 0.5), Vector2(48.0, rect.size.y))
	draw_rect(span, plat_col)


func _draw_shed_pieces() -> void:
	_draw_shed_piece(_shed1_centre, _shed1_at)
	_draw_shed_piece(_shed2_centre, _shed2_at)


func _draw_shed_piece(centre: Vector2, at: float) -> void:
	# R-1: a shed 48x48 piece falls straight down in world space
	# from where it was shed (free fall, g = 2200 px/s^2). Display
	# only — no collision. Gone once it leaves the play area.
	if at < 0.0:
		return
	var t := elapsed - at
	if t < 0.0 or t > 2.0:
		return
	var cy: float = centre.y + 1100.0 * t * t
	if cy - rect.size.y * 0.5 > 720.0:
		return
	var local := Vector2(centre.x - position.x, cy - position.y)
	draw_rect(Rect2(local - Vector2(24.0, 24.0), Vector2(48.0, 48.0)), plat_col)


func _current_step() -> int:
	# D-28-5: the step whose band is the platform's current top
	# (0 = rest, 1..steps during the rise). Derived from the live
	# top so it stays right through the stepped jumps.
	if move_profile != "stepped" or steps < 2:
		return 0
	var k := int(round((rect.position.y - (position.y - rect.size.y * 0.5)) / 48.0))
	return clampi(k, 0, steps)


func _wipe_rect(k: int) -> Rect2:
	# D-28-5: the sliding block for step k at the current wipe time,
	# in node-local coords — or an empty rect when step k has no
	# active wipe (outside its [gap entry, full width] window, no
	# board yet, or the return leg). Odd steps slide in from the
	# RIGHT (leading edge = block's left edge), even steps from the
	# LEFT (leading edge = block's right edge), at WIPE_SPEED.
	if move_profile != "stepped" or rise_mode != "stretch" or steps < 2:
		return Rect2()
	if k < 1 or k > steps:
		return Rect2()
	if _wipe_board < 0.0 or _wipe_trel < 0.0 or _wipe_in_return:
		return Rect2()
	var full_t := 1.07 + float(k - 1) * 1.0
	var gap_t := full_t - 240.0 / WIPE_SPEED
	if _wipe_trel < gap_t or _wipe_trel > full_t:
		return Rect2()
	var band_top := rect.position.y - 48.0 * float(k)
	var bx: float
	if k % 2 == 1:
		# From RIGHT: leading edge = block's left edge, starts at
		# the gap's outer edge (shaft_hi + 96) and moves left.
		bx = rect.end.x + 96.0 - WIPE_SPEED * (_wipe_trel - gap_t)
	else:
		# From LEFT: leading edge = block's right edge, starts at
		# the gap's outer edge (shaft_lo - 96) and moves right.
		bx = rect.position.x - 96.0 + WIPE_SPEED * (_wipe_trel - gap_t) - 144.0
	return Rect2(Vector2(bx - position.x, band_top - position.y),
			Vector2(144.0, 48.0))


func _draw_wipe_blocks() -> void:
	# D-28-5 (Door-6 recheck-fix pass 5): the stepped stretch rise
	# (L028 C — the only stepped+stretch+pillar platform in the
	# tower) builds its rise block-by-block. Each step's new 144x48
	# level slides in horizontally from alternating sides (R/L/R/L/R)
	# at WIPE_SPEED (210 px/s), visible crossing the adjacent gap:
	# gap entry -> shaft entry -> full width takes 240/210 = 1.143 s
	# per block, with full width at board+1.07/2.07/3.07/4.07/5.07
	# (the measured anchors — shaft entry is 144/210 = 0.686 s
	# earlier, so the mid-slide tread at board+0.80 is ~58-61% of
	# the shaft, as the official measures). The current step's block
	# is drawn as the BAR itself (see the pillar path above — a full
	# bar underneath would hide the staircase); this draws the
	# OTHER active blocks (the next step's block already crossing
	# its gap above the bar, and the previous step's block finishing
	# its gap crossing below it — the windows overlap by 0.07 s).
	# Same fill colour throughout, so overlaps are invisible.
	# DRAW-ONLY by design: the collision bar still jumps full-width
	# at the step landing (the trigger-probe anchors are unchanged),
	# and the standing hero is still teleported with it. The carry
	# is kept deliberately: the column below the rising bar is a
	# draw-only pillar with NO collision, so without the teleport a
	# standing hero would fall into the shaft the instant the bar
	# jumped — the official avoids that only because its hero JUMPS
	# onto each arriving block (player input). Removing the carry
	# would need a per-step jump mechanic for a standing hero, not
	# a profile fix; the crossing (driver rides the bar, jumps at
	# the top) passes unchanged. The hero-carry difference stays a
	# disclosed observation, as since pass 4.
	if move_profile != "stepped" or rise_mode != "stretch" or steps < 2:
		return
	var cur := _current_step()
	for k in range(1, steps + 1):
		if k == cur:
			continue
		var wr := _wipe_rect(k)
		if wr.size.x > 0.0:
			draw_rect(wr, plat_col)


func _draw_pillar() -> void:
	# R-5: the solid column from the mover's bottom down to the
	# shaft floor (pillar_to, level y). At rest the mover's bottom
	# sits at/below pillar_to, so nothing is drawn; as the mover
	# rises the column grows UPWARD from pillar_to behind it.
	if pillar_to <= 0.0:
		return
	var top_local := rect.size.y * 0.5
	var bot_local := pillar_to - position.y
	if bot_local <= top_local:
		return
	draw_rect(Rect2(Vector2(-rect.size.x * 0.5, top_local),
			Vector2(rect.size.x, bot_local - top_local)), plat_col)


func _draw_spiral(r: Rect2) -> void:
	# Door 21 recheck fix round 1 (F-R1-1): L104 spiral glyph --
	# pale square (palette bg) with mid-green concentric-square
	# spiral lines, per the s4 rest frame (zoom sk_spiral_R4_524_342:
	# 3 nested square outlines + centre square). The green sampled
	# ~(95,140,90); the fill is the palette bg #C1D58E. Draw-only:
	# decor, no collision. `r` is the local draw rect (live rect).
	# Recheck fix round 2 (F-SK3): outline width 2.0 -> 3.0 -- the
	# official's lines are ~3 px (720) with narrow pale gaps (green
	# 0.52-0.61 / pale 0.23-0.28 per glyph box); at 2.0 mine read
	# pale-dominant (pale 0.60 / green 0.40). At 3.0 the green
	# fraction computes to ~0.58, matching the official's 0.57.
	# NOTE: this is the PLATFORM spiral (L104 glyph visuals). The
	# hazard_node.gd _draw_spiral (D16 spiral_trap, L076) is a
	# different function and is NOT touched.
	draw_rect(r, Color(0.757, 0.835, 0.557))
	var green := Color(0.37, 0.55, 0.35)
	var cx := r.get_center().x
	var cy := r.get_center().y
	# Nested square outlines, fractions of the smaller side.
	var s := minf(r.size.x, r.size.y)
	for frac in [0.85, 0.62, 0.40]:
		var half: float = s * frac * 0.5
		draw_rect(Rect2(Vector2(cx - half, cy - half),
				Vector2(half * 2.0, half * 2.0)), green, false, 3.0)
	# Centre filled square.
	draw_rect(Rect2(Vector2(cx - 3.0, cy - 3.0), Vector2(6.0, 6.0)), green)


func _draw_top_notch() -> void:
	# Recheck fix round 3 (R2-A4) + cycle 2 (F-SK11): L105 top room
	# notch -- tapered tab hanging below the ceiling, drawn as a
	# polygon in local coords (the node is centred on the
	# [576,96,28,18] rect, so local y -9 is the ceiling line y96).
	# STEPPED taper (cycle 2 -- the round-3 linear half-width
	# profile was wrong: it narrowed y110 to 16 px and kept the
	# tip symmetric): explicit (depth, left_x, right_x) table in
	# GLOBAL x, measured per-row runs on the official s5 f0020
	# (tight mask): y96 (576,603), y98 (578,603), y100-106
	# (580,601), y108-110 (580,599) flat, y112-113 (588,595)
	# with the tip centre drifted right (591.5 vs rect centre
	# 590). The right edge STEPS, it does not lerp: it holds 603
	# through y99 (d3.9 row) and steps to 601 at y100, holds 601
	# through y107 (d11.9 row) and steps to 599 at y108
	# (recheck fix round 3 cycle 3, Skeptic F-SK13: the cycle-2
	# table lerped d2->d4, giving 602 at y99, and said 600 at
	# d10, giving 600 at y107 -- the official holds 603 through
	# y99 and 601 through y107, both 3 px beyond the shipped
	# edge). The LEFT edge steps the same way: it holds 576
	# through y97 (d1.9 row) and steps to 578 at y98 -- the
	# cycle-2 table lerped d0->d2, giving 577 at y97, which is
	# within tolerance in normal mode but mirrors into a 3 px
	# shortfall at the NM right edge (701 vs the mirrored law
	# 704); the official holds 576 through y97 in BOTH rest
	# frames (s5_f0020 and s5_f0040). The tip step lives between
	# d15.9 and d16.0, so rows through y111 stay flat and y112
	# drops to the 8 px tip.
	# The visible bottom is 4 + 13 * t: t=1 draws the full tab
	# (bottom y113, last dark row y112); t=0 draws the stub
	# (polygon bottom y100, last dark row y99) PLUS a separate
	# 11 px right-anchored remnant rect at y100 -- the official
	# stub's y100 remnant is ragged video flicker (distribution
	# 4/14/18 px modes in 720, right edge 599, mean ~11 px), so
	# a fixed 11 px remnant is the distribution's centre; no
	# fixed value can reproduce frame-to-frame flicker.
	# In nightmare the table is mirrored (left/right flipped
	# about the rect centre -- runtime-set
	# _d21_top_notch_mirrored, like _d21_lift_push_dir), so the
	# tip drifts left there. Draw-only, no collision.
	var table := [[0.0, 576.0, 603.0], [1.9, 576.0, 603.0], [2.0, 578.0, 603.0], [3.9, 578.0, 603.0], [4.0, 580.0, 601.0], [10.0, 580.0, 601.0], [11.9, 580.0, 601.0], [12.0, 580.0, 599.0], [14.0, 580.0, 599.0], [15.9, 580.0, 599.0], [16.0, 588.0, 595.0], [17.0, 588.0, 595.0]]
	var bottom_d := 4.0 + 13.0 * _d21_top_notch_t
	var top_y := -rect.size.y * 0.5
	# Edge x (local) at depth d, lerped between table rows.
	var edge := func(d: float, side: int) -> float:
		var prev: Array = table[0]
		for row in table:
			var rd := float(row[0])
			if d <= rd:
				if rd <= float(prev[0]):
					return float(row[side]) - 590.0
				var f := (d - float(prev[0])) / (rd - float(prev[0]))
				return (float(prev[side]) + (float(row[side]) - float(prev[side])) * f) - 590.0
			prev = row
		return float(prev[side]) - 590.0
	# Mirror flip: local x -> -local x (about the rect centre).
	var lx := func(d: float) -> float:
		var v: float = edge.call(d, 1)
		return -v if _d21_top_notch_mirrored else v
	var rx := func(d: float) -> float:
		var v: float = edge.call(d, 2)
		return -v if _d21_top_notch_mirrored else v
	var pts := PackedVector2Array()
	pts.append(Vector2(lx.call(0.0), top_y))
	pts.append(Vector2(rx.call(0.0), top_y))
	for row in table:
		var d := float(row[0])
		if d <= 0.0 or d >= bottom_d:
			continue
		pts.append(Vector2(rx.call(d), top_y + d))
	pts.append(Vector2(rx.call(bottom_d), top_y + bottom_d))
	pts.append(Vector2(lx.call(bottom_d), top_y + bottom_d))
	for i in range(table.size() - 1, -1, -1):
		var d := float(table[i][0])
		if d <= 0.0 or d >= bottom_d:
			continue
		pts.append(Vector2(lx.call(d), top_y + d))
	draw_colored_polygon(pts, plat_col)
	if _d21_top_notch_t <= 0.0:
		# Stub y100 remnant: 11 px, right-anchored at x599
		# (local -1..+10); mirrored: left-anchored at the
		# mirrored right edge (local -10..+1).
		if _d21_top_notch_mirrored:
			draw_rect(Rect2(Vector2(-10.0, -5.0), Vector2(11.0, 1.0)), plat_col)
		else:
			draw_rect(Rect2(Vector2(-1.0, -5.0), Vector2(11.0, 1.0)), plat_col)


func _draw_comb_edge() -> void:
	# Door 21 recheck fix round 1 (R1-A4): L101 staircase comb --
	# serrated edge on a mass visual's left/right edge (official
	# staircase edges are serrated, comb_amp px out from the edge).
	# Draw-only: same fill colour, no hazard function, no collision
	# change. Local coords: the node is centred on the rect, so the
	# edge is at +/- rect.size.x * 0.5.
	# Recheck fix round 2 (F-SK5): the official's teeth are 3-step
	# RECTANGULAR staircases (plateaus at base+0/+12/+24, e.g.
	# 811/823/835 for mass C; flat 4-row tips; peak-to-peak ~14-16),
	# NOT smooth triangles -- the old triangle code drew a linear
	# ramp and rasterised 2 px short at every tip (833 vs 835).
	# Reworked to stepped rectangles: 5 bands per 15-px tooth --
	# base 2 rows (no extension), mid 4 rows (amp/2), tip 4 rows
	# (amp), mid 4 rows (amp/2), base 1 row -- so the pitch is 15
	# (the old code stepped 14 px while its comment said 15; the
	# comment and the code now agree at 15, matching the official's
	# ~14-16 peak-to-peak). Tips land within 1 row of the official's
	# on all three masses (exact on C and E).
	var top := -rect.size.y * 0.5
	var bot := rect.size.y * 0.5
	var y := top
	# (extension fraction of comb_amp, band height in px)
	var bands: Array = [[0.0, 2.0], [0.5, 4.0], [1.0, 4.0], [0.5, 4.0], [0.0, 1.0]]
	while y < bot:
		for band in bands:
			if y >= bot:
				break
			var ext: float = comb_amp * float(band[0])
			var y2 := minf(y + float(band[1]), bot)
			if ext > 0.0 and y2 > y:
				if comb_side == "right":
					var edge_x := rect.size.x * 0.5
					draw_rect(Rect2(Vector2(edge_x, y),
							Vector2(ext, y2 - y)), plat_col)
				elif comb_side == "left":
					var edge_x := -rect.size.x * 0.5
					draw_rect(Rect2(Vector2(edge_x - ext, y),
							Vector2(ext, y2 - y)), plat_col)
			y = y2


func _draw_serrated_edge() -> void:
	# P-D3-7: jagged/serrated edge on the slide block's RIGHT
	# (trailing) edge — the official L015 block carries ~16 px
	# vertical period, ~12 px horizontal amplitude. Draw-only:
	# same fill colour, no hazard function, no collision change.
	# It is a jagged edge, NOT teeth, so the §8 B-1 teeth rule
	# does not apply — but the edge is still rendered and
	# PIL-measured in the polish verification shots.
	var edge_x := rect.size.x * 0.5 + _anim_off
	var top := -rect.size.y * 0.5
	var tooth := 16.0
	var amp := 12.0
	var y := top
	while y < top + rect.size.y:
		var y2 := minf(y + tooth, top + rect.size.y)
		var ym := (y + y2) * 0.5
		draw_colored_polygon(PackedVector2Array([
			Vector2(edge_x, y),
			Vector2(edge_x, y2),
			Vector2(edge_x + amp, ym),
		]), plat_col)
		y = y2


func _draw_serrated_top() -> void:
	# F-2 (Door-9 corrections, 29 Nov 2026): sawtooth along a solid
	# floor's top edge — DESIGN-SPEC §1 Stage D, measured from the
	# official video (median mask med-D.npy + stable frame f2250):
	# teeth tips y283-286, base y290, x26-333 in 360-space, i.e.
	# tips y566-572, base y580, x52-666 in 720-space; ~39 teeth
	# over 308 columns (pitch ~8 px in 360-space). Draw-only: same
	# fill colour, no hazard function, no collision change — the
	# hero walks over it unharmed in the video (feet y289).
	# Local coords: the node sits at the rect centre, so the top
	# edge is at -rect.size.y * 0.5. The span is inset from the
	# rect edges (floor x4-766 -> teeth x52-666: left inset 48,
	# right inset 100); teeth are 14 px tall (tip y566, base y580)
	# on a 16 px pitch with bases touching.
	var top := -rect.size.y * 0.5
	var tip := top - 14.0
	var left := -rect.size.x * 0.5 + 48.0
	var right := rect.size.x * 0.5 - 100.0
	var pitch := 16.0
	var x := left
	while x + pitch <= right:
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, top),
			Vector2(x + pitch, top),
			Vector2(x + pitch * 0.5, tip),
		]), plat_col)
		x += pitch


func _draw_teeth_edge(r: Rect2) -> void:
	# Door 12 D12 (01 Dec 2026, fix cycle 3): the corridor band's
	# edge IS the teeth -- the solid part is shortened by the tooth
	# depth (12 px, DESIGN-SPEC §6) and the teeth hang from it on
	# a 16 px pitch with bases touching (same pitch/depth as the
	# spec's corridor_close teeth record). Local coords: the node
	# sits at the rect centre (r is already the live rect, so the
	# edge rides with the band while the corridor closes).
	# "down": solid top..(bottom-12), teeth base at bottom-12,
	# tips at bottom (ceiling band). "up": solid (top+12)..bottom,
	# teeth base at top+12, tips at top (floor band).
	# Door 25 D25: the L124 walls carry teeth_pitch/teeth_depth
	# in data (16/10); every other teeth_edge user (D12) carries
	# none, so the hardcoded 12/16 stay as the fallback there.
	var depth := d25_teeth_depth if d25_teeth_depth > 0.0 else 12.0
	var pitch := d25_teeth_pitch if d25_teeth_pitch > 0.0 else 16.0
	if teeth_edge == "down":
		draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y - depth)), plat_col)
		var base_y := r.end.y - depth
		var x := r.position.x
		while x + pitch <= r.end.x:
			draw_colored_polygon(PackedVector2Array([
				Vector2(x, base_y),
				Vector2(x + pitch, base_y),
				Vector2(x + pitch * 0.5, r.end.y),
			]), plat_col)
			x += pitch
	elif teeth_edge == "up":
		draw_rect(Rect2(Vector2(r.position.x, r.position.y + depth),
				Vector2(r.size.x, r.size.y - depth)), plat_col)
		var base_y2 := r.position.y + depth
		var x2 := r.position.x
		while x2 + pitch <= r.end.x:
			draw_colored_polygon(PackedVector2Array([
				Vector2(x2, base_y2),
				Vector2(x2 + pitch, base_y2),
				Vector2(x2 + pitch * 0.5, r.position.y),
			]), plat_col)
			x2 += pitch
	elif teeth_edge == "right":
		# Door 25 D25 (L124 left wall): solid up to (end.x -
		# depth), teeth base there, tips at the right edge --
		# the total extent is the rect, as for up/down.
		draw_rect(Rect2(r.position, Vector2(r.size.x - depth, r.size.y)), plat_col)
		var base_x := r.end.x - depth
		var y := r.position.y
		while y + pitch <= r.end.y:
			draw_colored_polygon(PackedVector2Array([
				Vector2(base_x, y),
				Vector2(base_x, y + pitch),
				Vector2(r.end.x, y + pitch * 0.5),
			]), plat_col)
			y += pitch
	elif teeth_edge == "left":
		# Door 25 D25 (L124 right wall): mirror of "right".
		draw_rect(Rect2(Vector2(r.position.x + depth, r.position.y), Vector2(r.size.x - depth, r.size.y)), plat_col)
		var base_x2 := r.position.x + depth
		var y2 := r.position.y
		while y2 + pitch <= r.end.y:
			draw_colored_polygon(PackedVector2Array([
				Vector2(base_x2, y2),
				Vector2(base_x2, y2 + pitch),
				Vector2(r.position.x, y2 + pitch * 0.5),
			]), plat_col)
			y2 += pitch


func _draw_poly() -> void:
	# Door 26 recheck fix round 1 (F8/F5, D26-14): draw the
	# level-coord polygon (platform colour) instead of the rect
	# fill. Local coords: the node sits at the rect centre, so
	# subtract the node's current position. Draw-only.
	var pts := PackedVector2Array()
	for entry in draw_poly:
		if not (entry is Array) or (entry as Array).size() != 2:
			continue
		var e: Array = entry
		pts.append(Vector2(float(e[0]) - position.x, float(e[1]) - position.y))
	if pts.size() >= 3:
		draw_colored_polygon(pts, plat_col)


func _draw_hanging() -> void:
	# R2-5 (Door-9 recheck fix 2, 29 Nov 2026): exact-measured
	# hanging draw rects on a solid's underside — the L045 pocket
	# serrations (lip + teeth, DESIGN-SPEC §1 Stage E) and the
	# shaft drip. Each entry is [x, y, w, h] in LEVEL coords
	# (720-space), measured from the official video (majority vote
	# over f2325, f2400, med-E — see door9/recheck/fix2/
	# extract_hanging.py). Local coords: the node sits at the
	# rect centre, so subtract the centre. Draw-only: same fill
	# colour, no hazard function, no collision change — the hero
	# walks through that band unharmed in the video (feet 193).
	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	for entry in draw_hanging:
		if not (entry is Array) or (entry as Array).size() != 4:
			continue
		var e: Array = entry
		var r := Rect2(Vector2(float(e[0]) - cx, float(e[1]) - cy),
				Vector2(float(e[2]), float(e[3])))
		draw_rect(r, plat_col)


func _draw_dashed_rect(r: Rect2, col: Color) -> void:
	var seg := 14.0
	var gap := 10.0
	var x := r.position.x
	while x < r.end.x:
		var x2 := minf(x + seg, r.end.x)
		draw_line(Vector2(x, r.position.y), Vector2(x2, r.position.y), col, 3.0)
		draw_line(Vector2(x, r.end.y), Vector2(x2, r.end.y), col, 3.0)
		x += seg + gap
	var y := r.position.y
	while y < r.end.y:
		var y2 := minf(y + seg, r.end.y)
		draw_line(Vector2(r.position.x, y), Vector2(r.position.x, y2), col, 3.0)
		draw_line(Vector2(r.end.x, y), Vector2(r.end.x, y2), col, 3.0)
		y += seg + gap

# Door 21 D21 (06 Dec 2026): Soko step functions. The node
# position is the authoritative centre, pushed via set_deferred
# (D20 lesson: setting `position` on an AnimatableBody2D inside
# _physics_process does NOT stick).
func _d21_disc_step(delta: float) -> void:
	if _d21_disc_dir == 0 or not _d21_disc_rolling:
		return
	var nx := _d21_disc_pos.x + float(_d21_disc_dir) * _d21_disc_speed * delta
	if _d21_disc_target_x >= 0.0:
		if _d21_disc_dir > 0 and nx >= _d21_disc_target_x:
			nx = _d21_disc_target_x
			_d21_disc_rolling = false
		elif _d21_disc_dir < 0 and nx <= _d21_disc_target_x:
			nx = _d21_disc_target_x
			_d21_disc_rolling = false
	_d21_disc_pos.x = nx
	set_deferred("position", _d21_disc_pos)
	queue_redraw()


func _d21_sweep_step(delta: float) -> void:
	# Death fade (MODEL, 0.6-2.8 s lag + <=0.2 s fade): the runtime
	# calls d21_on_death() at the death frame; the fade plays during
	# the death hold (platforms keep stepping while dead).
	if _d21_sweep_fading:
		_d21_sweep_fade_t += delta
		if _d21_sweep_fade_t >= 1.0:
			var a := 1.0 - (_d21_sweep_fade_t - 1.0) / 0.2
			modulate = Color(1, 1, 1, maxf(a, 0.0))
			if a <= 0.0:
				_d21_sweep_fading = false
				_d21_sweep_state = 3
				_d21_sweep_hub = _d21_sweep_rest_hub
				set_deferred("position", _d21_sweep_hub)
				modulate = Color(1, 1, 1, 1)
		queue_redraw()
		return
	match _d21_sweep_state:
		0:  # waiting for the restart delay after load / respawn
			_d21_sweep_t += delta
			if _d21_sweep_t >= _d21_sweep_restart_delay:
				_d21_sweep_state = 1
				_d21_sweep_t = 0.0
		1:  # phase 1: rise at speed1 to the transition hub
			_d21_sweep_hub.y -= _d21_sweep_speed1 * delta
			if _d21_sweep_hub.y <= _d21_sweep_transition_hub:
				_d21_sweep_hub.y = _d21_sweep_transition_hub
				_d21_sweep_state = 2
			set_deferred("position", _d21_sweep_hub)
		2:  # phase 2: rise at speed2 to hub -96 (exit)
			_d21_sweep_hub.y -= _d21_sweep_speed2 * delta
			if _d21_sweep_hub.y <= -96.0:
				_d21_sweep_hub.y = -96.0
				_d21_sweep_state = 3
				_d21_sweep_hub = _d21_sweep_rest_hub
			set_deferred("position", _d21_sweep_hub)
		3:  # done at rest: no mid-attempt re-rise
			pass
	queue_redraw()


# Called by the runtime at the death frame (level_runtime._die).
func d21_on_death() -> void:
	if kind == "soko_sweep" and _d21_sweep_state != 3:
		_d21_sweep_fading = true
		_d21_sweep_fade_t = 0.0


func _d21_lift_step(delta: float) -> void:
	match _d21_lift_state:
		0:  # waiting for board (runtime sets _d21_lift_boarded)
			if _d21_lift_boarded:
				_d21_lift_t += delta
				if _d21_lift_t >= _d21_lift_rise_delay:
					_d21_lift_state = 1
					_d21_lift_t = 0.0
		1:  # rising a 48-px step at rise speed
			_d21_lift_pos.y -= _d21_lift_rise_speed * delta
			_d21_lift_step_px += _d21_lift_rise_speed * delta
			if _d21_lift_step_px >= 48.0:
				_d21_lift_pos.y = _d21_lift_rest_top_y + rect.size.y * 0.5 - 48.0 * float(_d21_lift_steps_done + 1)
				_d21_lift_steps_done += 1
				_d21_lift_step_px = 0.0
				if _d21_lift_steps_done >= 6:
					_d21_lift_state = 3  # at top (top y 146)
				else:
					_d21_lift_state = 2
					_d21_lift_t = 0.0
			set_deferred("position", _d21_lift_pos)
		2:  # holding between steps
			_d21_lift_t += delta
			if _d21_lift_t >= _d21_lift_hold_s:
				_d21_lift_state = 1
				_d21_lift_t = 0.0
		3:  # at top: push bursts while the runtime holds _d21_lift_pushing
			if _d21_lift_returning:
				# Return target: rest centre +/- 192 (spec rest
				# range x760-804 left edge normal, mirrored NM).
				# The slide runs opposite to the push direction.
				if _d21_lift_pos.x >= start_pos.x:
					_d21_lift_return_dir = -1.0
					_d21_lift_return_target_x = start_pos.x + 192.0
				else:
					_d21_lift_return_dir = 1.0
					_d21_lift_return_target_x = start_pos.x - 192.0
				_d21_lift_state = 4
				_d21_lift_t = 0.0
				if _shape != null:
					_shape.disabled = true
				set_deferred("position", _d21_lift_pos)
				queue_redraw()
				return
			# D21-DATA-24: the push direction is runtime-set
			# (_d21_lift_push_dir, +1 normal / -1 NM). The old
			# code hardcoded a rightward push, so in NM the box
			# slid right (away from the mirrored door) while the
			# hero held left -- the NM run timed out at x836.
			if absf(_d21_lift_pos.x - _d21_lift_push_start_x) > 1.0:
				_d21_lift_pushed = true
			if _d21_lift_pushing:
				_d21_lift_push_t += delta
				if _d21_lift_push_phase == 0:
					_d21_lift_pos.x += _d21_lift_push_dir * _d21_lift_push_speed * delta
					_d21_lift_push_px += _d21_lift_push_speed * delta
					if _d21_lift_push_px >= 48.0:
						_d21_lift_pos.x = _d21_lift_push_start_x + 48.0 * _d21_lift_push_dir
						_d21_lift_push_px = 0.0
						_d21_lift_push_phase = 1
						_d21_lift_push_t = 0.0
					set_deferred("position", _d21_lift_pos)
				else:
					if _d21_lift_push_t >= _d21_lift_push_pause:
						_d21_lift_push_phase = 0
						_d21_lift_push_t = 0.0
						_d21_lift_push_start_x = _d21_lift_pos.x
		4:  # returning: slide back toward the rest range (spec:
			# rests x760-804 after the win, mirrored NM). The shape
			# was disabled at the return start (the official's hero
			# is NOT carried by the return slide -- his cx stays 828
			# while the box slides left under him, p6_s5_track
			# t324.4-325.8 -- so the hero drops straight down at
			# cx 828 through the door rect). The box keeps drawing
			# while it slides.
			_d21_lift_pos.x += _d21_lift_return_dir * _d21_lift_push_speed * delta
			if _d21_lift_return_dir < 0.0 and _d21_lift_pos.x <= _d21_lift_return_target_x:
				_d21_lift_pos.x = _d21_lift_return_target_x
				_d21_lift_state = 5
			elif _d21_lift_return_dir > 0.0 and _d21_lift_pos.x >= _d21_lift_return_target_x:
				_d21_lift_pos.x = _d21_lift_return_target_x
				_d21_lift_state = 5
			set_deferred("position", _d21_lift_pos)
		5:  # returned: parked, shape stays disabled until reset
			pass
	# Recheck fix round 3 cycle 2 (V-R3-1 / F-SK9): the top-state
	# column scale-in. The official's column starts growing the
	# frame the lift's live top crosses ~168 during its final
	# rise step (recheck fix round 3 cycle 3, Skeptic F-SK14:
	# measured bracket (166,170] in 720 -- absent at top 170/172,
	# first nub 2x4 px at 164 (ep1) / 4x4 px at 166 (ep2); the
	# cycle-2 bracket (160,162] came from the first 0.30-scale
	# nub because the lane's >=3 px run filter missed the 2 px
	# first nub; midpoint 168) and scales in centre-anchored over
	# ~0.30 s (9 frames at 30 fps: first nub -> full in 9 frames
	# in BOTH episodes, not the cycle-2 8 frames / 0.27 s counted
	# from the 0.30-scale nub; the first nub itself is only
	# ~0.09-0.17 scale, the 0.30-scale nub is the SECOND frame).
	# The scale latches at 1 -- the column stays full through
	# the push + return slide and vanishes only on reset
	# (reset_state clears _d21_col_t).
	# A timer alternative (N frames after the tab flip) fits the
	# same two episodes -- the box rises at a near-constant rate
	# in the final step, so the two laws are unresolvable apart
	# at 30 fps; the position law is shipped (same pattern as
	# the tab's threshold-184 law, same live rect).
	if _d21_col_t < 1.0 and _d21_lift_pos.y - rect.size.y * 0.5 <= 168.0:
		_d21_col_t = minf(1.0, _d21_col_t + delta / 0.30)
	queue_redraw()


func _d21_panel_step(delta: float) -> void:
	if _d21_panel_retracting and _d21_panel_t < 1.0:
		# Leftward slide: retract time = width / speed (mid 0.63 s,
		# bottom 1.27 s, shafts ~0.07 s at 600 px/s; fix round 1).
		_d21_panel_t = minf(1.0, _d21_panel_t + delta * _d21_panel_speed / rect.size.x)
		queue_redraw()


func _d21_notch_step(delta: float) -> void:
	# Recheck fix round 2 (V-1; rate corrected cycle 2, F-SK7):
	# L105 left room notch -- retract toward 0 (fully retracted
	# into the wall) while the lift is away, at 1/0.10 per s (the
	# official retracts over ~0.10 s, s5 f0174->f0178), and snap
	# instantly to 1 (fully out) the frame the lift re-docks (the
	# official pops back in one frame, f0405->f0406).
	# _d21_notch_docked is set by the runtime every frame from the
	# lift's docked state (level_runtime._d21_lift_step). Called from
	# _physics_process for `visual` nodes with has_lift_notch.
	if not has_lift_notch:
		return
	var target := 1.0 if _d21_notch_docked else 0.0
	if _d21_notch_t != target:
		if target > _d21_notch_t:
			# F-SK7: slide-out is instant -- the official notch
			# reappears fully in the single frame the box re-docks.
			_d21_notch_t = 1.0
		else:
			var step := (1.0 / 0.10) * delta
			_d21_notch_t = maxf(0.0, _d21_notch_t - step)
		queue_redraw()


func _d21_top_notch_step(delta: float) -> void:
	# Recheck fix round 3 (R2-A4): L105 top room notch -- snap
	# between full (t=1) and stub (t=0) on the runtime-set
	# _d21_top_notch_short flag (lift live top <= 184). The
	# official shows BOTH transitions inside a single 30 fps
	# frame (shorten f0277->f0278, restore f0405->f0406), so no
	# slide rate is shipped: a 0.10 s slide would show
	# intermediate lengths the official never shows. Called from
	# _physics_process for `visual` nodes with has_top_notch.
	# (delta is unused -- the snap is instant -- but the
	# signature matches the other _d21_*_step functions.)
	if not has_top_notch:
		return
	var target := 0.0 if _d21_top_notch_short else 1.0
	# Recheck fix round 3 cycle 3 (V-R3-2): the runtime sets
	# _d21_top_notch_mirrored every physics frame, but setting a
	# flag does not redraw -- and this node draws exactly once at
	# build (flag default false) until the first t snap. Redraw
	# the once when the flag's value changes, so the NM rest tab
	# renders MIRRORED from the first frame.
	if _d21_top_notch_mirrored != _d21_top_notch_mirrored_drawn:
		_d21_top_notch_mirrored_drawn = _d21_top_notch_mirrored
		queue_redraw()
	if _d21_top_notch_t != target:
		_d21_top_notch_t = target
		queue_redraw()
