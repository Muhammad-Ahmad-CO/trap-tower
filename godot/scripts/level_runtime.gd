class_name TTRuntime
extends Node2D

# Root node of a built level. Owns the per-level rules: hazard death,
# fall death, door win. Exposes deaths / level_completed / dead for the
# game node and the verifier.
#
# DEATH-FLOW CONTRACT (frozen, LEVEL_SCHEMA.md v3): deaths increments
# SYNCHRONOUSLY inside _die(), in the death frame — never at retry
# time. The dead state then holds: hero hidden + player physics off,
# traps held visible (no trap/platform reset until retry). Retry happens
# on an input edge ONLY (key press / screen touch / mouse click,
# ignoring the death frame itself) — TAP-ONLY, NO AUTO-RETRY. The
# 0.6s auto-retry timer from v1.0.3 was REMOVED in v1.0.4 (Round 4,
# Lane Vis decision): the frozen schema says "respawn on TAP (tap-only,
# NO auto-retry)" and the timer contradicted it — a dead player must
# wait for the player's tap, never respawn by itself. At retry the SAME
# player node respawns at spawn and all trap/platform clocks reset, so
# retries are deterministic. _physics_process early-returns while dead:
# no double-death, no win check while dead. The autopilot ends its
# attempt on the deaths increase and rebuilds, so the dead state never
# gates death detection.
#
# DOOR 8 (29 Nov 2026): warp teleport state machine (DESIGN-SPEC rev.
# 2.1 §2/§8). The runtime owns the teleport: it polls the warp nodes
# for overlap each frame; on touch it hides the player + freezes
# physics, shows a black-particle dissolve (the death-burst visual,
# NOT a death -- deaths never increments), waits ~0.78 s (23-24 frames
# @30 fps), then reappears the player at the exit (exit_x = centre-x,
# exit_y = feet-y), velocity 0, falling with the door-wide fall
# gravity. Death checks are skipped during the teleport. _retry resets
# the warp nodes (rest positions, consumers restored, stepper slot 0,
# roamer slot 0, dropper restored, shaft closed, collapse restored)
# via their reset_state(), and clears the teleport state.

var player: TTPlayer = null
var platforms: Array = []
var hazards: Array = []
var door: TTDoor = null
var spawn_feet := Vector2.ZERO
var spawn_centre := Vector2.ZERO
var deaths := 0
var level_completed := false
var dead := false
# Door 8: true while a teleport dissolve is in progress (public: the
# autopilot + probes wait on it). The exit is (centre-x, feet-y).
var teleporting := false
# Door 29 D29 (14 Dec 2026): Sharp carrier layer + published
# state (autopilot/probes read d29_pub / d29_is_nm).
var _d29_layer: TTD29Layer = null
var _d29_id := ""
var d29_pub: Dictionary = {}
var d29_is_nm := false
# Door 30 D30 (15 Dec 2026): Escape carrier layer + published
# state (autopilot/probes read d30_pub / d30_is_nm).
var _d30_layer: TTD30Layer = null
var _d30_id := ""
var d30_pub: Dictionary = {}
var d30_is_nm := false
# Door 31 D31 (15 Dec 2026): Startup carrier layer + published
# state (autopilot/probes read d31_pub / d31_is_nm).
var _d31_layer: TTD31Layer = null
var _d31_id := ""
var d31_pub: Dictionary = {}
var d31_is_nm := false
# Door 32 D32 (15 Dec 2026): Keyrun saw layer (L160) +
# published state (autopilot/probes read d32_pub / d32_is_nm).
var _d32_layer: TTD32Layer = null
var _d32_id := ""
var d32_pub: Dictionary = {}
var d32_is_nm := false

var _death_gen := 0
var _death_process_frame := -1
var _teleport_t := 0.0
var _teleport_warp: TTPlatform = null
var _teleport_exit := Vector2.ZERO
var _burst: TTDeathParticles = null
# Door 9: jump-triggered scale zones (D9-21) collected at setup.
var _scale_jump_zones: Array = []

# Door 10 (30 Nov 2026, DESIGN-SPEC rev. 3.1 §6): the moving door.
# The runtime owns the door-motion state machine (the door node and
# the train/dock/retract platform nodes are dumb: the runtime drives
# their live centres/rects every frame). Public live state for the
# autopilot + probes: door_state / door_cx / door_active /
# door_win_allowed / train_count / train_sink_top. Door 12 D12:
# door_cy is the live door BASE-y (the rise kind moves it up from
# the home base; every other kind holds it at the home base) --
# the autopilot's progress metric reads it for door_motion levels.
var door_state := ""
var door_cx := 0.0
var door_cy := 0.0
var door_active := true
var door_win_allowed := true
var train_count := 0
var train_sink_top := 0.0
var _dm := {}
var _dm_kind := ""
var _door_home := Vector2.ZERO
var _door_cx := 0.0
var _door_sink_dy := 0.0
var _dm_t := 0.0
var _dm_state := ""
var _dm_state_t := 0.0
# Door 17 D17-4 rev. 3.5 (F-C5a/F-C5b): stage-time (_d17_level_t) at which
# the travel_sine door teleported (the trigger crossing frame). The
# rise ease-out and the drift bounce are both measured from this
# trigger, NOT from an absolute stage-time (the old sine_top_at_s
# 5.37 was trigger+0.94 only because this run's trigger fired at
# 4.433). -1.0 while the door is still at rest / before any trigger.
var _dm_trigger_t := -1.0
var _dm_attempt := 0
var _dm_slide_to := 0.0
var _dm_slide_speed := 0.0
var _dm_slide_hop := 0
var _dm_dx_frame := 0.0
var _dm_dissolve_t := 0.0
# L046: approach side (+1 hero comes from the left, -1 from the
# right -- derived from spawn vs door home, so nightmare mirrors
# by construction); the mobile popup cluster (runtime-only lethal
# rect, NOT in hazards[]).
# D10-L046-1 FIXED (fix round 1, 30 Nov 2026 -- see REPORT.md
# addendum): the cluster is PARKED, it does not track the hero.
# Video evidence (fresh frame analysis, fix round 1): the
# "tracks the hero at offset ~0" reading was the hero's OWN
# brown pixels in the y234-241 band -- identical runs centred on
# the hero appear in pre-hop1 frames f090-f142, before ANY cluster
# exists (fixed cluster pops at f143). The real mobile cluster
# fades in at FIXED x384-407 (360) during f305-f309, abutting the
# holding door's left edge (door at 419), while the hero moves
# 358.5->377.5; it is still parked at 384-407 at f465-f475 (hero
# waiting at 370) and at f520 (door long gone to 155, hero at
# 442); the attempt-3 hero JUMPS OVER it (undetected/airborne
# f536-f548, lands 372). It pops when the hero closes to within
# 60 px (720) of the HOLD_FAR door's light edge (same measure as
# the hop triggers) and NEVER moves, NEVER retracts, surviving
# the blink teleport into the next cycle (attempt 2's cluster is
# the one attempt 3 jumps over). A literal offset-0 tracker is
# unimplementable: it spawns overlapping the hero (instant death
# at hop1, L046 unwinnable). The parked cluster is lethal (a
# walking hero dies on it -- attempt-2 death f313, hero walks
# into x373-409) AND winnable (48 px wide vs the 97 px jump --
# attempt-3 jump-over). Pop rect: centre door_cx - 46*dir,
# [centre-24, 472, 48, 12] -- in 720-space [768, 472, 48, 12]
# for the cycle-2/3 door at 838. Popped once per level load;
# teleports do NOT clear it; _retry (a fresh life) does.
# S2-L1 (fix round 1 cycle 2, 30 Nov 2026): the pop gate is ALSO
# evaluated during the hop2 slide (rect from the slide target),
# so the cluster is already fading in before HOLD_FAR begins --
# the video fades it in over f305-f309 while the door is still
# mid-slide. It fades in over 5 frames at the video's 30 fps
# (0.167 s, ~10 physics frames at 60 fps) and is NON-LETHAL
# while fading (lethality starts only at fade 1.0). Rect, park
# position, pop-once-per-load, retry-clear and the <=60 px
# trigger are UNCHANGED by cycle 2.
const L046_CLUSTER_FADE_S := 5.0 / 30.0 # 0.167 s: 5 video frames (f305-f309)
var _l046_cluster_fade := 0.0 # 0 -> 1 over the fade-in; 1.0 = fully lethal
var _l046_cluster_node: TTHazard = null # visual teeth node (NOT in hazards[])
var _l046_dir := 1.0
var _l046_cluster_active := false
var _l046_cluster_rect := Rect2()
# L047: the train pool (nodes sorted by live cx in the direction
# of travel); the exit door materializes after train-complete.
var _train_nodes: Array = []
var _train_boarded := false
var _train_next_step_at := -1.0
var _train_complete_at := -1.0
var _train_sink_dy := 0.0
var _train_exit_at := -1.0
var _train_exit_fade_t := 0.0
var _train_shape_reenable: TTPlatform = null
# L049: bounce-ride state (the spring fires only in SLIDE; the
# carry engages once the hero has bounced and is riding).
var _l049_prev_feet_y := 0.0
var _l049_sink_cx := 0.0 # cx where the door started sinking (fix round 1, M-3: 1030, NOT 1222)
var _l049_riding := false
var _dock_node: TTPlatform = null
# L050: the retract section (solid, identified by its rest rect)
# and the roam step cursor.
var _l050_retract_node: TTPlatform = null
var _l050_walk_band_node: TTPlatform = null # the draw:false walk band over the retract section (fix round 1, L-6)
var _l050_retracted := false
var _l050_retracting := false
var _l050_retract_t := 0.0
var _dm_step_idx := 0
var _dm_step_t := 0.0

# Door 12 D12 (01 Dec 2026, DESIGN-SPEC rev. 3 §6/§7): crossing
# triggers + corridor_close + attempt_timers + C bar. A crossing
# trigger fires when the hero's centre x crosses trigger_cx moving
# in the approach direction (_d12_dir = sign of door_home.x -
# spawn.x, so nightmare mirrors by construction -- the Door-8
# lesson: no hardcoded absolute-x thresholds). The door's live
# centre y (_d12_door_cy) is the rise kind's vertical state; the
# tail of _door_motion_step pushes (cx, cy) every frame.
var _d12_prev_hero_cx := -1.0
var _d12_dir := 1.0
var _d12_door_cy := 0.0
var _d12_corridor: Dictionary = {}
var _d12_corr_t := 0.0
var _d12_corr_state := 0  # 0 open dwell, 1 closing, 2 closed
var _d12_corr_ceiling: TTPlatform = null
var _d12_corr_floor: TTPlatform = null
var _d12_ceil_teeth: TTHazard = null
var _d12_floor_teeth: TTHazard = null
var _d12_ceil_teeth_home := Rect2()
var _d12_floor_teeth_home := Rect2()
var _d12_bar: TTPlatform = null
var _d12_bar_hidden := false
# Fix round 1 (F4): the C bar retracts by symmetric shrink over
# ~1.0 s (not an instant hide). _d12_bar_shrink_t >= 0 while the
# shrink runs; _d12_bar_home is the full rect stamped at build.
var _d12_bar_shrink_t := -1.0
var _d12_bar_home := Rect2()
var _d12_timers: Array = []
var _d12_timer_idx := 0
var _d12_timer_t := 0.0
var _d12_pillar: TTPlatform = null
var _d12_pillar_sink_t := -1.0  # >= 0 while the pillar is sinking
var _d12_bottom_square: TTPlatform = null
var _d12_bottom_slide_t := -1.0  # >= 0 while the square is sliding off
var _d12_mid_tab: TTPlatform = null
# Fix round 1 (F2): the top/bottom square tabs draw retracted at
# spawn (official f907-f1100: top/bottom IN, mid FULL).
var _d12_top_tab: TTPlatform = null
var _d12_bottom_tab: TTPlatform = null

# Door 13 D13 (01 Dec 2026, DESIGN-SPEC rev. 3 §5/§6): the L064
# drop_bar + its teeth. The bar node owns the periodic cycle
# (platform_node.gd _drop_step); the runtime gates the teeth
# hazard's lethality/draw on the bar's extended state
# (set_retracted -- the D7-8 pattern: retracted teeth kill nothing
# and draw nothing) and publishes the state for the autopilot +
# probes (d13_bar_extended, read via the runtime like door_cx).
# Found by (w, h, top) -- mirror-invariant, like the D12 finds.
# The nub318 needs no runtime wiring (the platform node hides
# itself live from the flipped hero's position).
var _d13_bar: TTPlatform = null
var _d13_teeth: TTHazard = null
var d13_bar_extended := false
# Door 15 D15 (02 Dec 2026, DESIGN-SPEC rev. 3 §7 D15-1/2/3):
# toroidal screen-edge wraparound + wrap-triggered reconfiguration.
# Scoped to D15 ONLY: the builder sets d15_wrap_enabled on
# L071-L075 and nowhere else -- every other door's physics is
# untouched (no wrap, no death-check change). The wrap: when the
# hero's body leaves the room on any edge (feet past the bottom,
# head past the top, body edge past a side), the runtime hides the
# player + freezes physics for a REAL off-screen gap (WRAP_GAP_S
# 0.11 s, the measured 0.10-0.13 s -- NOT an instant teleport),
# steering applies during the gap (the runtime reads
# player.input_dir() and accumulates drift, bound +-48 px, spec
# §7 D15-1), then re-enters at the opposite edge (x preserved +
# drift on vertical wraps; y preserved on horizontal wraps;
# velocity PRESERVED -- the hero keeps falling). The fall-death
# check is suppressed while wrapping (M3). The wrap event fires
# at the EXIT (the exit_bottom name): the L071 door_slide (window
# form) and the exit_bottom hazards (window + wrap-count forms)
# fire from it; the bottom-wrap count is per-attempt (reset on
# retry). Double wraps (corner exits, bottom+left -> top+right,
# A2 32.50-32.63) translate both axes. Top->bottom wrap is
# UNOBSERVED in the video -- implemented symmetrically and marked
# here. Public live state for the autopilot + probes: d15_wrapping
# / d15_wrap_edge / d15_wrap_exit_centre / d15_wrap_drift_x /
# d15_bottom_wrap_count / door_cx (the slid door centre).
const D15_WRAP_GAP_S := 0.11
const D15_WRAP_ROOM_W := 1280.0
const D15_WRAP_ROOM_H := 720.0
const D15_WRAP_DRIFT_MAX := 48.0
var d15_wrap_enabled := false
var d15_wrapping := false
var d15_wrap_edge := ""
var d15_wrap_exit_centre := Vector2.ZERO
var d15_wrap_drift_x := 0.0
var d15_bottom_wrap_count := 0
var _d15_wrap_t := 0.0
var _d15_wrap_axes := Vector2.ZERO
var _d15_slide := {}
# Door 16 D16-10 (02 Dec 2026): Palace Final (L076-L080). Scoped
# to D16 ONLY: the builder calls set_d16_extras(level) on L076-
# L080 and nowhere else -- every other door's physics is untouched
# (_d16_level_id is "" there and every D16 step is a no-op).
# The level clock _d16_level_t is live-play time (reset on retry);
# it drives the L079 reveal (6.7 s) and is read by the autopilot.
var _d16_level_id := ""
var _d16_level_t := 0.0
# Door 17 D17-1/D17-4/D17-6 (03 Dec 2026): D17 state. _d17_level_id
# is "" outside L081-L085; _d17_level_t is the attempt clock
# (reset on retry, frozen during the death-hold like _d16_level_t).
# _d17_thin_node is the L081 thinning platform; _d17_track_ball
# its ball; _d17_drift_balls are the L084 drift balls (pass-through
# ball-ball meetings, rev. 3.4 D17-D4b -- no reversal in _d17_step).
var _d17_level_id := ""
var _d17_level_t := 0.0
var _d17_prev_hero_cx := -1.0
var _d17_thin_node: TTPlatform = null
var _d17_track_ball: TTHazard = null
var _d17_drift_balls: Array = []
var _d17_thin_started := false
var _d17_thin_start_t := -1.0
var _d17_gone_t := -1.0
var _d17_fall_fired := false
# Door 18 D18-1 (03 Dec 2026): D18 state. _d18_level_id is "" outside
# L086-L090; _d18_level_t is the attempt clock (reset on retry,
# frozen during the death-hold like _d16/_d17_level_t). _d18_pedestal
# is the L089 retracting pedestal (P1 normal, mirrored P1 in
# nightmare -- found by span + top under the rest door, so the find
# is mirror-safe); _d18_retract_fired is set once the retract has
# started. _d18_sg is the L089 SG spike strip (its teeth are
# gap-masked by the live rise-slab rects, passed each frame in
# _d18_step). _d18_prev_feet_y is the L089 flee_teleport trigger
# test's previous feet y.
var _d18_level_id := ""
var _d18_level_t := 0.0
var _d18_pedestal: TTPlatform = null
var _d18_retract_fired := false
var _d18_sg: TTHazard = null
var _d18_prev_feet_y := -1.0
# Door 19 D19-3 (04 Dec 2026): D19 state. _d19_level_id is "" outside
# L091-L095. _d19_lift6 is the L094 door-carrier lift (kind "lift"
# + carries_door -- found by flag, so the find is mirror-safe: the
# mirrored lift 6 carries the mirrored door). The door rides it:
# panel base = lift top - 4 (the door centre y IS the base y).
var _d19_level_id := ""
var _d19_lift6: TTPlatform = null
# Door 20 D20-1 (05 Dec 2026): D20 state. _d20_level_id is "" outside
# L096-L100. _d20_slab is the L096 slab node (the crush check reads
# its live angle + pivot). The L098 shelf/ramp and the L100 hub
# wiring are done in set_d20_extras (the platform nodes own the
# state; the runtime only links them).
var _d20_level_id := ""
# Door 21 D21 (06 Dec 2026): Soko runtime state (L101-L105 only).
var _d21_level_id := ""
var _d21_level_t := 0.0
var _d21_is_nm := false  # TTState.nightmare at load
# Ceiling saw (L101): the solid [696,0,218,60] (normal) /
# [366,0,218,60] (NM), hidden at load, trigger hero-x >= 588
# (normal) / <= 692 (NM).
var _d21_saw: TTPlatform = null
var _d21_saw_state := 0  # 0 hidden, 1 extending, 2 holding, 3 sliding, 4 done
var _d21_saw_t := 0.0
var _d21_saw_x := 0.0  # rest left edge
var _d21_saw_slide_dir := -1.0  # -1 slides left (normal), +1 right (NM)
# Sliding door (L104): the door slides from its start centre after
# a delay, clamping at the teeth. reset_on_death is false, so the
# slide clock + position are NEVER reset in _d21_reset (they
# persist across deaths; only set_d21_extras re-inits them).
var _d21_slide := false
var _d21_slide_delay := 5.2
var _d21_slide_speed := 15.0
var _d21_slide_dir := 1.0
var _d21_slide_clamp_cx := 1030.0
var _d21_slide_elapsed := 0.0
var _d21_slide_cx := 0.0
var _d21_slide_cy := 0.0
# Maze gate (L103): plugs are solid platforms toggled by the
# runtime (shape enable/disable + visibility). State A (rest):
# door plug IN, flanks OUT, stage-2 OUT. State B: door OUT,
# flanks IN. Stage 2: stage-2 plugs IN as well. OFF on reset.
var _d21_gate_door: TTPlatform = null
var _d21_gate_flanks: Array = []
var _d21_gate_s2: Array = []
var _d21_gate_state := 0  # 0 A, 1 B, 2 B2
var _d21_gate_h4 := Rect2()  # the H4 corridor rect (live)
var _d21_gate_s2_x: Array = []  # stage-2 shaft x-ranges (Vector2 min/max)
# Reveal panels + drop panel (L102).
var _d21_panels: Array = []  # reveal_panel nodes
var _d21_panel_hazard = null  # the drop-panel spikes hazard
var _d21_panel_retracted := false  # MODEL latch: retract on upper-maze reveal
var _d21_panel_redescended := false
var _d21_prev_hero_cx := -1.0
# Climb shafts (L102): hero-rect overlap zones (grown 4 px).
var _d21_climb_zones: Array = []
var _d21_climb_speed := 300.0
# Discs (L102), sweeps (L103), lift (L105).
var _d21_discs: Array = []
var _d21_sweeps: Array = []
var _d21_lift: TTPlatform = null
# Recheck fix round 2 (V-1; height corrected recheck fix round 5,
# F-SK15, rev. 5.14): the L105 left room notch node
# (`visual` [374,400,17,20], lift_notch=True) -- the runtime drives
# its _d21_notch_docked flag from the lift's docked state every
# frame in _d21_lift_step().
var _d21_notch: TTPlatform = null
# Recheck fix round 3 (R2-A4): the L105 top room notch node
# (`visual` [576,96,28,18], top_notch=True) -- the runtime drives
# its _d21_top_notch_short flag from the lift's LIVE TOP every
# frame in _d21_lift_step() (short once the lift top crosses 184
# during its final rise step; full otherwise / on reset).
var _d21_top_notch: TTPlatform = null
# L103 door-entry lift (D21-DATA-3): the official win is a
# scripted rise-and-vanish, not a rect overlap. Trigger: hero
# airborne, feet <= 142, cx in [door_cx+62, door_cx+122] (normal)
# / [door_cx-122, door_cx-62] (NM). Animate to the door centre
# over 0.35 s, then complete the level.
var _d21_entry_lifting := false
var _d21_entry_t := 0.0
var _d21_entry_from := Vector2.ZERO
var _d21_entry_to := Vector2.ZERO

# Door 22 D22 (09 Dec 2026): Bomb runtime state (L106-L110 only).
# _d22_level_id is "" outside L106-L110. _d22_level_t is the ABSOLUTE
# level clock (waves fire on it; it is NEVER reset on death -- the
# D21 slide-clock precedent). _d22_attempt_t is the L110 attempt
# clock (reset to 0 on retry; the L110 bombs / slide / ceiling /
# crumble are attempt-scoped). L106-L109 state is a pure function
# of _d22_level_t (+ the L106 split latch and the L107 landed
# products, which persist across deaths); L110 state is rebuilt
# every attempt in _d22_reset.
var _d22_level_id := ""
var _d22_level_t := 0.0
var _d22_attempt_t := 0.0
# D22-RUNTIME-6 (fix round 1 cycle 3, DESIGN-SPEC rev. 4.3 /
# D22-DATA-43): post-retry respawn grace, on the LEVEL clock.
# After _retry the hero is invulnerable to the D22 kill tests until
# _d22_level_t reaches this value (-1.0 = no grace armed). The
# official hero reappears 1.10-1.94 s after vanishing (p4b_hero.json:
# L106 5.63->7.57, L109 6.17->7.30 / 15.50->16.63 / 21.43->22.53,
# L108 10.70->12.37), during which the level's hazards expire --
# the official NEVER dies twice from one landing. Trap Tower's
# death hold freezes the level clock, so without a grace the
# respawned hero dies ~once per frame inside the still-live hazard
# (0.15 s transient ~= 10 deaths; 0.73 s fall+land+block ~= 44
# deaths) and the crossing gate fails 5/10. The grace is 0.8 s of
# level time: it covers the longest measured hazard overlap at a
# respawn point (0.73 s, L109 upper-X cx1216 fall+transient+settled
# block, lt 8.85-9.58) with margin, stays below the shortest
# measured official hold (1.10 s), and is D22-scoped (no other door
# reads it). It does NOT mask real deaths: G6 contacts happen >= 1 s
# after the last retry (D2 grace ends lt 13.72, contact 15.77; D3
# ends 20.07, contact 21.43; D1 has no retries), L110 deaths happen
# at attempt_t >= 2.30, and a hero who stands still at spawn after
# the grace still dies (the grace only forgives the respawn instant).
var _d22_grace_until := -1.0
var _d22_is_nm := false  # TTState.nightmare at load
# Level data (from the level dict in set_d22_extras; nightmare.gd
# has already mirrored / scaled it, so this code is mode-agnostic).
var _d22_row: Dictionary = {}  # the bomb_row hazard (L106-L109)
var _d22_single: Dictionary = {}  # the bomb_single hazard (L110)
var _d22_block: Dictionary = {}  # the bomb_block hazard
var _d22_roller: Dictionary = {}  # the bomb_roller hazard (L108)
var _d22_solids: Array = []  # solid platform rest rects (L107 landings)
# Unified wave spawn schedule (L106-L109): [{t, cxs, drift_cxs}]
# sorted by t; _d22_spawn_idx is the next entry to fire.
var _d22_spawns: Array = []
var _d22_spawn_idx := 0
# L109 cascade: pattern cx list (right-to-left spawn order),
# first spawn at _d22_cascade_t0, 0.18 s apart.
var _d22_cascade_cxs: Array = []
var _d22_cascade_t0 := -1.0
var _d22_cascade_idx := 0
# L107 landing table: str(cx) -> {"top": float, "action": String}
# ("product" / "block" / "vanish").
var _d22_land: Dictionary = {}
# Live falling bombs: {mode, cx, cy, spawn_t, v1, v2, D, t_half,
# T, landing_cy, land, product_cx, bar_checked, vx, vy, lifetime,
# drift_land_cx, onset_cy}. "mode" is "row" / "drift" / "single".
var _d22_bombs: Array = []
# Landed blocks: {rect, until, node, settled_rect, settle_at, settled}
# on the level clock; the pool nodes below display them (64x48 settled,
# D22-DATA-47; transiently 96x80 for 0.15 s after landing on
# L106/L108/L109, D22-RUNTIME-5 / D22-DATA-40).
var _d22_blocks: Array = []
var _d22_block_pool: Array = []  # TTPlatform nodes (hidden at load)
# L106 explosion squares: {rect, until} on the level clock.
var _d22_squares: Array = []
# L110 terminal flashes: {pos, w, until} on the attempt clock.
var _d22_flashes: Array = []
# L107 products: the bomb_product platform nodes (hidden at load).
var _d22_products: Array = []  # TTPlatform nodes
var _d22_product_landed: Array = []  # bool per product node
# L106 bar: the bomb_bar platform node + state. The bar is a pure
# function of the level clock (rise / up / sink / hidden); the
# split latch RESETS on retry (fix round 1, F1 — the official split
# at 14.4 fires in attempt 2 after the 8.7 death, so a retry must
# restore the whole bar; the old "latch persists" MODEL is withdrawn).
var _d22_bar: TTPlatform = null
var _d22_bar_split := false
var _d22_prev_hero_x := -1.0  # hero cx on the previous frame (-1 = none yet)
var _d22_bar_half_rects: Array = []  # live split-half hit rects (fix round 1, F2)
var _d22_bar_state := 0  # 0 hidden, 1 rising, 2 up, 3 sinking
var _d22_bar_y := 428.0  # live bar top y
# L108 roller state (clock-driven): 0 waiting, 1 sitting at
# start_cx, 2 rolling, 3 done.
var _d22_roller_state := 0
var _d22_roller_cx := 0.0
# L110 bars: [{node, bar, rest, full, leave_t, leave_rect, state,
# notch_t, notch_done}] -- state 0 rest, 1 shrinking, 2 remnant,
# 3 gone. Bar 5 never crumbles. "rest" is the DATA rect = the
# POST-NOTCH geometry (recheck fix round 1, A2, D22-RUNTIME-7);
# "full" is the full-width rest rect [0, y, 1280, 44]; "notch_t" is
# the attempt time the hero arrived on the bar (-1 = not armed) and
# "notch_done" marks the full -> rest lerp complete. "leave_rect"
# is the live rect at leave (mid-notch if the hero dropped as the
# gap opened under him); the crumble lerps from it, not from rest.
var _d22_bars: Array = []
var _d22_ceiling: TTPlatform = null
var _d22_slide: Dictionary = {}  # the sliding_door dict
var _d22_slide_state := 0  # 0 rest, 1 sliding, 2 slid
var _d22_slide_t := 0.0
var _d22_current_bar := 0  # the bar the hero stands on (0 = none)
var _d22_depart_bar := 0  # the bar the hero just left (-1 = none)
var _d22_depart_t := -1.0  # attempt time of the departure
var _d22_event_idx := 0  # next L110 event to spawn (0-based)
var _d22_event_idx_at_attempt_start := 0  # _d22_event_idx captured at
# attempt start (fix round 1 cycle 3, SK2-1): the slide quota is capped
# by the events remaining at attempt start (13 - this value).
var _d22_event_pending := false
var _d22_event_at := -1.0  # attempt time the pending event spawns
var _d22_last_bomb_t := -1.0  # attempt time the last bomb spawned
var _d22_bomb_layer: TTBombLayer = null
# Public query state (autopilot / crossing probe, like door_cx).
var d22_bombs: Array = []  # live falling bombs {cx, cy}
var d22_blocks: Array = []  # active landed blocks (Rect2)
var d22_squares: Array = []  # active explosion squares (Rect2)
var d22_roller_cx := -1.0  # -1 when the roller is inactive
var d22_bar_rect := Rect2()  # live L106 bar rect (empty if hidden)
var d22_products: Array = []  # landed L107 products (Rect2)
var d22_slide_cx := 0.0  # live L110 sliding-door centre-x
var d22_slide_slid := false
var d22_bar_rects: Array = []  # live L110 bar rects, bars 1-5
var d22_ceiling_rect := Rect2()  # live L110 ceiling rect
var d22_level_t := 0.0  # the absolute level clock (read-only mirror)
# Door 22 (09 Dec 2026, part-2 additions): vars used by
# set_d22_extras / _d22_build_l107_land / the step functions.
var _d22_bar_data: Dictionary = {}
var _d22_wave_land: Array = []
var _d22_wave_rise: Array = []
var _d22_bar_spans: Array = []
var _d22_ceiling_rest := Rect2()
var _d22_ceiling_data: Dictionary = {}
var _d22_no_product_cxs: Array = []
var _d22_attempt_events := 0
var _d22_attempt_no := 1
var _d22_roller_rot := 0.0
var _d22_slide_from_cx := 0.0
var _d22_slide_to_cx := 0.0
var _d22_slide_anim_t := 0.0
var _d22_slide_animating := false
var _d22_frame_slid := Rect2()

# Door 23 D23 (10 Dec 2026): Bullets runtime state (L111-L115 only).
# _d23_level_id is "" outside L111-L115. _d23_level_t is the ABSOLUTE
# level clock (gun timers, volleys, shot_times, door flips and the
# L115 boomerang spawn_times all fire on it; it is NEVER reset on
# death -- the D21/D22 slide-clock precedent). _d23_attempt_t is the
# attempt clock (reset to 0 on retry; only the L114 pad pop-up
# linger reads it). L113 arrangement / door side persist across
# deaths (the official's arrangement does NOT reset on death,
# DESIGN-SPEC section 2.3); bullets vanish on death and gun timers
# pause/reset (MODEL, DATA-11 -- the timers are level-clock, so a
# retry re-fires the next scheduled shot on the same clock).
var _d23_level_id := ""
var _d23_level_t := 0.0
var _d23_attempt_t := 0.0
var _d23_is_nm := false  # TTState.nightmare at load
# Level data (from the level dict in set_d23_extras; nightmare.gd
# has already mirrored / scaled it, so this code is mode-agnostic
# except the L113 flip trigger x / direction and the L111 stream
# trigger, which are computed from _d23_is_nm below).
var _d23_guns: Array = []  # the bullet_gun hazard dicts
var _d23_stream: Dictionary = {}  # the bullet_stream hazard (L111)
var _d23_volley: Dictionary = {}  # the bullet_volley hazard (L113)
var _d23_lane5: Dictionary = {}  # the bullet_lane5 hazard (L113)
var _d23_drift: Dictionary = {}  # the bullet_drift hazard (L114)
var _d23_dashrow_b: Dictionary = {}  # the bullet_dashrow hazard (L114)
var _d23_mirror: Dictionary = {}  # the mirror_state dict (L113)
var _d23_pads: Array = []  # spring_pad entries {node, bar, stem, launch_vy, pop_up, armed}
var _d23_gate: TTPlatform = null  # the proximity_gate node (L114)
var _d23_gate_data: Dictionary = {}
var _d23_gap_block: TTPlatform = null  # the runtime L113 gap-block node
# Live bullets: {cx, cy, vx, vy, dir, kind, lane, born_t,
# reverse_at, spawn_cx, despawn_cx, despawn_edge}. "kind" is
# "gun" / "stream" / "volley" / "lane5" / "drift" / "dashrow" /
# "boomerang". Boomerang bullets also carry "leg" ("out"/"back").
var _d23_bullets: Array = []
# L111 gun fire schedule: next shot on the level clock.
var _d23_gun_next: Array = []  # float per gun (-1 = no more shots)
# L112 explicit shot_times: index of the next shot to fire.
var _d23_shot_idx := 0
# L111 stream: false until the start trigger fires (level clock
# >= start_t OR hero cx <= 546 -- MODEL, D23-RUNTIME-4); then the
# stream fires every cadence_s.
var _d23_stream_on := false
var _d23_stream_next := -1.0
# L113 volleys: index of the next volley_time to fire.
var _d23_volley_idx := 0
# L113 lane 5: fired at active_from_t, then at each later volley.
var _d23_lane5_done := false
# L113 arrangement: "A" / "B" (starts at mirror_state.initial).
# The door side is tracked SEPARATELY (door_flip_times only);
# they coincide only at 55.1 / 55.167 (DESIGN-SPEC section 2.3).
var _d23_arrangement := "A"
var _d23_door_side := "A"
var _d23_door_idx := 0  # next door_flip_time to fire
# L113 flip trigger (DESIGN-SPEC section 2.3, rev. 2 M1): the guns
# flip when the hero crosses x646 running LEFT on Bar 3, plus on a
# death-blank if the hero crossed in that attempt. _d23_pending_flip
# is set on ANY leftward x646 crossing (standing or airborne); a
# standing crossing flips immediately and clears it; a death with
# it still set flips in _d23_reset (the death-blank clause).
var _d23_prev_cx := 0.0
var _d23_pending_flip := false
var _d23_trig_x := 646.0  # 634 in nightmare (1280 - 646)
var _d23_trig_dir := -1.0  # +1 in nightmare (mirrored crossing)
# L114 corridor gun: next shot on the level clock.
var _d23_corridor_next := -1.0
# L114 drift / dash-row spawners (MODEL cadences, D23-RUNTIME-3).
var _d23_drift_next := -1.0
var _d23_drift_n := 0
var _d23_dashrow_next := -1.0
var _d23_dashrow_n := 0
# L115 boomerang: index of the next spawn_time to fire; the live
# bullet (one at a time) is in _d23_bullets with kind "boomerang".
var _d23_boom_idx := 0
# Previous-frame feet y (pad launch crossing detection).
var _d23_prev_feet_y := 0.0
# L114 pad pop-up linger: pad -> hide_at on the attempt clock.
var _d23_pad_hide: Dictionary = {}  # str(node) -> float
var _d23_bullet_layer: TTBulletLayer = null
# Door 24 D24 (10 Dec 2026): Jumping state (L116-L120 only).
# Level data (from the level dict in set_d24_extras; nightmare.gd
# has already mirrored / scaled it, so this code is mode-agnostic
# except the L119 trigger cx, which is computed from _d24_is_nm).
var _d24_level_id := ""
var _d24_level_t := 0.0
var _d24_attempt_t := 0.0
var _d24_is_nm := false  # TTState.nightmare at load
var _d24_ceiling: Dictionary = {}  # the descending_ceiling hazard (L119)
var _d24_ceiling_node: TTHazard = null  # its hazard node (draws the teeth)
var _d24_tower: TTPlatform = null  # runtime tower-mass visual (L119)
# Door 24 recheck fix round 1 (10 Dec 2026, V-1): the tower x/width,
# derived from the (mirrored in nightmare) hazard dict -- NEVER
# hardcoded 328/618. The pass-1 tree hardcoded 328/618 in six sites
# (setup, ceiling-node rect x2, live rect, reset rect, kill test),
# so in nightmare the tower rendered at x328-946 and killed
# cx 328-946 while the mirrored data said x334-952 (hero died at
# cx 330, survived at cx 950). Normal mode: x 328, w 618 (unchanged);
# nightmare: x 334, w 618 (1280-328-618). Set in set_d24_extras.
var _d24_tower_x := 328.0
var _d24_tower_w := 618.0
var _d24_edge_y := 0.0  # live ceiling edge (SOLID line) in 720-space; the teeth tips sit at edge-8
var _d24_started := false  # the ceiling is descending
var _d24_dropped := false  # the hero has dropped to feet >= 191 (see _d24_step)
var _d24_trigger_t := -1.0  # level-clock time the trigger fired (-1 = not fired)
var _d24_arming_until := -1.0  # arming-lag end on the level clock
var _d24_band: Dictionary = {}  # the ceiling_band hazard (L120)
var _d24_pits: Array = []  # derived pit kill rects (L120)
var _d24_prev_cx := 0.0
var _d24_prev_feet_y := 0.0
# Public query state (autopilot / crossing probe / spec probes).
var d24_ceiling_edge_y := 0.0  # live ceiling edge (teeth tips)
var d24_ceiling_started := false  # the ceiling is descending
var d24_level_t := 0.0  # the absolute level clock (read-only mirror)
# Door 25 D25 (11 Dec 2026): Updown state (L121-L125 only).
# Level data (from the level dict in set_d25_extras; nightmare.gd
# has already mirrored / scaled it, so this code is mode-agnostic
# except where _d25_is_nm flips a direction test).
var _d25_level_id := ""
var _d25_level_t := 0.0
var _d25_attempt_t := 0.0
var _d25_is_nm := false  # TTState.nightmare at load
var _d25_gap: Dictionary = {}  # the moving_gap data (L123)
var _d25_gap_left: TTPlatform = null  # left segment node
var _d25_gap_right: TTPlatform = null  # right segment node
var _d25_gap_x := 0.0  # live gap left edge
var _d25_pit: Dictionary = {}  # the pit_segment data (L124)
var _d25_pit_node: TTPlatform = null
var _d25_pit_state := 0  # 0 closed, 1 sliding out, 2 holding, 3 sliding back
var _d25_pit_t := -1.0  # level-clock time the pit triggered (-1 = closed)
var _d25_door: Dictionary = {}  # the sliding_door data (L124)
var _d25_door_trigger_t := -1.0  # level-clock time hero-x crossed trigger
var _d25_door_rest_cx := 0.0
var _d25_door_moved_cx := 0.0
var _d25_door_base_y := 0.0
var _d25_rwall: Dictionary = {}  # the right-wall data (L124)
var _d25_rwall_node: TTPlatform = null
var _d25_rwall_trigger_t := -1.0
var _d25_rwall_moving := false
var _d25_lwall_node: TTPlatform = null  # the left-wall node (oneway mover)
var _d25_pop: Dictionary = {}  # the popup_block data (L125)
var _d25_pop_node: TTPlatform = null
var _d25_pop_state := 0  # 0 rest, 1 waiting (delay), 2 up (hold), 3 sinking
var _d25_pop_t := -1.0  # level-clock time the current pop phase started
var _d25_pop_in_zone := false  # hero was in the trigger zone last frame
var _d25_square_node: TTPlatform = null  # the dashed square node (L125)
# Public query state (autopilot / crossing probe / spec probes).
var d25_level_t := 0.0
var d25_attempt_t := 0.0
var d25_gap_x := 0.0
var d25_pit_open := false  # the pit is fully displaced (gap open)
var d25_door_cx := 0.0  # live sliding-door centre x
var d25_door_moved := false  # the door has reached the moved rect
var d25_rwall_x := 0.0  # live closing edge of the right wall
var d25_lwall_x := 0.0  # live closing edge of the left wall
var d25_square_solid := false  # the L125 dashed square is solid now
var d25_pop_up := false  # the L125 pop-up block is up (holding)
# Door 26 D26 (11 Dec 2026): Invert state (L126-L130 only).
# Level data (from the level dict in set_d26_extras; nightmare.gd
# has already mirrored / scaled it, so this code is mode-agnostic
# except where _d26_is_nm flips a direction test or scales a
# runtime-side duration).
var _d26_level_id := ""
var _d26_level_t := 0.0
var _d26_attempt_t := 0.0
var _d26_is_nm := false  # TTState.nightmare at load
# L126: the fleeing-door data + the bar segments (sorted by x).
var _d26_flee: Dictionary = {}
var _d26_bar_segs: Array = []  # the 4 solid bar segment nodes
var _d26_bar_rest: Array = []  # their shipped (open-state) rects
var _d26_gap_state: Array = [0, 0, 0]  # per gap: 0 closed, 1 opening, 2 open
var _d26_gap_t: Array = [-1.0, -1.0, -1.0]  # level time the open started
var _d26_gap_b_stage := 0  # gap B: 0 closed, 1 stage-1, 2 stage-2/full
# Door 26 recheck fix round 1 (11 Dec 2026, F6): gap B stage-2 is
# a CONTINUATION from the stage-1 edge (no close in between) --
# the level time stage-2 started + the moving edge's position then.
var _d26_gap_b_stage2_t := -1.0
var _d26_gap_b_stage2_from := 0.0
var _d26_gap_a_shifted := false  # gap A shifted to [228,278]
var _d26_gap_a_shift_t := -1.0
var _d26_door_state := 0  # L126 flee: 0 dwell, 1 out, 2 hidden, 3 in, 4 dwell-left
var _d26_door_t := -1.0  # level time the current flee phase started
var _d26_door_home_cx := 0.0
var _d26_door_other_cx := 0.0
var _d26_door_base_y := 0.0
var _d26_flee_dir := 1.0  # +1 flees right (normal), -1 flees left (NM)
# L127: the middle-band node + the rise latch + the teeth nodes.
var _d26_l127_band: TTPlatform = null
var _d26_l127_rise_armed := false
# Fix round cycle 1 (11 Dec 2026): the rise boundary is data-derived
# (middle-band left edge + 140 px in normal mode) so it mirrors with
# the level: normal 516, nightmare 764. The old hardcoded 516 never
# fired in nightmare (the hero walks the other way there).
var _d26_l127_rise_x := 516.0
var _d26_teeth: Array = []  # L127 proximity teeth nodes (TTHazard)
var _d26_teeth_state: Array = []  # per teeth: 0 retracted, 1 up
var _d26_teeth_t: Array = []  # level time the current teeth state started
var _d26_teeth_in_zone: Array = []  # hero was in the trigger zone last frame
# L128: the periodic teeth nodes (driven by their own clocks).
var _d26_teeth128: Array = []
# L129/L130: the slot-door data + slide state.
var _d26_slot: Dictionary = {}
var _d26_slot_idx := 0  # current slot index (L129) / 0 home, 1 slid (L130)
var _d26_slot_sliding := false
var _d26_slot_t := -1.0
var _d26_slot_from_cx := 0.0
var _d26_slot_to_cx := 0.0
var _d26_l130_left_bar3 := false  # hero left bar 3 upward (L130 slide arm)
var _d26_l130_on_bar3 := false  # hero was on bar 3 last frame
# Fix round cycle 1: bar 3's x-range, derived from the level data
# (the y388 bar nearest the door's home centre) so it mirrors with
# the level: normal [1048,1140], nightmare [140,232]. The old
# hardcoded [1048,1140] never armed the slide in nightmare.
var _d26_l130_bar3_lo := 1048.0
var _d26_l130_bar3_hi := 1140.0
# Door 26 recheck fix round 1 (11 Dec 2026, S1, DATA-18): the L130
# pillar slides. _d26_l130_pillars = the solid platforms carrying
# `pillar_motion`, ordered by KIND (latch first = p1, excursion
# second = p2; x-order within a kind) -- cycle 2: nightmare mirrors
# x, so an x-sort alone swaps the identities (p3 has no
# pillar_motion and is never collected). p1's live left-x moves
# toward its target (home/slid) at speed_px_s; p2 runs a phase
# machine (0 idle, 1 out, 2 dwell, 3 back). Speeds are already
# NM-scaled in the data (nightmare.gd x1.54); dwell_s is UNSCALED.
var _d26_l130_pillars: Array = []
var _d26_l130_p1_x := 0.0
var _d26_l130_p2_phase := 0
var _d26_l130_p2_t := -1.0
var _d26_l130_p2_prev_feet := 999.0
# L130: warp state (spirals persist across deaths -- never reset).
var _d26_warp: Dictionary = {}
var _d26_warp_active := false
var _d26_warp_t := 0.0
var _d26_warp_exit := Vector2.ZERO
var _d26_spirals: Array = []  # entry points (Vector2), persistent
# Public query state (autopilot / crossing probe / spec probes).
var d26_level_t := 0.0
var d26_attempt_t := 0.0
var d26_door_cx := 0.0  # live door centre x
var d26_flee_state := 0  # L126 flee state (0 dwell, 1 out, 2 hidden, 3 in, 4 dwell-left)
var d26_slot_idx := 0  # L129 current slot / L130 0 home, 1 slid
var d26_slot_sliding := false
var d26_gap_a: Array = []  # live gap A interval [left, right] (empty = closed)
var d26_gap_b: Array = []
var d26_gap_c: Array = []
var d26_teeth_up: Array = []  # live teeth states (true = up/lethal)
var d26_warp_active := false
var d26_warp_count := 0
var d26_spirals: Array = []  # warp entry points (persistent)
var d26_l127_rise_armed := false
# Door 27 D27 (12 Dec 2026): Rhythm state (L131-L135 only).
# Level data (from the level dict in set_d27_extras; nightmare.gd
# has already mirrored / scaled it, so this code is mode-agnostic
# except where _d27_is_nm flips a direction test).
# The saw onset level-clock (spec §3.3, measured 20.15): the speed
# change is (speed_change_lc - D27_SAW_ONSET_LC) seconds after the
# saw APPEARS (trigger + arming lag), not at an absolute lc -- the
# G7 probe drives the official route, so the appearance lands at
# lc ~20.15 and the change at lc ~22.0 (NM: 21.3525, 1.2025 s).
const D27_SAW_ONSET_LC := 20.15
var _d27_level_id := ""
var _d27_level_t := 0.0
var _d27_attempt_t := 0.0
var _d27_is_nm := false  # TTState.nightmare at load
# L131: the rolling saw data + state.
var _d27_saw: Dictionary = {}
var _d27_saw_state := 0  # 0 idle, 1 arming (lag), 2 rolling
var _d27_saw_t := -1.0  # level time the arming started
var _d27_saw_left := 0.0  # live saw left edge
var _d27_saw_speed := 0.0  # live speed (160, then 116)
var _d27_saw_change_t := -1.0  # level time the speed changes
# L132: the blink segment data + node + state.
var _d27_segment: Dictionary = {}
var _d27_segment_node: TTPlatform = null
var _d27_segment_off := false
# L133: the beat rows data + fill nodes + state.
var _d27_beat_rows: Array = []  # beat_row data dicts (3)
var _d27_beat_fills: Array = []  # per row: Array of fill nodes
var _d27_beat_on := true
# L134: the pulse bars data + nodes + slide bump.
var _d27_pulse_bars: Array = []  # pulse_bar data dicts (2)
var _d27_pulse_nodes: Array = []  # per bar: the platform node
var _d27_pulse_hi := false
var _d27_slide: Dictionary = {}  # slide_bump data (L134 bump 1)
var _d27_slide_node: TTPlatform = null
var _d27_slide_state := 0  # 0 home, 1 sliding, 2 slid
var _d27_slide_t := -1.0  # level time the slide started
# L135: the rain data + drops + burst state.
var _d27_rain: Dictionary = {}
var _d27_rain_drops: Array = []  # live drops: {x, y} (top-left)
var _d27_rain_burst := false
var _d27_rain_burst_t := -1.0  # level time the burst started
var _d27_rain_burst_end := -1.0  # level time the burst ends
var _d27_rain_emit_t := -1.0  # level time the next emission is due
var _d27_rain_col_i := 0  # next lattice column index (rev. 7, P-1)
var _d27_rain_respawn_t := -1.0  # level time of the last respawn
var _d27_rain_long_done: Array = []  # long-burst lc values fired
# Rev. 6 (N-1): landing surfaces (the L135 solid rects, already
# mirrored by nightmare.gd) + live splash blobs {cx, top, t0}.
# A falling drop whose centre is over a surface splashes and
# despawns when its bottom crosses the surface top -- it is
# never drawn or lethal below the top. Splashes are draw-only
# (non-lethal) and live ~0.35 s, shrinking.
var _d27_rain_surfaces: Array = []  # Rect2 solids (L135 squares)
var _d27_rain_splashes: Array = []  # {cx, top, t0}
# The draw layer (saw disc + rain drops, z 10).
var _d27_layer: TTD27Layer = null
# Public query state (autopilot / crossing probe / spec probes).
var d27_level_t := 0.0
var d27_saw_left := -1.0  # live saw left edge (-1 = not appeared)
var d27_saw_speed := 0.0
var d27_segment_off := false
var d27_beat_on := true
var d27_pulse_hi := false
var d27_slide_state := 0
var d27_rain_burst := false
var d27_rain_drops: Array = []  # live drop rects (Rect2)
var d27_rain_splashes: Array = []  # live splash rects (Rect2)
var d27_rain_burst_start := -1.0

# Door 28 D28 (12 Dec 2026; model round rev. 6 + C1-C6):
# Jetpack state (L136-L140 only). L140 world geometry is static;
# the runtime container carries position.y = pan_y (continuous
# follow), hero global = world + pan.
var _d28_id := ""
var _d28_level: Dictionary = {}
var _d28_dm: Dictionary = {}
var _d28_level_t := 0.0
var _d28_attempt_t := 0.0
var _d28_is_nm := false
var _d28_layer: TTD28Layer = null
var _d28_plat_col := Color("#4D0D6B")
var _d28_bg_col := Color("#C45A43")
var _d28_door_state := ""
var _d28_door_cx := 0.0
var _d28_door_base := 0.0
var _d28_door_home := Vector2.ZERO
var _d28_door_touched := false
var _d28_door_slide_t := 0.0
var _d28_door_start_cx := 0.0
var _d28_swap_t := -1.0
var _d28_swap_from := Vector2.ZERO
var _d28_swap_to := Vector2.ZERO
var _d28_stations: Array = []
var _d28_station_nodes: Array = []
var _d28_pillar: Dictionary = {}
var _d28_pillar_node: TTPlatform = null
var _d28_pillar_bottom := 0.0
var _d28_spawn_block: Dictionary = {}
var _d28_spawn_node: TTPlatform = null
var _d28_spawn_state := 0
var _d28_spawn_t0 := -1.0
var _d28_grille: Dictionary = {}
var _d28_grille_nodes: Array = []
var _d28_circuit: Dictionary = {}
var _d28_saw_state := 0
var _d28_saw_arm_t := -1.0
var _d28_saw_pos := Vector2(-999, -999)
var _d28_saw_phase := 0
var _d28_saw_dwell_left := 0.0
var _d28_squares: Array = []
var _d28_tab_nodes: Array = []
var _d28_tab_state: Array = []
var _d28_tab_ext: Array = []
var _d28_tab_t0: Array = []
var _d28_tab_settle_t0: Array = []
var _d28_tower_rect := Rect2()
var _d28_homing: Dictionary = {}
var _d28_homing_state := 0
var _d28_homing_pos := Vector2.ZERO
var _d28_homing_vel := Vector2.ZERO
var _d28_homing_detach_vel := Vector2.ZERO
var _d28_homing_angle := 0.0
var _d28_states: Array = []
var _d28_pan_data: Dictionary = {}
var _d28_pan_y := 0.0
var _d28_row1_data: Dictionary = {}
var _d28_row2_data: Dictionary = {}
var _d28_bar_pair: Dictionary = {}
var _d28_db_spawn: Dictionary = {}
var _d28_col_spawn: Dictionary = {}
var _d28_trio_data: Dictionary = {}
var _d28_shaft_saw_data: Dictionary = {}
var _d28_state := "S0"
var _d28_fired := 0
var _d28_state_t := 0.0
var _d28_hyst_ok := false
var _d28_sub_fired: Dictionary = {}
var _d28_dwell := 0.0
var _d28_slide_done: Dictionary = {}
var _d28_fire_t: Dictionary = {}
var _d28_t8_armed := false
var _d28_t8_arm_zone := false
var _d28_s0_nodes: Array = []
var _d28_s0_rects: Array = []
var _d28_wall_nodes: Array = []
var _d28_bar_nodes: Array = []
var _d28_bar1_state := 0
var _d28_bar2_state := 0
var _d28_bar_rects: Array = [Rect2(), Rect2()]
var _d28_bar_base := Vector2.ZERO
var _d28_bar_actual := Vector2.ZERO
var _d28_db_nodes: Array = []
var _d28_db_rects: Array = []
var _d28_col_nodes: Array = []
var _d28_col_below: Dictionary = {"state": 0, "t0": -1.0, "left": -44.0}
var _d28_col_between: Dictionary = {"state": 0, "t0": -1.0, "left": -44.0}
var _d28_col_solid_rects: Array = []
var _d28_col_lethal_rects: Array = []
var _d28_trio: Dictionary = {"active": false, "cx": 0.0, "lane": "", "cys": []}
var _d28_prev_cx := 0.0
var _d28_mass_nodes: Array = []
var _d28_floor_node: TTPlatform = null
var _d28_mass_state := 0
var _d28_mass_t0 := 0.0
var _d28_mass_rects: Array = []
var _d28_floor_rect := Rect2()
var _d28_low_top := 420.0
var _d28_shaft_left: Array = []
var _d28_shaft_right: TTPlatform = null
var _d28_ledge_nodes: Array = []
var _d28_shaft_state := 0
var _d28_shaft_t0 := 0.0
var _d28_shaft_rects: Array = []
var _d28_shaft_saw_cy := -999.0
var _d28_rows: Array = []
var _d28_items: Array = []
var _d28_dyn_rects: Array = []
var _d28_lethal_rects: Array = []
var _d28_lethal_circles: Array = []
# Public query state (autopilot / crossing / spec probes).
var d28_level_t := 0.0
var d28_attempt_t := 0.0
var d28_is_nm := false
var d28_door_state := ""
var d28_pillar_bottom := 0.0
var d28_saw_centre := Vector2(-999, -999)
var d28_tab_state: Array = []
var d28_tab_ext: Array = []
var d28_homing_state := 0
var d28_homing_pos := Vector2.ZERO
var d28_homing_vel := Vector2.ZERO
var d28_phase_state := "S0"
var d28_bar_base_tops := Vector2.ZERO
var d28_bar_actual_tops := Vector2.ZERO
var d28_pan_y := 0.0
var d28_hero_world := Vector2.ZERO
var d28_shaft_saw_cy := -999.0
var d28_row_centres: Array = []
var d28_col_rects: Array = []
var d28_col_lethal_rects: Array = []
var d28_col_between_present := false
var d28_col_pop_state := 0
var d28_col_below_state := 0
var d28_col_lefts := Vector2(-44, -44)
var d28_trio: Dictionary = {}
var d28_spawn_block_present := true
var d28_grille_bars := 0
var d28_low_block_rect := Rect2()
var d28_tab_rects: Array = []
var d28_tab_core_rects: Array = []
var d28_tower_rect := Rect2()
var d28_station_rects: Array = []
var d28_door_rect := Rect2()
var d28_door_panel := Vector2.ZERO
var d28_homing_detach_vel := Vector2.ZERO
var d28_mass_bottom := 0.0
var d28_floor_teeth_top := 9999.0
var d28_exit_speed := 0.0
var d28_lethal_rects: Array = []
var d28_lethal_circles: Array = []
var d28_dyn_rects: Array = []
var d28_row_info: Array = []
var d28_door_block_rects: Array = []
var d28_fire_t: Dictionary = {}
var d28_items: Array = []
var d28_bar_rects: Array = []
var d28_mass_rects: Array = []
var d26_is_nm := false  # fix round cycle 1: mirror flag for the drivers
var d26_teeth_remain: Array = []  # fix round cycle 1: seconds until the
	# next state change per L128 strip (periodic teeth); [] elsewhere
# Public query state (autopilot / crossing probe, like door_cx).
var d23_bullets: Array = []  # live bullets {cx, cy, dir, kind, lane}
var d23_level_t := 0.0  # the absolute level clock (read-only mirror)
var d23_arrangement := "A"  # live L113 gun arrangement
var d23_door_side := "A"  # live L113 door side
var d23_gap_block_rect := Rect2()  # live L113 gap-block rect
var d23_gate_alpha := 1.0  # live L114 proximity-gate alpha
var d23_pads_visible: Array = []  # live L114/L115 pad bar rects shown

var _d20_slab: TTPlatform = null

# L076/L077 door_slide (array form): steps from the level dict,
# _d16_slide_idx = next step to fire, _d16_slide_phase = "" |
# "sliding" | "off" | "waiting" | "absent" | "entering" | "done".
# The L076 step-1 wrap re-uses the two-phase slide (off-frame right,
# re-enter left, settle at settle_x); step 2 slides left dx + opens
# the pit. Rev. 4.4 (R-B5): the wrap's off-frame leg is split into
# "off" (exit, constant 520 px/s, ~0.23 s) then "waiting" (0.20 s,
# off-frame) then "entering" (ease-out quadratic, 0.40 s).
var _d16_slide_steps: Array = []
var _d16_slide_idx := 0
var _d16_slide_phase := ""
var _d16_slide_t := 0.0
var _d16_slide_from := 0.0
var _d16_slide_to := 0.0
var _d16_slide_cur := {}
var _d16_slide_segment: TTPlatform = null
var _d16_pit_segment: TTPlatform = null
var _d16_pit_open := false
# L076 teeth wave (runtime-fired) + hero-x tracking for its
# crossing trigger.
var _d16_wave: TTHazard = null
var _d16_prev_hero_cx := 0.0
# L078: gap filler + launch zone + SPB sweeper + left-bar landing.
var _d16_gap_filler: TTPlatform = null
var _d16_spb: TTPlatform = null
# Rev. 4.4 cycle 1 (R-B6): the L078 elevator (board-triggered rise).
var _d16_elevator: TTPlatform = null
# Door 16 D16-DATA-3 (02 Dec 2026, fix round 2 — RE-DERIVED):
# the SPB sweeper does NOT start the instant the launch fires.
# The rev. 4 derivation anchored the delay to the LIVE fall at
# the gap centre (647) and never checked the official SPB phase
# against spec §4 — it is circular on this point (recheck pass 2
# adjudication). The re-derived law anchors to the OFFICIAL
# first touch: hero feet ~540 (720) at y632, reached at
# T_fall = 2.333 s after the launch (MEASURED — probes A/B/C
# agree; the old 2.016 s model value — 1.0 s rise + 1.016 s fall
# at gravity 3110 / terminal 600 — understates the real fall by
# ~0.32 s and is not used). delay = T_fall -
# |touch_x - spb_start_cx| / speed, touch_x = gap_cx - 107 px
# on the side opposite the launch zone (107 px = gap centre 647
# to official touch 540, measured). Normal: 2.333 - |540 - 368| /
# 150 = 1.19 s (centre-on-touch); the SHIPPED normal value is
# 1.27 s — the probe-proven value (adjudication probe C touches
# at (536.4, 636.9), SPB span [510.5,550.5]) that ALSO matches
# the official SPB appearance (launch+1.20-1.27 s; x348 crossing
# launch+~1.55 s, M17-corrected §4). Feasible window [1.05, 1.37]
# s — 1.5 s is INFEASIBLE, do not use it. Nightmare mirrors the
# touch (1280-540 = 740) and the SPB start (932+20 = 952):
# 2.333 - |740 - 952| / 150 = 0.92 s is the CENTRE-on-touch
# formula value (the old delay-0 law does NOT survive the
# mirrored steering change — with delay 0 the mirrored SPB
# would be ~150 px short of the hero at arrival). But the
# centre-on-touch NM route FAILS downstream (fix round 2
# cycle 1): the SPB reaches x_to and goes inactive ~0.05 s
# before the hero's 3rd boarding. The NORMAL touch is an EDGE
# touch (1.27 s, tp=1 overlap 9.1), so the NM delay must
# mirror the EDGE touch — SPB [742,782] at tp=1, hero at its
# left edge: 2.333 - 190/150 = 1.07 s, inside the adjudicated
# [0.9, 1.1] s window. SHIPPED nightmare value is 1.07 s —
# probe-proven (crossing probe: NM tp=1 (743.6, SPB
# [747,787], overlap 4.1), tp=2 (571.8, overlap 15.0), tp=3
# (366.8, overlap 15.0), PASS 0 deaths).
# The SPB speed stays 150 px/s (MEASURED, do not change — D16-15).
var _d16_spb_delay := -1.0
var _d16_launch_zone := {}
var _d16_launch_fired := false
var _d16_prev_grounded := false
# L078 launch bar: the solid platform at y240 containing the
# launch zone's centre (the bar the hero lands on for the zone
# launch). Derived from the (mirrored) level data in
# set_d16_extras -- the old code hardcoded the normal-mode right
# bar [672,864], which is wrong in nightmare mode (the launch
# bar there is [416,608]) and the launch never fired on a
# landing in the mirrored zone [560,590] (L078 NM crossings
# timeout, 02 Dec 2026). Rect2() = not found (falls back to
# [672,864] in _d16_c_step).
var _d16_launch_bar := Rect2()
# L078 gap centre x (D16-NM fix, 02 Dec 2026): the midpoint of
# the open gap between the two solid y240 bars (647 normal,
# 633 nightmare). Used to derive the SPB start delay so the
# SPB is at the gap when the hero reaches y632 (see
# _d16_c_step). 0.0 = not found.
var _d16_gap_cx := 0.0
# L079: reveal + vertical wrap + under-bar hang.
var _d16_reveal := {}
var _d16_reveal_phase := "" # "" | "waiting" | "revealing" | "done"
var _d16_reveal_t := 0.0
var _d16_saws: Array = []
var _d16_notch: TTPlatform = null
var _d16_load_mass: TTPlatform = null
var _d16_wrap_phase := "" # "" | "launch" | "hang" | "drop_fall"
var _d16_wrapped := false # true once the launch has wrapped top->bottom
var _d16_walk_t := 0.0
var _d16_hang_t := 0.0
var _d16_launch_vy := 860.0 # rev. 4.4 (R-B8): measured 830–900 px/s; 860 reproduces the 0.74 s launch→hang
# L077 hero-gated piston latch (rev. 4.4, R-B3): the S3/S3a trigger pistons
# + the S1/S2 cyclers to freeze when S3 opens. Collected in
# set_d16_extras from the (mirrored) platform nodes.
var _d16_b_s3: TTPlatform = null
var _d16_b_s3a: TTPlatform = null
var _d16_b_cyclers: Array = []
var _d16_b_triggered := false
# L079 wall cap (rev. 4.4, R-A1): the load-only visual rect [1200,52,50,44]
# that fades out over 0.3 s on the first wrap-hang. _d16_cap_fade_t < 0 =
# not fading; >= 0 = seconds into the fade. Rev. 4.5 cycle 2 (F-7):
# the official fade starts ~0.07 s BEFORE the hang settles, so the
# fade is started while still rising, once the hero is this far
# (in seconds of rise) from the hang.
var _d16_cap: TTPlatform = null
var _d16_cap_fade_t := -1.0
var _d16_cap_faded := false
var _d16_cap_fade_lead_s := 0.07
# L079 wrap walk direction (D16-NM fix, 02 Dec 2026): the launch
# trigger is continuous walking TOWARD the door (+1 normal, -1
# nightmare). The old code hardcoded input_dir() == 1 (rightward),
# so in nightmare mode -- where the hero walks LEFT toward the
# mirrored door -- the launch never fired and the hero walked into
# the patrolling saw (L079 NM crossings: 4 deaths at x133.5).
# Derived from the (mirrored) level data in set_d16_extras.
var _d16_wrap_dir := 1.0
# L080: door teleport + sweep + flee.
var _d16_teleport := {}
var _d16_sweep := {}
var _d16_tp_phase := "" # "" | "waiting" | "off" | "absent" | "in" | "rest" | "fleeing"
var _d16_tp_t := 0.0
var _d16_tp_from := 0.0
var _d16_tp_to := 0.0
var _d16_sweep_x := 0.0
var _d16_sweeping := false
var _d16_rest_at := -1.0
# D16-NM (02 Dec 2026): mirror-derived directions for the L080
# teleport / sweep / flee (the nightmare mirror puts the rest door
# on the RIGHT, so every direction reverses). All three are derived
# from the (mirrored) data at runtime -- no mirror field is needed:
# _d16_sweep_dir: -1 = the wall sweeps left from x1280 (door rest
# on the left, normal), +1 = it sweeps right from x0 (rest on the
# right, nightmare). _d16_tp_off_dir: +1 = the door slides off
# right (normal), -1 = off left (nightmare). _d16_flee_dir: the
# latched flee direction (away from the hero at the flee moment).
# _d16_sweep_delay: seconds parsed from the sweep trigger string
# ("teleport+4.7s") -- a trigger delay, NOT scaled in nightmare.
var _d16_sweep_dir := -1.0
var _d16_tp_off_dir := 1.0
var _d16_flee_dir := 1.0
var _d16_sweep_delay := 4.7
const D16_SWEEP_COL := Color(0.18, 0.07, 0.03) # palette 59 trap #2E1308
# Rev. 4.4 (S-3): the sweep's left edge is vertical above y200, then slants
# with this slope (px/px) going down; the band is finite-width (px).
const D16_SWEEP_SLANT := 0.87
const D16_SWEEP_KINK_Y := 200.0
const D16_SWEEP_WIDTH := 650.0
# Rev. 4.4 (R-B5): the L076 door-flee legs — off-frame wait + decelerating
# re-entry (the exit leg runs at the slide step's speed_px_s, 520).
# Rev. 4.5 cycle 2 (F-2): the re-entry leg is 0.33 s, not 0.40 s
# (adjudication: official 38.867→39.200 = 0.333 s; the 0.40 s was
# the top of the spec's §13 range, not the point value).
const D16_SLIDE_WAIT_S := 0.20
const D16_SLIDE_ENTER_S := 0.33
# Rev. 4.5 cycle 2 (F-5): the L078 elevator's trigger law is
# PROXIMITY, not boarding (adjudication/Skeptic: the official
# rises when the hero is ~54 px away, before boarding — attempt 1
# rises while the hero dies mid-jump). The elevator starts when
# the hero's feet come within this many px horizontally of its
# live rect. park_at_top / 120 px/s rise are untouched.
const D16_ELEV_PROX_PX := 55.0
# Door 15 D15 (02 Dec 2026, fix round): the floor-wave arming latch
# (L074 only) -- set when the P2 retract fires, cleared on retry.
var _d15_wave_armed := false
var _d15_slide_home := Vector2.ZERO
var _d15_slide_state := "" # "" | "waiting" | "pending" | "sliding" | "slid"
var _d15_slide_t := 0.0
# Door 8: the L039 lower warp/block appear once the hero has run the
# full corridor (the stepper warp is at its final slot) AND his feet
# pass y400 (720-space; y200 in 360-space, the measure Lane A used
# for the 26/43/37-frame delays). Fix round 1 (F-9): the trigger is
# NOT purely "feet below corridor" — all 3 official appearances are
# at stepper slot 373 (final) with entry cx 257-399, while the 3
# early falls (slot 134, entry cx 47-66) show NO appearance within
# 150 frames. The delay itself is WARP_APPEAR_DELAY = 1.23 s in
# platform_node.gd (F-4: median AND win attempt, 37 frames @30 fps).
# Jumps go UP (feet y decreases), so they cannot false-trigger.
const LOWER_WARP_TRIGGER_FEET_Y := 400.0
# Door 8: teleport dissolve time (23-24 frames @30 fps, ~0.77-0.8 s).
const TELEPORT_TIME := 0.78


func setup(p_player: TTPlayer, p_platforms: Array, p_hazards: Array, p_door: TTDoor, p_spawn_feet: Vector2) -> void:
	player = p_player
	platforms = p_platforms
	hazards = p_hazards
	door = p_door
	spawn_feet = p_spawn_feet
	# Door 26 D26: on invert levels the hero hangs BELOW the spawn
	# point (contact = bbox top), so the centre sits +ph/2 below it.
	if player.invert_enabled:
		spawn_centre = p_spawn_feet + Vector2(0, player.ph * 0.5)
	else:
		spawn_centre = p_spawn_feet + Vector2(0, -player.ph * 0.5)
	dead = false
	# Door 15 D15-FIX-17 (02 Dec 2026): the live door centre was only
	# ever assigned by set_door_motion (door_motion levels) and
	# set_door_slide (L071) -- every static door left door_cx at its
	# 0.0 initial value (and _door_home at Vector2.ZERO, so the retry
	# resets at lines 1236/1780 would have moved the door to (0,0)).
	# The autopilot's exhausted D15 fallback and the probes read
	# door_cx as the live door centre, so a static door read as x=0:
	# L074's fallback walked the hero toward x=0 (dec -1) and L075's
	# toward x=0 from x=7.5 (|0-7.5|<10 -> dir 0) after the final
	# wrap. Initialize both from the door node here (the builder has
	# already positioned it from level["door"]); set_door_motion /
	# set_door_slide still overwrite them when a live-door mechanism
	# exists, so moving doors are unaffected.
	if door != null:
		_door_home = door.centre
		_door_cx = _door_home.x
		door_cx = _door_cx
		_d12_door_cy = _door_home.y
		door_cy = _d12_door_cy
	# Door 9: hand the E climb launch to the player (D9-24 -- the
	# launch range is NOT the zone rect, so it cannot be polled from
	# overlap) and collect the jump-triggered scale zones (D9-21).
	for p in platforms:
		if p is TTPlatform:
			var s := p as TTPlatform
			if s.kind == "scale" and s.scale_launch_velocity > 0.0:
				player.set_scale_launch(s.scale_launch_velocity,
					s.scale_launch_x0, s.scale_launch_x1)
			if s.kind == "scale" and s.scale_trigger == "jump_in_pocket":
				_scale_jump_zones.append(s)


# Door 10: hand the moving-door record to the runtime (called by the
# builder after setup, only on levels carrying door_motion). The
# runtime owns the whole state machine from here; set_door_motion
# also (re-)initializes it, so _retry calls it again via
# _door_motion_reset().
func set_door_motion(dm: Dictionary, level: Dictionary) -> void:
	_dm = dm
	_dm_kind = str(dm.get("kind", ""))
	var dr: Dictionary = level.get("door", {})
	_door_home = Vector2(float(dr.get("x", 0)), float(dr.get("y", 0)))
	_door_cx = _door_home.x
	door_cx = _door_cx
	# Door 12 D12: the live door centre y starts at the home base
	# (the rise kind moves it up from here).
	_d12_door_cy = _door_home.y
	door_cy = _d12_door_cy
	_d12_prev_hero_cx = -1.0
	_d17_prev_hero_cx = player.global_position.x if player != null else -1.0
	_d12_dir = 1.0 if float(level.get("spawn", {}).get("x", 0.0)) < _door_home.x else -1.0
	_door_sink_dy = 0.0
	_dm_t = 0.0
	_dm_state = ""
	_dm_state_t = 0.0
	_dm_trigger_t = -1.0
	_dm_attempt = 0
	_dm_dx_frame = 0.0
	door_win_allowed = true
	door_active = true
	door_state = _dm_kind
	_clear_l046_cluster()
	_train_boarded = false
	_train_next_step_at = -1.0
	_train_complete_at = -1.0
	_train_sink_dy = 0.0
	_train_exit_at = -1.0
	_train_exit_fade_t = 0.0
	_train_shape_reenable = null
	_l049_prev_feet_y = player.feet_pos().y if player != null else 0.0
	_l049_riding = false
	_l050_retracted = false
	_l050_retracting = false
	_l050_retract_t = 0.0
	_dm_step_idx = 0
	_dm_step_t = 0.0
	if door != null:
		door.set_live_centre(_door_home)
		door.set_sink(0.0)
		door.set_fade(1.0)
	if _dm_kind == "flee":
		# Approach side from spawn vs door home (nightmare mirrors
		# both, so this flips by construction -- no mirrored flag).
		_l046_dir = 1.0 if float(level.get("spawn", {}).get("x", 0.0)) < _door_home.x else -1.0
		_dm_state = "HOLD_HOME"
		door.set_active(true)
	elif _dm_kind == "train":
		# The exit door is ABSENT at spawn (it materializes after
		# train-complete); the train doors are the visible doors.
		# train_count = 1: the single pre-placed door at 742 (the
		# pool hides the other six until a step creates them).
		door.set_active(false)
		door_active = false
		door_win_allowed = false
		_dm_state = "IDLE"
		train_count = 1
		_collect_train_nodes()
		_train_apply_pool()
	elif _dm_kind == "slide":
		_dm_state = "HOLD"
		door.set_active(true)
		_dock_node = _find_visual_dock()
		_apply_dock()
	elif _dm_kind == "roam":
		_dm_state = "STEP"
		door.set_active(true)
		_l050_retract_node = _find_retract_section()
		_l050_walk_band_node = _find_walk_band()
	elif _dm_kind == "rise" or _dm_kind == "slide_crossing" or _dm_kind == "flee_slide":
		# Door 12 D12: crossing-triggered kinds. The door waits at
		# home until the hero crosses trigger_cx in the approach
		# direction (_d12_dir, derived above from spawn vs door
		# home, so nightmare flips it by construction).
		_dm_state = ""
		door.set_active(true)
	elif _dm_kind == "flee_teleport":
		# Door 17 D17-4: the door rests SUNK (22x16 bump, no win)
		# until the hero crosses trigger_cx (flee 1).
		# Door 18 D18-1 (03 Dec 2026): the L089 form (dict trigger
		# {kind hero_descend, feet_y}) rests VISIBLE at home with
		# the win allowed -- it only hides 0.23 s when the hero's
		# feet cross feet_y falling, then teleports to second_rect.
		# The form is distinguished by the trigger's type (dict vs
		# the L081 string "crossing"), so the sunk start is scoped
		# to the L081 form only.
		if _dm.get("trigger") is Dictionary:
			_dm_state = "REST"
			door.set_sunk(false)
			door.set_active(true)
			door.set_fade(1.0)
			door_win_allowed = true
		else:
			_dm_state = "REST_SUNK"
			door.set_sunk(true)
			door.set_active(false)
			door.set_fade(1.0)
			door_win_allowed = false
	elif _dm_kind in ["slide_in", "reveal_descend"]:
		# Door 28: door absent until its trigger (runtime D28
		# state machine owns it from set_d28_extras / _d28_reset).
		_dm_state = "D28_ABSENT"
		door.set_active(false)
		door_active = false
		door_win_allowed = false
	elif _dm_kind == "swap":
		_dm_state = "D28_PRESENT"
		door.set_active(true)
	elif _dm_kind == "travel_sine":
		# Door 17 D17-4: the door rests static until the hero
		# crosses trigger_cx, then teleports + rises + drifts.
		_dm_state = "REST"
		door.set_sunk(false)
		door.set_active(true)
	door_state = _dm_state


# Door 12 D12 (01 Dec 2026): level extras for Stage B
# (attempt_timers) and Stage C (corridor_close + the retracting
# bar). Called by the builder for any level carrying
# corridor_close or attempt_timers (L057, L058); the finds are by
# (w, h, top) -- mirror-invariant -- and best-effort (null on
# levels that lack the piece). The corridor teeth are hazards in
# hazards[]; their home rects are stamped here for the retry reset.
func set_door12_extras(level: Dictionary) -> void:
	_d12_corridor = level.get("corridor_close", {}) as Dictionary
	_d12_timers = (level.get("attempt_timers", []) as Array).duplicate()
	_d12_timer_idx = 0
	_d12_timer_t = 0.0
	_d12_corr_t = 0.0
	_d12_corr_state = 0
	_d12_corr_ceiling = _d12_find_platform(1272.0, 62.0, 52.0)
	_d12_corr_floor = _d12_find_platform(1272.0, 108.0, 612.0)
	_d12_bar = _d12_find_platform(142.0, 46.0, 390.0)
	_d12_pillar = _d12_find_platform(46.0, 238.0, 150.0)
	_d12_bottom_square = _d12_find_platform(46.0, 46.0, 486.0)
	_d12_mid_tab = _d12_find_platform(46.0, 48.0, 340.0)
	# Fix round 1 (F2): the top/bottom tabs draw retracted at
	# spawn (their episode pops stay unmodelled -- no timing
	# invented, §8 #27). The flag survives _retry via the node's
	# reset_state(); the mid tab stays full until 4.3 s.
	_d12_top_tab = _d12_find_platform(46.0, 48.0, 196.0)
	_d12_bottom_tab = _d12_find_platform(46.0, 46.0, 486.0)
	if _d12_top_tab != null:
		_d12_top_tab.set_tab_spawn_hidden()
	if _d12_bottom_tab != null:
		_d12_bottom_tab.set_tab_spawn_hidden()
	# Fix round 1 (F4): stamp the bar's full rect for the
	# symmetric shrink (the shrink is drawn/collided from this).
	if _d12_bar != null:
		_d12_bar_home = _d12_bar.rect
	_d12_bar_shrink_t = -1.0
	_d12_ceil_teeth = _d12_find_hazard(1272.0, 12.0, 114.0)
	_d12_floor_teeth = _d12_find_hazard(1272.0, 12.0, 600.0)
	if _d12_ceil_teeth != null:
		_d12_ceil_teeth_home = _d12_ceil_teeth.rect
	if _d12_floor_teeth != null:
		_d12_floor_teeth_home = _d12_floor_teeth.rect
	# Door 12 D12 (fix cycle 3): the corridor teeth ARE the bands'
	# edges in the official (ceiling band solid to y100, teeth
	# y102-112; floor band solid from y614, teeth y600-612) -- the
	# band rects already include the teeth height, so the bands draw
	# the zigzag edge and the teeth hazards draw nothing (their
	# rects stay the invisible kill zones). Draw-only: no collision
	# change, no kills() change. The finds are by (w, h, top),
	# mirror-invariant, so nightmare mode flags the mirrored bands
	# identically (the edge direction is vertical -- "down"/"up"
	# never mirror).
	if _d12_corr_ceiling != null:
		_d12_corr_ceiling.set_teeth_edge("down")
	if _d12_corr_floor != null:
		_d12_corr_floor.set_teeth_edge("up")
	if _d12_ceil_teeth != null:
		_d12_ceil_teeth.set_corridor_edge(true)
	if _d12_floor_teeth != null:
		_d12_floor_teeth.set_corridor_edge(true)
	_d12_bar_hidden = false
	_d12_bar_shrink_t = -1.0
	_d12_pillar_sink_t = -1.0
	_d12_bottom_slide_t = -1.0


# Door 13 D13: hand the L064 drop_bar + teeth to the runtime
# (called by the builder on levels carrying `gravity_flip`; the
# bar node owns the cycle, the runtime only gates the teeth and
# publishes the state). The finds are by (w, h, top) --
# mirror-invariant, like the D12 finds.
func set_d13_extras(_level: Dictionary) -> void:
	_d13_bar = _d12_find_platform(44.0, 50.0, 52.0)
	_d13_teeth = _d12_find_hazard(40.0, 10.0, 102.0)
	d13_bar_extended = false


# Door 13 D13: gate the drop_bar teeth on the bar's extended
# state (lethal + drawn only while fully extended) and publish
# the state for the autopilot + probes. Runs every physics frame
# in _physics_process (frozen during the death-hold, like the D12
# steps); the platform/hazard reset_state() calls in _retry
# restore the nodes, and this step re-asserts the gate on the
# first live frame.
func _d13_step(_delta: float) -> void:
	if _d13_bar != null:
		d13_bar_extended = _d13_bar.drop_bar_extended()
	if _d13_teeth != null:
		_d13_teeth.set_retracted(not d13_bar_extended)


# Door 15 D15-2 (02 Dec 2026): hand the Stage A door-slide
# record to the runtime (called by the builder on levels carrying
# `door_slide` -- L071 only). The runtime owns the slide state
# machine from here; set_door_slide also (re-)initializes it, so
# _retry calls it again via _d15_reset(). The door starts at its
# home centre (the level's door x/y); the slide fires only from
# the "waiting" state, on a qualifying bottom exit (see
# _d15_fire_wrap_event).
func set_door_slide(ds: Dictionary, level: Dictionary) -> void:
	_d15_slide = ds
	var dr: Dictionary = level.get("door", {})
	_d15_slide_home = Vector2(float(dr.get("x", 0)), float(dr.get("y", 0)))
	_d15_slide_state = "waiting"
	_d15_slide_t = 0.0
	door_cx = _d15_slide_home.x
	if door != null:
		door.set_live_centre(_d15_slide_home)


# Door 16 D16-10 (02 Dec 2026): hand the D16 level fields to
# the runtime (called by the builder after setup, only on levels
# carrying D16 fields). The runtime owns every D16 state machine
# from here; set_d16_extras also (re-)initializes them, so _retry
# calls it again via _d16_reset(). Node lookup is by kind / type /
# data rect (mirror-invariant where the rect is mirrored -- the
# L079 notch / mass / saws are found by (w, h, top) like the D12
# finds, so nightmare works).
func set_d16_extras(level: Dictionary) -> void:
	_d16_level_id = str(level.get("id", ""))
	_d16_level_t = 0.0
	_d16_slide_steps = []
	if level.has("door_slide") and typeof(level["door_slide"]) == TYPE_ARRAY:
		_d16_slide_steps = (level["door_slide"] as Array).duplicate()
	_d16_launch_zone = level.get("launch_zone", {}) as Dictionary
	# L078 launch bar (D16-NM fix, 02 Dec 2026): the solid
	# platform at y240 containing the launch zone's centre.
	# The level data is already mirrored in nightmare mode, so
	# this derives the correct bar in both modes ([672,864]
	# normal, [416,608] nightmare). _d16_c_step used to hardcode
	# [672,864] and the launch never fired in nightmare mode.
	_d16_launch_bar = Rect2()
	_d16_gap_cx = 0.0
	if not _d16_launch_zone.is_empty():
		var lzxr: Variant = _d16_launch_zone.get("x_range", [])
		if typeof(lzxr) == TYPE_ARRAY and (lzxr as Array).size() == 2:
			var zcx: float = (float((lzxr as Array)[0]) + float((lzxr as Array)[1])) * 0.5
			var bar_xs: Array = []
			for p in (level.get("platforms", []) as Array):
				var pd: Dictionary = p as Dictionary
				if str(pd.get("kind", "")) == "solid" and absf(float(pd.get("y", 0.0)) - 240.0) < 1.0:
					var px: float = float(pd.get("x", 0.0))
					var pw: float = float(pd.get("w", 0.0))
					bar_xs.append(Vector2(px, px + pw))
					if zcx >= px and zcx <= px + pw:
						_d16_launch_bar = Rect2(px, 240.0, pw, 48.0)
			# Gap centre: the midpoint between the two y240 bars
			# (the filler sits in the gap at load and retracts).
			# bar_xs is [left_end, right_start] sorted by x.
			if bar_xs.size() >= 2:
				bar_xs.sort()
				_d16_gap_cx = (float((bar_xs[0] as Vector2).y) + float((bar_xs[1] as Vector2).x)) * 0.5
	_d16_reveal = level.get("reveal", {}) as Dictionary
	# L079 wrap walk direction (D16-NM fix, 02 Dec 2026):
	# sign(door.x - spawn.x) from the (mirrored) level data
	# (+1 normal: door 1224, spawn 66; -1 nightmare: door 56,
	# spawn 1214). The launch trigger walks toward the door.
	_d16_wrap_dir = 1.0
	if level.has("door") and level.has("spawn"):
		var _dd: Dictionary = level["door"] as Dictionary
		var _sp: Dictionary = level["spawn"] as Dictionary
		var _dx: float = float(_dd.get("x", 0.0)) - float(_sp.get("x", 0.0))
		if _dx != 0.0:
			_d16_wrap_dir = signf(_dx)
	_d16_teleport = level.get("door_teleport", {}) as Dictionary
	_d16_sweep = level.get("sweep", {}) as Dictionary
	_d16_wave = null
	_d16_gap_filler = null
	_d16_spb = null
	_d16_slide_segment = null
	_d16_pit_segment = null
	_d16_saws = []
	_d16_notch = null
	_d16_load_mass = null
	_d16_b_s3 = null
	_d16_b_s3a = null
	_d16_b_cyclers = []
	_d16_b_triggered = false
	_d16_cap = null
	_d16_cap_fade_t = -1.0
	_d16_cap_faded = false
	for h in hazards:
		if h is TTHazard:
			var hz := h as TTHazard
			if hz.htype == "teeth_wave":
				_d16_wave = hz
			if hz.htype == "saw" and _d16_level_id == "L079":
				_d16_saws.append(hz)
	for p in platforms:
		if p is TTPlatform:
			var pl := p as TTPlatform
			if pl.kind == "gap_filler":
				_d16_gap_filler = pl
			# Rev. 4.4 cycle 1 (R-B6): the board-triggered elevator.
			if pl.kind == "elevator":
				_d16_elevator = pl
			if pl.kind == "warp" and pl.warp_subtype == "sweeper":
				_d16_spb = pl
			# L076 pit segment: the builder splits the walk band
			# into [46,384,46,16] / [92,384,48,16] / [140,384,1106,16];
			# the middle segment IS the pit (disabled on slide step 2).
			if _d16_level_id == "L076" and pl.rect == Rect2(92, 384, 48, 16):
				_d16_pit_segment = pl
			# L077 slide segment: the piston whose rect.x matches
			# the door_slide step's slide_segment x (1152).
			if _d16_level_id == "L077" and pl.kind == "piston" and pl.rect.position.x == 1152.0:
				_d16_slide_segment = pl
			# L077 hero-gated latch (rev. 4.4, R-B3): the trigger
			# pistons (S3 = the wide one, S3a = the narrow one) and
			# the fast cyclers to freeze (S1/S2 — period < 10, no
			# trigger; P4's period-20 one-shot is NOT frozen).
			if _d16_level_id == "L077" and pl.kind == "piston":
				if pl.piston_trigger_x > 0.0:
					if pl.rect.size.x > 50.0:
						_d16_b_s3 = pl
					else:
						_d16_b_s3a = pl
				elif pl.piston_cycle and pl.piston_period_s > 0.0 and pl.piston_period_s < 10.0:
					_d16_b_cyclers.append(pl)
			# L079 wall cap (rev. 4.4, R-A1): the load-only visual
			# rect [1200,52,50,44] — found by size + top (mirror-
			# invariant); the notch is (46,240) at y96, so this is
			# unique.
			if _d16_level_id == "L079" and pl.kind == "visual" and pl.rect.size == Vector2(50, 44) and pl.rect.position.y == 52.0:
				_d16_cap = pl
			# L079 notch (visual recess filler) + load mass (solid):
			# found by (w, h, top) -- mirror-invariant.
			if _d16_level_id == "L079" and pl.kind == "visual" and pl.rect.size == Vector2(46, 240) and pl.rect.position.y == 96.0:
				_d16_notch = pl
			if _d16_level_id == "L079" and pl.kind == "solid" and pl.rect.size == Vector2(80, 48) and pl.rect.position.y == 384.0:
				_d16_load_mass = pl
	_d16_reset()


# Door 17 D17-1/D17-4/D17-6 (03 Dec 2026): hand the D17 level pieces
# to the runtime (called by the builder after setup, only on levels
# L081-L085). The runtime owns the A thinning trigger + ball fall,
# the rolling-trough push, and the D drift-ball list (pass-through
# ball-ball meetings, rev. 3.4 D17-D4b -- no reversal)
# from here; set_d17_extras also (re-)initializes them, so _retry
# calls _d17_reset() again. Node lookup is by kind / mode (the
# thinning platform, the track ball, the drift balls).
func set_d17_extras(level: Dictionary) -> void:
	_d17_level_id = str(level.get("id", ""))
	_d17_level_t = 0.0
	_d17_thin_node = null
	_d17_track_ball = null
	_d17_drift_balls = []
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).kind == "thinning":
			_d17_thin_node = p
	for h in hazards:
		if h is TTHazard and (h as TTHazard).htype == "ball":
			if (h as TTHazard).ball_mode == "track":
				_d17_track_ball = h
			elif (h as TTHazard).ball_mode == "drift":
				_d17_drift_balls.append(h)
	_d17_reset()


# Door 17 D17-1/D17-4/D17-6: reset the D17 attempt state (called
# from set_d17_extras at load and from _retry). The platform /
# hazard nodes reset via their own reset_state() in _retry (the
# thinning platform restarts full, the balls restart their laws).
func _d17_reset() -> void:
	_d17_level_t = 0.0
	_d17_thin_started = false
	_d17_thin_start_t = -1.0
	_d17_gone_t = -1.0
	_d17_fall_fired = false
	if player != null and is_instance_valid(player):
		_d17_prev_hero_cx = player.global_position.x


# Door 17 D17-4: hero-cx crossing test for the door triggers
# (flee_teleport trigger_cx / flee2_trigger_cx, travel_sine
# trigger_cx). A sign-change test, NOT one-sided: in nightmare the
# hero spawns on the far side of the mirrored trigger and a
# one-sided test would fire at spawn (the A-ball lesson in
# hazard_node.gd _update_ball_track). Consumes the crossing: the
# caller must test at most one trigger per frame.
func _d17_crossed(trig: float) -> bool:
	if player == null:
		return false
	var cx := player.global_position.x
	var crossed := _d17_prev_hero_cx >= 0.0 \
		and (_d17_prev_hero_cx - trig) * (cx - trig) <= 0.0 \
		and cx != _d17_prev_hero_cx
	_d17_prev_hero_cx = cx
	return crossed


# Door 17 D17-1/D17-6/D17-7: the D17 per-frame step. Runs in
# _physics_process (live play only -- after the dead/completed
# early-returns, like the D16 steps).
func _d17_step(_delta: float) -> void:
	# L081: the rolling trough follows the live platform top
	# (trough bottom = top - 4 -> trough cy = top - 51); the
	# first ball-trough event after activation starts the
	# thinning; the ball falls fall_delay_s after the platform
	# is gone (D17-7).
	if _d17_track_ball != null and _d17_thin_node != null:
		_d17_track_ball.set_ball_roll_trough(_d17_thin_node.thin_live_top() - 51.0)
		if _d17_track_ball.ball_trough_event() and not _d17_thin_started:
			_d17_thin_node.thin_start()
			_d17_thin_started = true
			_d17_thin_start_t = _d17_level_t
		if _d17_thin_started and not _d17_fall_fired:
			if _d17_thin_node.thin_is_gone():
				if _d17_gone_t < 0.0:
					_d17_gone_t = _d17_level_t
				elif _d17_level_t >= _d17_gone_t + _d17_track_ball.ball_fall_delay_s:
					_d17_track_ball.start_ball_fall()
					_d17_fall_fired = true
	# L084: ball-ball meetings are PASS-THROUGH (DESIGN-SPEC rev. 3.4,
	# D17-D4b): the drift balls pass through each other with no
	# contact test and no velocity change -- the official track
	# shows ONE merged comp (w 48-51 px) at all three meetings,
	# which contact reversal (|Dcx| < 94) could never produce.
	# The rev. 3.1-3.3 elastic reversal block that lived here is
	# WITHDRAWN as refuted (fix-round cycle 2). Wall reversal
	# still lives in hazard_node.gd _update_ball_drift, untouched.
	# _d17_drift_balls is kept populated (set_d17_extras) for
	# future D-law readers; no per-frame work is needed here.


# Door 18 D18-1 (03 Dec 2026): D18 extras. Called by the builder
# for L086-L090 only (the builder gates on the level id, like
# set_d17_extras). Finds the L089 retracting pedestal (the solid
# platform whose span contains the rest door's cx and whose top is
# within 4 px of the door's base y -- mirror-safe by construction:
# the mirrored rest door sits on the mirrored P1) and the L089 SG
# spike strip (appear_trigger). Computes the L088 crumble support
# spans + landing zones from the level data and hands them to the
# crate nodes (the per-frame fall / landing test lives in
# platform_node.gd _crate_step).
func set_d18_extras(level: Dictionary) -> void:
	_d18_level_id = str(level.get("id", ""))
	_d18_level_t = 0.0
	_d18_pedestal = null
	_d18_retract_fired = false
	_d18_sg = null
	_d18_prev_feet_y = -1.0
	var dr: Dictionary = level.get("door", {})
	var door_cx0 := float(dr.get("x", 0.0))
	var door_base := float(dr.get("y", 0.0))
	for p in platforms:
		if p is TTPlatform:
			var node := p as TTPlatform
			if node.kind == "solid":
				if door_cx0 >= node.rect.position.x and door_cx0 <= node.rect.end.x and absf(node.rect.position.y - door_base) <= 4.0:
					_d18_pedestal = node
	for h in hazards:
		if h is TTHazard and (h as TTHazard).htype == "spikes" and (h as TTHazard).has_appear_trigger:
			_d18_sg = h
	var data_plats: Array = level.get("platforms", [])
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).kind == "crate" and (p as TTPlatform).crate_has_crumble:
			var node2 := p as TTPlatform
			var rest := node2.rect
			# Support: the solid platform below whose top is within
			# 4 px of the crate's bottom and whose span overlaps
			# the crate's rest span the most (K2->K1, K3->K4,
			# K5->K6, K7->K8, K10->P1).
			var best_span := Vector2(-1.0, -1.0)
			var best_ov := 0.0
			for dp in data_plats:
				var dd: Dictionary = dp
				if str(dd.get("kind", "")) != "solid":
					continue
				var r := Rect2(float(dd.get("x", 0.0)), float(dd.get("y", 0.0)), float(dd.get("w", 0.0)), float(dd.get("h", 0.0)))
				if absf(r.position.y - rest.end.y) > 4.0:
					continue
				var ov := minf(r.end.x, rest.end.x) - maxf(r.position.x, rest.position.x)
				if ov > best_ov:
					best_ov = ov
					best_span = Vector2(r.position.x, r.end.x)
			# Landing zones: solid platforms below the crate whose
			# span overlaps the crate's rest span expanded by 200 px
			# each side (a generous candidate set -- the per-frame
			# overlap test in platform_node decides the landing).
			var zones: Array = []
			for dp2 in data_plats:
				var dd2: Dictionary = dp2
				if str(dd2.get("kind", "")) != "solid":
					continue
				var r2 := Rect2(float(dd2.get("x", 0.0)), float(dd2.get("y", 0.0)), float(dd2.get("w", 0.0)), float(dd2.get("h", 0.0)))
				if r2.position.y <= rest.end.y:
					continue
				if r2.end.x < rest.position.x - 200.0 or r2.position.x > rest.end.x + 200.0:
					continue
				zones.append(r2)
			node2.set_d18_crate_support(best_span, zones)
	_d18_reset()


# Door 18 D18-1 (03 Dec 2026): reset the D18 attempt state (called
# from set_d18_extras at load and from _retry). The platform /
# hazard nodes reset via their own reset_state() in _retry (the
# pedestal restores full width, the crates restore rest, the SG
# re-arms its appear trigger).
func _d18_reset() -> void:
	_d18_level_t = 0.0
	_d18_retract_fired = false
	if player != null and is_instance_valid(player):
		_d18_prev_feet_y = player.feet_pos().y


# Door 18 D18-1 (03 Dec 2026): the hero-feet descend crossing test
# for the L089 flee_teleport trigger (feet_y 376, MODEL): fires
# when the hero's feet cross feet_y downward while falling. A
# sign-change test, NOT one-sided (the _d17_crossed pattern).
func _d18_descend_crossed() -> bool:
	if player == null:
		return false
	var trig: Dictionary = _dm.get("trigger", {})
	var feet_y := float(trig.get("feet_y", 376.0))
	var fy := player.feet_pos().y
	var crossed := _d18_prev_feet_y >= 0.0 and _d18_prev_feet_y < feet_y and fy >= feet_y and player.velocity.y > 0.0
	_d18_prev_feet_y = fy
	return crossed


# Door 18 D18-1 (03 Dec 2026): the D18 per-frame step. Runs in
# _physics_process (live play only -- after the dead/completed
# early-returns, like the D16/D17 steps). Passes the live
# rise-slab rects to the SG hazard each frame (gap-masking); the
# slabs expand / sink, so the mask follows their live rects
# (1 frame stale at most -- the runtime runs before the platform
# nodes each frame -- 0.2 px at the 12 px/s sink, invisible).
func _d18_step(_delta: float) -> void:
	if _d18_sg != null and is_instance_valid(_d18_sg):
		var rects: Array = []
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).kind == "rise_slab":
				var lr := (p as TTPlatform).live_rect()
				if lr.size.x > 0.0 and lr.size.y > 0.0:
					rects.append(lr)
		_d18_sg.set_d18_slab_rects(rects)


# Door 19 D19-3 (04 Dec 2026): find the L094 door-carrier lift
# (called by the builder, L091-L095 only -- no-ops on other levels
# by id: _d19_lift6 stays null there and _d19_step no-ops).
func set_d19_extras(level: Dictionary) -> void:
	_d19_level_id = str(level.get("id", ""))
	_d19_lift6 = null
	for p in platforms:
		if p is TTPlatform:
			var node := p as TTPlatform
			if node.kind == "lift" and node.lift_carries_door:
				_d19_lift6 = node
	_d19_reset()


# Door 19 D19-3 (04 Dec 2026): reset the D19 attempt state (called
# from set_d19_extras at load and from _retry). The door snaps back
# to its stored home (the rest position); the lift nodes reset via
# their own reset_state() in _retry (lifts snap to rest, popups
# re-park, the rise_slide returns, the pit_fill re-parks).
func _d19_reset() -> void:
	if door != null:
		door.set_live_centre(_door_home)
		door_cx = _door_home.x
		_door_cx = _door_home.x
		door_cy = _door_home.y
		_d12_door_cy = _door_home.y


# Door 19 D19-3 (04 Dec 2026): the D19 per-frame step -- the L094
# door rides lift 6 (panel base = lift top - 4; the door centre y
# IS the base y). The x stays at the stored home (the lift never
# moves horizontally, and the home x is already the mirrored x in
# nightmare). Runs in _physics_process BEFORE the dead early-return
# (like _check_warp_triggers), so the door follows lift 6's on_death
# retract during the death hold too -- otherwise the door would
# float at its risen position while the lift retracts below it.
# The win check reads the live door rect, so the risen door is the
# win door (the rest position is load state only).
func _d19_step(_delta: float) -> void:
	if _d19_lift6 == null or not is_instance_valid(_d19_lift6):
		return
	if door == null:
		return
	var base_y := _d19_lift6.lift_live_top() - 4.0
	door.set_live_centre(Vector2(_door_home.x, base_y))
	door_cx = _door_home.x
	_door_cx = _door_home.x
	door_cy = base_y
	_d12_door_cy = base_y



# Door 20 D20-1 (05 Dec 2026): Levers extras (L096-L100 only --
# set_d20_extras no-ops on other levels by id). L096: keep the
# slab node for the crush check. L098: link the shelf + ramp to
# the square (they poll its trigger state). L100: link the hubs
# entry to bar index 4 (the moving hub rides it, M-10).
func set_d20_extras(level: Dictionary) -> void:
	_d20_level_id = str(level.get("id", ""))
	_d20_slab = null
	if _d20_level_id == "L096":
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).kind == "lever_slab":
				_d20_slab = p as TTPlatform
	if _d20_level_id == "L098":
		var sq: TTPlatform = null
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).kind == "lever_square" and (p as TTPlatform).d20_sq_part == "square":
				sq = p as TTPlatform
		if sq != null:
			for p in platforms:
				if p is TTPlatform and (p as TTPlatform).kind == "lever_square":
					var n := p as TTPlatform
					if n.d20_sq_part == "shelf" or n.d20_sq_part == "ramp":
						n.set_d20_square(sq)
	if _d20_level_id == "L100":
		var hub: TTPlatform = null
		var bar4: TTPlatform = null
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).kind == "lever_swing":
				var n2 := p as TTPlatform
				if n2.d20_sw_hubs_only:
					hub = n2
				elif n2.d20_sw_bar_index == 4:
					bar4 = n2
		if hub != null and bar4 != null:
			hub.set_d20_hub_bar(bar4)


# Door 21 D21 (06 Dec 2026): Soko extras (L101-L105 only --
# set_d21_extras no-ops on other levels by id). Called by the
# builder after setup. Nodes are identified by kind + rest rect
# (mirror-invariant: the nightmare transform mirrors the level
# dict before the nodes are built, so rest rects are the live
# ones). The ceiling saw and the maze-gate flanks/stage-2 plugs
# are hidden at load per the spec (state A / hidden saw).
func set_d21_extras(level: Dictionary) -> void:
	_d21_level_id = str(level.get("id", ""))
	if _d21_level_id not in ["L101", "L102", "L103", "L104", "L105"]:
		_d21_level_id = ""
		return
	_d21_level_t = 0.0
	_d21_is_nm = TTState.nightmare
	_d21_saw = null
	_d21_saw_state = 0
	_d21_saw_t = 0.0
	_d21_slide = false
	_d21_slide_elapsed = 0.0
	_d21_gate_door = null
	_d21_gate_flanks = []
	_d21_gate_s2 = []
	_d21_gate_state = 0
	_d21_gate_h4 = Rect2()
	_d21_gate_s2_x = []
	_d21_panels = []
	_d21_panel_hazard = null
	_d21_panel_retracted = false
	_d21_panel_redescended = false
	_d21_prev_hero_cx = -1.0
	_d21_climb_zones = []
	_d21_climb_speed = 300.0
	_d21_discs = []
	_d21_sweeps = []
	_d21_lift = null
	_d21_notch = null
	_d21_top_notch = null
	_d21_entry_lifting = false
	_d21_entry_t = 0.0
	var door_cx_home := _door_home.x
	# Collect the D21 nodes by kind + rest rect.
	for p in platforms:
		if p is TTPlatform:
			var n := p as TTPlatform
			match n.kind:
				"soko_disc":
					_d21_discs.append(n)
				"soko_sweep":
					_d21_sweeps.append(n)
				"soko_lift":
					_d21_lift = n
				"visual":
					# Recheck fix round 2 (V-1): the L105 left room
					# notch (lift_notch=True) -- driven from the
					# lift's docked state in _d21_lift_step().
					if n.has_lift_notch:
						_d21_notch = n
					# Recheck fix round 3 (R2-A4): the L105 top
					# room notch (top_notch=True) -- driven from
					# the lift's live top in _d21_lift_step().
					if n.has_top_notch:
						_d21_top_notch = n
				"reveal_panel":
					_d21_panels.append(n)
				"climb_shaft":
					# Zone grown by 4 px for the overlap test
					# (at feet 432 exactly the hero's body only
					# touches the right-shaft zone boundary).
					_d21_climb_zones.append(n.rect.grow(4.0))
				"solid":
					# Ceiling saw (L101): the only solid with
					# w218 h60 y0.
					if n.rect.size == Vector2(218.0, 60.0) and n.rect.position.y == 0.0:
						_d21_saw = n
						_d21_saw_x = n.rect.position.x
						# Slide toward the near wall: rest on the
						# right half slides left, left half right.
						_d21_saw_slide_dir = -1.0 if n.rect.get_center().x > 640.0 else 1.0
					# Maze-gate plugs (L103): solids at y192 w44.
					# 44x96 = door plug + flanks, 44x50 = stage-2.
					if level.has("maze_gate") and n.rect.position.y == 192.0 and n.rect.size.x == 44.0:
						if n.rect.size.y == 96.0:
							if absf(n.rect.get_center().x - door_cx_home) < 24.0:
								_d21_gate_door = n
							else:
								_d21_gate_flanks.append(n)
						elif n.rect.size.y == 50.0:
							_d21_gate_s2.append(n)
							_d21_gate_s2_x.append(Vector2(n.rect.position.x, n.rect.end.x))
					# H4 corridor (L103): the solid w812 h48 y432.
					if level.has("maze_gate") and n.rect.size == Vector2(812.0, 48.0) and n.rect.position.y == 432.0:
						_d21_gate_h4 = n.rect
	# Drop-panel hazard (L102): the spikes hazard w140 h50 y288.
	for h in hazards:
		if h.rect.size == Vector2(140.0, 50.0) and h.rect.position.y == 288.0:
			_d21_panel_hazard = h
	# Climb speed from the level dict (nightmare sets 462).
	if _d21_level_id == "L102":
		for pl in (level.get("platforms", []) as Array):
			var pd := pl as Dictionary
			if str(pd.get("kind", "")) == "climb_shaft":
				_d21_climb_speed = float(pd.get("climb_speed_px_s", 300.0))
				break
	# Disc merge targets: the pair centre +/- 24, sign by roll dir
	# (mirror-invariant: computed from the live rest centres).
	# Only the ROLLING discs merge -- _d21_discs also holds the
	# static pocket disc (dir 0), so size() == 3 and the old
	# size() == 2 test never fired: the targets were never set
	# and the corridor discs rolled through each other forever
	# (the left disc ran right into the hero on the middle
	# corridor, L102 normal death at t~4.9s).
	var _d21_rollers: Array = []
	for d in _d21_discs:
		if (d as TTPlatform)._d21_disc_dir != 0:
			_d21_rollers.append(d)
	if _d21_rollers.size() == 2:
		var cxs: Array = []
		for d in _d21_rollers:
			cxs.append((d as TTPlatform).rect.get_center().x)
		var pair_cx := (float(cxs[0]) + float(cxs[1])) * 0.5
		for d in _d21_rollers:
			var dn := d as TTPlatform
			if dn._d21_disc_dir > 0:
				dn._d21_disc_target_x = pair_cx - 24.0
			elif dn._d21_disc_dir < 0:
				dn._d21_disc_target_x = pair_cx + 24.0
	# Sliding door (L104): read the level field.
	if level.has("sliding_door"):
		var sd := level["sliding_door"] as Dictionary
		_d21_slide = true
		_d21_slide_delay = float(sd.get("start_delay_s", 5.2))
		_d21_slide_speed = float(sd.get("slide_speed_px_s", 15.0))
		_d21_slide_dir = float(sd.get("slide_dir", 1.0))
		_d21_slide_clamp_cx = 1030.0 if _d21_slide_dir > 0.0 else 250.0
		_d21_slide_cx = float(sd.get("start_x", 670.0)) + 18.0
		_d21_slide_cy = _door_home.y
	# Hide the ceiling saw at load (it appears on the hero-x trigger).
	if _d21_saw != null:
		_d21_saw.visible = false
		_d21_saw.set_collision_disabled(true)
	# Maze gate state A at load: door plug IN, flanks + stage-2 OUT.
	_d21_apply_gate_state()
	if player != null:
		player.climb_speed_px_s = _d21_climb_speed


# Door 21 D21 (06 Dec 2026): apply the maze-gate plug states for
# the current _d21_gate_state. A plug that is OUT is hidden and
# has no collision; IN is drawn and solid.
func _d21_apply_gate_state() -> void:
	if _d21_gate_door != null:
		var door_in := _d21_gate_state == 0
		_d21_gate_door.visible = door_in
		_d21_gate_door.set_collision_disabled(not door_in)
	for f in _d21_gate_flanks:
		var fl := f as TTPlatform
		var flank_in := _d21_gate_state >= 1
		fl.visible = flank_in
		fl.set_collision_disabled(not flank_in)
	for s in _d21_gate_s2:
		var s2 := s as TTPlatform
		var s2_in := _d21_gate_state >= 2
		s2.visible = s2_in
		s2.set_collision_disabled(not s2_in)


# Door 21 D21 (06 Dec 2026): reset the D21 attempt state (called
# from _retry AFTER the platform/hazard reset loops, so the gate
# and saw re-hide after the generic reset restores them). The
# sliding door is NOT reset here (reset_on_death is false -- its
# clock + position persist across deaths).
func _d21_reset() -> void:
	_d21_level_t = 0.0
	_d21_gate_state = 0
	_d21_apply_gate_state()
	_d21_panel_retracted = false
	_d21_panel_redescended = false
	_d21_prev_hero_cx = -1.0
	_d21_entry_lifting = false
	_d21_entry_t = 0.0
	if player != null and is_instance_valid(player):
		player.climb_shaft_zone = false
		player.d21_push_hold = false
	# The saw re-hides at respawn (the attempt restarts; the
	# hero-x trigger re-fires when he reaches x588 again).
	if _d21_saw != null:
		_d21_saw_state = 0
		_d21_saw_t = 0.0
		_d21_saw.visible = false
		_d21_saw.set_collision_disabled(true)
		_d21_saw.set_live_rect(Rect2(_d21_saw_x, 0.0, 218.0, 60.0))

# Door 22 D22 (09 Dec 2026, DESIGN-SPEC rev. 4) -- runtime functions.
# Spliced into godot/scripts/level_runtime.gd by
# door22/edit_runtime_d22.py (after _d21_reset, before _d20_crush_step).
# The bomb law lives here; the draw-only layer is TTBombLayer
# (godot/scripts/bomb_node.gd); the validators are TTLevelData
# (_validate_d22_fields / _validate_bomb_hazard) and
# tools/check_levels.py (_check_d22_fields / _check_bomb_hazard).
#
# Clocks: _d22_level_t is the ABSOLUTE level clock (waves fire on
# it; it never resets on death -- the D21 slide-clock precedent).
# _d22_attempt_t is the L110 attempt clock (reset on retry).
# L106-L109 state is a pure function of _d22_level_t (+ the L106
# split latch and the L107 landed products, which persist across
# deaths); L110 state is rebuilt every attempt in _d22_reset.
#
# Fall profile (DESIGN-SPEC section 4.2): two-segment linear
# through the measured half-speeds -- the first half of the fall
# distance at fall_speed_first, the second half at
# fall_speed_steady. Bombs spawn with centre cy = -22 (fully above
# the screen); first visibility is ~0.13 s later (G4 +-0.3 s).
# L108 drift bombs fall straight at the drift_pair vy and drift
# after cy >= drift_onset_cy until they reach land_cx (exact
# landings, not duration-derived). L110 single bombs fall linearly
# with (vx_runtime, vy) from cy = +10 (DESIGN-SPEC D22-DATA-44).
#
# Face law (DESIGN-SPEC section 4.3): a falling bomb / the roller /
# an explosion square kills on ANY overlap. A landed block or
# product is safe on top (feet at its top, +-8 px) and lethal on
# the side (feet below its top + 8). L110 terminal flashes are
# visual only (the bomb already vanished).


func set_d22_extras(level: Dictionary) -> void:
	_d22_level_id = str(level.get("id", ""))
	if _d22_level_id not in ["L106", "L107", "L108", "L109", "L110"]:
		_d22_level_id = ""
		return
	_d22_level_t = 0.0
	_d22_attempt_t = 0.0
	_d22_is_nm = TTState.nightmare
	_d22_row = {}
	_d22_single = {}
	_d22_block = {}
	_d22_roller = {}
	_d22_spawns = []
	_d22_spawn_idx = 0
	_d22_cascade_cxs = []
	_d22_cascade_t0 = -1.0
	_d22_cascade_idx = 0
	_d22_land = {}
	_d22_bombs = []
	_d22_blocks = []
	_d22_squares = []
	_d22_flashes = []
	_d22_products = []
	_d22_product_landed = []
	_d22_bar = null
	_d22_bar_split = false
	_d22_prev_hero_x = -1.0
	_d22_bar_half_rects = []
	_d22_bar_state = 0
	_d22_bar_y = 428.0
	_d22_bar_spans = []
	_d22_roller_state = 0
	_d22_roller_cx = 0.0
	_d22_bars = []
	_d22_ceiling = null
	_d22_slide = {}
	_d22_slide_state = 0
	_d22_slide_t = 0.0
	_d22_current_bar = 0
	_d22_depart_bar = 0
	_d22_depart_t = -1.0
	_d22_event_idx = 0
	_d22_event_idx_at_attempt_start = 0
	_d22_event_pending = false
	_d22_event_at = -1.0
	_d22_attempt_events = 0
	_d22_attempt_no = 1
	_d22_grace_until = -1.0
	_d22_roller_rot = 0.0
	_d22_last_bomb_t = -1.0
	# Collect the hazard dicts.
	for h in (level.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var hd: Dictionary = h
		match str(hd.get("type", "")):
			"bomb_row":
				_d22_row = hd
			"bomb_single":
				_d22_single = hd
			"bomb_block":
				_d22_block = hd
			"bomb_roller":
				_d22_roller = hd
	# Collect the platform nodes + solid rects.
	var plat_col := Color(0.145, 0.435, 0.494)
	for p in platforms:
		if p is TTPlatform:
			var n := p as TTPlatform
			plat_col = n.plat_col
			if n.kind == "solid":
				_d22_solids.append(n.rect)
	# Match the bomb platform dicts to their nodes (by kind + rect).
	for pd in (level.get("platforms", []) as Array):
		if typeof(pd) != TYPE_DICTIONARY:
			continue
		var pdd: Dictionary = pd
		var pk := str(pdd.get("kind", ""))
		var pr := Rect2(float(pdd.get("x", 0.0)), float(pdd.get("y", 0.0)), float(pdd.get("w", 0.0)), float(pdd.get("h", 0.0)))
		if pk == "bomb_product":
			if _d22_no_product_cxs.is_empty():
				_d22_no_product_cxs = (pdd.get("no_product_cx", []) as Array).duplicate()
			var pn := _d22_find_platform("bomb_product", pr)
			if pn != null:
				_d22_products.append(pn)
				_d22_product_landed.append(false)
				pn.visible = false
				pn.set_collision_disabled(true)
		elif pk == "bomb_bar":
			_d22_bar = _d22_find_platform("bomb_bar", pr)
			_d22_bar_data = pdd
			if _d22_bar != null:
				_d22_bar.visible = false
		elif pk == "crumble_bar":
			var cn := _d22_find_platform("crumble_bar", pr)
			if cn == null:
				continue
			if pdd.has("ceiling_bar"):
				_d22_ceiling = cn
				_d22_ceiling_rest = pr
				_d22_ceiling_data = pdd.get("ceiling_bar", {})
			elif pdd.has("bar"):
				_d22_bars.append({
					"node": cn, "bar": int(pdd.get("bar", 0)), "rest": pr,
					# Recheck fix round 1 (A2, D22-RUNTIME-7): the bars
					# rest FULL-WIDTH; "rest" (the data rect) is the
					# post-notch geometry the notch lerps toward.
					"full": Rect2(0.0, pr.position.y, 1280.0, pr.size.y),
					"notch_t": -1.0, "notch_done": false,
					"leave_to_gone": (pdd.get("leave_to_gone", []) as Array).duplicate(),
					"shrink_duration": (pdd.get("shrink_duration", []) as Array).duplicate(),
					"remnant_linger": (pdd.get("remnant_linger", []) as Array).duplicate(),
					"remnant_px": float(pdd.get("remnant_px", 140.0)),
					"leave_t": -1.0, "leave_rect": pr, "state": 0,
				})
	# L110 Bar 5 is a plain solid (never crumbles) -- it is the
	# fifth bar the hero stands on (the slide triggers from it).
	if _d22_level_id == "L110":
		var b5 := _d22_find_platform("solid", Rect2(0.0, 532.0, 1280.0, 44.0))
		if b5 != null:
			_d22_bars.append({
				"node": b5, "bar": 5, "rest": Rect2(0.0, 532.0, 1280.0, 44.0),
				"leave_to_gone": [], "shrink_duration": [], "remnant_linger": [],
				"remnant_px": 140.0, "leave_t": -1.0, "state": 0,
			})
		_d22_bars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["bar"]) < int(b["bar"]))
		# Recheck fix round 1 (A2, D22-RUNTIME-7): bars rest FULL-WIDTH;
		# the data rects are the post-notch geometry. Set the live
		# rects to full here (build); _d22_reset does the same on retry
		# and the notch step in _d22_l110_step opens them on arrival.
		for be0 in _d22_bars:
			var bd0: Dictionary = be0
			if int(bd0.get("bar", 0)) >= 1 and int(bd0.get("bar", 0)) <= 4:
				var bn0 := bd0["node"] as TTPlatform
				if bn0 != null and is_instance_valid(bn0):
					bn0.set_live_rect(bd0["full"])
		if level.has("sliding_door"):
			_d22_slide = level.get("sliding_door", {})
			# The schema door field is the SLID position; the door
			# starts at rest (DESIGN-SPEC section 2.5 / E16).
			var rest_cx := float(_d22_slide.get("rest_centre_x", 254.0))
			var base_y := float(_d22_slide.get("base_y", 532.0))
			if door != null:
				door.set_live_centre(Vector2(rest_cx, base_y))
				door_cx = rest_cx
				_door_cx = rest_cx
			door_win_allowed = false
			d22_slide_cx = rest_cx
			_d22_slide_from_cx = rest_cx
			_d22_slide_to_cx = float(_d22_slide.get("slid_centre_x", 158.0))
			var _fs: Array = _d22_slide.get("frame_slid", [])
			if _fs.size() == 4:
				_d22_frame_slid = Rect2(float(_fs[0]), float(_fs[1]), float(_fs[2]), float(_fs[3]))
	# Landed-block pool: 12 reusable solid nodes (64x48,
	# D22-DATA-47). Hidden at load; the step assigns them.
	for k in range(12):
		var bn := TTPlatform.new()
		bn.setup({"kind": "solid", "x": 0, "y": 0, "w": 64, "h": 48, "one_way": true}, plat_col, 0.0)
		bn.visible = false
		bn.set_collision_disabled(true)
		add_child(bn)
		_d22_block_pool.append(bn)
	# Bomb draw layer (z 10, above the platforms).
	_d22_bomb_layer = TTBombLayer.new()
	_d22_bomb_layer.set_colour(plat_col)
	_d22_bomb_layer.z_index = 10
	add_child(_d22_bomb_layer)
	# Build the wave spawn schedule (L106-L109) + the L109 cascade.
	_d22_build_spawns()
	# L106 wave land times (for the bar sink: land + 1.5 s).
	if _d22_level_id == "L106":
		var wst: Array = _d22_row.get("wave_start_t", [])
		var v1 := float(_d22_row.get("fall_speed_first", 169.0))
		var v2 := float(_d22_row.get("fall_speed_steady", 210.0))
		_d22_wave_land = []
		for t in wst:
			var D := 484.0
			var t_half := (D * 0.5) / v1 if v1 > 0.0 else 0.0
			var T := t_half + (D * 0.5) / v2 if v2 > 0.0 else 0.0
			_d22_wave_land.append(float(t) + T)
		_d22_wave_rise = (_d22_bar_data.get("rise_t", []) as Array).duplicate()


func _d22_find_platform(kind: String, r: Rect2) -> TTPlatform:
	for p in platforms:
		if p is TTPlatform:
			var n := p as TTPlatform
			if n.kind == kind and n.rect == r:
				return n
	return null


func _d22_build_spawns() -> void:
	if _d22_level_id == "L106":
		var wst: Array = _d22_row.get("wave_start_t", [])
		var cxs: Array = _d22_row.get("cx", [])
		for t in wst:
			_d22_spawns.append({"t": float(t), "cxs": (cxs as Array).duplicate(), "drift_cxs": []})
	elif _d22_level_id == "L107":
		for w in (_d22_row.get("waves", []) as Array):
			if typeof(w) == TYPE_DICTIONARY:
				_d22_spawns.append({"t": float((w as Dictionary).get("t", 0.0)), "cxs": ((w as Dictionary).get("cx", []) as Array).duplicate(), "drift_cxs": []})
		_d22_build_l107_land()
	elif _d22_level_id == "L108":
		var wst2: Array = _d22_row.get("wave_start_t", [])
		var spw: Array = _d22_row.get("spawn_cx_per_wave", [])
		var dp: Dictionary = _d22_row.get("drift_pair", {})
		var dwaves: Array = dp.get("waves", [])
		var dcxs: Array = dp.get("spawn_cx", [])
		for k in range(wst2.size()):
			var dc: Array = []
			# Fix round 1 (G13/F3, 09 Dec 2026): dwaves holds
			# FLOATS (JSON-loaded [2, 3, 6, 7]) but k + 1 is an
			# INT -- Godot 4 Array.has() never matches int against
			# float, so drift_cxs was [] for all 8 waves and the
			# drift pair fell straight. Compare as float.
			if dwaves.has(float(k + 1)):
				dc = (dcxs as Array).duplicate()
			_d22_spawns.append({"t": float(wst2[k]), "cxs": (spw[k] as Array).duplicate(), "drift_cxs": dc})
	elif _d22_level_id == "L109":
		var lower_t: Array = _d22_row.get("lower_start_t", [])
		var lower_cx: Array = _d22_row.get("lower_cx", [])
		var upper_t: Array = _d22_row.get("upper_start_t", [])
		var upb: Dictionary = _d22_row.get("upper_pattern_by_wave", {})
		var pat_x: Array = _d22_row.get("upper_cx_pattern_x", [])
		var pat_y: Array = _d22_row.get("upper_cx_pattern_y", [])
		for t in lower_t:
			_d22_spawns.append({"t": float(t), "cxs": (lower_cx as Array).duplicate(), "drift_cxs": []})
		for t in upper_t:
			var key := "%.1f" % float(t)
			var pat := str(upb.get(key, "X"))
			var cxs2: Array = (pat_y as Array).duplicate() if pat == "Y" else (pat_x as Array).duplicate()
			_d22_spawns.append({"t": float(t), "cxs": cxs2, "drift_cxs": []})
		# Cascade: the last upper pattern, right-to-left.
		var last_pat := "Y"
		var last_t := -1.0
		for t in upper_t:
			if float(t) > last_t:
				last_t = float(t)
				last_pat = str(upb.get("%.1f" % float(t), "X"))
		_d22_cascade_cxs = (pat_y as Array).duplicate() if last_pat == "Y" else (pat_x as Array).duplicate()
		_d22_cascade_cxs.reverse()
		_d22_cascade_t0 = float(_d22_row.get("finale_cascade_t", 45.5))
		_d22_cascade_idx = 0
	_d22_spawns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))


func _d22_build_l107_land() -> void:
	# The product landing tops (from the product rects: top_y +
	# h) and the no-product cx set (read from the level dict in
	# set_d22_extras into _d22_no_product_cxs).
	var prod_top := {}
	for pd in _d22_products:
		var pn := pd as TTPlatform
		var pcx := pn.rect.get_center().x
		prod_top[str(pcx)] = {"end": pn.rect.end.y, "top_y": pn.rect.position.y}
	for w in (_d22_row.get("waves", []) as Array):
		if typeof(w) != TYPE_DICTIONARY:
			continue
		for cx in ((w as Dictionary).get("cx", []) as Array):
			var key := str(float(cx))
			if _d22_land.has(key):
				continue
			if prod_top.has(key):
				var pt: Dictionary = prod_top[key]
				_d22_land[key] = {"top": float(pt["end"]), "top_y": float(pt["top_y"]), "action": "product"}
			elif _d22_no_product_cxs.has(float(cx)):
				_d22_land[key] = {"top": _d22_solid_top(float(cx)), "action": "vanish"}
			else:
				_d22_land[key] = {"top": _d22_solid_top(float(cx)), "action": "block"}


func _d22_solid_top(cx: float) -> float:
	var best := 720.0
	for r in _d22_solids:
		var rr: Rect2 = r
		if cx >= rr.position.x and cx <= rr.end.x and rr.position.y < best:
			best = rr.position.y
	return best

# Door 22 D22 (09 Dec 2026, DESIGN-SPEC rev. 4) -- runtime step /
# kill / reset, part 2 (spliced after runtime_d22_funcs.gd.txt).
#
# D22-RUNTIME-1 (L110 event trigger, MODEL, revised fix round 1 /
# DESIGN-SPEC rev. 4.1): the shipped event `t` values are
# level-clock reference instants, NOT spawn times -- the runtime
# spawns on hero progress (spec section 2.5 / 4.6: bomb k spawns
# ~0-2.5 s after the hero arrives on Bar k+1). Implemented as:
# arrival on Bar 2/3/4/5 queues the next unconsumed event to
# spawn 1.0 s later; events are consumed in order 1-13 ACROSS
# attempts (_d22_event_idx is never reset); attempt quota is 4
# events on attempts 1-2 and 5 on attempt 3 (the official 4/4/5
# split); on Bar 5 a further event queues once >= 5.0 s have passed
# since the last spawn (this is how attempt 3's 5th event, 235.5,
# spawns while the hero waits on Bar 5). The slide fires 1.8 s
# after the attempt's last AVAILABLE bomb spawns (rev. 4.2 / SK2-1:
# the quota is capped by the events remaining at attempt start, so
# attempt 4 slides after its 4th event; an attempt with no events
# left slides 1.8 s after the attempt starts). EXCEPTION (rev.
# 4.1, F4): attempt 3's FIRST event (event 9) fires ~1.5 s after
# the respawn, while the hero is still on Bar 1 -- the official
# death 3 (contact 205.5, hero (830,144)) is otherwise
# unreproducible, because under the pure hero-progress law Bar 1
# is indefinitely safe in attempt 3. Attempts 1-2 keep the
# hero-progress trigger; attempt 4+ (no official reference) falls
# back to Bar-2 arrival for event 9 if it is still unconsumed.
#
# D22-RUNTIME-2 (L106 bar halves, MODEL, revised fix round 1):
# split halves are 46x18 rects centred on split_half_centres
# [254, 446] at y352 (half of the 92 px bar each). Fix round 1
# (F2): the halves are LIVE hit rects, not draw-only -- wave-2
# bombs hitting a half become the 94x92 explosion squares, as in
# the official. The split latch RESETS on retry (F1): the official
# split at 14.4 fires in attempt 2 after the 8.7 death, so a retry
# restores the whole bar (the old "latch survives death" MODEL is
# withdrawn).
#
# D22-RUNTIME-3 (L106 bar sink, MODEL): the bar sinks 1.5 s after
# its wave's bombs land, over 0.6 s (the rise duration), back to
# y428, then hides. Unmeasured in the spec; the sink is needed so
# the bar does not block the win run visually.
#
# D22-RUNTIME-4 (L110 ceiling shrink, MODEL): the ceiling bar
# shrinks symmetrically toward the frame centre (both ends),
# matching the bars' both-ends crumble, over [4.0, 7.0] on the
# attempt clock. The spec measures only the timer, not the shrink
# direction.
#
# D22-RUNTIME-5 (L109 landing transient, MEASURED, fix round 1
# cycle 3 / DESIGN-SPEC rev. 4.2, D22-DATA-39/40): on landing, a row
# bomb's block is transiently 96 wide x 80 tall for 0.15 s, then
# settles to the shipped 64x48 for the rest of the 0.4 s lifetime.
# The transient merges adjacent blocks (96 px spacing) into a
# near-continuous band with no gaps -- it is the mechanism of the
# official L109 deaths 1-2, where the hero standing in the 32 px gap
# between settled blocks is engulfed at the landing instant (the fixed
# 64x48 blocks left him alive in the gap). The transient uses the SAME
# kill test as a settled block (side-lethal, top-safe); only its rect
# differs, and only for its first 0.15 s. Scope: L106/L108/L109 only --
# L107 has no blocks in the official, so its runtime "block" fallback
# for non-product cx keeps the settled size with NO transient. The
# transient is part of the block's (UNSCALED) per-bomb clock, so
# nightmare mirrors it automatically with the block cx.
const D22_TRANSIENT_W := 96.0
const D22_TRANSIENT_H := 80.0
const D22_TRANSIENT_T := 0.15
# D22-RUNTIME-7 (L110 bar notch, recheck fix round 1 / DESIGN-SPEC
# rev. 4.4, D22-DATA-57; opening SHAPE re-measured recheck pass 2 /
# rev. 4.5): bars rest FULL-WIDTH; the drop notch opens in a SINGLE
# PHYSICS FRAME once the hero arrives on the bar. The 2.0 s ramp
# shipped in rev. 4.4 was a MODEL adopted when the opening rate was
# unmeasured; the Skeptic measured the official opening as instant
# (B1 full at t=142.633, post-notch at t=142.667 — one frame,
# <=0.033 s), so the MODEL ramp was wrong and is replaced by a
# one-frame lerp (1.0/60.0 s): on the arming frame fN=0 (full), the
# next physics frame fN=1.0 (post-notch). A hero standing in the gap
# span therefore loses all support in one frame and falls — the
# 2.0 s ramp's centre drift (640->663, 11.5 px/s) that carried a
# stationary hero to safety (recheck pass 2 LOW-1) is gone. The lerp
# machinery, leave_rect capture, and retry re-arm are unchanged:
# a mid-notch leave can no longer occur (the notch is done before
# the hero can leave), so leave_rect == rest and the leave-crumble
# runs exactly as before.
const D22_NOTCH_DURATION := 1.0 / 60.0


func _d22_step(delta: float) -> void:
	if _d22_level_id == "":
		return
	if dead or level_completed:
		return
	# Wave spawns (absolute level clock, L106-L109).
	while _d22_spawn_idx < _d22_spawns.size() and float((_d22_spawns[_d22_spawn_idx] as Dictionary).get("t", 0.0)) <= _d22_level_t:
		var sp: Dictionary = _d22_spawns[_d22_spawn_idx]
		for cx in (sp.get("cxs", []) as Array):
			var drift_land := -1.0
			if (sp.get("drift_cxs", []) as Array).has(float(cx)):
				var dp0: Dictionary = _d22_row.get("drift_pair", {})
				var dsc: Array = dp0.get("spawn_cx", [])
				var dlc: Array = dp0.get("land_cx", [])
				var di := dsc.find(float(cx))
				if di >= 0 and di < dlc.size():
					drift_land = float(dlc[di])
			_d22_spawn_row_bomb(float(cx), drift_land)
		_d22_spawn_idx += 1
	# L109 cascade (absolute level clock, right-to-left).
	if _d22_cascade_t0 >= 0.0 and _d22_cascade_idx < _d22_cascade_cxs.size():
		var ct := _d22_cascade_t0 + float(_d22_cascade_idx) * 0.18
		if _d22_level_t >= ct:
			_d22_spawn_row_bomb(float(_d22_cascade_cxs[_d22_cascade_idx]), -1.0)
			_d22_cascade_idx += 1
	_d22_bar_step()
	_d22_roller_step()
	if _d22_level_id == "L110":
		_d22_l110_step(delta)
	_d22_update_bombs(delta)
	_d22_kill_step()
	if dead:
		return
	_d22_publish()


func _d22_landing_top(cx: float) -> float:
	match _d22_level_id:
		"L106":
			return 484.0
		"L108":
			return 436.0
		"L109":
			return 532.0
		"L107":
			var e: Dictionary = _d22_land.get(str(cx), {})
			if e.is_empty():
				return 720.0
			return float(e.get("top", 720.0))
	return 720.0


func _d22_spawn_row_bomb(cx: float, drift_land_cx: float) -> void:
	var v1 := float(_d22_row.get("fall_speed_first", 150.0))
	var v2 := float(_d22_row.get("fall_speed_steady", 180.0))
	var land_top := _d22_landing_top(cx)
	var landing_cy := land_top - 22.0
	if _d22_level_id == "L107":
		var e: Dictionary = _d22_land.get(str(cx), {})
		if str(e.get("action", "")) == "product":
			landing_cy = float(e.get("top_y", land_top)) + 22.0
	var D := landing_cy + 22.0
	var t_half := (D * 0.5) / v1 if v1 > 0.0 else 0.0
	var T := t_half + (D * 0.5) / v2 if v2 > 0.0 else 0.0
	var b := {
		"mode": "row", "cx": float(cx), "cy": -22.0,
		"spawn_t": _d22_level_t, "v1": v1, "v2": v2,
		"D": D, "t_half": t_half, "T": T,
		"landing_cy": landing_cy, "drift_land_cx": drift_land_cx,
		"drifted": false, "onset_cy": 163.0, "vx": 0.0, "vy": 175.0,
	}
	if drift_land_cx >= 0.0:
		var dp: Dictionary = _d22_row.get("drift_pair", {})
		b["mode"] = "drift"
		b["onset_cy"] = float(dp.get("drift_onset_cy", 163.0))
		b["vx"] = float(dp.get("vx", 230.0))
		b["vy"] = float(dp.get("vy", 175.0))
	_d22_bombs.append(b)


func _d22_spawn_single(ev: Dictionary) -> void:
	_d22_bombs.append({
		"mode": "single", "cx": float(ev.get("cx", 0.0)), "cy": 10.0,
		"spawn_cx": float(ev.get("cx", 0.0)),
		"spawn_attempt_t": _d22_attempt_t,
		"vx": float(ev.get("vx_runtime", ev.get("vx", 0.0))),
		"vy": float(ev.get("vy", 100.0)),
		"lifetime": float(ev.get("lifetime", 1.0)),
	})


func _d22_bar_step() -> void:
	if _d22_level_id != "L106" or _d22_bar == null or not is_instance_valid(_d22_bar):
		return
	# Edge-crossing tracker (fix round 1, F1): updated EVERY
	# frame, bar up or not -- otherwise a crossing made while the
	# bar is hidden would fire stale on the first shown frame.
	var hx := -1.0
	if player != null and is_instance_valid(player):
		hx = player.global_position.x
	var crossed := hx >= 0.0 and _d22_prev_hero_x >= 0.0 and _d22_prev_hero_x < 350.0 and hx >= 350.0
	if hx >= 0.0:
		_d22_prev_hero_x = hx
	if _d22_bar_split:
		_d22_bar.visible = false
		d22_bar_rect = Rect2()
		return
	var t := _d22_level_t
	var shown := false
	var y := 428.0
	for i in range(_d22_wave_rise.size()):
		var rt := float(_d22_wave_rise[i])
		var land := float(_d22_wave_land[i]) if i < _d22_wave_land.size() else rt + 3.0
		if t >= rt and t < rt + 0.6:
			y = lerpf(428.0, 352.0, (t - rt) / 0.6)
			shown = true
			break
		elif t >= rt + 0.6 and t < land + 1.5:
			y = 352.0
			shown = true
			break
		elif t >= land + 1.5 and t < land + 2.1:
			y = lerpf(352.0, 428.0, (t - (land + 1.5)) / 0.6)
			shown = true
			break
	if not shown:
		_d22_bar.visible = false
		d22_bar_rect = Rect2()
		return
	_d22_bar.visible = true
	_d22_bar.set_live_rect(Rect2(304.0, y, 92.0, 18.0))
	d22_bar_rect = Rect2(304.0, y, 92.0, 18.0)
	# Split latch (fix round 1, F1): EDGE-CROSSING, not a level
	# test. The old `hero.x >= 350` fired the first frame the bar
	# was up whenever the hero stood right of centre (the official
	# win route runs right to x752 at once, so the bar split in
	# wave 1 and never returned). The split fires only when the
	# hero's centre crosses x=350 left-to-right UNDER the bar
	# while it is up (split_trigger "hero_under_centre"), and
	# only from wave 2 on (spec §2.1: wave 1 has NO split; the
	# official split is at t=14.4 video / 11.4 level, in wave 2).
	if crossed:
		var w2_rise := 1e9
		if _d22_wave_rise.size() >= 2:
			w2_rise = float(_d22_wave_rise[1])
		if t >= w2_rise:
			_d22_bar_split = true
			_d22_bar.visible = false
			d22_bar_rect = Rect2()
			# Fix round 1 (F2): the halves are live hit rects
			# (46x18 at y352, centred on split_half_centres), so
			# wave-2 bombs can still hit the bar after the split.
			var shc: Array = _d22_bar_data.get("split_half_centres", [254, 446])
			_d22_bar_half_rects = []
			for hc in shc:
				_d22_bar_half_rects.append(Rect2(float(hc) - 23.0, 352.0, 46.0, 18.0))


func _d22_roller_step() -> void:
	if _d22_level_id != "L108" or _d22_roller.is_empty():
		d22_roller_cx = -1.0
		return
	var start_t := float(_d22_roller.get("start_t", 22.6))
	var roll_t := float(_d22_roller.get("roll_start_t", 23.0))
	var end_t := float(_d22_roller.get("end_t", 26.0))
	var speed := float(_d22_roller.get("speed", 300.0))
	var dirn := -1.0 if str(_d22_roller.get("direction", "left")) == "left" else 1.0
	var roll_cx := float(_d22_roller.get("roll_start_cx", 1060.0))
	var end_cx := float(_d22_roller.get("end_cx", 164.0))
	if _d22_level_t < start_t:
		_d22_roller_state = 0
		_d22_roller_cx = 0.0
		d22_roller_cx = -1.0
	elif _d22_level_t < roll_t:
		_d22_roller_state = 1
		_d22_roller_cx = float(_d22_roller.get("start_cx", 1168.0))
		_d22_roller_rot = 0.0
		d22_roller_cx = _d22_roller_cx
	elif _d22_level_t < end_t:
		_d22_roller_state = 2
		var cx := roll_cx + dirn * speed * (_d22_level_t - roll_t)
		if dirn < 0.0:
			cx = maxf(cx, end_cx)
		else:
			cx = minf(cx, end_cx)
		_d22_roller_cx = cx
		_d22_roller_rot = (cx - roll_cx) / 16.0
		d22_roller_cx = cx
	else:
		_d22_roller_state = 3
		_d22_roller_cx = 0.0
		d22_roller_cx = -1.0


func _d22_l110_step(delta: float) -> void:
	# Ceiling bar: attempt-clock timer [4.0, 7.0], shrinks
	# symmetrically toward the frame centre (D22-RUNTIME-4).
	if _d22_ceiling != null and is_instance_valid(_d22_ceiling):
		var cd: Dictionary = _d22_ceiling_data
		var t0 := float(cd.get("timer_start", 4.0))
		var gone := float(cd.get("gone_at", 7.0))
		if _d22_attempt_t < t0:
			_d22_ceiling.visible = true
			_d22_ceiling.set_live_rect(_d22_ceiling_rest)
			d22_ceiling_rect = _d22_ceiling_rest
		elif _d22_attempt_t < gone:
			var f := clampf((_d22_attempt_t - t0) / maxf(gone - t0, 0.01), 0.0, 1.0)
			var w := _d22_ceiling_rest.size.x * (1.0 - f)
			var r := Rect2(_d22_ceiling_rest.get_center().x - w * 0.5, _d22_ceiling_rest.position.y, w, _d22_ceiling_rest.size.y)
			_d22_ceiling.visible = true
			_d22_ceiling.set_live_rect(r)
			d22_ceiling_rect = r
		else:
			_d22_ceiling.visible = false
			d22_ceiling_rect = Rect2()
	# Current-bar tracking + departure (crumble trigger).
	var feet := player.feet_pos()
	var cx := player.global_position.x
	var cur := 0
	if player.is_on_floor():
		for be in _d22_bars:
			var bd: Dictionary = be
			if int(bd.get("state", 0)) == 3:
				continue
			var bn := bd["node"] as TTPlatform
			if bn == null or not is_instance_valid(bn) or not bn.visible:
				continue
			var lr := bn.live_rect()
			if absf(feet.y - lr.position.y) <= 8.0 and cx >= lr.position.x - 7.0 and cx <= lr.end.x + 7.0:
				cur = int(bd.get("bar", 0))
				break
	if cur != _d22_current_bar:
		if _d22_current_bar >= 1 and _d22_current_bar <= 4:
			for be2 in _d22_bars:
				var bd2: Dictionary = be2
				if int(bd2.get("bar", 0)) == _d22_current_bar and int(bd2.get("state", 0)) == 0:
					bd2["leave_t"] = _d22_attempt_t
					bd2["state"] = 1
					# Recheck fix round 1 (A2): capture the live rect
					# at leave — post-notch since rev. 4.5 (the notch
					# opens in one frame), full-width only if the
					# hero leaves within the arming frame itself —
					# so the crumble below lerps from it with no
					# one-frame pop.
					var bn2 := bd2["node"] as TTPlatform
					if bn2 != null and is_instance_valid(bn2):
						bd2["leave_rect"] = bn2.live_rect()
					else:
						bd2["leave_rect"] = bd2["rest"]
		_d22_current_bar = cur
		# Recheck fix round 1 (A2, D22-RUNTIME-7): arriving on a bar
		# arms its notch — the drop gap opens full -> post-notch in
		# one physics frame (rev. 4.5) from this attempt time. Bar 1
		# arms at spawn (first current-bar transition, 0 -> 1).
		if cur >= 1 and cur <= 4:
			for be2b in _d22_bars:
				var bd2b: Dictionary = be2b
				if int(bd2b.get("bar", 0)) == cur and int(bd2b.get("state", 0)) == 0 and float(bd2b.get("notch_t", -1.0)) < 0.0:
					bd2b["notch_t"] = _d22_attempt_t
		# Arrival on Bars 2-5 queues the next event (+1.0 s);
		# Bar 1 arrival triggers nothing (D22-RUNTIME-1).
		if cur >= 2 and cur <= 5 and not _d22_event_pending:
			var quota := 4 if _d22_attempt_no < 3 else 5
			if _d22_attempt_events < quota and _d22_event_idx < 13:
				_d22_event_pending = true
				_d22_event_at = _d22_attempt_t + 1.0
	# Bar-5 wait: a further event queues >= 5.0 s after the last
	# spawn (attempt 3's 5th event, D22-RUNTIME-1).
	if _d22_current_bar == 5 and not _d22_event_pending and _d22_last_bomb_t >= 0.0:
		var quota2 := 4 if _d22_attempt_no < 3 else 5
		if _d22_attempt_events < quota2 and _d22_event_idx < 13 and _d22_attempt_t - _d22_last_bomb_t >= 5.0:
			_d22_event_pending = true
			_d22_event_at = _d22_attempt_t + 1.0
	# Fire the pending event.
	if _d22_event_pending and _d22_attempt_t >= _d22_event_at:
		_d22_event_pending = false
		if _d22_event_idx < 13:
			var evs: Array = _d22_single.get("events", [])
			if _d22_event_idx < evs.size():
				_d22_spawn_single(evs[_d22_event_idx] as Dictionary)
				_d22_event_idx += 1
				_d22_attempt_events += 1
				_d22_last_bomb_t = _d22_attempt_t
	# Notch step (recheck fix round 1, A2, D22-RUNTIME-7; opening made
	# single-frame in recheck fix round 2, rev. 4.5 — see the const):
	# while a bar is at rest (state 0) and its notch is armed, lerp
	# the live rect full-width -> post-notch rect over
	# D22_NOTCH_DURATION (one physics frame). The hero standing in
	# the gap span loses all support in that frame and falls; the
	# leave-crumble below then continues from the live rect at leave.
	for beN in _d22_bars:
		var bdN: Dictionary = beN
		var bnN := bdN["node"] as TTPlatform
		var kN := int(bdN.get("bar", 0))
		if kN < 1 or kN > 4 or bnN == null or not is_instance_valid(bnN):
			continue
		if int(bdN.get("state", 0)) != 0 or float(bdN.get("notch_t", -1.0)) < 0.0 or bool(bdN.get("notch_done", false)):
			continue
		var fN := clampf((_d22_attempt_t - float(bdN.get("notch_t", 0.0))) / D22_NOTCH_DURATION, 0.0, 1.0)
		var fullN: Rect2 = bdN["full"]
		var restN: Rect2 = bdN["rest"]
		bnN.set_live_rect(Rect2(lerpf(fullN.position.x, restN.position.x, fN), restN.position.y, lerpf(fullN.size.x, restN.size.x, fN), restN.size.y))
		if fN >= 1.0:
			bdN["notch_done"] = true
	# Crumble step (Bars 1-4; Bar 5 never crumbles).
	for be3 in _d22_bars:
		var bd3: Dictionary = be3
		var bn3 := bd3["node"] as TTPlatform
		var k := int(bd3.get("bar", 0))
		if k < 1 or k > 4 or bn3 == null or not is_instance_valid(bn3):
			continue
		var st := int(bd3.get("state", 0))
		if st == 0 or float(bd3.get("leave_t", -1.0)) < 0.0:
			continue
		var leave := float(bd3.get("leave_t", 0.0))
		var shrink: Array = bd3.get("shrink_duration", [])
		var linger: Array = bd3.get("remnant_linger", [])
		var sd := float(shrink[k - 1]) if shrink.size() >= k else 2.4
		var lg := float(linger[k - 1]) if linger.size() >= k else 3.0
		var el := _d22_attempt_t - leave
		var rest: Rect2 = bd3["rest"]
		# Recheck fix round 1 (A2): lerp from the live rect at leave
		# (post-notch since rev. 4.5 — the notch opens in one frame)
		# to the remnant at the post-notch centre — same durations
		# and end state as the old rest-anchored lerp, no one-frame
		# width/centre pop at leave. Notch-complete leaves have
		# leave_rect == rest, so those runs are byte-identical.
		var lv: Rect2 = bd3.get("leave_rect", rest)
		if el < sd:
			var f3 := el / maxf(sd, 0.01)
			var w2 := lerpf(lv.size.x, float(bd3.get("remnant_px", 140.0)), f3)
			var cx3 := lerpf(lv.get_center().x, rest.get_center().x, f3)
			bn3.set_live_rect(Rect2(cx3 - w2 * 0.5, rest.position.y, w2, rest.size.y))
			bd3["state"] = 1
		elif el < sd + lg:
			var w3 := float(bd3.get("remnant_px", 140.0))
			bn3.set_live_rect(Rect2(rest.get_center().x - w3 * 0.5, rest.position.y, w3, rest.size.y))
			bd3["state"] = 2
		else:
			bn3.visible = false
			bn3.set_collision_disabled(true)
			bd3["state"] = 3
	# Slide: 1.8 s after the attempt's last AVAILABLE bomb (spec §2.5 /
	# DATA-33 trigger law, restated rev. 4.2 / D22-DATA-42 for SK2-1).
	# The attempt's LAST bomb is its quota-th event (4 on attempts 1-2,
	# 5 on attempt 3+) -- EXCEPT when fewer events remain than the quota.
	# In attempt 4 only events 10-13 are left (death 3 consumed event 9),
	# so _d22_attempt_events maxes at 4 < quota 5 and the quota test alone
	# can NEVER fire: the official 3-death win route dead-ends on Bar 5
	# forever (Skeptic SK2-1). The effective quota is the smaller of the
	# nominal quota and the events remaining at attempt start, so the slide
	# fires 1.8 s after the attempt's last AVAILABLE bomb (attempt 4:
	# min(5,4) = 4 -> slide at last_bomb + 1.8 ~= 6.45, matching the
	# official 237.3 = 235.5 + 1.8 law). If NO events remain (all 13
	# consumed -- e.g. a death in attempt 4 itself), the slide fires 1.8 s
	# after the attempt starts (respawn): the attempt's last bomb spawned
	# in a previous attempt, so the 1.8 s has elapsed; the respawn + 1.8 s
	# delay mirrors the event-9 respawn + 1.5 s pattern and avoids an
	# instant slide on respawn. Attempts 1-3 are unchanged (their
	# remaining events always meet the quota).
	var quota3 := 4 if _d22_attempt_no < 3 else 5
	var remaining3 := 13 - _d22_event_idx_at_attempt_start
	var eff_quota := mini(quota3, maxi(remaining3, 0))
	var slide_ready := false
	if eff_quota > 0:
		slide_ready = _d22_attempt_events >= eff_quota and _d22_last_bomb_t >= 0.0 and _d22_attempt_t >= _d22_last_bomb_t + 1.8
	else:
		slide_ready = _d22_attempt_t >= 1.8
	if _d22_slide_state == 0 and slide_ready:
		_d22_slide_state = 1
		_d22_slide_animating = true
		_d22_slide_anim_t = 0.0
		_d22_slide_from_cx = float(_d22_slide.get("rest_centre_x", 254.0))
		_d22_slide_to_cx = float(_d22_slide.get("slid_centre_x", 158.0))
	if _d22_slide_state == 1 and _d22_slide_animating:
		_d22_slide_anim_t += delta
		var dur := float(_d22_slide.get("slide_duration", 0.6))
		var f := clampf(_d22_slide_anim_t / maxf(dur, 0.01), 0.0, 1.0)
		var ncx := lerpf(_d22_slide_from_cx, _d22_slide_to_cx, f)
		if door != null:
			door.set_live_centre(Vector2(ncx, float(_d22_slide.get("base_y", 532.0))))
		door_cx = ncx
		_door_cx = ncx
		d22_slide_cx = ncx
		if f >= 1.0:
			_d22_slide_state = 2
			_d22_slide_animating = false
			door_win_allowed = true
			d22_slide_slid = true
	# Win test (E21): the slid FRAME rect, not door_rect() --
	# the hero stops at the wall face x178 and can never overlap
	# the 36x54 door rect [140, 176]. Gated on slid (E20).
	if _d22_slide_state == 2 and _d22_frame_slid.size.x > 0.0:
		if player.player_rect().intersects(_d22_frame_slid) and player.scale_is_normal():
			level_completed = true


func _d22_update_bombs(delta: float) -> void:
	var i := _d22_bombs.size() - 1
	while i >= 0:
		var b: Dictionary = _d22_bombs[i]
		var mode := str(b.get("mode", "row"))
		var landed := false
		var exploded := false
		if mode == "row":
			var e := _d22_level_t - float(b.get("spawn_t", 0.0))
			var th := float(b.get("t_half", 0.0))
			var T := float(b.get("T", 0.0))
			var D := float(b.get("D", 0.0))
			if e < th:
				b["cy"] = -22.0 + float(b.get("v1", 0.0)) * e
			elif e < T:
				b["cy"] = -22.0 + D * 0.5 + float(b.get("v2", 0.0)) * (e - th)
			else:
				b["cy"] = float(b.get("landing_cy", 0.0))
				landed = true
			# L106 bar hit: the bomb explodes instead of landing.
			# Fix round 1 (F2): after the split the whole-bar
			# rect is empty, so the hit test runs against the
			# live half rects -- otherwise wave-2 squares could
			# never form (the old test required d22_bar_rect
			# non-empty while the split emptied it).
			if not landed and _d22_level_id == "L106":
				var hit_rects: Array = []
				if d22_bar_rect.size.x > 0.0:
					hit_rects.append(d22_bar_rect)
				else:
					hit_rects.append_array(_d22_bar_half_rects)
				var bcx := float(b.get("cx", 0.0))
				var bcy := float(b.get("cy", 0.0))
				for br in hit_rects:
					var brr: Rect2 = br
					if bcx >= brr.position.x and bcx <= brr.end.x and bcy + 22.0 >= brr.position.y and bcy - 22.0 <= brr.end.y:
						var es: Array = (_d22_bar_data.get("explosion_size", [94, 92]) as Array)
						var ew := float(es[0]) if es.size() > 0 else 94.0
						var eh := float(es[1]) if es.size() > 1 else 92.0
						_d22_squares.append({"rect": Rect2(bcx - ew * 0.5, bcy - eh * 0.5, ew, eh), "until": _d22_level_t + float(_d22_bar_data.get("explosion_duration", 0.3))})
						exploded = true
						break
		elif mode == "drift":
			var cy2 := float(b.get("cy", -22.0))
			var cx2 := float(b.get("cx", 0.0))
			var land_cx := float(b.get("drift_land_cx", -1.0))
			var vx2 := float(b.get("vx", 230.0))
			var vy2 := float(b.get("vy", 175.0))
			if not bool(b.get("drifted", false)) and cy2 >= float(b.get("onset_cy", 163.0)):
				cx2 += vx2 * delta
				cy2 += vy2 * delta
				if (vx2 > 0.0 and cx2 >= land_cx) or (vx2 < 0.0 and cx2 <= land_cx):
					cx2 = land_cx
					b["drifted"] = true
			else:
				cy2 += vy2 * delta
			b["cx"] = cx2
			b["cy"] = cy2
			if cy2 >= float(b.get("landing_cy", 0.0)):
				b["cy"] = float(b.get("landing_cy", 0.0))
				landed = true
		elif mode == "single":
			var age := _d22_attempt_t - float(b.get("spawn_attempt_t", 0.0))
			var ncx := float(b.get("spawn_cx", 0.0)) + float(b.get("vx", 0.0)) * age
			var ncy := 10.0 + float(b.get("vy", 100.0)) * age
			b["cx"] = ncx
			b["cy"] = ncy
			if age >= float(b.get("lifetime", 1.0)):
				var fw := float(_d22_single.get("flash_max_w", 78.0))
				_d22_flashes.append({"pos": Vector2(ncx, ncy), "w": fw, "until": _d22_attempt_t + float(_d22_single.get("flash_duration", 0.3))})
				_d22_bombs.remove_at(i)
				i -= 1
				continue
		if exploded:
			_d22_bombs.remove_at(i)
		elif landed:
			_d22_land_bomb(b)
			_d22_bombs.remove_at(i)
		i -= 1
	# Expire landed blocks / squares / flashes.
	var j := _d22_blocks.size() - 1
	while j >= 0:
		# D22-RUNTIME-5 (rev. 4.2, V1): settle the landing transient --
		# 0.15 s after landing the block shrinks from the 96x80 transient
		# rect to its settled 64x48 rect (dict rect + node live rect
		# together: the kill test, the collision shape and the published
		# rect all read the same rect). L107 blocks have settle_at < 0
		# and are born settled.
		var bj: Dictionary = _d22_blocks[j]
		if not bool(bj.get("settled", true)) and _d22_level_t >= float(bj.get("settle_at", -1.0)):
			var srect: Rect2 = bj.get("settled_rect", Rect2())
			bj["rect"] = srect
			bj["settled"] = true
			var sn := bj.get("node", null) as TTPlatform
			if sn != null and is_instance_valid(sn):
				sn.set_live_rect(srect)
		if _d22_level_t > float((_d22_blocks[j] as Dictionary).get("until", 0.0)):
			var bn := (_d22_blocks[j] as Dictionary).get("node", null) as TTPlatform
			if bn != null and is_instance_valid(bn):
				bn.visible = false
				bn.set_collision_disabled(true)
			_d22_blocks.remove_at(j)
		j -= 1
	var k := _d22_squares.size() - 1
	while k >= 0:
		if _d22_level_t > float((_d22_squares[k] as Dictionary).get("until", 0.0)):
			_d22_squares.remove_at(k)
		k -= 1
	var m := _d22_flashes.size() - 1
	while m >= 0:
		if _d22_attempt_t > float((_d22_flashes[m] as Dictionary).get("until", 0.0)):
			_d22_flashes.remove_at(m)
		m -= 1


func _d22_land_bomb(b: Dictionary) -> void:
	var cx := float(b.get("cx", 0.0))
	if _d22_level_id == "L107":
		var e: Dictionary = _d22_land.get(str(cx), {})
		var action := str(e.get("action", "block"))
		if action == "product":
			for pi in range(_d22_products.size()):
				var pn := _d22_products[pi] as TTPlatform
				if pn != null and is_instance_valid(pn) and absf(pn.rect.get_center().x - cx) < 1.0:
					pn.visible = true
					pn.set_collision_disabled(false)
					_d22_product_landed[pi] = true
					break
			return
		elif action == "vanish":
			return
		_d22_place_block(cx, float(e.get("top", 720.0)))
		return
	_d22_place_block(cx, _d22_landing_top(cx))


func _d22_place_block(cx: float, top: float) -> void:
	var rect := Rect2(cx - 32.0, top - 48.0, 64.0, 48.0)
	# D22-RUNTIME-5 (rev. 4.2, V1): the landing transient -- on
	# L106/L108/L109 the block starts 96x80 for 0.15 s (merging with
	# its neighbours into the official landing band), then settles to
	# the 64x48 rect above. L107 keeps the settled size (no transient).
	var live_rect := rect
	var settle_at := -1.0
	if _d22_level_id != "L107":
		live_rect = Rect2(cx - D22_TRANSIENT_W * 0.5, top - D22_TRANSIENT_H, D22_TRANSIENT_W, D22_TRANSIENT_H)
		settle_at = _d22_level_t + D22_TRANSIENT_T
	for bn in _d22_block_pool:
		var node := bn as TTPlatform
		if node != null and is_instance_valid(node) and not node.visible:
			node.set_live_rect(live_rect)
			node.visible = true
			node.set_collision_disabled(false)
			_d22_blocks.append({"rect": live_rect, "until": _d22_level_t + float(_d22_block.get("lifetime", 0.4)), "node": node, "settled_rect": rect, "settle_at": settle_at, "settled": settle_at < 0.0})
			return
	# Pool exhausted (should not happen: max 11 concurrent) --
	# reuse the oldest block.
	if not _d22_blocks.is_empty():
		var old: Dictionary = _d22_blocks[0]
		var onode := old.get("node", null) as TTPlatform
		if onode != null and is_instance_valid(onode):
			onode.set_live_rect(live_rect)
		old["rect"] = live_rect
		old["until"] = _d22_level_t + float(_d22_block.get("lifetime", 0.4))
		old["settled_rect"] = rect
		old["settle_at"] = settle_at
		old["settled"] = settle_at < 0.0


func _d22_kill_step() -> void:
	if dead or level_completed:
		return
	# D22-RUNTIME-6 (fix round 1 cycle 3, rev. 4.3): post-retry
	# respawn grace -- no D22 kill test fires while the level clock
	# is inside the grace window armed by _retry (see the
	# _d22_grace_until declaration for the measurement + bounds).
	if _d22_level_t < _d22_grace_until:
		return
	var prect := player.player_rect()
	var feet_y := player.feet_pos().y
	# Falling bombs / the roller / explosion squares: any overlap.
	for b in _d22_bombs:
		var bd: Dictionary = b
		var br := Rect2(float(bd.get("cx", 0.0)) - 16.0, float(bd.get("cy", 0.0)) - 22.0, 32.0, 44.0)
		if prect.intersects(br):
			_die()
			return
	if _d22_roller_state == 1 or _d22_roller_state == 2:
		var rr := Rect2(_d22_roller_cx - 16.0, 392.0, 32.0, 44.0)
		if prect.intersects(rr):
			_die()
			return
	for s in _d22_squares:
		if prect.intersects((s as Dictionary).get("rect", Rect2())):
			_die()
			return
	# Landed blocks / L107 products: safe on top (feet at the
	# top, +-8 px), lethal on the side (feet below top + 8) --
	# and never while rising (jumping up through a one-way top).
	for blk in _d22_blocks:
		var lr: Rect2 = (blk as Dictionary).get("rect", Rect2())
		if prect.intersects(lr) and feet_y > lr.position.y + 8.0 and player.velocity.y >= 0.0:
			_die()
			return
	for pi2 in range(_d22_products.size()):
		if not bool(_d22_product_landed[pi2]):
			continue
		var pn2 := _d22_products[pi2] as TTPlatform
		if pn2 == null or not is_instance_valid(pn2):
			continue
		var pr := pn2.live_rect()
		if prect.intersects(pr) and feet_y > pr.position.y + 8.0 and player.velocity.y >= 0.0:
			_die()
			return


func _d22_publish() -> void:
	var bl: Array = []
	for b in _d22_bombs:
		var bd: Dictionary = b
		bl.append({"cx": float(bd.get("cx", 0.0)), "cy": float(bd.get("cy", 0.0))})
	d22_bombs = bl
	var br2: Array = []
	for blk in _d22_blocks:
		br2.append((blk as Dictionary).get("rect", Rect2()))
	d22_blocks = br2
	var sq: Array = []
	for s in _d22_squares:
		sq.append((s as Dictionary).get("rect", Rect2()))
	d22_squares = sq
	var pr2: Array = []
	for pi3 in range(_d22_products.size()):
		if bool(_d22_product_landed[pi3]):
			var pn3 := _d22_products[pi3] as TTPlatform
			if pn3 != null and is_instance_valid(pn3):
				pr2.append(pn3.live_rect())
	d22_products = pr2
	if _d22_level_id == "L110":
		var bars: Array = []
		for be4 in _d22_bars:
			var bd4: Dictionary = be4
			if int(bd4.get("state", 0)) == 3:
				bars.append(Rect2())
			else:
				var bn4 := bd4["node"] as TTPlatform
				bars.append(bn4.live_rect() if bn4 != null and is_instance_valid(bn4) else Rect2())
		d22_bar_rects = bars
	d22_level_t = _d22_level_t
	if _d22_bomb_layer != null and is_instance_valid(_d22_bomb_layer):
		var items: Array = []
		for b2 in _d22_bombs:
			var bd2: Dictionary = b2
			items.append({"kind": "bomb", "cx": float(bd2.get("cx", 0.0)), "cy": float(bd2.get("cy", 0.0))})
		if _d22_roller_state == 1 or _d22_roller_state == 2:
			items.append({"kind": "roller", "cx": _d22_roller_cx, "cy": 414.0, "rot": _d22_roller_rot})
		for blk2 in _d22_blocks:
			items.append({"kind": "block", "rect": (blk2 as Dictionary).get("rect", Rect2())})
		for s2 in _d22_squares:
			items.append({"kind": "square", "rect": (s2 as Dictionary).get("rect", Rect2())})
		for fl in _d22_flashes:
			var fd: Dictionary = fl
			items.append({"kind": "flash", "pos": fd.get("pos", Vector2.ZERO), "w": float(fd.get("w", 0.0))})
		if _d22_bar_split:
			# Fix round 1 (F2): draw exactly the live half hit
			# rects (single source of truth with the hit test).
			for hr in _d22_bar_half_rects:
				items.append({"kind": "bar_half", "rect": hr})
		_d22_bomb_layer.set_items(items)


func _d22_reset() -> void:
	# The absolute wave clock NEVER resets (L106-L109 law); only
	# the L110 attempt clock + attempt state reset here. The
	# platform loop in _retry() already ran reset_state() on every
	# node (rest rects, shapes re-enabled, _live_rect cleared),
	# so this re-applies the D22 hidden / slid / attempt state
	# AFTER that loop (the D21 _d21_reset pattern).
	_d22_attempt_t = 0.0
	_d22_attempt_no += 1
	_d22_attempt_events = 0
	# Fix round 1 cycle 3 (SK2-1, DESIGN-SPEC rev. 4.2 / D22-DATA-42):
	# capture the event index at attempt start -- the slide quota is
	# capped by the events remaining from this point (13 - this value).
	_d22_event_idx_at_attempt_start = _d22_event_idx
	_d22_event_pending = false
	_d22_event_at = -1.0
	_d22_last_bomb_t = -1.0
	# Fix round 1 (F4, DESIGN-SPEC rev. 4.1): in attempt 3 the
	# FIRST event (event 9) fires ~1.5 s after the respawn, while
	# the hero is still on Bar 1 -- the official death 3 (contact
	# 205.5 video, hero (830,144), bomb cx839) never reaches Bar 2.
	# Attempts 1-2 keep the hero-progress trigger. If the hero
	# dies again before 1.5 s, attempt 4+ falls back to the Bar-2
	# arrival trigger (no official reference exists past attempt 3).
	if _d22_level_id == "L110" and _d22_attempt_no == 3 and _d22_event_idx < 13:
		_d22_event_pending = true
		_d22_event_at = 1.5
	_d22_current_bar = 0
	_d22_depart_bar = 0
	_d22_depart_t = -1.0
	# L110 single bombs + flashes are attempt-scoped: clear them.
	var kept: Array = []
	for b in _d22_bombs:
		if str((b as Dictionary).get("mode", "")) != "single":
			kept.append(b)
	_d22_bombs = kept
	_d22_flashes = []
	# L106-L109: products persist across deaths (reset_on_death
	# false); re-apply their visibility after reset_state().
	for pi4 in range(_d22_products.size()):
		var pn4 := _d22_products[pi4] as TTPlatform
		if pn4 == null or not is_instance_valid(pn4):
			continue
		if bool(_d22_product_landed[pi4]):
			pn4.visible = true
			pn4.set_collision_disabled(false)
		else:
			pn4.visible = false
			pn4.set_collision_disabled(true)
	# L106 bar: hidden until the clock-driven step re-shows it;
	# fix round 1 (F1): the split latch RESETS on retry, with the
	# half hit rects and the edge-crossing tracker -- the official
	# split at 14.4 fires in attempt 2 after the 8.7 death, so a
	# retry must restore the whole bar.
	_d22_bar_split = false
	_d22_bar_half_rects = []
	_d22_prev_hero_x = -1.0
	if _d22_bar != null and is_instance_valid(_d22_bar):
		_d22_bar.visible = false
		d22_bar_rect = Rect2()
	# L110: bars + ceiling + door restore to rest.
	for be5 in _d22_bars:
		var bd5: Dictionary = be5
		var bn5 := bd5["node"] as TTPlatform
		bd5["leave_t"] = -1.0
		bd5["state"] = 0
		# Recheck fix round 1 (A2): the notch re-arms on retry.
		if bd5.has("notch_t"):
			bd5["notch_t"] = -1.0
			bd5["notch_done"] = false
		if bn5 != null and is_instance_valid(bn5):
			bn5.visible = true
			bn5.set_collision_disabled(false)
			# Recheck fix round 1 (A2): bars restore to FULL-WIDTH
			# on retry (Bar 5 has no "full" key — it is full already).
			if bd5.has("full"):
				bn5.set_live_rect(bd5["full"])
			else:
				bn5.set_live_rect(bd5["rest"])
	if _d22_ceiling != null and is_instance_valid(_d22_ceiling):
		_d22_ceiling.visible = true
		_d22_ceiling.set_live_rect(_d22_ceiling_rest)
		d22_ceiling_rect = _d22_ceiling_rest
	if _d22_level_id == "L110":
		_d22_slide_state = 0
		_d22_slide_animating = false
		_d22_slide_anim_t = 0.0
		var rest_cx := float(_d22_slide.get("rest_centre_x", 254.0))
		var base_y := float(_d22_slide.get("base_y", 532.0))
		if door != null:
			door.set_live_centre(Vector2(rest_cx, base_y))
		door_cx = rest_cx
		_door_cx = rest_cx
		d22_slide_cx = rest_cx
		d22_slide_slid = false
		door_win_allowed = false
	_d22_publish()

# Door 23 D23 (10 Dec 2026, DESIGN-SPEC rev. 3) -- runtime functions.
# Spliced into godot/scripts/level_runtime.gd by
# door23/edit_runtime_d23.py (after _d22_reset, before _d20_crush_step).
# The bullet law lives here; the draw-only layer is TTBulletLayer
# (godot/scripts/bullet_node.gd); the validators are TTLevelData
# (_validate_d23_fields / _validate_bullet_hazard) and
# tools/check_levels.py (_check_d23_fields / _check_bullet_hazard).
#
# Clocks: _d23_level_t is the ABSOLUTE level clock (gun timers,
# volleys, shot_times, door flips, boomerang spawn_times; NEVER
# reset on death -- the D21/D22 precedent). _d23_attempt_t is the
# attempt clock (reset on retry; only the L114 pad pop-up linger
# reads it). L113 arrangement / door side persist across deaths.
#
# Bullet law (DESIGN-SPEC section 4): 44x32, platform blue, nose-
# first, constant speed, full rect lethal (DATA-19, no inset). Gun
# bodies are lethal on contact (D23-RUNTIME-7 -- DATA-10: the L113
# D1 death is a gun contact; the square gun kills on touch OR
# fires point-blank, and contact is the shipped law). Bullets
# vanish on death; gun timers are level-clock (pause/reset MODEL,
# DATA-11).
#
# D23-RUNTIME-1 (L115 boomerang spawn, MODEL): the bullet spawns at
# the explicit spawn_times on the level clock, unconditionally (the
# "hero_at_floor_spawn_area" trigger is DATA-15 unresolved; the
# explicit times are authoritative). One at a time: a spawn_time
# with a live boomerang is skipped, not queued.
# D23-RUNTIME-2 (L115 boomerang seeker law, rev. 5, DESIGN-SPEC
# section 2.5/6.5): two-phase seeker -- muzzle phase: horizontal
# at muzzle_speed_px_s for muzzle_duration_s (310 px/s, 0.15 s,
# ~47 px travel); seeker phase: pure pursuit at
# seeker_speed_px_s (105 px/s), velocity re-aimed every physics
# tick at the hero centre (cx, feet-19.5). Turnaround and second
# reversal are EMERGENT (no discrete rule, no reversal cooldown);
# the first turnaround is defined as the first time, after the
# muzzle phase, the bullet cx crosses the hero cx while moving
# outward. Despawn (MODEL): after the first turnaround, centre
# within 22 px of the spawn AND hero centre >100 px from the
# spawn; kill takes precedence (overlap is checked first -- the
# update never despawns on an overlap); plus screen-edge despawn
# (centre leaves the play area by >22 px on any side). Nightmare:
# seeker 161.7, muzzle 477.4, duration 0.1 (0.15*0.65 = 0.098,
# rounded to 1 decimal by the D23 transform convention).
# D23-RUNTIME-3 (L114 drift / dash-row spawns, MODEL): the spawn
# laws are DATA-13 unresolved -- drift bullets spawn from the
# spawn_x_range [900,1000] every 2.0 s (cy cycling [140,220,300,
# 380,430,180,260,340], direction alternating, vy cycling
# [-60,-30,0,30,60]); dash-row bullets spawn one per lane in
# rotation every 2.5 s from the side walls (vy cycling [-60,0,60]).
# Both despawn at the walls (or when cy leaves [0,720]).
# D23-RUNTIME-4 (L111 floor stream, MODEL): the stream starts at
# the EARLIER of start_t (47.5) and the hero's cx reaching 546
# (734 in nightmare, mirrored); once started it fires every 0.45 s.
# D23-RUNTIME-5 (L113 lane 5, MODEL): lane 5 fires at active_from_t
# (51.8) and at each later volley_time (58.2, 61.1, 65.1, 69.1) --
# the 173.8 evidence shows it firing alone at 51.8, so it is not
# part of the volley pattern but joins the volley cadence after.
# D23-RUNTIME-6 (L114 T-pad pop-up, MODEL): pop-up pads are hidden
# until the hero's cx is within 150 px (proximity default, DATA-14
# unresolved); after a launch they stay visible 0.3 s, then hide.
# The launch itself fires on the feet crossing the bar-top plane
# downward, visible or not (the proximity pop-up is visual).
# D23-RUNTIME-7 (L113 gun flip, rev. 2 M1): the guns flip when the
# hero crosses x646 running LEFT on Bar 3 (feet on Bar 3), plus on
# a death-blank if the hero crossed in that attempt (a crossing
# while airborne, or in the death frame, arms _d23_pending_flip;
# _d23_reset fires it). Nightmare mirrors the trigger (x634,
# rightward crossing). The door flips only at door_flip_times.


func set_d23_extras(level: Dictionary) -> void:
	_d23_level_id = str(level.get("id", ""))
	if _d23_level_id not in ["L111", "L112", "L113", "L114", "L115"]:
		_d23_level_id = ""
		return
	_d23_level_t = 0.0
	_d23_attempt_t = 0.0
	_d23_is_nm = TTState.nightmare
	_d23_guns = []
	_d23_stream = {}
	_d23_volley = {}
	_d23_lane5 = {}
	_d23_drift = {}
	_d23_dashrow_b = {}
	_d23_mirror = {}
	_d23_pads = []
	_d23_gate = null
	_d23_gate_data = {}
	_d23_gap_block = null
	_d23_bullets = []
	_d23_gun_next = []
	_d23_shot_idx = 0
	_d23_stream_on = false
	_d23_stream_next = -1.0
	_d23_volley_idx = 0
	_d23_lane5_done = false
	_d23_arrangement = "A"
	_d23_door_side = "A"
	_d23_door_idx = 0
	_d23_prev_cx = 0.0
	_d23_pending_flip = false
	_d23_trig_x = 634.0 if _d23_is_nm else 646.0
	_d23_trig_dir = 1.0 if _d23_is_nm else -1.0
	_d23_corridor_next = -1.0
	_d23_drift_next = -1.0
	_d23_drift_n = 0
	_d23_dashrow_next = -1.0
	_d23_dashrow_n = 0
	_d23_boom_idx = 0
	_d23_pad_hide = {}
	if player != null and is_instance_valid(player):
		_d23_prev_feet_y = player.feet_pos().y
		_d23_prev_cx = player.global_position.x
	# Collect the hazard dicts.
	for h in (level.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var hd: Dictionary = h
		match str(hd.get("type", "")):
			"bullet_gun":
				_d23_guns.append(hd)
			"bullet_stream":
				_d23_stream = hd
			"bullet_volley":
				_d23_volley = hd
			"bullet_lane5":
				_d23_lane5 = hd
			"bullet_drift":
				_d23_drift = hd
			"bullet_dashrow":
				_d23_dashrow_b = hd
	# Per-gun next-shot clocks (cadence guns only; the L112 gun
	# uses shot_times, the L115 gun uses spawn_times).
	for g in _d23_guns:
		var gd: Dictionary = g
		if str(gd.get("bullet_kind", "")) == "boomerang":
			_d23_gun_next.append(-1.0)
		elif (gd.get("shot_times", []) as Array).size() > 0:
			_d23_gun_next.append(-1.0)
		else:
			_d23_gun_next.append(float(gd.get("first_shot_t", 0.0)))
	# L114 corridor gun (the bullet_gun with origin left_wall).
	for g in _d23_guns:
		var gd2: Dictionary = g
		if str(gd2.get("origin", "")) == "left_wall":
			_d23_corridor_next = float(gd2.get("first_shot_t", 2.7))
	# L111 stream: fires from start_t unless the hero trigger
	# fires first (D23-RUNTIME-4).
	if not _d23_stream.is_empty():
		_d23_stream_next = float(_d23_stream.get("start_t", 47.5))
	# L113 mirror state.
	if level.has("mirror_state"):
		_d23_mirror = level.get("mirror_state", {})
		_d23_arrangement = str(_d23_mirror.get("initial", "A"))
		_d23_door_side = _d23_arrangement
	# Platform nodes: spring pads + proximity gate. The pad / gate
	# dicts are matched to their nodes by rect from the level
	# dict's platforms array (the runtime keeps no level var).
	var plat_col := Color(0.067, 0.329, 0.565)
	var level_plats: Array = level.get("platforms", [])
	for p in platforms:
		if p is TTPlatform:
			var n := p as TTPlatform
			plat_col = n.plat_col
			if n.kind == "spring_pad":
				var pd := _d23_pad_dict(n, level_plats)
				if not pd.is_empty():
					_d23_pads.append(pd)
					if bool(pd.get("pop_up", false)):
						n.visible = false
			elif n.kind == "proximity_gate":
				_d23_gate = n
				_d23_gate_data = _d23_platform_dict(n, level_plats)
	# L113 gap-block: a runtime solid node (the gap-block lives
	# under mirror_state, not platforms[] -- DESIGN-SPEC section
	# 6.3). Created once, moved between the A/B rects on flips.
	if _d23_level_id == "L113" and not _d23_mirror.is_empty():
		var gb := TTPlatform.new()
		var gr := _d23_arr_rect(_d23_arrangement, "gap_block")
		gb.setup({"kind": "solid", "x": gr.position.x, "y": gr.position.y, "w": gr.size.x, "h": gr.size.y}, plat_col, 0.0)
		add_child(gb)
		_d23_gap_block = gb
		d23_gap_block_rect = gr
		# The door starts at the initial side's door rect.
		_d23_apply_door_side()
	# Bullet draw layer (z 10, above the platforms).
	_d23_bullet_layer = TTBulletLayer.new()
	_d23_bullet_layer.set_colour(plat_col)
	_d23_bullet_layer.z_index = 10
	add_child(_d23_bullet_layer)
	_d23_publish()


func _d23_pad_dict(n: TTPlatform, level_plats: Array) -> Dictionary:
	# Match the node to its level-dict entry by rect (the bar rect
	# IS the platform rect for spring_pad).
	for pd in level_plats:
		if typeof(pd) != TYPE_DICTIONARY:
			continue
		var pdd: Dictionary = pd
		if str(pdd.get("kind", "")) != "spring_pad":
			continue
		var br: Array = pdd.get("bar", [])
		if br.size() == 4 and Rect2(float(br[0]), float(br[1]), float(br[2]), float(br[3])) == n.rect:
			var st: Array = pdd.get("stem", [])
			return {
				"node": n, "bar": Rect2(float(br[0]), float(br[1]), float(br[2]), float(br[3])),
				"stem": Rect2(float(st[0]), float(st[1]), float(st[2]), float(st[3])) if st.size() == 4 else Rect2(),
				"launch_vy": float(pdd.get("launch_vy_px_s", -1020.0)),
				"pop_up": bool(pdd.get("pop_up", false)),
			}
	return {}


func _d23_platform_dict(n: TTPlatform, level_plats: Array) -> Dictionary:
	for pd in level_plats:
		if typeof(pd) != TYPE_DICTIONARY:
			continue
		var pdd: Dictionary = pd
		var pr := Rect2(float(pdd.get("x", 0.0)), float(pdd.get("y", 0.0)), float(pdd.get("w", 0.0)), float(pdd.get("h", 0.0)))
		if pr == n.rect:
			return pdd
	return {}


func _d23_arr_rect(arrangement: String, key: String) -> Rect2:
	var arr: Dictionary = (_d23_mirror.get("arrangement_a", {}) if arrangement == "A" else _d23_mirror.get("arrangement_b", {}))
	var e: Dictionary = arr.get(key, {})
	var r: Array = e.get("rect", [])
	if r.size() == 4:
		return Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	return Rect2()


func _d23_arr_door_cx(arrangement: String) -> float:
	var r := _d23_arr_rect(arrangement, "door")
	if r.size.x > 0.0:
		return r.get_center().x
	return 1214.0


func _d23_apply_door_side() -> void:
	# Move the door node to the current door side's rect (the
	# door field y is the base; the white window is 38 tall).
	if door == null:
		return
	var cx := _d23_arr_door_cx(_d23_door_side)
	door.set_live_centre(Vector2(cx, 484.0))
	door_cx = cx
	_door_cx = cx
	d23_door_side = _d23_door_side


func _d23_apply_arrangement() -> void:
	# Move the gap-block to the current arrangement's rect; the
	# hanging guns are drawn from the arrangement each publish.
	d23_arrangement = _d23_arrangement
	if _d23_gap_block != null and is_instance_valid(_d23_gap_block):
		var gr := _d23_arr_rect(_d23_arrangement, "gap_block")
		_d23_gap_block.set_live_rect(gr)
		d23_gap_block_rect = gr


func _d23_flip_guns() -> void:
	_d23_arrangement = "B" if _d23_arrangement == "A" else "A"
	_d23_pending_flip = false
	_d23_apply_arrangement()


func _d23_spawn_bullet(cx: float, cy: float, dirn: int, speed: float, kind: String, lane: int, despawn: String, despawn_cx: float) -> void:
	_d23_bullets.append({
		"cx": cx, "cy": cy, "vx": float(dirn) * speed, "vy": 0.0,
		"dir": dirn, "kind": kind, "lane": lane,
		"despawn": despawn, "despawn_cx": despawn_cx,
		"born_t": _d23_level_t, "reverse_at": 0.0,
	})


func _d23_fire_gun(gd: Dictionary) -> void:
	var dirn := -1 if str(gd.get("direction", "left")) == "left" else 1
	var speed := float(gd.get("speed_px_s", 0.0))
	# L112: slow 240 iff hero cx >= 900 at fire (MODEL, DATA-9);
	# the threshold mirrors 900 -> 380 in nightmare, AND the
	# comparison flips with it (the slow ZONE mirrors: right side
	# in normal, left side in NM). The old code mirrored the
	# threshold but kept `>=`, so NM gave FAST bullets at spawn
	# (cx260, slow zone) and SLOW at cx500 (fast zone) -- G11
	# measured slow=462.0 / fast=377.8, exactly swapped.
	if gd.has("speed_px_s_fast"):
		var thr := 380.0 if _d23_is_nm else 900.0
		var hcx := player.global_position.x if player != null and is_instance_valid(player) else 0.0
		var slow_now := (hcx <= thr) if _d23_is_nm else (hcx >= thr)
		speed = float(gd.get("speed_px_s_slow", 240.0)) if slow_now else float(gd.get("speed_px_s_fast", 300.0))
	var lane_cy := float(gd.get("lane_cy", 0.0))
	var spawn_cx := float(gd.get("spawn_cx", 0.0))
	var despawn := str(gd.get("despawn", "left_edge"))
	var despawn_cx := float(gd.get("despawn_cx", -1.0))
	_d23_spawn_bullet(spawn_cx, lane_cy, dirn, speed, "gun", 0, despawn, despawn_cx)


func _d23_fire_volley() -> void:
	var lanes: Array = _d23_volley.get("lanes", [])
	var speed := float(_d23_volley.get("speed_px_s", 360.0))
	for li in range(lanes.size()):
		var ln: Dictionary = lanes[li]
		var cy := float(ln.get("cy", 0.0))
		var dir_s := str(ln.get("dir", "left"))
		var spawn: Variant = ln.get("spawn_cx", 0)
		var dirn := 0
		var spawn_cx := 0.0
		if dir_s == "by_arrangement":
			# Lane 3 follows gun_bar2, lane 4 gun_bar3 (DESIGN-
			# SPEC section 2.3: A = L3 left / L4 right, B reversed).
			var gun_key := "gun_bar2" if li == 2 else "gun_bar3"
			var gr := _d23_arr_rect(_d23_arrangement, gun_key)
			var side := str((_d23_mirror.get("arrangement_a" if _d23_arrangement == "A" else "arrangement_b", {}) as Dictionary).get(gun_key, {}).get("side", "left"))
			if side == "right":
				dirn = -1
			else:
				dirn = 1
			spawn_cx = gr.get_center().x
		else:
			dirn = -1 if dir_s == "left" else 1
			spawn_cx = float(spawn)
		_d23_spawn_bullet(spawn_cx, cy, dirn, speed, "volley", li + 1, "edge", -1.0)


func _d23_fire_lane5() -> void:
	var dirn := -1 if str(_d23_lane5.get("direction", "left")) == "left" else 1
	_d23_spawn_bullet(float(_d23_lane5.get("spawn_cx", 1176.0)), float(_d23_lane5.get("lane_cy", 456.0)), dirn, float(_d23_lane5.get("speed_px_s", 360.0)), "lane5", 5, "edge", -1.0)


func _d23_fire_boomerang() -> void:
	# One at a time (D23-RUNTIME-1): skip if one is live.
	for b in _d23_bullets:
		if str((b as Dictionary).get("kind", "")) == "boomerang":
			return
	var gun := _d23_boom_gun()
	if gun.is_empty():
		return
	var sp: Dictionary = gun.get("spawn", {})
	var sx := float(sp.get("x", 104.0))
	var sy := float(sp.get("y", 168.0))
	# Rev. 5 seeker law: the out leg flies AWAY from the gun
	# (right in normal, LEFT in nightmare -- the spawn x mirrors
	# and so does the muzzle direction). The bullet carries the
	# seeker parameters from the gun dict (nightmare values arrive
	# already scaled: seeker 161.7, muzzle 477.4, duration 0.1).
	# There is NO vy_out / speed_return any more (rev. 5 deletes
	# them -- the Skeptic F2 vy asymmetry disappears by
	# construction, both legs steer at the same fixed speed).
	var out_dir := -1 if _d23_is_nm else 1
	var hcx0 := player.global_position.x if player != null and is_instance_valid(player) else 0.0
	_d23_bullets.append({
		"cx": sx, "cy": sy, "vx": float(out_dir) * float(gun.get("muzzle_speed_px_s", 310.0)),
		"vy": 0.0,
		"dir": out_dir, "kind": "boomerang", "lane": 0,
		"despawn": "return_to_gun_22px", "spawn_cx": sx, "spawn_cy": sy, "born_t": _d23_level_t,
		"muzzle_speed": float(gun.get("muzzle_speed_px_s", 310.0)),
		"muzzle_duration": float(gun.get("muzzle_duration_s", 0.15)),
		"seeker_speed": float(gun.get("seeker_speed_px_s", 105.0)),
		"turned": false, "prev_rel": sx - hcx0, "leg": "out",
	})


func _d23_boom_gun() -> Dictionary:
	for g in _d23_guns:
		if str((g as Dictionary).get("bullet_kind", "")) == "boomerang":
			return g
	return {}

# Door 23 D23 (10 Dec 2026, DESIGN-SPEC rev. 3) -- runtime step /
# kill / reset / publish, part 2 (spliced after runtime_d23_funcs.gd.txt).
#
# Frame order (the D22 pattern): spawns (level clock) -> L113 flip
# checks -> pad launches -> gate fade -> bullet motion -> kill
# step -> publish. The win check runs in the main _physics_process
# after this step (the L113 door moves via set_live_centre, so
# door_rect() follows the live side).


func _d23_step(delta: float) -> void:
	if _d23_level_id == "":
		return
	if dead or level_completed:
		return
	_d23_fire_scheduled()
	_d23_flip_check()
	_d23_pad_step(delta)
	_d23_gate_step()
	_d23_update_bullets(delta)
	_d23_kill_step()
	if dead:
		return
	_d23_publish()


func _d23_fire_scheduled() -> void:
	var t := _d23_level_t
	# Cadence guns (L111; L114 corridor is handled below so its
	# despawn_cx is honoured -- the corridor gun is also a
	# bullet_gun, so it must not double-fire here).
	for gi in range(_d23_guns.size()):
		var gd: Dictionary = _d23_guns[gi]
		if str(gd.get("bullet_kind", "")) == "boomerang":
			continue
		if (gd.get("shot_times", []) as Array).size() > 0:
			continue
		if str(gd.get("origin", "")) == "left_wall":
			continue
		if _d23_gun_next[gi] < 0.0:
			continue
		if t >= float(_d23_gun_next[gi]):
			_d23_fire_gun(gd)
			var cad := float(gd.get("cadence_s", 0.0))
			_d23_gun_next[gi] = t + cad if cad > 0.0 else -1.0
	# L112 explicit shot_times (level clock).
	if _d23_level_id == "L112":
		for g in _d23_guns:
			var gd2: Dictionary = g
			var sts: Array = gd2.get("shot_times", [])
			while _d23_shot_idx < sts.size() and t >= float(sts[_d23_shot_idx]):
				_d23_fire_gun(gd2)
				_d23_shot_idx += 1
	# L111 floor stream (D23-RUNTIME-4: start_t OR hero cx <= 546
	# ON THE FLOOR -- the hero spawns at x60 on the bar, so a bare
	# cx test fires at t=0 and the stream kills him in the gap).
	if _d23_level_id == "L111" and not _d23_stream.is_empty():
		var trig_x := 734.0 if _d23_is_nm else 546.0
		var hcx := player.global_position.x if player != null and is_instance_valid(player) else 0.0
		var hfeet := player.feet_pos().y if player != null and is_instance_valid(player) else 0.0
		var on_floor_trig := player != null and is_instance_valid(player) and player.is_on_floor() and hfeet >= 478.0
		var trig := on_floor_trig and (hcx <= trig_x if not _d23_is_nm else hcx >= trig_x)
		if not _d23_stream_on and (t >= float(_d23_stream.get("start_t", 47.5)) or trig):
			_d23_stream_on = true
			_d23_stream_next = t
		if _d23_stream_on and t >= _d23_stream_next:
			var dirn := -1 if str(_d23_stream.get("direction", "right")) == "left" else 1
			_d23_spawn_bullet(float(_d23_stream.get("spawn_cx", 10.0)), float(_d23_stream.get("lane_cy", 456.0)), dirn, float(_d23_stream.get("speed_px_s", 238.0)), "stream", 0, str(_d23_stream.get("despawn", "right_edge")), -1.0)
			_d23_stream_next = t + float(_d23_stream.get("cadence_s", 0.45))
	# L113 volleys (level clock) + lane 5 (D23-RUNTIME-5).
	if _d23_level_id == "L113" and not _d23_volley.is_empty():
		var vt: Array = _d23_volley.get("volley_times", [])
		while _d23_volley_idx < vt.size() and t >= float(vt[_d23_volley_idx]):
			_d23_fire_volley()
			if not _d23_lane5.is_empty() and t >= float(_d23_lane5.get("active_from_t", 51.8)):
				_d23_fire_lane5()
			_d23_volley_idx += 1
		# Lane 5's activation shot at active_from_t (not a volley).
		if not _d23_lane5_done and not _d23_lane5.is_empty() and t >= float(_d23_lane5.get("active_from_t", 51.8)):
			_d23_fire_lane5()
			_d23_lane5_done = true
		# Door flips at the explicit times (trigger unresolved,
		# DATA-3 -- the times are authoritative).
		var dft: Array = _d23_mirror.get("door_flip_times", [])
		while _d23_door_idx < dft.size() and t >= float(dft[_d23_door_idx]):
			_d23_door_side = "B" if _d23_door_side == "A" else "A"
			_d23_apply_door_side()
			_d23_door_idx += 1
	# L114 corridor gun (cadence 5.4, first shot 2.7).
	if _d23_level_id == "L114" and _d23_corridor_next >= 0.0 and t >= _d23_corridor_next:
		for g in _d23_guns:
			var gd3: Dictionary = g
			if str(gd3.get("origin", "")) == "left_wall":
				_d23_fire_gun(gd3)
		_d23_corridor_next = t + 5.4
	# L114 drift spawner (D23-RUNTIME-3, MODEL cadence 2.0 s).
	if _d23_level_id == "L114" and not _d23_drift.is_empty():
		if _d23_drift_next < 0.0:
			_d23_drift_next = 2.0
		if t >= _d23_drift_next:
			_d23_spawn_drift()
			_d23_drift_next = t + 2.0
	# L114 dash-row spawner (D23-RUNTIME-3, MODEL cadence 2.5 s).
	if _d23_level_id == "L114" and not _d23_dashrow_b.is_empty():
		if _d23_dashrow_next < 0.0:
			_d23_dashrow_next = 3.0
		if t >= _d23_dashrow_next:
			_d23_spawn_dashrow()
			_d23_dashrow_next = t + 2.5
	# L115 boomerang spawn_times (D23-RUNTIME-1).
	if _d23_level_id == "L115":
		var gun := _d23_boom_gun()
		var spt: Array = gun.get("spawn_times", [])
		while _d23_boom_idx < spt.size() and t >= float(spt[_d23_boom_idx]):
			_d23_fire_boomerang()
			_d23_boom_idx += 1


func _d23_vy_range(hd: Dictionary) -> Array:
	# F1 fix (recheck fix round 1, DESIGN-SPEC rev. 5 §10): the vy
	# cycle endpoints are the hazard's vy_range_px_s endpoints.
	# TTNightmare.apply scales that field x1.54 in the dict, so
	# reading it here makes the shipped law follow the data in
	# both modes (normal [-60, 60], NM [-92.4, 92.4]). Falls back
	# to [-60, 60] when the field is absent or malformed.
	var vr: Variant = hd.get("vy_range_px_s", [-60.0, 60.0])
	if typeof(vr) != TYPE_ARRAY or (vr as Array).size() < 2:
		return [-60.0, 60.0]
	var a: Array = vr
	return [float(a[0]), float(a[1])]


func _d23_spawn_drift() -> void:
	# MODEL (D23-RUNTIME-3): spawn from the spawn_x_range, cy
	# cycling the cy_range, direction alternating, vy cycling.
	var cys: Array = [140.0, 220.0, 300.0, 380.0, 430.0, 180.0, 260.0, 340.0]
	# vy cycle reads vy_range_px_s from the hazard dict (F1 fix):
	# endpoints are the range endpoints, mids the half-range, so
	# normal [-60, -30, 0, 30, 60] is unchanged and NM becomes
	# [-92.4, -46.2, 0, 46.2, 92.4].
	var vr: Array = _d23_vy_range(_d23_drift)
	var vys: Array = [float(vr[0]), float(vr[0]) * 0.5, 0.0, float(vr[1]) * 0.5, float(vr[1])]
	var n := _d23_drift_n
	_d23_drift_n += 1
	var sxr: Array = _d23_drift.get("spawn_x_range", [900, 1000])
	var sx := float(sxr[0]) + float(n % 3) * 50.0
	var cy := float(cys[n % cys.size()])
	var dirn := -1 if n % 2 == 0 else 1
	var vy := float(vys[n % vys.size()])
	_d23_bullets.append({
		"cx": sx, "cy": cy, "vx": float(dirn) * float(_d23_drift.get("speed_px_s", 110.0)),
		"vy": vy, "dir": dirn, "kind": "drift", "lane": 0,
		"despawn": "edge", "despawn_cx": -1.0, "born_t": _d23_level_t,
		"reverse_at": 0.0,
	})


func _d23_spawn_dashrow() -> void:
	# MODEL (D23-RUNTIME-3): one bullet per lane in rotation, from
	# the side wall behind its direction, vy cycling the vy_range_px_s endpoints.
	var lanes: Array = _d23_dashrow_b.get("lanes", [])
	if lanes.is_empty():
		return
	var n := _d23_dashrow_n
	_d23_dashrow_n += 1
	var ln: Dictionary = lanes[n % lanes.size()]
	var cy := float(ln.get("cy", 338.0))
	var dirn := -1 if str(ln.get("dir", "right")) == "left" else 1
	# vy cycle reads vy_range_px_s from the hazard dict (F1 fix):
	# normal [-60, 0, 60] unchanged, NM [-92.4, 0, 92.4].
	var vr: Array = _d23_vy_range(_d23_dashrow_b)
	var vys: Array = [float(vr[0]), 0.0, float(vr[1])]
	var vy := float(vys[n % vys.size()])
	var sx := -44.0 if dirn > 0 else 1324.0
	_d23_bullets.append({
		"cx": sx, "cy": cy, "vx": float(dirn) * float(_d23_dashrow_b.get("speed_px_s", 115.0)),
		"vy": vy, "dir": dirn, "kind": "dashrow", "lane": 0,
		"despawn": "edge", "despawn_cx": -1.0, "born_t": _d23_level_t,
		"reverse_at": 0.0,
	})


func _d23_flip_check() -> void:
	# L113 gun flips (D23-RUNTIME-7): leftward x646 crossing on
	# Bar 3 (feet on Bar 3, y292 +-8) flips immediately; ANY
	# leftward crossing arms the pending flip (fired on death).
	if _d23_level_id != "L113" or player == null or not is_instance_valid(player):
		return
	var hcx := player.global_position.x
	var feet_y := player.feet_pos().y
	var crossed := false
	if _d23_trig_dir < 0.0:
		crossed = _d23_prev_cx > _d23_trig_x and hcx <= _d23_trig_x
	else:
		crossed = _d23_prev_cx < _d23_trig_x and hcx >= _d23_trig_x
	if crossed:
		_d23_pending_flip = true
		if absf(feet_y - 292.0) <= 8.0:
			_d23_flip_guns()
	_d23_prev_cx = hcx


func _d23_pad_step(delta: float) -> void:
	if _d23_pads.is_empty() or player == null or not is_instance_valid(player):
		return
	var hcx := player.global_position.x
	var feet := player.feet_pos()
	# L114 pop-up visibility (D23-RUNTIME-6): show when the hero
	# is within 150 px; hide 0.3 s after a launch.
	for pd in _d23_pads:
		var pdd: Dictionary = pd
		var node := pdd.get("node", null) as TTPlatform
		if node == null or not is_instance_valid(node):
			continue
		if not bool(pdd.get("pop_up", false)):
			continue
		var bar: Rect2 = pdd.get("bar", Rect2())
		var key := str(node.get_instance_id())
		if absf(hcx - bar.get_center().x) <= 150.0:
			node.visible = true
			_d23_pad_hide.erase(key)
		elif _d23_pad_hide.has(key) and _d23_attempt_t >= float(_d23_pad_hide[key]):
			node.visible = false
	# Launch: the hero's feet cross the bar-top plane downward
	# with his cx inside the bar span (a trigger, not a standable
	# surface -- he falls THROUGH the bar before the kick).
	# Door 23 fix round (10 Dec 2026): the span tolerance is
	# +/-6 px, not +/-4. The 60 fps physics quantizes the
	# hero's crossing x to 4.05 px steps (243 px/s run speed),
	# so the frame-quantized crossing can land up to ~5.3 px
	# past a bar end even on the spec's own win route: L115
	# crosses y232 at 759.3 (bar [714,754], window [710,758]
	# at +/-4 -- a 1.3 px miss, measured on 10 consecutive
	# climbs). +/-6 absorbs the quantization while staying
	# under the physical body-overlap bound (+/-7.5 px, the
	# hero is 15 px wide), so a launch still means his body
	# overlaps the bar. The DESIGN-SPEC pins no tolerance
	# value (its launch law is just "landing on a pad launches
	# the hero"); +/-4 was an unmeasured implementation guess.
	var prev_feet_y := _d23_prev_feet_y
	for pd in _d23_pads:
		var pdd2: Dictionary = pd
		var bar2: Rect2 = pdd2.get("bar", Rect2())
		var top := bar2.position.y
		if prev_feet_y < top and feet.y >= top and player.velocity.y >= 0.0:
			if hcx >= bar2.position.x - 6.0 and hcx <= bar2.end.x + 6.0:
				player.velocity.y = float(pdd2.get("launch_vy", -1020.0))
				var node2 := pdd2.get("node", null) as TTPlatform
				if node2 != null and is_instance_valid(node2) and bool(pdd2.get("pop_up", false)):
					node2.visible = true
					_d23_pad_hide[str(node2.get_instance_id())] = _d23_attempt_t + 0.3
	_d23_prev_feet_y = feet.y


func _d23_gate_step() -> void:
	# L114 proximity gate: fades out as the hero's cx crosses the
	# fade band around vanish_cx (930 normal). The mirrored data
	# pins vanish_cx UNMIRRORED at 930 (level_data.gd pins), so the
	# runtime mirrors it itself: 1280-930 = 350 in nightmare.
	# Normal: the hero approaches from the left (alpha 1 at
	# vc+20, 0 at vc-20); nightmare: from the right (alpha 1 at
	# vc-20, 0 at vc+20). The fade is a pure function of the
	# hero's cx, so it reappears on respawn (the hero respawns
	# far away, alpha 1).
	if _d23_gate == null or not is_instance_valid(_d23_gate):
		d23_gate_alpha = 1.0
		return
	if player == null or not is_instance_valid(player):
		return
	var vc := float(_d23_gate_data.get("vanish_cx", 930.0))
	if _d23_is_nm:
		vc = 1280.0 - vc
	var hcx := player.global_position.x
	var a := 0.0
	if _d23_is_nm:
		a = clampf((hcx - (vc - 20.0)) / 40.0, 0.0, 1.0)
	else:
		a = clampf(((vc + 20.0) - hcx) / 40.0, 0.0, 1.0)
	_d23_gate.modulate = Color(1.0, 1.0, 1.0, a)
	d23_gate_alpha = a


func _d23_update_bullets(delta: float) -> void:
	var i := _d23_bullets.size() - 1
	while i >= 0:
		var b: Dictionary = _d23_bullets[i]
		var kind := str(b.get("kind", ""))
		var cx := float(b.get("cx", 0.0))
		var cy := float(b.get("cy", 0.0))
		var vx := float(b.get("vx", 0.0))
		var vy := float(b.get("vy", 0.0))
		var gone := false
		if kind == "boomerang":
			# Rev. 5 seeker law (D23-RUNTIME-2): muzzle phase
			# (horizontal, muzzle_speed) then pure pursuit at
			# seeker_speed, re-aimed every tick at the hero
			# centre (cx, feet-19.5). No discrete reversal rule,
			# no vy_out, no speed_return -- the hardcoded -34.0
			# back-leg vy and the missing-key vy_out default 34.0
			# are deleted with the old law (Skeptic F2).
			var hcx := player.global_position.x if player != null and is_instance_valid(player) else 0.0
			var hfeet := player.feet_pos().y if player != null and is_instance_valid(player) else 0.0
			var hcy := hfeet - 19.5
			var age := _d23_level_t - float(b.get("born_t", 0.0))
			var mspd := float(b.get("muzzle_speed", 310.0))
			var mdur := float(b.get("muzzle_duration", 0.15))
			var sspd := float(b.get("seeker_speed", 105.0))
			var out_dir := -1 if _d23_is_nm else 1
			var sx := float(b.get("spawn_cx", 104.0))
			var sy := float(b.get("spawn_cy", 168.0))
			var prev_rel := float(b.get("prev_rel", 0.0))
			if age < mdur:
				vx = float(out_dir) * mspd
				vy = 0.0
			else:
				var dx := hcx - cx
				var dy := hcy - cy
				var nd := sqrt(dx * dx + dy * dy)
				if nd < 0.001:
					vx = 0.0
					vy = 0.0
				else:
					vx = sspd * dx / nd
					vy = sspd * dy / nd
			var outward := (vx * float(out_dir)) > 0.0
			cx += vx * delta
			cy += vy * delta
			b["cx"] = cx
			b["cy"] = cy
			b["vx"] = vx
			b["vy"] = vy
			b["dir"] = 1 if vx >= 0.0 else -1
			b["leg"] = "out" if outward else "back"
			# Emergent turnaround: after the muzzle phase, the
			# bullet cx crosses the hero cx while moving outward.
			var rel := cx - hcx
			if not bool(b.get("turned", false)) and age >= mdur and outward:
				if (prev_rel < 0.0 and rel >= 0.0) or (prev_rel > 0.0 and rel <= 0.0):
					b["turned"] = true
			b["prev_rel"] = rel
			# Despawn (MODEL, rev. 5): after the first turnaround,
			# centre within 22 px of the spawn AND hero centre
			# >100 px from the spawn; plus screen-edge despawn
			# (centre >22 px outside the play area on any side).
			# Kill takes precedence: never despawn on an overlap
			# (the kill step runs after this update).
			var hero_dx := hcx - sx
			var hero_dy := hcy - sy
			var hero_far := sqrt(hero_dx * hero_dx + hero_dy * hero_dy) > 100.0
			var overlap := absf(cx - hcx) < 29.5 and absf(cy - hcy) < 35.5
			if not overlap:
				if bool(b.get("turned", false)):
					var gdx := cx - sx
					var gdy := cy - sy
					if sqrt(gdx * gdx + gdy * gdy) <= 22.0 and hero_far:
						gone = true
				if cx < -22.0 or cx > 1302.0 or cy < -22.0 or cy > 742.0:
					gone = true
		else:
			cx += vx * delta
			cy += vy * delta
			b["cx"] = cx
			b["cy"] = cy
			var despawn := str(b.get("despawn", "edge"))
			if despawn == "left_edge" and cx < -44.0:
				gone = true
			elif despawn == "right_edge" and cx > 1324.0:
				gone = true
			elif despawn == "edge" and (cx < -44.0 or cx > 1324.0):
				gone = true
			elif despawn == "lane_end":
				gone = false
			elif float(b.get("despawn_cx", -1.0)) >= 0.0:
				if vx > 0.0 and cx >= float(b.get("despawn_cx", 0.0)):
					gone = true
				elif vx < 0.0 and cx <= float(b.get("despawn_cx", 0.0)):
					gone = true
			if cy < -44.0 or cy > 764.0:
				gone = true
		if gone:
			_d23_bullets.remove_at(i)
		i -= 1


func _d23_kill_step() -> void:
	if dead or level_completed:
		return
	var prect := player.player_rect()
	# Bullets: any overlap with the full 44x32 rect (DATA-19).
	for b in _d23_bullets:
		var bd: Dictionary = b
		var br := Rect2(float(bd.get("cx", 0.0)) - 22.0, float(bd.get("cy", 0.0)) - 16.0, 44.0, 32.0)
		if prect.intersects(br):
			_die()
			return
	# Gun bodies: lethal on contact (D23-RUNTIME-7, DATA-10).
	# The L114 corridor gun is behind the left wall (hidden) and
	# has no drawn body to touch -- its rect is skipped.
	for g in _d23_guns:
		var gd: Dictionary = g
		if str(gd.get("origin", "")) == "left_wall":
			continue
		var gr := Rect2(float(gd.get("x", 0.0)), float(gd.get("y", 0.0)), float(gd.get("w", 0.0)), float(gd.get("h", 0.0)))
		if prect.intersects(gr):
			_die()
			return
	# L113 hanging guns (current arrangement): lethal on contact.
	if _d23_level_id == "L113":
		for k in ["gun_bar2", "gun_bar3"]:
			var hr := _d23_arr_rect(_d23_arrangement, k)
			if hr.size.x > 0.0 and prect.intersects(hr):
				_die()
				return


func _d23_publish() -> void:
	var bl: Array = []
	for b in _d23_bullets:
		var bd: Dictionary = b
		bl.append({"cx": float(bd.get("cx", 0.0)), "cy": float(bd.get("cy", 0.0)), "dir": int(bd.get("dir", 1)), "kind": str(bd.get("kind", "")), "lane": int(bd.get("lane", 0))})
	d23_bullets = bl
	d23_level_t = _d23_level_t
	var vis_pads: Array = []
	for pd in _d23_pads:
		var pdd: Dictionary = pd
		var node := pdd.get("node", null) as TTPlatform
		if node != null and is_instance_valid(node) and node.visible:
			vis_pads.append(pdd.get("bar", Rect2()))
	d23_pads_visible = vis_pads
	if _d23_bullet_layer != null and is_instance_valid(_d23_bullet_layer):
		var items: Array = []
		for b2 in _d23_bullets:
			var bd2: Dictionary = b2
			items.append({"kind": "bullet", "cx": float(bd2.get("cx", 0.0)), "cy": float(bd2.get("cy", 0.0)), "dir": int(bd2.get("dir", 1))})
		for g in _d23_guns:
			var gd: Dictionary = g
			if str(gd.get("origin", "")) == "left_wall":
				continue
			var gr2 := Rect2(float(gd.get("x", 0.0)), float(gd.get("y", 0.0)), float(gd.get("w", 0.0)), float(gd.get("h", 0.0)))
			var item := {"kind": "gun", "rect": gr2}
			if gd.has("tab"):
				var tb: Array = gd.get("tab", [])
				if tb.size() == 4:
					item["tab"] = Rect2(float(tb[0]), float(tb[1]), float(tb[2]), float(tb[3]))
			items.append(item)
		# L111 telegraph dashes (static lane marker).
		for g in _d23_guns:
			var gd2: Dictionary = g
			if gd2.has("telegraph"):
				var tg: Dictionary = gd2.get("telegraph", {})
				items.append({"kind": "telegraph", "x0": float(tg.get("dash_x0", 176.0)), "x1": float(tg.get("dash_x1", 300.0)), "y": float(tg.get("dash_y", 290.0)), "w": float(tg.get("dash_w", 12.0)), "gap": float(tg.get("dash_gap", 4.0)), "h": float(tg.get("dash_h", 2.0)), "colour": Color(0.129, 0.310, 0.404)})
		# L113 hanging guns (current arrangement).
		if _d23_level_id == "L113":
			for k in ["gun_bar2", "gun_bar3"]:
				var hr2 := _d23_arr_rect(_d23_arrangement, k)
				if hr2.size.x > 0.0:
					items.append({"kind": "hanggun", "rect": hr2})
		_d23_bullet_layer.set_items(items)


func _d23_reset() -> void:
	# The absolute level clock NEVER resets; only the attempt
	# clock + attempt state reset here. The platform loop in
	# _retry() already ran reset_state() on every node, so this
	# re-applies the D23 hidden / arrangement / door state AFTER
	# that loop (the D21/D22 _d21_reset / _d22_reset pattern).
	_d23_attempt_t = 0.0
	_d23_prev_feet_y = 0.0
	# Bullets vanish on death (all kinds, incl. the boomerang).
	_d23_bullets = []
	# L113: a pending flip (the hero crossed x646 in the attempt
	# that just ended) fires on the death-blank (D23-RUNTIME-7).
	# The arrangement and door side themselves persist.
	if _d23_pending_flip:
		_d23_flip_guns()
	# L113 door: restore the live side's position (reset_state
	# does not touch the door node).
	if _d23_level_id == "L113":
		_d23_apply_door_side()
		_d23_apply_arrangement()
	# L114 pads: pop-up pads hide again (the hero respawns far
	# away); persistent pads stay visible.
	for pd in _d23_pads:
		var pdd: Dictionary = pd
		var node := pdd.get("node", null) as TTPlatform
		if node == null or not is_instance_valid(node):
			continue
		if bool(pdd.get("pop_up", false)):
			node.visible = false
	_d23_pad_hide = {}
	# L114 gate: full alpha again (the fade is a function of the
	# hero's cx; he respawns at 444).
	if _d23_gate != null and is_instance_valid(_d23_gate):
		_d23_gate.modulate = Color(1.0, 1.0, 1.0, 1.0)
		d23_gate_alpha = 1.0
	# L115 boomerang: the spawn index is level-clock (it does NOT
	# reset -- the next spawn_time fires on the same clock).
	_d23_publish()


# Door 24 D24 (10 Dec 2026): Jumping extras (L116-L120 only).
# L119: the descending ceiling (trigger conjunction + live edge +
# runtime tower mass + serration teeth via the hazard node).
# L120: the ceiling band + floor-pit kill rects derived from the
# floor gaps. L116/L117/L118 need no runtime state.
func set_d24_extras(level: Dictionary) -> void:
	_d24_level_id = str(level.get("id", ""))
	if _d24_level_id not in ["L116", "L117", "L118", "L119", "L120"]:
		_d24_level_id = ""
		return
	_d24_level_t = 0.0
	_d24_attempt_t = 0.0
	_d24_is_nm = TTState.nightmare
	_d24_ceiling = {}
	_d24_ceiling_node = null
	_d24_tower = null
	_d24_edge_y = 0.0
	_d24_started = false
	_d24_dropped = false
	_d24_trigger_t = -1.0
	_d24_arming_until = -1.0
	_d24_band = {}
	_d24_pits = []
	if player != null and is_instance_valid(player):
		_d24_prev_feet_y = player.feet_pos().y
		_d24_prev_cx = player.global_position.x
	# Collect the hazard dicts.
	for h in (level.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var hd: Dictionary = h
		match str(hd.get("type", "")):
			"descending_ceiling":
				_d24_ceiling = hd
			"ceiling_band":
				_d24_band = hd
	var plat_col := Color(0.067, 0.329, 0.565)
	for p in platforms:
		if p is TTPlatform:
			plat_col = (p as TTPlatform).plat_col
	# L119: the descending-ceiling hazard node (draws the serration
	# teeth) + the runtime tower-mass visual. The tower is a visual
	# TTPlatform (draw-only, no collision shape -- the kill is the
	# head-vs-edge test in _d24_kill_step, D24-RUNTIME-2); it is
	# moved to child index 0 so it draws BEHIND the dash rows.
	# Door 24 fix round (10 Dec 2026): the tower is the gold mass
	# BELOW the live edge -- [x, edge, w, 718-edge] -- NOT above
	# it. The spec (§2.4) measures the tower as a full-height mass
	# x328-946, y0-718, and the sharp frames prove it: at rest
	# (t=106) the column is gold y0-340; at t=125 (edge ~50 in 360)
	# it is blue y0-40 and gold y60+ -- the gold top edge descends
	# and the gold is BELOW it. The old [328,0,618,edge-8] (gold
	# above the edge, hidden at rest) was inverted: the stage-start
	# shot showed no tower and the L119 gold IoU scored 0.000.
	# At rest the edge is y0: the tower is the FULL mass
	# [328,0,618,718] and the teeth band sits at [328,-8,618,8].
	if _d24_level_id == "L119" and not _d24_ceiling.is_empty():
		for h in hazards:
			if h is TTHazard and (h as TTHazard).htype == "descending_ceiling":
				_d24_ceiling_node = h as TTHazard
				break
		# Recheck fix round 1 (V-1): the tower x/width come from the
		# hazard dict (mirrored in nightmare: x 334), never 328/618.
		_d24_tower_x = float(_d24_ceiling.get("x", 328.0))
		_d24_tower_w = float(_d24_ceiling.get("w", 618.0))
		_d24_edge_y = float(_d24_ceiling.get("rest_y", 0.0))
		var tw := TTPlatform.new()
		tw.setup({"kind": "visual", "x": _d24_tower_x, "y": 0, "w": _d24_tower_w, "h": 718}, plat_col, 0.0)
		add_child(tw)
		move_child(tw, 0)
		tw.visible = true
		_d24_tower = tw
		if _d24_ceiling_node != null and is_instance_valid(_d24_ceiling_node):
			_d24_ceiling_node.rect = Rect2(_d24_tower_x, _d24_edge_y - 8.0, _d24_tower_w, 8.0)
			_d24_ceiling_node.queue_redraw()
			# Recheck fix round 2 cycle 2 (SK2-2): the teeth node
			# must sit BEFORE the platforms in tree order (same-z,
			# like the D11 saws in level_builder.gd -- a z of -1
			# would hide it under the opaque bg ColorRect), so the
			# dash rows paint OVER the teeth. The tree-order move
			# alone is a no-op: the hazard setup gives every
			# non-saw/ball hazard z 10, which outranks tree order,
			# so hazard_node.gd setup puts descending_ceiling at
			# z 0 alongside the saws (same fix, same pattern).
			# The official shows an in-band row's dashes
			# unoccluded on the gold below the serrated edge (row
			# 192 at 83-101% while the tips are 1-9 px above its
			# top, 0.94 on g_0076 at tips 188); with the teeth
			# drawn on top they swallowed the row (top core row
			# 24-49%, band total 25-31% at tips 188) because the
			# 16 px tooth pitch phase-aligns with the 16 px dash
			# period and covers the dash centres. The tower
			# visual is already at child 0 for the same reason.
			# Draw-only: physics, the kill test and the
			# hide-line rule are untouched, and rows above the
			# edge are hidden by the rule either way.
			var first_plat := -1
			for i in range(get_child_count()):
				if get_child(i) is TTPlatform:
					first_plat = i
					break
			if first_plat >= 0:
				move_child(_d24_ceiling_node, first_plat)
	# L120: derive the pit kill rects from the interior floor gaps.
	# The floor is the solid rects at the floor top (y574); a gap
	# between two consecutive floor segments is a pit. The kill
	# rect is [pit_x0, 578, pit_w, 140] (D24-RUNTIME-1).
	if _d24_level_id == "L120":
		var floor_segs: Array = []
		for p in (level.get("platforms", []) as Array):
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var pd: Dictionary = p
			if str(pd.get("kind", "")) == "solid" and float(pd.get("y", -1.0)) == 574.0:
				floor_segs.append(Rect2(float(pd.get("x", 0.0)), 574.0, float(pd.get("w", 0.0)), float(pd.get("h", 0.0))))
		floor_segs.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
		for i in range(floor_segs.size() - 1):
			var a: Rect2 = floor_segs[i]
			var b: Rect2 = floor_segs[i + 1]
			var gap0 := a.end.x
			var gap1 := b.position.x
			if gap1 > gap0:
				_d24_pits.append(Rect2(gap0, 578.0, gap1 - gap0, 140.0))
	# Recheck fix round 2 (B2-1): at setup the edge is at rest_y,
	# so every dash row shows (consistency no-op today; protects
	# any future rest_y change).
	_d24_apply_dash_visibility()
	_d24_publish()


func _d24_publish() -> void:
	d24_ceiling_edge_y = _d24_edge_y
	d24_ceiling_started = _d24_started
	d24_level_t = _d24_level_t


# Door 24 recheck fix round 2 (B2-1, 10 Dec 2026): hide the L119
# dash rows the descended ceiling has passed. The official shows
# exactly 0 dash px on rows strictly above the teeth-tips edge
# (pass 2: 14 fresh frames + a 340-frame sweep); the shipped game
# drew every row at every edge. Rev. 3.4 (SK2-2, fix round 2 cycle
# 2): the hide-line is the TEETH TIPS, not the solid line -- a row
# hides when its band top is above the tips (row_top < edge - 8);
# the row stays visible while the tips are still above its top, and
# hides once the tips pass its top. (The cycle-1 rule hid at the
# solid line, ~20 px / ~0.85 s too early per row: the official keeps
# row 192 at 83-101% while the tips are 1-9 px above its top and
# hides it only at tips >= 204; row 144 full to tips 144, 0 at tips
# >= 158.) The hide-line alone is not enough: the teeth node must
# also draw BEHIND the dash rows (moved before the platforms in
# set_d24_extras, same pattern as the tower at child 0 and the D11
# saws) -- with the teeth on top they occluded the visible in-band
# row's dashes (top core row 24-49%, band total 25-31% at tips 188,
# vs the official's 0.94), because the 16 px tooth pitch
# phase-aligns with the 16 px dash period and covers the dash
# centres. Render-only: visibility never touches the collision shape
# (a hidden platform disables its shape explicitly -- see
# platform_node.gd -- and this helper does not), so the O1
# one-way bbox is unchanged. A hidden row can never be landed on
# by a living hero inside the tower: the kill test fires when the
# head crosses the edge, 32 px before the edge reaches the feet
# of a hero standing on that row. Guarded to L119: the D23 dash
# rows (L114) share the kind and must never hide -- there is no
# ceiling there (_d24_level_id is "" on L114).
#
# Door 24 recheck fix round 3 (SK4-1, 10 Dec 2026): the hide-line
# above is now the END of a fade, not the step itself. The official
# fades each dash row 1.0 -> 0 over teeth-tips R..R+10 (pass-3
# Skeptic, 150 frames @25 fps, rows 144/192/240: 1.00 at tips <= R,
# ~0.35-0.45 at R+4, ~0.31-0.33 at R+8, 0 at R+10..12); the shipped
# game stepped 100% -> 0% at tips = R. The fade is a per-pixel
# dither of the dash draw (platform_node.gd d24_fade): a uniform
# alpha cannot reproduce the measured fractions -- the dash colour
# #274869 blended over the blue bg #27498D stays inside the
# dash-colour tolerance (tol 25) until alpha ~0.31 and then steps
# to 0, while the official reads ~0.40 at R+4. The row hides only
# once the fade reaches 0 (tips >= R+10); endpoints unchanged
# (full while the tips are above the top, 0 at tips >= R+12).
# The fade curve below is piecewise-linear through the official's
# measured anchors; the old SK2-2 "H -> 0.00" expectation is
# superseded by this curve for 0 < d < 10 (see DESIGN-SPEC rev. 3.5).
func _d24_dash_fade(d: float) -> float:
	if d <= 0.0:
		return 1.0
	if d >= 10.0:
		return 0.0
	# Anchors: (0, 1.00) (2, 0.70) (4, 0.40) (8, 0.32) (10, 0.00).
	# d=2 is the single in-bucket frame at d~1 (peak row 0.69).
	if d < 2.0:
		return 1.0 - 0.15 * d
	if d < 4.0:
		return 0.70 - 0.15 * (d - 2.0)
	if d < 8.0:
		return 0.40 - 0.02 * (d - 4.0)
	return 0.32 - 0.16 * (d - 8.0)


func _d24_apply_dash_visibility() -> void:
	if _d24_level_id != "L119":
		return
	var tips := _d24_edge_y - 8.0
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).kind == "dash_row":
			var plat := p as TTPlatform
			# d = teeth tips past the row top (px, 720-space).
			# SK4-1: fade over d = 0..10, hide once the fade is 0.
			var fade := _d24_dash_fade(tips - plat.rect.position.y)
			plat.visible = fade > 0.0
			if not is_equal_approx(plat.d24_fade, fade):
				plat.d24_fade = fade
				plat.queue_redraw()


# Door 24 recheck fix round 2 (SK2-1, 10 Dec 2026): the ceiling
# descent, split out of _d24_step so it can also run while the
# hero is gone (death hold / the 0.9 s win-delay window). Body
# unchanged: rate from the hazard dict, edge capped at y528, the
# tower visual shrinks to below the edge, the teeth node follows.
func _d24_descend(delta: float) -> void:
	# Descend the edge (rate from the hazard dict; nightmare.gd
	# mirrors the field to 37 px/s, so this code is mode-agnostic).
	# The edge stops at y528 (the nominal travel-zone bottom).
	if _d24_started:
		var rate := float(_d24_ceiling.get("rate_px_s", 24.0))
		_d24_edge_y = minf(_d24_edge_y + rate * delta, 528.0)
		d24_ceiling_edge_y = _d24_edge_y
		if _d24_tower != null and is_instance_valid(_d24_tower):
			# Gold BELOW the edge, down to y718 (the tower's bottom).
			# At edge 528 the tower is [x,528,w,190]; at rest
			# (edge 0) it is the full [x,0,w,718]. x/w are the
			# derived _d24_tower_x/_d24_tower_w (V-1), never 328/618.
			_d24_tower.visible = true
			_d24_tower.set_live_rect(Rect2(_d24_tower_x, _d24_edge_y, _d24_tower_w, 718.0 - _d24_edge_y))
		if _d24_ceiling_node != null and is_instance_valid(_d24_ceiling_node):
			_d24_ceiling_node.rect = Rect2(_d24_tower_x, _d24_edge_y - 8.0, _d24_tower_w, 8.0)
			_d24_ceiling_node.queue_redraw()


func _d24_step(delta: float) -> void:
	if _d24_level_id == "":
		return
	if dead or level_completed:
		# Door 24 recheck fix round 2 (SK2-1): the ceiling keeps
		# descending while the hero is gone -- the official
		# descends ~20 px in the post-win window (edge 256 at the
		# win -> 276 ~0.9 s later, at the 24 px/s rate). Only the
		# descent + dash-row visibility run here: no trigger
		# arming (it needs a live hero), no kill test (it guards
		# dead/completed itself), no publish.
		_d24_descend(delta)
		_d24_apply_dash_visibility()
		return
	# L119 trigger conjunction (DESIGN-SPEC rev. 3 §6.4, MODEL):
	# the ceiling starts only after the hero has dropped below the
	# top row (feet >= 191, see the latch note below) AND then
	# first reaches cx >= 820, plus the arming lag (0.45 s, mid of
	# the 0.2-0.7 s range, D24-RUNTIME-3). The trigger cx is
	# mirrored in nightmare (1280 - 820 = 460).
	if _d24_level_id == "L119" and not _d24_started:
		var feet := player.feet_pos().y
		var cx := player.global_position.x
		# Door 24 fix round cycle 1 (10 Dec 2026, F1): latch at
		# feet >= 191.0, NOT 192.0. The hero's feet rest at 191.9
		# on the y192 one-way row (the one-way collision rests him
		# 0.1 px above the row top), so feet >= 192.0 never fired
		# on the row-2 landing and the ceiling only started when
		# he fell past y192 mid-air (Verifier v_trig1_probe /
		# v_l119_trace mode A; Skeptic feet 191.925). Safe: on
		# the top row feet read 143.9, so nothing latches early.
		if not _d24_dropped and feet >= 191.0:
			_d24_dropped = true
		if _d24_dropped and _d24_trigger_t < 0.0:
			var trig_cx := 460.0 if _d24_is_nm else 820.0
			# Door 24 D24 fix round (10 Dec 2026): the trigger is
			# direction-aware -- normal mode reaches the FAR RIGHT
			# (cx >= 820), nightmare mirrors it to the FAR LEFT
			# (cx <= 460). The old `cx >= trig_cx` fired in NM as
			# soon as the hero dropped (he drops at cx~900 >= 460),
			# starting the ceiling ~2-3 s early (G11 caught it:
			# trigger cx 579.2, not <= 460).
			if (_d24_is_nm and cx <= trig_cx) or (not _d24_is_nm and cx >= trig_cx):
				_d24_trigger_t = _d24_level_t
				_d24_arming_until = _d24_level_t + 0.45
		if _d24_trigger_t >= 0.0 and _d24_level_t >= _d24_arming_until:
			_d24_started = true
			d24_ceiling_started = true
	_d24_descend(delta)
	_d24_apply_dash_visibility()
	_d24_kill_step()
	if dead:
		return
	_d24_publish()


func _d24_kill_step() -> void:
	if dead or level_completed:
		return
	# D24-RUNTIME-1: the JUMPING-POSE head (feet - 32 px, the video
	# tracker's bbox top), not the collision head (feet - 39 px).
	var head32 := player.feet_pos().y - 32.0
	# L119 descending ceiling: the head crossing the live edge
	# (teeth tips) dies. The tower spans x..x+w from the derived
	# _d24_tower_x/_d24_tower_w (V-1: 328-946 normal, 334-952
	# nightmare); outside it the ceiling cannot touch the hero.
	if _d24_level_id == "L119" and _d24_started:
		var cx := player.global_position.x
		if cx >= _d24_tower_x and cx <= _d24_tower_x + _d24_tower_w and head32 < _d24_edge_y:
			_die()
			return
	# L120 ceiling band (full-width, y100-140): the head crossing
	# y140 dies. Safe apex feet 172-176 give head 140-144.
	if _d24_level_id == "L120":
		if head32 < 140.0:
			_die()
			return
		# Pits: death when the hero rect overlaps a pit kill rect
		# (feet > 578 inside a floor gap).
		var prect := player.player_rect()
		for pr in _d24_pits:
			var pit: Rect2 = pr
			if prect.intersects(pit):
				_die()
				return


func _d24_reset() -> void:
	# The absolute level clock NEVER resets; only the attempt
	# clock + attempt state reset here. The ceiling resets on
	# death (reset_on_death): the edge returns to rest_y and the
	# trigger re-arms. Runs in _retry after _d23_reset.
	_d24_attempt_t = 0.0
	_d24_prev_feet_y = 0.0
	_d24_started = false
	_d24_dropped = false
	_d24_trigger_t = -1.0
	_d24_arming_until = -1.0
	_d24_edge_y = float(_d24_ceiling.get("rest_y", 0.0)) if not _d24_ceiling.is_empty() else 0.0
	if _d24_tower != null and is_instance_valid(_d24_tower):
		_d24_tower.visible = true
		_d24_tower.set_live_rect(Rect2(_d24_tower_x, 0.0, _d24_tower_w, 718.0))
	if _d24_ceiling_node != null and is_instance_valid(_d24_ceiling_node):
		_d24_ceiling_node.rect = Rect2(_d24_tower_x, _d24_edge_y - 8.0, _d24_tower_w, 8.0)
		_d24_ceiling_node.queue_redraw()
	# Recheck fix round 2 (B2-1): the edge is back at rest_y, so
	# every dash row shows again.
	_d24_apply_dash_visibility()
	_d24_publish()


# Door 25 D25 (11 Dec 2026): Updown extras (L121-L125 only).
# L123: the moving gap (two builder-split segment nodes).
# L124: the pit segment, the sliding door (the DOOR node slides),
# the runtime-driven right wall; the left wall is a plain oneway
# mover (published here for the G4b probe). L125: the pop-up block
# + the dashed square (law in platform_node.gd). L121/L122 need
# no runtime state.
func set_d25_extras(level: Dictionary) -> void:
	_d25_level_id = str(level.get("id", ""))
	if _d25_level_id not in ["L121", "L122", "L123", "L124", "L125"]:
		_d25_level_id = ""
		return
	_d25_level_t = 0.0
	_d25_attempt_t = 0.0
	_d25_is_nm = TTState.nightmare
	_d25_gap = {}
	_d25_gap_left = null
	_d25_gap_right = null
	_d25_gap_x = 0.0
	_d25_pit = {}
	_d25_pit_node = null
	_d25_pit_state = 0
	_d25_pit_t = -1.0
	_d25_door = {}
	_d25_door_trigger_t = -1.0
	_d25_door_rest_cx = 0.0
	_d25_door_moved_cx = 0.0
	_d25_door_base_y = 0.0
	_d25_rwall = {}
	_d25_rwall_node = null
	_d25_rwall_trigger_t = -1.0
	_d25_rwall_moving = false
	_d25_lwall_node = null
	_d25_pop = {}
	_d25_pop_node = null
	_d25_pop_state = 0
	_d25_pop_t = -1.0
	_d25_pop_in_zone = false
	_d25_square_node = null
	# Collect the D25 data dicts (already mirrored by nightmare.gd).
	for p in (level.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = p
		match str(pd.get("kind", "")):
			"moving_gap":
				_d25_gap = pd
			"pit_segment":
				_d25_pit = pd
			"sliding_door":
				_d25_door = pd
			"popup_block":
				_d25_pop = pd
			# Fix round (11 Dec 2026, DATA-19): the L124 right
			# wall solid carries trigger_x / trigger_delay /
			# speed / stop_x in levels.json and nightmare.gd
			# already mirrors them (stop_x as a left edge,
			# speed x1.54), but this loop never collected it, so
			# _d25_rwall stayed {} and the wall never moved
			# (G13 right-wall speed read 0.0). The node loop
			# below already matches the same 580-wide solid.
			"solid":
				if _d25_level_id == "L124" and float(pd.get("w", 0.0)) == 580.0 and float(pd.get("h", 0.0)) == 576.0:
					_d25_rwall = pd
	# Find the runtime-driven nodes (by kind; the right wall is the
	# only 580-wide solid in L124, so it is matched by size).
	var _gap_nodes: Array = []
	for p in platforms:
		if not (p is TTPlatform):
			continue
		var pn := p as TTPlatform
		match pn.kind:
			"moving_gap":
				_gap_nodes.append(pn)
			"pit_segment":
				_d25_pit_node = pn
			"popup_block":
				_d25_pop_node = pn
			"moving":
				if _d25_level_id == "L124":
					_d25_lwall_node = pn
			"dashed":
				if _d25_level_id == "L125":
					_d25_square_node = pn
			"solid":
				if _d25_level_id == "L124" and pn.rect.size == Vector2(580.0, 576.0):
					_d25_rwall_node = pn
	_gap_nodes.sort_custom(func(a: TTPlatform, b: TTPlatform) -> bool: return a.rect.position.x < b.rect.position.x)
	if _gap_nodes.size() == 2:
		_d25_gap_left = _gap_nodes[0]
		_d25_gap_right = _gap_nodes[1]
	# L123: the gap starts at gap_x0.
	if not _d25_gap.is_empty():
		_d25_gap_x = float(_d25_gap.get("gap_x0", 40.0))
	# L124: the sliding-door rest/moved centres (the level door dict
	# is the rest centre; the moved rect centre is the target).
	if not _d25_door.is_empty() and door != null and is_instance_valid(door):
		_d25_door_rest_cx = door.centre.x
		_d25_door_base_y = door.centre.y
		var _mr: Array = _d25_door.get("moved_rect", [])
		if _mr.size() == 4:
			_d25_door_moved_cx = float(_mr[0]) + float(_mr[2]) * 0.5
	_d25_publish()


func _d25_publish() -> void:
	d25_level_t = _d25_level_t
	d25_attempt_t = _d25_attempt_t
	d25_gap_x = _d25_gap_x
	if door != null and is_instance_valid(door):
		d25_door_cx = door.centre.x
	if _d25_lwall_node != null and is_instance_valid(_d25_lwall_node):
		var _lr := _d25_lwall_node.live_rect()
		d25_lwall_x = _lr.end.x if not _d25_is_nm else _lr.position.x
	if _d25_rwall_node != null and is_instance_valid(_d25_rwall_node):
		var _rr := _d25_rwall_node.live_rect()
		d25_rwall_x = _rr.position.x if not _d25_is_nm else _rr.end.x
	if _d25_square_node != null and is_instance_valid(_d25_square_node):
		d25_square_solid = _d25_square_node.solid_now


func _d25_step(delta: float) -> void:
	if _d25_level_id == "":
		return
	if dead or level_completed:
		return
	if player == null or not is_instance_valid(player):
		return
	var feet := player.feet_pos().y
	var cx := player.global_position.x
	# L123 moving gap: gap_x(t) = gap_x0 + speed * max(0,
	# attempt_t - 0.3), clamped so the band is fully solid once the
	# gap leaves the frame (normal: gap_x <= 1280; nightmare: the
	# speed is negative and the gap leaves left, gap_x >= -gap_w).
	# Constant speed is the spec's MODEL approximation (R2).
	if not _d25_gap.is_empty() and _d25_gap_left != null and _d25_gap_right != null:
		var _gx0 := float(_d25_gap.get("gap_x0", 40.0))
		var _gsp := float(_d25_gap.get("speed", 84.0))
		var _gw := float(_d25_gap.get("gap_w", 48.0))
		var _band := Rect2(float(_d25_gap.get("x", 0.0)), float(_d25_gap.get("y", 482.0)), float(_d25_gap.get("w", 1280.0)), float(_d25_gap.get("h", 116.0)))
		_d25_gap_x = _gx0 + _gsp * maxf(0.0, _d25_attempt_t - 0.3)
		if _gsp >= 0.0:
			_d25_gap_x = minf(_d25_gap_x, _band.end.x)
		else:
			_d25_gap_x = maxf(_d25_gap_x, _band.position.x - _gw)
		var _lw := _d25_gap_x - _band.position.x
		var _rx := _d25_gap_x + _gw
		var _rw := _band.end.x - _rx
		if _lw <= 0.0:
			_d25_gap_left.visible = false
			_d25_gap_left.set_collision_disabled(true)
			_d25_gap_right.visible = true
			_d25_gap_right.set_collision_disabled(false)
			_d25_gap_right.set_live_rect(_band)
		elif _rw <= 0.0:
			_d25_gap_right.visible = false
			_d25_gap_right.set_collision_disabled(true)
			_d25_gap_left.visible = true
			_d25_gap_left.set_collision_disabled(false)
			_d25_gap_left.set_live_rect(_band)
		else:
			_d25_gap_left.visible = true
			_d25_gap_left.set_collision_disabled(false)
			_d25_gap_left.set_live_rect(Rect2(_band.position.x, _band.position.y, _lw, _band.size.y))
			_d25_gap_right.visible = true
			_d25_gap_right.set_collision_disabled(false)
			_d25_gap_right.set_live_rect(Rect2(_rx, _band.position.y, _rw, _band.size.y))
	# L124 pit segment: trigger = airborne + cx in the shaft + feet
	# >= 430. The cycle runs on the LEVEL clock: slide out over
	# slide_out_s, hold until 0.83 s after the trigger (mid of the
	# measured 0.80-0.86 s trigger-to-return-start window), slide
	# back to merged at return_s (1.15 s, MEASURED).
	if not _d25_pit.is_empty() and _d25_pit_node != null and is_instance_valid(_d25_pit_node):
		var _ptrig: Dictionary = _d25_pit.get("trigger", {})
		var _shaft: Array = _ptrig.get("shaft_x", [660.0, 708.0])
		var _feet_min := float(_ptrig.get("feet_min", 430.0))
		var _rest := _d25_pit_node.rect
		var _dx := float(_d25_pit.get("slide_dx", 48.0))
		var _out := float(_d25_pit.get("slide_out_s", 0.13))
		var _ret := float(_d25_pit.get("return_s", 1.15))
		var _hold_end := 0.83
		if _d25_pit_state == 0:
			var _airborne := not player.is_on_floor()
			if _airborne and cx >= float(_shaft[0]) and cx <= float(_shaft[1]) and feet >= _feet_min:
				_d25_pit_state = 1
				_d25_pit_t = _d25_level_t
		if _d25_pit_state != 0:
			var _pt := _d25_level_t - _d25_pit_t
			var _off := 0.0
			if _pt < _out:
				_off = _dx * (_pt / _out)
			elif _pt < _hold_end:
				_off = _dx
			elif _pt < _ret:
				_off = _dx * (1.0 - (_pt - _hold_end) / maxf(0.01, _ret - _hold_end))
			else:
				_d25_pit_state = 0
				_d25_pit_t = -1.0
			if _d25_pit_state != 0:
				_d25_pit_node.set_live_rect(Rect2(_rest.position.x + _off, _rest.position.y, _rest.size.x, _rest.size.y))
			else:
				_d25_pit_node.set_live_rect(_rest)
			d25_pit_open = _d25_pit_state != 0 and _off >= _dx * 0.99
		else:
			d25_pit_open = false
	# L124 sliding door: starts trigger_delay (0.44 s) after hero-x
	# crosses trigger_x, slides at speed (240 px/s) from the rest
	# centre to the moved centre. Teleports back on death (reset).
	if not _d25_door.is_empty() and door != null and is_instance_valid(door):
		var _trig_x := float(_d25_door.get("trigger_x", 1100.0))
		var _trig_d := float(_d25_door.get("trigger_delay", 0.44))
		var _spd := float(_d25_door.get("speed", 240.0))
		var _crossed := cx >= _trig_x if not _d25_is_nm else cx <= _trig_x
		if _d25_door_trigger_t < 0.0 and _crossed:
			_d25_door_trigger_t = _d25_level_t
		if _d25_door_trigger_t >= 0.0:
			var _dt := _d25_level_t - _d25_door_trigger_t - _trig_d
			if _dt > 0.0:
				var _dist := absf(_d25_door_moved_cx - _d25_door_rest_cx)
				var _frac := clampf(_dt * _spd / maxf(1.0, _dist), 0.0, 1.0)
				var _ncx := _d25_door_rest_cx + (_d25_door_moved_cx - _d25_door_rest_cx) * _frac
				door.set_live_centre(Vector2(_ncx, _d25_door_base_y))
				d25_door_moved = _frac >= 1.0
	# L124 right wall: starts trigger_delay (2.0 s) after hero-x
	# crosses trigger_x, slides at speed (120 px/s) until its left
	# edge reaches stop_x. Teleports back on death (reset).
	if not _d25_rwall.is_empty() and _d25_rwall_node != null and is_instance_valid(_d25_rwall_node):
		var _rtrig_x := float(_d25_rwall.get("trigger_x", 1100.0))
		var _rtrig_d := float(_d25_rwall.get("trigger_delay", 2.0))
		var _rspd := float(_d25_rwall.get("speed", 120.0))
		var _stop := float(_d25_rwall.get("stop_x", 700.0))
		var _rcrossed := cx >= _rtrig_x if not _d25_is_nm else cx <= _rtrig_x
		if _d25_rwall_trigger_t < 0.0 and _rcrossed:
			_d25_rwall_trigger_t = _d25_level_t
			_d25_rwall_moving = true
		if _d25_rwall_trigger_t >= 0.0:
			var _rdt := _d25_level_t - _d25_rwall_trigger_t - _rtrig_d
			if _rdt > 0.0:
				var _rest_r := _d25_rwall_node.rect
				var _dir := -1.0 if _rest_r.position.x > _stop else 1.0
				var _nx := _rest_r.position.x + _dir * _rspd * _rdt
				if _dir < 0.0:
					_nx = maxf(_nx, _stop)
				else:
					_nx = minf(_nx, _stop)
				_d25_rwall_node.set_live_rect(Rect2(_nx, _rest_r.position.y, _rest_r.size.x, _rest_r.size.y))
	# L125 pop-up block: edge-triggered when the hero stands on the
	# centre bar in the trigger zone (cx >= cx_min on the bar's right
	# end; mirrored in nightmare). After trigger_delay (0.44 s) it
	# rises pop_h (48 px), holds hold_time (0.2 s), sinks over
	# sink_time (0.17 s). Re-arms only when the hero leaves the zone.
	if not _d25_pop.is_empty() and _d25_pop_node != null and is_instance_valid(_d25_pop_node):
		var _trig: Dictionary = _d25_pop.get("trigger", {})
		var _cx_min := float(_trig.get("cx_min", 700.0))
		var _pdelay := float(_d25_pop.get("trigger_delay", 0.44))
		var _pop_h := float(_d25_pop.get("pop_h", 48.0))
		var _hold := float(_d25_pop.get("hold_time", 0.2))
		var _sink := float(_d25_pop.get("sink_time", 0.17))
		var _prest := _d25_pop_node.rect
		var _in_zone := false
		if player.is_on_floor() and feet >= 328.0 and feet <= 352.0:
			if _d25_is_nm:
				_in_zone = cx >= _prest.position.x and cx <= _cx_min
			else:
				_in_zone = cx >= _cx_min and cx <= _prest.end.x
		if _d25_pop_state == 0:
			if _in_zone and not _d25_pop_in_zone:
				_d25_pop_state = 1
				_d25_pop_t = _d25_level_t
		_d25_pop_in_zone = _in_zone
		if _d25_pop_state == 1 and _d25_level_t - _d25_pop_t >= _pdelay:
			_d25_pop_state = 2
			_d25_pop_t = _d25_level_t
			_d25_pop_node.set_live_rect(Rect2(_prest.position.x, _prest.position.y - _pop_h, _prest.size.x, _prest.size.y))
		elif _d25_pop_state == 2 and _d25_level_t - _d25_pop_t >= _hold:
			_d25_pop_state = 3
			_d25_pop_t = _d25_level_t
		elif _d25_pop_state == 3:
			var _st := _d25_level_t - _d25_pop_t
			if _st >= _sink:
				_d25_pop_state = 0
				_d25_pop_t = -1.0
				_d25_pop_node.set_live_rect(_prest)
			else:
				var _up := _pop_h * (1.0 - _st / _sink)
				_d25_pop_node.set_live_rect(Rect2(_prest.position.x, _prest.position.y - _up, _prest.size.x, _prest.size.y))
		d25_pop_up = _d25_pop_state == 2
	_d25_publish()


func _d25_reset() -> void:
	# The absolute level clock NEVER resets; only the attempt clock
	# + attempt state reset here. The L123 gap restarts at gap_x0;
	# the L124 door + right wall teleport back to rest; the L124 pit
	# + L125 pop-up reset to closed/rest (their nodes already snap
	# to rest in reset_state; the state machines reset here). The
	# pit's level-clock cycle is NOT restarted by death in the
	# official, but the return (1.15 s) always completes inside the
	# ~3 s death blank, so the pit is closed at respawn either way.
	# Runs in _retry after _d24_reset().
	_d25_attempt_t = 0.0
	_d25_gap_x = float(_d25_gap.get("gap_x0", 40.0)) if not _d25_gap.is_empty() else 0.0
	if _d25_gap_left != null and is_instance_valid(_d25_gap_left):
		_d25_gap_left.visible = true
		_d25_gap_left.set_collision_disabled(false)
	if _d25_gap_right != null and is_instance_valid(_d25_gap_right):
		_d25_gap_right.visible = true
		_d25_gap_right.set_collision_disabled(false)
	_d25_pit_state = 0
	_d25_pit_t = -1.0
	d25_pit_open = false
	_d25_door_trigger_t = -1.0
	d25_door_moved = false
	if door != null and is_instance_valid(door) and not _d25_door.is_empty():
		door.set_live_centre(Vector2(_d25_door_rest_cx, _d25_door_base_y))
	_d25_rwall_trigger_t = -1.0
	_d25_rwall_moving = false
	_d25_pop_state = 0
	_d25_pop_t = -1.0
	_d25_pop_in_zone = false
	d25_pop_up = false
	_d25_publish()

# Door 26 D26 (11 Dec 2026): the L127 win gate. The L127 door
# needs a JUMP entry (spec §3.3): walking into the slot is a fall
# (rise) death, not a win. The armed flag is set by the player's
# invert jump and cleared on landing (in _d26_step). Every other
# D26 door (and every non-D26 level) wins on plain overlap.
func _d26_win_ok() -> bool:
	if _d26_level_id == "":
		return true
	if _d26_level_id == "L127":
		return player != null and is_instance_valid(player) and player.d26_jump_armed
	return true


func set_d26_extras(level: Dictionary) -> void:
	_d26_level_id = str(level.get("id", ""))
	if _d26_level_id not in ["L126", "L127", "L128", "L129", "L130"]:
		_d26_level_id = ""
		return
	_d26_level_t = 0.0
	_d26_attempt_t = 0.0
	_d26_is_nm = TTState.nightmare
	_d26_flee = {}
	_d26_bar_segs = []
	_d26_bar_rest = []
	_d26_gap_state = [0, 0, 0]
	_d26_gap_t = [-1.0, -1.0, -1.0]
	_d26_gap_b_stage = 0
	_d26_gap_b_stage2_t = -1.0
	_d26_gap_b_stage2_from = 0.0
	_d26_gap_a_shifted = false
	_d26_gap_a_shift_t = -1.0
	_d26_door_state = 0
	_d26_door_t = -1.0
	_d26_door_home_cx = 0.0
	_d26_door_other_cx = 0.0
	_d26_door_base_y = 0.0
	_d26_flee_dir = 1.0
	_d26_l127_band = null
	_d26_l127_rise_armed = false
	_d26_l127_rise_x = 516.0
	_d26_teeth = []
	_d26_teeth_state = []
	_d26_teeth_t = []
	_d26_teeth_in_zone = []
	_d26_teeth128 = []
	_d26_slot = {}
	_d26_slot_idx = 0
	_d26_slot_sliding = false
	_d26_slot_t = -1.0
	_d26_slot_from_cx = 0.0
	_d26_slot_to_cx = 0.0
	_d26_l130_left_bar3 = false
	_d26_l130_on_bar3 = false
	_d26_l130_bar3_lo = 1048.0
	_d26_l130_bar3_hi = 1140.0
	_d26_l130_pillars = []
	_d26_l130_p1_x = 0.0
	_d26_l130_p2_phase = 0
	_d26_l130_p2_t = -1.0
	_d26_l130_p2_prev_feet = 999.0
	_d26_warp = {}
	_d26_warp_active = false
	_d26_warp_t = 0.0
	_d26_warp_exit = Vector2.ZERO
	# The spirals persist across deaths (spec §3.6) -- never reset
	# here or in _d26_reset; only a fresh build clears them.
	_d26_spirals = []
	# Collect the D26 hazard dicts (already mirrored by nightmare.gd).
	for h in (level.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var hd: Dictionary = h
		match str(hd.get("type", "")):
			"fleeing_door":
				_d26_flee = hd
			"slot_door":
				_d26_slot = hd
			"warp_zone":
				_d26_warp = hd
	# Find the runtime-driven nodes.
	if _d26_level_id == "L126":
		var _segs: Array = []
		for p in platforms:
			if p is TTPlatform:
				var pn := p as TTPlatform
				if pn.kind == "solid" and pn.rect.position.y == 292.0 and pn.rect.size.y == 138.0:
					_segs.append(pn)
		_segs.sort_custom(func(a: TTPlatform, b: TTPlatform) -> bool: return a.rect.position.x < b.rect.position.x)
		_d26_bar_segs = _segs
		_d26_bar_rest = []
		for pn2 in _segs:
			_d26_bar_rest.append((pn2 as TTPlatform).rect)
		# The door starts at the first dwell (the level door dict).
		if door != null and is_instance_valid(door):
			_d26_door_home_cx = door.centre.x
			_d26_door_base_y = door.centre.y
		if not _d26_flee.is_empty():
			var _dw: Array = _d26_flee.get("dwells", [])
			if _dw.size() == 2:
				var _d0: Dictionary = _dw[0]
				var _d1: Dictionary = _dw[1]
				_d26_door_other_cx = float(_d1.get("x", 0.0)) + float(_d1.get("w", 36.0)) * 0.5
		# Gaps start CLOSED (the bar is continuous at spawn; the
		# shipped segments are the open state -- §6.1).
		_d26_apply_bar()
	if _d26_level_id == "L127":
		for p in platforms:
			if p is TTPlatform:
				var pn3 := p as TTPlatform
				# Fix round cycle 1: match by y/size, not the exact
				# normal-mode rect -- the mirrored band is
				# [332,320,572,16] and the old exact match left
				# _d26_l127_band null in nightmare (no rise at all).
				if pn3.kind == "solid" and pn3.rect.position.y == 320.0 and pn3.rect.size == Vector2(572.0, 16.0):
					_d26_l127_band = pn3
					# Rise boundary = band left edge + 140 px in
					# normal mode, band right edge - 140 px in
					# nightmare (516 / 764).
					_d26_l127_rise_x = pn3.rect.position.x + 140.0 if not _d26_is_nm else pn3.rect.end.x - 140.0
		for h in hazards:
			if h is TTHazard:
				var hn := h as TTHazard
				if hn.htype == "spikes" and hn.popup_mode == "proximity":
					_d26_teeth.append(hn)
					hn.set_retracted(true)
		_d26_teeth_state = []
		_d26_teeth_t = []
		_d26_teeth_in_zone = []
		for _i in range(_d26_teeth.size()):
			_d26_teeth_state.append(0)
			_d26_teeth_t.append(-1.0)
			_d26_teeth_in_zone.append(false)
	if _d26_level_id == "L128":
		for h in hazards:
			if h is TTHazard:
				var hn2 := h as TTHazard
				if hn2.htype == "spikes" and hn2.popup_mode == "periodic":
					_d26_teeth128.append(hn2)
	if _d26_level_id == "L129" or _d26_level_id == "L130":
		if door != null and is_instance_valid(door):
			_d26_door_home_cx = door.centre.x
			_d26_door_base_y = door.centre.y
	if _d26_level_id == "L130":
		# Fix round cycle 1: bar 3 = the y388 bar nearest the
		# door's home centre (normal [1048,1140], nightmare
		# [140,232]). Derived from the (mirrored) level data.
		var _best := 1e9
		for p in platforms:
			if p is TTPlatform:
				var pn4 := p as TTPlatform
				if pn4.kind == "solid" and pn4.rect.position.y == 388.0:
					var _dc: float = absf(pn4.rect.get_center().x - _d26_door_home_cx)
					if _dc < _best:
						_best = _dc
						_d26_l130_bar3_lo = pn4.rect.position.x
						_d26_l130_bar3_hi = pn4.rect.end.x
		# Door 26 recheck fix round 1 (S1, DATA-18): collect the
		# pillars -- the solid platforms carrying `pillar_motion`
		# (p1 latch, p2 excursion; p3 has none and is never
		# collected), sorted by x. The data rect IS the home rect
		# (D26-13), so p1 starts at its home_x.
		var _pls: Array = []
		for p in platforms:
			if p is TTPlatform:
				var pn5 := p as TTPlatform
				if pn5.kind == "solid" and not (pn5.pillar_motion as Dictionary).is_empty():
					_pls.append(pn5)
		_pls.sort_custom(func(a: TTPlatform, b: TTPlatform) -> bool: return a.rect.position.x < b.rect.position.x)
		# Door 26 recheck fix round 1, CYCLE 2 (S1): order by
		# pillar_motion KIND (latch first), not by x -- nightmare
		# mirrors x, so the x-order flips (p2's mirror at 622
		# sorts before p1's mirror at 910) and every consumer
		# below assumes pillars[0] = p1 (latch) and pillars[1]
		# = p2 (excursion). In NM the latch drove p2's mirror
		# and the excursion drove p1's mirror (which never
		# fired -- cycle-1 trace: NM p1 mirror never left 910).
		for _li in range(_pls.size()):
			if str(((_pls[_li] as TTPlatform).pillar_motion as Dictionary).get("kind", "")) == "latch":
				var _lp: TTPlatform = _pls[_li]
				_pls.remove_at(_li)
				_pls.push_front(_lp)
				break
		_d26_l130_pillars = _pls
		if _d26_l130_pillars.size() >= 1:
			var _pm1: Dictionary = (_d26_l130_pillars[0] as TTPlatform).pillar_motion
			_d26_l130_p1_x = float(_pm1.get("home_x", 0.0))
	_d26_publish()


# Fix round cycle 1: seconds until a periodic teeth strip's next
# state change, from the hazard's own clock (phase = absolute first
# pop time, mirroring hazard_node.gd popup_up()). The driver waits
# for a fresh retraction before entering a strip.
func _d26_teeth128_remain(hn: TTHazard) -> float:
	if hn.period <= 0.0:
		return 99.0
	var el: float = hn.elapsed
	if el < hn.phase:
		return hn.phase - el
	var t: float = fposmod(el - hn.phase, hn.period)
	if t < hn.on_time:
		return hn.on_time - t
	return hn.period - t


func _d26_publish() -> void:
	d26_level_t = _d26_level_t
	d26_attempt_t = _d26_attempt_t
	d26_is_nm = _d26_is_nm
	if door != null and is_instance_valid(door):
		d26_door_cx = door.centre.x
	d26_flee_state = _d26_door_state
	d26_slot_idx = _d26_slot_idx
	d26_slot_sliding = _d26_slot_sliding
	d26_gap_a = _d26_gap_live(0)
	d26_gap_b = _d26_gap_live(1)
	d26_gap_c = _d26_gap_live(2)
	d26_teeth_up = []
	for hn in _d26_teeth:
		var _h := hn as TTHazard
		d26_teeth_up.append(_d26_teeth_state[_d26_teeth.find(hn)] == 1 if _d26_teeth.has(hn) else false)
	for hn2 in _d26_teeth128:
		d26_teeth_up.append((hn2 as TTHazard).popup_up())
	d26_teeth_remain = []
	for hn3 in _d26_teeth128:
		d26_teeth_remain.append(_d26_teeth128_remain(hn3 as TTHazard))
	d26_warp_active = _d26_warp_active
	d26_spirals = _d26_spirals.duplicate()
	d26_l127_rise_armed = _d26_l127_rise_armed


# Live gap interval [left, right] for gap i (0=A, 1=B, 2=C).
# Closed = the meeting point twice ([x, x]); open = the shipped
# interval. The shift moves gap A's interval (MODEL, §3.4).
# Sorted index of gap identity i (0=A, 1=B, 2=C): the gaps are
# sorted left-to-right, so in nightmare the identities mirror
# (A is the rightmost gap, C the leftmost).
func _d26_gap_sorted(i: int) -> int:
	return i if not _d26_is_nm else 2 - i


func _d26_gap_live(i: int) -> Array:
	# Door 26 recheck fix round 1 (F6/F7): the TRUE live interval
	# -- the left segment's live right edge to the right
	# segment's live left edge (what _d26_apply_bar rendered).
	# Closed = the meeting point twice; open = the shipped
	# interval; stage-1 = the half-gap; the shift moves gap A's
	# interval (MODEL, §3.4) -- the live rects already carry it,
	# so no special case is needed here.
	if _d26_bar_rest.size() != 4 or _d26_bar_segs.size() != 4:
		return []
	var _si := _d26_gap_sorted(i)
	var _l := float((_d26_bar_segs[_si] as TTPlatform).live_rect().end.x)
	var _r := float((_d26_bar_segs[_si + 1] as TTPlatform).live_rect().position.x)
	return [_l, _r]


# Recompute the L126 bar segment rects from the gap states and
# apply them via set_live_rect. Called at load (closed) and every
# frame while a gap is sliding (the slide is computed from the
# level clock, so this is a pure function of state + time).
func _d26_apply_bar() -> void:
	if _d26_bar_rest.size() != 4 or _d26_bar_segs.size() != 4:
		return
	var _y := float((_d26_bar_rest[0] as Rect2).position.y)
	var _h := float((_d26_bar_rest[0] as Rect2).size.y)
	# Live edges: e0..e7 (see _d26_gap_live). Door 26 recheck fix
	# round 1 (F6/F7, DATA-20): the gap opens by the FAR edge
	# receding -- the meeting point is on the APPROACH side.
	# Normal: A/B meet at the left edge (_open_l), C at the right
	# (_closed); nightmare mirrors (meeting_left = (_id == 2) ==
	# _d26_is_nm). The moving edge slides from the meeting point
	# to the open edge over the slide duration (0.3 s normal,
	# x0.65 in nightmare -- §5); the other edge stays fixed.
	var _slide := 0.3 * (0.65 if _d26_is_nm else 1.0)
	var _e: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	_e[0] = float((_d26_bar_rest[0] as Rect2).position.x)
	_e[7] = float((_d26_bar_rest[3] as Rect2).end.x)
	for _si in range(3):
		var _id := _si if not _d26_is_nm else 2 - _si
		var _open_l := float((_d26_bar_rest[_si] as Rect2).end.x)
		var _closed := float((_d26_bar_rest[_si + 1] as Rect2).position.x)
		var _meeting_left := (_id == 2) == _d26_is_nm
		var _live_l := _open_l
		var _live_r := _closed
		if _d26_gap_state[_id] == 0:
			# Closed: both edges at the meeting point.
			if _meeting_left:
				_live_l = _open_l
				_live_r = _open_l
			else:
				_live_l = _closed
				_live_r = _closed
		elif _d26_gap_state[_id] == 1:
			var _f := clampf((_d26_level_t - _d26_gap_t[_id]) / _slide, 0.0, 1.0)
			# Door 26 recheck fix round 1, CYCLE 2 (F6): gap B's
			# stage-1 slide ends at the HALF-gap edge (meeting
			# +/- 50 px, DATA-20) -- the official opens 660 -> 710
			# monotonically. The old code slid to the FULL open
			# edge (660 -> ~747) and then snapped back to 710
			# when state 1 -> 2 (cycle-1 trace). Gaps A/C are
			# single-stage and keep the full-edge target, as does
			# B if it ever reaches state 1 with b_stage == 2.
			var _b_half := _id == 1 and _d26_gap_b_stage == 1
			if _meeting_left:
				_live_l = _open_l
				if _b_half:
					_live_r = _open_l + 50.0 * _f
				else:
					_live_r = _open_l + (_closed - _open_l) * _f
			else:
				if _b_half:
					_live_l = _closed - 50.0 * _f
				else:
					_live_l = _closed + (_open_l - _closed) * _f
				_live_r = _closed
		elif _d26_gap_state[_id] == 2:
			if _id == 1 and _d26_gap_b_stage == 1:
				# Stage-1: 50 px open from the meeting point
				# (normal [660,710], nightmare [570,620] -- DATA-20).
				if _meeting_left:
					_live_l = _open_l
					_live_r = _open_l + 50.0
				else:
					_live_l = _closed - 50.0
					_live_r = _closed
			elif _id == 1 and _d26_gap_b_stage == 2:
				# Stage-2: CONTINUE from the stage-1 edge to full
				# width over the slide duration (no close in
				# between -- F6). _d26_gap_b_stage2_from is the
				# moving edge's position at the arrival.
				var _f2 := clampf((_d26_level_t - _d26_gap_b_stage2_t) / _slide, 0.0, 1.0)
				if _meeting_left:
					_live_l = _open_l
					_live_r = _d26_gap_b_stage2_from + (_closed - _d26_gap_b_stage2_from) * _f2
				else:
					_live_l = _d26_gap_b_stage2_from + (_open_l - _d26_gap_b_stage2_from) * _f2
					_live_r = _closed
			else:
				_live_l = _open_l
				_live_r = _closed
		_e[2 * _si + 1] = _live_l
		_e[2 * _si + 2] = _live_r
	# Gap A shift (MODEL): the whole open interval slides 48 px
	# toward the approach side over 0.27 s (normal e1/e2
	# 276/326 -> 228/278; nightmare e5/e6 954/1004 -> 1002/1052).
	# Derived from the rest rects so it mirrors with the level --
	# the old hardcoded NM branch had e5/e6 swapped (at _sf=1 it
	# set e5=1052, e6=1002, an inverted gap).
	if _d26_gap_a_shifted and _d26_gap_state[0] != 0:
		var _sf := clampf((_d26_level_t - _d26_gap_a_shift_t) / 0.27, 0.0, 1.0)
		var _asi := _d26_gap_sorted(0)
		var _al := float((_d26_bar_rest[_asi] as Rect2).end.x)
		var _ar := float((_d26_bar_rest[_asi + 1] as Rect2).position.x)
		var _sd := -48.0 if not _d26_is_nm else 48.0
		_e[2 * _asi + 1] = _al + _sd * _sf
		_e[2 * _asi + 2] = _ar + _sd * _sf
	for i in range(4):
		var _r := Rect2(_e[2 * i], _y, _e[2 * i + 1] - _e[2 * i], _h)
		(_d26_bar_segs[i] as TTPlatform).set_live_rect(_r)


func _d26_step(delta: float) -> void:
	if _d26_level_id == "":
		return
	if dead or level_completed:
		return
	if player == null or not is_instance_valid(player):
		return
	# The inverted contact point is the TOP of the bbox.
	var feet := player.global_position.y - player.ph * 0.5
	var cx := player.global_position.x
	# The L127 jump-entry flag clears on landing (see _d26_win_ok).
	if player.is_on_floor():
		player.d26_jump_armed = false
	# L130 warp in progress: advance the timer and finish it.
	if _d26_warp_active:
		_d26_warp_t += delta
		if _d26_warp_t >= float(_d26_warp.get("duration_s", 0.7)):
			_d26_warp_active = false
			player.global_position = _d26_warp_exit + Vector2(0, player.ph * 0.5)
			player.velocity = Vector2.ZERO
			player.visible = true
			player.set_physics_process(true)
		_d26_publish()
		return
	# Top death (spec §3.1): rising off the top of the screen
	# (feet < 0) is death. The D13 y52 clamp does not apply here.
	if feet < 0.0:
		_die()
		return
	match _d26_level_id:
		"L126":
			_d26_step_l126(delta, feet, cx)
		"L127":
			_d26_step_l127(delta, feet, cx)
		"L128":
			_d26_step_l128(delta, feet, cx)
		"L129":
			_d26_step_l129(delta, feet, cx)
		"L130":
			_d26_step_l130(delta, feet, cx)
	_d26_publish()


# L126: gap triggers + gap slides + fleeing door.
func _d26_step_l126(delta: float, feet: float, cx: float) -> void:
	if _d26_bar_rest.size() != 4:
		return
	# Trigger distances (MEASURED §3.4) by identity: A ~55,
	# B stage-1 ~140. A is approached from the left (normal) /
	# right (NM); B from the left (normal) / right (NM).
	# Gap C is NOT a proximity trigger: fix round 2 (Skeptic
	# M1) -- the old "(902,952]" window fired C at the first
	# frame past its right edge (cx~909), ~40 px before the
	# MEASURED onset (cx 945/949/953, i.e. 43-51 px past the
	# right edge 902; spec §3.4/DATA-3). C fires only in the
	# implemented band [945,955] (43-53 px past the approach
	# edge = spec 950±5 tolerance; the observed onsets are
	# 43-51 px, and the 954-955 extension is unreachable as a
	# first-firing frame at 4.05 px/frame): normal cx in
	# [_gr+43, _gr+53] = [945,955]; nightmare (mirrored) cx in
	# [_gl-53, _gl-43] = [325,335]. The hero walks over closed
	# C on the way out at 4 px/frame, so the 10 px band cannot
	# be skipped; the return crossing is unaffected (C is
	# already open by then).
	var _trig: Array = [55.0, 140.0, 50.0]
	for _id in range(3):
		var _si := _d26_gap_sorted(_id)
		var _gl := float((_d26_bar_rest[_si] as Rect2).end.x)
		var _gr := float((_d26_bar_rest[_si + 1] as Rect2).position.x)
		if _d26_gap_state[_id] != 0:
			continue
		var _from_left := (_id != 2) if not _d26_is_nm else (_id == 2)
		var _fire := false
		if _id == 2:
			# Measured-band trigger (fix round 2, M1): 43-53 px
			# past the approach edge, not the first frame past
			# it. Normal: past the right edge (_gr = 902).
			# Nightmare: past the mirrored left edge (_gl = 378).
			if _from_left:
				_fire = cx <= _gl - 43.0 and cx >= _gl - 53.0
			else:
				_fire = cx >= _gr + 43.0 and cx <= _gr + 53.0
		elif _from_left:
			_fire = cx >= _gl - _trig[_id] and cx < _gl
		else:
			_fire = cx <= _gr + _trig[_id] and cx > _gr
		if _fire and player.is_on_floor():
			_d26_gap_state[_id] = 1
			_d26_gap_t[_id] = _d26_level_t
			if _id == 1:
				_d26_gap_b_stage = 1
	# Door 26 recheck fix round 1 (F6/F7): a gap whose slide has
	# completed is OPEN (state 2) -- the old code never assigned
	# state 2, so the stage-1 half-gap branch was dead code and
	# gap B rendered full, and the gap-A shift condition (which
	# requires state 2) could never fire.
	var _slide := 0.3 * (0.65 if _d26_is_nm else 1.0)
	for _id2 in range(3):
		if _d26_gap_state[_id2] == 1 and _d26_level_t - _d26_gap_t[_id2] >= _slide:
			_d26_gap_state[_id2] = 2
	# Gap B stage-2: on hero arrival at the gap (cx within ~12 px
	# of the approach edge) the gap extends to full width.
	# Door 26 recheck fix round 1 (F6): stage-2 is a CONTINUATION
	# from the stage-1 edge over the slide duration -- the old code
	# reset _d26_gap_t[1] on arrival, restarting the slide from
	# closed (the visible close-and-reopen). The arrival now
	# records the stage-2 start time + the NOMINAL stage-1 edge
	# (_bl + 50.0 = 710 normal, _br - 50.0 = 570 NM) -- NOT the
	# live edge at arrival (see below).
	if _d26_gap_state[1] != 0 and _d26_gap_b_stage == 1:
		var _bsi := _d26_gap_sorted(1)
		var _bl := float((_d26_bar_rest[_bsi] as Rect2).end.x)
		var _br := float((_d26_bar_rest[_bsi + 1] as Rect2).position.x)
		var _arrived := (cx >= _bl - 12.0) if not _d26_is_nm else (cx <= _br + 12.0)
		if _arrived:
			_d26_gap_b_stage = 2
			_d26_gap_b_stage2_t = _d26_level_t
			# The NOMINAL stage-1 edge is 50 px from the meeting point
			# (DATA-20). This is the nominal 710, not the live edge:
			# on an airborne arrival mid-slide the live edge can
			# already be past 710 (up to 758), and stage-2 restarts
			# from 710 -- the N3/N3b snap (carried, DESIGN-SPEC
			# rev. 6 §12).
			_d26_gap_b_stage2_from = _bl + 50.0 if not _d26_is_nm else _br - 50.0
	# Gap A shift (MODEL §3.4): while the door dwells at the far
	# end and the hero is near gap A, shift A 48 px.
	if _d26_door_state == 4 and not _d26_gap_a_shifted and _d26_gap_state[0] == 2:
		var _a := _d26_gap_live(0)
		if _a.size() == 2 and absf(cx - float(_a[0])) <= 60.0:
			_d26_gap_a_shifted = true
			_d26_gap_a_shift_t = _d26_level_t
	_d26_apply_bar()
	# Fleeing door.
	if _d26_flee.is_empty() or door == null or not is_instance_valid(door):
		return
	var _trig_d := float(_d26_flee.get("flee_trigger_dist_px", 103.0))
	var _spd_out := float(_d26_flee.get("flee_speed_out_px_s", 510.0))
	var _spd_in := float(_d26_flee.get("flee_speed_in_px_s", 350.0))
	var _hidden := float(_d26_flee.get("hidden_dwell_s", 0.9))
	if _d26_door_state == 0:
		# Near edge = the door edge facing the hero.
		var _edge := door.centre.x - 18.0 if cx < door.centre.x else door.centre.x + 18.0
		var _dist := absf(cx - _edge)
		if _dist <= _trig_d:
			_d26_door_state = 1
			_d26_door_t = _d26_level_t
			# The door flees AWAY from the hero (hero left -> flee right).
			_d26_flee_dir = 1.0 if cx < door.centre.x else -1.0
	elif _d26_door_state == 1:
		var _et := _d26_level_t - _d26_door_t
		var _dist_out := _spd_out * 0.20
		var _f := clampf(_et / 0.20, 0.0, 1.0)
		door.set_live_centre(Vector2(_d26_door_home_cx + _d26_flee_dir * _dist_out * _f, _d26_door_base_y))
		if _et >= 0.20:
			_d26_door_state = 2
			_d26_door_t = _d26_level_t
			door.set_fade(0.0)
	elif _d26_door_state == 2:
		if _d26_level_t - _d26_door_t >= _hidden:
			_d26_door_state = 3
			_d26_door_t = _d26_level_t
			door.set_fade(1.0)
			# Teleport to the far side, off-screen, for the slide-in.
			var _in_dist := _spd_in * 0.27
			door.set_live_centre(Vector2(_d26_door_other_cx - _d26_flee_dir * _in_dist, _d26_door_base_y))
	elif _d26_door_state == 3:
		var _et3 := _d26_level_t - _d26_door_t
		var _in_dist3 := _spd_in * 0.27
		var _f3 := clampf(_et3 / 0.27, 0.0, 1.0)
		var _start := _d26_door_other_cx - _d26_flee_dir * _in_dist3
		door.set_live_centre(Vector2(_start + _d26_flee_dir * _in_dist3 * _f3, _d26_door_base_y))
		if _et3 >= 0.27:
			_d26_door_state = 4
			_d26_door_t = -1.0
			door.set_live_centre(Vector2(_d26_door_other_cx, _d26_door_base_y))


# L127: the middle-bar rise + the proximity pop-up teeth.
func _d26_step_l127(delta: float, feet: float, cx: float) -> void:
	# The rise: walking on the middle bar (feet 336) past the
	# boundary _d26_l127_rise_x launches the hero to the mass top
	# (feet 144, §3.8). Fix round cycle 1: the boundary mirrors
	# (516 normal / 764 nightmare) and so does the crossing
	# direction -- the old hardcoded 516 never fired in nightmare.
	# The middle band's collision is disabled for the launch (the
	# hero must pass through the 16 px band he hangs from) and
	# re-enabled once his body is fully above it (feet < 281).
	if _d26_l127_band != null and is_instance_valid(_d26_l127_band):
		var _on_mid := player.is_on_floor() and feet >= 330.0 and feet <= 342.0
		var _bx := _d26_l127_rise_x
		if _on_mid and ((_d26_is_nm and cx < _bx) or (not _d26_is_nm and cx > _bx)):
			_d26_l127_rise_armed = true
		var _crossed := (_d26_is_nm and cx >= _bx) or (not _d26_is_nm and cx <= _bx)
		if _d26_l127_rise_armed and _on_mid and _crossed:
			_d26_l127_rise_armed = false
			_d26_l127_band.set_collision_disabled(true)
			player.start_zone_launch(-400.0, 192.0, 80.0)
		if _d26_l127_band != null and feet < 281.0:
			_d26_l127_band.set_collision_disabled(false)
	# Proximity teeth: pop on ENTERING the trigger zone, retract
	# after on_time_s, re-arm on leaving (DATA-5 MODEL).
	for i in range(_d26_teeth.size()):
		var _hn := _d26_teeth[i] as TTHazard
		var _r := _hn.rect
		var _dist := float(_hn.popup_trigger_dist)
		var _in_zone := absf(cx - _r.get_center().x) <= _dist
		if _d26_teeth_state[i] == 0:
			if _in_zone and not _d26_teeth_in_zone[i]:
				_d26_teeth_state[i] = 1
				_d26_teeth_t[i] = _d26_level_t
				_hn.set_retracted(false)
		_d26_teeth_in_zone[i] = _in_zone
		if _d26_teeth_state[i] == 1 and _d26_level_t - _d26_teeth_t[i] >= float(_hn.popup_on_time):
			_d26_teeth_state[i] = 0
			_d26_teeth_t[i] = -1.0
			_hn.set_retracted(true)


# L128: nothing runtime-driven (the descent is chained mid-air
# jumps; the teeth strips are periodic via their own clocks).
# The publish reads popup_up() for the driver.
func _d26_step_l128(delta: float, feet: float, cx: float) -> void:
	pass


# L129: the slot door steps left when the hero comes within ~60 px
# of the door rect's approach edge (DATA-14).
func _d26_step_l129(delta: float, feet: float, cx: float) -> void:
	_d26_step_slot(delta, cx, 60.0)


# L130: warp + the bar-3 door slide.
func _d26_step_l130(delta: float, feet: float, cx: float) -> void:
	# Warp: the hero's feet rising above the pillar line (y144)
	# teleports him to the nearest bar exit (DATA-15 MODEL).
	# Fix round cycle 1: the entry-x thresholds mirror with the
	# exits (normal <380 / 380-820 / >820; nightmare >900 /
	# 460-900 / <460) -- the old hardcoded thresholds sent every
	# nightmare warp to the wrong bar.
	if not _d26_warp.is_empty() and feet < float(_d26_warp.get("trigger_y", 144.0)):
		var _exits: Array = _d26_warp.get("exits", [])
		if _exits.size() == 3:
			var _ex: Dictionary = _exits[0]
			if _d26_is_nm:
				if cx >= 460.0 and cx <= 900.0:
					_ex = _exits[1]
				elif cx < 460.0:
					_ex = _exits[2]
			else:
				if cx >= 380.0 and cx <= 820.0:
					_ex = _exits[1]
				elif cx > 820.0:
					_ex = _exits[2]
			_d26_warp_exit = Vector2(float(_ex.get("x", 0.0)), float(_ex.get("y", 0.0)))
			_d26_spirals.append(Vector2(cx, feet))
			queue_redraw()
			d26_warp_count += 1
			_d26_warp_active = true
			_d26_warp_t = 0.0
			player.velocity = Vector2.ZERO
			player.visible = false
			player.set_physics_process(false)
			_d26_publish()
			return
	# Bar-3 slide arm: the hero was on bar 3 (feet 432, in the
	# bar-3 x-range) and has now left it upward. The range is the
	# data-derived _d26_l130_bar3_lo/hi (fix round cycle 1).
	# Cycle 3: +/-8 px (the hero's half-width, 7.5): he can stand
	# on bar 3 with his centre up to ~7.5 px past the rect edge
	# (measured landing cx1145 vs the rect's 1140 -- the old
	# exact-rect check never saw him on bar 3, so the slide
	# never armed).
	var _on_bar3 := player.is_on_floor() and feet >= 426.0 and feet <= 438.0 and cx >= _d26_l130_bar3_lo - 8.0 and cx <= _d26_l130_bar3_hi + 8.0
	# Fix round cycle 2: the old `feet < 430.0` clause made this
	# latch dead -- a jump-down leaves bar 3 with feet >= 432,
	# and a walk-off leaves at feet ~432 with the latch clearing
	# before feet reaches < 430, so the slide never armed (L130
	# timeout loop: top bar -> warp -> bar 3). The slide check
	# below already gates on cx (within 45 px of the home edge),
	# so the arm is simply "left bar 3".
	# Fix round 2 (Skeptic M2): the latch MUST stay that loose
	# (it arms on any leave, including a jump-down), but the
	# FIRE check below now requires `feet < 430.0` as well --
	# the old code fired mid-jump-down (t=5.50, feet 445,
	# vy=+300, still falling away from the bar) because the
	# latch never clears until death and the cx gate already
	# passed. On the true rise feet passes 430 within 1-2
	# frames of leaving bar 3 (official onset feet 428/432 at
	# the bar line), so the slide now fires on the upward pass
	# (~t=5.88) and still completes during the ~0.5 s rise.
	if _d26_l130_on_bar3 and not _on_bar3:
		_d26_l130_left_bar3 = true
	_d26_l130_on_bar3 = _on_bar3
	# The door slides when the hero rises off bar 3 with his cx
	# within ~45 px of the home rect's approach edge (DATA-16).
	# Fix round 2 (M2): `feet < 430.0` -- the hero must be
	# ABOVE the bar-3 line (on the rise toward the door), not
	# falling away from it on a jump-down.
	if _d26_l130_left_bar3 and _d26_slot_idx == 0 and not _d26_slot_sliding and feet < 430.0:
		var _slots: Array = _d26_slot.get("slots", [])
		if _slots.size() == 2 and door != null and is_instance_valid(door):
			var _home: Dictionary = _slots[0]
			var _hx := float(_home.get("x", 0.0))
			var _hw := float(_home.get("w", 36.0))
			var _edge := _hx if cx < door.centre.x else _hx + _hw
			if absf(cx - _edge) <= 45.0:
				_d26_slot_sliding = true
				_d26_slot_t = _d26_level_t
				_d26_slot_from_cx = door.centre.x
				var _slid: Dictionary = _slots[1]
				_d26_slot_to_cx = float(_slid.get("x", 0.0)) + float(_slid.get("w", 36.0)) * 0.5
	if _d26_slot_sliding:
		var _spd := float(_d26_slot.get("slide_speed_px_s", 320.0))
		var _dist := absf(_d26_slot_to_cx - _d26_slot_from_cx)
		var _dur := _dist / maxf(1.0, _spd)
		var _f := clampf((_d26_level_t - _d26_slot_t) / maxf(0.01, _dur), 0.0, 1.0)
		var _ncx := _d26_slot_from_cx + (_d26_slot_to_cx - _d26_slot_from_cx) * _f
		door.set_live_centre(Vector2(_ncx, _d26_door_base_y))
		if _f >= 1.0:
			_d26_slot_sliding = false
			_d26_slot_idx = 1
	# Door 26 recheck fix round 1 (S1, DATA-18): the L130 pillar
	# slides (see _d26_step_l130_pillars).
	_d26_step_l130_pillars(delta, feet, cx)


# Door 26 recheck fix round 1 (11 Dec 2026, S1, DATA-18): the L130
# pillar slides. p1 LATCHES home<->slid on the hero crossing
# trigger_cx (normal: out when cx > trigger, back when cx <=
# trigger; nightmare mirrors: out when cx < trigger, back when
# cx >= trigger). p2 runs an OUT-AND-BACK excursion when the
# hero's feet rise above trigger_feet_y inside the approach-side
# zone (an EDGE trigger -- a level trigger would re-fire while
# he hangs from the pillar; the zone is one-sided so the jump
# OFF the pillar never re-fires it). Neither pillar ever moves
# while the hero is on/hanging from it. p3 has no pillar_motion
# and never moves. Speeds are already NM-scaled in the data.
func _d26_step_l130_pillars(delta: float, feet: float, cx: float) -> void:
	if _d26_l130_pillars.size() < 2:
		return
	# p1 latch (pillars[0] = the leftmost).
	var _p1 := _d26_l130_pillars[0] as TTPlatform
	var _m1: Dictionary = _p1.pillar_motion
	if not _m1.is_empty():
		var _home1 := float(_m1.get("home_x", 0.0))
		var _slid1 := float(_m1.get("slid_x", 0.0))
		var _trig1 := float(_m1.get("trigger_cx", 150.0))
		var _spd1 := float(_m1.get("speed_px_s", 320.0))
		var _out1 := (cx > _trig1) if not _d26_is_nm else (cx < _trig1)
		var _target1 := _slid1 if _out1 else _home1
		var _hang1 := player.is_on_floor() and feet >= 138.0 and feet <= 150.0 \
			and cx >= _d26_l130_p1_x - 8.0 and cx <= _d26_l130_p1_x + float(_p1.rect.size.x) + 8.0
		if not _hang1 and _d26_l130_p1_x != _target1:
			var _step1 := _spd1 * delta
			if _target1 > _d26_l130_p1_x:
				_d26_l130_p1_x = minf(_d26_l130_p1_x + _step1, _target1)
			else:
				_d26_l130_p1_x = maxf(_d26_l130_p1_x - _step1, _target1)
			_p1.set_live_rect(Rect2(_d26_l130_p1_x, _p1.rect.position.y, _p1.rect.size.x, _p1.rect.size.y))
	# p2 excursion (pillars[1]).
	var _p2 := _d26_l130_pillars[1] as TTPlatform
	var _m2: Dictionary = _p2.pillar_motion
	if not _m2.is_empty():
		var _home2 := float(_m2.get("home_x", 0.0))
		var _slid2 := float(_m2.get("slid_x", 0.0))
		var _spd2 := float(_m2.get("speed_px_s", 320.0))
		var _dwell2 := float(_m2.get("dwell_s", 0.10))
		var _feet_y2 := float(_m2.get("trigger_feet_y", 470.0))
		var _half2 := float(_m2.get("trigger_cx_halfwidth", 80.0))
		var _dur2 := absf(_slid2 - _home2) / maxf(1.0, _spd2)
		# The zone is anchored to the APPROACH-side edge of the
		# home rect (normal: the left edge; nightmare: the right
		# edge) and one-sided, so the jump off the pillar never
		# re-fires it.
		var _edge2 := _home2 if not _d26_is_nm else _home2 + float(_p2.rect.size.x)
		var _approach2 := (cx < _edge2) if not _d26_is_nm else (cx > _edge2)
		var _hang2 := player.is_on_floor() and feet >= 138.0 and feet <= 150.0 \
			and cx >= _home2 - 8.0 and cx <= _home2 + float(_p2.rect.size.x) + 8.0
		if _d26_l130_p2_phase == 0 and not _hang2 and _approach2 \
				and _d26_l130_p2_prev_feet >= _feet_y2 and feet < _feet_y2 \
				and absf(cx - _edge2) <= _half2:
			_d26_l130_p2_phase = 1
			_d26_l130_p2_t = _d26_level_t
		if _d26_l130_p2_phase == 1:
			var _f := clampf((_d26_level_t - _d26_l130_p2_t) / maxf(0.01, _dur2), 0.0, 1.0)
			var _x := _home2 + (_slid2 - _home2) * _f
			_p2.set_live_rect(Rect2(_x, _p2.rect.position.y, _p2.rect.size.x, _p2.rect.size.y))
			if _f >= 1.0:
				_d26_l130_p2_phase = 2
				_d26_l130_p2_t = _d26_level_t
		elif _d26_l130_p2_phase == 2:
			if _d26_level_t - _d26_l130_p2_t >= _dwell2:
				_d26_l130_p2_phase = 3
				_d26_l130_p2_t = _d26_level_t
		elif _d26_l130_p2_phase == 3:
			var _f2 := clampf((_d26_level_t - _d26_l130_p2_t) / maxf(0.01, _dur2), 0.0, 1.0)
			var _x2 := _slid2 + (_home2 - _slid2) * _f2
			_p2.set_live_rect(Rect2(_x2, _p2.rect.position.y, _p2.rect.size.x, _p2.rect.size.y))
			if _f2 >= 1.0:
				_d26_l130_p2_phase = 0
				_d26_l130_p2_t = -1.0
	_d26_l130_p2_prev_feet = feet


# Shared slot-door stepper (L129): step to the next slot when the
# hero comes within dist_px of the current slot rect's approach
# edge; constant-speed slide (the speed is already NM-scaled in
# the data). The leftmost slot is enterable (no further step).
func _d26_step_slot(delta: float, cx: float, dist_px: float) -> void:
	if _d26_slot.is_empty() or door == null or not is_instance_valid(door):
		return
	var _slots: Array = _d26_slot.get("slots", [])
	if _slots.size() < 2:
		return
	if _d26_slot_sliding:
		var _spd := float(_d26_slot.get("slide_speed_px_s", 533.0))
		var _dist := absf(_d26_slot_to_cx - _d26_slot_from_cx)
		var _dur := _dist / maxf(1.0, _spd)
		var _f := clampf((_d26_level_t - _d26_slot_t) / maxf(0.01, _dur), 0.0, 1.0)
		var _ncx := _d26_slot_from_cx + (_d26_slot_to_cx - _d26_slot_from_cx) * _f
		door.set_live_centre(Vector2(_ncx, _d26_door_base_y))
		if _f >= 1.0:
			_d26_slot_sliding = false
			_d26_slot_idx += 1
		return
	if _d26_slot_idx >= _slots.size() - 1:
		return
	var _cur: Dictionary = _slots[_d26_slot_idx]
	var _cx0 := float(_cur.get("x", 0.0))
	var _cw := float(_cur.get("w", 36.0))
	# The hero is on the approach side within dist_px of the
	# rect's near edge (right edge if he is right of it, left
	# edge if he is left of it).
	var _on_side := (cx >= _cx0 + _cw and cx - (_cx0 + _cw) <= dist_px) or (cx <= _cx0 and (_cx0 - cx) <= dist_px)
	if _on_side:
		var _nxt: Dictionary = _slots[_d26_slot_idx + 1]
		_d26_slot_sliding = true
		_d26_slot_t = _d26_level_t
		_d26_slot_from_cx = door.centre.x
		_d26_slot_to_cx = float(_nxt.get("x", 0.0)) + float(_nxt.get("w", 36.0)) * 0.5
		_d26_publish()


func _d26_reset() -> void:
	# The absolute level clock NEVER resets; only the attempt clock
	# + attempt state reset here. The L130 warp spirals PERSIST
	# (spec §3.6) and are never cleared. Runs in _retry after
	# _d25_reset().
	_d26_attempt_t = 0.0
	# L126: gaps snap closed, the door teleports back home.
	_d26_gap_state = [0, 0, 0]
	_d26_gap_t = [-1.0, -1.0, -1.0]
	_d26_gap_b_stage = 0
	_d26_gap_b_stage2_t = -1.0
	_d26_gap_b_stage2_from = 0.0
	_d26_gap_a_shifted = false
	_d26_gap_a_shift_t = -1.0
	_d26_door_state = 0
	_d26_door_t = -1.0
	if door != null and is_instance_valid(door) and not _d26_flee.is_empty():
		door.set_live_centre(Vector2(_d26_door_home_cx, _d26_door_base_y))
		door.set_fade(1.0)
	_d26_apply_bar()
	# L127: the middle band re-enables, the teeth retract.
	if _d26_l127_band != null and is_instance_valid(_d26_l127_band):
		_d26_l127_band.set_collision_disabled(false)
	_d26_l127_rise_armed = false
	for i in range(_d26_teeth.size()):
		_d26_teeth_state[i] = 0
		_d26_teeth_t[i] = -1.0
		_d26_teeth_in_zone[i] = false
		(_d26_teeth[i] as TTHazard).set_retracted(true)
	# L129/L130: the slot door teleports back to the first slot.
	_d26_slot_idx = 0
	_d26_slot_sliding = false
	_d26_slot_t = -1.0
	if door != null and is_instance_valid(door) and not _d26_slot.is_empty():
		var _slots: Array = _d26_slot.get("slots", [])
		if _slots.size() >= 1:
			var _s0: Dictionary = _slots[0]
			door.set_live_centre(Vector2(float(_s0.get("x", 0.0)) + float(_s0.get("w", 36.0)) * 0.5, _d26_door_base_y))
	_d26_l130_left_bar3 = false
	_d26_l130_on_bar3 = false
	# L130: a warp in progress ends on death (the hero respawns).
	if _d26_warp_active:
		_d26_warp_active = false
		player.visible = true
		player.set_physics_process(true)
	# Door 26 recheck fix round 1 (S1): the pillars snap home on
	# death (p1's latch, p2's excursion phase) -- the official
	# shows p1 at its home x on every respawn.
	if _d26_l130_pillars.size() >= 1:
		var _rp1 := _d26_l130_pillars[0] as TTPlatform
		var _rm1: Dictionary = _rp1.pillar_motion
		if not _rm1.is_empty():
			_d26_l130_p1_x = float(_rm1.get("home_x", 0.0))
			_rp1.set_live_rect(Rect2(_d26_l130_p1_x, _rp1.rect.position.y, _rp1.rect.size.x, _rp1.rect.size.y))
	if _d26_l130_pillars.size() >= 2:
		var _rp2 := _d26_l130_pillars[1] as TTPlatform
		_rp2.set_live_rect(Rect2(_rp2.rect.position.x, _rp2.rect.position.y, _rp2.rect.size.x, _rp2.rect.size.y))
	_d26_l130_p2_phase = 0
	_d26_l130_p2_t = -1.0
	_d26_l130_p2_prev_feet = 999.0
	_d26_publish()


# Door 27 D27 (12 Dec 2026): Rhythm (L131-L135).


func set_d27_extras(level: Dictionary) -> void:
	_d27_level_id = str(level.get("id", ""))
	if _d27_level_id not in ["L131", "L132", "L133", "L134", "L135"]:
		_d27_level_id = ""
		return
	_d27_level_t = 0.0
	_d27_attempt_t = 0.0
	_d27_is_nm = TTState.nightmare
	_d27_saw = {}
	_d27_saw_state = 0
	_d27_saw_t = -1.0
	_d27_saw_left = 0.0
	_d27_saw_speed = 0.0
	_d27_saw_change_t = -1.0
	_d27_segment = {}
	_d27_segment_node = null
	_d27_segment_off = false
	_d27_beat_rows = []
	_d27_beat_fills = []
	_d27_beat_on = true
	_d27_pulse_bars = []
	_d27_pulse_nodes = []
	_d27_pulse_hi = false
	_d27_slide = {}
	_d27_slide_node = null
	_d27_slide_state = 0
	_d27_slide_t = -1.0
	_d27_rain = {}
	_d27_rain_drops = []
	_d27_rain_burst = false
	_d27_rain_burst_t = -1.0
	_d27_rain_burst_end = -1.0
	_d27_rain_emit_t = -1.0
	_d27_rain_col_i = 0
	_d27_rain_respawn_t = -1.0
	_d27_rain_long_done = []
	_d27_rain_surfaces = []
	_d27_rain_splashes = []
	# Landing surfaces for the rain (rev. 6, N-1): the level's
	# solid rects (L135 squares/blocks; mirrored in NM).
	for p0 in (level.get("platforms", []) as Array):
		if typeof(p0) == TYPE_DICTIONARY \
				and str((p0 as Dictionary).get("kind", "")) == "solid":
			var sd: Dictionary = p0
			_d27_rain_surfaces.append(Rect2(
				float(sd.get("x", 0.0)), float(sd.get("y", 0.0)),
				float(sd.get("w", 0.0)), float(sd.get("h", 0.0))))
	# Collect the D27 data dicts (already mirrored by nightmare.gd).
	for p in (level.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = p
		match str(pd.get("kind", "")):
			"blink_segment":
				_d27_segment = pd
			"beat_row":
				_d27_beat_rows.append(pd)
			"pulse_bar":
				_d27_pulse_bars.append(pd)
			"slide_bump":
				_d27_slide = pd
	for h in (level.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var hd: Dictionary = h
		match str(hd.get("type", "")):
			"rolling_saw":
				_d27_saw = hd
			"rain_burst":
				_d27_rain = hd
	# Find the runtime-driven nodes.
	for p in platforms:
		if not (p is TTPlatform):
			continue
		var pn := p as TTPlatform
		match pn.kind:
			"blink_segment":
				_d27_segment_node = pn
			"pulse_bar":
				_d27_pulse_nodes.append(pn)
			"slide_bump":
				_d27_slide_node = pn
	# The beat fill nodes: the builder splits each beat_row into
	# dash nodes (kind beat_row, always solid) + fill nodes (kind
	# solid). The fills are the ON rect minus the dashes, in x
	# order -- recompute them here from the data and match the
	# built nodes by rect (the dashes are matched by kind).
	for _row in _d27_beat_rows:
		var _rd: Dictionary = _row
		var _on: Array = _rd.get("on_rect", [0.0, 0.0, 0.0, 0.0])
		var _ox := float(_on[0])
		var _oy := float(_on[1])
		var _ow := float(_on[2])
		var _oh := float(_on[3])
		var _gaps: Array = []
		var _cur := _ox
		for _d in _rd.get("dashes", []):
			var _da: Array = _d
			var _dx := float(_da[0])
			if _dx > _cur:
				_gaps.append(Rect2(_cur, _oy, _dx - _cur, _oh))
			_cur = maxf(_cur, _dx + float(_da[2]))
		if _cur < _ox + _ow:
			_gaps.append(Rect2(_cur, _oy, _ox + _ow - _cur, _oh))
		var _fills: Array = []
		for _g in _gaps:
			for p2 in platforms:
				if p2 is TTPlatform and (p2 as TTPlatform).rect == (_g as Rect2):
					_fills.append(p2)
		_d27_beat_fills.append(_fills)
	# The draw layer (saw disc + rain drops + L134 pulse teeth,
	# z 10, above the platforms, below the player). Palette 70
	# platform purple #3A1575 for saw/rain/teeth alike (rev. 6,
	# N-1/N-2: the official saw disc and rain pots are exact
	# (58,21,117), not the trap #2A0E55). The teeth colour is
	# read off a pulse node when one exists so it can never
	# drift from the bar colour.
	_d27_layer = TTD27Layer.new()
	_d27_layer.set_colour(Color("#3A1575"))
	_d27_layer.set_plat_colour(Color("#3A1575"))
	for _pn0 in _d27_pulse_nodes:
		if _pn0 is TTPlatform:
			_d27_layer.set_plat_colour((_pn0 as TTPlatform).plat_col)
			break
	_d27_layer.z_index = 10
	add_child(_d27_layer)
	_d27_publish()


func _d27_publish() -> void:
	d27_level_t = _d27_level_t
	d27_saw_left = _d27_saw_left if _d27_saw_state == 2 else -1.0
	d27_saw_speed = _d27_saw_speed if _d27_saw_state == 2 else 0.0
	d27_segment_off = _d27_segment_off
	d27_beat_on = _d27_beat_on
	d27_pulse_hi = _d27_pulse_hi
	d27_slide_state = _d27_slide_state
	d27_rain_burst = _d27_rain_burst
	d27_rain_burst_start = _d27_rain_burst_t if _d27_rain_burst else -1.0
	d27_rain_drops = []
	for _dr in _d27_rain_drops:
		var _dd: Dictionary = _dr
		d27_rain_drops.append(Rect2(float(_dd.get("x", 0.0)), float(_dd.get("y", 0.0)), float(_d27_rain.get("drop_w", 34.0)), float(_d27_rain.get("drop_h", 44.0))))
	# Splash blobs (rev. 6, N-1): ~104x68 at birth (official
	# ~52x34 in 360), shrinking to ~45% over 0.35 s, bottom
	# pinned to the surface top.
	d27_rain_splashes = []
	for _sp in _d27_rain_splashes:
		var _sd: Dictionary = _sp
		var _age := clampf((_d27_level_t - float(_sd.get("t0", 0.0))) / 0.35, 0.0, 1.0)
		var _sc := 1.0 - 0.55 * _age
		var _sw := 104.0 * _sc
		var _sh := 68.0 * _sc
		d27_rain_splashes.append(Rect2(
			float(_sd.get("cx", 0.0)) - _sw * 0.5,
			float(_sd.get("top", 0.0)) - _sh, _sw, _sh))
	# Hand the live visuals to the draw layer.
	if _d27_layer != null and is_instance_valid(_d27_layer):
		var _items: Array = []
		if _d27_saw_state == 2:
			var _r := float(_d27_saw.get("diameter_px", 186.0)) * 0.5
			_items.append({"kind": "saw", "cx": _d27_saw_left + _r, "cy": float(_d27_saw.get("centre_y", 430.0)), "r": _r})
		for _dr2 in d27_rain_drops:
			_items.append({"kind": "drop", "rect": _dr2})
		for _sp2 in d27_rain_splashes:
			var _sr: Rect2 = _sp2
			_items.append({"kind": "splash", "cx": _sr.get_center().x,
				"top": _sr.end.y, "w": _sr.size.x, "h": _sr.size.y})
		# L134 pulse HI (rev. 5, S-1): serrated teeth strips on
		# both bars, draw-only. The bars' live rects never move,
		# so collision/stance stays at the base top (official
		# feet unchanged through HI; teeth non-lethal).
		if _d27_pulse_hi:
			for _pb in _d27_pulse_bars:
				var _pbd: Dictionary = _pb
				var _bar: Array = _pbd.get("bar", [0.0, 0.0, 0.0, 0.0])
				_items.append({
					"kind": "teeth",
					"x0": float(_bar[0]),
					"x1": float(_bar[0]) + float(_bar[2]),
					"base_y": float(_bar[1]),
					"depth": float(_pbd.get("teeth_depth_px", 12.0)),
					"pitch": float(_pbd.get("teeth_pitch_px", 16.0)),
					"phase": float(_pbd.get("teeth_phase_px", 14.0)),
				})
		_d27_layer.set_items(_items)


func _d27_step(delta: float) -> void:
	if _d27_level_id == "":
		return
	if dead or level_completed:
		return
	if player == null or not is_instance_valid(player):
		return
	var feet := player.feet_pos().y
	var cx := player.global_position.x
	match _d27_level_id:
		"L131":
			_d27_step_l131(delta, feet, cx)
		"L132":
			_d27_step_l132(delta, feet, cx)
		"L133":
			_d27_step_l133(delta, feet, cx)
		"L134":
			_d27_step_l134(delta, feet, cx)
		"L135":
			_d27_step_l135(delta, feet, cx)
	_d27_kill_step()
	if dead:
		return
	_d27_publish()


# L131: the rolling saw -- trigger + arming lag + two-speed roll.
func _d27_step_l131(delta: float, feet: float, cx: float) -> void:
	if _d27_saw.is_empty():
		return
	var _trig: Dictionary = _d27_saw.get("trigger", {})
	var _lag := float(_trig.get("arming_lag_s", 0.95))
	var _tcx := float(_trig.get("cx", 800.0))
	# Trigger: the hero stands on the bottom band (feet 522..534,
	# the band top is 526) at cx <= 800 (normal) / >= 480 (NM --
	# the data's cx is already mirrored by nightmare.gd, so the
	# test is the same in both modes: cx <= trigger cx in normal,
	# cx >= it in NM -- the mirror flips the side).
	var _on_band := player.is_on_floor() and feet >= 522.0 and feet <= 534.0
	var _tripped := (_on_band and cx <= _tcx) if not _d27_is_nm else (_on_band and cx >= _tcx)
	if _d27_saw_state == 0 and _tripped:
		_d27_saw_state = 1
		_d27_saw_t = _d27_level_t
	elif _d27_saw_state == 1 and _d27_level_t - _d27_saw_t >= _lag:
		# Appear at the data rect's left edge (1032 normal, 62 NM)
		# and start rolling in the data's dir (-1 normal, +1 NM).
		_d27_saw_state = 2
		_d27_saw_left = float(_d27_saw.get("x", 1032.0))
		var _spds: Array = _d27_saw.get("speed_px_s", [160.0, 116.0])
		_d27_saw_speed = float(_spds[0]) if _spds.size() >= 1 else 160.0
		# The speed change is (speed_change_lc - onset) after the
		# appearance (see D27_SAW_ONSET_LC above).
		_d27_saw_change_t = _d27_level_t + (float(_d27_saw.get("speed_change_lc", 22.0)) - D27_SAW_ONSET_LC)
	elif _d27_saw_state == 2:
		var _spds2: Array = _d27_saw.get("speed_px_s", [160.0, 116.0])
		if _d27_saw_change_t >= 0.0 and _d27_level_t >= _d27_saw_change_t and _spds2.size() >= 2:
			_d27_saw_speed = float(_spds2[1])
		var _dir := float(_d27_saw.get("dir", -1.0))
		_d27_saw_left += _dir * _d27_saw_speed * delta


# L132: the blink segment -- OFF when the hero stands on bar C
# (feet 430..440, the bar top is 434) at cx >= 610 (normal) /
# <= 670 (NM -- the data's cx is already mirrored). Back ON at
# respawn (see _d27_reset).
func _d27_step_l132(delta: float, feet: float, cx: float) -> void:
	if _d27_segment.is_empty() or _d27_segment_node == null:
		return
	if _d27_segment_off:
		return
	var _trig2: Dictionary = _d27_segment.get("trigger", {})
	var _tcx2 := float(_trig2.get("cx", 610.0))
	var _on_c := player.is_on_floor() and feet >= 430.0 and feet <= 440.0
	var _trip2 := (_on_c and cx >= _tcx2) if not _d27_is_nm else (_on_c and cx <= _tcx2)
	if _trip2:
		_d27_segment_off = true
		_d27_segment_node.set_collision_disabled(true)
		_d27_segment_node.visible = false


# L133: the beat rows -- level-clocked, ON iff
# fmod(t - phase_s, period_s) < on_s. The fill nodes follow the
# clock; the dashes are always solid. The clock is NEVER reset
# on death (spec §3.8).
func _d27_step_l133(delta: float, feet: float, cx: float) -> void:
	if _d27_beat_rows.is_empty():
		return
	var _r0: Dictionary = _d27_beat_rows[0]
	var _period := float(_r0.get("period_s", 2.4))
	var _on_s := float(_r0.get("on_s", 1.2))
	var _phase := float(_r0.get("phase_s", -0.28))
	var _on := fposmod(_d27_level_t - _phase, _period) < _on_s
	if _on != _d27_beat_on:
		_d27_beat_on = _on
		for _fills in _d27_beat_fills:
			for _fn in _fills:
				if _fn is TTPlatform:
					(_fn as TTPlatform).set_collision_disabled(not _on)
					(_fn as TTPlatform).visible = _on


# L134: the pulse bars + the slide bump.
func _d27_step_l134(delta: float, feet: float, cx: float) -> void:
	# Pulse: level-clocked, HI iff fmod(t - phase_s, period_s)
	# < hi_s. HI draws serrated teeth on both bar tops (pitch
	# 16, depth 12; _d27_publish hands them to the draw layer);
	# the bars' live rects NEVER move, so collision/stance
	# stays at the base top in both phases and the teeth are
	# non-lethal (rev. 5, S-1: official HI is teeth, not a flat
	# 10 px rise, and the hero's feet do not lift). The clock
	# is NEVER reset on death.
	if not _d27_pulse_bars.is_empty():
		var _b0: Dictionary = _d27_pulse_bars[0]
		var _period2 := float(_b0.get("period_s", 2.4))
		var _hi := float(_b0.get("hi_s", 1.2))
		var _phase2 := float(_b0.get("phase_s", 0.83))
		var _hi_now := fposmod(_d27_level_t - _phase2, _period2) < _hi
		if _hi_now != _d27_pulse_hi:
			_d27_pulse_hi = _hi_now
			for _pn in _d27_pulse_nodes:
				if _pn is TTPlatform:
					var _node := _pn as TTPlatform
					_node.set_live_rect(_node.rect)
	# Slide bump 1: slides 48 px over slide_s when the hero jumps
	# toward it from the approach side (airborne, moving toward
	# the bump, cx in the 134 px approach window, feet above the
	# bump base). The slide direction is the home->slid direction
	# (left normal, right NM); the approach side is opposite it.
	if _d27_slide.is_empty() or _d27_slide_node == null:
		return
	if _d27_slide_state == 0:
		var _home: Array = _d27_slide.get("home_rect", [520.0, 192.0, 46.0, 48.0])
		var _slid: Array = _d27_slide.get("slid_rect", [472.0, 192.0, 46.0, 48.0])
		var _hx := float(_home[0])
		var _hw := float(_home[2])
		var _hbot := float(_home[1]) + float(_home[3])
		var _sdir := 1.0 if float(_slid[0]) > _hx else -1.0
		var _in_window := false
		if _sdir < 0.0:
			# Slides left; the hero approaches from the right.
			_in_window = cx >= _hx + _hw and cx <= _hx + _hw + 134.0
		else:
			# Slides right; the hero approaches from the left.
			_in_window = cx <= _hx and cx >= _hx - 134.0
		var _toward := (player.velocity.x < 0.0 and _sdir < 0.0) or (player.velocity.x > 0.0 and _sdir > 0.0)
		if not player.is_on_floor() and _toward and _in_window and feet < _hbot:
			_d27_slide_state = 1
			_d27_slide_t = _d27_level_t
	elif _d27_slide_state == 1:
		var _home2: Array = _d27_slide.get("home_rect", [520.0, 192.0, 46.0, 48.0])
		var _slid2: Array = _d27_slide.get("slid_rect", [472.0, 192.0, 46.0, 48.0])
		var _dur := float(_d27_slide.get("slide_s", 0.13))
		var _f := clampf((_d27_level_t - _d27_slide_t) / maxf(0.01, _dur), 0.0, 1.0)
		var _nx := float(_home2[0]) + (float(_slid2[0]) - float(_home2[0])) * _f
		_d27_slide_node.set_live_rect(Rect2(_nx, float(_home2[1]), float(_home2[2]), float(_home2[3])))
		if _f >= 1.0:
			_d27_slide_state = 2


# L135: the rain -- level-clocked long bursts + respawn bursts.
# Rev. 7 (P-1): official spawn columns are a discrete lattice --
# 13 columns, two per interior square (square centre +-24) plus
# one over the start block, measured 360 cx 78, 126, 150, 198,
# 222, 270, 294, 342, 366, 414, 438, 486, 510 (0 gap-centred in
# 3,122 sightings; fix-round4 measure_scan.py). One drop per
# emission_s in lattice order (NM: mirrored columns emitted
# right-to-left in reverse order, 1124 -> 260 -- rev. 8, W-1;
# rev. 7 emitted the mirrored set ascending 260 -> 1124);
# apparent sweep = 72 px mean column advance / 0.40 s
# = 180 px/s. A burst is ONE sweep: 13 drops, emission span
# 12 x 0.40 = 4.80 s inside the burst_s 4.83 window; the pots
# then finish falling/splashing (tail ~2.95 + 0.35 s), so total
# presence ~8.1 s matches the official episodes (the rev. 6
# burst_s_long 7.63/7.13 were tot-threshold presence durations,
# not emission windows -- V-1).
const _D27_RAIN_LATTICE := [156.0, 252.0, 300.0, 396.0, 444.0,
	540.0, 588.0, 684.0, 732.0, 828.0, 876.0, 972.0, 1020.0]


func _d27_step_l135(delta: float, feet: float, cx: float) -> void:
	if _d27_rain.is_empty():
		return
	var _burst_s := float(_d27_rain.get("burst_s", 4.83))
	var _long_durs: Array = _d27_rain.get("burst_s_long", [4.83, 4.83])
	var _long_lcs: Array = _d27_rain.get("long_burst_lc", [53.17, 130.47])
	# Level-clocked long bursts: start at the listed lc. If a
	# respawn sweep is active at that moment the lattice
	# RESTARTS for the long episode -- a fresh 13-drop sweep
	# from the long lc (rev. 8, Q-2; rev. 7 only restarted when
	# the lattice was already exhausted, so a mid-sweep
	# coincidence absorbed the long episode and presence ended
	# ~1 s early). Drops already falling finish normally. A
	# pending respawn burst is NOT cleared: the queue law still
	# queues exactly one sweep after this one ends. First drop
	# spawns immediately, then one per emission_s in lattice
	# order.
	for _i in range(_long_lcs.size()):
		var _lc := float(_long_lcs[_i])
		if _lc in _d27_rain_long_done:
			continue
		if _d27_level_t >= _lc:
			_d27_rain_long_done.append(_lc)
			var _dur := float(_long_durs[_i]) if _i < _long_durs.size() else _burst_s
			if _d27_rain_burst:
				_d27_rain_burst_t = _lc
				_d27_rain_burst_end = maxf(_d27_rain_burst_end, _lc + _dur)
				_d27_rain_col_i = 0
				_d27_rain_emit_t = _d27_level_t
			else:
				_d27_rain_burst = true
				_d27_rain_burst_t = _lc
				_d27_rain_burst_end = _lc + _dur
				_d27_rain_col_i = 0
				_d27_rain_emit_t = _lc
	# Respawn bursts: 0.5 s after the last respawn (within the
	# [0.27, 1.00] window), duration burst_s. No burst at level
	# start (the first official burst is at lc 53.17).
	if _d27_rain_respawn_t >= 0.0 and not _d27_rain_burst and _d27_level_t >= _d27_rain_respawn_t + 0.5:
		_d27_rain_respawn_t = -1.0
		_d27_rain_burst = true
		_d27_rain_burst_t = _d27_level_t
		_d27_rain_burst_end = _d27_level_t + _burst_s
		_d27_rain_col_i = 0
		_d27_rain_emit_t = _d27_level_t
	# Burst end (emission window only; drops keep falling).
	if _d27_rain_burst and _d27_level_t >= _d27_rain_burst_end:
		_d27_rain_burst = false
	# Emission, gated on the burst: one drop per emission_s at
	# the next lattice column (NM: cx -> 1280 - cx in lattice
	# order, i.e. descending 1124 -> 260, right-to-left --
	# rev. 8, W-1).
	var _dw := float(_d27_rain.get("drop_w", 34.0))
	var _dh := float(_d27_rain.get("drop_h", 44.0))
	if _d27_rain_burst and _d27_rain_col_i < _D27_RAIN_LATTICE.size() \
			and _d27_level_t >= _d27_rain_emit_t - 0.0001:
		var _emit := float(_d27_rain.get("emission_s", 0.40))
		var _sdir2 := float(_d27_rain.get("sweep_dir", 1.0))
		var _cx := 0.0
		if _sdir2 > 0.0:
			_cx = float(_D27_RAIN_LATTICE[_d27_rain_col_i])
		else:
			_cx = 1280.0 - float(_D27_RAIN_LATTICE[_d27_rain_col_i])
		_d27_rain_drops.append({"x": _cx - _dw * 0.5, "y": 0.0})
		_d27_rain_col_i += 1
		_d27_rain_emit_t += _emit
		if _d27_rain_emit_t < _d27_level_t:
			_d27_rain_emit_t = _d27_level_t + _emit
	# Fall + landing (rev. 6 N-1, rev. 7 V-1): ALWAYS runs, burst
	# or not -- a burst's pots finish falling, splash and despawn
	# after emission ends; the sky is empty between bursts. Every
	# lattice column is over a surface, so a drop splashes and
	# despawns the frame its bottom crosses the surface top
	# (never drawn or lethal below it, anywhere).
	var _fall := float(_d27_rain.get("fall_speed_px_s", 116.0))
	var _still: Array = []
	for _dr in _d27_rain_drops:
		var _dd: Dictionary = _dr
		var _old_bottom := float(_dd.get("y", 0.0)) + _dh
		_dd["y"] = float(_dd.get("y", 0.0)) + _fall * delta
		var _new_bottom := float(_dd.get("y", 0.0)) + _dh
		var _dcx := float(_dd.get("x", 0.0)) + _dw * 0.5
		var _landed := false
		for _surf in _d27_rain_surfaces:
			var _sr2: Rect2 = _surf
			if _dcx >= _sr2.position.x and _dcx <= _sr2.end.x \
					and _old_bottom < _sr2.position.y \
					and _new_bottom >= _sr2.position.y:
				_d27_rain_splashes.append({"cx": _dcx,
					"top": _sr2.position.y, "t0": _d27_level_t})
				_landed = true
				break
		if not _landed:
			_still.append(_dr)
	_d27_rain_drops = _still
	# Splash expiry (rev. 6, N-1): blobs live 0.35 s.
	var _sp_kept: Array = []
	for _sp3 in _d27_rain_splashes:
		if _d27_level_t - float((_sp3 as Dictionary).get("t0", 0.0)) <= 0.35:
			_sp_kept.append(_sp3)
	_d27_rain_splashes = _sp_kept
	# Drops that fell off the bottom are gone (safety cull; with
	# the lattice every drop lands on a surface first).
	var _kept: Array = []
	for _dr3 in _d27_rain_drops:
		if float((_dr3 as Dictionary).get("y", 0.0)) <= 720.0:
			_kept.append(_dr3)
	_d27_rain_drops = _kept


# D27 deaths: the rolling saw (circle-vs-hero-rect) + the rain
# drops (rect overlap). The D22/D23/D24 _dXX_kill_step precedent.
func _d27_kill_step() -> void:
	if dead or level_completed:
		return
	if player == null or not is_instance_valid(player):
		return
	var prect := player.player_rect()
	# The saw: a disc (centre = left + r, centre_y, radius r).
	if _d27_saw_state == 2 and not _d27_saw.is_empty():
		var _r := float(_d27_saw.get("diameter_px", 186.0)) * 0.5
		var _c := Vector2(_d27_saw_left + _r, float(_d27_saw.get("centre_y", 430.0)))
		var _nx := clampf(_c.x, prect.position.x, prect.end.x)
		var _ny := clampf(_c.y, prect.position.y, prect.end.y)
		if Vector2(_c.x - _nx, _c.y - _ny).length_squared() < _r * _r:
			_die()
			return
	# The rain drops: rect overlap (lethal on contact, DATA-9 MODEL).
	if not _d27_rain.is_empty() and not _d27_rain_drops.is_empty():
		var _dw := float(_d27_rain.get("drop_w", 34.0))
		var _dh := float(_d27_rain.get("drop_h", 44.0))
		for _dr in _d27_rain_drops:
			var _dd: Dictionary = _dr
			var _drect := Rect2(float(_dd.get("x", 0.0)), float(_dd.get("y", 0.0)), _dw, _dh)
			if prect.intersects(_drect):
				_die()
				return


func _d27_reset() -> void:
	# The absolute level clock NEVER resets; only the attempt clock
	# + attempt state reset here. The beat / pulse clocks are
	# level-clocked and are NOT reset (spec §3.8); their nodes are
	# re-derived from the clock every frame in _d27_step, so no
	# snap is needed here. Runs in _retry after _d26_reset().
	_d27_attempt_t = 0.0
	# L131: the saw resets on death (MODEL, DATA-10).
	_d27_saw_state = 0
	_d27_saw_t = -1.0
	_d27_saw_left = 0.0
	_d27_saw_speed = 0.0
	_d27_saw_change_t = -1.0
	# L132: the segment returns ON at respawn.
	_d27_segment_off = false
	if _d27_segment_node != null and is_instance_valid(_d27_segment_node):
		_d27_segment_node.set_collision_disabled(false)
		_d27_segment_node.visible = true
	# L134: the slide bump returns HOME on respawn.
	_d27_slide_state = 0
	_d27_slide_t = -1.0
	if _d27_slide_node != null and is_instance_valid(_d27_slide_node):
		var _home3: Array = _d27_slide.get("home_rect", [520.0, 192.0, 46.0, 48.0])
		_d27_slide_node.set_live_rect(Rect2(float(_home3[0]), float(_home3[1]), float(_home3[2]), float(_home3[3])))
	# Pulse + beat: the platform reset_state() above cleared the
	# nodes' live rects (position + shape back to rest), so
	# re-derive them from the level clock NOW -- the clocks are
	# level-clocked and persist, and _d27_step only toggles on a
	# CHANGE, so without this a HI/ON state would stay cleared
	# until the next clock flip.
	if not _d27_pulse_bars.is_empty():
		var _b0: Dictionary = _d27_pulse_bars[0]
		var _hi_now := fposmod(_d27_level_t - float(_b0.get("phase_s", 0.83)), float(_b0.get("period_s", 2.4))) < float(_b0.get("hi_s", 1.2))
		_d27_pulse_hi = _hi_now
		for _pn in _d27_pulse_nodes:
			if _pn is TTPlatform:
				var _node := _pn as TTPlatform
				_node.set_live_rect(_node.rect)
	if not _d27_beat_rows.is_empty():
		var _r0: Dictionary = _d27_beat_rows[0]
		var _on_now := fposmod(_d27_level_t - float(_r0.get("phase_s", -0.28)), float(_r0.get("period_s", 2.4))) < float(_r0.get("on_s", 1.2))
		_d27_beat_on = _on_now
		for _fills in _d27_beat_fills:
			for _fn in _fills:
				if _fn is TTPlatform:
					(_fn as TTPlatform).set_collision_disabled(not _on_now)
					(_fn as TTPlatform).visible = _on_now
	# L135: arm the respawn burst (0.5 s after this respawn). The
	# current burst (if any) keeps running; the drops keep falling.
	# Splash blobs clear (they would freeze during the blackout).
	_d27_rain_splashes = []
	_d27_rain_respawn_t = _d27_level_t
	_d27_publish()


# Door 20 D20-1 (05 Dec 2026): the L096 slab crush. The hero is
# crushed iff his HEAD-CENTRE point (feet - 39 px) is inside the
# slab's LONG ARM rect (local s in [0, length], |t| <=
# thickness/2). The win-run hero's head-centre rides the TAIL
# side (s < 0) and survives, so the crush is long-arm only
# (proven from the official win-attempt hero track). Runs AFTER
# the win check in _physics_process, so the win wins ties.
func _d20_crush_step() -> void:
	if _d20_slab == null or not is_instance_valid(_d20_slab):
		return
	if dead or level_completed:
		return
	var pivot: Vector2 = _d20_slab.d20_get_slab_pivot()
	var angle := deg_to_rad(_d20_slab.d20_live_angle())
	var head := player.feet_pos() + Vector2(0.0, -39.0)
	var dx := head.x - pivot.x
	var dy := head.y - pivot.y
	var c := cos(angle)
	var s := sin(angle)
	var local_s := dx * c + dy * s
	var local_t := -dx * s + dy * c
	# Door 20 fix round 1 (F-M5, 05 Dec 2026): the crush s-range
	# is [0, length] in BOTH modes. D20-FIX31's premise was false:
	# at the kill frame the NM hero has local_s +253.7 -- IDENTICAL
	# to the normal hero (the mirrored angle produces the same
	# positive local_s for the mirrored position) -- so the long arm
	# is at local_s in [0, +length] in both modes, and FIX31's NM
	# range [-length, 0] tested the TAIL side (empty room), which is
	# why the NM slab never crushed (0 deaths in 20 s over two full
	# cycles while the slab passed the mirrored kill angle). There is
	# no mirrored branch any more; the arm side is tested always.
	var _s_min := 0.0
	var _s_max := _d20_slab.d20_slab_length
	if local_s >= _s_min and local_s <= _s_max and absf(local_t) <= _d20_slab.d20_slab_thickness * 0.5:
		_die()

# Door 16 D16-10 (02 Dec 2026): reset the D16 attempt state (called
# from set_d16_extras at load and from _retry). The door snaps back
# to home (L076/L077 slide state clears; the L080 teleported door
# returns home); the L076 pit closes; the L079 door hides again,
# the notch + load mass return, the saws go dormant again; the L080
# sweep clears. The platform / hazard nodes reset via their own
# reset_state() in _retry (gap filler snaps back, sweeper re-parks,
# pistons restart, elevator to the bottom).
func _d16_reset() -> void:
	# Capture the scripted phase BEFORE clearing it: a retry
	# mid-hang/launch must restore the player's physics (the hang
	# and the launch both freeze it).
	var _was_scripted := _d16_wrap_phase == "launch" or _d16_wrap_phase == "hang"
	_d16_level_t = 0.0
	_d16_slide_idx = 0
	_d16_slide_phase = ""
	_d16_slide_t = 0.0
	_d16_slide_cur = {}
	_d16_pit_open = false
	_d16_launch_fired = false
	_d16_spb_delay = -1.0
	_d16_prev_grounded = false
	_d16_reveal_phase = "waiting" if not _d16_reveal.is_empty() else ""
	_d16_reveal_t = 0.0
	_d16_wrap_phase = ""
	_d16_wrapped = false
	_d16_walk_t = 0.0
	_d16_hang_t = 0.0
	_d16_tp_phase = "waiting" if not _d16_teleport.is_empty() else ""
	_d16_tp_t = 0.0
	_d16_sweep_x = 0.0
	_d16_sweeping = false
	_d16_rest_at = -1.0
	_d16_sweep_dir = -1.0
	_d16_tp_off_dir = 1.0
	_d16_flee_dir = 1.0
	_d16_sweep_delay = 4.7
	if player != null and is_instance_valid(player):
		_d16_prev_hero_cx = player.global_position.x
		if _was_scripted:
			player.visible = true
			player.set_physics_process(true)
	# A slid / teleported door snaps back to its home centre (the
	# D15 slide reset pattern); the L079 door hides again below.
	if door != null and _d16_level_id in ["L076", "L077", "L080"]:
		door.set_live_centre(_door_home)
		door_cx = _door_home.x
	if door != null and _d16_level_id == "L079":
		# At load there is NO door (reveal only).
		door.set_active(false)
	for saw in _d16_saws:
		(saw as TTHazard).set_dormant(true)
	if _d16_notch != null:
		_d16_notch.set_retracted(false)
		_d16_notch.modulate = Color(1, 1, 1, 1)
	if _d16_load_mass != null:
		_d16_load_mass.set_retracted(false)
	if _d16_slide_segment != null:
		# The P5 slide is cleared by the platform reset_state()
		# (position = start_pos); nothing to do here.
		pass
	# Rev. 4.4: the L077 latch re-arms on retry (the piston nodes
	# clear their own trigger/freeze state in reset_state()); the
	# L079 wall cap returns (it fades again on the next first wrap).
	_d16_b_triggered = false
	_d16_cap_fade_t = -1.0
	_d16_cap_faded = false
	if _d16_cap != null:
		_d16_cap.modulate = Color(1, 1, 1, 1)
		_d16_cap.visible = true
	queue_redraw()


# Door 15 D15-2 (02 Dec 2026): the door-slide animation step.
# "pending": the slide delay (delay_s, 0.05 s) elapses after the
# qualifying exit, then the door slides linearly from home to
# home+dx over duration_s (0.30 s, +98 px). "slid" is terminal
# for the attempt: the door stays slid while the hero lives (A2:
# slid 30.50->35.70) and resets only on retry (D15-RUNTIME-5:
# the official's ~1.06 s snap-back after death cannot run inside
# the frozen death-hold -- the D10/D12 steps are frozen while
# dead, so the snap-back is the retry reset, not a hold timer).
# Runs every physics frame in _physics_process, BEFORE the wrap
# early-return, so the slide starts during the off-screen gap
# (the delay is shorter than the gap) and keeps animating while
# the hero is off-screen.
func _d15_slide_step(delta: float) -> void:
	if _d15_slide.is_empty() or door == null:
		return
	if _d15_slide_state == "pending":
		_d15_slide_t += delta
		if _d15_slide_t >= float(_d15_slide.get("delay_s", 0.0)):
			_d15_slide_state = "sliding"
			_d15_slide_t = 0.0
	elif _d15_slide_state == "sliding":
		_d15_slide_t += delta
		var dur := float(_d15_slide.get("duration_s", 0.3))
		var f := clampf(_d15_slide_t / dur, 0.0, 1.0)
		var cx := lerpf(_d15_slide_home.x,
			_d15_slide_home.x + float(_d15_slide.get("dx", 0.0)), f)
		door.set_live_centre(Vector2(cx, _d15_slide_home.y))
		door_cx = cx
		if f >= 1.0:
			_d15_slide_state = "slid"


# Door 15 D15 (02 Dec 2026, fix round): the floor-wave arming poll.
# Runs every physics frame in _physics_process, right after the
# door-slide step (same frame position: frozen during the death-hold,
# so no arming while dead). When a wave-master retract segment has
# fired (P2 on L074), arm the floor wave on every floor-wave hazard
# (each segment's rise starts at its own floor_wave delay after the
# arm). Latched per attempt; _d15_reset clears it.
func _d15_wave_step(_delta: float) -> void:
	if _d15_wave_armed:
		return
	for p in platforms:
		if p is TTPlatform:
			var pl := p as TTPlatform
			if pl.kind == "pillar_retract" and pl.retract_wave_master and pl.retract_fired:
				_d15_wave_armed = true
				for h in hazards:
					if h is TTHazard:
						(h as TTHazard).arm_floor_wave()
				return


# Door 16 D16-10 (02 Dec 2026): the D16 step functions (L076-
# L080 only; every one no-ops when its level/field is absent).
# They run in _physics_process in the D12/D13/D15 frame position
# (frozen during the death-hold, reset on retry).

func _d16_open_pit() -> void:
	# L076 slide step 2 opens the pit: the middle walk-band segment
	# [92,384,48,16] loses its collision (the hero falls through the
	# gap; the pit is x92-140 at y384, spec §6 L076).
	if _d16_pit_segment != null:
		_d16_pit_segment.set_retracted(true)
	_d16_pit_open = true


func _d16_slide_step(_delta: float) -> void:
	# L076/L077 door_slide (array form). Fires step by step: the
	# trigger is a hero-cx crossing (hero_cx_ge / hero_cx_le) with
	# the spec's extra conditions (L076 step 1: grounded + moving
	# right; step 2: moving left). A wrap step slides off-frame
	# right, re-enters from the left, and settles at settle_x (a
	# door RECT left edge; the runtime converts to centre +16).
	# A plain step slides the door dx (and the L077 P5 segment by
	# the same dx) at speed_px_s; opens_pit opens the L076 pit.
	if _d16_slide_steps.is_empty() or door == null:
		return
	if _d16_slide_phase == "":
		if _d16_slide_idx >= _d16_slide_steps.size():
			return
		var step0: Dictionary = _d16_slide_steps[_d16_slide_idx]
		var trig := str(step0.get("trigger", ""))
		var tx := float(step0.get("trigger_x", 0.0))
		var cx0 := player.global_position.x
		var fired := false
		if trig == "hero_cx_ge" and cx0 >= tx:
			fired = true
		if trig == "hero_cx_le" and cx0 <= tx:
			fired = true
		if fired and _d16_level_id == "L076" and _d16_slide_idx == 0:
			if not player.is_on_floor() or player.velocity.x <= 0.0:
				fired = false
		if fired and _d16_level_id == "L076" and _d16_slide_idx == 1:
			if player.velocity.x >= 0.0:
				fired = false
		if not fired:
			return
		_d16_slide_cur = step0
		_d16_slide_t = 0.0
		if bool(step0.get("wrap", false)):
			_d16_slide_phase = "off"
			_d16_slide_from = door.centre.x
			_d16_slide_to = 1298.0
		else:
			_d16_slide_phase = "sliding"
			_d16_slide_from = door.centre.x
			_d16_slide_to = door.centre.x + float(step0.get("dx", 0.0))
		return
	# Rev. 4.4 (R-B5): the L076 wrap flee legs — the exit leg runs at the
	# step's speed_px_s (520, constant); then the door waits off-frame
	# (D16_SLIDE_WAIT_S, 0.20 s, invisible); then it re-enters with an
	# ease-out quadratic over D16_SLIDE_ENTER_S (0.33 s, decelerating,
	# rev. 4.5 cycle 2). Total ≈ 0.80 s. The plain "sliding" phase
	# below is untouched.
	var step: Dictionary = _d16_slide_cur
	var speed := float(step.get("speed_px_s", 160.0))
	if _d16_slide_phase == "off":
		var ncx := door.centre.x + speed * _delta
		if ncx >= _d16_slide_to:
			door.set_live_centre(Vector2(-18.0, door.centre.y))
			door_cx = -18.0
			_d16_slide_phase = "waiting"
			_d16_slide_t = 0.0
		else:
			door.set_live_centre(Vector2(ncx, door.centre.y))
			door_cx = ncx
	elif _d16_slide_phase == "waiting":
		_d16_slide_t += _delta
		if _d16_slide_t >= D16_SLIDE_WAIT_S:
			_d16_slide_phase = "entering"
			_d16_slide_t = 0.0
			_d16_slide_from = -18.0
			_d16_slide_to = float(step.get("settle_x", 100.0)) + 16.0
	elif _d16_slide_phase == "entering":
		_d16_slide_t += _delta
		var u := clampf(_d16_slide_t / D16_SLIDE_ENTER_S, 0.0, 1.0)
		var e := 1.0 - (1.0 - u) * (1.0 - u)
		var ncx2 := lerpf(_d16_slide_from, _d16_slide_to, e)
		if u >= 1.0:
			door.set_live_centre(Vector2(_d16_slide_to, door.centre.y))
			door_cx = _d16_slide_to
			_d16_slide_idx += 1
			_d16_slide_cur = {}
			_d16_slide_phase = ""
		else:
			door.set_live_centre(Vector2(ncx2, door.centre.y))
			door_cx = ncx2
	elif _d16_slide_phase == "sliding":
		var dirn := signf(_d16_slide_to - _d16_slide_from)
		var ncx3 := door.centre.x + dirn * speed * _delta
		var done := false
		if dirn > 0.0 and ncx3 >= _d16_slide_to:
			done = true
		if dirn < 0.0 and ncx3 <= _d16_slide_to:
			done = true
		if done:
			door.set_live_centre(Vector2(_d16_slide_to, door.centre.y))
			door_cx = _d16_slide_to
			if _d16_slide_segment != null:
				_d16_slide_segment.position.x = _d16_slide_segment.start_pos.x + float(step.get("dx", 0.0))
			if bool(step.get("opens_pit", false)):
				_d16_open_pit()
			_d16_slide_idx += 1
			_d16_slide_cur = {}
			_d16_slide_phase = ""
		else:
			door.set_live_centre(Vector2(ncx3, door.centre.y))
			door_cx = ncx3
			if _d16_slide_segment != null:
				var f := 0.0
				if _d16_slide_to != _d16_slide_from:
					f = (ncx3 - _d16_slide_from) / (_d16_slide_to - _d16_slide_from)
				_d16_slide_segment.position.x = _d16_slide_segment.start_pos.x + float(step.get("dx", 0.0)) * f


func _d16_wave_step(_delta: float) -> void:
	# L076 teeth wave trigger (MODEL M-A): fires when the hero
	# crosses trigger_x (680) moving TOWARD the door AND >= 1
	# death has occurred AND >= cooldown_s (11) has passed since
	# the last death. The death count is the runtime's `deaths`;
	# the time since the last death is the wave hazard's `elapsed`
	# (the attempt clock -- reset on retry). The hazard owns the
	# sweep. D16-NM (02 Dec 2026): the crossing direction is
	# derived from the (mirrored) door position -- door right of
	# the trigger => the hero crosses moving right (normal), door
	# left => moving left (nightmare). The sweep direction is
	# likewise derived -- the wave sweeps TOWARD the door (right
	# in normal, left in nightmare) -- and passed to the hazard.
	if _d16_wave == null or player == null:
		return
	var cx := player.global_position.x
	var toward_right := door_cx > _d16_wave.wave_trigger_x
	var crossed := false
	if toward_right:
		crossed = _d16_prev_hero_cx < _d16_wave.wave_trigger_x and cx >= _d16_wave.wave_trigger_x and cx > _d16_prev_hero_cx
	else:
		crossed = _d16_prev_hero_cx > _d16_wave.wave_trigger_x and cx <= _d16_wave.wave_trigger_x and cx < _d16_prev_hero_cx
	if crossed:
		if deaths >= 1 and _d16_wave.elapsed >= _d16_wave.wave_cooldown_s:
			var sweep_dir := 1.0 if door_cx > _d16_wave.rect.get_center().x else -1.0
			_d16_wave.start_teeth_wave(sweep_dir)
	_d16_prev_hero_cx = cx


# Door 16 recheck fix round 1 (02 Dec 2026, rev. 4.4, R-B3; rev. 4.5 cycle 2,
# F-4: trigger ~770): the L077 hero-gated piston latch. When the hero first
# crosses the S3 trigger_x (~770, read from the mirrored S3 node) moving
# TOWARD the door, trigger S3 + S3a (S3a applies its own 0.4 s delay) and
# freeze S1/S2 closed for the rest of the attempt. The crossing direction is
# derived from the (mirrored) door position (the _d16_wave_step pattern).
# Updates _d16_prev_hero_cx itself (L077 has no wave to do it).
func _d16_b_step(_delta: float) -> void:
	if _d16_level_id != "L077" or player == null or _d16_b_s3 == null:
		return
	var cx := player.global_position.x
	if not _d16_b_triggered:
		var tx := _d16_b_s3.piston_trigger_x
		var toward_right := door_cx > tx
		var crossed := false
		if toward_right:
			crossed = _d16_prev_hero_cx < tx and cx >= tx and cx > _d16_prev_hero_cx
		else:
			crossed = _d16_prev_hero_cx > tx and cx <= tx and cx < _d16_prev_hero_cx
		if crossed:
			_d16_b_triggered = true
			_d16_b_s3.piston_trigger()
			if _d16_b_s3a != null:
				_d16_b_s3a.piston_trigger()
			for n in _d16_b_cyclers:
				(n as TTPlatform).piston_set_frozen(true)
	_d16_prev_hero_cx = cx


func _d16_c_step(_delta: float) -> void:
	# L078: gap filler + launch zone + SPB start. On LANDING on the
	# left bar (feet ~240, cx in [672,864]) the gap filler retracts;
	# the SPB start is delayed 1.27 s after the launch in normal mode
	# (1.07 s in nightmare, the mirror edge-touch — D16-DATA-3).
	if _d16_spb_delay >= 0.0:
		_d16_spb_delay -= _delta
		if _d16_spb_delay < 0.0 and _d16_spb != null:
			_d16_spb.warp_sweeper_start()
	# a landing inside the launch zone x[690,720] ALSO fires the
	# super-launch (constant-velocity rise 160 px at 160 px/s, vx
	# capped at 120 px/s -- the measured win arc, D16-DATA-5) and
	# starts the SPB sweep (it appears at x_from when the launch
	# fires, NOT at the apex -- apex-start makes the first SPB
	# intercept physically infeasible, D16-DATA-3). One launch per
	# attempt; the filler retract is idempotent.
	# Rev. 4.4 cycle 1 (R-B6): boarding the elevator starts its
	# rise. Rev. 4.5 cycle 2 (F-5): PROXIMITY starts it — the
	# official rises when the hero is ~54 px away, before
	# boarding, so the trigger is the hero's feet coming within
	# D16_ELEV_PROX_PX of the elevator's live rect (checked every
	# frame, airborne included — the official hero is mid-jump
	# when it rises). Boarding (feet on the top) still starts it
	# as a fallback. elevator_start() is idempotent; the
	# `start_on_board` data flag still gates waiting-at-bottom
	# (platform_node), but the trigger law itself is proximity.
	if _d16_elevator != null and player != null:
		var er: Rect2 = _d16_elevator.call("live_rect")
		var ef: Vector2 = player.feet_pos()
		var boarded := player.is_on_floor() and absf(ef.y - er.position.y) <= 4.0 and ef.x >= er.position.x - 4.0 and ef.x <= er.end.x + 4.0
		var near := ef.x >= er.position.x - D16_ELEV_PROX_PX and ef.x <= er.end.x + D16_ELEV_PROX_PX
		if boarded or near:
			_d16_elevator.elevator_start()
	if _d16_launch_zone.is_empty() or player == null:
		return
	var grounded := player.is_on_floor()
	var feet := player.feet_pos()
	if grounded and not _d16_prev_grounded:
		# The launch bar (derived from the level data in
		# set_d16_extras; falls back to the normal-mode right
		# bar [672,864] if not found). The old code hardcoded
		# [672,864], which is wrong in nightmare mode.
		var bar_x0 := 672.0
		var bar_x1 := 864.0
		if _d16_launch_bar != Rect2():
			bar_x0 = _d16_launch_bar.position.x
			bar_x1 = _d16_launch_bar.end.x
		if absf(feet.y - 240.0) <= 4.0 and feet.x >= bar_x0 and feet.x <= bar_x1:
			if _d16_gap_filler != null:
				_d16_gap_filler.gap_retract()
			var xr: Variant = _d16_launch_zone.get("x_range", [])
			if not _d16_launch_fired and typeof(xr) == TYPE_ARRAY and (xr as Array).size() == 2 and feet.x >= float(xr[0]) and feet.x <= float(xr[1]):
				_d16_launch_fired = true
				player.start_zone_launch(-160.0, float(_d16_launch_zone.get("launch_rise_px", 160.0)), 120.0)
				# SPB start delay (D16-DATA-3, re-derived fix round
				# 2, 02 Dec 2026): anchored to the OFFICIAL first
				# touch (~540 normal, ~740 nightmare = mirror),
				# not the live gap-centre fall. delay = T_fall -
				# |touch_x - spb_start_cx| / speed, T_fall =
				# 2.333 s (measured). Normal: 2.333 - |540-368| /
				# 150 = 1.19 s (centre-on-touch); the SHIPPED
				# normal value is 1.27 s — the probe-proven value
				# (adjudication probe C: touch at (536.4, 636.9))
				# that also matches the official SPB appearance
				# (launch+1.20-1.27 s). Nightmare: 2.333 -
				# |740-952| / 150 = 0.92 s from the mirrored
				# touch (centre-on-touch). The SHIPPED
				# nightmare value is 1.07 s (see below) — the
				# centre-on-touch value fails downstream. The
				# old 0.25 s floor and the gap-centre derivation
				# are WITHDRAWN (circular — they assumed the
				# live fall position and never checked §4); the
				# old nightmare delay-0 branch is withdrawn
				# with them (with delay 0 the mirrored SPB
				# would be ~150 px short at arrival).
				_d16_spb_delay = 1.27
				if _d16_spb != null and _d16_gap_cx != 0.0 and _d16_spb.sweeper_speed_px_s > 0.0:
					var spb_cx := _d16_spb.sweeper_x_from + _d16_spb.rect.size.x * 0.5
					var lz_cx := (float(xr[0]) + float(xr[1])) * 0.5
					var touch_x := _d16_gap_cx - 107.0 * signf(lz_cx - _d16_gap_cx)
					if spb_cx >= touch_x:
						# Nightmare: the SPB approaches the touch
						# from the right. The formula value from
						# the mirrored touch is ~0.92 s
						# (centre-on-touch) — but the centre-on-
						# touch NM route FAILS downstream: the
						# SPB reaches x_to and goes inactive
						# (warp_used) ~0.05 s before the hero's
						# 3rd boarding (crossing probe, fix
						# round 2 cycle 1: tp=2 exit 487, hero
						# arrives t=8.88, SPB gone t=8.83). The
						# NORMAL touch is an EDGE touch (delay
						# 1.27, tp=1 overlap 9.1, hero at the
						# SPB's right edge), not a centre touch
						# — so the NM delay must mirror the EDGE
						# touch: SPB [742,782] at tp=1, hero at
						# its left edge (overlap ~9). That delay
						# is 2.333 - 190/150 = 1.07 s, inside
						# the adjudicated [0.9, 1.1] s window.
						# SHIPPED nightmare value (probe-proven,
						# fix round 2 cycle 1): 1.07 s — NM tp=1
						# (743.6, SPB [747,787], overlap 4.1),
						# tp=2 (571.8, overlap 15.0), tp=3
						# (366.8, overlap 15.0), PASS 0 deaths.
						_d16_spb_delay = 1.07
					# Normal mode (spb_cx < touch_x): keep the
					# probe-proven 1.27 s (the default above).
	_d16_prev_grounded = grounded


func _d16_reveal_step(delta: float) -> void:
	# L079 reveal (MODEL M-G, timer trigger): at level-time onset_s
	# (6.7 s) the reveal runs over duration_s (0.3 s) -- the notch
	# fades out (the recess opens), the load mass vanishes, the door
	# materialises, and the two gate saws appear (their patrol
	# restarts at rest via reset_state()). At load there is NO door,
	# NO notch-recess, and NO saw (set_d16_extras / _d16_reset).
	if _d16_reveal_phase == "" or _d16_reveal_phase == "done":
		return
	if _d16_reveal_phase == "waiting":
		if _d16_level_t >= float(_d16_reveal.get("onset_s", 6.7)):
			_d16_reveal_phase = "revealing"
			_d16_reveal_t = 0.0
		return
	if _d16_reveal_phase == "revealing":
		_d16_reveal_t += delta
		var dur := float(_d16_reveal.get("duration_s", 0.3))
		var f := clampf(_d16_reveal_t / dur, 0.0, 1.0)
		if _d16_notch != null:
			_d16_notch.modulate = Color(1, 1, 1, 1.0 - f)
		if f >= 1.0:
			if _d16_notch != null:
				_d16_notch.set_retracted(true)
				_d16_notch.modulate = Color(1, 1, 1, 1)
			if _d16_load_mass != null:
				_d16_load_mass.set_retracted(true)
			if door != null:
				door.set_active(true)
			for saw in _d16_saws:
				(saw as TTHazard).set_dormant(false)
				(saw as TTHazard).reset_state()
			_d16_reveal_phase = "done"
			queue_redraw()


func _d16_in_scripted() -> bool:
	# True while the L079 hero is in scripted movement (launch rise
	# / under-bar hang): platform + hazard collision are ignored and
	# the fall-death check is suppressed (the D15 M3 pattern).
	return _d16_wrap_phase == "launch" or _d16_wrap_phase == "hang"


func _d16_wrap_step(delta: float) -> bool:
	# L079 vertical wrap + launch + under-bar hang (MODEL M-H/M-I).
	# Returns true when the rest of the frame must be skipped
	# (scripted movement, or the exact frame of a bottom->top wrap).
	# Launch trigger MODEL: landing on the bar + continuous rightward
	# walking 0.7 s. The launch rises at constant speed (gravity
	# suspended) through the top edge, wraps to the bottom, and the
	# hang catches the hero under the bar (feet 386). The hang steers
	# left/right at run speed (scripted, physics frozen); a JUMP (or
	# DOWN) input -- or the 5 s failsafe -- drops him (nudge down 2 px
	# clear of the bar, physics resumes). A bottom exit after the drop
	# wraps to the top with momentum preserved; he falls onto the bar
	# at the door. Top exit re-enters at the bottom still moving up.
	if _d16_level_id != "L079" or player == null:
		return false
	if _d16_wrap_phase == "":
		if player.is_on_floor() and absf(player.feet_pos().y - 336.0) <= 4.0 and player.input_dir() == int(_d16_wrap_dir) and player.velocity.x * _d16_wrap_dir > 100.0:
			_d16_walk_t += delta
			if _d16_walk_t >= 0.7:
				_d16_wrap_phase = "launch"
				_d16_wrapped = false
				player.velocity = Vector2.ZERO
				player.set_physics_process(false)
		else:
			_d16_walk_t = 0.0
		return false
	if _d16_wrap_phase == "launch":
		player.global_position.y -= _d16_launch_vy * delta
		if player.global_position.y - player.ph * 0.5 < 0.0:
			player.global_position.y = 720.0 - player.ph * 0.5
			_d16_wrapped = true
		if _d16_wrapped and player.feet_pos().y <= 386.0:
			player.global_position.y = 386.0 - player.ph * 0.5
			_d16_wrap_phase = "hang"
			_d16_hang_t = 0.0
			# Rev. 4.4 (R-A1): the wall cap fades on the first
			# wrap-hang (started ~0.07 s earlier, see below).
			if not _d16_cap_faded and _d16_cap != null:
				_d16_cap_faded = true
				_d16_cap_fade_t = 0.0
		elif _d16_wrapped and not _d16_cap_faded and _d16_cap != null and player.feet_pos().y <= 386.0 + _d16_launch_vy * _d16_cap_fade_lead_s:
			# Rev. 4.5 cycle 2 (F-7): the official cap fade starts
			# ~0.07 s BEFORE the hang settles (fade onset
			# (401.90, 401.933], hang 401.97) — start it while
			# still rising, once the hero is one lead interval
			# from the hang. The hang branch above is the
			# fallback if this window is skipped.
			_d16_cap_faded = true
			_d16_cap_fade_t = 0.0
		return true
	if _d16_wrap_phase == "hang":
		_d16_hang_t += delta
		var dirn := player.input_dir()
		player.global_position.x = clampf(player.global_position.x + float(dirn) * player.run_speed * delta, 20.0, 1260.0)
		var want_drop := Input.is_action_just_pressed("jump") or Input.is_action_pressed("move_down") or player.jump_override_edge
		if player.jump_override_edge:
			player.jump_override_edge = false
		if want_drop or _d16_hang_t >= 5.0:
			player.global_position.y += 2.0
			player.velocity = Vector2.ZERO
			player.set_physics_process(true)
			_d16_wrap_phase = "drop_fall"
		return true
	if _d16_wrap_phase == "drop_fall":
		if player.feet_pos().y > 720.0:
			player.global_position.y = player.ph * 0.5
			_d16_wrap_phase = ""
			return true
		return false
	return false


# Door 16 recheck fix round 1 (02 Dec 2026, rev. 4.4, R-A1): the L079
# wall-cap fade. Once started (first wrap-hang), the cap's alpha falls
# 1 -> 0 over 0.3 s, then it hides. Restored by _d16_reset on retry.
func _d16_cap_step(delta: float) -> void:
	if _d16_level_id != "L079" or _d16_cap == null or _d16_cap_fade_t < 0.0:
		return
	_d16_cap_fade_t += delta
	var f := clampf(_d16_cap_fade_t / 0.3, 0.0, 1.0)
	_d16_cap.modulate = Color(1, 1, 1, 1.0 - f)
	if f >= 1.0:
		_d16_cap.visible = false
		_d16_cap_fade_t = -1.0


func _d16_sweep_step(delta: float) -> void:
	# L080 door teleport + sweep + flee (MODEL M-N/M-O). The door
	# teleports when the hero reaches teleport_trigger_cx (1000)
	# moving toward the original door: slide off 0.5 s, absent
	# 0.7 s, reappear and slide to rest [108,344,32,40] (centre
	# 124,384) in 0.4 s. The sweep starts `trigger` seconds after
	# the door reaches rest (parsed from the sweep trigger string
	# "teleport+4.7s" -- a trigger delay, NOT scaled in
	# nightmare): a full-height wall of death sweeps at
	# speed_px_s (185); the hero dies when his cx is inside the
	# swept region. The door flees at flee_speed_px_s (120) once
	# the hero is within flee_trigger_dist (200 px) -- latched,
	# clamped to the room so the level stays winnable; the hero
	# (243) catches it. D16-NM (02 Dec 2026): every direction is
	# derived from the (mirrored) data at runtime -- the trigger
	# fires on a crossing TOWARD the original door (right in
	# normal, left in nightmare); the door slides off AWAY from
	# the rest (right in normal, left in nightmare) and re-enters
	# from the rest side; the sweep starts from the edge OPPOSITE
	# the rest (right in normal, left in nightmare) and sweeps
	# toward it; the flee runs AWAY from the hero at the flee
	# moment (right in normal, left in nightmare), latched.
	if _d16_teleport.is_empty() or player == null or door == null:
		return
	var cx := player.global_position.x
	var rest_cx := float((_d16_teleport.get("rest", [108, 344, 32, 40]) as Array)[0]) + 16.0
	if _d16_tp_phase == "waiting":
		var trig := float(_d16_teleport.get("teleport_trigger_cx", 1000.0))
		var toward_right := door.centre.x > trig
		var fired := false
		if toward_right:
			fired = cx >= trig and player.velocity.x > 0.0
		else:
			fired = cx <= trig and player.velocity.x < 0.0
		if fired:
			_d16_tp_phase = "off"
			_d16_tp_t = 0.0
			_d16_tp_from = door.centre.x
			# Slide off AWAY from the rest (rest left => off
			# right; rest right => off left).
			_d16_tp_off_dir = 1.0 if rest_cx < 640.0 else -1.0
			_d16_tp_to = 1300.0 if _d16_tp_off_dir > 0.0 else -20.0
		return
	if _d16_tp_phase == "off":
		_d16_tp_t += delta
		var f := clampf(_d16_tp_t / 0.5, 0.0, 1.0)
		var ncx := lerpf(_d16_tp_from, _d16_tp_to, f)
		door.set_live_centre(Vector2(ncx, door.centre.y))
		door_cx = ncx
		if f >= 1.0:
			door.set_active(false)
			_d16_tp_phase = "absent"
			_d16_tp_t = 0.0
		return
	if _d16_tp_phase == "absent":
		_d16_tp_t += delta
		if _d16_tp_t >= 0.7:
			var rest: Variant = _d16_teleport.get("rest", [108, 344, 32, 40])
			door.set_active(true)
			# Re-enter from the REST side (rest left => from
			# x-18; rest right => from x1298) and slide to rest.
			var enter_x := -18.0 if rest_cx < 640.0 else 1298.0
			door.set_live_centre(Vector2(enter_x, float(rest[1]) + 40.0))
			door_cx = enter_x
			_d16_tp_phase = "in"
			_d16_tp_t = 0.0
			_d16_tp_from = enter_x
			_d16_tp_to = float(rest[0]) + 16.0
		return
	if _d16_tp_phase == "in":
		_d16_tp_t += delta
		var f2 := clampf(_d16_tp_t / 0.4, 0.0, 1.0)
		var ncx2 := lerpf(_d16_tp_from, _d16_tp_to, f2)
		door.set_live_centre(Vector2(ncx2, door.centre.y))
		door_cx = ncx2
		if f2 >= 1.0:
			_d16_tp_phase = "rest"
			_d16_rest_at = _d16_level_t
			# Parse the sweep delay from the trigger string
			# ("teleport+4.7s" -> 4.7). Unparseable => 4.7.
			var trg_s := str(_d16_sweep.get("trigger", "teleport+4.7s"))
			var plus := trg_s.find("+")
			if plus >= 0:
				var num_s := trg_s.substr(plus + 1).trim_suffix("s")
				if num_s.is_valid_float():
					_d16_sweep_delay = float(num_s)
		return
	if _d16_tp_phase == "rest" or _d16_tp_phase == "fleeing":
		if _d16_rest_at >= 0.0 and _d16_level_t >= _d16_rest_at + _d16_sweep_delay and not _d16_sweeping:
			_d16_sweeping = true
			# Start from the edge OPPOSITE the rest (rest left
			# => from the right, sweeping left; rest right =>
			# from the left, sweeping right).
			_d16_sweep_dir = -1.0 if rest_cx < 640.0 else 1.0
			_d16_sweep_x = 1280.0 if _d16_sweep_dir < 0.0 else 0.0
			queue_redraw()
		if _d16_tp_phase == "rest":
			var dist := absf(cx - door.centre.x)
			if dist < float(_d16_teleport.get("flee_trigger_dist", 200.0)):
				_d16_tp_phase = "fleeing"
				# Latch the flee direction: AWAY from the hero
				# (hero left of the door => flee right; hero
				# right => flee left).
				_d16_flee_dir = 1.0 if door.centre.x >= cx else -1.0
		if _d16_tp_phase == "fleeing":
			var nx := door.centre.x + _d16_flee_dir * float(_d16_teleport.get("flee_speed_px_s", 120.0)) * delta
			nx = clampf(nx, 18.0, 1262.0)
			door.set_live_centre(Vector2(nx, door.centre.y))
			door_cx = nx
		if _d16_sweeping:
			_d16_sweep_x += _d16_sweep_dir * float(_d16_sweep.get("speed_px_s", 185.0)) * delta
			queue_redraw()
			# Rev. 4.4 (S-3): the kill line is the SLANTED edge at the
			# hero's feet, not the vertical top edge — the edge at
			# feet-y sits D16_SWEEP_SLANT * (feet_y - kink) px ahead
			# of the top edge in the sweep direction (160 px at feet
			# y384, i.e. the kill is ~0.86 s later than the vertical
			# kill). Above the kink the offset is 0.
			var kill_off := D16_SWEEP_SLANT * maxf(player.feet_pos().y - D16_SWEEP_KINK_Y, 0.0)
			var kill_x := _d16_sweep_x - _d16_sweep_dir * kill_off
			if (_d16_sweep_dir < 0.0 and cx > kill_x) or (_d16_sweep_dir > 0.0 and cx < kill_x):
				_die()
		return


# Door 15 D15-1/D15-2/D15-3 (02 Dec 2026): the wrap detector.
# Runs in _physics_process after the D12/D13/D15-slide steps and
# before the hazard / fall / door checks. Exit thresholds are the
# body's leading edge crossing the room edge: feet past the bottom
# (y720), head past the top (y0), body edge past a side (x0 /
# x1280). A wrap is NOT started while already wrapping, dead, or
# completed. Returns true when a wrap started (the caller then
# skips the rest of the frame, like the teleport early-return).
func _d15_wrap_detect() -> bool:
	if not d15_wrap_enabled or d15_wrapping or player == null:
		return false
	var c := player.global_position
	var hw := player.pw * 0.5
	var hh := player.ph * 0.5
	var axes := Vector2.ZERO
	var edge := ""
	if c.y + hh > D15_WRAP_ROOM_H:
		axes.y = 1.0
		edge = "bottom"
	elif c.y - hh < 0.0:
		axes.y = -1.0
		edge = "top"
	if c.x - hw < 0.0:
		axes.x = -1.0
		edge = "left" if edge == "" else edge + "+left"
	elif c.x + hw > D15_WRAP_ROOM_W:
		axes.x = 1.0
		edge = "right" if edge == "" else edge + "+right"
	if axes == Vector2.ZERO:
		return false
	_d15_start_wrap(axes, edge)
	return true


# Door 15 D15-1 (02 Dec 2026): start the off-screen gap. The
# player is hidden + frozen (velocity PRESERVED -- the hero keeps
# falling after re-entry; the teleport zeroes velocity, the wrap
# must not). The wrap event fires NOW, at the exit (the
# exit_bottom name): the slide + hazards take their own delays
# from here (D15-RUNTIME-4: the C teeth pop is measured 0.034 s
# after the 3rd bottom-wrap RE-ENTRY, so firing at the exit pops
# them ~0.08 s early -- unobservable in play, the hero is still
# off-screen and cannot reach the teeth before they are up).
func _d15_start_wrap(axes: Vector2, edge: String) -> void:
	d15_wrapping = true
	d15_wrap_edge = edge
	_d15_wrap_axes = axes
	_d15_wrap_t = 0.0
	d15_wrap_exit_centre = player.global_position
	d15_wrap_drift_x = 0.0
	if axes.y > 0.0:
		d15_bottom_wrap_count += 1
	_d15_fire_wrap_event(edge, d15_wrap_exit_centre.x)
	player.visible = false
	player.set_physics_process(false)


# Door 15 D15-2/D15-3 (02 Dec 2026): the wrap event. Bottom exit
# only: the door slide fires when the exit centre-x falls inside
# its window while the door is at rest; every exit_bottom hazard
# decides for itself (window form: exit centre-x in window;
# wrap-count form: this bottom-wrap's count). Non-bottom exits
# fire nothing (the slide + teeth are bottom-exit triggers).
func _d15_fire_wrap_event(edge: String, exit_cx: float) -> void:
	if edge != "bottom" and not edge.begins_with("bottom+"):
		return
	if not _d15_slide.is_empty() and _d15_slide_state == "waiting":
		var xmin := float(_d15_slide.get("x_min", 0.0))
		var xmax := float(_d15_slide.get("x_max", 0.0))
		if exit_cx >= xmin and exit_cx <= xmax:
			_d15_slide_state = "pending"
			_d15_slide_t = 0.0
	for h in hazards:
		if h is TTHazard:
			(h as TTHazard).fire_exit_bottom("bottom", exit_cx,
				d15_bottom_wrap_count)
			# Door 15 recheck fix round 1 (G-1): the L072 saw row
			# slides when a bottom-wrap exit falls left of disc
			# 4's rest centre (x452). Each saw hazard decides for
			# itself (only the L072 saws carry `saw_shift`); the
			# shift latches per attempt and resets on retry via
			# the hazards' reset_state().
			(h as TTHazard).fire_saw_shift(exit_cx)


# Door 15 D15-1 (02 Dec 2026): the off-screen gap step. The
# player is frozen, so the runtime applies steering itself: the
# live input direction moves the re-entry x at run speed, bound
# to +-48 px (spec §7 D15-1 -- the theoretical full-steering
# drift is 243 px/s x 0.13 s ~= 32 px). At gap end the hero
# re-enters at the opposite edge and physics resumes.
func _d15_wrap_step(delta: float) -> void:
	_d15_wrap_t += delta
	if player != null and is_instance_valid(player):
		var dir := player.input_dir()
		if dir != 0:
			d15_wrap_drift_x = clampf(d15_wrap_drift_x
				+ float(dir) * player.run_speed * delta,
				-D15_WRAP_DRIFT_MAX, D15_WRAP_DRIFT_MAX)
	if _d15_wrap_t >= D15_WRAP_GAP_S:
		_d15_finish_wrap()


# Door 15 D15-1 (02 Dec 2026): re-enter at the opposite edge.
# Vertical wraps translate y by the room height (x preserved +
# drift); horizontal wraps translate x by the room width (y
# preserved -- the L073 ledge re-entry must land ON the ledge,
# so y is exact, never drifted); double wraps translate both.
# The re-entry centre-x is clamped inside the room so a large
# drift can never park the hero off-screen on the far side.
# Velocity is untouched (preserved from the exit).
# Door 15 D15-RUNTIME-8 (02 Dec 2026, fix cycle 1): the re-entry
# centre-y is ALSO clamped inside the room. A bottom wrap exits
# at feet ~721-731, so the pure translation re-enters at feet
# ~1-11 with the head (feet - 39) above y0 -- and the exit
# detector's top condition (head past y0) fires a top wrap on
# the very next frame, which re-enters at the bottom (feet
# ~721), which fires a bottom wrap: an infinite top<->bottom
# loop that burns autopilot waypoints (L071/L072/L073 iter1:
# waypoints exhausted in ~2 s, hero cycling top/bottom) and
# embeds the hero in solids on bottom re-entry (L074 iter1:
# re-entered inside stump P1, feet 578). Clamping the centre-y
# to [ph/2, 720 - ph/2] re-enters a bottom wrap at feet 39
# (head exactly at y0, no top trigger) and a top wrap at feet
# 720 (not > 720, no bottom trigger); a side wrap's y is
# preserved (the L073 ledge re-entry at feet 482 is inside the
# band, untouched). The 37 px shift is unobservable in play
# (0.06 s of fall at terminal velocity) and matches the
# official's first visible frame (feet ~30-45, spec §6).
func _d15_finish_wrap() -> void:
	d15_wrapping = false
	if player == null or not is_instance_valid(player):
		d15_wrap_edge = ""
		_d15_wrap_axes = Vector2.ZERO
		return
	var pos := player.global_position
	if _d15_wrap_axes.y > 0.0:
		pos.y -= D15_WRAP_ROOM_H
	elif _d15_wrap_axes.y < 0.0:
		pos.y += D15_WRAP_ROOM_H
	if _d15_wrap_axes.x < 0.0:
		pos.x += D15_WRAP_ROOM_W
	elif _d15_wrap_axes.x > 0.0:
		pos.x -= D15_WRAP_ROOM_W
	pos.x = clampf(pos.x + d15_wrap_drift_x,
		player.pw * 0.5, D15_WRAP_ROOM_W - player.pw * 0.5)
	pos.y = clampf(pos.y, player.ph * 0.5,
		D15_WRAP_ROOM_H - player.ph * 0.5)
	player.global_position = pos
	player.visible = true
	player.set_physics_process(true)
	d15_wrap_edge = ""
	_d15_wrap_axes = Vector2.ZERO


# Door 15 D15 (02 Dec 2026): reset the wrap + slide state for a
# fresh attempt (called from _retry). The bottom-wrap count
# restarts (the C teeth fire on the 3rd bottom wrap OF THE
# ATTEMPT); the door snaps back to home (D15-RUNTIME-5) and the
# hazards reset via their own reset_state() in _retry.
func _d15_reset() -> void:
	if d15_wrapping and player != null and is_instance_valid(player):
		player.visible = true
		player.set_physics_process(true)
	d15_wrapping = false
	d15_wrap_edge = ""
	d15_wrap_exit_centre = Vector2.ZERO
	d15_wrap_drift_x = 0.0
	d15_bottom_wrap_count = 0
	_d15_wrap_t = 0.0
	_d15_wrap_axes = Vector2.ZERO
	if not _d15_slide.is_empty():
		_d15_slide_state = "waiting"
		_d15_slide_t = 0.0
		door_cx = _d15_slide_home.x
		if door != null:
			door.set_live_centre(_d15_slide_home)
	_d15_wave_armed = false


# Door 12 D12: find a platform by its data rect's (w, h, top) --
# mirror-invariant (nightmare mirrors x only). Null if absent.
func _d12_find_platform(w: float, h: float, top: float) -> TTPlatform:
	for p in platforms:
		if p is TTPlatform:
			var r := (p as TTPlatform).rect
			if r.size == Vector2(w, h) and r.position.y == top:
				return p as TTPlatform
	return null


# Door 12 D12: find a hazard by its rect's (w, h, top). Null if absent.
func _d12_find_hazard(w: float, h: float, top: float) -> TTHazard:
	for hz in hazards:
		if hz is TTHazard:
			var r := (hz as TTHazard).rect
			if r.size == Vector2(w, h) and r.position.y == top:
				return hz as TTHazard
	return null


# Door 28 D28 (12 Dec 2026): Jetpack extras (L136-L140 only).
# The level dict arrives already mirrored/scaled by nightmare.gd,
# so this code is mode-agnostic except _d28_is_nm (tab rotation
# direction, ledge bob period, homing visual spin -- quantities
# with no data field). DATA-9 (L139 homing/tab law) and DATA-10
# (L140 trigger internals) are carried bounded MODELs: the shipped
# choices below are the spec's.
func set_d28_extras(level: Dictionary) -> void:
	_d28_id = str(level.get("id", ""))
	if _d28_id not in ["L136", "L137", "L138", "L139", "L140"]:
		_d28_id = ""
		return
	_d28_level = level
	_d28_dm = level.get("door_motion", {}) as Dictionary
	_d28_level_t = 0.0
	_d28_attempt_t = 0.0
	_d28_is_nm = TTState.nightmare
	_d28_pan_y = 0.0
	position.y = 0.0
	var dr: Dictionary = level.get("door", {})
	_d28_door_home = Vector2(float(dr.get("x", 0.0)), float(dr.get("y", 0.0)))
	for p in platforms:
		if p is TTPlatform:
			_d28_plat_col = (p as TTPlatform).plat_col
			break
	_d28_layer = TTD28Layer.new()
	_d28_layer.set_colours(_d28_plat_col, _d28_bg_col)
	_d28_layer.z_index = 10
	add_child(_d28_layer)
	_d28_stations = []
	_d28_squares = []
	_d28_spawn_block = {}
	_d28_grille = {}
	for p in (level.get("platforms", []) as Array):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = p
		match str(pd.get("kind", "")):
			"descending_pillar":
				_d28_pillar = pd
			"tab_square":
				_d28_squares.append(pd)
			"spawn_block":
				_d28_spawn_block = pd
			"grille":
				_d28_grille = pd
	for h in (level.get("hazards", []) as Array):
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var hd: Dictionary = h
		match str(hd.get("type", "")):
			"jetpack_teeth_station":
				_d28_stations.append(hd)
			"circuit_saw":
				_d28_circuit = hd
			"homing_block":
				_d28_homing = hd
	_d28_station_nodes = []
	for st in _d28_stations:
		var nr: Array = (st as Dictionary).get("nub_rect", [0, 0, 20, 16])
		_d28_station_nodes.append(_d28_mk_node(_d28_arr_rect(nr)))
	_d28_pillar_node = null
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).kind == "descending_pillar":
			_d28_pillar_node = p as TTPlatform
	_d28_spawn_node = null
	if not _d28_spawn_block.is_empty():
		_d28_spawn_node = _d28_mk_node(_d28_arr_rect(
			_d28_spawn_block.get("rect", [92, 244, 40, 44])), false)
	_d28_grille_nodes = []
	for b in (_d28_grille.get("bars", []) as Array):
		_d28_grille_nodes.append(_d28_mk_node(_d28_arr_rect(b), false))
	_d28_tab_nodes = []
	_d28_tab_state = []
	_d28_tab_ext = []
	_d28_tab_t0 = []
	_d28_tab_settle_t0 = []
	for sq in _d28_squares:
		_d28_tab_nodes.append(_d28_mk_node(Rect2(0, 0, 16, 16), false))
		_d28_tab_state.append(0)
		_d28_tab_ext.append(0.0)
		_d28_tab_t0.append(-1.0)
		_d28_tab_settle_t0.append(-1.0)
	if _d28_id == "L140":
		_d28_setup_phase(level)
	_d28_reset_state()
	_d28_publish()


func _d28_arr_rect(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func _d28_mk_node(r: Rect2, draw: bool = true) -> TTPlatform:
	var node := TTPlatform.new()
	node.setup({"x": r.position.x, "y": r.position.y,
		"w": r.size.x, "h": r.size.y, "kind": "solid",
		"draw": draw}, _d28_plat_col, 3110.0)
	node.player = player
	add_child(node)
	platforms.append(node)
	return node


func _d28_set_node(node: TTPlatform, r: Rect2, active: bool) -> void:
	if node == null:
		return
	if active and (r.size.x <= 0.0 or r.size.y <= 0.0):
		active = false
	node.visible = active
	node.set_collision_disabled(not active)
	if active:
		node.set_live_rect(r)
	else:
		# Inactive pool nodes park offscreen: a disabled shape
		# at a stale in-room rect can still ferry/depenetrate
		# the hero (shaft masses vs below lane, model round).
		node.set_live_rect(Rect2(-2000, -2000, 1, 1))


# Model round (rev. 6 H2): hero world position. The runtime
# container carries position.y = pan_y in L140 only, so the hero
# global position is world + pan; cx is unchanged. All D28
# triggers/zones/lethal/pushout read world coordinates.
func _d28_hero_world() -> Vector2:
	if player == null:
		return Vector2.ZERO
	return player.global_position - Vector2(0.0, _d28_pan_y)


func _d28_world_rect() -> Rect2:
	var r := player.player_rect()
	r.position.y -= _d28_pan_y
	return r


func _d28_reset_state() -> void:
	_d28_attempt_t = 0.0
	_d28_door_touched = false
	_d28_door_slide_t = 0.0
	_d28_swap_t = -1.0
	_d28_saw_state = 0
	_d28_saw_arm_t = -1.0
	_d28_saw_pos = Vector2(-999.0, -999.0)
	_d28_saw_phase = 0
	_d28_saw_dwell_left = 0.0
	_d28_homing_state = 0
	_d28_homing_angle = 0.0
	_d28_homing_vel = Vector2.ZERO
	_d28_spawn_state = 0
	_d28_spawn_t0 = -1.0
	for i in range(_d28_tab_state.size()):
		_d28_tab_state[i] = 0
		_d28_tab_ext[i] = 0.0
		_d28_tab_t0[i] = -1.0
		_d28_tab_settle_t0[i] = -1.0
	_d28_tower_rect = Rect2()
	if _d28_squares.size() > 0:
		# Sq1 starts at peak ext, holds, then settles (rev. 6 M1).
		_d28_tab_state[0] = 1
		_d28_tab_t0[0] = 0.0
		_d28_tab_ext[0] = float((_d28_squares[0] as Dictionary).get(
			"tab_peak_ext", 20.0))
	match _d28_id:
		"L136", "L139", "L140":
			_d28_door_state = "absent"
			_d28_door_cx = _d28_door_home.x
			_d28_door_base = _d28_door_home.y
		"L137", "L138":
			_d28_door_state = "present"
			_d28_door_cx = _d28_door_home.x
			_d28_door_base = _d28_door_home.y
	if _d28_id == "L140":
		_d28_reset_phase()
	else:
		_d28_pan_y = 0.0
		position.y = 0.0
	_d28_apply_door()
	_d28_update_visuals(0.0)


func _d28_reset() -> void:
	if _d28_id == "":
		return
	# C3: pan resets on respawn BEFORE the hero is re-placed, so
	# the spawn world position is exact (retry placed the hero in
	# global coords under the old pan).
	_d28_pan_y = 0.0
	position.y = 0.0
	if player != null and is_instance_valid(player):
		player.global_position = spawn_centre
	_d28_reset_state()
	_d28_publish()


func _d28_apply_door() -> void:
	var active := _d28_door_state == "present"
	if door != null:
		door.set_live_centre(Vector2(_d28_door_cx, _d28_door_base))
		door.visual_only = _d28_door_state in ["sliding", "revealing", "swapping"]
		door.set_active(active)
		if _d28_door_state != "swapping":
			door.set_fade(1.0)
	_door_cx = _d28_door_cx
	door_cx = _d28_door_cx
	_d12_door_cy = _d28_door_base
	door_cy = _d28_door_base
	door_active = active
	door_win_allowed = active
	door_state = "d28_" + _d28_door_state


func _d28_step(delta: float) -> void:
	if _d28_id == "" or dead or level_completed:
		return
	if player == null or not is_instance_valid(player):
		return
	_d28_items = []
	_d28_dyn_rects = []
	_d28_lethal_rects = []
	_d28_lethal_circles = []
	_d28_door_step(delta)
	match _d28_id:
		"L137":
			_d28_pillar_step()
		"L138":
			_d28_circuit_step(delta)
		"L139":
			_d28_tab_step(delta)
			_d28_homing_step(delta)
		"L140":
			_d28_phase_step(delta)
	_d28_update_visuals(delta, false)
	_d28_pushout()
	if dead:
		return
	_d28_kill_step()
	_d28_publish()


func _d28_door_step(delta: float) -> void:
	var cx := player.global_position.x
	var kind := str(_d28_dm.get("kind", ""))
	if kind == "slide_in":
		var trig: Dictionary = _d28_dm.get("trigger", {}) as Dictionary
		if _d28_door_state == "absent":
			var touch := str(trig.get("requires_touch", ""))
			if touch != "" and not _d28_door_touched:
				var feet := player.feet_pos().y - _d28_pan_y
				if player.is_on_floor() and absf(feet - _d28_door_home.y) <= 6.0:
					if touch == "right_block_top" and cx > 1000.0:
						_d28_door_touched = true
					elif touch == "left_block_top" and cx < 280.0:
						_d28_door_touched = true
			var fire := touch == "" or _d28_door_touched
			if fire:
				if str(trig.get("kind", "")) == "hero_cx_le":
					fire = cx <= float(trig.get("cx", 0.0))
				else:
					fire = cx >= float(trig.get("cx", 0.0))
			if fire:
				# Recheck fix round 1 (S2): offscreen start_cx from
				# data (required, validators pin it) so the white
				# grows from the screen edge as measured official.
				_d28_door_state = "sliding"
				_d28_door_slide_t = 0.0
				_d28_door_start_cx = float(_d28_dm["start_cx"])
				_d28_door_cx = _d28_door_start_cx
				_d28_door_base = _d28_door_home.y
		if _d28_door_state == "sliding":
			if str(_d28_dm.get("easing", "")) == "ease_in_out":
				# L139 measured profile: smoothstep over slide_s
				# (entry growth + faster mid-slide + settle).
				_d28_door_slide_t += delta
				var slide_s := float(_d28_dm["slide_s"])
				var u := clampf(_d28_door_slide_t / slide_s, 0.0, 1.0)
				var e := u * u * (3.0 - 2.0 * u)
				_d28_door_cx = _d28_door_start_cx \
					+ (_d28_door_home.x - _d28_door_start_cx) * e
				if u >= 1.0:
					_d28_door_cx = _d28_door_home.x
					_d28_door_state = "present"
			else:
				var speed := float(_d28_dm["speed_px_s"])
				var d := _d28_door_home.x - _d28_door_cx
				var step := speed * delta
				if absf(d) <= step:
					_d28_door_cx = _d28_door_home.x
					_d28_door_state = "present"
				else:
					_d28_door_cx += signf(d) * step
	elif kind == "swap":
		var trig2: Dictionary = _d28_dm.get("trigger", {}) as Dictionary
		var to: Dictionary = _d28_dm.get("to", {}) as Dictionary
		if _d28_door_state == "present" and _d28_swap_t < 0.0:
			var fire2 := false
			if str(trig2.get("kind", "")) == "hero_cx_le":
				fire2 = cx <= float(trig2.get("cx", 0.0))
			else:
				fire2 = cx >= float(trig2.get("cx", 0.0))
			if fire2:
				_d28_door_state = "swapping"
				_d28_swap_t = 0.0
				_d28_swap_from = _d28_door_home
				_d28_swap_to = Vector2(float(to.get("x", 0.0)), float(to.get("y", 0.0)))
				_d28_saw_arm_t = _d28_attempt_t
				_d28_saw_state = 1
		elif _d28_door_state == "swapping":
			_d28_swap_t += delta
			var total := float(_d28_dm.get("slide_s", 0.4))
			var half := total * 0.5
			var sgn := signf(_d28_swap_to.x - _d28_swap_from.x)
			if _d28_swap_t < half:
				var u := _d28_swap_t / half
				_d28_door_cx = _d28_swap_from.x + sgn * 60.0 * u
				_d28_door_base = _d28_swap_from.y
				if door != null:
					door.set_fade(1.0 - u)
			elif _d28_swap_t < total:
				var u2 := (_d28_swap_t - half) / half
				_d28_door_cx = _d28_swap_to.x - sgn * 60.0 * (1.0 - u2)
				_d28_door_base = _d28_swap_to.y
				if door != null:
					door.set_fade(u2)
			else:
				_d28_door_cx = _d28_swap_to.x
				_d28_door_base = _d28_swap_to.y
				_d28_door_state = "present"
				if door != null:
					door.set_fade(1.0)
	elif kind == "reveal_descend":
		if _d28_door_state == "revealing":
			var speed2 := float(_d28_dm.get("speed_px_s", 75.0))
			_d28_door_base = minf(_d28_door_base + speed2 * delta, _d28_door_home.y)
			if _d28_door_base >= _d28_door_home.y:
				_d28_door_state = "present"
	_d28_apply_door()


func _d28_pillar_bottom_at(t: float) -> float:
	if _d28_pillar.is_empty():
		return 0.0
	var home := float(_d28_pillar.get("home_bottom_y", 134.0))
	var ext_start := float(_d28_pillar.get("extend_start_lc", 1.0))
	var ext_s := float(_d28_pillar.get("extend_s", 0.25))
	var ext_to := float(_d28_pillar.get("extend_to_y", 142.0))
	var delay := float(_d28_pillar.get("delay_s", 1.25))
	var speed := float(_d28_pillar.get("speed_px_s", 24.0))
	var stop := float(_d28_pillar.get("stop_y", 526.0))
	if t < ext_start:
		return home
	if t < ext_start + ext_s:
		return lerpf(home, ext_to, (t - ext_start) / ext_s)
	if t < delay:
		return ext_to
	return minf(ext_to + speed * (t - delay), stop)


# L137: descending pillar + spawn-block shrink + grille vanish
# schedule (rev. 6 sections 1-2, M2 timed schedule MODEL: the
# grille opens on the level clock regardless of hero position).
func _d28_pillar_step() -> void:
	_d28_pillar_bottom = _d28_pillar_bottom_at(_d28_attempt_t)
	if _d28_pillar_node != null:
		var r := _d28_pillar_node.rect
		_d28_set_node(_d28_pillar_node,
			Rect2(r.position.x, 0.0, r.size.x, _d28_pillar_bottom), true)
	# Spawn block: solid until the hero centre leaves its span or
	# his feet rise above its top, then scale-shrink to centre
	# (non-solid once shrinking), gone, never returns.
	if not _d28_spawn_block.is_empty() and _d28_spawn_node != null:
		var sr := _d28_arr_rect(_d28_spawn_block.get("rect", [92, 244, 40, 44]))
		var shrink_s := float(_d28_spawn_block.get("shrink_s", 0.33))
		if _d28_spawn_state == 0:
			var hw := _d28_hero_world()
			var feet_y := hw.y + player.ph * 0.5
			if hw.x < sr.position.x or hw.x > sr.end.x or feet_y < sr.position.y - 1.0:
				_d28_spawn_state = 1
				_d28_spawn_t0 = _d28_attempt_t
		if _d28_spawn_state == 0:
			_d28_set_node(_d28_spawn_node, sr, true)
			_d28_dyn_rects.append(sr)
			_d28_items.append({"kind": "rect", "rect": sr})
		elif _d28_spawn_state == 1:
			var u := clampf((_d28_attempt_t - _d28_spawn_t0) / shrink_s, 0.0, 1.0)
			if u >= 1.0:
				_d28_spawn_state = 2
				_d28_set_node(_d28_spawn_node, Rect2(), false)
			else:
				var c := sr.get_center()
				var live := Rect2(c - sr.size * (1.0 - u) * 0.5,
					sr.size * (1.0 - u))
				_d28_set_node(_d28_spawn_node, live, false)
				_d28_spawn_node.visible = true
				_d28_items.append({"kind": "rect", "rect": live})
		else:
			_d28_set_node(_d28_spawn_node, Rect2(), false)
	# Grille bars: solid until their vanish time, then shrink.
	if not _d28_grille.is_empty():
		var bars: Array = _d28_grille.get("bars", [])
		var vanish: Array = _d28_grille.get("vanish_lc", [])
		var gshrink := float(_d28_grille.get("shrink_s", 0.15))
		for i in range(bars.size()):
			var br := _d28_arr_rect(bars[i])
			var vt := float(vanish[i]) if i < vanish.size() else 999.0
			var node: TTPlatform = _d28_grille_nodes[i] \
				if i < _d28_grille_nodes.size() else null
			if _d28_attempt_t < vt:
				_d28_set_node(node, br, true)
				_d28_dyn_rects.append(br)
				_d28_items.append({"kind": "rect", "rect": br})
			elif _d28_attempt_t < vt + gshrink:
				var u2 := (_d28_attempt_t - vt) / gshrink
				var c2 := br.get_center()
				var live2 := Rect2(c2 - br.size * (1.0 - u2) * 0.5,
					br.size * (1.0 - u2))
				_d28_set_node(node, live2, false)
				if node != null:
					node.visible = true
				_d28_items.append({"kind": "rect", "rect": live2})
			else:
				_d28_set_node(node, Rect2(), false)


func _d28_circuit_step(delta: float) -> void:
	if _d28_circuit.is_empty() or _d28_saw_state == 0:
		return
	if _d28_saw_state == 1:
		if _d28_attempt_t - _d28_saw_arm_t >= float(_d28_circuit.get("arm_delay_s", 1.4)):
			_d28_saw_state = 2
			_d28_saw_phase = 0
			_d28_saw_dwell_left = 0.0
			var corners: Array = _d28_circuit.get("path_corners", [])
			var c0: Array = corners[0]
			var sgn := signf(float(c0[0]) - 640.0)
			_d28_saw_pos = Vector2(float(c0[0]) - sgn * 390.0, float(c0[1]))
		else:
			return
	var corners2: Array = _d28_circuit.get("path_corners", [])
	var speeds: Array = _d28_circuit.get("segment_speeds", [])
	var dwells: Array = _d28_circuit.get("dwells", [])
	if _d28_saw_dwell_left > 0.0:
		_d28_saw_dwell_left -= delta
		return
	var target_i := _d28_saw_phase % 4
	var tc: Array = corners2[target_i]
	var target := Vector2(float(tc[0]), float(tc[1]))
	var speed := float(speeds[target_i])
	var d := target - _d28_saw_pos
	var dist := d.length()
	var step := speed * delta
	if dist <= step:
		_d28_saw_pos = target
		_d28_saw_dwell_left = float(dwells[target_i])
		_d28_saw_phase += 1
	else:
		_d28_saw_pos += d / dist * step


# L139 tabs (rev. 6 M1): per-square direction, settled/peak ext,
# trigger hero cx (MODEL thresholds), anim in/hold/settle.
# Sq1 starts at peak. Solid D-arch tab (bounding-rect collision).
func _d28_tab_step(delta: float) -> void:
	var cx := player.global_position.x
	for i in range(_d28_squares.size()):
		var sd: Dictionary = _d28_squares[i]
		var settled := float(sd.get("tab_settled_ext", 8.0))
		var peak := float(sd.get("tab_peak_ext", 16.0))
		var anim_in := float(sd.get("tab_anim_in_s", 0.15))
		var anim_out := float(sd.get("tab_anim_out_s", 0.1))
		if _d28_tab_state[i] == 0:
			if sd.has("tab_trigger_cx"):
				var trig := float(sd["tab_trigger_cx"])
				var fired := cx <= trig if _d28_is_nm else cx >= trig
				if fired:
					_d28_tab_state[i] = 1
					_d28_tab_t0[i] = _d28_attempt_t
		elif _d28_tab_state[i] == 1:
			var age := _d28_attempt_t - float(_d28_tab_t0[i])
			if i == 0:
				# Sq1 timed hold (MODEL, M2): starts at peak.
				var hold := float(sd.get("tab_peak_hold_s", 2.0))
				if age < hold:
					_d28_tab_ext[i] = peak
				elif age < hold + anim_out:
					_d28_tab_ext[i] = lerpf(peak, settled,
						(age - hold) / anim_out)
				else:
					_d28_tab_ext[i] = settled
					_d28_tab_state[i] = 2
			elif age < anim_in:
				_d28_tab_ext[i] = lerpf(0.0, peak, age / anim_in)
			else:
				# M2 centre-pass settle: peak until hero cx
				# passes square centre (latched), +delay, out.
				if float(_d28_tab_settle_t0[i]) < 0.0 \
						and sd.has("tab_settle_cx"):
					var scx := float(sd["tab_settle_cx"])
					var passed := cx <= scx if _d28_is_nm else cx >= scx
					if passed:
						_d28_tab_settle_t0[i] = _d28_attempt_t
				var st0 := float(_d28_tab_settle_t0[i])
				var delay := float(sd.get("tab_settle_delay_s", 0.2))
				if st0 < 0.0 or _d28_attempt_t < st0 + delay:
					_d28_tab_ext[i] = peak
				elif _d28_attempt_t < st0 + delay + anim_out:
					_d28_tab_ext[i] = lerpf(peak, settled,
						(_d28_attempt_t - st0 - delay) / anim_out)
				else:
					_d28_tab_ext[i] = settled
					_d28_tab_state[i] = 2

func _d28_tab_rect(i: int) -> Rect2:
	var sd: Dictionary = _d28_squares[i]
	var core := Rect2(float(sd.get("x", 0.0)), float(sd.get("y", 0.0)),
		float(sd.get("w", 44.0)), float(sd.get("h", 44.0)))
	var ext := float(_d28_tab_ext[i]) if i < _d28_tab_ext.size() else 0.0
	if ext <= 0.0:
		return Rect2()
	match str(sd.get("tab_dir", "up")):
		"up":
			return Rect2(core.get_center().x - 14.0, core.position.y - ext,
				28.0, ext)
		"down":
			return Rect2(core.get_center().x - 14.0, core.end.y, 28.0, ext)
		"right":
			return Rect2(core.end.x, core.get_center().y - 14.0, ext, 28.0)
		"left":
			return Rect2(core.position.x - ext,
				core.get_center().y - 14.0, ext, 28.0)
	return Rect2()


# L139 homing (rev. 6 L1): grow tower, detach (96,265), initial
# vel 80, cruise 128, turn 90 deg/s, accel field (MODEL 150).
# D-arch oriented to velocity heading, no spin. Tower remnant
# shrinks after detach (MODEL fade).
func _d28_homing_step(delta: float) -> void:
	if _d28_homing.is_empty():
		return
	var grow_ac := float(_d28_homing.get("grow_ac", 3.8))
	var detach_ac := float(_d28_homing.get("detach_ac", 4.4))
	var dp: Array = _d28_homing.get("detach_pos", [96, 265])
	if _d28_homing_state == 0 and _d28_attempt_t >= grow_ac:
		_d28_homing_state = 1
		_d28_homing_pos = Vector2(float(dp[0]), float(dp[1]))
		_d28_homing_angle = PI if _d28_is_nm else 0.0
	if _d28_homing_state == 1 and _d28_attempt_t >= detach_ac:
		_d28_homing_state = 2
		var iv: Array = _d28_homing.get("initial_velocity", [80, 0])
		_d28_homing_vel = Vector2(float(iv[0]), float(iv[1]))
		_d28_homing_detach_vel = _d28_homing_vel
		_d28_homing_angle = _d28_homing_vel.angle()
	if _d28_homing_state == 2:
		var speed := float(_d28_homing.get("speed", 128.0))
		var turn := deg_to_rad(float(_d28_homing.get("turn_deg_s", 90.0)))
		var accel := float(_d28_homing.get("accel_px_s2", 150.0))
		var want := (_d28_hero_world() - _d28_homing_pos).angle()
		var cur := _d28_homing_vel.angle()
		var diff := wrapf(want - cur, -PI, PI)
		var na := cur + clampf(diff, -turn * delta, turn * delta)
		var mag := move_toward(_d28_homing_vel.length(), speed,
			accel * delta)
		_d28_homing_vel = Vector2(cos(na), sin(na)) * mag
		_d28_homing_pos += _d28_homing_vel * delta
		_d28_homing_angle = na


# ---- L140 phase_room (rev. 6 + C1-C6) ----
func _d28_setup_phase(level: Dictionary) -> void:
	var pr: Dictionary = level.get("phase_room", {}) as Dictionary
	_d28_states = pr.get("states", []) as Array
	_d28_pan_data = pr.get("pan", {}) as Dictionary
	for st in _d28_states:
		for sp in ((st as Dictionary).get("spawners", []) as Array):
			var spd: Dictionary = sp
			match str(spd.get("kind", "")):
				"saw_row":
					if str(spd.get("spawn_state", "")) == "T1":
						_d28_row1_data = spd
					else:
						_d28_row2_data = spd
				"spike_bar_pair":
					_d28_bar_pair = spd
				"door_block_spawner":
					_d28_db_spawn = spd
				"column_spawner":
					_d28_col_spawn = spd
				"trio_spawner":
					_d28_trio_data = spd
				"shaft_saw":
					_d28_shaft_saw_data = spd
	_d28_s0_nodes = []
	_d28_s0_rects = []
	_d28_wall_nodes = []
	for p in platforms:
		if p is TTPlatform:
			var pn := p as TTPlatform
			if pn.kind == "solid" and ((pn.rect.position.y == 172.0 and pn.rect.size.y == 92.0)
					or (pn.rect.position.y == 412.0 and pn.rect.size == Vector2(48, 44))):
				_d28_s0_nodes.append(pn)
				_d28_s0_rects.append(pn.rect)
			if pn.kind == "solid" and pn.rect.size.y == 720.0 and pn.rect.size.x <= 40.0 \
					and pn.rect.position.y == 0.0:
				_d28_wall_nodes.append(pn)
	# Rev. 9 correction 2 (option i only): bar cores draw as
	# layer items (same frame as teeth/shade); nodes solid-only.
	_d28_bar_nodes = [_d28_mk_node(Rect2(136, 184, 1144, 44), false),
		_d28_mk_node(Rect2(0, 376, 1140, 44), false)]
	_d28_db_nodes = [_d28_mk_node(Rect2(616, 142, 44, 60), false),
		_d28_mk_node(Rect2(616, 674, 44, 60), false)]
	_d28_col_nodes = []
	for k in range(40):
		_d28_col_nodes.append(_d28_mk_node(Rect2(88, -64, 44, 32), false))
	_d28_mass_nodes = [_d28_mk_node(Rect2(0, -144, 564, 144)),
		_d28_mk_node(Rect2(710, -144, 570, 144)),
		_d28_mk_node(Rect2(564, -44, 146, 44))]
	_d28_floor_node = _d28_mk_node(Rect2(136, 720, 1144, 48))
	_d28_shaft_left = [_d28_mk_node(Rect2(0, 0, 468, 622)),
		_d28_mk_node(Rect2(468, 0, 96, 44)),
		_d28_mk_node(Rect2(468, 146, 96, 476))]
	_d28_shaft_right = _d28_mk_node(Rect2(710, 0, 570, 622))
	_d28_ledge_nodes = [_d28_mk_node(Rect2(616, 148, 94, 40)),
		_d28_mk_node(Rect2(616, 292, 94, 40)),
		_d28_mk_node(Rect2(616, 436, 94, 40))]


func _d28_reset_phase() -> void:
	_d28_state = "S0"
	_d28_fired = 0
	_d28_state_t = 0.0
	_d28_hyst_ok = false
	_d28_sub_fired = {}
	_d28_dwell = 0.0
	_d28_slide_done = {}
	_d28_fire_t = {}
	_d28_t8_armed = false
	_d28_t8_arm_zone = false
	_d28_pan_y = 0.0
	position.y = 0.0
	_d28_bar1_state = 0
	_d28_bar2_state = 0
	_d28_bar_rects = [Rect2(), Rect2()]
	_d28_bar_base = Vector2.ZERO
	_d28_bar_actual = Vector2.ZERO
	_d28_db_rects = []
	_d28_col_below = {"state": 0, "t0": -1.0, "left": -44.0}
	_d28_col_between = {"state": 0, "t0": -1.0, "left": -44.0}
	_d28_col_solid_rects = []
	_d28_col_lethal_rects = []
	_d28_trio = {"active": false, "cx": 0.0, "lane": "", "cys": []}
	_d28_prev_cx = player.global_position.x if player != null else 0.0
	for n2 in _d28_col_nodes:
		_d28_set_node(n2, Rect2(), false)
	for n3 in _d28_db_nodes:
		_d28_set_node(n3, Rect2(), false)
	_d28_mass_state = 0
	_d28_mass_rects = []
	_d28_floor_rect = Rect2()
	_d28_low_top = 420.0
	_d28_shaft_state = 0
	_d28_shaft_rects = []
	_d28_shaft_saw_cy = -999.0
	_d28_rows = [
		{"data": _d28_row1_data, "state": 0, "spawn_t": -1.0, "cy": -20.0,
			"vy": 0.0, "sink_t0": -1.0, "converge_t0": -1.0, "centres": []},
		{"data": _d28_row2_data, "state": 0, "spawn_t": -1.0, "cy": -20.0,
			"vy": 0.0, "sink_t0": -1.0, "converge_t0": -1.0, "centres": []}]
	for i in range(_d28_s0_nodes.size()):
		_d28_set_node(_d28_s0_nodes[i], _d28_s0_rects[i], true)
	for n in _d28_bar_nodes:
		_d28_set_node(n, Rect2(), false)
	for n in _d28_mass_nodes:
		_d28_set_node(n, Rect2(), false)
	_d28_set_node(_d28_floor_node, Rect2(), false)
	for n in _d28_shaft_left:
		_d28_set_node(n, Rect2(), false)
	_d28_set_node(_d28_shaft_right, Rect2(), false)
	for n in _d28_ledge_nodes:
		_d28_set_node(n, Rect2(), false)
	_d28_apply_walls()


# Side walls are screen-fixed room borders: counter-offset them
# against the pan so they cover the full screen height at any pan
# (official walls are full-height in every state frame).
func _d28_apply_walls() -> void:
	for n in _d28_wall_nodes:
		var wn := n as TTPlatform
		_d28_set_node(wn, Rect2(wn.rect.position.x, -_d28_pan_y, wn.rect.size.x, 720), true)


func _d28_cond(kind: String, cx_val: float, cx: float) -> bool:
	if kind == "hero_cx_le":
		return cx <= cx_val
	return cx >= cx_val


func _d28_crossed(kind: String, cx_val: float, prev: float, cx: float) -> bool:
	if kind == "hero_cx_le":
		return prev > cx_val and cx <= cx_val
	return prev < cx_val and cx >= cx_val


# Continuous-follow pan (rev. 6 H1): exponential smoothing toward
# clamp(centre - hero_world_cy), rate + velocity capped. Spawn
# pan = 0. Nightmare k/vmax scaled in data, centre/clamp unscaled.
func _d28_pan_step(delta: float) -> void:
	if _d28_pan_data.is_empty():
		return
	# M4 pan freeze: pan 0 in S0 until T1 fires.
	if str(_d28_pan_data.get("freeze_until", "")) == "T1" \
			and _d28_fired == 0:
		_d28_pan_y = 0.0
		position.y = 0.0
		_d28_apply_walls()
		return
	var centre := float(_d28_pan_data.get("centre_cy", 364.0))
	var k := float(_d28_pan_data.get("k_per_s", 3.5))
	var vmax := float(_d28_pan_data.get("vmax_px_s", 220.0))
	var cmin := float(_d28_pan_data.get("clamp_min", -300.0))
	var cmax := float(_d28_pan_data.get("clamp_max", 180.0))
	var target := clampf(centre - _d28_hero_world().y, cmin, cmax)
	var dpan := clampf(k * (target - _d28_pan_y), -vmax, vmax) * delta
	_d28_pan_y = clampf(_d28_pan_y + dpan, cmin, cmax)
	position.y = _d28_pan_y
	_d28_apply_walls()


func _d28_lane(cy: float) -> String:
	if cy > 548.0:
		return "below"
	if cy > 352.0 and cy < 484.0:
		return "between"
	return ""


func _d28_phase_step(delta: float) -> void:
	_d28_pan_step(delta)
	var hw := _d28_hero_world()
	var cx := hw.x
	var cy := hw.y
	var lane := _d28_lane(cy)
	# Column segment triggers (rev. 6 H3): below slides in on a
	# rightward cx840 crossing in the below lane; between slides
	# in on a leftward cx1080 crossing in the between lane
	# (kinds/cx mirror in nightmare data). Armed from T4 (bars in).
	if _d28_fired >= 4 and _d28_fired < 6:
		var bt: Dictionary = _d28_col_spawn.get("below_trigger", {})
		if int(_d28_col_below.get("state", 0)) == 0 and not bt.is_empty() \
				and lane == str(bt.get("lane", "below")) \
				and _d28_crossed(str(bt.get("kind", "")), float(bt.get("cx", 0.0)),
					_d28_prev_cx, cx):
			_d28_col_below["state"] = 1
			_d28_col_below["t0"] = _d28_attempt_t
		var mt: Dictionary = _d28_col_spawn.get("between_trigger", {})
		if int(_d28_col_between.get("state", 0)) == 0 and not mt.is_empty() \
				and lane == str(mt.get("lane", "between")) \
				and _d28_crossed(str(mt.get("kind", "")), float(mt.get("cx", 0.0)),
					_d28_prev_cx, cx):
			_d28_col_between["state"] = 1
			_d28_col_between["t0"] = _d28_attempt_t
	# Trio spawner (rev. 6 H3): one active; spawn on a rightward
	# cx1040 crossing in either lane (3 below / 2 between);
	# re-arm on rightward recross after exit (MODEL).
	if _d28_fired >= 3 and not bool(_d28_trio.get("active", false)) \
			and lane in ["below", "between"] \
			and not _d28_trio_data.is_empty():
		var trig_cx := float(_d28_trio_data.get("trigger_cx", 1040.0))
		var kind := "hero_cx_le" if _d28_is_nm else "hero_cx_ge"
		if _d28_crossed(kind, trig_cx, _d28_prev_cx, cx):
			var cys: Array = _d28_trio_data.get(
				"below_cys" if lane == "below" else "between_cys", [])
			_d28_trio = {"active": true,
				"cx": float(_d28_trio_data.get("spawn_cx", 160.0)),
				"lane": lane, "cys": cys.duplicate()}
	if bool(_d28_trio.get("active", false)):
		var spawn_cx := float(_d28_trio_data.get("spawn_cx", 160.0))
		var despawn := float(_d28_trio_data.get("despawn_cx", 1264.0))
		var dirn := signf(despawn - spawn_cx)
		# Rev. 9: lane-dependent trio speed (below 360 /
		# between 450; NM 554/693). between_speed is a
		# REQUIRED field -- no silent fallback (correction 5).
		var spd := float(_d28_trio_data["between_speed"]) \
			if str(_d28_trio.get("lane", "")) == "between" \
			else float(_d28_trio_data.get("speed", 360.0))
		var ncx := float(_d28_trio["cx"]) + dirn * spd * delta
		_d28_trio["cx"] = ncx
		if (dirn > 0.0 and ncx >= despawn) or (dirn < 0.0 and ncx <= despawn):
			_d28_trio["active"] = false
	# Sub-triggers (armed by T2; converge only).
	if _d28_fired >= 2 and _d28_states.size() >= 2:
		var t2trig: Dictionary = (_d28_states[1] as Dictionary).get("trigger", {})
		for sub in (t2trig.get("sub_triggers", []) as Array):
			var sd: Dictionary = sub
			var sid := str(sd.get("id", ""))
			if bool(_d28_sub_fired.get(sid, false)):
				continue
			if _d28_cond(str(sd.get("kind", "")), float(sd.get("cx", 0.0)), cx):
				_d28_sub_fired[sid] = true
				if sid == "converge" and _d28_rows.size() > 1:
					(_d28_rows[1] as Dictionary)["converge_t0"] = _d28_attempt_t
	# Next transition (world cy for zones/cy_max).
	if _d28_fired < _d28_states.size():
		var st: Dictionary = _d28_states[_d28_fired]
		var trig: Dictionary = st.get("trigger", {}) as Dictionary
		if trig.has("hysteresis") and not _d28_hyst_ok:
			var hy: Dictionary = trig["hysteresis"]
			if _d28_cond(str(hy.get("kind", "")), float(hy.get("cx", 0.0)), cx):
				_d28_hyst_ok = true
		var ready := _d28_hyst_ok or not trig.has("hysteresis")
		if trig.has("requires_slide_complete"):
			var done_t := float(_d28_slide_done.get(
				str(trig["requires_slide_complete"]), 1.0e9))
			ready = ready and _d28_attempt_t >= done_t
		if ready:
			var fire := false
			match str(trig.get("kind", "")):
				"hero_zone":
					var in_zone := cx >= float(trig.get("cx_min", 0.0)) \
						and cx <= float(trig.get("cx_max", 1280.0)) \
						and cy <= float(trig.get("cy_max", 720.0))
					var dwell_s := float(trig.get("dwell_s", 0.0))
					if str(st.get("id", "")) == "T8":
						if not _d28_t8_armed:
							_d28_t8_armed = true
							_d28_t8_arm_zone = in_zone
							_d28_dwell = 0.0
						if in_zone:
							if not _d28_t8_arm_zone:
								fire = true
							else:
								_d28_dwell += delta
								fire = _d28_dwell >= dwell_s
					elif dwell_s > 0.0:
						if in_zone:
							_d28_dwell += delta
							fire = _d28_dwell >= dwell_s
						else:
							_d28_dwell = 0.0
					else:
						fire = in_zone
				"cross":
					if trig.has("cx_le"):
						fire = cx <= float(trig["cx_le"])
					elif trig.has("cx_ge"):
						fire = cx >= float(trig["cx_ge"])
					if fire and trig.has("cy_max"):
						fire = cy <= float(trig["cy_max"])
				"timer_floor":
					var alt: Dictionary = trig.get("alt_trigger", {}) as Dictionary
					fire = _d28_attempt_t >= _d28_state_t + float(trig.get("floor_s", 0.0)) \
						and _d28_cond(str(alt.get("kind", "")),
							float(alt.get("cx", 0.0)), cx)
			if fire:
				_d28_fire(st)
	_d28_prev_cx = cx
	_d28_phase_entities(delta)


func _d28_fire(st: Dictionary) -> void:
	var id := str(st.get("id", ""))
	_d28_fired += 1
	_d28_state = id
	_d28_state_t = _d28_attempt_t
	_d28_fire_t[id] = _d28_attempt_t
	_d28_hyst_ok = false
	_d28_dwell = 0.0
	var slide: Dictionary = st.get("slide", {}) as Dictionary
	if slide.has("duration_s"):
		_d28_slide_done[id] = _d28_attempt_t \
			+ float(slide.get("delay_s", 0.0)) + float(slide["duration_s"])
	match id:
		"T1":
			(_d28_rows[0] as Dictionary)["spawn_t"] = _d28_attempt_t \
				+ float(_d28_row1_data.get("spawn_delay_s", 0.3))
		"T2":
			_d28_row_drop(_d28_rows[0])
			(_d28_rows[1] as Dictionary)["spawn_t"] = _d28_attempt_t \
				+ float(_d28_row2_data.get("spawn_delay_s", 0.5))
		"T3":
			_d28_row_drop(_d28_rows[1])
			_d28_row_remove(_d28_rows[0])
			_d28_bar1_state = 1
		"T4":
			_d28_bar2_state = 1
		"T5":
			_d28_row_remove(_d28_rows[1])
		"T6":
			_d28_mass_state = 1
			_d28_mass_t0 = _d28_attempt_t
		"T7":
			_d28_shaft_state = 1
			_d28_shaft_t0 = _d28_attempt_t
		"T8":
			_d28_door_state = "revealing"
			_d28_door_cx = _d28_door_home.x
			_d28_door_base = 0.0
			_d28_apply_door()


func _d28_row_drop(row: Dictionary) -> void:
	if int(row.get("state", 0)) == 1:
		row["state"] = 2
		row["vy"] = 0.0


func _d28_row_remove(row: Dictionary) -> void:
	if int(row.get("state", 0)) in [1, 2, 3]:
		row["state"] = 4


func _d28_ease(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return 1.0 - (1.0 - u) * (1.0 - u)


func _d28_row_update(row: Dictionary, delta: float) -> void:
	var data: Dictionary = row.get("data", {})
	var state := int(row.get("state", 0))
	if state == 0:
		var spawn_t := float(row.get("spawn_t", -1.0))
		if spawn_t >= 0.0 and _d28_attempt_t >= spawn_t:
			row["state"] = 1
			state = 1
		else:
			return
	var age := _d28_attempt_t - float(row.get("spawn_t", 0.0))
	var centres: Array = (data.get("centres", []) as Array).duplicate()
	if float(row.get("converge_t0", -1.0)) >= 0.0 and data.has("converge_centres"):
		var conv: Array = data["converge_centres"]
		var f := clampf((_d28_attempt_t - float(row["converge_t0"]))
			/ float(data.get("converge_s", 0.5)), 0.0, 1.0)
		for i in range(mini(centres.size(), conv.size())):
			centres[i] = lerpf(float(centres[i]), float(conv[i]), f)
	row["centres"] = centres
	match state:
		1:
			var tau := float(data.get("descent_tau_s", 0.45))
			var dwell_cy := float(data.get("dwell_cy", 210.0))
			row["cy"] = dwell_cy * (1.0 - exp(-age / tau)) \
				+ float(data.get("spawn_cy", -20.0)) * exp(-age / tau)
			if age >= float(data.get("drop_timeout_s", 7.0)):
				_d28_row_drop(row)
		2:
			var vy := minf(float(row.get("vy", 0.0))
				+ float(data.get("drop_accel", 520.0)) * delta,
				float(data.get("drop_cap", 320.0)))
			row["vy"] = vy
			row["cy"] = float(row.get("cy", 0.0)) + vy * delta
			if float(row["cy"]) >= float(data.get("rest_sink_from_cy", 520.0)):
				row["state"] = 3
				row["sink_t0"] = _d28_attempt_t
		3:
			var rest := float(data.get("rest_cy", 548.0))
			var from := float(data.get("rest_sink_from_cy", 520.0))
			row["cy"] = rest - (rest - from) * exp(
				-(_d28_attempt_t - float(row.get("sink_t0", 0.0)))
				/ float(data.get("rest_sink_tau_s", 0.5)))
		4:
			row["cy"] = float(row.get("cy", 0.0)) \
				+ float(data.get("remove_sink_speed", 600.0)) * delta
			if float(row["cy"]) > 1100.0:
				row["state"] = 5


func _d28_phase_entities(delta: float) -> void:
	var t := _d28_attempt_t
	if _d28_fired >= 1:
		var slide: Dictionary = (_d28_states[0] as Dictionary).get("slide", {})
		var speed := float(slide.get("speed_px_s", 110.0))
		var off := speed * (t - float(_d28_fire_t.get("T1", t)))
		for i in range(_d28_s0_nodes.size()):
			var r: Rect2 = _d28_s0_rects[i]
			var live := Rect2(r.position.x, r.position.y + off, r.size.x, r.size.y)
			_d28_set_node(_d28_s0_nodes[i], live, live.position.y <= 1100.0)
			if live.position.y <= 1100.0:
				_d28_dyn_rects.append(live)
	for row in _d28_rows:
		_d28_row_update(row, delta)
		var rd: Dictionary = row
		if int(rd.get("state", 0)) in [1, 2, 3, 4]:
			var data: Dictionary = rd.get("data", {})
			var r := float(data.get("r", 45.0))
			for cxv in (rd.get("centres", []) as Array):
				var c := Vector2(float(cxv), float(rd.get("cy", -20.0)))
				_d28_items.append({"kind": "saw", "cx": c.x, "cy": c.y,
					"r": float(data.get("visual_r", r)),
					"serr": float(data.get("serr", 0.98)),
					"hole_r": float(data.get("hole_r", 10.0))})
				_d28_lethal_circles.append(Vector3(c.x, c.y, r))
	_d28_bars_entities(delta)
	_d28_spawners_entities(delta)
	_d28_mass_entities(delta)


# Spike bars (C1 profile): core rect h44, top teeth triangle
# depth12 pitch16 (lethal), bottom shade strip 4 (visual only,
# non-lethal, MODEL). World-static after slide-in; exit down at
# T6. No bob/descend/pan_to (pan is the camera follow).
func _d28_bars_entities(delta: float) -> void:
	if _d28_bar1_state == 0:
		return
	var t := _d28_attempt_t
	var pair := _d28_bar_pair
	var slide_s := float(pair.get("slide_in_s", 0.5))
	var bar1r: Array = pair.get("bar1_rect", [136, 304, 1144, 44])
	var bar2r: Array = pair.get("bar2_rect", [0, 496, 1140, 44])
	var top1 := float(bar1r[1])
	var top2 := float(bar2r[1])
	if _d28_bar1_state == 1:
		var u1 := clampf((t - float(_d28_fire_t.get("T3", t))) / slide_s, 0.0, 1.0)
		top1 = lerpf(float(bar1r[1]) - 120.0, float(bar1r[1]), _d28_ease(u1))
		if u1 >= 1.0:
			_d28_bar1_state = 2
	if _d28_bar2_state == 1:
		var u2 := clampf((t - float(_d28_fire_t.get("T4", t))) / slide_s, 0.0, 1.0)
		top2 = lerpf(float(bar2r[1]) - 120.0, float(bar2r[1]), _d28_ease(u2))
		if u2 >= 1.0:
			_d28_bar2_state = 2
	if _d28_fired >= 6:
		var exit_off := float(pair.get("exit_speed", 232.0)) \
			* (t - float(_d28_fire_t.get("T6", t)))
		top1 = float(bar1r[1]) + exit_off
		top2 = float(bar2r[1]) + exit_off
	_d28_bar_base = Vector2(float(bar1r[1]), float(bar2r[1]))
	_d28_bar_actual = Vector2(top1, top2)
	var rects := [Rect2(float(bar1r[0]), top1, float(bar1r[2]), float(bar1r[3])),
		Rect2(float(bar2r[0]), top2, float(bar2r[2]), float(bar2r[3]))]
	_d28_bar_rects = rects
	var depth := float(pair.get("teeth_depth", 12.0))
	var pitch := float(pair.get("pitch_px", 16.0))
	var shade := float(pair.get("shade_depth", 4.0))
	for i in range(2):
		# Exiting bar despawns once below floor bottom 624
		# (official T6 settled: bar1 absent in overlay gap).
		var on: bool = ((i == 0 and _d28_bar1_state > 0)
			or (i == 1 and _d28_bar2_state > 0)) \
			and rects[i].position.y <= 624.0
		_d28_set_node(_d28_bar_nodes[i], rects[i], on)
		if on:
			_d28_dyn_rects.append(rects[i])
			# Core rect item first: core/teeth/shade share
			# one item list/frame (render-sync fix).
			_d28_items.append({"kind": "rect", "rect": rects[i]})
			var up_r := Rect2(rects[i].position.x, rects[i].position.y - depth,
				rects[i].size.x, depth)
			_d28_items.append({"kind": "teeth", "rect": up_r, "dir": "up",
				"pitch": pitch, "mirror": _d28_is_nm})
			_d28_lethal_rects.append(up_r)
			if shade > 0.0:
				_d28_items.append({"kind": "shade",
					"rect": Rect2(rects[i].position.x, rects[i].end.y,
						rects[i].size.x, shade)})


func _d28_segment_left(seg: Dictionary) -> float:
	var settled := float(_d28_col_spawn.get("x", 88.0))
	var start := float(_d28_col_spawn.get("slide_start_left", -44.0))
	var slide_s := float(_d28_col_spawn.get("slide_s", 0.35))
	var state := int(seg.get("state", 0))
	if state == 0:
		return start
	if state == 2:
		return settled
	var u := clampf((_d28_attempt_t - float(seg.get("t0", 0.0))) / slide_s,
		0.0, 1.0)
	if state == 1:
		return lerpf(start, settled, u)
	return lerpf(settled, start, u)


func _d28_segment_step(seg: Dictionary, is_between: bool) -> void:
	var slide_s := float(_d28_col_spawn.get("slide_s", 0.35))
	var state := int(seg.get("state", 0))
	if state == 1 and _d28_attempt_t - float(seg.get("t0", 0.0)) >= slide_s:
		seg["state"] = 2
		seg["t0"] = _d28_attempt_t
		state = 2
	if is_between and state == 2 and _d28_fired < 6:
		var dwell := float(_d28_col_spawn.get("dwell_s", 2.53))
		if _d28_attempt_t - float(seg.get("t0", 0.0)) >= dwell:
			seg["state"] = 3
			seg["t0"] = _d28_attempt_t
			state = 3
	if state == 3 and _d28_attempt_t - float(seg.get("t0", 0.0)) >= slide_s:
		seg["state"] = 4
	seg["left"] = _d28_segment_left(seg)


func _d28_spawners_entities(delta: float) -> void:
	if _d28_fired < 3:
		return
	var t := _d28_attempt_t
	var exiting := _d28_fired >= 6
	var exit_speed := float(_d28_bar_pair.get("exit_speed", 232.0))
	var exit_off := exit_speed * (t - float(_d28_fire_t.get("T6", t))) \
		if exiting else 0.0
	# Static door-blocks (rev. 6 section 7): centres 172/704,
	# drop-in at T3 (MODEL), upper rides to centre 450 at T6,
	# lower exits with the bars. Arch visual, solid.
	_d28_db_rects = []
	var db_rect: Array = _d28_db_spawn.get("rect", [616, 142, 44, 60])
	var centres: Array = _d28_db_spawn.get("centres", [172, 704])
	var ride_rect: Array = _d28_db_spawn.get("ride_to_rect", [616, 420, 44, 60])
	var drop_u := clampf((t - float(_d28_fire_t.get("T3", t)))
		/ float(_d28_db_spawn.get("drop_in_s", 2.0)), 0.0, 1.0)
	var drop_off := -160.0 * (1.0 - _d28_ease(drop_u))
	for i in range(mini(2, centres.size())):
		var cy := float(centres[i]) + drop_off
		if exiting:
			if i == 0:
				var ride_cy := float(ride_rect[1]) + float(ride_rect[3]) * 0.5
				cy = minf(float(centres[i]) + exit_off, ride_cy)
				if _d28_shaft_state > 0:
					# Sinks out at T7 (shaft masses replace it).
					cy = ride_cy + exit_speed \
						* (t - float(_d28_fire_t.get("T7", t)))
				_d28_low_top = cy - float(db_rect[3]) * 0.5
			else:
				cy = float(centres[i]) + exit_off
		var live := Rect2(float(db_rect[0]), cy - float(db_rect[3]) * 0.5,
			float(db_rect[2]), float(db_rect[3]))
		var on := live.position.y <= 1100.0
		_d28_set_node(_d28_db_nodes[i], live, on)
		if on:
			_d28_db_rects.append(live)
			_d28_items.append({"kind": "door_block", "rect": live})
			_d28_dyn_rects.append(live)
	# Teeth column segments (rev. 6 H3 + C5): slide in from the
	# wall (start left -44), between dwells 2.53 s then slides
	# out, below stays till T6 and exits with the bars.
	_d28_segment_step(_d28_col_below, false)
	_d28_segment_step(_d28_col_between, true)
	_d28_col_solid_rects = []
	_d28_col_lethal_rects = []
	var col_w := float(_d28_col_spawn.get("block_w", 44.0))
	var block_h := float(_d28_col_spawn.get("block_h", 32.0))
	var period := float(_d28_col_spawn.get("period", 48.0))
	var waist_h := float(_d28_col_spawn.get("waist_h", 16.0))
	var core_w := float(_d28_col_spawn.get("core_w", 10.0))
	var phase_top := float(_d28_col_spawn.get("phase_top", 352.0))
	var segments: Array = []
	if int(_d28_col_between.get("state", 0)) in [1, 2, 3]:
		segments.append({"left": float(_d28_col_between.get("left", -44.0)),
			"top": phase_top, "bottom": 484.0, "ledge": true,
			"ledge_y": 448.0})
	if int(_d28_col_below.get("state", 0)) in [1, 2, 3]:
		segments.append({"left": float(_d28_col_below.get("left", -44.0)),
			"top": 544.0, "bottom": 736.0, "ledge": true,
			"ledge_y": 688.0})
	var node_i := 0
	for segd in segments:
		var sd: Dictionary = segd
		var left := float(sd["left"])
		var top := float(sd["top"]) + exit_off
		var bottom := float(sd["bottom"]) + exit_off
		var core_x := left + (col_w - core_w) * 0.5
		if bool(sd.get("ledge", false)):
			var ledge: Rect2
			var ledge_y := float(sd.get("ledge_y", 448.0))
			if _d28_is_nm:
				ledge = Rect2(left, ledge_y + exit_off, 1280.0 - left, 48.0)
			else:
				ledge = Rect2(0.0, ledge_y + exit_off, left + col_w, 48.0)
			if ledge.size.x > 0.0:
				_d28_col_solid_rects.append(ledge)
				_d28_dyn_rects.append(ledge)
				_d28_items.append({"kind": "rect", "rect": ledge})
				if node_i < _d28_col_nodes.size():
					_d28_set_node(_d28_col_nodes[node_i], ledge, true)
					node_i += 1
		var k := int(floor((top - exit_off - phase_top) / period))
		while phase_top + period * float(k) + exit_off < bottom:
			var bt := phase_top + period * float(k) + exit_off
			var b0 := maxf(bt, top)
			var b1 := minf(bt + block_h, bottom)
			if b1 > b0:
				var br := Rect2(left, b0, col_w, b1 - b0)
				_d28_col_solid_rects.append(br)
				_d28_dyn_rects.append(br)
				_d28_items.append({"kind": "column_block", "rect": br,
					"clip": true})
				if node_i < _d28_col_nodes.size():
					_d28_set_node(_d28_col_nodes[node_i], br, true)
					node_i += 1
			var w0 := maxf(bt + block_h, top)
			var w1 := minf(bt + block_h + waist_h, bottom)
			if w1 > w0:
				var cr := Rect2(core_x, w0, core_w, w1 - w0)
				_d28_col_solid_rects.append(cr)
				_d28_dyn_rects.append(cr)
				if node_i < _d28_col_nodes.size():
					_d28_set_node(_d28_col_nodes[node_i], cr, true)
					node_i += 1
				var band_l := Rect2(left, w0, 12.0, w1 - w0)
				var band_r := Rect2(left + col_w - 12.0, w0, 12.0, w1 - w0)
				_d28_col_lethal_rects.append(band_l)
				_d28_col_lethal_rects.append(band_r)
				_d28_lethal_rects.append(band_l)
				_d28_lethal_rects.append(band_r)
				_d28_items.append({"kind": "column_waist",
					"rect": Rect2(left, w0, col_w, w1 - w0),
					"core_x": core_x, "core_w": core_w,
					"clip": true})
			k += 1
	while node_i < _d28_col_nodes.size():
		_d28_set_node(_d28_col_nodes[node_i], Rect2(), false)
		node_i += 1
	# Trio blocks: lethal D-blocks, solid=false.
	if bool(_d28_trio.get("active", false)):
		var bw := float(_d28_trio_data.get("block_w", 40.0))
		var bh := float(_d28_trio_data.get("block_h", 28.0))
		for cyv in (_d28_trio.get("cys", []) as Array):
			var tr := Rect2(float(_d28_trio["cx"]) - bw * 0.5,
				float(cyv) - bh * 0.5, bw, bh)
			_d28_items.append({"kind": "trio_block", "rect": tr})
			_d28_lethal_rects.append(tr)


func _d28_mass_entities(delta: float) -> void:
	var t := _d28_attempt_t
	if _d28_mass_state > 0 and _d28_shaft_state == 0:
		var slide: Dictionary = (_d28_states[5] as Dictionary).get("slide", {})
		var delay := float(slide.get("delay_s", 0.7))
		var dur := float(slide.get("duration_s", 0.48))
		var fdur := float(slide.get("floor_duration_s", dur))
		var u := clampf((t - _d28_mass_t0 - delay) / dur, 0.0, 1.0)
		var fu := clampf((t - _d28_mass_t0 - delay) / fdur, 0.0, 1.0)
		if _d28_mass_state == 1 and u >= 1.0:
			_d28_mass_state = 2
		var from_r: Array = slide.get("from_rects", [])
		var to_r: Array = slide.get("to_rects", [])
		_d28_mass_rects = []
		# Rev. 9 correction 1: order [left, right, fill,
		# floor]; fill (i==2) active only u>0 so its from
		# rect never sits solid at bottom 0 in delay.
		for i in range(mini(4, from_r.size())):
			var fr := _d28_arr_rect(from_r[i])
			var tr := _d28_arr_rect(to_r[i])
			var f := _d28_ease(fu) if i == 3 else _d28_ease(u)
			var live := Rect2(fr.position.lerp(tr.position, f), tr.size)
			var node: TTPlatform = _d28_mass_nodes[i] if i < 3 else _d28_floor_node
			var active := i < 2 or (i == 2 and u > 0.0) \
				or (i == 3 and fu > 0.0)
			# Floor absent until its slide starts (official
			# midpoint: no floor teeth at screen bottom).
			_d28_set_node(node, live, active)
			_d28_mass_rects.append(live)
			if active:
				_d28_dyn_rects.append(live)
			if i == 3 and fu <= 0.0:
				_d28_floor_rect = Rect2()
			if i == 3 and fu > 0.0:
				_d28_floor_rect = live
				var teeth := Rect2(live.position.x, live.position.y - 12.0,
					live.size.x, 12.0)
				_d28_items.append({"kind": "teeth", "rect": teeth,
					"dir": "up", "pitch": 16.0, "mirror": _d28_is_nm})
				_d28_lethal_rects.append(teeth)
	elif _d28_shaft_state > 0:
		for n in _d28_mass_nodes:
			_d28_set_node(n, Rect2(), false)
		_d28_set_node(_d28_floor_node, Rect2(), false)
		_d28_mass_rects = []
		_d28_floor_rect = Rect2()
	# Shaft / alcove / ledges (T7, rev. 6 section 12): masses
	# slide in 0.7 s ease-out, bottom extends 144 -> 478, then
	# to 622 after T8; ledges bob +-12 MODEL; shaft saw rises.
	if _d28_shaft_state > 0:
		var slide7: Dictionary = (_d28_states[6] as Dictionary).get("slide", {})
		var dur7 := float(slide7.get("duration_s", 0.7))
		var u7 := clampf((t - _d28_shaft_t0) / dur7, 0.0, 1.0)
		if _d28_shaft_state == 1 and u7 >= 1.0:
			_d28_shaft_state = 2
		var from7: Array = slide7.get("from_rects", [])
		var to7: Array = slide7.get("to_rects", [])
		var e7 := _d28_ease(u7)
		var bottom := lerpf(144.0, 478.0, e7)
		if _d28_fired >= 8:
			var u8 := clampf((t - float(_d28_fire_t.get("T8", t))) / 1.0,
				0.0, 1.0)
			bottom = lerpf(478.0, 622.0, _d28_ease(u8))
		_d28_shaft_rects = []
		var alc_from := _d28_arr_rect(from7[0])
		var alc_to := _d28_arr_rect(to7[0])
		var alc_off := lerpf(alc_from.position.x, alc_to.position.x, e7) \
			- alc_to.position.x
		var plats7: Array = (_d28_states[6] as Dictionary).get("platforms", [])
		var pocket := Rect2(468, 44, 96, 102)
		for p in plats7:
			var pd2: Dictionary = p
			if pd2.has("pocket_rect"):
				pocket = _d28_arr_rect(pd2["pocket_rect"])
		var pieces := [
			Rect2(alc_to.position.x, 0.0,
				pocket.position.x - alc_to.position.x, bottom),
			Rect2(pocket.position.x, 0.0, pocket.size.x, pocket.position.y),
			Rect2(pocket.position.x, pocket.end.y, pocket.size.x,
				bottom - pocket.end.y)]
		if _d28_is_nm:
			pieces = [
				Rect2(pocket.end.x, 0.0,
					alc_to.end.x - pocket.end.x, bottom),
				Rect2(pocket.position.x, 0.0, pocket.size.x, pocket.position.y),
				Rect2(pocket.position.x, pocket.end.y, pocket.size.x,
					bottom - pocket.end.y)]
		for i in range(3):
			var live3: Rect2 = pieces[i]
			live3.position.x += alc_off
			_d28_set_node(_d28_shaft_left[i], live3, true)
			_d28_shaft_rects.append(live3)
			_d28_dyn_rects.append(live3)
		var oth_from := _d28_arr_rect(from7[1])
		var oth_to := _d28_arr_rect(to7[1])
		var oth_live := Rect2(
			Vector2(lerpf(oth_from.position.x, oth_to.position.x, e7), 0.0),
			Vector2(oth_to.size.x, bottom))
		_d28_set_node(_d28_shaft_right, oth_live, true)
		_d28_shaft_rects.append(oth_live)
		_d28_dyn_rects.append(oth_live)
		var ledge_period := 0.65 if _d28_is_nm else 1.0
		var ledge_bob := 12.0 * sin(TAU * (t - _d28_shaft_t0) / ledge_period)
		var oth_off := oth_live.position.x - oth_to.position.x
		for i in range(3):
			var lr := _d28_arr_rect(to7[2 + i])
			var live4 := Rect2(lr.position.x + oth_off,
				lr.position.y + ledge_bob, lr.size.x, lr.size.y)
			_d28_set_node(_d28_ledge_nodes[i], live4, true)
			_d28_shaft_rects.append(live4)
			_d28_dyn_rects.append(live4)
		var delay7 := float(_d28_shaft_saw_data.get("start_delay_s", 0.0))
		var start_t := float(_d28_fire_t.get("T7", t)) + delay7
		if t >= start_t:
			var cy := maxf(float(_d28_shaft_saw_data.get("stop_cy", 492.0)),
				float(_d28_shaft_saw_data.get("start_cy", 652.0))
				- float(_d28_shaft_saw_data.get("rise_speed", 150.0))
				* (t - start_t))
			_d28_shaft_saw_cy = cy
			var scx := float(_d28_shaft_saw_data.get("cx", 638.0))
			var sr := float(_d28_shaft_saw_data.get("r", 90.0))
			_d28_items.append({"kind": "saw", "cx": scx, "cy": cy,
				"r": float(_d28_shaft_saw_data.get("visual_r", sr)),
				"serr": float(_d28_shaft_saw_data.get("serr", 0.96)),
				"hole_r": float(_d28_shaft_saw_data.get("hole_r", 17.0))})
			_d28_lethal_circles.append(Vector3(scx, cy, sr))


func _d28_update_visuals(delta: float, fresh: bool = true) -> void:
	if fresh:
		_d28_items = []
		_d28_dyn_rects = []
		_d28_lethal_rects = []
		_d28_lethal_circles = []
	if _d28_id == "L136":
		for i in range(_d28_stations.size()):
			var st: Dictionary = _d28_stations[i]
			var nub := _d28_arr_rect(st.get("nub_rect", [0, 0, 20, 16]))
			var pop := float(st.get("pop_ac", 0.0))
			var retract := float(st.get("retract_ac", 0.0))
			var grow := 1.0 if pop <= 0.0 else clampf(
				(_d28_attempt_t - pop) / 0.1, 0.0, 1.0)
			var f := grow * clampf((retract - _d28_attempt_t) / 0.1, 0.0, 1.0)
			var live := Rect2(nub.position.x, nub.position.y,
				nub.size.x, 4.0 + (nub.size.y - 4.0) * f)
			_d28_set_node(_d28_station_nodes[i], live, true)
			_d28_dyn_rects.append(live)
			if st.has("teeth_rect") and _d28_attempt_t >= float(st.get("teeth_ac", 0.0)):
				var teeth := _d28_arr_rect(st["teeth_rect"])
				_d28_items.append({"kind": "teeth", "rect": teeth,
					"dir": str(st.get("teeth_dir", "down")),
					"pitch": float(st.get("pitch_px", 16.0)),
					"mirror": _d28_is_nm})
				_d28_lethal_rects.append(teeth)
	elif _d28_id == "L137":
		_d28_pillar_step()
		if _d28_pillar_node != null:
			_d28_dyn_rects.append(Rect2(_d28_pillar_node.rect.position.x, 0.0,
				_d28_pillar_node.rect.size.x, _d28_pillar_bottom))
			_d28_items.append({"kind": "bumps",
				"x": _d28_pillar_node.rect.position.x,
				"w": _d28_pillar_node.rect.size.x,
				"top": 0.0, "bottom": _d28_pillar_bottom,
				"protrude": float(_d28_pillar.get("bump_protrude", 4.0)),
				"first_side": "right" if _d28_is_nm else "left"})
	elif _d28_id == "L138":
		if _d28_saw_state == 2:
			var r := float(_d28_circuit.get("r", 116.0))
			_d28_items.append({"kind": "saw", "cx": _d28_saw_pos.x,
				"cy": _d28_saw_pos.y, "r": r,
				"serr": float(_d28_circuit.get("serr", 0.96)),
				"hole_r": r * 0.3})
			_d28_lethal_circles.append(Vector3(_d28_saw_pos.x, _d28_saw_pos.y, r))
	elif _d28_id == "L139":
		for i in range(_d28_squares.size()):
			var sd: Dictionary = _d28_squares[i]
			var core := Rect2(float(sd.get("x", 0.0)), float(sd.get("y", 0.0)),
				float(sd.get("w", 44.0)), float(sd.get("h", 44.0)))
			var tr := _d28_tab_rect(i)
			_d28_set_node(_d28_tab_nodes[i], tr, tr.size.x > 0.0)
			if tr.size.x > 0.0:
				_d28_dyn_rects.append(tr)
			# H3 inset until core_expand_t on LEVEL clock
			# (not reset on death; NM inset-right).
			var inset := 0.0
			if _d28_level_t < float(sd.get("core_expand_t", 0.0)):
				inset = float(sd.get("core_inset_left",
					sd.get("core_inset_right", 0.0)))
			_d28_items.append({"kind": "tab", "core": core,
				"dir": str(sd.get("tab_dir", "up")),
				"inset_left": inset if not _d28_is_nm else 0.0,
				"inset_right": inset if _d28_is_nm else 0.0,
				"ext": float(_d28_tab_ext[i])})
		if not _d28_homing.is_empty():
			var grow_ac := float(_d28_homing.get("grow_ac", 3.8))
			var grow_s := float(_d28_homing.get("grow_s", 0.3))
			var detach_ac := float(_d28_homing.get("detach_ac", 4.4))
			var dp: Array = _d28_homing.get("detach_pos", [96, 265])
			# M1 tower_rect [40,244,44,48]: grows UP from
			# platform top y292, full width; remnant shrinks
			# height only (top descends), width stays 44.
			var remnant_delay := float(_d28_homing.get("remnant_delay_s", 0.37))
			var remnant_s := float(_d28_homing.get("remnant_s", 0.33))
			var tr_arr: Array = _d28_homing.get("tower_rect", [40, 244, 44, 48])
			var tower_full := _d28_arr_rect(tr_arr)
			var tower_f := 0.0
			if _d28_attempt_t >= grow_ac and _d28_attempt_t < detach_ac:
				tower_f = clampf((_d28_attempt_t - grow_ac)
					/ maxf(grow_s, 0.01), 0.0, 1.0)
			elif _d28_attempt_t >= detach_ac + remnant_delay \
					and _d28_attempt_t < detach_ac + remnant_delay + remnant_s:
				tower_f = 1.0 - (_d28_attempt_t - detach_ac - remnant_delay) \
					/ remnant_s
			elif _d28_attempt_t >= detach_ac \
					and _d28_attempt_t < detach_ac + remnant_delay:
				tower_f = 1.0
			_d28_tower_rect = Rect2()
			if tower_f > 0.0:
				var th := tower_full.size.y * tower_f
				var tower := Rect2(tower_full.position.x,
					tower_full.end.y - th, tower_full.size.x, th)
				_d28_tower_rect = tower
				_d28_items.append({"kind": "rect", "rect": tower})
			if _d28_homing_state > 0:
				var grow := 1.0
				if _d28_homing_state == 1:
					grow = clampf((_d28_attempt_t - grow_ac)
						/ maxf(grow_s, 0.01), 0.0, 1.0)
				_d28_items.append({"kind": "homing", "cx": _d28_homing_pos.x,
					"cy": _d28_homing_pos.y,
					"w": float(_d28_homing.get("w", 40.0)),
					"h": float(_d28_homing.get("h", 32.0)),
					"angle": _d28_homing_angle, "grow": grow})
	elif _d28_id == "L140" and fresh:
		_d28_phase_entities(delta)
	if _d28_layer != null and is_instance_valid(_d28_layer):
		_d28_layer.set_items(_d28_items)


# Push the hero out of dynamic solids (world space) along the
# smallest axis; crush-kill if still deeply overlapped.
func _d28_pushout() -> void:
	if player == null:
		return
	if _d28_id == "L140" and _d28_floor_rect.size.x > 0.0:
		var teeth_r := Rect2(_d28_floor_rect.position.x,
			_d28_floor_rect.position.y - 12.0,
			_d28_floor_rect.size.x, 12.0)
		var hw := _d28_hero_world()
		if _d28_world_rect().intersects(teeth_r) \
				and (hw.x < 260.0 or hw.x > 1020.0):
			player.global_position.x = _d28_floor_rect.end.x \
				+ player.pw * 0.5 + 0.5 if _d28_is_nm else \
				_d28_floor_rect.position.x - player.pw * 0.5 - 0.5
	for _pass in range(2):
		var prect := _d28_world_rect()
		var moved := false
		for r in _d28_dyn_rects:
			var rect: Rect2 = r
			if not prect.intersects(rect):
				continue
			var overlap := prect.intersection(rect)
			if overlap.size.x <= 1.0 or overlap.size.y <= 1.0:
				continue
			if _d28_id == "L140" and rect == _d28_floor_rect \
					and (_d28_hero_world().x < 260.0 \
						or _d28_hero_world().x > 1020.0):
				player.global_position.x = rect.end.x + player.pw * 0.5 + 0.5 \
					if _d28_is_nm else \
					rect.position.x - player.pw * 0.5 - 0.5
				moved = true
				prect = _d28_world_rect()
				continue
			if overlap.size.x < overlap.size.y:
				var dirn := -1.0 if prect.get_center().x < rect.get_center().x else 1.0
				player.global_position.x += dirn * (overlap.size.x + 0.5)
			else:
				var dirn2 := -1.0 if prect.get_center().y < rect.get_center().y else 1.0
				player.global_position.y += dirn2 * (overlap.size.y + 0.5)
			moved = true
			prect = _d28_world_rect()
		if not moved:
			break
	var prect2 := _d28_world_rect()
	for r in _d28_dyn_rects:
		var rect2: Rect2 = r
		if prect2.intersects(rect2):
			var ov := prect2.intersection(rect2)
			if ov.size.x > 6.0 and ov.size.y > 6.0:
				_die()
				return


func _d28_kill_step() -> void:
	var prect := _d28_world_rect()
	for r in _d28_lethal_rects:
		if prect.intersects(r):
			if OS.get_environment("D28_DEBUG") != "":
				print("D28KILL rect hero=", prect, " lethal=", r,
					" state=", d28_phase_state, " t=", _d28_attempt_t)
			_die()
			return
	for c in _d28_lethal_circles:
		var cv: Vector3 = c
		var closest := Vector2(
			clampf(cv.x, prect.position.x, prect.end.x),
			clampf(cv.y, prect.position.y, prect.end.y))
		if closest.distance_to(Vector2(cv.x, cv.y)) < cv.z:
			if OS.get_environment("D28_DEBUG") != "":
				print("D28KILL circle hero=", prect, " c=", cv,
					" state=", d28_phase_state, " t=", _d28_attempt_t)
			_die()
			return
	if _d28_id == "L139" and _d28_homing_state == 2:
		var hw := float(_d28_homing.get("w", 40.0)) * 0.5
		var hh := float(_d28_homing.get("h", 32.0)) * 0.5
		var ca := cos(_d28_homing_angle)
		var sa := sin(_d28_homing_angle)
		var axes := [Vector2(1, 0), Vector2(0, 1),
			Vector2(ca, sa), Vector2(-sa, ca)]
		var hc := _d28_homing_pos
		var pc := prect.get_center()
		var separated := false
		for axis in axes:
			var a: Vector2 = axis
			var hp := absf(a.dot(Vector2(ca, sa))) * hw \
				+ absf(a.dot(Vector2(-sa, ca))) * hh
			var pp := absf(a.x) * prect.size.x * 0.5 \
				+ absf(a.y) * prect.size.y * 0.5
			if absf(a.dot(hc - pc)) > hp + pp:
				separated = true
				break
		if not separated:
			_die()
			return


func _d28_publish() -> void:
	d28_level_t = _d28_level_t
	d28_attempt_t = _d28_attempt_t
	d28_is_nm = _d28_is_nm
	d28_door_state = _d28_door_state
	d28_pillar_bottom = _d28_pillar_bottom
	d28_saw_centre = _d28_saw_pos if _d28_saw_state == 2 else Vector2(-999, -999)
	d28_tab_state = _d28_tab_state.duplicate()
	d28_tab_ext = _d28_tab_ext.duplicate()
	d28_homing_state = _d28_homing_state
	d28_homing_pos = _d28_homing_pos
	d28_homing_vel = _d28_homing_vel
	d28_phase_state = _d28_state
	d28_bar_base_tops = _d28_bar_base
	d28_bar_actual_tops = _d28_bar_actual
	d28_pan_y = _d28_pan_y
	d28_hero_world = _d28_hero_world()
	d28_shaft_saw_cy = _d28_shaft_saw_cy
	d28_row_centres = []
	for row in _d28_rows:
		var rd: Dictionary = row
		var pts: Array = []
		if int(rd.get("state", 0)) in [1, 2, 3, 4]:
			for cxv in (rd.get("centres", []) as Array):
				pts.append(Vector2(float(cxv), float(rd.get("cy", -20.0))))
		d28_row_centres.append(pts)
	d28_col_rects = _d28_col_solid_rects.duplicate()
	d28_col_lethal_rects = _d28_col_lethal_rects.duplicate()
	d28_col_between_present = int(_d28_col_between.get("state", 0)) in [1, 2, 3]
	d28_col_pop_state = int(_d28_col_between.get("state", 0))
	d28_col_below_state = int(_d28_col_below.get("state", 0))
	d28_col_lefts = Vector2(float(_d28_col_below.get("left", -44.0)),
		float(_d28_col_between.get("left", -44.0)))
	d28_trio = _d28_trio.duplicate()
	d28_spawn_block_present = _d28_spawn_state == 0
	var bars_left := 0
	var vanish: Array = _d28_grille.get("vanish_lc", [])
	for vt in vanish:
		if _d28_attempt_t < float(vt):
			bars_left += 1
	d28_grille_bars = bars_left
	d28_exit_speed = float(_d28_bar_pair.get("exit_speed", 232.0))
	d28_low_block_rect = Rect2()
	if _d28_db_rects.size() > 0:
		d28_low_block_rect = _d28_db_rects[0]
	d28_mass_bottom = 0.0
	for r in _d28_mass_rects:
		var mr: Rect2 = r
		if mr.position.y < 200.0:
			d28_mass_bottom = maxf(d28_mass_bottom, mr.end.y)
	if _d28_shaft_state > 0 and _d28_shaft_rects.size() > 0:
		d28_mass_bottom = (_d28_shaft_rects[0] as Rect2).end.y
	d28_floor_teeth_top = _d28_floor_rect.position.y - 12.0 \
		if _d28_floor_rect.size.x > 0.0 else 9999.0
	d28_tab_rects = []
	d28_tab_core_rects = []
	for i in range(_d28_squares.size()):
		d28_tab_rects.append(_d28_tab_rect(i))
		var sd2: Dictionary = _d28_squares[i]
		var core2 := Rect2(float(sd2.get("x", 0.0)),
			float(sd2.get("y", 0.0)), float(sd2.get("w", 44.0)),
			float(sd2.get("h", 44.0)))
		if _d28_level_t < float(sd2.get("core_expand_t", 0.0)):
			var ins := float(sd2.get("core_inset_left",
				sd2.get("core_inset_right", 0.0)))
			if _d28_is_nm:
				core2.size.x -= ins
			else:
				core2.position.x += ins
				core2.size.x -= ins
		d28_tab_core_rects.append(core2)
	d28_tower_rect = _d28_tower_rect
	d28_station_rects = []
	for n in _d28_station_nodes:
		var sn := n as TTPlatform
		d28_station_rects.append(sn.live_rect() if sn != null and sn.visible else Rect2())
	d28_door_rect = door.door_rect() if door != null else Rect2()
	d28_door_panel = Vector2(door.panel_w, door.draw_w) if door != null else Vector2.ZERO
	d28_homing_detach_vel = _d28_homing_detach_vel
	d28_lethal_rects = _d28_lethal_rects.duplicate()
	d28_lethal_circles = _d28_lethal_circles.duplicate()
	d28_dyn_rects = _d28_dyn_rects.duplicate()
	d28_row_info = []
	for row in _d28_rows:
		var rd2: Dictionary = row
		d28_row_info.append({
			"state": int(rd2.get("state", 0)),
			"cy": float(rd2.get("cy", -20.0)),
			"spawn_t": float(rd2.get("spawn_t", -1.0)),
			"centres": (rd2.get("centres", []) as Array).duplicate()})
	d28_door_block_rects = _d28_db_rects.duplicate()
	d28_fire_t = _d28_fire_t.duplicate()
	d28_items = _d28_items.duplicate()
	d28_bar_rects = _d28_bar_rects.duplicate()
	d28_mass_rects = _d28_mass_rects.duplicate()


func set_d29_extras(level: Dictionary) -> void:
	_d29_id = str(level.get("id", ""))
	if _d29_id not in ["L141", "L142", "L143", "L144", "L145"]:
		_d29_id = ""
		return
	d29_is_nm = TTState.nightmare
	var plat_col := Color("#34013D")
	var bg_col := Color("#8C6454")
	for p in platforms:
		if p is TTPlatform:
			plat_col = (p as TTPlatform).plat_col
			break
	_d29_layer = TTD29Layer.new()
	add_child(_d29_layer)
	_d29_layer.setup(level, player, platforms, plat_col, bg_col,
		d29_is_nm)
	d29_pub = _d29_layer.pub


func _d29_step(delta: float) -> void:
	if _d29_layer == null or dead or level_completed:
		return
	if _d29_layer.step(delta, teleporting):
		d29_pub = _d29_layer.pub
		_die()
		return
	d29_pub = _d29_layer.pub


func _d29_reset() -> void:
	if _d29_layer == null:
		return
	_d29_layer.reset()
	d29_pub = _d29_layer.pub


func set_d30_extras(level: Dictionary) -> void:
	_d30_id = str(level.get("id", ""))
	if _d30_id not in ["L146", "L147", "L148", "L149", "L150"]:
		_d30_id = ""
		return
	d30_is_nm = TTState.nightmare
	# Palette 73 (builder already swapped bg/platform for the
	# L150 invert_palette level in its stored palette; platform
	# nodes carry plat_col, L150 has no platform nodes).
	var plat_col := Color("#15062E")
	var bg_col := Color("#933D4A")
	if _d30_id == "L150":
		plat_col = Color("#933D4A")
		bg_col = Color("#15062E")
	else:
		for p in platforms:
			if p is TTPlatform:
				plat_col = (p as TTPlatform).plat_col
				break
	_d30_layer = TTD30Layer.new()
	add_child(_d30_layer)
	_d30_layer.setup(level, player, platforms, door, self,
		plat_col, bg_col, d30_is_nm)
	d30_pub = _d30_layer.pub


func _d30_step(delta: float) -> void:
	if _d30_layer == null or dead or level_completed:
		return
	if _d30_layer.step(delta):
		d30_pub = _d30_layer.pub
		_die()
		return
	d30_pub = _d30_layer.pub


func _d30_reset() -> void:
	if _d30_layer == null:
		return
	_d30_layer.reset()
	d30_pub = _d30_layer.pub


func set_d31_extras(level: Dictionary) -> void:
	_d31_id = str(level.get("id", ""))
	if _d31_id not in ["L151", "L152", "L153", "L154", "L155"]:
		_d31_id = ""
		return
	d31_is_nm = TTState.nightmare
	# Palette 74.
	var plat_col := Color("#D14E2A")
	var bg_col := Color("#C6CB7B")
	for p in platforms:
		if p is TTPlatform:
			plat_col = (p as TTPlatform).plat_col
			break
	_d31_layer = TTD31Layer.new()
	add_child(_d31_layer)
	# Saw disc draws BEHIND the floor mass (semicircle above
	# floor, lower half only in gaps): move the layer before
	# the first platform node in tree order (same z 0).
	for i in range(get_child_count()):
		if get_child(i) is TTPlatform:
			move_child(_d31_layer, i)
			break
	_d31_layer.setup(level, player, platforms, door, self,
		plat_col, bg_col, d31_is_nm)
	d31_pub = _d31_layer.pub


func _d31_step(delta: float) -> void:
	if _d31_layer == null or dead or level_completed:
		return
	if _d31_layer.step(delta):
		d31_pub = _d31_layer.pub
		_die()
		return
	d31_pub = _d31_layer.pub


func _d31_reset() -> void:
	if _d31_layer == null:
		return
	_d31_layer.reset()
	d31_pub = _d31_layer.pub


func set_d32_extras(level: Dictionary,
		p_bg_col: Color = Color("#6C3483")) -> void:
	# Door 33 D33: extras L156-L165, saw only L160/L165;
	# bg_col taken from the level palette by the builder.
	_d32_id = str(level.get("id", ""))
	if _d32_id not in ["L156", "L157", "L158", "L159", "L160",
			"L161", "L162", "L163", "L164", "L165"]:
		_d32_id = ""
		return
	d32_is_nm = TTState.nightmare
	if _d32_id not in ["L160", "L165"]:
		d32_pub = {}
		return
	var plat_col := Color("#F2E3C6")
	var bg_col := p_bg_col
	for p in platforms:
		if p is TTPlatform:
			plat_col = (p as TTPlatform).plat_col
			break
	_d32_layer = TTD32Layer.new()
	add_child(_d32_layer)
	for i in range(get_child_count()):
		if get_child(i) is TTPlatform:
			move_child(_d32_layer, i)
			break
	_d32_layer.setup(level, player, platforms, plat_col, bg_col,
		d32_is_nm)
	d32_pub = _d32_layer.pub


func _d32_step(delta: float) -> void:
	if _d32_layer == null or dead or level_completed:
		return
	if _d32_layer.step(delta):
		d32_pub = _d32_layer.pub
		_die()
		return
	d32_pub = _d32_layer.pub


func _d32_reset() -> void:
	if _d32_layer == null:
		return
	_d32_layer.reset()
	d32_pub = _d32_layer.pub


func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	# Door 8: the L039 lower warp/block appear trigger runs even
	# during death-hold (the official's lower warp can first appear
	# after the hero's death). The platform nodes' own
	# _physics_process keeps running while dead, so the appear delay
	# completes; this check only fires the trigger.
	_check_warp_triggers()
	# Door 19 D19-3 (04 Dec 2026): the L094 door rides lift 6 --
	# the carry runs before the dead early-return (like the warp
	# triggers above), so the door follows lift 6's on_death
	# retract during the death hold too. No-op outside L094.
	_d19_step(delta)
	# Door 24 recheck fix round 2 (SK2-1, 10 Dec 2026): the L119
	# ceiling keeps descending while the hero is gone (death hold
	# / the 0.9 s win-delay window) -- step it BEFORE the dead /
	# completed early-returns below. Guarded to dead/completed
	# only, so live frames still step exactly once, at the D24
	# block below. _d24_step guards its own trigger/kill while
	# dead/completed, so this only advances an already-started
	# ceiling (plus the B2-1 dash-row visibility).
	if _d24_level_id != "" and (dead or level_completed):
		_d24_step(delta)
	if dead:
		return
	if level_completed:
		return
	# Door 8: teleport in progress -- advance the timer; the death
	# checks below are skipped while teleporting.
	if teleporting:
		_teleport_t += delta
		if _d29_id != "":
			_d29_step(delta)
		if _teleport_t >= TELEPORT_TIME:
			_finish_teleport()
		return
	# Door 8: warp overlap poll -- the teleport takes precedence
	# over the hazard/fall/door checks below (no hazard overlaps a
	# warp rect in D08, so this is safe).
	for p in platforms:
		if p is TTPlatform:
			var w := p as TTPlatform
			if w.warp_is_active() and player.player_rect().intersects(w.warp_live_rect()):
				_start_teleport(w)
				return
	# Door 9: scale trigger poll -- a pad/zone starts the
	# growth/shrink effect on overlap (the player owns the size
	# state). Jump-triggered zones (D9-21) fire only when the hero
	# jumps with his centre inside the pocket rect.
	_check_scale_triggers()
	# Door 10: the moving-door state machine (flee / train / slide /
	# roam). Runs after the scale triggers and before the hazards,
	# so it freezes during the death-hold and respects the teleport
	# early-return above, like the warp/scale steps.
	_door_motion_step(delta)
	# Door 12 D12: corridor close / attempt timers / C bar retract.
	# Same frame position as the door motion (frozen during the
	# death-hold, reset on retry).
	_d12_corridor_step(delta)
	_d12_timers_step(delta)
	_d12_bar_step(delta)
	# Door 13 D13: drop_bar teeth gate (L064 only; no-op on other
	# levels -- _d13_bar/_d13_teeth are null there). Same frame
	# position as the D12 steps.
	_d13_step(delta)
	# Door 15 D15-2: the Stage A door-slide animation step (L071
	# only; no-op elsewhere -- _d15_slide is empty there). Runs
	# BEFORE the wrap early-return below, so the slide starts
	# during the off-screen gap and keeps animating while the hero
	# is off-screen.
	_d15_slide_step(delta)
	# Door 15 D15 (fix round): the floor-wave arming poll (L074
	# only; no-op elsewhere -- no wave-master segment exists).
	_d15_wave_step(delta)
	# Door 16 D16-10: the D16 state machines (L076-L080 only;
	# no-op elsewhere -- _d16_level_id is "" there). The level
	# clock advances here (live play only -- this point is after
	# the dead/completed early-returns).
	if _d16_level_id != "":
		_d16_level_t += delta
		_d16_slide_step(delta)
		_d16_b_step(delta)
		_d16_wave_step(delta)
		_d16_c_step(delta)
		_d16_reveal_step(delta)
		_d16_cap_step(delta)
		_d16_sweep_step(delta)
	# Door 17 D17-1/D17-6/D17-7: the D17 state machines (L081-L085
	# only; no-op elsewhere -- _d17_level_id is "" there). Same
	# frame position as the D16 steps.
	if _d17_level_id != "":
		_d17_level_t += delta
		_d17_step(delta)
	# Door 18 D18-1: the D18 state machine (L086-L090 only;
	# no-op elsewhere -- _d18_level_id is "" there). Same frame
	# position as the D16/D17 steps.
	if _d18_level_id != "":
		_d18_level_t += delta
		_d18_step(delta)
	# Door 21 D21 (06 Dec 2026): the D21 state machines (L101-L105
	# only; no-op elsewhere -- _d21_level_id is "" there). Same
	# frame position as the D16/D17/D18 steps.
	if _d21_level_id != "":
		_d21_level_t += delta
		_d21_step(delta)
		if dead:
			return
	# Door 22 D22 (09 Dec 2026): the Bomb state machines
	# (L106-L110 only; no-op elsewhere -- _d22_level_id is ""
	# there). The wave clock is absolute (never reset on death);
	# the L110 attempt clock resets in _d22_reset(). Same frame
	# position as the D16/D17/D18/D21 steps.
	if _d22_level_id != "":
		_d22_level_t += delta
		_d22_attempt_t += delta
		_d22_step(delta)
		if dead:
			return
	# Door 23 D23 (10 Dec 2026): the Bullets state machines
	# (L111-L115 only; no-op elsewhere -- _d23_level_id is ""
	# there). The level clock is absolute (never reset on death);
	# the attempt clock resets in _d23_reset(). Same frame
	# position as the D16/D17/D18/D21/D22 steps.
	if _d23_level_id != "":
		_d23_level_t += delta
		_d23_attempt_t += delta
		_d23_step(delta)
		if dead:
			return
	# Door 24 D24 (10 Dec 2026): the Jumping state machines
	# (L116-L120 only; no-op elsewhere -- _d24_level_id is ""
	# there). The level clock is absolute (never reset on death);
	# the attempt clock resets in _d24_reset(). Same frame
	# position as the D16/D17/D18/D21/D22/D23 steps.
	if _d24_level_id != "":
		_d24_level_t += delta
		_d24_attempt_t += delta
		_d24_step(delta)
		if dead:
			return
	# Door 25 D25 (11 Dec 2026): the Updown state machines
	# (L121-L125 only; no-op elsewhere -- _d25_level_id is ""
	# there). The level clock is absolute (never reset on death);
	# the attempt clock resets in _d25_reset(). Same frame
	# position as the D16/D17/D18/D21/D22/D23/D24 steps.
	if _d25_level_id != "":
		_d25_level_t += delta
		_d25_attempt_t += delta
		_d25_step(delta)
		if dead:
			return
	# Door 26 D26 (11 Dec 2026): the Invert state machines
	# (L126-L130 only; no-op elsewhere -- _d26_level_id is ""
	# there). The level clock is absolute (never reset on death);
	# the attempt clock resets in _d26_reset(). Same frame
	# position as the D16/D17/D18/D21/D22/D23/D24/D25 steps.
	if _d26_level_id != "":
		_d26_level_t += delta
		_d26_attempt_t += delta
		_d26_step(delta)
		if dead:
			return
	# Door 27 D27 (12 Dec 2026): the Rhythm state machines
	# (L131-L135 only; no-op elsewhere -- _d27_level_id is ""
	# there). The level clock is absolute (never reset on death);
	# the attempt clock resets in _d27_reset(). Same frame
	# position as the D16/D17/D18/D21/D22/D23/D24/D25/D26 steps.
	if _d27_level_id != "":
		_d27_level_t += delta
		_d27_attempt_t += delta
		_d27_step(delta)
		if dead:
			return
	# Door 28 D28 (12 Dec 2026): the Jetpack state machines
	# (L136-L140 only; no-op elsewhere -- _d28_id is "" there).
	if _d28_id != "":
		_d28_level_t += delta
		_d28_attempt_t += delta
		_d28_step(delta)
		if dead:
			return
	# Door 29 D29 (14 Dec 2026): the Sharp state machines
	# (L141-L145 only; no-op elsewhere -- _d29_id is "" there).
	if _d29_id != "":
		_d29_step(delta)
		if dead:
			return
	# Door 30 D30 (15 Dec 2026): the Escape state machines
	# (L146-L150 only; no-op elsewhere -- _d30_id is "" there).
	# Runs before hazard/fall/door checks so L149 lock / L150
	# phase gating (door_win_allowed) is current this frame.
	if _d30_id != "":
		_d30_step(delta)
		if dead:
			return
	# Door 31 D31 (15 Dec 2026): the Startup state machines
	# (L151-L155 only; no-op elsewhere -- _d31_id is "" there).
	if _d31_id != "":
		_d31_step(delta)
		if dead:
			return
	# Door 32 D32: keyrun_saw state machine (L160 only).
	if _d32_id != "":
		_d32_step(delta)
		if dead:
			return
	# Door 15 D15-1: toroidal screen-edge wrap (L071-L075 only;
	# d15_wrap_enabled is false everywhere else). While a wrap is
	# in progress the gap step runs and the frame returns early
	# (the hero is off-screen: no hazard / fall / door checks,
	# like the teleport early-return above); otherwise the exit
	# detector runs and a fresh exit skips the rest of the frame.
	# Door 16 D16-10: the L079 vertical wrap (launch / hang /
	# drop-fall). Runs in the D15 wrap frame position (before the
	# hazard / fall / door checks); a scripted phase (launch/hang)
	# or a fresh bottom-wrap skips the rest of the frame.
	if _d16_wrap_step(delta):
		return
	if d15_wrapping:
		_d15_wrap_step(delta)
		return
	if _d15_wrap_detect():
		return
	# Door 9 D9-28b (29 Nov 2026): the L044 bar walking-shrink.
	# The D hero does NOT shrink on the block-climb jumps
	# (shrink_on_jump is false on L044, D9-28a; and he is wide,
	# not tall, D9-30) -- he shrinks while WALKING on the corridor
	# bar, once his wide body is fully over it (att1 f2281-2288:
	# w292->7, feet flat ~169, no jumps). The bar rect
	# [4,340,618,48] is unique to L044, so the rule is scoped by
	# that exact rect, not by level id (this runtime never
	# receives the id). Fires every frame while the condition
	# holds; start_scale_shrink() is a no-op once he is normal.
	# Door 9 D9-31 (29 Nov 2026): the L043 door-ledge
	# walking-shrink (same shape -- the C hero is wide, not tall,
	# so a floor jump does not shrink him, D9-30; he shrinks while
	# walking the door ledge toward the door, f2167-2172).
	# Centre-over trigger (not fully-over): his 235 px body is
	# wider than the 220 px ledge, so fully-over is impossible;
	# the centre-anchored shrink (D9-30b) keeps him supported
	# while narrowing around his centre.
	# D9-28b REVISED (29 Nov 2026): the L044 bar is centre-over
	# too, not fully-over -- att1's shrink starts at cx492
	# (720) with the 584 px body overhanging the bar's right
	# end (622) by 162 px, and fully-over is unreachable (the
	# left wall p2 stops him at centre 340, fully-over needs
	# centre <= 330). The bars are found by (w, h, top) --
	# mirror-invariant -- not by a hardcoded x: in nightmare
	# mode the level is mirrored, so a hardcoded normal-mode x
	# rect never matches and the hero can never shrink on the
	# bar/ledge (L043 NM: stuck wide on the ledge, unwinnable).
	# _shrink_bar_rect returns the platform's LIVE rect (already
	# mirrored); an empty rect means the bar is not in this level.
	var bar44 := _shrink_bar_rect(618.0, 48.0, 340.0)
	if bar44.size.x > 0.0:
		_check_walking_shrink(bar44, true)
	var ledge43 := _shrink_bar_rect(220.0, 46.0, 150.0)
	if ledge43.size.x > 0.0:
		_check_walking_shrink(ledge43, true)
	var prect := player.player_rect()
	for h in hazards:
		if h.kills(prect):
			_die()
			return
	# Door 15 D15-1 (M3): the fall-death check is suppressed while
	# wrapping -- the hero's feet pass y760 during the off-screen
	# gap (the gap is a real interval, not an instant teleport),
	# and a wrap must never be a death. The wrap detector above
	# starts the wrap at feet y720, before the death line.
	# Model round C3: fall death reads WORLD feet (L140 pan
	# shifts global y; pan is 0 on every other level).
	if not d15_wrapping and not _d16_in_scripted() and player.feet_pos().y - _d28_pan_y > TTuning.FALL_DEATH_Y:
		_die()
		return
	# Door 9 D9-16: the door opens only at normal size (15x39 +-2).
	# Door 10: the win is gated by the moving door -- false while
	# the L047 exit door has not materialized, while the L049 door
	# is anywhere but HOLD_FAR, and during the L046 dissolve (the
	# hero is ~15 px from the fading far door and would otherwise
	# win at a position the official never shows). Default true.
	var prect_world := prect
	prect_world.position.y -= _d28_pan_y
	if door != null and door_win_allowed and prect_world.intersects(door.door_rect()) \
			and player.scale_is_normal() and _d26_win_ok():
		level_completed = true
	# Door 20 D20-1 (05 Dec 2026): the L096 slab crush runs
	# AFTER the win check, so the win wins ties.
	_d20_crush_step()


func _check_scale_triggers() -> void:
	# Door 9: scale pads/zones start the growth/shrink effect on
	# overlap (the player owns the size state). Jump-triggered
	# zones (D9-21, E upper) fire only when the hero jumps with
	# his centre inside the pocket rect -- the transcribed zone
	# rect itself can never overlap the airborne hero (R-1).
	var prect := player.player_rect()
	var jumped := player.jump_started_this_frame
	for p in platforms:
		if p is TTPlatform:
			var s := p as TTPlatform
			if s.kind != "scale":
				continue
			# D9-32: a scale record latches on its FIRST trigger
			# per attempt (B att14: after the jump-shrink the
			# hero walks right over the right pad with zero
			# re-growth, f1574-1603). Re-overlap never re-triggers.
			if s.scale_used:
				continue
			if s.scale_trigger == "jump_in_pocket":
				if jumped and s.scale_pocket.has_point(player.global_position):
					s.scale_used = true
					player.apply_scale_effect(s)
			elif prect.intersects(s.scale_live_rect()):
				s.scale_used = true
				player.apply_scale_effect(s)
	player.jump_started_this_frame = false


# Door 9 D9-28b/D9-31 (29 Nov 2026): a walking-shrink rule,
# scoped by one exact rect. The wide (not tall) hero shrinks
# while WALKING on the rect: L044 corridor bar [4,340,618,48]
# (att1 f2281-2288) once his whole body is over it
# (centre_only=false -- his 584 px body fits the 618 px bar);
# L043 door ledge [1056,150,220,46] (win f2167-2172) once his
# CENTRE is over it (centre_only=true -- his 235 px body is wider
# than the 220 px ledge, so fully-over is impossible; the
# centre-anchored shrink, D9-30b, keeps him supported while
# narrowing). Both rects are unique to their level, so the rule
# is scoped by the rect, not by level id (this runtime never
# receives the id). Shrinking earlier, while his body still
# overhangs the open section / the pit, would drop him. Fires
# every frame while the condition holds; start_scale_shrink()
# is a no-op once normal.


# Door 9 (29 Nov 2026): find a shrink bar by its mirror-invariant
# (w, h, top). The caller passes the L044 bar (618x48, top 340)
# or the L043 door ledge (220x46, top 150 -- rev. 6, R3-1: was
# 220x42, top 152); this returns the
# platform's LIVE rect in the current (possibly mirrored) level,
# or an empty rect when the bar is not in this level. Only solid
# platforms are considered (the scale zones are not solids).
# The (w, h, top) is unique in each level, and the hero is only
# ever enlarged in Door 9, so a match in another level is inert.
func _shrink_bar_rect(w: float, h: float, top: float) -> Rect2:
	for p in platforms:
		if p is TTPlatform:
			var s := p as TTPlatform
			if str(s.kind) != "solid":
				continue
			var r := s.live_rect()
			if absf(r.size.x - w) < 0.5 and absf(r.size.y - h) < 0.5 \
					and absf(r.position.y - top) < 0.5:
				return r
	return Rect2(-1, -1, 0, 0)


func _check_walking_shrink(bar: Rect2, centre_only: bool) -> void:
	if not player.scale_is_enlarged():
		return
	if player.scale_mode != "stretch_horizontal":
		return
	var feet := player.feet_pos()
	if absf(feet.y - bar.position.y) > 6.0:
		return
	var prect := player.player_rect()
	if centre_only:
		if feet.x < bar.position.x or feet.x > bar.end.x:
			return
	elif prect.position.x < bar.position.x or prect.end.x > bar.end.x:
		return
	player.start_scale_shrink()


func _check_warp_triggers() -> void:
	# Door 8: L039 -- the lower warp + block appear only once the
	# corridor (stepper) warp is at its final slot (F-9: early falls
	# at slot 134 show no appearance) and the hero's feet pass
	# LOWER_WARP_TRIGGER_FEET_Y. Fires once per attempt (appear_now()
	# is a no-op once shown or pending). No-op on every other level
	# (no platform carries appears_when "hero_falls_below_corridor"
	# there). The runtime polls this trigger while the hero is dead,
	# so the warp can first appear after the hero's death, as in
	# the official video (att1/att3).
	# F-4 revised (29 Nov 2026): the appear timers run from the
	# stepper's FIRST arrival at the final slot (official: block
	# 55/56/56 frames @30fps, warp 81/80/80 frames after the 6th
	# touch — entry-based delays vary because the hero's fall time
	# from the 6th touch varies). The runtime passes that timestamp
	# as appear_now()'s origin; each node's per-node appear_delay
	# (block 1.86 s, warp 2.68 s) counts from it.
	var stepper_at_final := false
	var stepper_final_at := -1.0
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).warp_stepper_at_final_slot():
			stepper_at_final = true
			stepper_final_at = (p as TTPlatform).warp_final_slot_at()
			break
	if not stepper_at_final:
		return
	if player.feet_pos().y > LOWER_WARP_TRIGGER_FEET_Y:
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).appear_when == "hero_falls_below_corridor":
				(p as TTPlatform).appear_now(stepper_final_at)


func _start_teleport(w: TTPlatform) -> void:
	# The exit is read BEFORE on_teleport_used(): the stepper's exit
	# is relative to the slot the hero touched (pre-advance centre).
	_teleport_exit = w.warp_exit_point()
	if _d29_layer != null:
		_d29_layer.on_warp_start(_teleport_exit,
			player.feet_pos().y if player != null else 0.0)
		d29_pub = _d29_layer.pub
	_teleport_warp = w
	teleporting = true
	_teleport_t = 0.0
	if _burst == null:
		_burst = TTDeathParticles.new()
		add_child(_burst)
	_burst.spawn_burst(player.global_position)
	w.on_teleport_used()
	# D8-9: a warp that opens the shaft retracts the shaft group
	# (solids + hazards with retracts_with "shaft") and shows the
	# warps waiting for it (appears_when "w2_used").
	if w.warp_opens_shaft:
		_set_shaft_open(true)
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).appear_when == "w2_used":
				(p as TTPlatform).appear_now()
	# E roamer: a floor-warp use advances the roamer to its next slot.
	if w.warp_subtype == "consumer":
		for p in platforms:
			if p is TTPlatform and (p as TTPlatform).warp_subtype == "roamer":
				(p as TTPlatform).warp_advance_roamer()
	if player != null and is_instance_valid(player):
		player.velocity = Vector2.ZERO
		player.visible = false
		player.set_physics_process(false)


func _finish_teleport() -> void:
	teleporting = false
	if player == null or not is_instance_valid(player):
		_teleport_warp = null
		return
	# The exit is (centre-x, feet-y): the player's position is its
	# centre, so the centre y is exit_y - ph/2. The hero reappears
	# with velocity 0 and falls with the door-wide fall gravity.
	player.global_position = _teleport_exit + Vector2(0, -player.ph * 0.5)
	player.velocity = Vector2.ZERO
	player.reset_state()
	player.visible = true
	player.set_physics_process(true)
	_teleport_warp = null
	if _d29_layer != null:
		_d29_layer.on_warp_finish(_teleport_exit)
		d29_pub = _d29_layer.pub


func _set_shaft_open(open: bool) -> void:
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).retracts_with == "shaft":
			(p as TTPlatform).set_retracted(open)
	for h in hazards:
		if h is TTHazard and (h as TTHazard).retracts_with == "shaft":
			(h as TTHazard).set_retracted(open)


func _draw() -> void:
	# Door 16 D16-10 (02 Dec 2026): the L080 sweep wall -- the
	# swept region draws in the palette-59 trap colour. Nothing draws
	# when the sweep is not running. Rev. 4.4 (S-3): the band is a
	# DIAGONAL finite-width (~650 px) band, not a full-height vertical
	# rect — the leading edge is vertical above y200, then slants
	# (slope 0.87) to the floor; the trailing edge is parallel. D16-NM:
	# the swept region is the side the wall has already passed — right
	# of it when it sweeps left (normal), left of it when it sweeps
	# right (nightmare) — and the slant mirrors with it.
	if _d16_sweeping:
		var drop := D16_SWEEP_SLANT * (720.0 - D16_SWEEP_KINK_Y)
		var pts: PackedVector2Array
		if _d16_sweep_dir < 0.0:
			pts = PackedVector2Array([
				Vector2(_d16_sweep_x, 0.0),
				Vector2(_d16_sweep_x + D16_SWEEP_WIDTH, 0.0),
				Vector2(_d16_sweep_x + D16_SWEEP_WIDTH, D16_SWEEP_KINK_Y),
				Vector2(_d16_sweep_x + D16_SWEEP_WIDTH + drop, 720.0),
				Vector2(_d16_sweep_x + drop, 720.0),
				Vector2(_d16_sweep_x, D16_SWEEP_KINK_Y)])
		else:
			pts = PackedVector2Array([
				Vector2(_d16_sweep_x - D16_SWEEP_WIDTH, 0.0),
				Vector2(_d16_sweep_x, 0.0),
				Vector2(_d16_sweep_x, D16_SWEEP_KINK_Y),
				Vector2(_d16_sweep_x - drop, 720.0),
				Vector2(_d16_sweep_x - D16_SWEEP_WIDTH - drop, 720.0),
				Vector2(_d16_sweep_x - D16_SWEEP_WIDTH, D16_SWEEP_KINK_Y)])
		draw_colored_polygon(pts, D16_SWEEP_COL)
	# Door 26 D26: the L130 warp spirals -- ~40 px platform-purple
	# markers left at each warp entry, persisting across deaths
	# (spec §3.6). Drawn as three concentric arcs + a centre dot.
	if not _d26_spirals.is_empty():
		var _sc := Color("#3A0D97")
		for _sp in _d26_spirals:
			var _c := _sp as Vector2
			draw_arc(_c, 6.0, 0.0, TAU, 24, _sc, 2.0)
			draw_arc(_c, 12.0, 0.0, TAU * 0.75, 24, _sc, 2.0)
			draw_arc(_c, 18.0, TAU * 0.25, TAU, 24, _sc, 2.0)
			draw_circle(_c, 2.0, _sc)


func _unhandled_input(event: InputEvent) -> void:
	if not dead:
		return
	# Ignore the death frame itself: input dispatched in the same
	# rendered frame as the death must not instantly retry.
	if Engine.get_process_frames() <= _death_process_frame:
		return
	var edge := false
	if event is InputEventKey:
		var key := event as InputEventKey
		edge = key.pressed and not key.echo
	elif event is InputEventScreenTouch:
		edge = (event as InputEventScreenTouch).pressed
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		edge = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	if edge:
		_retry()


func _die() -> void:
	# Synchronous: the deaths increase IS the death signal for the
	# autopilot and the game mirror. Everything else is the hold state.
	deaths += 1
	dead = true
	_death_gen += 1
	_death_process_frame = Engine.get_process_frames()
	if player != null and is_instance_valid(player):
		player.velocity = Vector2.ZERO
		player.visible = false
		player.set_physics_process(false)
	# Traps/platforms are deliberately NOT reset here: they stay held
	# visible until retry. No auto-retry timer (tap-only, see contract).
	# Door 19 D19-7 (04 Dec 2026): an on_death lift starts its
	# animated retract now (during the death hold -- the platform
	# nodes keep stepping while dead). A no-op for on_retry lifts
	# and for lifts already at rest; the snap in reset_state() is
	# the final state.
	for p in platforms:
		if p is TTPlatform:
			(p as TTPlatform).begin_death_retract()
	# Door 21 D21 (06 Dec 2026): the L103 sweep discs fade out
	# after death (MODEL: 1.0 s lag + 0.2 s fade, within the
	# measured 0.6-2.8 s vanish lag). The fade plays during the
	# death hold (platform nodes keep stepping while dead).
	for p in platforms:
		if p is TTPlatform:
			(p as TTPlatform).d21_on_death()


func _retry() -> void:
	if not dead:
		return
	dead = false
	# Door 8: clear any teleport state (defensive -- a teleport
	# cannot be in progress while dead, but a stale flag would wedge
	# the next attempt).
	teleporting = false
	_teleport_warp = null
	_teleport_t = 0.0
	if player == null or not is_instance_valid(player):
		return
	# Respawn FIRST: hazard reset_state() reads the player position.
	player.global_position = spawn_centre
	player.velocity = Vector2.ZERO
	player.reset_state()
	player.visible = true
	player.set_physics_process(true)
	for p in platforms:
		p.reset_state()
	for h in hazards:
		h.reset_state()
	# Door 10: re-enter the moving door's initial state (the door
	# node + train pool + dock/retract are restored; the platform
	# loop above already reset the platform nodes themselves).
	_door_motion_reset()
	# Door 12 D12: reset the corridor / timers / bar attempt state
	# (the platform loop above already restored the nodes).
	_d12_reset()
	# Door 15 D15: reset the wrap + slide attempt state (the
	# bottom-wrap count restarts; the door snaps back to home;
	# the hazards reset via their own reset_state() above).
	_d15_reset()
	# Door 16 D16-10: reset the D16 attempt state (door home,
	# pit closed, reveal re-armed, sweep cleared, wrap cleared).
	_d16_reset()
	# Door 17 D17-1/D17-4/D17-6: reset the D17 attempt state
	# (level clock, thin trigger, fall, hero-cx tracker).
	_d17_reset()
	# Door 18 D18-1: reset the D18 attempt state (level clock,
	# retract fired, feet tracker).
	_d18_reset()
	# Door 19 D19-3: reset the D19 attempt state (the door snaps
	# back to its stored home).
	_d19_reset()
	# Door 21 D21 (06 Dec 2026): reset the D21 attempt state
	# (gate to state A, saw re-hidden, panel MODEL latch cleared,
	# entry lift cancelled). The sliding door is NOT reset
	# (reset_on_death is false).
	_d21_reset()
	# Door 22 D22 (09 Dec 2026): reset the D22 attempt state
	# (L110 attempt clock + bars + ceiling + sliding door; the
	# absolute wave clock and the L107 products persist).
	_d22_reset()
	# D22-RUNTIME-6 (fix round 1 cycle 3, rev. 4.3): arm the
	# post-retry respawn grace -- 0.8 s of level time from the retry
	# instant (see the _d22_grace_until declaration). Set here, in
	# _retry, never in _d22_reset (which also runs at build, where
	# no grace is wanted) and never on a fresh build.
	_d22_grace_until = _d22_level_t + 0.8
	# Door 23 D23 (10 Dec 2026): reset the D23 attempt state
	# (attempt clock, live bullets cleared, L113 pending flip
	# fired on the death-blank; the absolute level clock, the
	# L113 arrangement / door side and the L115 spawn index
	# persist).
	_d23_reset()
	# Door 24 D24 (10 Dec 2026): reset the D24 attempt state
	# (ceiling edge back to rest, trigger re-armed; the absolute
	# level clock persists).
	_d24_reset()
	# Door 25 D25 (11 Dec 2026): reset the D25 attempt state
	# (gap restarts at gap_x0, door + right wall teleport back to
	# rest, pit + pop-up reset to closed/rest; the absolute level
	# clock persists).
	_d25_reset()
	# Door 26 D26 (11 Dec 2026): reset the D26 attempt state
	# (gaps snap closed, doors teleport back to home, teeth
	# retract, warp ends; the absolute level clock and the L130
	# warp spirals persist).
	_d26_reset()
	# Door 27 D27 (12 Dec 2026): reset the D27 attempt state
	# (saw resets, segment back ON, slide bump back HOME, rain
	# respawn burst armed; the absolute level clock, the beat /
	# pulse clocks and any active rain burst persist).
	_d27_reset()
	# Door 28 D28: reset the Jetpack attempt state.
	_d28_reset()
	# Door 29 D29: reset the Sharp attempt state.
	_d29_reset()
	# Door 30 D30: reset the Escape attempt state.
	_d30_reset()
	# Door 31 D31: reset the Startup attempt state.
	_d31_reset()
	# Door 32 D32: reset the Keyrun saw attempt state.
	_d32_reset()


# ---- Door 10 moving door (30 Nov 2026, DESIGN-SPEC rev. 3.1 §6) ----

# The train pool is the kind-"train" platform nodes, sorted by live
# cx in the direction of travel (step_px < 0 runs right-to-left, so
# the pool front is the rightmost door; the nightmare step is +96,
# so the pool front is the leftmost door there). The pool index is
# positional, never a stored identity: node k displays the k-th
# live door position (742 - 96k in the normal direction), so a
# step just reassigns every node's rect.
func _collect_train_nodes() -> void:
	_train_nodes = []
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).kind == "train":
			_train_nodes.append(p)
	var spx := float(_dm.get("step_px", -96.0))
	_train_nodes.sort_custom(func(a: TTPlatform, b: TTPlatform) -> bool:
		var ax := a.live_rect().get_center().x
		var bx := b.live_rect().get_center().x
		return ax > bx if spx < 0.0 else ax < bx)


func _train_apply_pool() -> void:
	# count = live doors (1 at load: the pre-placed door). Node k
	# displays the k-th position; nodes with no live door are hidden
	# (no draw, no collision) until a step creates them.
	var spx := float(_dm.get("step_px", -96.0))
	var top := float(_dm.get("door_top_y", 434.0))
	var spawn_cx := float(_dm.get("spawn_cx", 742.0))
	for k in _train_nodes.size():
		var node := _train_nodes[k] as TTPlatform
		if k < train_count:
			var cx := spawn_cx + spx * float(k)
			# Fix round 1 (L-1): slot k=5 is 264 in the spec §6
			# slot list (measured f1400 light-comp: 132 in 360),
			# but the 96 px arithmetic gives 262. Correct it by
			# 2 px TOWARD the spawn (sign-aware, so the mirrored
			# nightmare pool -- spawn mirrored, step negated --
			# gets the mirrored 1016, not 1020). All other slots
			# are exact; the leftmost stays 166 (the spec list is
			# only accurate to ±2 px there, and the recheck
			# probe expects 166).
			if k == 5:
				cx += -2.0 * signf(spx)
			node.set_live_rect(Rect2(cx - 24.0, top + _train_sink_dy, 48.0, 48.0))
			node.set_train_hidden(false)
			node.set_train_fade(1.0)
		else:
			node.set_train_hidden(true)


func _find_visual_dock() -> TTPlatform:
	# L049: the dock is the kind-"visual" platform whose rest rect
	# sits directly under the door home (48x48 at y532) -- identified
	# by exact rect, D8-38/D9-43 precedent, no new level-data field.
	for p in platforms:
		if p is TTPlatform:
			var s := p as TTPlatform
			if s.kind == "visual" and s.rect.size == Vector2(48, 48) and s.rect.position.y == 532.0:
				return s
	return null


func _apply_dock() -> void:
	# The dock travels with the door (both axes: it sinks with the
	# door in SINK/RESURFACE) and keeps its top at door base + 2.
	if _dock_node != null:
		_dock_node.set_live_rect(Rect2(_door_cx - 24.0, 532.0 + _door_sink_dy, 48.0, 48.0))


func _find_retract_section() -> TTPlatform:
	# L050: the retract section is the solid platform whose rest
	# rect matches door_motion.retract.rect exactly.
	if not _dm.has("retract"):
		return null
	var rr: Array = (_dm["retract"] as Dictionary).get("rect", [])
	if rr.size() != 4:
		return null
	var target := Rect2(float(rr[0]), float(rr[1]), float(rr[2]), float(rr[3]))
	for p in platforms:
		if p is TTPlatform:
			var s := p as TTPlatform
			if s.kind == "solid" and s.rect == target:
				return s
	return null


func _find_walk_band() -> TTPlatform:
	# Fix round 1 (L-6): the draw:false walk band is the solid,
	# invisible (h16, y482) platform whose x-range contains the
	# retract section's x-range. Works mirrored in nightmare:
	# both the band and the retract rect are mirrored by
	# nightmare.gd before the level is built, so the containment
	# test needs no mirrored flag.
	if not _dm.has("retract"):
		return null
	var rr: Array = (_dm["retract"] as Dictionary).get("rect", [])
	if rr.size() != 4:
		return null
	var rx0 := float(rr[0])
	var rx1 := rx0 + float(rr[2])
	for p in platforms:
		if p is TTPlatform:
			var s := p as TTPlatform
			if s.kind == "solid" and not s.draw_enabled and s.rect.size.y == 16.0 \
					and s.rect.position.x <= rx0 and s.rect.position.x + s.rect.size.x >= rx1:
				return s
	return null


func _hero_on_train() -> TTPlatform:
	# Board detection via the player's previous-frame slide
	# collisions (the player.gd floor-body pattern): the collider
	# is a TTPlatform with kind "train" and the normal points up.
	if player == null:
		return null
	var n := player.get_slide_collision_count()
	for i in n:
		var c := player.get_slide_collision(i)
		if c.get_collider() is TTPlatform:
			var pl := c.get_collider() as TTPlatform
			if pl.kind == "train" and c.get_normal().y < -0.5:
				return pl
	return null


func _door_motion_reset() -> void:
	# _retry re-enters the initial state (same as set_door_motion,
	# but the level dict is not re-read -- the record is already
	# in _dm). The door node + train pool + dock/retract are all
	# restored; the platform loop in _retry already reset the
	# platform nodes themselves.
	if _dm_kind == "":
		return
	_door_cx = _door_home.x
	door_cx = _door_cx
	# Door 12 D12: the live door centre y returns to the home base.
	_d12_door_cy = _door_home.y
	door_cy = _d12_door_cy
	_d12_prev_hero_cx = -1.0
	_d17_prev_hero_cx = player.global_position.x if player != null else -1.0
	_door_sink_dy = 0.0
	_dm_t = 0.0
	_dm_state = ""
	_dm_state_t = 0.0
	_dm_trigger_t = -1.0
	_dm_attempt = 0
	_dm_dx_frame = 0.0
	door_win_allowed = true
	door_active = true
	_clear_l046_cluster()
	_train_boarded = false
	_train_next_step_at = -1.0
	_train_complete_at = -1.0
	_train_sink_dy = 0.0
	_train_exit_at = -1.0
	_train_exit_fade_t = 0.0
	_train_shape_reenable = null
	_l049_prev_feet_y = player.feet_pos().y if player != null else 0.0
	_l049_riding = false
	_l050_retracted = false
	_l050_retracting = false
	_l050_retract_t = 0.0
	_dm_step_idx = 0
	_dm_step_t = 0.0
	if door != null:
		door.set_live_centre(_door_home)
		door.set_sink(0.0)
		door.set_fade(1.0)
	if _dm_kind == "flee":
		_dm_state = "HOLD_HOME"
		door.set_active(true)
	elif _dm_kind == "train":
		door.set_active(false)
		door_active = false
		door_win_allowed = false
		_dm_state = "IDLE"
		train_count = 1
		_train_apply_pool()
	elif _dm_kind == "slide":
		_dm_state = "HOLD"
		door.set_active(true)
		_apply_dock()
	elif _dm_kind == "roam":
		_dm_state = "STEP"
		door.set_active(true)
	elif _dm_kind == "rise" or _dm_kind == "slide_crossing" or _dm_kind == "flee_slide":
		_dm_state = ""
		door.set_active(true)
	elif _dm_kind == "flee_teleport":
		# Door 17 D17-4: the sunk door returns to its home bump
		# (no win) on retry. Door 18 D18-1: the L089 dict form
		# returns to its visible home (win allowed) -- the sunk
		# reset is scoped to the L081 string form only.
		if _dm.get("trigger") is Dictionary:
			_dm_state = "REST"
			door.set_sunk(false)
			door.set_active(true)
			door.set_fade(1.0)
			door_win_allowed = true
		else:
			_dm_state = "REST_SUNK"
			door.set_sunk(true)
			door.set_active(false)
			door.set_fade(1.0)
			door_win_allowed = false
	elif _dm_kind == "travel_sine":
		# Door 17 D17-4: the door returns to its home rect.
		_dm_state = "REST"
		door.set_sunk(false)
		door.set_active(true)
	door_state = _dm_state


# The moving-door state machine. Runs once per physics frame (after
# the scale triggers, before the hazards) while the level is live;
# it freezes during the death-hold and respects the teleport
# early-return, like the warp/scale steps above it.
func _door_motion_step(delta: float) -> void:
	if _dm_kind == "" or door == null or player == null:
		return
	_dm_t += delta
	_dm_state_t += delta
	# A train door's shape disabled for one physics step (the D6
	# step-carry pattern) is re-enabled at the next step.
	if _train_shape_reenable != null:
		if _train_shape_reenable._shape != null:
			_train_shape_reenable._shape.disabled = false
		_train_shape_reenable = null
	match _dm_kind:
		"flee":
			_door_flee_step(delta)
		"train":
			_door_train_step(delta)
		"slide":
			_door_slide_step(delta)
		"roam":
			_door_roam_step(delta)
		"rise":
			_d12_rise_step(delta)
		"slide_crossing":
			_d12_slide_crossing_step(delta)
		"flee_slide":
			_d12_flee_slide_step(delta)
		"flee_teleport":
			_door_flee_teleport_step(delta)
		"travel_sine":
			_door_travel_sine_step(delta)
	# Push the live state to the door node (centre + sink + fade)
	# and to the public vars the autopilot / probes read. The
	# centre y is the rise kind's live height (home base for every
	# other kind). Door 17 D17-4: for flee_teleport _door_cx is the
	# door CENTRE x (bump centre while sunk, light centre while
	# raised) and _d12_door_cy is the BASE y; for travel_sine
	# _d12_door_cy is the bounce centre cy + 20 (base y).
	door.set_live_centre(Vector2(_door_cx, _d12_door_cy))
	door.set_sink(_door_sink_dy)
	door_cx = _door_cx
	door_cy = _d12_door_cy
	door_active = door.active
	door_state = _dm_state
	# L046 mobile cluster: PARKED once popped (fix round 1,
	# D10-L046-1 FIXED -- see the _l046_cluster_* comment above).
	# It never moves: a walking hero dies on it, a jumping hero
	# clears it (48 px wide vs the 97 px jump). S2-L1 (fix round
	# 1 cycle 2): it fades in over L046_CLUSTER_FADE_S and is
	# NON-LETHAL while fading -- lethality starts only once
	# fully faded in, so a walk-in during the fade survives.
	if _l046_cluster_active:
		if _l046_cluster_fade < 1.0:
			_l046_cluster_fade = minf(1.0, _l046_cluster_fade + delta / L046_CLUSTER_FADE_S)
			if _l046_cluster_node != null and is_instance_valid(_l046_cluster_node):
				_l046_cluster_node.modulate.a = _l046_cluster_fade
		if _l046_cluster_fade >= 1.0 and player.player_rect().intersects(_l046_cluster_rect):
			_die()
			return


# S2-L1 (fix round 1 cycle 2): pop the parked cluster. The
# rect/park position/trigger value are IDENTICAL in both call
# paths (hop2 slide and HOLD_FAR) -- only `door_cx_for_rect`
# differs: the slide TARGET during the hop2 slide (the door is
# still moving, but the video's cluster is already parked at
# its final x384-409 while the door slides), the live door cx
# in HOLD_FAR. Pop-once-per-load; cleared only on _retry.
# The visual is a TTHazard teeth node (same drawing as the
# fixed L046 teeth: 48x12 up-teeth, platform colour), created
# here and NOT added to `hazards` -- its kills() is never
# polled; lethality stays solely in _door_motion_step, gated
# on the fade completing. modulate.a IS the fade (0 -> 1).
func _pop_l046_cluster(door_cx_for_rect: float) -> void:
	var ccx := door_cx_for_rect - 46.0 * _l046_dir
	_l046_cluster_rect = Rect2(ccx - 24.0, 472.0, 48.0, 12.0)
	_l046_cluster_active = true
	_l046_cluster_fade = 0.0
	if _l046_cluster_node != null and is_instance_valid(_l046_cluster_node):
		_l046_cluster_node.queue_free()
	_l046_cluster_node = null
	# Colours from the fixed L046 teeth (the 48x12 spikes at
	# y472) so the mobile cluster draws identically; the search
	# is by size/y, so it holds in nightmare mode too (mirrored
	# x, same size/y). Fallback is platform brown.
	var trap_col := Color(0.63, 0.27, 0.15)
	var plat_col := Color(0.63, 0.27, 0.15)
	var teeth_plat := true
	for h in hazards:
		if h is TTHazard:
			var hn := h as TTHazard
			if hn.rect.size == Vector2(48.0, 12.0) and hn.rect.position.y == 472.0:
				trap_col = hn.trap_col
				plat_col = hn.plat_col
				teeth_plat = hn.teeth_platform
				break
	var node := TTHazard.new()
	node.name = "L046ClusterTeeth"
	node.setup({"type": "spikes", "dir": "up", "x": _l046_cluster_rect.position.x, "y": 472.0, "w": 48.0, "h": 12.0, "teeth_platform_colour": teeth_plat}, trap_col, player, TTuning.FLOOR_Y, plat_col)
	node.modulate.a = 0.0
	add_child(node)
	_l046_cluster_node = node


func _clear_l046_cluster() -> void:
	_l046_cluster_active = false
	_l046_cluster_fade = 0.0
	if _l046_cluster_node != null and is_instance_valid(_l046_cluster_node):
		_l046_cluster_node.queue_free()
	_l046_cluster_node = null


# ---- Door 12 moving door / stage constructs (01 Dec 2026, DESIGN-SPEC rev. 3 §6/§7) ----

# Crossing test shared by the three D12 door kinds: true on the
# frame the hero's centre x crosses trigger_cx moving in the
# approach direction (_d12_dir). The previous-frame x is updated
# on every call, so a hero placed past the line without crossing
# it does not fire it.
func _d12_crossed() -> bool:
	if player == null:
		return false
	var hx := player.feet_pos().x
	var trig := float(_dm.get("trigger_cx", 0.0))
	var prev := _d12_prev_hero_cx
	_d12_prev_hero_cx = hx
	if prev < 0.0 or hx == prev:
		return false
	if (prev - trig) * (hx - trig) > 0.0:
		return false
	return signf(hx - prev) == _d12_dir


# L056 rise: the door waits at home (base 484) until the crossing
# fires, then rises 144 px at 288 px/s (0.50 s) and stays up.
# The door is enterable throughout (the hero cannot reach the low
# door without crossing the trigger first: trigger 1000 < door
# home 1175).
func _d12_rise_step(delta: float) -> void:
	if _dm_state == "":
		if _d12_crossed():
			_dm_state = "RISING"
			_dm_state_t = 0.0
	elif _dm_state == "RISING":
		var rise_px := float(_dm.get("rise_px", 144.0))
		var speed := float(_dm.get("rise_speed_px_s", 288.0))
		_d12_door_cy = maxf(_door_home.y - rise_px, _d12_door_cy - speed * delta)
		if _d12_door_cy <= _door_home.y - rise_px + 0.01:
			_d12_door_cy = _door_home.y - rise_px
			_dm_state = "UP"


# L058 slide_crossing: the door waits at home (cx 1079) until the
# crossing fires (trigger 945), then slides 48 px right at 32
# px/s (~1.5 s). The same trigger regrows the C bar (D12-CBAR):
# the bar retracts while the hero flies left and returns when the
# door slides, so the return leg flies over a solid bar again.
func _d12_slide_crossing_step(delta: float) -> void:
	if _dm_state == "":
		if _d12_crossed():
			_dm_state = "SLIDING"
			_dm_state_t = 0.0
			if _d12_bar_hidden and _d12_bar != null:
				_d12_bar_hidden = false
				# Fix round 1 (F4): a regrow restores the full
				# rect too (a mid-shrink slide trigger leaves a
				# narrowed live rect behind otherwise).
				_d12_bar_shrink_t = -1.0
				_d12_bar.set_live_rect(_d12_bar_home)
				_d12_bar.set_train_hidden(false)
	elif _dm_state == "SLIDING":
		var dir_sign := 1.0 if str(_dm.get("direction", "right")) == "right" else -1.0
		var target := _door_home.x + float(_dm.get("slide_px", 0.0)) * dir_sign
		var speed := float(_dm.get("slide_speed_px_s", 32.0))
		var step := speed * delta
		if absf(target - _door_cx) <= step:
			_door_cx = target
			_dm_state = "SLID"
		else:
			_door_cx += signf(target - _door_cx) * step


# L059 flee_slide: the right door (cx 1223) waits at home until
# the crossing fires (trigger 952), then slides off the edge away
# from the hero at 360 px/s (win disabled), stays gone 0.33 s
# (inactive and invisible), then slides in from the opposite edge
# at 240 px/s to slide_in_cx 73 and settles there (win re-enabled).
# Fix round 2 (R2-F1): gone 0.43 -> 0.33 s — the 0.43 was measured
# fully-gone to first DETECTION, not a true dwell (the door restarts
# sliding in ~3 frames before first detection); the true dwell is
# ~0.34-0.37 s and 0.33 s lands the flee total ~0.81 s, inside the
# official 0.73-0.83 s range.
# The exit/entry edges follow _d12_dir (the approach direction):
# normal the door exits right and re-enters left; mirrored it
# exits left and re-enters right. Fix round 1 (F5): the OFF leg
# ends when the door's EDGE passes the screen edge -- right edge
# past x1280 (cx >= 1257, door half-width 23), mirrored left edge
# past x0 (cx <= 23) -- not when the centre clears it (was cx >=
# 1298, 0.217 s; the official clears in 2-3 frames, 0.07-0.10 s).
# A respawn teleports the door home in one frame (_door_motion_reset).
func _d12_flee_slide_step(delta: float) -> void:
	if _dm_state == "":
		if _d12_crossed():
			_dm_state = "OFF"
			_dm_state_t = 0.0
			door_win_allowed = false
	elif _dm_state == "OFF":
		var speed := float(_dm.get("slide_off_speed_px_s", 360.0))
		_door_cx += _d12_dir * speed * delta
		# Fix round 1 (F5): OFF ends at the visibility edge
		# (door half-width 23: right edge x1280 / left edge x0).
		var off := _door_cx >= 1257.0 if _d12_dir > 0.0 else _door_cx <= 23.0
		if off:
			_dm_state = "GONE"
			_dm_state_t = 0.0
			door.set_active(false)
	elif _dm_state == "GONE":
		if _dm_state_t >= float(_dm.get("gone_s", 0.33)):
			_dm_state = "IN"
			_dm_state_t = 0.0
			_door_cx = -18.0 if _d12_dir > 0.0 else 1280.0 + 18.0
			door.set_active(true)
	elif _dm_state == "IN":
		var speed := float(_dm.get("slide_in_speed_px_s", 240.0))
		var target := float(_dm.get("slide_in_cx", 73.0))
		if _d12_dir > 0.0:
			_door_cx = minf(_door_cx + speed * delta, target)
		else:
			_door_cx = maxf(_door_cx - speed * delta, target)
		if _door_cx == target:
			_dm_state = "SETTLED"
			door_win_allowed = true


# L058 corridor_close: after open_dwell_s the ceiling band slides
# down and the floor band slides up (close_speed_px_s is the GAP
# rate, split equally between the bands) until the tip-to-tip gap
# is closed_gap_px. The teeth hazards ride with their bands.
# Runs on the attempt clock (_d12_corr_t, reset on retry).
func _d12_corridor_step(delta: float) -> void:
	if _d12_corridor.is_empty() or _d12_corr_ceiling == null or _d12_corr_floor == null:
		return
	_d12_corr_t += delta
	if _d12_corr_state == 0:
		if _d12_corr_t >= float(_d12_corridor.get("open_dwell_s", 6.1)):
			_d12_corr_state = 1
		return
	if _d12_corr_state != 1:
		return
	var closed_gap := float(_d12_corridor.get("closed_gap_px", 140.0))
	var ceil_live := _d12_corr_ceiling.live_rect()
	var floor_live := _d12_corr_floor.live_rect()
	var gap := floor_live.position.y - ceil_live.end.y
	if gap <= closed_gap + 0.01:
		_d12_corr_state = 2
		return
	var step := float(_d12_corridor.get("close_speed_px_s", 35.0)) * 0.5 * delta
	var move := minf(step, maxf(0.0, (gap - closed_gap) * 0.5))
	if move <= 0.0:
		_d12_corr_state = 2
		return
	_d12_corr_ceiling.set_live_rect(Rect2(
		ceil_live.position + Vector2(0, move), ceil_live.size))
	_d12_corr_floor.set_live_rect(Rect2(
		floor_live.position - Vector2(0, move), floor_live.size))
	for teeth in [_d12_ceil_teeth, _d12_floor_teeth]:
		if teeth == null:
			continue
		var r: Rect2 = teeth.rect
		r.position.y += move if teeth == _d12_ceil_teeth else -move
		teeth.rect = r
		teeth.queue_redraw()
	if gap - 2.0 * move <= closed_gap + 0.01:
		_d12_corr_state = 2


# L057 attempt_timers: per-attempt clock (reset on retry). Fires
# each entry once at its at_s: mid_tab retract (hide the tab),
# pillar sink_then_vanish (sink 380 px/s for 0.6 s, then hide),
# bottom_square slide_off (slide off its side at 216 px/s).
# The ongoing sink/slide motions are advanced here too.
func _d12_timers_step(delta: float) -> void:
	if _d12_timers.is_empty():
		return
	_d12_timer_t += delta
	while _d12_timer_idx < _d12_timers.size():
		var t := _d12_timers[_d12_timer_idx] as Dictionary
		if _d12_timer_t < float(t.get("at_s", 0.0)):
			break
		_d12_timer_idx += 1
		var action := str(t.get("action", ""))
		var target := str(t.get("target", ""))
		if action == "retract" and target == "mid_tab" and _d12_mid_tab != null:
			# Fix round 1 (F2): draw the mid tab as its `half`
			# rect (official f1252) instead of hiding it.
			_d12_mid_tab.set_tab_half()
		elif action == "sink_then_vanish" and target == "pillar" and _d12_pillar != null:
			_d12_pillar_sink_t = 0.0
		elif action == "slide_off" and target == "bottom_square" and _d12_bottom_square != null:
			_d12_bottom_slide_t = 0.0
	if _d12_pillar_sink_t >= 0.0 and _d12_pillar != null:
		_d12_pillar_sink_t += delta
		_d12_pillar.position.y += 380.0 * delta
		_d12_pillar.queue_redraw()
		if _d12_pillar_sink_t >= 0.6:
			_d12_pillar.set_train_hidden(true)
			_d12_pillar_sink_t = -1.0
	if _d12_bottom_slide_t >= 0.0 and _d12_bottom_square != null:
		_d12_bottom_slide_t += delta
		# Slide off the square's own side (mirror-invariant: the
		# mirrored square sits on the left and slides left).
		var dir_sign := 1.0 if _d12_bottom_square.rect.position.x > 640.0 else -1.0
		_d12_bottom_square.position.x += dir_sign * 216.0 * delta
		_d12_bottom_square.queue_redraw()
		var off := _d12_bottom_square.position.x - 23.0 > 1280.0 \
			if dir_sign > 0.0 else _d12_bottom_square.position.x + 23.0 < 0.0
		if off:
			_d12_bottom_slide_t = -1.0


# L058 C bar (D12-CBAR, fix round 1 F4): the bar retracts by
# SYMMETRIC SHRINK over ~1.0 s when the hero flies left past cx
# 815 (mirrored: right past 465) -- the official starts at cx
# 808-824 in all 3 attempts (was: instant hide at cx < 700) and
# shrinks xmin +22 / xmax -22 over ~30 frames. The bar stays
# solid while shrinking and hides only at the end; it regrows on
# the door-slide trigger (handled in _d12_slide_crossing_step).
# Retracts once per attempt, only before the slide trigger.
func _d12_bar_step(delta: float) -> void:
	if _d12_bar == null or _d12_bar_hidden:
		return
	if _dm_kind != "slide_crossing" or _dm_state != "":
		return
	if player == null:
		return
	# Shrink in progress: advance it (called every physics frame;
	# _physics_process passes delta -- see the _d12_bar_step() call
	# site below).
	if _d12_bar_shrink_t >= 0.0:
		_d12_bar_shrink_t += delta
		var u := minf(1.0, _d12_bar_shrink_t / 1.0)
		var inset := 22.0 * u
		_d12_bar.set_live_rect(Rect2(
			_d12_bar_home.position + Vector2(inset, 0.0),
			Vector2(maxf(0.0, _d12_bar_home.size.x - 2.0 * inset), _d12_bar_home.size.y)))
		if u >= 1.0:
			_d12_bar_hidden = true
			_d12_bar_shrink_t = -1.0
			_d12_bar.set_train_hidden(true)
		return
	var trig := 815.0 if _d12_dir > 0.0 else 465.0
	var hx := player.feet_pos().x
	# Direction-aware past-line test: normal hx < 815 moving
	# left; mirrored hx > 465 moving right.
	if (hx - trig) * _d12_dir < 0.0 and signf(player.velocity.x) == -_d12_dir:
		_d12_bar_shrink_t = 0.0


# Door 12 D12: reset the corridor / timers / bar attempt state.
# Called from _retry (the platform loop already restored the
# nodes themselves: bands back to rest, bar visible, pillar
# visible at rest, square at rest). The corridor teeth rects are
# restored to their stamped home rects.
func _d12_reset() -> void:
	_d12_corr_t = 0.0
	_d12_corr_state = 0
	_d12_timer_t = 0.0
	_d12_timer_idx = 0
	_d12_pillar_sink_t = -1.0
	_d12_bottom_slide_t = -1.0
	_d12_bar_hidden = false
	_d12_bar_shrink_t = -1.0
	if _d12_ceil_teeth != null:
		_d12_ceil_teeth.rect = _d12_ceil_teeth_home
		_d12_ceil_teeth.queue_redraw()
	if _d12_floor_teeth != null:
		_d12_floor_teeth.rect = _d12_floor_teeth_home
		_d12_floor_teeth.queue_redraw()


# L046 flee: HOLD_HOME -> (proximity hop1) slide to 694 -> HOLD_694
# -> (proximity hop2) slide to the attempt's hop2 target ->
# HOLD_FAR -> teleport (blink home on cycles 1-2, dissolve to 310
# on cycle 3) -> HOLD_310 (winnable). The gap is measured from the
# hero's LEADING edge (facing the door) to the door LIGHT-box edge
# on the hero's side (light box 32 wide, so its edge is cx-16 on
# the approach side). The HOLD_FAR escape (gap <= 34) fires the
# teleport before the hero can enter the holding door -- the win
# needs gap < 2 and he moves 4 px/frame, so the escape always
# wins the race. HOLD_694 times out after hold_hop1_s (2.5 s) to
# the same teleport; HOLD_FAR times out after hold_far_s (1.0 s).
func _door_flee_step(_delta: float) -> void:
	var hero_cx := player.player_rect().get_center().x
	var lead := hero_cx + 7.5 * _l046_dir
	var light_edge := _door_cx - 16.0 * _l046_dir
	var gap := (light_edge - lead) * _l046_dir
	match _dm_state:
		"HOLD_HOME":
			if gap <= float(_dm.get("proximity_px_hop1", 60.0)):
				_start_flee_hop(0)
		"SLIDE":
			# S2-L1 (fix round 1 cycle 2): evaluate the cluster
			# pop gate during the hop2 slide too, so the cluster
			# is already present / fading in before HOLD_FAR
			# begins (the video's cluster fades in at f305-f309
			# while the door is still mid-slide, gap 58). The
			# rect is parked against the slide TARGET
			# (_dm_slide_to - 46*dir -- [768,816] for hop2 to
			# 838), the same gap <= 60 gate as HOLD_FAR. At the
			# slide start the gap is ~42 (the hop2 trigger), so
			# it fires on the first slide frame.
			if _dm_slide_hop == 1 and not _l046_cluster_active and gap <= 60.0:
				_pop_l046_cluster(_dm_slide_to)
			var arrived := _slide_door_toward(_dm_slide_to, _dm_slide_speed, _delta)
			if arrived:
				# Hop1 lands in HOLD_694, hop2 lands in HOLD_FAR.
				_dm_state = "HOLD_694" if _dm_slide_hop == 0 else "HOLD_FAR"
				_dm_state_t = 0.0
		"HOLD_694":
			if gap <= float(_dm.get("proximity_px_hop2", 42.0)):
				_start_flee_hop(1)
			elif _dm_state_t >= float(_dm.get("hold_hop1_s", 2.5)):
				_flee_teleport()
		"HOLD_FAR":
			# Mobile cluster pop (fix round 1, D10-L046-1 FIXED;
			# S2-L1 cycle 2: also evaluated during the hop2
			# slide, see SLIDE above): once, when the hero
			# closes to within 60 px of the holding door's light
			# edge (same measure as the hop triggers). The
			# video's cluster fades in at f305-f309 as the hero
			# approaches the door at 419, parked with its right
			# edge abutting the door's drawn left edge (centre =
			# door_cx - 46*dir). It never moves after.
			if not _l046_cluster_active and gap <= 60.0:
				_pop_l046_cluster(_door_cx)
			if gap <= 34.0 or _dm_state_t >= float(_dm.get("hold_far_s", 1.0)):
				_flee_teleport()
		"DISSOLVE":
			# 0.4 s, video shape (fix round 1, L-4): fade-out
			# 0.133 s (f497-500) at the far door, ABSENT 0.10 s
			# (f501-503), fade-in 0.167 s (f504-508) at 310.
			# The jump to 310 happens at the START of the absent
			# window (t=0.133), not at the fade midpoint. The win
			# is gated off for the whole dissolve.
			door_win_allowed = false
			var _to_cx := float((_dm.get("final_teleport", {}) as Dictionary).get("to_cx", 310.0))
			if _dm_state_t < 0.133:
				door.set_fade(1.0 - _dm_state_t / 0.133)
			elif _dm_state_t < 0.233:
				if _door_cx != _to_cx:
					_door_cx = _to_cx
					door.set_live_centre(Vector2(_door_cx, _door_home.y))
				door.set_active(false)
				door.set_fade(0.0)
			elif _dm_state_t < 0.4:
				door.set_active(true)
				door.set_fade((_dm_state_t - 0.233) / 0.167)
			if _dm_state_t >= 0.4:
				door.set_active(true)
				door.set_fade(1.0)
				door_win_allowed = true
				_dm_state = "HOLD_310"
				_dm_state_t = 0.0
		"HOLD_310":
			pass


func _start_flee_hop(idx: int) -> void:
	var attempts: Array = _dm.get("attempts", [])
	if _dm_attempt >= attempts.size():
		return
	var hops: Array = (attempts[_dm_attempt] as Dictionary).get("hops", [])
	if idx >= hops.size():
		return
	var hop: Dictionary = hops[idx]
	_dm_slide_to = float(hop.get("to_cx", 0.0))
	_dm_slide_speed = float(hop.get("speed", 288.0))
	_dm_slide_hop = idx
	_dm_state = "SLIDE"
	_dm_state_t = 0.0
	# (Fix round 1: hop1 no longer spawns the mobile cluster --
	# the cluster pops at HOLD_FAR on hero approach, see above.)


func _flee_teleport() -> void:
	# (Fix round 1: the teleport does NOT clear the mobile
	# cluster -- the video's cluster survives the blink into the
	# next cycle (attempt 2's cluster is the one attempt 3 jumps
	# over). It is cleared only on a fresh build / _retry.)
	if _dm_attempt < 2:
		# Cycles 1-2: instant blink home, next attempt.
		_dm_attempt += 1
		_door_cx = _door_home.x
		door.set_live_centre(_door_home)
		_dm_state = "HOLD_HOME"
		_dm_state_t = 0.0
	else:
		# Cycle 3: 12-frame dissolve to 310 (0.4 s at 60 fps).
		_dm_state = "DISSOLVE"
		_dm_state_t = 0.0


# Slides the door centre toward `to` at `speed` px/s this frame;
# returns true on arrival (snapped exactly to `to`).
func _slide_door_toward(to: float, speed: float, delta: float) -> bool:
	var step := speed * delta
	if absf(to - _door_cx) <= step:
		_door_cx = to
		return true
	_door_cx += signf(to - _door_cx) * step
	return false


# Door 17 D17-4: the flee_teleport door (L081). States:
# REST_SUNK (22x16 bump at home, no win) -> on hero-cx crossing
# trigger_cx: HIDDEN 0.6 s (no bump, no light) -> reappear sunk at
# reappear_bump_x, SLIDE_SUNK left 300 px/s to slide_target_bump_x
# -> HOLD_SUNK -> on hero-cx crossing flee2_trigger_cx: teleport
# far left (flee2_light_cx), rise instantly, SLIDE_RAISED right
# 150 px/s to flee2_target_light_cx -> HOLD_RAISED. _door_cx is the
# door CENTRE x throughout (bump left edge = centre - 11; light
# centre = centre); _d12_door_cy stays the home base y. Both
# triggers are crossing tests (_d17_crossed), not one-sided:
# nightmare spawns the hero on the far side of the mirrored
# triggers.
func _door_flee_teleport_step(delta: float) -> void:
	# Door 18 D18-1 (03 Dec 2026): the L089 form (dict trigger
	# {kind hero_descend, feet_y}): REST (visible at home, win
	# allowed) -> on the hero's feet crossing feet_y downward
	# while falling: HIDDEN hide_s -> teleport to second_rect,
	# HOLD. The pedestal under the rest door starts retracting
	# delay_s after the trigger at rate_px_s, toward the playfield
	# centre (the right edge retreats when the pedestal sits left
	# of centre, the left edge advances when it sits right --
	# mirror-safe by construction: the mirrored rest door sits on
	# the mirrored P1, whose centre is right of 640).
	if _dm.get("trigger") is Dictionary:
		match _dm_state:
			"REST":
				if _d18_descend_crossed():
					_dm_state = "HIDDEN"
					_dm_state_t = 0.0
					_dm_trigger_t = _dm_t
					door.set_fade(0.0)
					door_win_allowed = false
			"HIDDEN":
				if _dm_state_t >= float(_dm.get("hide_s", 0.23)):
					var sr: Array = _dm.get("second_rect", [1102, 488, 34, 40])
					_door_cx = float(sr[0]) + float(sr[2]) * 0.5
					_d12_door_cy = float(sr[1]) + float(sr[3])
					door.set_live_centre(Vector2(_door_cx, _d12_door_cy))
					door.set_fade(1.0)
					door_win_allowed = true
					_dm_state = "HOLD"
					_dm_state_t = 0.0
			"HOLD":
				pass
		if _d18_pedestal != null and not _d18_retract_fired and _dm_trigger_t >= 0.0:
			var ret: Dictionary = _dm.get("retract", {})
			if _dm_t >= _dm_trigger_t + float(ret.get("delay_s", 0.6)):
				var dir := "left" if _d18_pedestal.rect.get_center().x < 640.0 else "right"
				_d18_pedestal.start_pedestal_retract(dir, float(ret.get("rate_px_s", 140.0)))
				_d18_retract_fired = true
		return
	match _dm_state:
		"REST_SUNK":
			if _d17_crossed(float(_dm.get("trigger_cx", 232.0))):
				_dm_state = "HIDDEN"
				_dm_state_t = 0.0
				door.set_fade(0.0)
				door_win_allowed = false
		"HIDDEN":
			if _dm_state_t >= float(_dm.get("hidden_s", 0.6)):
				_door_cx = float(_dm.get("reappear_bump_x", 1220.0)) + 11.0
				door.set_live_centre(Vector2(_door_cx, _door_home.y))
				door.set_fade(1.0)
				_dm_state = "SLIDE_SUNK"
				_dm_state_t = 0.0
		"SLIDE_SUNK":
			var target := float(_dm.get("slide_target_bump_x", 1060.0)) + 11.0
			if _slide_door_toward(target, float(_dm.get("slide_speed", 300.0)), delta):
				_dm_state = "HOLD_SUNK"
				_dm_state_t = 0.0
		"HOLD_SUNK":
			if _d17_crossed(float(_dm.get("flee2_trigger_cx", 1040.0))):
				_door_cx = float(_dm.get("flee2_light_cx", 62.0))
				door.set_live_centre(Vector2(_door_cx, _door_home.y))
				door.set_sunk(false)
				door.set_active(true)
				door.set_fade(1.0)
				door_win_allowed = true
				_dm_state = "SLIDE_RAISED"
				_dm_state_t = 0.0
		"SLIDE_RAISED":
			var target2 := float(_dm.get("flee2_target_light_cx", 350.0))
			if _slide_door_toward(target2, float(_dm.get("flee2_speed", 150.0)), delta):
				_dm_state = "HOLD_RAISED"
				_dm_state_t = 0.0
		"HOLD_RAISED":
			pass


# Door 17 D17-4: the travel_sine door (L084). States: REST (static
# at home) -> on hero-cx crossing trigger_cx: teleport to
# teleport_rect, RISE 1.14 s to rise_target_rect (cx linear; cy a
# quadratic ease-out to the top, rev. 3.5 F-C5a) -> DRIFT toward the
# clamp centre at drift_speed (150 px/s left in normal play -- the
# clamp sits left of the rise target; right in nightmare -- the
# mirrored clamp sits right of the mirrored rise target, D17-NM
# move_toward) with y following the ASYMMETRIC GRAVITY BOUNCE
# (rev. 3.5 F-C5b -- NOT a sine: the best free sine fits the
# official drift at RMS 19.0 px, the old runtime sine at RMS 39.7).
# The vertical law is trigger-relative: u = _d17_level_t -
# _dm_trigger_t, first apex (top, cy drift_apex_cy) at u =
# rise_top_s (0.94 s), then fall at drift_fall_g to drift_trough_cy
# and rise at drift_rise_g back to the apex (bounce period 1.977 s).
# _door_cx is the rect CENTRE x; _d12_door_cy is the rect centre cy
# + 20 (base y), so the bounce helper below returns LIGHT-centre cy
# and callers add 20.0. The trigger is a crossing test
# (_d17_crossed).
func _d17_door_bounce_cy(u: float) -> float:
	# Light-centre cy of the travel_sine door at trigger-relative
	# time u >= rise_top_s: apex-anchored asymmetric gravity bounce.
	# Fall from the apex (drift_apex_cy) at drift_fall_g for
	# t_fall = sqrt(2*span/g_fall) to the trough (drift_trough_cy),
	# then rise at drift_rise_g for t_rise = sqrt(2*span/g_rise)
	# back to the apex. Joins are exact by construction (the fall
	# reaches the trough with v = g_fall*t_fall; the rise leaves it
	# with v0 = g_rise*t_rise and arrives at the apex with v = 0).
	# Shipped values (DESIGN-SPEC rev. 3.5 §3 D): apex 283, trough
	# 503, fall g 516 (t 0.923 s), rise g 396 (t 1.054 s), period
	# 1.977 s. A single-g 510 model is explicitly NOT this law
	# (it misfits the official by RMS 18.6 / max 70 px).
	var apex_cy := float(_dm.get("drift_apex_cy", 283.0))
	var trough_cy := float(_dm.get("drift_trough_cy", 503.0))
	var g_fall := float(_dm.get("drift_fall_g", 516.0))
	var g_rise := float(_dm.get("drift_rise_g", 396.0))
	var top_s := float(_dm.get("rise_top_s", 0.94))
	var span := trough_cy - apex_cy
	var t_fall := sqrt(2.0 * span / g_fall) if g_fall > 0.0 and span > 0.0 else 0.0
	var t_rise := sqrt(2.0 * span / g_rise) if g_rise > 0.0 and span > 0.0 else 0.0
	var per := t_fall + t_rise
	var p := fposmod(u - top_s, per) if per > 0.0 else 0.0
	if p < t_fall:
		return apex_cy + 0.5 * g_fall * p * p
	var q := p - t_fall
	return trough_cy - g_rise * t_rise * q + 0.5 * g_rise * q * q


func _door_travel_sine_step(delta: float) -> void:
	match _dm_state:
		"REST":
			if _d17_crossed(float(_dm.get("trigger_cx", 456.0))):
				var tr: Array = _dm.get("teleport_rect", [1003, 435, 32, 40])
				_door_cx = float(tr[0]) + 16.0
				_d12_door_cy = float(tr[1]) + 40.0
				_dm_trigger_t = _d17_level_t
				_dm_state = "RISE"
				_dm_state_t = 0.0
		"RISE":
			var rr: Array = _dm.get("rise_target_rect", [1175, 279, 32, 40])
			var tr2: Array = _dm.get("teleport_rect", [1003, 435, 32, 40])
			var dur := float(_dm.get("rise_s", 1.14))
			var f := clampf(_dm_state_t / dur, 0.0, 1.0) if dur > 0.0 else 1.0
			_door_cx = lerpf(float(tr2[0]) + 16.0, float(rr[0]) + 16.0, f)
			# cy: quadratic ease-out from the teleport centre cy to
			# the top over rise_top_s (rev. 3.5, F-C5a:
			# 283+172*(1-u/0.94)^2, RMS 4.0 px vs diagonal RMS 53.2),
			# then the drift bounce fall once past the top. cx keeps
			# its linear run to the max-x point over rise_s (1.14 s).
			var u := _d17_level_t - _dm_trigger_t if _dm_trigger_t >= 0.0 else _dm_state_t
			var top_s := float(_dm.get("rise_top_s", 0.94))
			var apex_cy := float(_dm.get("drift_apex_cy", 283.0))
			var tele_cy := float(tr2[1]) + 20.0
			var cy: float
			if u <= top_s and top_s > 0.0:
				var w := 1.0 - u / top_s
				cy = apex_cy + (tele_cy - apex_cy) * w * w
			else:
				cy = _d17_door_bounce_cy(u)
			_d12_door_cy = cy + 20.0
			if f >= 1.0:
				_dm_state = "DRIFT"
				_dm_state_t = 0.0
		"DRIFT":
			# D17-NM (03 Dec 2026): drift TOWARD the clamp centre
			# (move_toward) instead of decrementing with a floor
			# clamp -- in normal play the clamp sits left of the
			# rise target, so this drifts left exactly as before
			# (decrement + floor, bit-identical result); in
			# nightmare the mirrored clamp sits right of the
			# mirrored rise target, so it drifts right and stops
			# at the mirrored clamp. The flee slides already use
			# the same direction-agnostic helper
			# (_slide_door_toward).
			var clamp_cx := float(_dm.get("clamp_x", 98.0)) + 16.0
			_door_cx = move_toward(_door_cx, clamp_cx, float(_dm.get("drift_speed", 150.0)) * delta)
			var u2 := _d17_level_t - _dm_trigger_t if _dm_trigger_t >= 0.0 else _dm_state_t
			_d12_door_cy = _d17_door_bounce_cy(u2) + 20.0


# L047 train: IDLE (one pre-placed door at 742) -> board (hero
# stands on a train door top) -> steps every step_period_s while
# count < max_doors (each step shifts all doors by step_px and a
# new door appears at spawn_cx) -> COMPLETE (7 doors) -> sink at
# sink_px_s -> fade from sink_fade_start_s, gone at sink_out_s ->
# the exit door materializes exit_materialize_delay_s after
# complete (fade 0->1 over 16 frames) and only then is the win
# allowed. The hero is carried by the exact step delta (D6
# pattern: the stepped door's shape is disabled for one physics
# step so the engine does not carry him twice); the slow sink is
# carried by the engine. Steps continue on the clock once started
# until count == max, even if the hero dismounts early (the
# alternate route is waiting on the safe floor for the exit).
func _door_train_step(delta: float) -> void:
	match _dm_state:
		"IDLE":
			if _hero_on_train() != null:
				_train_boarded = true
				_train_next_step_at = _dm_t + float(_dm.get("step_period_s", 1.0))
				_dm_state = "RIDING"
				_dm_state_t = 0.0
		"RIDING":
			if _dm_t >= _train_next_step_at and train_count < int(_dm.get("max_doors", 7)):
				_train_step()
				if train_count >= int(_dm.get("max_doors", 7)):
					_train_complete_at = _dm_t
					_train_exit_at = _dm_t + float(_dm.get("exit_materialize_delay_s", 1.0))
					_dm_state = "SINK"
					_dm_state_t = 0.0
				else:
					_train_next_step_at = _dm_t + float(_dm.get("step_period_s", 1.0))
		"SINK":
			var sink_rate := float(_dm.get("sink_px_s", 4.0))
			_train_sink_dy += sink_rate * delta
			_train_apply_pool()
			var gone_at := _train_complete_at + float(_dm.get("sink_out_s", 6.7))
			var fade_at := _train_complete_at + float(_dm.get("sink_fade_start_s", 5.2))
			if _dm_t >= fade_at and _dm_t < gone_at:
				var f := 1.0 - (_dm_t - fade_at) / (gone_at - fade_at)
				for k in _train_nodes.size():
					(_train_nodes[k] as TTPlatform).set_train_fade(f)
			# The exit door materializes exit_materialize_delay_s
			# after complete (fade 0->1 over 16 frames / 0.53 s);
			# the win stays gated until the fade completes. The
			# exit fade runs INDEPENDENTLY of the sink (the doors
			# keep sinking at sink_px_s until gone_at) -- it is a
			# flag + timer, not a state. D10-L047-2 (30 Nov 2026):
			# the old EXIT_FADE state left SINK at complete+1.0 s
			# and froze the sink at ~4 px (the doors sat at 438
			# instead of sinking to ~461 by gone_at).
			if _dm_t >= _train_exit_at and not door_active:
				door.set_active(true)
				door_active = true
				door.set_fade(0.0)
				_train_exit_fade_t = 0.0
			if door_active and not door_win_allowed:
				_train_exit_fade_t += delta
				var ef := clampf(_train_exit_fade_t / 0.53, 0.0, 1.0)
				door.set_fade(ef)
				if ef >= 1.0:
					door_win_allowed = true
			if _dm_t >= gone_at:
				for k in _train_nodes.size():
					(_train_nodes[k] as TTPlatform).set_train_hidden(true)
				train_sink_top = float(_dm.get("door_top_y", 434.0)) + _train_sink_dy
				_dm_state = "DONE"
				_dm_state_t = 0.0
		"DONE":
			pass
	# The train's top (for the autopilot / probes) is the live top
	# of the first pooled door.
	if _train_nodes.size() > 0:
		train_sink_top = (_train_nodes[0] as TTPlatform).live_rect().position.y


func _train_step() -> void:
	var spx := float(_dm.get("step_px", -96.0))
	# Carry the hero by the exact step delta if he is standing on
	# a train door (D6 pattern): move him, then disable that
	# door's shape for one physics step so the engine does not
	# carry him a second time.
	var ridden := _hero_on_train()
	if ridden != null and player != null:
		player.global_position.x += spx
		if ridden._shape != null:
			ridden._shape.disabled = true
			_train_shape_reenable = ridden
	train_count += 1
	_train_apply_pool()


# Slide: two machines share the kind and dispatch on `end`.
# L048 (end "stop"): HOLD (hold_s) -> SLIDE (waypoint cx at its
# speed) -> STOP. The clock starts at level load; the hero's route
# is the snake maze and the door is caught at the far end.
# L049 (end "sink_then_resurface"): HOLD (hold_s 2.6) -> SLIDE
# (waypoint 1222 @ 150) -> SINK (0.167 s, dy 0->90) -> RESURFACE
# (0.167 s, dy 90->0, symmetric model value, unmeasured) ->
# HOLD_FAR (hold_far_s 2.1) -> teleport home -> HOLD -> ... The win
# is allowed ONLY in HOLD_FAR (win_only_far). The door-top spring
# fires only in SLIDE: a crossing test (prev feet < 462, new feet
# >= 462 while falling, feet <= 484, |hero_cx - door_cx| <= 31.5)
# because the hero falls up to 10 px/frame and could skip a 6 px
# containment zone; the launch conserves energy from the door top
# (data 1126 px/s, +g*dt/2 D07 contact-launch pre-compensation:
# at trigger feet 462-468 this gives apex feet ~280, the measured
# 280-282). Once bounced, the runtime carries the hero by the
# door's per-frame dx (bounce-ride) -- the carry engages only
# after the first spring fire, so the drop-in fall is steered by
# input alone.
func _door_slide_step(delta: float) -> void:
	if str(_dm.get("end", "stop")) == "sink_then_resurface":
		_door_slide_step_l049(delta)
		return
	match _dm_state:
		"HOLD":
			if _dm_state_t >= float(_dm.get("hold_s", 0.97)):
				_dm_state = "SLIDE"
				_dm_state_t = 0.0
		"SLIDE":
			var wps: Array = _dm.get("waypoints", [])
			if wps.is_empty():
				_dm_state = "STOP"
				return
			var wp: Dictionary = wps[0]
			if _slide_door_toward(float(wp.get("cx", 898.0)), float(wp.get("speed", 22.6)), delta):
				_dm_state = "STOP"
				_dm_state_t = 0.0
		"STOP":
			pass


func _door_slide_step_l049(delta: float) -> void:
	# The spring crossing test reads the feet at the START of this
	# frame's runtime step (post-last-frame) vs the previous
	# step's reading; the stored prev is refreshed at the end of
	# every step so a crossing during HOLD cannot fire later.
	var feet_now := player.feet_pos().y
	var hero_cx := player.player_rect().get_center().x
	match _dm_state:
		"HOLD":
			door_win_allowed = false
			if _dm_state_t >= float(_dm.get("hold_s", 2.6)):
				_dm_state = "SLIDE"
				_dm_state_t = 0.0
		"SLIDE":
			door_win_allowed = false
			var before := _door_cx
			var wps: Array = _dm.get("waypoints", [])
			var arrived := false
			if not wps.is_empty():
				var wp: Dictionary = wps[0]
				arrived = _slide_door_toward(float(wp.get("cx", 1222.0)), float(wp.get("speed", 150.0)), delta)
			_dm_dx_frame = _door_cx - before
			_apply_dock()
			# Bounce-ride carry (only once the hero has bounced):
			# the door's per-frame dx, applied before the player's
			# physics so he stays above the sliding door.
			if _l049_riding and player != null:
				player.global_position.x += _dm_dx_frame
			# Door-top spring (SLIDE only): the hero falls onto the
			# door top; the crossing test fires at feet 462.
			var trig: Array = (_dm.get("spring_trigger_feet_y", [462.0, 468.0]) as Array)
			var y0 := float(trig[0])
			if player.velocity.y > 0.0 and _l049_prev_feet_y < y0 and feet_now >= y0 \
					and feet_now <= 484.0 and absf(hero_cx - _door_cx) <= 31.5:
				var v_top := float(_dm.get("door_top_spring_px_s", 1126.0))
				var v := sqrt(maxf(v_top * v_top - 2.0 * 3110.0 * (484.0 - feet_now), 0.0)) \
					+ 3110.0 * delta * 0.5
				player.velocity.y = -v
				_l049_riding = true
			if arrived:
				# Fix round 1 (M-3): the slide ENDS at the sink
				# point (waypoint 1030, the midpoint of the two
				# measured sink cx 1020/1040 -- cycle 2 f2689 at
				# 520.0, cycle 3 f3086 at ~510, in 360-space).
				# The door sinks HERE and resurfaces at 1222
				# (resurface_cx); it never slides to 1222.
				_l049_sink_cx = _door_cx
				_dm_state = "SINK"
				_dm_state_t = 0.0
		"SINK":
			door_win_allowed = false
			_door_sink_dy = minf(_door_sink_dy + 540.0 * delta, 90.0)
			_apply_dock()
			if _door_sink_dy >= 90.0:
				_dm_state = "RESURFACE"
				_dm_state_t = 0.0
		"RESURFACE":
			# Fix round 1 (M-3 + L-3): the door resurfaces at
			# resurface_cx (1222) while rising -- in the video
			# it is already at cx611 when fully lit at f2695
			# (cycle 2) / f3092 (cycle 3), i.e. it slides from
			# the sink point (~1030) to 1222 DURING the 2-3
			# frame resurface (0.08 s, video f2693->f2696).
			# Rise rate 90/0.08 = 1125 px/s (was 540, 0.17 s).
			# The riding hero is carried by the frame dx --
			# including mid-bounce (no _l049_riding gate):
			# the bounce apex is feet 280, the hero is
			# airborne most of the slide, and without the
			# carry he would land at 1030, where there is
			# nothing, and die in the shaft.
			door_win_allowed = false
			var _before_cx := _door_cx
			_door_sink_dy = maxf(_door_sink_dy - 1125.0 * delta, 0.0)
			var _frac := 1.0 - _door_sink_dy / 90.0
			_door_cx = _l049_sink_cx + (float(_dm.get("resurface_cx", 1222.0)) - _l049_sink_cx) * _frac
			door.set_live_centre(Vector2(_door_cx, _door_home.y))
			_dm_dx_frame = _door_cx - _before_cx
			_apply_dock()
			if player != null:
				player.global_position.x += _dm_dx_frame
			if _door_sink_dy <= 0.0:
				_dm_state = "HOLD_FAR"
				_dm_state_t = 0.0
		"HOLD_FAR":
			door_win_allowed = true
			if _dm_state_t >= float(_dm.get("hold_far_s", 2.1)):
				# Teleport home, next cycle (the dock follows).
				_door_cx = _door_home.x
				_door_sink_dy = 0.0
				_l049_riding = false
				_apply_dock()
				_dm_state = "HOLD"
				_dm_state_t = 0.0
	_l049_prev_feet_y = feet_now


# L050 roam: the door runs the `steps` timeline (hold / slide /
# sink / snap). A slide with sink_at_cx aborts when the door
# crosses that cx (the door sinks instead of arriving -- both
# "vanishes" in the video are sinks beginning mid-slide, there is
# no hold at 568/565). A sink step plunges the door at terminal
# fall (~600 px/s); once its top is 120 px below the floor line
# it is gone (inactive) and it reappears at reappear_cx when
# absent_s elapses (instant pop -- model choice, unmeasured).
# A snap moves the door in one frame (258 -> 216). The win route
# is waiting at spawn: the door comes to 216 and the overlap wins.
# The retract section shrinks left-to-right (from:"left") over
# duration_s once the door cx crosses trigger_door_cx moving left
# (the slide to 454 ends exactly at 454, so the retract starts at
# that slide's arrival); the walk band above it stays -- the hero
# never walks there and the visible retract is what the video
# shows. The leftward-journey trigger is a clock (~6.6 s) per the
# spec's hypothesis; the timeline itself is the clock.
func _door_roam_step(delta: float) -> void:
	_dm_step_t += delta
	var steps: Array = _dm.get("steps", [])
	if _dm_step_idx < steps.size():
		var st: Dictionary = steps[_dm_step_idx]
		match str(st.get("op", "")):
			"hold":
				if _dm_step_t >= float(st.get("s", 0.0)):
					_dm_step_idx += 1
					_dm_step_t = 0.0
			"slide":
				var before := _door_cx
				var to := float(st.get("to_cx", _door_cx))
				var arrived := _slide_door_toward(to, float(st.get("speed", 210.0)), delta)
				_check_retract(before, _door_cx)
				if st.has("sink_at_cx"):
					var sc := float(st.get("sink_at_cx", 0.0))
					if before != _door_cx and (before - sc) * (_door_cx - sc) <= 0.0:
						_door_cx = sc
						_dm_step_idx += 1
						_dm_step_t = 0.0
						return
				if arrived:
					_dm_step_idx += 1
					_dm_step_t = 0.0
			"sink":
				# Fix round 1 (M-4): the plunge is counted BEFORE
				# absent_s, and it plunges to the frame bottom.
				# The old code counted absent_s from the step
				# start (dropping the plunge duration, making the
				# timeline ~1.1 s fast) and capped the plunge at
				# dy 120 (the door vanished mid-plunge). Video:
				# plunge 0.53/0.57 s (f3533-f3549 / f3453-f3470),
				# door plunges to the frame bottom, snap at
				# 11.83 s. Plunge 120->320 px at 600 px/s =
				# 0.533 s; the door top reaches y754 in 720-space
				# (frame bottom). absent_s now starts when the
				# door goes inactive: _dm_step_t is reset at the
				# gone-frame, so the total step time is
				# 0.533 + absent_s. New timeline (from the live
				# steps): sink1 starts 0.77, plunge 0.533, absent
				# 1.63 -> reappear ~2.93 s (was ~2.44); sink2
				# reappear ~5.14; snap ~11.70 s (video 11.83,
				# within ±0.5); retract ~10.51 s (video 10.63,
				# within ±0.5).
				if door_active:
					_door_sink_dy = minf(_door_sink_dy + 600.0 * delta, 320.0)
					if _door_sink_dy >= 320.0:
						door.set_active(false)
						door_active = false
						_dm_step_t = 0.0
				if _dm_step_t >= float(st.get("absent_s", 0.0)):
					_door_cx = float(st.get("reappear_cx", _door_home.x))
					_door_sink_dy = 0.0
					door.set_active(true)
					door_active = true
					door.set_fade(1.0)
					_dm_step_idx += 1
					_dm_step_t = 0.0
			"snap":
				_door_cx = float(st.get("to_cx", _door_cx))
				_dm_step_idx += 1
				_dm_step_t = 0.0
	# Retract animation (runs independently once triggered).
	# Fix round 1 (L-5): honours the `from` field. "left"
	# (normal): the gap opens at the section's LEFT edge and
	# sweeps right (x increases, w decreases -- the Skeptic's
	# probe requires x 432->576). "right" (nightmare): the gap
	# opens at the section's RIGHT edge and sweeps left (x stays,
	# w decreases -- the mirrored section's right edge is where
	# the NM hero approaches from).
	if _l050_retracting and _l050_retract_node != null:
		_l050_retract_t += delta
		var rt: Dictionary = _dm.get("retract", {})
		var dur := float(rt.get("duration_s", 0.27))
		var u := clampf(_l050_retract_t / dur, 0.0, 1.0)
		var rr: Array = rt.get("rect", [])
		if rr.size() == 4:
			var w := maxf(float(rr[2]) * (1.0 - u), 0.01)
			if str(rt.get("from", "left")) == "right":
				_l050_retract_node.set_live_rect(Rect2(float(rr[0]), float(rr[1]), w, float(rr[3])))
			else:
				_l050_retract_node.set_live_rect(Rect2(float(rr[0]) + float(rr[2]) * u, float(rr[1]), w, float(rr[3])))
		if u >= 1.0:
			_l050_retracting = false
			_l050_retracted = true


func _check_retract(before_cx: float, after_cx: float) -> void:
	# Fix round 1 (L-5): fires once, when the door cx crosses
	# trigger_door_cx in EITHER direction. The old test only
	# fired on a LEFTWARD crossing (before > trig >= after), so
	# in nightmare -- where the door moves RIGHT through the
	# mirrored trigger 826 -- it never fired.
	if _l050_retracted or _l050_retracting or _l050_retract_node == null:
		return
	if not _dm.has("retract"):
		return
	var trig := float((_dm["retract"] as Dictionary).get("trigger_door_cx", 454.0))
	if before_cx != after_cx and (before_cx - trig) * (after_cx - trig) <= 0.0:
		_l050_retracting = true
		_l050_retract_t = 0.0
		# Fix round 1 (L-6): the section's collision is disabled
		# at the retract start. The section is an AnimatableBody2D
		# with sync_to_physics, so a sliding section FERRIES a
		# hero standing on it (he rides right onto the adjacent
		# block instead of falling -- the first float-test run
		# showed him carried 500->572). Disabling the shape drops
		# him into the hole at once; the visual still slides away
		# over 0.27 s (the Skeptic's probe checks the visual).
		# reset_state() re-enables it on retry.
		_l050_retract_node.set_collision_disabled(true)
		# Fix round 1 (L-6): the walk band retracts with the
		# section. The band is one rect and the section sits in
		# its middle, so the kept segment is the SPAWN side:
		# normal (from "left") keeps [band.x, section.x];
		# nightmare (from "right") keeps [section right edge,
		# band right edge]. The dropped far segment needs no
		# band: solid blocks with tops at y484 sit underneath
		# it (the hero walks there 2 px lower). A hero standing
		# on the section now FALLS instead of floating (the
		# Skeptic's float test: feet 482 for 13 s).
		if _l050_walk_band_node != null:
			var br := _l050_walk_band_node.rect
			var rr2: Array = (_dm["retract"] as Dictionary).get("rect", [])
			if rr2.size() == 4:
				if str((_dm["retract"] as Dictionary).get("from", "left")) == "right":
					_l050_walk_band_node.set_live_rect(Rect2(float(rr2[0]) + float(rr2[2]), br.position.y, (br.position.x + br.size.x) - (float(rr2[0]) + float(rr2[2])), br.size.y))
				else:
					_l050_walk_band_node.set_live_rect(Rect2(br.position.x, br.position.y, float(rr2[0]) - br.position.x, br.size.y))

# Door 21 D21 (06 Dec 2026): Soko per-frame step. Called from
# _physics_process after the D18 block (live play only -- after
# the dead/completed early-returns). Sub-steps that can kill
# return early via the `dead` guard in _physics_process.
func _d21_step(delta: float) -> void:
	if _d21_level_id == "":
		return
	_d21_saw_step(delta)
	if dead:
		return
	_d21_slide_step(delta)
	_d21_gate_step()
	_d21_panel_step()
	_d21_climb_step()
	_d21_kill_step()
	if dead:
		return
	_d21_lift_step()
	_d21_entry_step(delta)


# Door 21 D21 (06 Dec 2026): ceiling saw (L101). Hidden at load;
# appears on hero-x >= 588 (normal) / <= 692 (NM), extends
# (top 104->0, bottom 118->60) over 1.0 s, holds 0.4 s, slides
# toward the near wall at 600 px/s, merges with the wall. Lethal
# while visible: rect overlap with the hero kills (while dropping
# it overlaps a standing hero's head; while sliding it clears a
# running hero's head by 43 px and threatens only a jumper).
func _d21_saw_step(delta: float) -> void:
	if _d21_saw == null or not is_instance_valid(_d21_saw):
		return
	var hero_cx := player.global_position.x
	match _d21_saw_state:
		0:  # hidden, waiting for the hero-x trigger
			var trig := hero_cx >= 588.0 if not _d21_is_nm else hero_cx <= 692.0
			if trig:
				_d21_saw_state = 1
				_d21_saw_t = 0.0
				_d21_saw.visible = true
				_d21_saw.set_collision_disabled(false)
				_d21_saw.set_live_rect(Rect2(_d21_saw_x, 104.0, 218.0, 14.0))
		1:  # extending over 1.0 s
			_d21_saw_t += delta
			var f := clampf(_d21_saw_t / 1.0, 0.0, 1.0)
			_d21_saw.set_live_rect(Rect2(_d21_saw_x, 104.0 * (1.0 - f), 218.0, 14.0 + 46.0 * f))
			if _d21_saw_t >= 1.0:
				_d21_saw_state = 2
				_d21_saw_t = 0.0
		2:  # holding 0.4 s at rest
			_d21_saw_t += delta
			if _d21_saw_t >= 0.4:
				_d21_saw_state = 3
				_d21_saw_t = 0.0
		3:  # sliding toward the near wall at 600 px/s (924 in NM;
			# fix round 1, Skeptic F4 -- the rev. 5.1 runtime ran
			# 600 in both modes)
			var r := _d21_saw.live_rect()
			var _slide_speed := 924.0 if _d21_is_nm else 600.0
			r.position.x += _d21_saw_slide_dir * _slide_speed * delta
			_d21_saw.set_live_rect(r)
			if (_d21_saw_slide_dir < 0.0 and r.position.x <= 0.0) or (_d21_saw_slide_dir > 0.0 and r.end.x >= 1280.0):
				_d21_saw_state = 4
				_d21_saw.visible = false
				_d21_saw.set_collision_disabled(true)
		4:  # done (merged with the wall)
			return
	# Lethal while visible (states 1-3).
	if _d21_saw_state >= 1 and _d21_saw_state <= 3:
		if player.player_rect().intersects(_d21_saw.live_rect()):
			_die()


# Door 21 D21 (06 Dec 2026): sliding door (L104). Stationary for
# start_delay_s from load, then slides at slide_speed_px_s in
# slide_dir, clamping at the teeth (centre 1030 normal / 250 NM).
# The clock + position persist across deaths (reset_on_death false).
func _d21_slide_step(delta: float) -> void:
	if not _d21_slide:
		return
	_d21_slide_elapsed += delta
	if _d21_slide_elapsed < _d21_slide_delay:
		return
	_d21_slide_cx += _d21_slide_dir * _d21_slide_speed * delta
	if _d21_slide_dir > 0.0:
		_d21_slide_cx = minf(_d21_slide_cx, _d21_slide_clamp_cx)
	else:
		_d21_slide_cx = maxf(_d21_slide_cx, _d21_slide_clamp_cx)
	if door != null:
		door.set_live_centre(Vector2(_d21_slide_cx, _d21_slide_cy))
	door_cx = _d21_slide_cx


# Door 21 D21 (06 Dec 2026): maze gate (L103). State B fires on
# the hero's feet FIRST entering the H4 corridor (feet [420,434],
# cx in the H4 range) while the discs are in their rise cycle.
# Stage 2 fires when the hero arrives at feet 286 inside a
# stage-2 shaft while state B is on. OFF on fade/reset.
func _d21_gate_step() -> void:
	if _d21_gate_door == null:
		return
	var feet := player.feet_pos()
	var cx := player.global_position.x
	if _d21_gate_state == 0:
		var in_h4 := feet.y >= 420.0 and feet.y <= 434.0 and _d21_gate_h4.size.x > 0.0 and cx >= _d21_gate_h4.position.x and cx <= _d21_gate_h4.end.x
		if in_h4:
			var rising := false
			for s in _d21_sweeps:
				var st := (s as TTPlatform)._d21_sweep_state
				if st == 1 or st == 2:
					rising = true
			if rising:
				_d21_gate_state = 1
				_d21_apply_gate_state()
	elif _d21_gate_state == 1:
		var in_s2 := feet.y >= 280.0 and feet.y <= 292.0
		if in_s2:
			for xr in _d21_gate_s2_x:
				var r := xr as Vector2
				if cx >= r.x and cx <= r.y:
					_d21_gate_state = 2
					_d21_apply_gate_state()
					return


# Door 21 D21 (06 Dec 2026): L102 panels. A reveal panel retracts
# when the hero rect expanded by 48 px intersects its rest rect
# (fix round 1, Verifier F-2b -- the 64-px grow fired at spawn,
# gap 57 px; the shipped law is the spec's 48 px).
# Recheck fix round 1 (F-LB1, 06 Dec 2026): the TOP-BAR panel
# (y == 96) is evaluated with the 80-px grow. The drop-panel retract
# fires when the top-bar panel fully retracts, and the top-bar panel
# is triggered by the hero reaching the mid-bar top in the right
# shaft -- at feet 238 the 48-px grown rect (top 151) misses the
# top-bar panel (bottom 144) by 7 px, so the retract -> re-descend
# cycle broke (fix-round-1 regression: the pre-round 64-px grow
# intersected from the mid-bar run). Cycle 1 used the 64-px grow
# for the top-bar check, but the per-frame trace (fix-round1
# gates/trace-panel-c.log) proves it is NOT enough: the standing
# hero at the drop-probe phase-C spot (feet (700,238)) has a
# 64-px grown rect x628.5-771.5, which misses the top-bar panel
# (x520-613) by 15.5 px -- the top panel never starts (t stays
# 0.00 for 60 frames) and phase C fails. The 80-px grow reaches
# it (grown left 612.5 <= 613; minimum 79.5 px, 80 gives 0.5 px
# margin): the trigger zone becomes feet < 263 with cx in
# [432.5, 700.5], i.e. exactly the upper maze (mid-bar top / top
# bar / shaft climbs); the lower maze (feet >= 432) can never fire
# it. (Recheck fix round 2, F-SK1: the round-1 numbers were computed
# against the pre-cycle-1 96-wide panel (x520-616); the live panel
# is 93 wide (x520-613), so the grow-64 miss is 15.5 px, not 12.5,
# the minimum grow is 79.5 px, not 76.5, the grow-80 margin is
# 0.5 px, not 3.5, and the trigger zone ends at cx 700.5, not
# 703.5. Hero rect is 15x39; grown left = cx - 7.5 - grow.) The
# 80-px grow is used for the top-bar panel ONLY: spawn behaviour
# is preserved (at spawn the 80-px grown top is 524.5, far below
# the panel), and every other panel keeps the 48-px law.
# The drop panel retracts (MODEL) when the upper-maze reveal fires
# (the top-bar panel retracts as the hero reaches the mid-bar top
# in the right shaft); it re-descends (MODEL) when the hero walks
# left on the mid-bar top (feet [232,244], moving left) after the
# retract. The no-reset latch (D21-20) keeps the panel DOWN at
# respawn; the retract MODEL state resets in _d21_reset.
func _d21_panel_step() -> void:
	var prect := player.player_rect()
	var grown := prect.grow(48.0)
	var grown_top := prect.grow(80.0)
	var top_bar_retracted := false
	for p in _d21_panels:
		var pn := p as TTPlatform
		# F-LB1: the top-bar panel (y == 96) uses the 80-px grow;
		# all other panels use the 48-px grow.
		var trig := grown_top if pn.rect.position.y == 96.0 else grown
		if pn._d21_panel_t < 1.0 and trig.intersects(pn.rect):
			pn._d21_panel_retracting = true
		if pn._d21_panel_t >= 1.0 and pn.rect.position.y == 96.0:
			top_bar_retracted = true
	if _d21_panel_hazard != null and top_bar_retracted and not _d21_panel_retracted and not _d21_panel_redescended:
		_d21_panel_retracted = true
		_d21_panel_hazard.set_retracted(true)
	if _d21_panel_retracted and not _d21_panel_redescended:
		var feet := player.feet_pos()
		var cx := player.global_position.x
		var moving_left := _d21_prev_hero_cx >= 0.0 and cx < _d21_prev_hero_cx
		if feet.y >= 232.0 and feet.y <= 244.0 and moving_left:
			_d21_panel_redescended = true
			_d21_panel_retracted = false
			_d21_panel_hazard.set_retracted(false)
	_d21_prev_hero_cx = player.global_position.x


# Door 21 D21 (06 Dec 2026): climb-shaft zone flag (L102). The
# player fires a constant-velocity 48-px rise on a jump edge
# while this flag is set (player.gd climb branch).
func _d21_climb_step() -> void:
	var in_zone := false
	if _d21_level_id == "L102":
		var prect := player.player_rect()
		for z in _d21_climb_zones:
			if prect.intersects(z as Rect2):
				in_zone = true
				break
	player.climb_shaft_zone = in_zone


# Door 21 D21 (06 Dec 2026): runtime kill checks. Disc side
# contact kills (feet > disc top + 8); standing on top is safe.
# Sweep circle kill: hub-to-hero-rect distance < 88 (lethal r 88,
# inset 8 -- NOT the visual r 96; fix round 1, Skeptic F1: the H6
# knife-edge is GONE -- at rest hub 832 the disc top is ~112 px
# above the hero's feet 624, and ~64 px at the t257.7 run).
func _d21_kill_step() -> void:
	var prect := player.player_rect()
	var feet_y := player.feet_pos().y
	for d in _d21_discs:
		var dn := d as TTPlatform
		var lr := dn.live_rect()
		if lr.size.x <= 0.0:
			continue
		# D21-DATA-20: no kill while the hero is RISING (velocity.y
		# < 0) -- he is jumping onto the disc (one-way, he passes
		# up through it and lands on top). The kill fires only
		# when he is on the ground / falling into the side.
		if prect.intersects(lr) and feet_y > lr.position.y + 8.0 and player.velocity.y >= 0.0:
			_die()
			return
	for s in _d21_sweeps:
		var sn := s as TTPlatform
		var hub := sn.live_rect().get_center()
		# Closest point on the hero rect to the hub.
		var cx := clampf(hub.x, prect.position.x, prect.end.x)
		var cy := clampf(hub.y, prect.position.y, prect.end.y)
		if hub.distance_to(Vector2(cx, cy)) < 88.0:
			_die()
			return


# Door 21 D21 (06 Dec 2026): lift hooks (L105). Boarding: the
# runtime sets _d21_lift_boarded when the hero stands on the lift
# while it waits. Pushing: while the hero stands on the lift at
# the top pressing toward the door, the runtime sets
# _d21_lift_pushing and holds the hero's horizontal input (he
# rides the box instead of running off it). Return: when the hero
# stops pushing after the box moved right, the runtime sets
# _d21_lift_returning -- the box slides back and the hero drops
# straight down through the door rect (p6_s5_track).
func _d21_lift_step() -> void:
	if _d21_lift == null or not is_instance_valid(_d21_lift):
		return
	var lr := _d21_lift.live_rect()
	var feet := player.feet_pos()
	var cx := player.global_position.x
	var on_lift := player.is_on_floor() and absf(feet.y - lr.position.y) <= 6.0 and cx >= lr.position.x - 7.0 and cx <= lr.end.x + 7.0
	# The hero's horizontal input dir (autopilot override or keys).
	var dir := 0
	if player.input_override != -2:
		dir = player.input_override
	else:
		dir = int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left"))
	# Push direction: toward the door (right normal, left NM).
	# Hand it to the node -- its burst step uses it (D21-DATA-24).
	var push_dir := -1 if _d21_is_nm else 1
	_d21_lift._d21_lift_push_dir = float(push_dir)
	# Recheck fix round 2 (V-1): drive the L105 left room notch
	# from the lift's docked state -- visible while the lift waits
	# at the bottom (state 0), retracting once it leaves the dock.
	# Trigger decision (DESIGN-SPEC rev. 5.7 §2.5 / D21-D8):
	# lift-docked, NOT hero-on-box -- the official's notch stays
	# 0.00 through the whole risen period (f0180-f0400, including
	# the holds where the hero stands on the box) and retracts
	# over ~0.10 s as the box rises (dense scan f0174 0.99 ->
	# f0175 0.64 -> f0176 0.31 -> f0177 0.10 -> f0178 0.00; pops
	# back in one frame on re-dock, f0406), tracking the lift,
	# not the hero's feet.
	if _d21_notch != null and is_instance_valid(_d21_notch):
		_d21_notch._d21_notch_docked = _d21_lift._d21_lift_state == 0
	# Recheck fix round 3 (R2-A4): drive the L105 top room notch
	# from the lift's LIVE TOP -- short once the lift top crosses
	# 184 during its final rise step, full otherwise. Trigger
	# decision (DESIGN-SPEC rev. 5.8 §2.5 / D21-D8): lift-top
	# THRESHOLD, not lift state 3 -- the official's tab shortens
	# when the lift top crosses 184 (measured bracket (180,184]
	# in two rise episodes -- full at lift top 184/188, stub at
	# 178/182; corrected recheck fix round 3 cycle 2 from the
	# lane's (182,186] over-read; 1-frame snap both ways) and
	# STAYS short through the push + return slide (724-frame
	# sweep f0553-f0712 tab 51), restoring only on reset; state 3
	# would restore it when the lift starts returning (state 4).
	# lr is the lift's live rect (tracks the top mid-step),
	# already computed above. Cycle 2 (F-SK11): the stepped
	# taper is asymmetric (tip drifts right), so the node also
	# needs the mirror flag in nightmare (tip drifts left there).
	if _d21_top_notch != null and is_instance_valid(_d21_top_notch):
		_d21_top_notch._d21_top_notch_short = lr.position.y <= 184.0
		_d21_top_notch._d21_top_notch_mirrored = _d21_is_nm
	if _d21_lift._d21_lift_state == 0 and on_lift:
		_d21_lift._d21_lift_boarded = true
	var pushing := false
	if _d21_lift._d21_lift_state == 3 and on_lift and dir == push_dir:
		pushing = true
	_d21_lift._d21_lift_pushing = pushing
	player.d21_push_hold = pushing
	if _d21_lift._d21_lift_state == 3 and _d21_lift._d21_lift_pushed and not pushing and not _d21_lift._d21_lift_returning:
		_d21_lift._d21_lift_returning = true


# Door 21 D21 (06 Dec 2026): L103 door-entry lift (D21-DATA-3).
# Trigger: hero airborne, feet <= 142, cx in the approach window
# ([door_cx+62, door_cx+122] normal / [door_cx-122, door_cx-62]
# NM). Animate the hero to the door centre over 0.35 s (rise +
# slide, matching the official's ~0.3 s rise-and-vanish), then
# complete the level.
func _d21_entry_step(delta: float) -> void:
	if _d21_level_id != "L103":
		return
	if _d21_entry_lifting:
		_d21_entry_t += delta
		var f := clampf(_d21_entry_t / 0.35, 0.0, 1.0)
		# Smooth ease (rise + left slide).
		var e := f * f * (3.0 - 2.0 * f)
		player.global_position = _d21_entry_from.lerp(_d21_entry_to, e)
		if _d21_entry_t >= 0.35:
			player.visible = false
			level_completed = true
		return
	if dead or level_completed:
		return
	if player.is_on_floor():
		return
	var feet := player.feet_pos()
	if feet.y > 142.0:
		return
	var cx := player.global_position.x
	var dcx := _door_home.x
	var in_window := false
	if not _d21_is_nm:
		in_window = cx >= dcx + 62.0 and cx <= dcx + 122.0
	else:
		in_window = cx >= dcx - 122.0 and cx <= dcx - 62.0
	if in_window:
		_d21_entry_lifting = true
		_d21_entry_t = 0.0
		_d21_entry_from = player.global_position
		_d21_entry_to = Vector2(_door_home.x, _door_home.y)
		player.velocity = Vector2.ZERO
		player.set_physics_process(false)
