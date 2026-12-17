# Trap Tower — Level Data Contract v5 (FROZEN by Lead Engineer)

This document is the single source of truth for level data. The generator
(`tools/generate_levels.py`), the runtime builder (`godot/scripts/`), and the
harness (`tools/check_levels.py` + autopilot) MUST implement exactly this
schema. No lane may change this file; changes go through the Lead only, with a
`schema_version` bump.

v3 changes vs v2 (Run 4, 19 Nov 2026): full-height play area (floor y=720,
control bar abolished — controls overlay the play area); physics retuned to

measured official-game targets (rise ~57px, air ~97px, speed ~243px/s);
hero collision ~15x39; door fixed size 36x54 via a schema constant (the
`tuning.json` `door` entry is DEPRECATED and must not be read); the
`tuning.json` `control_bar` entry is DEPRECATED and must not be read
(floor source is `viewport.height` = 720); `dotted_line` hazard type
REMOVED; spikes are integrated teeth (lethal rect = drawn teeth rect);
`falling`/`tilting` draw identically to solid at rest (hidden pits);
density bands rescaled + floor-slab/edge exclusion; new rule 11
(hazard-family purity); HUD/controls/map/death/transition/font sections
rewritten (minimal HUD, chevron controls, organic island map, particle
death, wipe transition, code-drawn pixel font). The level-object FIELDS
are unchanged except the removal of `dotted_line` — but bounds, sizes,
and rule meanings change, so the bump is required and v2 files MUST fail
fast. SAVE_VERSION stays 4 (see Structure).

v4 changes vs v3 (24 Nov 2026, schema change Option A — Door 1 re-proof): new `visual` platform kind (see Platforms; rule 4/5/6/7/9 amendments below); `schema_version` 4; everything else unchanged; v3 files MUST fail fast with `schema_version must be 4`. The hero and door now stand on a thin solid walk band at the visual slab's bottom edge (Door 1: walk line y=482), overlapping the slab face — `visual` is the one deliberate exception to draw == collision. Float fix (24 Nov 2026, same v4, no bump — additive optional field + rule-7 clarification): the walk band is collision-only (`"draw": false`) so the visible slab bottom IS y=482; stems start at 482 (pillar-through support, rule 7); hero feet and door base touch the rectangle bottom edge exactly (0px gap).

v5 changes vs v4 (24 Nov 2026, Door 1 Option B redesign): new `collapsing` platform kind (see Platforms; rule 5/6/7/9 amendments below) and new OPTIONAL animation fields on `visual` (`anim`, `trigger_x`, `anim_rate`, `dx`, `anim_extent`, plus `sweep_speed` on the `collapse` visual); `schema_version` 5; everything else unchanged; v4 files MUST fail fast with `schema_version must be 5`. The animation fields are behaviour-changing, not inert — a v4 runtime that ignored them would render static stems while reporting success — so the bump is required (see DESIGN-SPEC §6.1). Doors 1 and 4 (L016 pit only): animated stems (extend/pop/slide) and dropping-floor pit sections (L004/L005, L016). Rule 5 status: the collapsing race window (0.38 s L004 / 0.42 s L005 vs the 0.7 s floor) is RESOLVED (a) by the user's decision D1(a), 24 Nov 2026 ("Official triggers rakho (tight race)") — a scoped Door 1 carve-out for L004/L005 only, official triggers kept (L004 545, L005 400); see rule 5. C1 fix (same v5, no bump — runtime-only additive optional field, 24 Nov 2026, Option-B spec §14): `sweep_dir` (+1 default / −1) is set only by `TTNightmare.apply()` on `collapsing` / `visual`+`anim` platforms so mirrored (nightmare) play sweeps right-to-left with a directional trigger; one shipped file carries it (L015, Door 3 stage E, user decision D7-7(b) 25 Nov 2026); schema stays v5.

Door 3 fix cycle 1 carve-outs (25 Nov 2026, Skeptic §7 adjudication, no version bump — all runtime-only or pair-scoped, schema stays v5): (R-1) L013 left pillar widened 46→48 (2px deviation from the measured video value, forced by the 48px landing minimum in both validators; x240, y482, h236, kind visual unchanged; right edge 288 meets the walk-band start exactly, no overlap; widening adds 2 spurious graph edges (0,3), (1,3) — the same D5-F10 visual-bridge false-positive class, never a real landing). (R-3) L015 slide end: retracted left edge −391 accepted (measured retract target right edge 437, dx −759 kept); scoped to this ONE platform (L015 platforms[4], exact rect [368,244,828,238] + exact dx −759, plus its exact nightmare mirror [84,244,828,238] + dx +759, because game.gd `_build_from_dict` re-validates the transformed dict); runtime-only, the checker does not validate slide ends. (L015 FLOOR FIX, fix cycle 2, 25 Nov 2026: the user rejected the Door-3 presentation — below the walk line the left mass + stem + slide block formed a full-width peach wall hiding the walk line y482. Slide moved UP y482→y244 (now the top band's retracting right portion; rest [48,244,320,238] + slide [368,244,828,238] = full band [48,244,1148,238]; retracted right edge still 437); static top band shrunk w1148→320; below-line left mass [48,482,240,238] DELETED; stem [288,482,80,236] kept. R-3 exemption rects moved 482→244 on both the shipped and mirror forms. Lesson: no below-walk-line visual mass may form a wall that hides the walk line; every level's walk line must read as a visible edge in the rendered shot.) (R-5) Nightmare NEGATES `sweep_dir` (×−1), it does not force −1 — required by L015's shipped −1 (D7-7(b)): forced −1 fires the E slide at spawn in mirrored play (spawn x156 ≤ trigger 340); negated +1 fires on crossing 340 moving right. Nightmare validation is pre-transform (game.gd validates via load_levels() before apply()), so the mirrored slide end needs no separate carve-out beyond the R-3 mirror form.

v2 changes vs v1 (Run 3): flat level structure; rules 7–9; warn-and-load
scoping. Loop 4 addition (within v2, no bump): optional `decorations`
array, rule 10, core-middle redefinition. Backward-compatible additive
changes (new OPTIONAL fields, new harness-only rules) do NOT require a
version bump; breaking changes (field renames/removals, required-field
additions, meaning changes) do.

v1.0.9 Lane A amendments (2026-11-22, Lead-authorised by
`verification/redesign-v109/IMPLEMENTATION-GATE.md`, exactly three
items, NO version bump: the file format is unchanged and the shipped
`levels.json` stays `schema_version` 3): (1) rule 7 admits a
qualifying floating main-floor slab; (2) the HUD top-centre number
chip is replaced by 5 progress pips; (3) rule 11 saw-family list is a
DRAFT pending Lane M's `MAPPING-V109.md` (see rule 11).

Door 13 amendments (01 Dec 2026, Lead decision D-1, Skeptic design review of DESIGN-SPEC rev. 1 — no version bump, schema stays v5: one additive OPTIONAL level-level field + one new platform kind + one new OPTIONAL field on `falling`, all scoped to L061–L065, following the spring/warp/scale v5 precedent of adding door-scoped kinds without a bump): new level-level field `gravity_flip` (`{enabled, rise_speed_px_s}`, L061–L065 only — a jump toggles gravity; the hero rises surface-capped at the cap, runs upside-down on the ceiling, and flips back down under frozen gravity); new platform kind `drop_bar` (L064 only, D13S4V1 — a hanging toothed bar that drops from the ceiling and retracts on a periodic ON 1.6 s / OFF 3.0 s trigger, fields `drop_s`/`retract_s`/`on_s`/`off_s`, teeth a dir-"down" `spikes` hazard lethal only while extended); new OPTIONAL `falling` field `trigger_above_px` (L061 only, D13S1V1 — approach-triggered falling, `stand_time` 0.0, fires when the hero falls toward the platform with feet within `trigger_above_px` above the top and centre-x over the span); plus the named D13 exemptions — keep-out D13 rect list (rule 8, 13 rects), w<48 D13 rect list (rule 2, 15 rects), grounding seeds D13 (rule 7, 39 rects), rule-11 D13S5V1 saw exemption, rule-5 flip-edge exemption (L061–L065), NO_HAZARD D13S1V1–D13S3V1, rule-9 waivers (L063 both floors, L064 core-middle, L065 core-middle). Full rect lists in the rules below and in DESIGN-SPEC rev. 3 §7 (D13-1…D13-10). Door 13 fix1 (01 Dec 2026, recheck pass 1 F-1/F-2): the L061 notch2 `[1104,52,46,48]` is episodic (see the `drop_bar` paragraph — checker kind-(4) carve-out "D13-ceiling-notch2", runtime rect-identified hide, no data change) and the L062 wall block is `[48,388,48,48]` (was `[48,388,48,98]`, a spec transcription error — see DESIGN-SPEC rev. 3.2 §6). No other door's rules change.

Door 32 fix round 1 amendments (16 Dec 2026, DESIGN-SPEC rev. 4.2
DATA-11/D32-11 — no version bump, schema stays v5): new platform
kind `key_cover` scoped L157–L159 + L162–L164 only, fields `role`
(cover|pendant), `slide` (left|right|down), `travel_s`, `trigger`
({kind: zone, x, y, w, h} | {kind: crossing, x, dir,
seen_opposite} | {kind: wall_rise, top_max, x_min|x_max}).
Cover: non-solid platform-coloured concealment drawn z16 above
key/star, latched reveal, re-cover on respawn, entry fallback.
Pendant: absent at spawn, slides in, live-strip collision, solid
after, reset absent. Nightmare: slide/trigger mirrored, travel
x0.65. Exact rects/fields pinned by both validators
(D32_EXPECTED normal+mirror); kind elsewhere is a hard error.

Door 15 amendments (02 Dec 2026, fix round, DESIGN-SPEC rev. 4.1 §6/§7 — no version bump, schema stays v5: one new platform kind + one new OPTIONAL field on `dashed` + three new OPTIONAL fields on `spikes` hazards, all scoped to L071–L075, following the spring/warp/scale/drop_bar v5 precedent of adding door-scoped kinds without a bump): new platform kind `pillar_retract` (L074 only — the retractable middle segment `[x,432,48,146]` of a pillar split into hanging `[x,52,48,380]` + segment + stump `[x,578,48,142]`; the segment telescopes up in 0.47 s when the hero-position trigger fires, latched until death reset; trigger dict under the `pillar_retract` key `{trigger_x, dir, feet_max | feet_y, feet_span?, duration_s, wave_master?}`); new OPTIONAL `dashed` field `frame_ledges: true` (L075 only — a cycle-less `dashed` carries NO `period`/`phase`/`on_time` at all and is permanently OFF-frame with two always-enabled one-way ledges per gap: top ledge `[gap_x, gap_y, gap_w, 2]` and tray `[gap_x, gap_y+gap_h+2, gap_w, 2]`; the ON cycle is dropped for D15); new OPTIONAL `spikes` hazard fields `floor_wave` `{delay_s, duration_s}` (L074 only — the segment starts DOWN, non-lethal, and rises when armed by the runtime, slaved to P2's retract + delay_s), `approach_trigger` `{x, dir, feet_y_min, feet_y_max}` (L075 bar-5 strip — fires on a rightward approach on bar 5, MODEL, direction-gating unproven), `stand_trigger` `{x_min, x_max, feet_y, dwell_s}` (L075 bar-4 strip — fires after a ~0.20 s stand, never on run-speed crossings); plus the named D15 exemptions — keep-out D15 rect list (rule 8, 12 rects), w<48 D15 rect list (rule 2, 11 rects), grounding seeds D15 (rule 7, 44 rects incl. the four `pillar_retract` segments, load-state grounding only), rule-12 CHAIN_EXEMPT_PAIRS S4→S5 + mirrored pair, strip-cap D15 list (rule 12, incl. S5), hazard/solid overlap exemption for the P4 stump passing through floor-wave segment S4 (rule 7, exact pair only), rule-9 re-run from shipped data (L074 middle/core-middle counts exclude `pillar_retract` segments — rule 9 counts only `solid`/`proximity_slide`), D15 graph skip (L071–L075, reachability proven by autopilot + crossing probe). D15-RUNTIME-9: the spec's win-fall stump clearance (14.5–21.5 px past the P4 stump corner) needs ~354 px/s air drift against the frozen 243 px/s, so the frozen hero lands on the P4 stump instead of clearing it — the autopilot route plans that landing (same columns, same 5 bottom wraps, same door touch). Full rect lists in the rules below and in DESIGN-SPEC rev. 4.1 §6/§7. No other door's rules change.
> Door 21 amendments (06 Dec 2026, Skeptic design re-review #5 of
> DESIGN-SPEC rev. 5.1 §6/§7 — no version bump, schema stays v5: six
> new platform kinds + two new OPTIONAL level-level fields + one new
> OPTIONAL field on `spikes` hazards, all scoped to L101–L105,
> following the spring/warp/scale/drop_bar/pillar_retract v5 precedent
> of adding door-scoped kinds without a bump): new platform kinds
> `soko_box` (L101/L103/L105 — static 44×46 solid step, no fields),
> `soko_disc` (L102 — Ø48 dark disc, `diameter_px: 48`, rolls
> 120 px/s, top is a safe step at feet 480, side contact kills),
> `soko_sweep` (L103 — Ø192 giant discs in two rows, fields
> `diameter_px: 192`, `bottom_y: 714` (row A) / `762` (row B),
> `row_b_offset_px: 48`, `top_y: 50` (cap, no fixed top),
> `rise_speed_px_s: 30` (phase 1), `rise_speed2_px_s: 90` (phase 2,
> MODEL), `transition_hub_y: 500` (MODEL), `restart_delay_s: 5.6`
> (MODEL, UNSCALED in nightmare), `reset_on_death: true`,
> `vanish_lag_s: 0.6–2.8`, `fade_s: ≤0.2`, `hitbox_inset_px: 8`
> (MODEL), `row_b_fade_lag_s: 0.4`, `self_reset_on_exit: true`
> (MODEL)), `soko_lift` (L105 — 44×46 box, fields
> `rise_speed_px_s: 160`, `hold_s_min: 0.1`, `hold_s_max: 0.7`
> (MODEL), `rise_delay_s: 0.5` (MODEL), `push_step_px: 48`,
> `push_burst_speed_px_s: 150`, `push_pause_s: 0.1–0.5` (MODEL)),
> `reveal_panel` (L102 — dark panel retracting on hero proximity,
> `reveal_speed_px_s: 600`; the L-shaft reveal caveat, ~320 px/s,
> is recorded in the spec, not the schema), `climb_shaft` (L102 —
> constant-speed 48-px rises up a pale shaft, `climb_speed_px_s:
> 300`; holds between rises are player pauses, not a timed
> mechanic); new OPTIONAL level-level field `maze_gate` (L103 only —
> `{h4_trigger: "hero_on_h4_corridor", stage2_trigger:
> "hero_at_feet_286_in_stage2_shaft", off_trigger: "fade_reset",
> transition_s: 0.4}` with plug rects door `[616,192,44,96]`,
> flanks `[328,192,44,96]` + `[904,192,44,96]`, stage-2
> `[232,192,44,50]` + `[1000,192,44,50]` — the plugs are `solid`
> rects toggled by the state law, not platforms; state B turns ON
> when the hero's feet first enter the H4 corridor (feet [420, 434],
> cx [232, 1044] (720)) while the discs are in their rise cycle;
> `on_hub_y` is DELETED — the rev. 4 hub-threshold law is refuted);
> new OPTIONAL level-level field `sliding_door` (L104 only —
> `{start_x: 670, slide_speed_px_s: 15.0, slide_dir: +1,
> start_delay_s: 5.2, reset_on_death: false, end_stop:
> "clamp_at_teeth"}` — the door's schema rect (36×54) slides
> horizontally after the start delay; end-stop clamps at the teeth,
> normal centre 1030, nightmare centre 250); new OPTIONAL `spikes`
> hazard field `reset: "never"` (L102 only — shipped ONLY on the
> exact drop-panel rect [568,288,140,50] dir-down with its shipped
> `approach_trigger {x: 588, dir: "left", feet_y_min: 330,
> feet_y_max: 346}`; values `"on_respawn"` (default) / `"never"`,
> any other value is a hard error; mirrored in the checker
> (`_check_hazard`), the runtime validator (`_validate_hazard`),
> and `hazard_node.gd` (`setup()` reads it into
> `no_reset_on_death`; `reset_state()` keeps `triggered` but sets
> `trigger_time = 0.0` — rev. 5.1 correction of D21-20, see
> DESIGN-SPEC rev. 5.1 §9 D21-20; the `stage_elapsed` analogy does
> not transfer); the `ceiling_saw` behaviour needs no schema entry
> (runtime rect-identified, rest rect [696,0,218,60] (720),
> Door 9 L043 precedent); plus the named D21 exemptions — D21-1
> DELETED (no polarity inversion); D21-2 rule-8 exemption for the
> L103 door top (full-rect [620,40,36,54], top y40, white-window top
> y56); D21-5 staircase steps are collision-only `"draw": false`
> solids at the feet levels; D21-6 `soko_sweep` two-phase rise law
> (§2.3, §4); D21-7 `sliding_door` is a level field, not a kind;
> D21-8 `soko_lift` push is 48-px bursts at 150 px/s with pauses;
> D21-9 spikes are `spikes` hazards with trigger fields (L101
> periodic rects [432,128,24,14] + [528,128,24,14]; L102
> `approach_trigger` panel; L104 two teeth rows; L103 has NO
> spikes); D21-10 w<48 list (15 rects: 3 boxes + 12 shaft landings,
> 44×16); D21-11 rise-≤50 envelope (L101 staircase, L102 climb,
> L103 shafts, L105 lift steps; the 432→382 step is explicitly
> recorded); D21-12 NO_HAZARD entry for L105 (lethality is the void
> fall below y660); D21-13 rule-4 exemption for the L105
> wall-mounted door (base y576, on the right wall x900); D21-14
> rule-8 exemptions (L103 door top; L101 ceiling-saw rest
> [696,0,218,60]); D21-15 grounding seeds (rule 7, 55 entries —
> 41 solid + 14 new-kind seeds — named `D21_GROUNDING_SEED_RECTS`
> in the checker and mirrored in the runtime validator);
> D21-16 `on_time` carve-out (L101 exact rects + exact 0.4 s normal
> / 0.32 s NM — the 0.90 s floor does not apply); D21-17 seating
> carve-out (L104 upper teeth [1048,242,140,12] dir-down, no solid
> bottom at y242); D21-18 strip-cap carve-out (L104 lower teeth
> [1048,276,140,10] dir-up, w140 > 60); D21-19 below-frame
> carve-out (all 8 `soko_sweep` rest rects, named
> `D21_BELOW_FRAME_RECTS` in the checker and mirrored in the
> runtime; clamping is rejected); D21-20 `reset: "never"` mechanism
> (see above). Full rect lists in the rules below and in
> DESIGN-SPEC rev. 5.1 §8/§10 (D21-1…D21-20). No other door's rules
> change.

> Door 22 amendments (09 Dec 2026, Skeptic design re-review #3 of
> DESIGN-SPEC rev. 4 §6/§7/§10 — no version bump, schema stays v5:
> three new hazard kinds + three new platform kinds + one new
> OPTIONAL level-level field, all scoped to L106–L110, following the
> spring/warp/scale/drop_bar/pillar_retract/soko v5 precedent of
> adding door-scoped kinds without a bump): new hazard kinds
> `bomb_row` (L106–L109 — a wave of 32×44 bombs falling from cy
> −22 on the absolute level clock; fields `count`/`cx` (L106),
> `waves` [{t, cx}] (L107), `spawn_cx_per_wave` /
> `landing_cx_per_wave` / `gaps_per_wave` (L108),
> `lower_cx` / `upper_cx_pattern_x` / `upper_cx_pattern_y` /
> `upper_pattern_by_wave` / `lower_start_t` / `upper_start_t` /
> `alternation` / `finale_cascade_t` / `cascade_delay_per_bomb` /
> `cascade_direction` / `cascade_pattern` (L109), `wave_start_t`
> (authoritative; `wave_period` derived-or-null, null where
> intervals are irregular), `fall_speed_first` /
> `fall_speed_steady` (two-segment linear fall: first half of the
> fall distance at the first speed, second half at the steady
> speed), `left_phase` (L108), `drift_pair` (L108 — straight-first
> drift: `{waves, spawn_cx, drift_onset_s, drift_onset_cy, vx, vy,
> drift_duration, land_cx}`), `rest_as_bomb` (L107), `lethal`),
> `bomb_single` (L110 — 13 events `{t, cx, vy, vx, vx_runtime,
> lifetime}`; `vx` is the §2.5 endpoint linear fit, `vx_runtime`
> is the runtime law (differs from `vx` only on events 4/8, fitted
> to reproduce the §2.5 G6 contacts; |vx_runtime − vx| ≤ 40 or ≤
> 45% of |vx| — the bound is an invariant, NM scales both by
> 1.54), `lifetime` per event from §2.5 (killing events 4/8 at
> 2.6, 0.1 s grid-rounding above the listed 2.5); fields `size`
> [32, 44], `landing` `"flash_and_vanish"`, `flash_duration` 0.3,
> `flash_max_w` 78, `spawn_trigger` `"hero_on_bar_k_plus_1"`),
> `bomb_block` (L106–L109 — the landed-block law, NOT a placed
> hazard: `w`/`h` are [min, max] size ranges [54, 100] /
> [40, 62], `lifetime` 0.4, `lethal_side` true, `lethal_top`
> false; the runtime lands FIXED 64×48 one-way blocks); new
> platform kinds `bomb_product` (L107 — a landed bomb that
> persists as a standable product: fields `products` [{wave, cx,
> top_y, stand}], `no_product_cx` [640] (that bomb vanishes on
> landing), `persist_until` `"touched_or_reset"`,
> `reset_on_death` false (MODEL, unmeasured), `top_safe` true,
> `side_lethal` true, `one_way` true, `size` [32, 44]; `top_y`
> governs — products render 44–52 px tall), `bomb_bar` (L106 —
> the rising/splitting bar: rect [304, 352, 92, 18] is the RISEN
> position, `rise_duration` 0.6, `rise_t`, `explode_on_hit` true,
> `explosion_size` [94, 92], `explosion_duration` 0.3,
> `split_trigger` `"hero_under_centre"` | `"wave_number"`,
> `split_half_centres` [254, 446], `split_t` (a LIST)),
> `crumble_bar` (L110 — bars that crumble from both ends toward
> the centre when the hero leaves: `bar` 1–4, `leave_to_gone` /
> `shrink_duration` / `remnant_linger` arrays of length 4,
> `remnant_px` 140, `crumble_from` `"both_ends"`, `crumble_to`
> `"centre"`, `reset_on_death` true; the ceiling form carries
> ONLY `ceiling_bar` {`timer_start` 4.0, `shrink_duration` 3.0,
> `gone_at` 7.0, `reset_on_death` true}, no leave arrays, no
> `bar` field); new OPTIONAL level-level field `sliding_door`
> (L110 only — a SECOND form, distinct from the L104 form: the
> door's schema rect IS the slid position {x: 158, y: 532};
> `{rest_centre_x: 254, slid_centre_x: 158, base_y: 532,
> rest_white` [238, 488, 32, 38], `slid_white` [142, 488, 32, 38],
> `frame_slid` [136, 478, 44, 54], `frame_rest` [232, 478, 44, 54],
> `slide_duration` 0.6, `slide_speed` 160, `slide_t` [33.8, 65.3,
> 101.3], `slide_trigger` `"last_bomb_plus_1.8s"`,
> `reset_on_death` true} — the door slides rest → slid 1.8 s
> after the attempt's last bomb spawns and teleports back on
> death; the runtime win test uses the slid frame rect, not the
> 36×54 door rect); plus the named D22 exemptions — E1 NO_HAZARD
> L106/108/109/110; E2 NO_HAZARD L106 (no pit); E3 ground-seed
> L106 floor; E4 ground-seed L109 mass; E5 L108 floating strip is
> ground; E6 no w<48 carve-out needed (every §6 platform rect w ≥
> 50); E7 L107 pit keep-out (jump via product); E8 L110 crumble
> keep-out; E9 L106 bar temporary; E10 L108 cx1192 fragment is
> not a bomb; E11 withdrawn; E12 L109 mass-top ±8 px; E13 Rule-5
> carve-out L107 product-step route; E14 Rule-3 safe zone measured
> vs STATIC geometry only, bombs exempt; E15 Rule-8 L110 ceiling
> bar + side walls; E16 sliding-door carve-out (door field = slid
> position; rest white is NOT a second door); E17 L108
> landing-list validation; E18 L107 product persistence (+ no
> product at cx640); E19 L109 fall-death carve-out; E20 L110
> door-approach carve-out; E21 L110 slid door rect overlaps the
> left wall (the door slides INTO the wall face; the frame rects
> are trigger-zone bounds). Data conventions (D22-DATA-0/40/44/
> 45/46/47/48/49/50/51/52/53): §6 times are video-absolute — the
> shipped data carries LEVEL-CLOCK times (video_t − level_start);
> L110 bars ship as the segments flanking each gap (Bar 5 full
> width, plain `solid`, never crumbles); L107 spikes ship as the
> existing static-strip form (`spikes`, dir up, [660, 472, 146, 8]
> — there is no `spike_strip` kind); §10 corner-form rects ship
> as [x, y, w, h]; bomb hazards carry a NOMINAL rect (the entry
> band at the top of the screen, or the roll path for
> `bomb_roller`) — it is NOT a placed hazard; `lifetime` /
> `vx_runtime` are new per-event `bomb_single` fields added by
> the implementation lane; palette 65 ships the 3-key tuning
> shape. Nightmare (§5): speeds ×1.54 (literal, never
> /PERIOD_SCALE), times ×0.65, `cascade_delay_per_bomb` 0.18
> UNSCALED, cascade direction flips, `finale_cascade_t` ×0.65,
> block lifetime / products / explosion / crumble / ceiling timer
> / bar rise UNSCALED, slide duration UNSCALED, slide direction
> mirrors, trigger delay 1.8 s UNSCALED; rounding is
> round-half-to-EVEN to 1 decimal (Python `round()` / GDScript
> `_d22_r1()` — GDScript `round()` rounds half away from zero and
> diverges on exact .5 products, L110 event-5 lifetime 0.6 vs
> 0.7). Full rect lists in the rules below and in DESIGN-SPEC
> rev. 4 §6/§7/§10 (E1–E21). No other door's rules change.

> Door 23 amendments (10 Dec 2026, Skeptic design re-review #3 of
> DESIGN-SPEC rev. 4 §6/§7/§10, fix round — no version bump,
> schema stays v5: six new hazard kinds + three new platform kinds
> + one new OPTIONAL level-level field, all scoped to L111–L115,
> following the spring/warp/scale/drop_bar/pillar_retract/soko/
> bomb v5 precedent of adding door-scoped kinds without a bump):
> new hazard kinds `bullet_gun` (L111, L112, L114-corridor, L115
> — single bullets on `shot_times` or cadence; fields `direction`
> `"left"` | `"right"`, `despawn` `"left_edge"` | `"right_edge"` |
> `"lane_end"`, `reset_on_death` `"pause_or_reset"`, `bullet_size`,
> `speed_px_s`; the L115 form adds `bullet_kind` `"boomerang"` |
> `"straight"` (shipped `"boomerang"` on L115 only), rev. 5 seeker
> fields `muzzle_speed_px_s` 310, `muzzle_duration_s` 0.15,
> `seeker_speed_px_s` 105, `steer_target` `"hero_centre"`,
> `steer_tick` `"physics tick (60 Hz)"`, `turnaround_rule`
> `"emergent_seeker"`, `despawn` `"return_to_gun_22px"`,
> `one_at_a_time` true, `spawn_times` (MEASURED level-clock s,
> authoritative, UNSCALED in nightmare), `spawn_trigger`
> (string, unresolved), `second_reversal` `"emergent — same law"`;
> the rev. 4 fields `speed_out_px_s` / `vy_out_px_s` /
> `speed_return_px_s` are DELETED (constant-vy law withdrawn);
> nightmare: seeker 105 → 161.7, muzzle 310 → 477.4, duration
> 0.15 → 0.1 (0.098 rounded to 1 decimal by the D23 transform)),
> `bullet_stream` (L111 floor stream — `start_trigger` unresolved),
> `bullet_volley` (L113 — 15 volleys; fields `volley_times`,
> `lanes` [{`dir` `"left"` | `"right"` | `"by_arrangement"`}]),
> `bullet_lane5` (L113 — `lane_cy`, `direction`, `bullet_size`,
> `speed_px_s`, `spawn_cx`, `active_from_t` (MODEL), `gun`
> `"unresolved"`, `cadence_s` null + `cadence_status`
> `"unresolved"`), `bullet_drift` (L114 upper room — `directions`
> `"both"` | `"left"` | `"right"`, `path` `"diagonal"`,
> `vy_range_px_s` (MODEL), `cy_range`, `spawn_x_range`, `spawn`
> `"unresolved"`, cadence null/unresolved), `bullet_dashrow` (L114
> — `lanes` [{`cy`, `dir`}], same unresolved-cadence shape); new
> platform kinds `spring_pad` (L114, L115 — T-pad launch trigger,
> not a standable surface: fields `bar` / `stem` [x,y,w,h],
> `colour` (bar "#3E6162" nominal in BOTH levels, stem "#115490"),
> `launch_vy_px_s` −1020 (L114) / −1100 (L115) (MODEL, per-level),
> `pop_up` true (L114) / false (L115); L115 ships 15 pads incl.
> the rev. 4 bar [617,570,40,4]), `dash_row` (L114 — standable
> one-way dashed rows: fields `row_y`, `segments` [{`x0`, `x1`}],
> `dash_h` 4, `dash_colour` "#214F67", `one_way` true; ≠ `dashed`),
> `proximity_gate` (L114 — non-solid, non-lethal visibility object:
> fields `rect`, `vanish_cx` 930, `reappear_on_respawn` true,
> `solid_while_present` "unproven"); new OPTIONAL level-level field
> `mirror_state` (L113 only — `{initial` `"A"` | `"B"`,
> `gun_flip_trigger`, `door_flip_trigger` `"unresolved"`}; the door
> side is STATE, not a fixed rect — the checker validates both door
> positions A (1214,484) / B (110,484) and the runtime switches the
> door rect at the measured flip times); plus the named D23
> exemptions — D23-1/D23-2 door base y146 below the 174
> conservative bound, above the 144 hard minimum (L114/L115);
> D23-3 L114 dash rows ship as `dash_row` gap segments, not
> continuous rects; D23-4 pad-launch rise carve-out (167 px L114 /
> ~194 px L115 — a per-kind impulse, not a jump); D23-5 Rule-5/8
> spawn safe zone measured vs STATIC geometry only, bullets exempt
> (D22-E14 precedent); D23-6 w<48 (dash segments 8–12, T-pad bars
> 40); D23-7 grounding seeds (L113 gap-blocks, hanging guns, T-pads
> — `D23_GROUNDING_SEED_RECTS`); D23-8 bullet-only hazard family;
> D23-9 hazards-non-empty satisfied (no NO_HAZARD entry); D23-10
> density excludes bullets; D23-11 pad launch is a per-kind impulse,
> not a `jump_velocity` override; D23-12 door-side state (see
> `mirror_state` above); D23-13 L111 stubs ship as kind `visual`
> [1048,384,44,42] + [1048,440,44,42]; D23-14 L113 spawn (306,100)
> sits OVER the Bar-1 left gap [276,326] — the hero spawns over the
> gap and falls through it to Bar 2 (exact spawn only); D23-15
> (rev. 4) L112 lower-mid rects ship as kind `visual` [1000,384,
> 90,38] + [1240,384,38,38] — the [1000,384] object is a
> horizontally sliding block (FULL x1000 / PART ~x1048–1056 / GONE)
> whose solidity is UNMEASURABLE from the video (the hero never
> overlaps its actual blue pixels), so `visual` is a pragmatic
> simplification, NOT a measured solidity; no moving-block model is
> prescribed; D23-16 (rev. 4) L115 right tower pillar ships as kind
> `visual` [664,0,12,144] (MEASURED non-solid — hero passes through
> it, overlap up to 468 px²), left pillar [604,0,12,144] stays
> solid. Data conventions: §6 times are video-absolute — the shipped
> data carries LEVEL-CLOCK times (video_t − level_start); §10
> corner-form rects ship as [x, y, w, h]; bullet hazards carry a
> NOMINAL rect (the entry band / lane), NOT a placed hazard.
> Nightmare (§5, D21 §7 rules): speeds ×1.54 (literal, never
> /PERIOD_SCALE), times ×0.65 (APPROXIMATE on explicit lists, L8),
> gun-flip times NOT scaled (hero-triggered, mirrored trigger
> x=634), L112 slow-bullet threshold 900 → 380 (mirror arithmetic),
> `launch_vy_px_s` UNSCALED, trigger-slaved durations UNSCALED,
> mirror = 1280−x. Full rect lists in the rules below and in
> DESIGN-SPEC rev. 4 §6/§7/§10 (D23-1…D23-16). No other door's
> rules change.

> Door 24 amendments (10 Dec 2026, DESIGN-SPEC rev. 3 §6/§7/§10,
> implementation lane — no version bump, schema stays v5: two new
> hazard kinds + one new OPTIONAL level-level field, all scoped to
> L116–L120, following the spring/warp/scale/drop_bar/pillar_retract/
> soko/bomb v5 precedent of adding door-scoped kinds without a bump):
> new hazard kind `descending_ceiling` (L119 — a moving ceiling
> with a serrated lower edge: fields `rest_y` 0, `rate_px_s` 24
> (nightmare 37, ×1.54), `reset_on_death` true, `edge_serration_px`
> 8, `trigger` {`kind` `"hero_x_after_drop"`, `cx` 820 (nightmare
> 460), `drop_feet_y` 192, `arming_lag_s` [0.2, 0.7]}; the shipped
> rect [328,0,618,528] is the NOMINAL travel zone, NOT a placed
> hazard — the live danger is the edge, which starts at `rest_y`
> and descends at `rate_px_s` once the trigger conjunction fires
> (first reach cx≥820 after previously dropping below the top row
> feet≥192, arming lag 0.45 s shipped, mid of the spec range);
> the tower mass is runtime-drawn from the live edge down to y718,
> NOT a platform entry); new hazard kind `ceiling_band` (L120 only
> — lethal full-width band [0,100,1280,40], y100–140, drawn as 8
> blue blocks via `blocks` [[x0,x1],…]; contact = death; checker
> treats as lethal not solid; hung, exempt from rule 7); `dash_row`
> REUSES the D23 kind field-for-field (L119 standable dash rows:
> `row_y`, `segments` [{`x0`, `x1`}], `dash_h` 4, `dash_colour`
> "#274869", `one_way` true); pits are floor gaps only (no
> `floor_pit` kind); `spike_pillar` deleted (existing spike kinds
> used); new OPTIONAL level-level field `variable_jump` (L116–L120
> — the variable-height super-jump: `g_px_s2` 2400, `vy0_tap_px_s`
> −310, `vy0_max_px_s` −1750, `tap_rise_px` 20, `max_rise_px` 638;
> hold-duration controls the height; shipped law is a charge law
> (charge accumulates on the jump press, launch on release or at
> full charge, CHARGE_MAX_S 0.7 s; auto-bounce re-jumps on the
> landing frame while the button is held, dwell 0.0); must NOT
> co-occur with `jump_velocity` / `launch_rise`); palette 67
> (bg "#27498D", platform gold "#E0A94A", door "#C4C3C6", dash
> "#274869"); plus the named D24 exemptions — D24-1 variable-jump
> envelope for rule 5 (rises 54–~638, gaps ≤300); D24-2 rule-2 y≥90
> (named rects incl. descending ceiling full travel y0–528);
> D24-3 rule-2 w≥48 (L116 teeth 42w, L120 small ceiling block
> 42w); D24-4 rule-7 hanging (L116 pillars, L120 ceiling band,
> L119 ceiling); D24-5 rule-4 L117 door (embedded in tower top,
> base cell = tower top y48); D24-6 rule-8 L116 pillars (top y0);
> D24-7 L118 right edge no wall (fall-off death); D24-8 rule-3
> checked — the `descending_ceiling` nominal rect IS exempted
> (implementation deviation: the spec says no exemption is needed,
> but the nominal rect contains the L119 spawn and overlaps the
> door rect, so the static safe-zone check must exempt it; the
> live danger is proven by the autopilot + crossing probe);
> D24-9 rule-5 visual masses not walls; D24-10 rule-4 L119 door
> (base cell = y528 dash row). Data conventions: §6 rects are
> 720-space; gold masses ship as `visual`, walkable surfaces as
> separate thin `solid` rects; L120 pits are floor gaps only, the
> runtime derives kill rects [pit_x0, 578, pit_w, 140]; L117 has
> NO hazards (NO_HAZARD carve-out D24S2V1); stars L116/L117 use
> the new `var_jump` method in verify_stars.py, L118/L120
> `floor_jump`, L119 `walk` on the y288 dash row. Nightmare (§7):
> mirror every new field (x-flip); hero run speed stays FROZEN
> 243 px/s; descending ceiling rate ×1.54 → 37 px/s; `variable_jump`
> passes through UNCHANGED (the jump law is mode-invariant);
> trigger cx mirrors as a point (820 → 460); `ceiling_band` blocks
> mirror as intervals, sorted by x0. Full rect lists in the rules
> below and in DESIGN-SPEC rev. 3 §6/§7/§10 (D24-1…D24-10). No
> other door's rules change.
>
> Door 25 amendments (11 Dec 2026, DESIGN-SPEC rev. 3.1 §6/§7/§10,
> implementation lane + fix round — no version bump, schema stays v5:
> four new platform kinds + new OPTIONAL fields on `dashed` and
> `solid`, all scoped to L121–L125, following the spring/warp/scale/
> drop_bar/pillar_retract/soko/bomb/bullet v5 precedent of adding
> door-scoped kinds without a bump): new platform kind `moving_gap`
> (L123 — a floor band with a sliding gap: fields `band` [0,482,1280,
> 238], `gap_w` 48, `gap_x0` 40 (gap interval [40,88]), `speed` +84 px/s,
> `reset_on_death` true; the band is solid except the gap [gap_x,
> gap_x+gap_w]; gap_x advances at `speed` from `gap_x0`); new platform
> kind `sliding_door` (L124 — a door platform with a hero-x trigger:
> fields `rest_rect` [1196,474,36,54], `moved_rect` [622,474,36,54],
> `speed` 240 px/s, `trigger_x` 1100, `trigger_delay` 0.44 s,
> `reset_on_death` true; enterable at either rect; win test is
> OVERLAP-based, not centre-containment, D25-16 — DISTINCT from the
> D21 L104 and D22 L110 LEVEL-level `sliding_door` fields); new
> platform kind `popup_block` (L125 — a solid block that pops up:
> fields `rest_rect`, `pop_h` 48, `hold_time` ~0.2 s, `sink_time`
> ~0.17 s, `trigger` (`hero_on_platform:<id>` or `hero_x:<x>`),
> `trigger_delay` ~0.44 s; while up it is solid and can shove the
> hero); new platform kind `pit_segment` (L124 — a solid segment of a
> bar that slides away to open a pit: fields `rest_rect` [660,532,48,
> 42], `slide_dx` +48, `slide_out_s` ~0.13, `return_s` ~1.15,
> `trigger` {`kind` `"hero_falling_in_shaft"`, `shaft_x` [660,708],
> `feet_min` 430}); new OPTIONAL `dashed` fields `reset_on_respawn`
> (L125 — blink phase restarts at ON at spawn/respawn) and
> `first_on_time` (6.50 s, first cycle only; `on_time` 2.67 s after;
> `period` 13.0 s is a MODEL guess with no supporting data point —
> the validator MUST NOT require a second ON at period, D25-10);
> new OPTIONAL `one_way` field on `solid` (L122 walk bands only —
> collides from above only, like `dash_row`; combined with
> `"draw": false` the band is collision-only); `launch_rise` 104 on
> L123/L125 (existing per-level field; the 96 px super-launch from
> the y482 band / middle y192 row to the door-block top — fix round
> D25-DATA-17 — must NOT co-occur with `variable_jump` /
> `jump_velocity`); `moving` + `sweep_dir` −1 on the L121 bar segment
> (fires on hero-x ≤ `trigger_x` 700 instead of ≥; scoped to L121,
> D25-8); palette 68 (bg "#C5815F", platform "#2331A0", trap
> "#2331A0"); L122 swaps bg/platform (bg blue, platforms tan).
> L122 door-gap split (fix round D25-DATA-18): the right block is
> solid [1184,484,50,90] plus a visual 6 px sliver [1142,484,6,90],
> leaving a 36 px door gap — the door rect [1148,522,1184,576] no
> longer overlaps any solid, so the D25_DOOR_BLOCK_EXEMPT L122
> entries were removed. Plus the named D25 exemptions — D25-1 L122
> walk-band law (tan masses are `visual`; walk surfaces are thin
> collision-only one-way bands at the masses' BOTTOM edges); D25-2
> L123 band solidity UNPROVEN (hero never lands on it); D25-3 L124
> bottom bar SOLID incl. the pit segment (closed while he runs on
> it); D25-4 L124 wall teeth visual only (lethality unproven);
> D25-5 L125 popup rest = DOWN; D25-6 L122 spike rects T1/T2
> MEASURED, F1/F2/S7 MODEL (kill-pinned); D25-7 L123 pit stepping
> residual; D25-8 L121 teeth trigger MODEL; D25-9 L124 wall/door
> trigger MODEL; D25-10 L125 dashed reset MODEL; D25-11 rule-2 w≥48
> (L122 visual columns 44w, all dash-row segments, L124 central bar
> + spawn square 44w, L125 door block + squares 44w, L122 spike
> strips h10, L121 teeth 14w); D25-12 rule-7 grounding seeds (63
> entries — every non-visual, non-dash_row D25 platform floats by
> design; rooms have no floor slab); D25-13 rule-8 keep-out (L122
> columns y0, L124 central bar + walls y0, L125 door frame y88);
> D25-14 L125 door base y142 (2 px below the 144 minimum) + frame
> top y88; D25-15 missing rects shipped (L122 ground solid
> draw:false [0,580,1280,16]; L124 wall rest rects; L124 pit-segment
> rest rect); D25-16 L124 overlap win test; D25-17 L124 star window
> (~2–3 s between door trigger and right-wall close); rule-5 graph
> skip for all five levels (reachability proven by autopilot +
> crossing probe); rule-2 landing-minimum exemptions (63 dash-row /
> narrow-structural rects); rule-12 strip-cap / spawn-inside /
> hazard-solid-overlap / side-frame exemptions as named in
> check_levels.py D25_*. Data conventions: §6 rects are 720-space;
> L122 tan masses ship as `visual`, walkable surfaces as separate
> thin `solid` one-way bands; L123 pits are floor gaps only via the
> moving gap (no `floor_pit` kind); stars L121 `fall`, L122 `walk`,
> L123 `jump`, L124 `walk`, L125 `jump` (new `fall` + `jump` methods
> in verify_stars.py). Nightmare (§7): mirror every new field
> (x-flip); hero run speed stays FROZEN 243 px/s; `moving_gap`
> interval [40,88] → [1192,1240], speed ×1.54, direction reversed;
> `pit_segment` rest → [572,532,48,42], slide_dx −48, shaft_x →
> [572,620]; `sliding_door` / `popup_block` rects mirror; `dashed`
> period/on_time/first_on_time UNSCALED (timing, not speed);
> trigger cx mirrors as a point. Full rect lists in the rules below
> and in DESIGN-SPEC rev. 3.1 §6/§7/§10 (D25-1…D25-17). No other
> door's rules change.
>
> Door 26 amendments (11 Dec 2026, DESIGN-SPEC rev. 3 §6/§7/§10,
> implementation lane + fix round — no version bump, schema stays v5:
> new level-level field + three new hazard kinds + new OPTIONAL
> fields on `spikes`, all scoped to L126–L130, following the
> spring/warp/scale/drop_bar/pillar_retract/soko/bomb/bullet v5
> precedent of adding door-scoped kinds without a bump): new
> level-level field `invert: true` (L126–L130 ONLY, never
> co-occurring with `gravity_flip` — permanent inverted gravity for
> the whole level: hero sprite flipped, contact point at the TOP of
> the bbox, jump launches downward, inverted gravity pulls back up,
> doors inverted (flat top, rounded bottom); D26-12 jump exception
> scoped to `invert` levels only, frozen physics unchanged elsewhere:
> rise 64–70 px, airtime 0.43–0.47 s, horizontal travel 103–116 px);
> new hazard kind `fleeing_door` (L126 — fields `dwells` (two rects
> [1148,434,36,54] / [92,434,36,54]), `flee_trigger_dist_px` 103,
> `flee_speed_out_px_s` 510, `flee_speed_in_px_s` 350,
> `hidden_dwell_s` 0.9, `wrap` true, `reset_on_death` true; slides
> ~510 px/s out, ~0.9 s hidden off-screen, ~350 px/s in, 1.37 s
> total; flees AWAY from the hero; teleports home on death; the win
> enters it at the dwell end); new hazard kind `slot_door` (L129 —
> fields `slots` (five rects 862/718/574/382/334, y338), `step_trigger`
> {`kind` `"hero_cx_near_rect_edge"`, `edge` `"right"`, `dist_px` 60},
> `slide_speed_px_s` 533, `reset_on_death` true; L130 — fields
> `slots` (two rects [1196,146] / [1100,146]), `step_trigger`
> {`kind` `"hero_rise_off_bar3"`, `edge` `"left"`, `dist_px` 45},
> `slide_speed_px_s` 320, `reset_on_death` true; constant-speed
> slides; the leftmost / slid slot is enterable; teleports to the
> first slot on death); new hazard kind `warp_zone` (L130 — fields
> `trigger_y` 144, `exits` [(396,584)/(732,582)/(1068,588)],
> `duration_s` 0.7, `marker` `"spiral"`; rising above the pillar
> line (feet < 144) teleports the hero to the nearest bar exit —
> entry x <380 → 396, 380–820 → 732, >820 → 1068 (MODEL boundaries);
> invisible ~0.7 s; a spiral marker (~40 px, platform purple)
> persists at the entry); new OPTIONAL `spikes` field `popup`
> (L127/L128 pop-up teeth: `mode` `"proximity"` (L127 — fields
> `trigger_dist_px` 100, `on_time_s` 2.0; pops on ENTERING the zone,
> retracts after ~2 s, re-arms on leaving; MODEL trigger/timing) or
> `"periodic"` (L128 — fields `period_s` 3.75, `on_time_s` 1.5,
> `phase_s` 0.0 / 1.9, NOT synchronised)); gaps-only bar segments
> (L126, D24 pit precedent — the three gaps A [276,326] / B [660,758]
> / C [852,902] are DERIVED from the four shipped segments, no `gap`
> kind); palette 69 (bg "#A56441", platform "#3A0D97", trap "#3A0D97",
> door "#C4C3C6"); L127 swaps bg/platform via the shipped field
> `invert_palette: true` (D25 L122 / D16 L076 precedent — NOT
> `palette_swap`; scope extended to L127 in level_data.gd +
> check_levels.py, fix round). L127 brown mass ships as 7 visual
> bars (NOT one rect) + 4 walk bands 16 px `"draw": false` (mass-top
> split at x860–896); L127 walk surfaces stay plain `solid` (Godot
> `one_way_collision` is absolute screen-space and is WRONG for
> invert in both directions — probed 11 Dec 2026). Plus the named
> D26 exemptions — D26-1 L127 teeth seat (teeth sit on 16 px bands,
> not 48 px platforms); D26-2 L128/L129 density (single-bar levels);
> D26-3 L127 bottom-teeth spawn zone (teeth retracted at load);
> D26-4 L127 teeth / L128 capsule/tooth/strips teeth-seat; D26-5
> all five doors hang in mid-air (inverted doors, no ground under
> them); D26-6 L130 pillars (w42–44) bounds-exempt; D26-7 L130 right
> block door-block-exempt; D26-8 L128 top bars + L130 y52 rects
> keep-out; D26-9 grounding seeds (19 non-visual D26 solids);
> D26-10 L127 teeth-vs-band hazard/solid overlap; D26-11 rule-5
> graph skip for all five levels (reachability proven by autopilot +
> crossing probe); D26-12 the invert jump exception (see above).
> Stars L126 `jump`, L127 `rise`, L128 `walk`, L129 `jump`, L130
> `rise` (new `rise` method + D26 `jump`/`rise` collectors in
> verify_stars.py). Nightmare (§5): mirror every new field (x-flip);
> hero run speed stays FROZEN 243 px/s; flee speeds ×1.54 (510→785.4,
> 350→539.0), hidden dwell UNSCALED; slot slide speeds ×1.54
> (533→820.8, 320→492.8), step-trigger edge flips (right↔left);
> L129 slots mirror to white left-x 384/528/672/864/912 (white is
> 32 px, not 36); L130 home 1196→48, slid 1100→144; warp exits
> mirror to 884/548/212, trigger_y/duration UNSCALED; L128 teeth
> period/on-time/phase ×0.65 (3.75→2.4375, 1.5→0.975, 1.9→1.235),
> L127 proximity teeth UNSCALED; gap-slide durations ×0.65;
> D26 jump exception mode-invariant UNSCALED. Full rect lists in the
> rules below and in DESIGN-SPEC rev. 3 §6/§7/§10 (D26-1…D26-12).
> No other door's rules change.
>
> Door 27 amendments (12 Dec 2026, DESIGN-SPEC rev. 3 §6/§7/§10,
> implementation lane — no version bump, schema stays v5: four new
> platform kinds + two new hazard kinds + one new level-level
> field, all scoped to L131–L135, following the
> spring/warp/scale/drop_bar/pillar_retract/soko/bomb/bullet/
> invert v5 precedent of adding door-scoped kinds without a
> bump): new level-level field `run_speed` (L132 ONLY, 630 —
> D27-12 jump/run exception scoped to L131–L135: `jump_velocity`
> −650 on all five levels, `run_speed` 630 on L132 only, other
> levels omit it and keep the frozen 243; frozen physics
> unchanged elsewhere; measured envelope rise 64–76 px, airtime
> 0.37–0.50 s, stance-to-stance travel ≤360 px, airborne travel
> 264–288 px; the shipped pair matches rise + landing zones,
> airtime 0.42 s inside the measured range); new platform kind
> `beat_row` (L133 dashed rows — fields `row_y`, `dashes` (four
> rects [x,y,w,h], row-3 dash 1 double-width 84 px), `on_rect`,
> `period_s` 2.40, `on_s` 1.20, `off_s` 1.20, `phase_s` −0.28,
> `first_on_partial_s` 0.90; level-clocked blink, ON iff
> fmod(level_t − phase_s, period_s) < on_s; dashes always solid,
> gap-fills blink; the clock does NOT restart at spawn/respawn);
> new platform kind `blink_segment` (L132 — rect [710,434,98,46],
> fields `trigger` {`kind` `"hero_cx_on_bar"`, `bar` `"C"`,
> `cx` 610, `tolerance_px` 25}, `reset_on_death` true; ON by
> default, OFF when the hero on bar C reaches cx ≥ 610, back ON
> at respawn; bar C ships split around it — [0,434,710,46] +
> segment + [808,434,286,46] + [1192,434,88,46], ON union =
> the §6 measured bbox — and the left+mid bar-C solids
> ([0,434,710,46] + [808,434,286,46], the pieces the D-gap arc
> passes under) carry `one_way: true`; the right piece
> [1192,434,88,46] is solid (build deviation, corrected cycle 2
> per Skeptic MED-1: the official D-gap arc apexes at head y240
> vs C bottom y239 in 360 — it touches the underside line, it
> does not overlap it; the 7 px interference is shipped-only,
> hero 39 + rise 68 = 107 > the 100 px C-underside-to-D
> clearance under the pinned `jump_velocity` −650. Solid C
> breaks the official D-gap route, not the level — instant air
> control + run 630 allows dropping through the OFF segment gap
> onto D-left, bypassing the D jump. `one_way` on left+mid
> restores the official route; narrowing it off the right piece
> also removes D→C backtrack jumps the official clearance
> forbids); new platform
> kind `slide_bump` (L134 bump 1 — fields `home_rect`
> [520,192,46,48], `slid_rect` [472,192,46,48], `slide_s` 0.13,
> `slide_speed_px_s` 370, `trigger` {`kind` `"hero_jump_toward"`,
> `dir` −1}, `reset_on_death` true; slides 48 px left in 0.13 s
> when the hero jumps toward it from the right, home on
> death/respawn); new platform kind `pulse_bar` (L134 bar tops
> — fields `bar` rect, `rise_px` 10, `period_s` 2.40, `hi_s`
> 1.20, `lo_s` 1.20, `phase_s` 0.83; level-clocked, top rises
> 10 px in HI; a timing cue, not a gate, D27-5); new hazard
> kind `rolling_saw` (L131 — rect [1032,337,186,186], fields
> `diameter_px` 186, `centre_y` 430, `speed_px_s` [160,116],
> `speed_change_lc` 22.0, `dir` −1, `trigger` {`kind`
> `"hero_cx_on_band"`, `band_y` 530, `cx` 800, `arming_lag_s`
> 0.95}, `reset_on_death` true; rolls left on the bottom walk
> band, decelerating 160→116 px/s at lc 22.0; trigger + lag are
> one-sample MODEL, D27-9/DATA-2); new hazard kind `rain_burst`
> (L135 — rect [0,0,1280,44] emitter band, fields
> `fall_speed_px_s` 116, `sweep_speed_px_s` 180, `sweep_dir` 1,
> `drop_w` 34, `drop_h` 44, `drop_spacing_px` 48, `emission_s`
> 0.41, `burst_s` 4.77, `burst_s_long` [7.63,7.13],
> `long_burst_lc` [53.17,130.47], `trigger` {`kind`
> `"on_respawn"`, `delay_s` [0.27,1.0]}; drops lethal on contact
> by MODEL, D27-6/DATA-9 — 0 official deaths attributable to a
> drop hit; shipped trigger reproduces the attempt-opening
> burst, final ~3.4 s dry where the official won wet, D27-15);
> palette 70 (bg "#AE5B63", platform "#3A1575", trap "#2A0E55",
> door "#C4C3C6"); L131 swaps bg/platform via the shipped field
> `invert_palette: true` (D25 L122 / D26 L127 precedent; scope
> extended to L131 in level_data.gd + check_levels.py). L131
> masses ship `visual` + three thin `solid` walk bands
> `"draw": false` (lip/main/bottom, D27-1; bridge drop passes
> through the visual bridge); teeth visual only (D27-2). Plus
> the named D27 exemptions — density waivers (L132 both, L131/
> L134 core-middle: edge-touching bars / single wide rect /
> 46 px bumps); no-hazard levels L132/L133/L134 (threats live
> in platforms); L131 teeth bounds (h14), door-block (door sunk
> 4 px into the bottom band) and spawn-inside (L132 spawn 2 px
> inside bar A); L135 rain emitter-band keep-out; grounding
> seeds (45 non-visual D27 platforms, normal form); rule-5
> graph skip for all five levels (reachability proven by
> autopilot + crossing probe); D27-13 L133 door platform
> floats (rule-7 grounding seed); D27-14 L133 door base 2 px
> bracket; D27-16 L131 star on the visual mass face; D27-18
> L131 spawn 2 px below the lip-band bottom. Stars L131–L135
> all `walk` (D27 collectors in verify_stars.py). Nightmare
> (§5): mirror every new field (x-flip); speeds ×1.54 (saw
> [160,116]→[246.4,178.6], slide 370→569.8, rain fall
> 116→178.6, sweep 180→277.2), cycle times ×0.65 (beat/pulse
> period 2.40→1.56, on/off/hi/lo 1.20→0.78, phase −0.28→−0.182
> / 0.83→0.5395, slide_s 0.13→0.0845; saw speed_change_lc
> scales as an interval from onset lc 20.15 → 21.3525);
> trigger-slaved durations UNSCALED (arming lag, first ON
> partial, rain emission/burst/long-burst clocks + respawn
> delay); directions flip (saw dir, slide trigger dir, rain
> sweep_dir); trigger cx mirrors as a point (saw 800→480,
> segment 610→670); D27-12 pair (`jump_velocity` −650,
> `run_speed` 630) mode-invariant UNSCALED. Full rect lists in
> DESIGN-SPEC rev. 3 §6/§7/§10 (D27-1…D27-18). No other door's
> rules change.

> Door 28 amendments (12 Dec 2026, DESIGN-SPEC rev. 4+C1–C4
> §6/§7/§10, implementation lane cycle 1 — no version bump,
> schema stays v5, all scoped to L136–L140): template
> `"jetpack"`; level field `jetpack` {enabled, fly_speed 180,
> thrust_accel 4000, gravity 2000, max_rise 320, max_fall 270}
> (D28-12 scoped envelope; grounded run stays frozen 243, no
> jump impulse; never co-occurs flap/invert/gravity_flip/
> controls_inverted/invert_palette); palette 71 (bg "#C45A43",
> platform/trap "#4D0D6B", door "#C4C3C6"); door panel 34x40
> bottom-aligned, frame draw_w 48, trigger = schema rect;
> door_motion kinds `slide_in` (L136/L139, absent until
> trigger), `swap` (L138), `reveal_descend` (L140 T8); new
> platform kinds `descending_pillar` (L137), `tab_square`
> (L139); new hazard kinds `jetpack_teeth_station` (L136),
> `circuit_saw` (L138, r116), `homing_block` (L139); spikes
> gain optional `pitch_px` 16; level field `phase_room`
> (L140 ONLY: states T1–T8, trigger/hysteresis/subtrigger,
> slide rects, `saw_row` r45, `spike_bar_pair` base tops
> 80/cap150→296/488 spacing 192, `door_block_spawner`,
> `column_spawner`, `shaft_saw` r90; non-active geometry
> absent/non-colliding). Cycle 2 T6 ruling (12 Dec 2026,
> door28/design-review/T6-RULING.md, superseding rev.4+C for
> L140 T6 only; DATA-16 closed as model error): T6 trigger
> cx<=100 & cy<=470 (NM cx>=1180, same cy); ONE teeth column
> x88-132 (NM x1148-1192, no right column in normal),
> `column_spawner` {x, block_w 44, block_h 32, period 48,
> waist_h 16, core_w 10, phase_from_bar1_top 56, pop_in
> {kind, cx 1040, cy_min 330, cy_max 440, requires_state T5},
> pop_out_cy 400, start_state T3, until_state T6,
> pan_with_state T5, solid, teeth_lethal} -- blocks+core
> solid, side-teeth lethal bands x88-100/x120-132 at waists,
> permanent segment below bar 2, between-bars segment pops
> in at cx<=1040 leftward (NM cx>=240 rightward) and out at
> cy>=400, static vs bars (pan/bob/exit), no descent/wrap;
> bar/column/door-block exit_speed 210 (NM 323, no cap);
> mass/floor slide 1.0 s LINEAR (NM 0.65); upper door-block
> rides to `ride_to_rect` [616,420,44,60] (NM [620,420,44,60])
> and sinks out at T7. Old column fields (xs/stack_spacing/
> descend_speed/wrap_top_y) are hard errors in both
> validators; exit_speed/ride_to_rect/pop law pinned.
> Stars L136–L140 method `jetpack`. Nightmare (§5): mirror
> x→1280−x incl. triggers/zones/centres/hysteresis; slide
> durations/dwells/timeouts/taus/periods ×0.65, constant
> speeds ×1.54, jetpack envelope UNSCALED; single application
> only. Named exemptions D28-1/3/4/5/6/7/8/9/12 in
> level_data.gd + check_levels.py. Cycle 3 (12 Dec 2026,
> door28/design-review/CYCLE3-RULING.md): L137 grille channel
> is the coordinator-ACCEPTED forced deviation (solid slots
> seal the pocket; DATA-5 wording corrected: visual grille
> with a collision-open entry channel at door height, not a
> solid slot crossing), carve minimised to pocket
> [1192,192,48,50] + slots y192 h50 (official slot band);
> L138 circuit_saw dwells [1.5,2.5,0.0,1.5] (bottom-left
> dwell MODEL/DATA-7b, NM x0.65); L139 tab_dir0 sq1 "up",
> sq2-sq5 "none" (plain at spawn, tab flush inside until
> trigger rotates it out); door win only in "present"
> (settled) -- sliding/revealing/swapping drawn visual-only,
> not winnable; T6 cx pinned in both validators by an
> EXTERNAL orientation pin (narrow fix round cycle 2,
> Skeptic H2; cycle-1 context votes were self-referential):
> checker + GD validate_level default pin NORMAL shipped
> form only (column x88 / T3 left zone / T5 cx_ge=1180 /
> T6 cx_le=100) — a hybrid (all context votes flipped + T6)
> or a full mirror phase_room in a normal level rejects in
> both; mirror form (column x1148 / T3 right / T5 cx_le=100
> / T6 cx_ge=1180) accepts ONLY via the explicit
> orientation="mirror" argument, routed in GD from game.gd's
> nightmare entry (the one validate call seeing a mirrored
> dict; the checker never legitimately sees one, so mirror
> phase_room in shipped data is an error there); cy_max=470; T6 overlap probe replaced by
> G-T6-4 pocket-clearance (cx86 cy364 both modes, clearance
> >=25 px, no lethality easing); NM converge_s 0.46 (half-up)
> and T1 constant-speed slide duration derived from
> distance/speed (NM 552/169=3.27, speed 169). Spec text "221 levels" is
> a typo: L136–L140 replace placeholders, total stays 216.
> Cycle-1 T6 blocker closed by the ruling above (model
> error, not DATA-16 infeasibility).
> No other door's rules change.

> Door 28 MODEL ROUND amendments (13 Dec 2026, DESIGN-SPEC
> rev. 5 = rev. 6 addendum + Skeptic corrections C1-C6;
> supersedes the rev. 4 / T6-ruling / cycle-3 text above
> where they conflict; schema stays v5, L136-L140 only):
> L137 new kinds `spawn_block` {rect [92,244,40,44],
> shrink_s 0.33} (solid until hero leaves, shrinks to
> centre, never returns) and `grille` {bars 5 rects
> y192 h50, vanish_lc per-bar [15.47,11.47,8.97,6.17,4.57]
> right-to-left, shrink_s 0.15} (timed MODEL; pocket
> [1096,192,144,50]; the cycle-3 forced channel is
> CLOSED); pillar x616 w44 bump_protrude 4; floor teeth
> pitch_px 16 + teeth_phase_px 6 (global grid). L139
> tab_square cores 44x44 x232/424/616/808/1000, fields
> tab_dir [up,right,left,down,right], tab_settled_ext
> [8,8,16,4,8], tab_peak_ext [20,16,16,16,20],
> tab_peak_hold_s 2.0, tab_anim_in_s 0.15,
> tab_anim_out_s 0.1, tab_trigger_cx sq2-5
> [240,500,530,795] (sq1 none, starts at peak);
> homing_block grow_ac 3.7, detach_ac 4.4, detach_pos
> [96,265], initial_velocity [80,0], speed 128,
> turn_deg_s 90, accel_px_s2 150, remnant_s 0.4,
> remnant_delay_s 0.3. L140 phase_room gains `pan`
> {centre_cy 364, k_per_s 3.5, vmax_px_s 220,
> clamp_min -300, clamp_max 180} (continuous-follow;
> world geometry static, container offset pan_y; NM
> k 5.39 / vmax 339, centre/clamp unscaled); wide
> cross-bar DELETED (T2 subtrigger set {converge} only,
> requires_subtrigger hard error); saw_row r45
> visual_r 44 hole_r 10, dwell_cy 210, rest_cy
> 548/952, no bob fields; spike_bar_pair C1 profile
> bar rects [136,304,1144,44]/[0,496,1140,44],
> teeth_depth 12, shade_depth 4 (visual non-lethal),
> slide_in_s 0.5, exit_speed 210 (descend/bob/pan
> fields hard errors); door_block_spawner static
> centres [172,704], drop_in_s 2.0, ride_to_rect
> [616,420,44,60]; column_spawner zigzag {x 88,
> phase_top 352, below_trigger cx840 lane below,
> between_trigger cx1080 lane between, slide_s 0.35,
> slide_start_left -44, dwell_s 2.53}; new
> trio_spawner {speed 360, spawn_cx 160, trigger_cx
> 1040, block 40x28, spacing 48, below_cys
> [564,612,660], between_cys [374,422], despawn_cx
> 1208}; T6 trigger cx_le 128 cy_max 470 (NM cx_ge
> 1152), slide delay_s 0.55 duration_s 0.55
> floor_duration_s 0.35 ease_out; T7 slide 0.7 s,
> ledges h40, shaft_saw r90 visual_r 90 hole_r 18
> cx638 start652 rise150 stop492. Validators pin all
> of the above identically (GD + Python); deleted
> fields are hard errors. Nightmare: speeds x1.54,
> durations x0.65 (2dp half-away), geometry mirrored,
> single application.

> Door 28 MODEL ROUND 2 amendments (13 Dec 2026,
> DESIGN-SPEC rev. 8 = rev. 7 addendum + Skeptic
> H1-H3/M1-M4/LOW; supersedes model-round text above where
> they conflict; schema stays v5, L138-L140 only): L138
> circuit_saw gains `serr` 0.96. L139 tab_square gains
> `core_inset_left` 4 (NM `core_inset_right` 4; flush
> else, tab bases pinned to full core edges, builder
> duplicates dict before collision-only draw:false --
> `draw` in shipped tab data is a hard error),
> `core_expand_t` [4.03,0.0,4.03,0.53,4.03] level-clock
> UNSCALED in NM (sq2 measured already-expanded),
> sq2-5 `tab_settle_cx` [446,638,830,1022] (NM mirrored)
> + `tab_settle_delay_s` 0.20 (NM 0.13), centre-pass
> settle; sq1 timed `tab_peak_hold_s` 2.0 MODEL only;
> sq3 settled/peak ext 16/16. homing_block gains
> `tower_rect` [40,244,44,48] (NM [1196,244,44,48],
> height-only grow/remnant), `grow_s` 0.3, grow_ac 3.8,
> remnant_delay_s 0.37, remnant_s 0.33. L140 pan gains
> `freeze_until` "T1" (pan 0 in S0, NM same); saw_row
> visual_r 44 + `serr` 0.98, row2 rest_cy 956;
> shaft_saw `serr` 0.96; spike_bar_pair exit_speed 232
> (NM 357); trio despawn_cx 1264 (NM 16); T6 slide
> delay_s 0.70 duration_s 0.48 floor_duration_s 0.35
> (NM exact x0.65: 0.455/0.312/0.2275); column waist
> side-teeth shade colour (core only platform colour,
> lethal bands unchanged); floor/teeth absent until
> floor slide starts; exiting bar despawns below floor
> bottom 624. Validators pin all of the above
> identically normal+mirror (GD + Python); single-flip
> mutants incl. absence reject; NM twin byte-identical.
> G5 remainder after 3 cycles is recorded in
> model-round-2/implementation/REPORT.md (NOT DONE).
>
> Door 28 MODEL ROUND 3 amendments (13 Dec 2026,
> DESIGN-SPEC rev. 9 = rev. 9 addendum + Skeptic
> corrections 1-8; supersedes model-round-2 text above
> where they conflict; schema stays v5, L140 only):
> saw_row centres +2 (row1 [256,352,448,544,640,736,
> 832,928,1024], row2 [88,184,280,376,904,1000,1096,
> 1192], converge [303,399,495,591,687,783,879,975];
> NM converge [305,401,497,593,689,785,881,977]),
> visual_r 45, hole_r 9 (serr 0.98, lethal r45).
> trio_spawner gains REQUIRED `between_speed` 450
> (NM 693; below speed 360 / NM 554 stands; absence
> is a hard error, runtime has no fallback). Column
> segments both carry a bottom ledge (between y448,
> below y688, h48, solid; NM mirrored). Spike-bar
> cores draw as layer rect items before teeth/shade
> (nodes draw:false, solid remains; render-sync law).
> T6 slide order pinned [left mass, right mass, fill,
> floor]: fill from [564,-44,146,44] to
> [564,100,146,44] (NM [570,-44,146,44] /
> [570,100,146,44]), platforms [left, right, fill,
> floor, doorblock 616,420]; fill solid only once
> its slide starts (u>0). Validators pin all of the
> above identically normal+mirror (GD + Python),
> incl. D28 slide OOB fill rects; single-flip
> mutants incl. absence reject; NM twin
> byte-identical.
>
> Door 28 RECHECK FIX ROUND 1 amendments (13 Dec 2026,
> DESIGN-SPEC rev. 10 §16; supersedes above where they
> conflict; schema stays v5, L136/L139/L140 only):
> `slide_in` door_motion gains REQUIRED `start_cx`
> (offscreen entry: L136 1297 linear speed_px_s 154;
> L139 -17 with `slide_s` 0.33 + `easing` "ease_in_out"
> and NO speed_px_s — exactly one motion form, hard
> error otherwise). NM: start_cx mirrored (1280-x),
> speed x1.54 (237) or slide_s x0.65 (0.21). Shaft saw
> visual_r 65 hole_r 17 (lethal r90 unchanged; NM same
> 65/17 cx642). Validators pin all of the above
> identically normal+mirror (GD + Python, incl. NM
> L136/L139 door pins); single-flip mutants incl.
> shaft visual/hole + door start/slide reject; NM twin
> byte-identical.

> Door 29 amendments (14 Dec 2026, DESIGN-SPEC rev. 2.3
> §6/§7/§10; schema stays v5, L141–L145 only): template
> `"sharp"`, palette 72 (bg #8C6454, platform/trap #34013D,
> door #C4C3C6). New hazard kind `sharp_carrier`, one per
> level, `mode` ∈ {cluster_slide (L141), pyramid (L142),
> chasing_spike (L143), corridor_saw (L144), homing_column
> (L145)} with the §10 per-mode field sets/values pinned
> exactly by both validators (unknown mode/field = hard
> error; carrier elsewhere = hard error). `dashed` gains
> L145-only scoped fields `sharp_group`
> (bottom|mid|top), `sharp_dash_colour` "#325376",
> `sharp_persist_band_px` 12, `sharp_activation_latch` true,
> `sharp_latch_transit_feet` "entry_pad",
> `sharp_latch_rearm` "on_activation" — cycle-less form,
> disjoint from Door-15 `frame_ledges` (no period/phase/
> on_time, no revert timer; solid iff group purple, latch +
> height-gated persistence per spec §2.5). `warp` scope
> extends Door-8 → L145 only, subtype `static` only,
> `exit_x`/`exit_y`/`reset` "on_respawn", pads 40×40,
> transit runtime-fixed ~0.78 s UNSCALED in nightmare; UR
> pad scoped `sharp_slide_to_x`/`sharp_slide_trigger`
> ("tr_exit_right", mirror "tr_exit_left"). `falling`
> L144 bar-4 segment gains scoped `sharp_trigger_cx` /
> `sharp_corridor` 4. Carve-outs D29-1…D29-9 per spec §7
> (exact rects only). Stars L141–L145 method `sharp`.
> Nightmare (§5): mirror x→1280−x, trigger kinds flip
> (pyramid trigger_cx_le→trigger_cx_ge), speeds ×1.54,
> durations ×0.65, chase door-side capped 265, bottom
> fill threshold mirrors to station_x−122, trail station
> line mirrors to the right edge; single application,
> validators pin normal+mirror, twin byte-identical.
> DATA-8 implementation deviations (named, REPORT/G12):
> corridor-saw `entry_head_start` 620 (spec 560; measured
> entry 580–660; 620 is the measured-entry value, not
> proven forced -- fix-round1),
> `bottom_sweep_speed` 300 (spec sweep 600 everywhere;
> official bottom saw moves 150 px/s in the 640-wide
> video in both attempts, 600 there catches the hero
> before the door), nightmare corridor sweep capped 660
> (spec 924, fallback 840; both catch before the gap),
> nightmare bottom sweep 462 (= 300 × 1.54). Column
> `teeth_pitch` is 16 (measured, official pitch 8 at
> 360-space; spec §10 text "12" was wrong -- fix-round1).
> L142 sunk climb uses a data-pinned boarding assist
> (`boarding_assist` in L142 carrier, validators exact
> normal+mirror) — the named D29 physics exception
> (DATA-14 as amended fix-round3): edge-trigger at every
> tier in sunk/rise (cx ≤ left+12 or cx ≥ right−20, cx
> tolerance ±8, feet band top−10..top+14, clamp ±32,
> centre on the 44-wide top tier), RISING ONLY (vy<0,
> `rising_only` true; falling heroes are never assisted —
> slow fall onto a corner tooth kills, fall beside an
> edge drops unassisted), landing zeroes velocity,
> corner-tooth contact is NOT rescued in any phase
> (teeth lethal in sunk/rise, spec G7). Needed because
> the 62 px first sunk step exceeds frozen rise 57 and
> no frozen arc threads the 5 px tooth-clear centre
> window cx 635.5–640.5 (fix-round3 addendum).

> Door 30 amendments (15 Dec 2026, DESIGN-SPEC rev. 2.4
> §6/§7/§10 + Skeptic recheck3 corrections; schema stays
> v5, L146–L150 only): template `"escape"`, palette 73
> (bg #933D4A, platform/trap #15062E, door #C3C3C3),
> dashed blue #3B4F78, eyes #750004. New hazard kind
> `escape_carrier`, one per level, `mode` ∈ {rung_climb
> (L146), ball_row (L147), diamond_fall (L148), dot_face
> (L149), staircase (L150)} with the §10 per-mode field
> sets/values pinned exactly by both validators normal +
> mirror (unknown mode/field = hard error; carrier
> elsewhere = hard error; per-pin mutants all killed).
> L146 push block 206 (contact-lock carry; jump-off
> airborne vx = input×243), feet-only proximity dashed
> (`escape_prox_feet` 12, `escape_dash_colour` "#3B4F78",
> `escape_one_way` true; cycle-less, disjoint from
> `frame_ledges`), exit fill slide 0.33 s. L147 balls
> Ø96 parabola_bounce period 2.0 offsets [.5,0,.5,0,.5].
> L148 diamond homing from ac=0 speed 110 turn 180
> lethal r20, spawn block visual-only sinking ac
> 0.13–0.50 (sink profile approximate/keyframed MODEL,
> Skeptic L1); driver route is the fall-juke with ONE
> latched edge jump cx1090–1093 + grounded sprint
> (Skeptic MED). L149 jetpack scope extends Door-28 →
> L149 only (envelope unchanged, always-on deviation
> named), 52 dots, unlock ≥51 (MODEL bound [0,51],
> locked visual none, panel grey both states), chamber
> bounds cx[20,1260] feet≥78. L150 `invert_palette`
> scope extends → L150 only (bg/platform swap), corridor
> rects = rose union, solids = complement frame (static
> platforms in data are the phase-1 frame for grounding;
> builder builds no L150 platform nodes, d30_layer owns
> per-phase complement collision; the staircase carrier
> is the phase law, no lethal hazard — D30-4 wording),
> phase bases [482,384,240,144,192], ladder proximity
> rungs, transition melt(split_s) 0.53 + absent 1.5 + flash 0.57
> = 2.6 s (rev. 2.4, recheck fix round 1). Carve-outs D30-1…D30-6 per spec §7 (exact
> rects only). Stars L146–L150 method `escape`,
> `star_collect_r` 13. Nightmare (§5): mirror x→1280−x,
> speeds ×1.54 (push 317, diamond 169/277/−277),
> durations/periods ×0.65 (ball period 1.3, fill 0.21,
> transition 1.69), jetpack/proximity/unlock/sink timing
> unscaled; single application, validators pin
> normal+mirror, twin byte-identical. Named carries:
> DATA-1 segment mapping + invented doors L146–L148
> (G5 panel-excluded, IoU cost 0, judged G12), L149 face
> G12 quantitative carry (count 49, centre ≤2 px, IoU
> reported), unlock-51 inference, diamond MODEL bounds.
> Fix cycle 2 (Skeptic H1/H2, DESIGN-SPEC rev. 2.3
> addendum): the D30-P2 ledge deviation is DELETED —
> official P2 corridor bottom is 482 (x40–424) → 434
> (x424–806) → 386 (x806–1238), two 48 px steps; §6.5
> P2 rect 1 is [40,384,384,98] (was width 766, a
> transcription error). Push block stops exactly at
> [468,482,62,48] (NM left 750). L146–L148 bumps/tooth
> carry `shape: "mound"` (flat trapezoids, measured);
> P2 claw eye rects/areas re-measured [32,84,196,64]
> 1440 / [432,84,196,64] 1472 (union incl. fragments).

> Door 31 amendments (15 Dec 2026, DESIGN-SPEC rev. 3.1
> §6/§7/§10; schema stays v5, L151–L155 only): template
> `"startup"`, palette 74 (bg #C6CB7B, platform/trap
> #D14E2A, door #C4C6C6). New hazard kind
> `startup_carrier`, one per level, `mode` ∈ {saw_start
> (L151), popup_dots (L152), falling_spring (L153),
> spring_pillars (L154), door_saw (L155)} with the §10
> common + per-mode field sets/values pinned exactly by
> both validators normal + mirror (unknown mode/field =
> hard error; carrier elsewhere = hard error; per-pin
> mutants all killed). Rolling saw Ø200 cy530 lethal r92
> speed 120, L151 trigger cx450 / chunk trigger 446
> (support carved at fire, no ride-down), L152–L155 start
> cx−450 ac=0, saw falls only into gaps ≥120. Popup block
> permanently raised [x,480,44,50], grounded feet530
> trigger zone [x−32,x), delay 0.33 s, teeth pop 0.87 s,
> one-shot latch, no `popup_rise_s` field. Carrier dots
> Ø16 cy502 optional/restored (no `coins` array); carrier
> spring pads bar [cx−8,520,17,4] launch −1100, contact
> `falling_cross520_or_grounded_overlap`. Mound
> [847,507,46,23] trigger 755 + delay 0.43 + rise 0.10;
> slot [1087,530,48,190] trigger 1028, door retreat +48
> slide 0.13 s, void width = dx. Door draw panel_w 34,
> panel 34×40 bottom 530, standard frame suppressed,
> win 36×54; L155 frame border bands, panel over frame.
> Carve-outs D31-1…D31-7 per spec §7 (exact rects only).
> Stars L151–L155 method `startup`, `star_collect_r` 13.
> Nightmare (§5): mirror x→1280−x, speeds ×1.54 pinned
> (saw 185, sinks 924/924), durations ×0.65 pinned (popup
> 0.21/0.57, mound 0.28/0.07, slide 0.08), spring launch
> unscaled, triggers 830/834/252/525, spawn 1160; single
> application, validators pin normal+mirror, twin
> byte-identical. Named carries: DATA-1 segment mapping
> + invented doors L151–L154 (G5 panel-excluded, IoU cost
> 0, judged G12) incl. end-of-segment saw visibility,
> DATA-2/7/13/14 itemised.

> Door 32 amendments (15 Dec 2026, DESIGN-SPEC rev. 4.1
> §6/§7/§10; schema stays v5, L156–L160 only): template
> `"keyrun"`, palette 75 (bg #6C3483 violet, platform/trap
> #F2E3C6 cream, door #1F7A6D teal). DATA-1: five hidden-key
> stages of official Missions Pit4/Coins5/Spring5/Gravity1/
> Wraparound5 mapped L156–L160; exactly one optional key per
> level (28×28 collect rect, never gates the door, persists
> across death/session by house law, hidden in nightmare,
> `keys` array not mirrored; unknown key fields = hard
> error). `KEY_LEVEL_IDS` unchanged (L158 is the Chapter-3
> key level; L156/L157/L159/L160 non-chapter):
> `total_keys_collected` and `celebration_kind` count only
> the chapter-table union deduped by level (11 chapter + 4
> D32 keys must not fire `"keys"`); HUD key bump only for
> chapter-table keys (L158), displayed count reload-stable.
> Proximity-slide amendment (L156 tab + L160 segment only):
> `latch:true` both; tab trigger `{hero_cx_le,270}` any
> feet (no `feet_y`), `collision:"after_latch_disjoint"`
> (shape disabled at home, enabled first frame after latch
> when hero bbox disjoint/touching live rect, reset
> re-disables); segment trigger `{hero_cx_le,1010,
> feet_y:144}` (current frame grounded feet144±2),
> `arm:"after_saw_despawn"`, `reentry:
> "seen_opposite_side_since_arm"` required (absent/wrong =
> rev3 level-test form, hard error); travel 0.3 / return
> 0.07, reset on_respawn. Any amendment field elsewhere
> (incl. L060, tab `feet_y`/`arm`/`reentry`, segment
> `collision`) = hard error both validators; absent fields
> = shipped L060 behaviour byte-identical. New hazard kind
> `keyrun_saw` (L160 only, rect-less): r170 cy−32, one pass
> per attempt, inert+undrawn before trigger/after despawn,
> crossing-event trigger `{cross_cx:800,dir:"left",
> feet_y:144,step_max:16,prev_frame_any_feet:true}` (only
> current frame grounded; level-trigger form hard error
> everywhere; `prev_frame_any_feet` absent/false rejects),
> speed 480 both modes (nightmare unscaled), start_cx 80 /
> despawn_cx 1450, lethal hero-bbox/disc centre ≤177,
> despawn arms the segment (seen=false). Wrap gate ids
> exactly L071–L075 + L160. Carve-outs D32-1…D32-10 per
> spec §7 (exact rects only; grounding seed counts
> 6/17/7/13/13 = 56, both validators enumerate). Stars
> L156–L160 method `keyrun`, `star_collect_r` 13.
> Nightmare (§5): mirror x→1280−x; tab/segment travel
> 0.195 / return 0.0455, collapse sweep 333 unscaled, rack
> 240 + launch 1093 unscaled, gravity rise 900/0.65 =
> 1384.615…, saw speed 480 unscaled (NM saw739 rejects),
> triggers mirrored (tab ge1010, segment ge270, saw
> rightward cross480, despawn −170); validators pin
> normal+mirror exact, twin byte-identical, Doors 1/7/13
> mirrors unchanged. Named carries DATA-1…DATA-10
> itemised in implementation REPORT (five-key mapping +
> source duplication judged G12; tab/saw/segment MODELs;
> key persistence house law; rack phase declared).

> Door 33 amendments (16 Dec 2026, DESIGN-SPEC rev.2 §6/§7/§10
> + §13/§14; schema stays v5, L161–L165 only): template
> `"keyloc"`, palette 76 appended (bg #283618 olive,
> platform/trap #FEFAE0 cream, door #DDA15E amber). DATA-1
> accepted duplication: item 33 replays the same five
> hidden-key stages as Door 32 in the same order; L161–L165
> level dicts = L156–L160 dicts with only id/palette/template/
> variation changed. Exactly one optional key per level
> (never gates door, hidden in nightmare). `KEY_LEVEL_IDS`
> unchanged; D33 keys never advance total/celebration (11
> chapter + 5 D33 must not fire `"keys"`). Door-local counter:
> `KEYLOC_LEVEL_IDS` L161–L165 + `keyloc_keys_collected`
> dedup by level; HUD setup replacement inside the
> persist-and-not-daily/bonus branch only (door-local 0/5→5/5,
> reload-stable, NM shows collected count, persist-off shows
> 0/5 then bump); collect bump iff chapter-key OR keyloc-key.
> Scope extensions: wrap gate exactly L071–L075 + L160 + L165;
> `keyrun_saw` L160+L165 only (saw bg from level palette);
> `key_cover` L157–L159 + L162–L164; proximity amendment tab
> L156/L161, segment L160/L165; `gravity_flip` +L164;
> `win_sweep` +L162; NO_HAZARD D33S1V1..D33S4V1; rule5 +L161;
> dedupe 10 pairs (checker only); graph skip L161–L165.
> Carve-outs D33-1…D33-11 per spec §7 (exact rects only;
> grounding seed counts 6/17/7/13/13 = 56). Stars L161–L165
> method `keyloc` (760,447)/(548,268)/(624,370)/(640,72)/
> (640,502), `star_collect_r` 13. Nightmare (§5): same
> per-kind mirror/scale as D32 counterparts (L162 coins/
> win_sweep mirror special; saw 480 unscaled); validators pin
> normal+mirror exact, twin byte-identical. Named carries
> DATA-1 duplication, DATA-12 rolling discs unmodelled,
> DATA-13 pendant stub, others spec §12.

## Files

- `godot/data/tuning.json` — physics + palette + HUD constants. Physics
  fields and player size were retuned in v3 (see Physics); ALL other
  fields are frozen. The `control_bar` and `door` entries are DEPRECATED:
  they remain present (readers hard-index them in old code) but MUST NOT
  be read by any v3 implementation; grep tripwires prove zero reads.
- `godot/data/levels.json` — the shipped levels. Sole producer: the assembly
  pipeline (generator → checker → autopilot → assembler). The harness and
  the runtime MUST read this exact file. Never hand-edit it.

## Physics (retuned v3 — measured official-game targets)

- Run speed ~243 px/s, CONSTANT. Movement is instant start/stop: full
  speed the frame input applies, dead stop the frame it releases. NO
  acceleration ramp, NO slide.
- Jump is FIXED height (no variable jump): rise ~57px, airtime ~0.4s,
  air distance ~97px. Probe baselines (re-baselined in v3; the v2
  baselines 159.7/276.0/665.1 are SUPERSEDED): rise ~57px (+/-10%), air
  distance ~97px (+/-10%), airtime ~0.4s, run speed ~243 px/s (+/-10%).
  Gravity/terminal velocity are derived by the runtime lane from these
  targets (implied ~2835 px/s^2 / ~600 px/s); measured probes decide.
- Hero collision rect ~15w x 39h (tuning `player` size). The drawn
  silhouette matches the collision rect (feet-aligned). No invisible
  hitbox: draw == collision by construction.
- Fall death: feet y > 760 (FLOOR_Y + 40) = death. Single constant,
  used identically by the runtime and the autopilot (death check +
  planner). There is no other fall threshold.

## Coordinate system

- Viewport 1280x720, landscape, y grows downward.
- Level geometry lives in y 90..720. The FULL screen is the play area:
  there is no reserved control bar. Touch controls overlay the play
  area as transparent outlines (see HUD / controls).
- FLOOR_Y = 720 = `viewport.height`. "Floor" in the grounding rule
  means bottom at y=720. There is no `bar_y` in v3.
- The top 90px (y 0..90) is the HUD band; see rule 8. NO drawn geometry
  may use y < 90.
- `x` 0..1280. All rects use top-left origin: `{x, y, w, h}`.
- `spawn` = player FEET CENTRE at level start. `door` = `{x: centre, y: base}`
  where base is the floor-top the door stands on. Door size is fixed
  (36x54, schema constant — see Door). The door rect must sit on solid
  ground. Trigger rect = drawn rect.

## Top-level file

```json
{"schema_version": 5, "tuning_version": 1, "levels": [ ... ]}
```

`schema_version` and `tuning_version` must match the frozen values or the
runtime/harness must fail fast with an error (never silently load). A v4
file MUST be rejected with the exact error `schema_version must be 5`.

## Level object

| Field | Type | Required | Meaning |
|---|---|---|---|
| `id` | string | yes | Stable ID, e.g. `"L001"`. IDs are assembly-versioned: within one shipped file they are never reused or reordered. Assembly order is frozen archetype-major (see Structure). |
| `palette` | int | yes | Index into `tuning.json` palettes. One palette per archetype group (palette = archetype index, 0-based). Palette alone NEVER makes a level distinct. |
| `spawn` | `{x, y}` | yes | Player feet centre. Must be on/above solid ground with a safe zone: no hazard rect within 40px. Feet y >= 134 (kept conservatively: HUD 90 + hero 39 = 129 minimum; 134 keeps a 5px margin). |
| `door` | `{x, y}` | yes | Door centre/base. Must stand on solid ground with a safe zone: no hazard rect within 40px. Base y >= 174 (kept conservatively: HUD 90 + door 54 = 144 minimum; 174 keeps the door clear of the HUD pip row). |
| `platforms` | array | yes | Solid / special platforms (below). At least the spawn and door ground. |
| `hazards` | array | yes | May be empty only for the first 3 levels in file order (validator rule), PLUS the Door-3 D7-3(a) exception (user decision, 25 Nov 2026: variations D03S1V1–D03S5V1, levels L011–L015, carry no hazards — the official Mission 3 has NO spikes on any stage). The Door-2 B9(a) exception (user decision, 25 Nov 2026) for variation D02S5V1 (level L010) was RESCINDED by the user's F-AUDIT-3 decision of 26 Nov 2026 (01:45 PKT, Q1-Q3: ALL THREE strips approved): the official Mission 2 Stage E DOES have repeating periodic pop-up spike strips — L [144,420,93,14] (5 teeth, on_time 0.5 s), M [530,420,187,14] (10 teeth, on_time 0.7 s), R [914,420,284,14] (15 teeth, on_time 1.0 s), all period 5.4 s, seated on the walk-bar top y434, tips y420 — and L010 now carries all three. The earlier "one-shot triggered strip [140,420,100,14], trigger_x ~800" record is refuted: the strips are repeating, and trigger_x ~800 is refuted (the winning run crosses 800 with no pop). Any other level with empty hazards fails. POLISH P-D1-2 (27 Nov 2026): variations D01S4V1/D01S5V1 (levels L004/L005) also carry no hazards — the official Mission 1 stages D/E have no spikes (the spike_left hazards were deleted from the data). Scoped to those TWO variation ids only. DOOR 5 D7-D6 (27 Nov 2026): variations D05S1V1/D05S5V1 (levels L021/L025) also carry no hazards — the official Mission 5 stages A/E have NO spikes (dark-red scan over all 1109 10fps frames finds no spike cluster in normal play). Scoped to those TWO variation ids only. DOOR 7 D7-7 (28 Nov 2026): variations D07S4V1/D07S5V1 (levels L034/L035) also carry no hazards — the official Mission 7 stages D and E have NO spikes (the only hazard is the pit itself). Scoped to those TWO variation ids only. DOOR 6 D7-D6 (28 Nov 2026): variations D06S1V1/D06S2V1/D06S3V1 (levels L026/L027/L028) also carry no hazards — the official Mission 6 stages A/B/C have NO spikes. Scoped to those THREE variation ids only; D/E (L029/L030) pass via the D06S kind exception (>= 3 dashed each). The D06S kind entry is deliberately NOT widened. The rescission is named in the checker (`tools/check_levels.py` `NO_HAZARD_VARIATIONS`, `no_hazard_kind_exception`) and mirrored in the runtime validator (`godot/scripts/level_data.gd` `_no_hazard_kind_exception`). DOOR 13 D-1 (01 Dec 2026): variations D13S1V1/D13S2V1/D13S3V1 (levels L061/L062/L063) also carry no hazards — the official Mission 13 stages A/B/C have NO spikes/saws (the lethality is the falls and the pits). Scoped to those THREE variation ids only; named in the checker (`NO_HAZARD_VARIATIONS`) and mirrored in the runtime validator, as in the D03/D05/D06/D07/D09 precedents. L064 carries the drop_bar teeth; L065 carries 6 saws. The generator emits NO empty-hazard levels: every level is lethal from level 1. |
| `decorations` | array | no | Background silhouettes (see Decorations). Draw-only. Missing = []. The SHIPPED file SHOULD contain zero decorations (see rule 10); any exception needs Lead approval. |
| `coins` | array | no | Collectible coins `{x, y}` (see Coins). Missing = []. Coins are optional and never gate the door. |
| `win_sweep` | object | no | Decorative win-sweep coin column (see Coins). L020 only. Missing = no sweep. |
| `controls_inverted` | bool | no | Door 5 D7-D1 (27 Nov 2026): reversed controls — pressing LEFT moves the hero right and vice versa (keyboard + touch). L021–L025 only. Read by `level_builder` → `player.gd` (`apply_level`); the autopilot planner negates its planned dir before `_set_drive` (game mode only). Missing = false (normal controls). |
| `jump_velocity` | number | no | Door 5 D7-D2 (27 Nov 2026): per-level jump velocity override (px/s, negative = up). L024 only (`-2800`). Read by `player.gd` (`apply_level`) and mirrored in the autopilot planner + `HarnessPlayer`. Missing = global tuning `player.jump_velocity` (-570). |
| `launch_rise` | number | no | Door 5 D7-D2 (27 Nov 2026): per-level super-launch rise cap (px). L024 only (`388`). When > 0, a jump rises at the per-level `jump_velocity` with gravity suspended until `launch_rise` px risen, then velocity is released to 0 and normal gravity resumes. Mirrored in the autopilot planner (`_plan_trajectory`), `HarnessPlayer`, and the checker/star-verifier envelope (gap ≤ 146 on L024 only). Missing = 0 (plain frozen jump). |
| `gravity_flip` | object | no | Door 13 D-1 (01 Dec 2026): level-level gravity toggle (L061–L065 only, D13S1V1–D13S5V1). Shape `{enabled, rise_speed_px_s}` — shipped `{enabled: true, rise_speed_px_s: 900}` (MODEL cap; fastest measured mean rise 885 px/s). On jump, gravity flips: the hero rises surface-capped at the cap until he contacts a ceiling surface (any solid platform's underside, or the level top y52), stands upside-down and runs on it at the frozen 243 px/s; jumping again flips gravity back and he falls under frozen gravity + terminal 600 px/s. The flip-down uses the frozen gravity/terminal (no field). No `rise_cap_px` — the rise is surface-capped. The runtime MUST clamp the rise at the ceiling surface (feet 45 under a y26 surface, feet 68–69 under a y49 surface). Mirrored in the checker (ceiling-underside graph nodes + flip action, rule-5 flip-edge exemption) and the autopilot planner (flips at the §1 flip-up x positions + the D drop_bar wait step at cx ≤ 136). Missing = no flip (plain frozen jump). |
| `template` | string | yes | Generator archetype name (provenance only). |
| `variation` | string | yes | Archetype/slot/variant code, e.g. `"D03S2V1"` = archetype 3, slot 2, variant 1 (provenance + assembly key). |

## Platforms

Common: `{x, y, w, h, kind}`. `kind` is one of:

- `solid` — static solid rect. Solid masses are built by composing
  `solid` rects: stairs, shafts, valleys, walls, carved corridors,
  U-shapes. Geometry itself is the obstacle: levels must read as bold
  silhouettes across the whole frame, never 'flat floor + objects'.
- `dashed` — blinking platform. Extra: `period` (s), `phase` (s offset),
  `on_time` (s solid per cycle). Solid during `[phase, phase+on_time)` mod
  `period`, else non-solid and drawn dashed/faint. `on_time >= 0.9`,
  `period - on_time >= 0.5`. Blink states stay visible: this is mechanic
  visibility, NOT a trigger warning. Cycle-less form (Door 15 only, L075):
  a `dashed` entry with NO `period`/`phase`/`on_time` is permanently
  OFF-frame and MUST carry `frame_ledges: true` (two always-enabled one-way
  ledges per gap, top + tray); it MUST NOT carry any startup / first-cycle
  fields, and a cycled `dashed` MUST NOT carry `frame_ledges` (the two
  representations are disjoint).
- `falling` — HIDDEN PIT. Falls after being stood on. Extra: `stand_time`
  (s, >= 0.45) then falls with gravity; it does NOT respawn until level
  restart. At rest it MUST draw IDENTICALLY to surrounding solid: same
  fill, no seam, no outline, no marker, no colour difference. The floor
  lies: no visual cue distinguishes it before it fires. Optional
  `sink_rate` (px/s, 160..800, R-5 Door-4 recheck-fix, 27 Nov 2026): the
  constant sink speed once it fires; default 160. Only L018 sets it
  (600 px/s — the official dropping floor, measured top 342→610 in
  0.5 s; still a fully visible descent). Mirrored in the autopilot's
  FallingPlatform (`sink_speed`) and validated in both validators.
  Optional `trigger_above_px` (Door 13 D-1, 01 Dec 2026): APPROACH
  trigger — the platform fires when the hero falls toward it with feet
  within `trigger_above_px` above the top AND centre-x over the platform
  span, with NO stand. Only L061 sets it (`stand_time` 0.0,
  `trigger_above_px` 20, MODEL — measured vanish-start feet 16–19 px
  above the top in the two precise instances, f543/f1112; third instance
  f2369–2370). Scoped to D13S1V1 only; the `stand_time` >= 0.45 floor
  is NOT lowered for any other `falling` platform. Falls with frozen
  gravity (no `sink_rate` — the measured fall accelerates). Named in
  the checker (`FALLING_APPROACH_EXEMPT`, D13S1V1 only) and mirrored in
  the runtime validator; the two must never drift.
- `tilting` — tilts then drops after being stood on. Extra: `stand_time`
  (s, >= 0.45). Behaviour = falling + rotation visual. Same respawn rule.
  At rest it MUST draw identically to solid (same rule as `falling`);
  tilt animation only AFTER triggering. Optional `sink_rate` as `falling`.
- `moving` — moves between two points. Extra: `dx`, `dy` (offset of second
  point), `period` (s, full round trip, >= 1.6). Moves smoothly (sine ease).
  The platform carries the player (standard Godot moving-platform behaviour).
  Optional `shade` ("#RRGGBB", Fix 1 audit-built-levels, 25 Nov 2026):
  a contrasting fill drawn instead of the palette platform colour, for a
  travelling step that rides over masses of the SAME colour (in plat_col
  it is pixel-invisible along its whole travel; the official step is a
  visibly darker block, #D59E26 measured from s084). Moving-only; a
  typo hard-errors in both validators. Only L014 sets it. Schema stays v5.
  Optional `trigger_x` (P-D3-3, 27 Nov 2026): when present, the step
  waits at rest until the hero approaches (hero-x >= `trigger_x`, or
  <= for `sweep_dir` -1), then travels one-way — the first half of the
  shipped sine (`f = 0.5-0.5·cos(πu)`, duration `period`/2) — and
  LATCHES at the far end; retry resets it to rest (P-D3-10, one-way
  latch + reset in `platform_node.gd`). Only L014 sets it
  (`trigger_x` 678). The validators ignore it (no allowance needed).
  Optional `move_mode: "oneway"` (D7-D1, Door 6, 28 Nov 2026):
  clock-driven one-way variant — rest at the data rect for `rest_a`
  (s), LINEAR travel to rest+offset over `travel` (s, constant speed,
  as the official measures), rest at the far end for `rest_b` (s),
  LINEAR return to rest over `return` (s); `return` 0.0 = instant
  reset (teleport). `rest_a+travel+rest_b+return` MUST equal `period`
  (tolerance 0.001 s); `travel` > 0; all four >= 0. Absent
  `move_mode` keeps the shipped sine. `move_mode` and the four
  duration fields are `moving`-only; duration fields without
  `move_mode` hard-error. Mirrored in the autopilot's MovingPlatform
  and `_mover_rect_at`, validated in both validators. The D06 movers
  (recheck-fix pass 2, 28 Nov 2026 — pass 1's record is superseded,
  see CORRECTIONS below): L026 A (oneway), L027 B x5 (conveyor, NOT
  oneway — no rest, no ledge), L028 C (oneway, sink return), L030 E
  (oneway). One-way options (same round, validated in both validators,
  `moving`+oneway only):
  `move_profile` "linear" (default) or "stepped" (needs integer
  `steps` 2..12; travel is quantized to whole steps, one step jump
  per dwell); `return_mode` "slide" (default) or "hide" (the
  platform stays at the far end, invisible and non-solid, for the
  whole return leg) or "sink" (L028 C only: the first `return_sink`
  seconds of the return leg sink visibly, f 1.0 -> `return_sink_end`
  (optional, in [-1.0, 0.0], default -0.1; L028 C -0.567, top 340 ->
  ~716), shape stays solid; then hidden for the rest of the return
  leg at that f; `return_sink` must be in (0, return)); `pillar_to` (level y
  of the shaft floor: the mover draws a solid column from its bottom
  down to that y);
  `shed` (bool: the mover sheds 3x48 segments at 1/3 and 2/3 travel,
  the pieces falling into the pit, restored to full on reset).
  `start_delay` (>= 0, oneway only): the platform is frozen at rest
  for this long after load, then the phase runs from the delay (the
  first rest is start_delay + rest_a). `first_rest_a` + `first_period`
  (together, oneway + dashed only; first_period > period;
  first_rest_a > 0; the first cycle's rest_b' = first_period -
  first_rest_a - travel - return > 0): the first cycle is longer
  than the steady cycle, and steady cycles are phase-shifted by
  first_period (without the shift the cycle-2 bottom rest is cut
  short — caught by the gx_motion probe, pass 2). A sine mover with
  `first_period` is a hard error. `start_delay` and `first_period`
  never co-occur on one shipped platform.
  Hero-triggered rise (recheck-fix pass 3, 28 Nov 2026): `rise_on_board`
  (bool) + `rise_delay` (0.05..2.0 s) + `rise_mode` ("stretch" |
  "fixed") come together, oneway only, validated in both validators.
  The platform rises rise_delay seconds after the hero BOARDS it
  (stands on it) — NOT on a fixed clock. "stretch" (L028 C): the
  phase clock FREEZES at the bottom rest until the trigger fires
  (the waited seconds accumulate in a shared static the anchored
  slide reads); at the trigger the clock jumps forward to the FIRST
  STEP (rest_a + travel/steps for a stepped profile, rest_a
  otherwise — pass 4: jumping by rest_a alone left the first step
  a full step-interval late, board+1.60 s vs the official's
  0.567 s) and the cycle lengthens by the wait — `period` is
  the no-wait length. Stretch forbids first_rest_a/first_period/
  start_delay. "fixed" (L030 E): the phase clock KEEPS running
  (teleport-down stays exactly at steps-on); while untriggered the
  platform holds at the bottom (f = 0); rise_delay after boarding it
  travels, then holds at the TOP until the phase wraps (the top rest
  absorbs the slack). Fixed needs return == 0.0; rest_a/rest_b/
  first_rest_a are NOMINAL in fixed mode. Both modes forbid
  start_delay. `rise_delay` is a trigger delay and is NOT scaled in
  nightmare (same rule as trigger delays); rise_on_board/rise_mode/
  slide_anchor pass through nightmare unchanged.
  Conveyor (`move_mode` "conveyor", L027 B only): the platform moves
  at a constant `conveyor_speed` (px/s, > 0) inside
  [`conveyor_lo`, `conveyor_hi`] (left edges, lo < hi), wrapping
  individually (left edge < lo -> += (hi-lo); > hi -> -= (hi-lo));
  `conveyor_dir` (+1 / -1, initial direction); `conveyor_reverse_cx`
  (hero-centre x, in [lo,hi]: when the hero stands on any conveyor
  mover with centre <= reverse_cx while dir < 0, the shared latched
  direction flips to +1 and stays); `conveyor_start_delay` (frozen
  at load, then moves). `period` = (hi-lo)/speed (+-0.05). dx/dy must
  be 0. The hero is NOT carried through a wrap (the shape is disabled
  for one frame at the wrap). Nightmare mirrors lo/hi (lo' =
  1280-hi-w, hi' = 1280-lo-w), negates dir, mirrors reverse_cx'
  = 1280-reverse_cx, scales speed x(1/0.65).
  Clock-driven slide (L028 slide only): a `visual`+`slide` platform
  may carry `slide_solid` (bool: gives the visual slide a collision
  shape whose child follows `_anim_off` — the floor slides away
  under the hero, no platform velocity imparted), `slide_period`
  (> 0), `slide_phase` (in [0, period)), `slide_hold` (>= 0; phase +
  2*|dx|/anim_rate + hold <= period), `slide_anchor` (bool, pass 3:
  reads the phase from the stretch platform's frozen clock instead
  of the wall clock, so the slide stays in sync with C's
  possibly-delayed cycle). A clock-driven slide has NO
  `trigger_x` (its presence is a hard error). The slide extends when
  the pillar tops out and retracts `slide_hold` after extending.
  Dashed startup / first-cycle fields (L029 D + L030 E only):
  `startup_on1`/`startup_on2` + `cycle0_on1`/`cycle0_on2` +
  `startup_end` (all five together, ordered with all-off gaps;
  cycle0_on2 <= startup_end — the last cycle-0 off IS the
  windows->plain transition point):
  explicit pre-steady windows until startup_end, then the plain
  phase formula. `first_on_bonus` (> 0, with `first_period`): the
  first cycle's on-windows are longer by this amount. `off_invisible`
  (bool, L029 D + L030 E only): the dashed square draws NOTHING when
  off — the official's off-state is pixel-invisible (0-3 brown
  px/cell); every other door keeps the faint fill + dashed outline.
  CORRECTIONS (recheck-fix pass 2, 28 Nov 2026 — pass 1's record was
  wrong here, adjudicated by fresh measurement of the official video):
  L027 B is FIVE conveyor movers, not three + a ledge (39 frames show
  >= 5 simultaneous mover components; 13 frames have a mod-960 class
  collision, impossible for 4 movers / span 960; 0 frames have a
  mod-1200 collision; the 5th hides merged with the left ground at
  load and with the right wall at the right end — both rechecks
  missed it by counting distinct components). Load left edges
  96/336/576/816/1056 (spacing 240, span 1200, wrap lo 0), speed
  150 px/s, frozen ~1.0 s at load, then LEFT; reversal L->R when the
  riding hero's centre reaches 484 (three independent 30fps
  turnarounds within 1 frame of hero left edge 478); no per-cycle
  rest; the solid spawn ledge is REMOVED (the hero spawns ON the
  1056-mover). Crossing: ride the spawn mover left, wait for the
  reversal, then hop left mover-to-mover (the target drifts toward
  the hero: gap 96-57=39 px in flight); leftward hops BEFORE the
  reversal are unjumpable (gap 96+57=153 px vs reach 96.56 px).
  Proven crossable in the real runtime by fresh reactive drivers
  (gx_cross 10/10, normal + nightmare, 0 deaths). For L028 C the
  cycle is bottom-rest 2.2 -> stepped rise 5.0 (5x48 px steps, 1.0 s
  each) -> top-rest 0.9 -> visible sink 0.6 (top 340 -> ~604) ->
  hidden 3.8 (period 12.5); the old "invisible retract 3.6, period
  11.6" framing is withdrawn, and the slide is clock-driven
  (period 12.5, phase 7.2, hold 0.6 — extends as the pillar tops
  out, retracts 0.6 s later), NOT hero-triggered. For L030 E the
  rests are 3.95/2.75 (rise 0.7, instant return 0.0, period 7.4),
  first cycle 9.4 (first_rest_a 4.6, rest_b' 4.1); the first rise is
  at 4.6 s, AFTER the last step turns off at 4.4-4.5 (the official's
  rise coincides with step5 turning off in all 4 measured cycles —
  step-triggered in the official; the clock implementation
  approximates it, both rises within the observed 3.4-4.6 s range).
  For L029 D the +0.6 s first-cycle grace is REMOVED (wrong direction
  for D) and replaced by the startup cycle (flash 0-0.6, all off
  0.6-1.3, cells 0+4 on at ~1.3, cells 1-3 on at ~6.3, all on
  6.3-7.1, all off 7.1-7.7, cycle 0 from 7.7, steady from 14.6).
  CORRECTIONS (recheck-fix pass 3, 28 Nov 2026 — recheck pass 3
  proved the pass-2 clock model wrong for C and E, and the pass-2
  startup model wrong for D):
  - L028 C rises ON BOARD (stretch, delay 0.55 s): the official's
    bottom rests vary 4.2/2.9/3.4 s and the rise follows boarding by
    ~0.5-0.6 s, so no fixed clock fits; the pass-2 "bottom-rest 2.2"
    is only the no-wait length. The slide is phase 6.9 / hold 0.2 /
    width 96 and ANCHORED to C's frozen clock (slide_anchor) — the
    pass-2 "phase 7.2, hold 0.6" is withdrawn (slide ~0.3 s late on
    extend, ~0.6-0.7 s late on retract in pass 2).
  - L030 E rises ON BOARD (fixed, delay 0.3 s): the official's rise
    follows boarding by ~0.1-0.5 s. The pass-2 "first rise at 4.6 s"
    and the "step-triggered" claim are WITHDRAWN — carried condition
    5 was REFUTED (official rise vs step5-off is -0.3/-1.3/-0.1/-3.5
    s). Step5 width is 96 (was 94).
  - L029 D startup: the wave staggers ALL five cells 1.5 s apart
    (on 1.3/2.8/4.3/5.8/6.4 — the pass-2 "cells 0+4 on at 1.3,
    cells 1-3 on at 6.3" is withdrawn); cycle-0 on 8.2/9.7/11.2/
    12.7/16.2, offs 13.7/14.2/14.7/20.7/20.7 (on-start + on-time);
    on_time c3 8.0 (was 7.2), c4 4.5 (was 3.7); all-off gap after
    the wave 1.0 s (was 0.6); startup_end 20.7 (was 14.6 — the last
    cycle-0 off IS the transition point). The c2 plain-formula tail
    [20.7, 21.1) has no official trace past dt ~17 to confirm it
    (first attempt died ~16-17 s); the [20.0, 20.7) on in the video
    is a reload flash, not a timer window.
  - Bg framing (§7): the "interior rect + brown surround" model is
    REFUTED by frame measurement — the salmon extends below the
    rect through the pit. The real difference is a platform-colour
    top bar (y 0-52, full width, engine chrome in game.gd, all
    levels), measured first-salmon-row = game y52.
  CORRECTIONS (recheck-fix pass 4, 28 Nov 2026 — recheck pass 4
  proved the pass-3 L028 timings wrong on all four cycle anchors):
  - L028 C first step: on trigger the clock jumps to rest_a +
    travel/steps (3.2), NOT rest_a (2.2) — the first step LANDS at
    rise-start (board+0.55 s vs the official's 0.567 s), not one
    step-interval later (pass 3 measured board+1.60 s).
  - L028 C top dwell: rest_b 0.9 -> 0.6 (official 0.60 s); period
    12.5 -> 12.2 (rest_a+travel+rest_b+return must still sum to
    period), slide_period 12.5 -> 12.2.
  - L028 C sink: return_sink 0.6 -> 0.9 s, new `return_sink_end`
    -0.567 — smooth linear sink to top ~716 (official: passes rest
    580 at ~board+5.75 s, reaches >=716 by board+6.10 s), then
    hidden; the pass-3 shallow sink to 604 is withdrawn. The
    return to rest (board+9.62 s official) follows from the first
    step + dwell fixes, not a separate change.
  - L028 slide: slide_phase 6.4 -> 6.58, anim_rate 240 -> 192 px/s
    (pass 3's "want 5.15" was WRONG — 5.15 is what phase 6.4
    produces, not the official; official slide is fully out at
    board+4.43-4.47 s). Phase 6.7 alone left the slide START
    0.17 s late while full/gone matched — the official extends in
    ~0.50 s (start 3.93 -> full 4.43-4.47), not 0.40 s, so the rate
    had to change too; measured after: start 3.98, full 4.47,
    gone 5.17.
  For L026 A dx is 720 (speed 150 px/s, official ~149-150), far rest
  1008-1056 flush with the right ground, start_delay 1.1 (first
  rest 2.1 s).
- `visual` — NON-COLLIDING visual mass (schema v4). Drawn in the platform
  colour, untinted, z 0 — the same fill as `solid` — but with NO collision
  shape: the hero, hazards, door and collectibles pass through it freely.
  No grounding requirement, and it can never be a support, seat, pillar,
  shaft flank, hanging anchor, spike seat, saw-touch surface, or column
  support. A spawn point or door base may coincide with its face, and the
  door rect may overlap it. It is NOT a decoration (different tint,
  attachment, and overlap rules — see Decorations).
- `collapsing` — DROPPING-FLOOR walk section (schema v5, Doors 1 and 4 (L016 pit only)).
  A walk surface at rest (draws identically to `solid` before it fires).
  Extra: `trigger_x` (hero-centre x at onset, 0..1280), `sweep_speed`
  (px/s, > 0). Once the hero-x passes `trigger_x`, the collision rect
  shrinks from the left at `sweep_speed` until the section is gone; the
  hero falls if the front passes him. It carries no `stand_time`,
  `period`, `dx`, or `dy`. Grounding: same branch as
  `falling`/`tilting`/`moving` (rule 7). The section's drawn mass is a
  `visual` with `anim: "collapse"` carrying the same `trigger_x` /
  `sweep_speed` (the load probe asserts equality). In nightmare
  (mirrored) play the runtime sets `sweep_dir: -1` on the section and
  its visual (never in a shipped file; default +1): the trigger fires
  on hero-x <= `trigger_x`, the front starts at the section's right
  edge and sweeps left, and the collision rect is `[x, front]`
  (Option-B spec §14 — the mirrored race is the exact mirror image of
  the normal race, margins 0.38 s / 0.42 s in both directions).
- `drop_bar` — HANGING TOOTHED BAR (schema v5, Door 13 only, L064,
  DESIGN-SPEC rev. 3 §2/§5/§7). A platform entry with `kind:
  "drop_bar"` plus `drop_s` (s to drop, 0.13), `retract_s` (s to
  retract, 0.13), `on_s` (s extended per cycle, 1.6, MODEL) and
  `off_s` (s retracted per cycle, 3.0, MODEL). The bar hangs from the
  ceiling (data rect [288,52,44,50] — 720-space) with downward teeth
  (a separate `spikes` hazard, dir "down", [292,102,40,10], lethal
  only while the bar is extended). Periodic trigger: extended `on_s`,
  retracted `off_s`, repeating; the official's exact trigger law is
  UNMEASURED (the measured ON episodes are irregular, 15–140 fr, and
  not explained by a fixed clock or hero-x proximity) — the periodic
  model is the shipped MODEL trigger, and the recheck must prove the
  win route passable under it. The bar blocks the ceiling path at
  x144–167 (360) while extended; the hero passes it on the ceiling
  only while retracted (win f7444–7451) and waits at a safe position
  (cx ≤ 136, clear of the teeth span) otherwise. Grounding: seeded
  (rule 7, D13 grounding list). Nightmare: periods ×0.65, speeds
  ×1.54, per the existing nightmare rule. The neighbouring ceiling
  nub `[636,52,24,16]` (L064, `solid`) is EPISODIC, not static
  (Door 13 D-1): it is hidden while the hero stands on the ceiling
  with centre-x in [318,329] (MODEL proximity-hide trigger — the win
  depends on it being OFF f7510–7580, when the hero stands on the
  ceiling at cx326.5, feet 45, inside the nub rect; measured ON
  episodes f5871–6511 and f7164–7509, trigger law unmeasured).
  A static nub would block the win route and is refuted.
  The L061 ceiling notch `[1104,52,46,48]` (`solid`) is likewise
  EPISODIC (Door 13 fix1, F-1, 01 Dec 2026): it fades out in place
  over 4-5 frames (30 fps) starting 7 frames after the flipped
  hero first contacts the ceiling with his body within 160 px of
  it (measured fades f1338-1342 and f2564-2568; the only other
  ceiling run near it, max cx 452.5, does not trigger it, so the
  trigger gap lies in (131.5, 192.5] px (720) and 160 is the
  shipped MODEL threshold; it stays absent until the level
  resets -- the f1473 return is 8 fr before the respawn, and no
  return appears in 167+ fr of the second episode, which refutes
  a fixed OFF timer). A static notch would block the win route's
  final leg (ceiling x497-576, stand at 576) and is refuted. The
  checker admits it in the kind-(4) ceiling-run band with a named
  ("D13-ceiling-notch2", ...) carve-out note; the runtime hides
  it by exact rect (normal + nightmare mirror) in
  `platform_node.gd`. No data change (the notch stays the §6
  solid rect), no version bump.
- `pillar_retract` — RETRACTABLE PILLAR SEGMENT (schema v5, Door 15 only, L074,
  DESIGN-SPEC rev. 4.1 §6 D). A platform entry with `kind: "pillar_retract"`
  plus a `pillar_retract` dict `{trigger_x, dir, feet_max | feet_y, feet_span?,
  duration_s, wave_master?}`. The entry is the middle segment [x,432,48,146] of a pillar
  split into hanging [x,52,48,380] (a separate `solid`) + segment + stump
  [x,578,48,142] (a separate `solid`); the segment telescopes up in 0.47 s
  (~300 px/s) when the hero-position trigger fires, latched until death
  reset (single-frame restore). Trigger laws (MODEL): P1 `trigger_x` 80,
  dir "<=", `feet_max` 150 (fires when hero centre-x <= 80 AND feet <= 150);
  P2/P3/P4 standing form (`feet_y` + `feet_span` scoping the named bar,
  feet within 6 px of `feet_y`, hero on floor, moving in `dir`). P2 carries
  `wave_master: true` and arms the floor wave on firing. Grounding: seeded
  (rule 7, D15 grounding list, load-state grounding only — the door ledge
  rests on the P4 segment via `_resting_on`). Nightmare: trigger_x mirrors
  (x -> 1280-x, dir flips; the feet condition mirrors unchanged), duration
  and floor-wave delays/durations UNSCALED (one-shot trigger-slaved cascade).
- `spring` — LAUNCH PAD (schema v5, Door 7 only, L031–L035, DESIGN-SPEC
  rev. 2 §2/§8). A platform entry with `kind: "spring"` plus `subtype`
  (`"static"` | `"piston"` | `"ferry"` | `"glider"` | `"column"` |
  `"hanging"`), `launch_velocity` (px/s, > 0; standard 1090, piston
  first carry+launch 610), `extension` (px the pad extends upward;
  static/ferry/glider/hanging 24, piston 144 — formerly `travel`,
  renamed because `travel` collides with the checker's reserved
  `moving`-kind field; a spring carrying `travel` is a hard error).
  The pad rect is `x, y, w, h` at rest (y = pad rest top, h = 8);
  pad minima are w >= 32, h >= 8 (kind `spring` only — the solid
  48 px / 16 px minima do NOT apply). Launch applies at the rest top:
  apex = rest-top − ~190 px (720-space) for 1090 px/s; `extension`
  is NOT added to the rise. The hero can steer mid-bounce. Subtype
  extras: `stem_x, stem_w, stem_bottom` (static; the stem below the
  pad); `trigger_x` + `hidden` (gap springs appear on approach);
  `column_x, column_w, column_top` (piston extended top);
  `rest_x, far_x, speed_right, speed_left` (ferry — a moving spring
  the hero rides; it does NOT launch on contact, a jump from it uses
  the spring launch); `dock_x, appear_x, appear_when, glide_speed`
  (glider — hidden until the ferry reaches `far_x`, then glides to
  `dock_x`; `x` is the docked rect); `left_x, slide_speed,
  slide_trigger, reset` (column — slides left when the hero enters
  the shaft, resets on respawn); `block_x, block_w, block_bottom,
  rack, rack_step, rack_speed` (hanging — four pads on a shared rack
  that slides `rack_step` (48 px) right per bounce-contact, max +96
  px (720), and slides back left only after 2.0 s with no contact or
  stand — D7-12(b) pinned from video 28 Nov 2026: the rack never
  returns during the winning attempt, hold 1.23 s observed). Static
  pads ground via their stems; ferry/glider/piston/column/hanging
  pads are floating and exempt by exact rect (checker
  `D07_SPRING_FLOATING_RECTS`, runtime `D07_SPRING_FLOATING_RECTS`).
  Reachability: a spring launch is a graph edge computed per edge
  from `launch_velocity` + gravity + the 600 px/s max-fall cap and
  the landing's drop (horizontal reach = airtime × 243 px/s,
  steerable — NO flat 290 px). In nightmare (mirrored) play the
  runtime mirrors every spring x-field as a left edge and flips
  `sweep_dir` (rack slides left, appear triggers fire right-to-left);
  speeds are magnitudes and stay unscaled.
- `warp` — TELEPORT PAD (schema v5, Door 8 only, L036–L040, DESIGN-SPEC
  rev. 2.1 §2/§8). A platform entry with `kind: "warp"` plus `subtype`
  (`"static"` | `"dropper"` | `"slider"` | `"stepper"` | `"consumer"` |
  `"roamer"`), `exit_x`/`exit_y` (the exit point: centre-x, feet-y;
  `null` = no exit, never entered — the B mid-warp dropper only),
  `reset: "on_respawn"`. The pad rect is `x, y, w, h` at rest; pad
  minima are w >= 40, h >= 16 (kind `warp` only — the solid 48 px /
  16 px minima do NOT apply). Warps have NO collision shape (like
  `visual`) and are never ground; they draw a concentric-square
  spiral in the palette platform colour, ~42×40 px, floating, never
  attached, no exit marker. Teleport sequence: touch -> dissolve
  into black particles -> invisible ~0.78 s (23-24 frames @30 fps)
  -> reassemble at the exit, velocity 0, airborne -> fall with the
  door-wide fall gravity (below). The hero can steer during the
  post-exit fall. Death checks are skipped during the teleport.
  Everything resets on respawn (warps to rest, consumed warps
  return, stepper slot 0, roamer slot 0, dropper restored, shaft
  closed, collapse restored, teleport state cleared). Subtype
  extras: `exit_x_far`/`exit_y_far` (B floor-left slider: the exit
  is selected by SLIDE PROGRESS FROM REST at touch — progress =
  |live_left − slide_from| / |slide_to − slide_from|, NEAR if
  progress < 0.5, FAR if >= 0.5 (fix round, 29 Nov 2026; replaces
  the old absolute-x rule `<= 288 -> near`, which broke nightmare
  because the mirrored rest x is 970 — the first touch at rest
  read as FAR). The progress rule mirrors correctly (normal
  threshold left 438, nightmare 800); the design only measures
  near <= ~268 / far >= ~520, and the 135–259 gap has no data); `slide_from`/`slide_to`/`slide_speed`/`slide_dir`/
  `slide_trigger` (slider: slides between the endpoints; the B
  floor-left slide trigger is implemented as respawn + 2.0 s timer,
  a reading of the measured 1.8-2.5 s observation — HYPOTHESIS);
  `step`/`slots` (stepper: slots are left-edge x values, +96 px per
  touch in the D039 chain, hero reappears `exit_offset_x` left of
  the warp centre, feet at `exit_y`); `exit_offset_x`/`exit_y`
  (stepper only); `drop_speed`/`drop_trigger` (dropper: flees
  downward on approach, never entered); `advance_trigger` (roamer:
  hops between `slots` after each floor-warp use, ~2.75 s hop time
  — HYPOTHESIS); `appears_when` (`"w2_used"` | `"hero_falls_below_
  corridor"`, warp + solid: hidden at load, appears ~0.35 s after
  the trigger — the D039 lower warp/block; the appear timer runs
  during death-hold, so it can first appear after the hero's
  death); `opens_shaft` (bool, warp only: retracts the shaft group
  — the solid + spikes hazard carrying `retracts_with: "shaft"` —
  and shows the hidden warp). `collapse_on_pass` (bool, solid
  only, D039 corridor: latch when the hero centre first passes the
  segment's edge IN HIS DIRECTION OF TRAVEL — right edge moving
  right, left edge moving left in mirrored play (fix round,
  29 Nov 2026; the old right-edge-only latch fired every segment
  in frame 1 in nightmare, where the hero spawns right and walks
  left) — drop 1.3 s later, sink 300 px/s, shape
  disabled at drop start so the hero free-falls; resets on
  respawn; the [960,340,316,48] survivor does NOT carry it).
  `retracts_with: "shaft"` (hazard + solid: retracts with the
  shaft group; value-only validation). Door-wide fall gravity:
  the level-level optional field `fall_gravity` (L036–L040 only,
  shipped 1950 px/s^2, range 1700-2200; 0.0/absent = frozen 3110).
  It applies to ALL falls in D08 (max fall 600); the jump RISE
  always uses the frozen gravity, so the rise stays ~52 px.
  Nightmare mirrors every warp x-field as a left edge
  (x' = 1280 - x - w), exit points as points (1280 - x),
  `exit_offset_x` negated, `slide_from`/`slide_to` and each `slots`
  entry as left edges (list order kept), `slide_dir` flipped;
  speeds/`step` are magnitudes and stay unscaled; `appears_when` /
  `opens_shaft` / `retracts_with` pass through; `fall_gravity`
  passes through unscaled; null exits stay null. Reachability:
  warp edges are graph edges — entry edges (walk-in; fall-entry
  when the warp is below the platform, gap measured from the
  platform's nearest EDGE, steering bound
  243*sqrt(2*drop/1950) + 7.5) and exit edges (a discrete 60 fps
  fall simulation at fall gravity 1950, steering 243 px/s, wall
  clamps, inclusive landing, first-solid-below, hazard-safe
  stance; moving warps contribute only their targeted position as
  obstacles, droppers never; `retracts_with == "shaft"` solids /
  hazards are excluded when the source warp has `opens_shaft`).
  Sealed pockets: `check_connectivity` is skipped on levels
  containing a warp kind (D8-10 — the L037 door pocket is real,
  only a warp exit reaches it). D08 exceptions, exact rects only:
  keep-out D8-4 (top band [4,56,1272,44] L036/L037, top mass
  [4,56,1272,188] L039, [4,56,92,44] + [1248,56,28,192] L040);
  w<48 wall minima D8-5 (17 rects, incl. the three non-wall w46
  rects); grounding seeds D8-6 (38 instances / 37 distinct rects);
  strip-cap D8-3 (L036 [292,522,280,8] + [864,522,188,8]);
  NO_HAZARD_VARIATIONS for D08S2V1-D08S5V1 (D8-2). IMPLEMENTATION
  DEVIATION D8-15 (29 Nov 2026, frame-proven) — RESOLVED in the
  fix round (29 Nov 2026, Lane R): the L038 mid bar is transcribed
  at its REST rect (4,436,620,48), and the runtime retracts it —
  the video shows its right ~48 px retracting leftward (edge
  622 -> 574 in 720-space, 30fps f2710-f2715, starting when the
  hero's centre-x is ~470-476) and staying retracted, resetting to
  full on respawn (Skeptic's PIL numbers: edge 311 at spawn, 287
  retracted, 360-space). Implemented in `platform_node.gd`
  (identified by the rest rect — the only solid [*,436,620,48] in
  the game, normal [4,436,620,48] / mirrored [656,436,620,48] — no
  new level-data field): the block-side edge sweeps in 50 px over
  ~0.17 s (5 frames @30 fps) once the hero's centre-x crosses 473
  (807 mirrored); draw + collision shape follow the live span
  (`live_rect()` — drivers must read it, not the data rect, for
  this bar); resets on respawn. Mount probe (fix round):
  retracted-state takeoffs 580-620 land on block 11 (apex feet
  475.0), 554 still bonks (apex feet 523.9, the old static-bar
  number). NOTE for the driver lanes: the crossing probe's and the
  autopilot's L038 mount logic still read the DATA rect (w620), so
  their mount window is empty until they read the live edge —
  crossing L038 and autopilot L038 both regressed to FAIL in the
  fix round and are Lane C / Lane A items.

- `scale` — GROWTH / SHRINK PAD OR ZONE (schema v5, Door 9 only,
  L041–L045, DESIGN-SPEC rev. 3 §2/§6/§8). A platform entry with
  `kind: "scale"` plus `mode` (`"stretch_vertical"` |
  `"grow_uniform"` | `"stretch_horizontal"` | `"shrink"` |
  `"grow"`), `reset: "on_respawn"`, and per-mode rates/caps (all
  360-space, px/frame @30 fps; runtime converts rate ×60 px/s,
  size ×2 px): `rate_h`/`cap_h` (stretch_vertical, cap optional,
  null = uncapped), `rate`/`cap_h` (grow_uniform, cap required),
  `rate_w`/`cap_w` (stretch_horizontal, cap required), `rate_h` < 0
  / `cap_h` (shrink, cap required), `rate` + exactly one of
  `cap_h`/`cap_w` (grow: height-led with `rate`, width-led with
  `rate_w`). `zone` (bool: a zone, not a pad -- same trigger, the
  hero grows while overlapping it), `shrink_on_jump` (bool) +
  `shrink_rate_h`/`shrink_rate_w` (required when true; the shrink
  rate is 26 px/frame @30 fps = 1560 px/s), `trigger`
  (`"jump_in_pocket"` only, E upper zone) + `pocket` ([x,y,w,h],
  required with the trigger), `anchor` (`"left"` | `"centre"`,
  stretch_horizontal only -- C grows from the left wall),
  `launch_velocity`/`launch_x` (width-led grow only, E climb:
  jumping inside launch_x launches at -1140 px/s, ~200 px rise).
  Scale pads/zones have NO collision shape (like `visual`/`warp`)
  and are never ground; a pad draws as a platform-coloured block
  at its data rect, a zone draws nothing. Growth is target-size
  (D9-14(b)): the pad sets a target, the hero grows toward the
  cap at the record's rate, continuing after leaving the pad until
  the cap. Anchors: feet for vertical/uniform/shrink, left edge
  for C, centre for D/E-lower (D9-14). Fall gravity stays frozen
  3110 (D9-17 -- no Door-8 slow fall). Shrink-on-jump (D9-22,
  revised D9-28a/D9-30): a floor jump shrinks the hero toward
  normal at 1560 px/s ONLY when the hero is TALL (ph > 41) AND
  the active record has `shrink_on_jump` true; a merely-wide hero
  (ph 39) does not shrink on a floor jump (the C/D climbs need
  this). The shrink itself is always centre-anchored (D9-30b --
  centre-x + feet fixed), whatever the growth anchor. Mid-air
  re-jumps while wide (D9-25, stretch_horizontal, pw > 100):
  each gives the frozen ~57 px rise; chained re-jumps climb.
  The door opens only at normal size (15x39 +-2 px, D9-16).
  Walking-shrinks (no jump): L044 corridor bar [4,344,618,44]
  (D9-28b, revised to centre-over 29 Nov 2026 — att1's shrink
  starts with the 584 px body overhanging the bar's right end,
  and fully-over is unreachable) and L043 door ledge
  [1056,152,220,42] (D9-31 -- once his centre is over it; his
  235 px body is wider than the 220 px ledge, so fully-over is
  impossible). Scale records latch on first trigger per attempt
  (D9-32, frame-proven: B att14 walks back over the right pad
  with zero re-growth) — `scale_used`, reset on respawn. A
  same-mode re-application never cancels an in-progress shrink;
  only a different mode replaces the effect. Width-led grow
  anchors height to NORMAL height (D9-33: nph = 39 +
  (npw − 15) × 7/258, so E reaches ph ~46 at the cap and the
  jump-shrink can fire). L043 sliding panel (D9-26, D9-10
  model): the solid [356,534,698,186] (REST rect) slides --
  EXTENDED 4.5 s -> REST 0.95 s -> retract 250 px/s -> RETRACTED
  until respawn (1-frame snap-back); identified by the REST rect,
  no new level-data field; a 24x10 tab is drawn on its top edge
  when retracted. Nightmare mirrors every scale x-field
  (`launch_x` as a point pair, `pocket` as a rect); rates/caps/
  mode/trigger/anchor pass through. Reachability: scale edges
  (D9-8) -- wide-bridge (gap <= cap_w - 20, rise <= 57) and
  multi-jump climb (rise <= 399, hgap <= max(95, cap_w - 20));
  the landing minimum is waived (the wide body covers a narrow
  stem top). `check_connectivity` is skipped on L042 (D9-18(a) --
  the door is mounted on the right wall, so the flood-fill finds
  no open cell at it). D09 exceptions, exact rects only: keep-out
  D9-4 (9 rects); w<48 wall minima D9-5 (32 rects, incl. the
  C-stem h>=16 exemption); grounding seeds D9-6 (57 rects);
  NO_HAZARD_VARIATIONS for D09S4V1/D09S5V1 (D9-2); door-block
  D9-18 (L042 lower wall (1204,576,72,54), L044 top mass
  (4,8,1272,284), L045 upper-right mass (816,292,460,44));
  L043 door-base minimum D9-18(d) (door (1169,148)). IMPLEMENTATION
  DEVIATIONS (29 Nov 2026, frame-proven): D9-23 -- the L045
  upper-floor band [4,384,1272,48] is five pieces + a collapsing
  section (rev. 6, R3-3: the pocket span starts 4 px lower, y388,
  because the band is NOT flat-topped) (trigger_x 667, sweep 300), because the §6 band makes
  the official E route impossible (two gaps in the median mask);
  D9-27 -- the L042 right wall is split (upper [1152,100,124,432]
  + narrow [1248,532,28,44] + lower [1204,576,72,54]) with a door
  notch, because the §6 single solid makes L042 unwinnable
  (rev. 4, F-4: the wall steps in above the door); D9-29 -- the E grow zones'
  `shrink_on_jump` is true (not §6 false), because the video shows
  the wide E hero shrinking on jump (f2550-2552) and the win
  entering the door at normal size; D9-32 -- scale records latch
  per attempt (B att14: no re-growth on the return walk);
  D9-33 -- width-led grow anchors height to normal height
  (nph = 39 + (npw − 15) × 7/258); D9-34 -- the L043 pillar
  [436,8,44,582] is short [436,8,44,376] (y8–384), because the
  median platform mask proves it ends at y192 (360-space) and
  the win route walks under it. D9-21 (E upper trigger) is
  jump-triggered growth while in the upper pocket (pocket rect
  [384,292,526,98]); D9-24 is the E climb launch (1140 px/s,
  launch_x [718,766]).

Animated stems (schema v5, Door 1 only): a `visual` platform may carry
OPTIONAL animation fields — `anim` (`"extend"` | `"pop"` | `"slide"` |
`"collapse"`), `trigger_x` (hero-centre x at onset, 0..1280),
`anim_rate` (px/s, > 0, for `extend`/`slide`), `dx` (signed, non-zero,
for `slide`: rest rect + `dx` = end rect), `anim_extent` (px, > 0, for
`extend`: vertical travel, default 236). `anim` on a NON-`visual` kind
is a hard error. Stems are display-only: they never collide, never
ground anything, and never block a jump arc. In nightmare (mirrored)
play the runtime sets `sweep_dir: -1` on every animated visual (never
in a shipped file; default +1): the animation trigger fires on hero-x
<= `trigger_x` instead of >=, so no stem fires at spawn (Option-B
spec §14). `sweep_dir`, if present, must be +1 or −1. Optional
`anim_profile` (`"linear"` default | `"ease_in"`, P-D3-4, 27 Nov 2026):
for a `slide`, the travel profile is `f = u²` when `"ease_in"`, else
`f = u` — same 3.0 s / 759 px travel, trigger_x 940, sweep_dir −1 on
L015 (official fit x(u) = 1196 − 759u²). Optional `serrated` (bool,
P-D3-7, 27 Nov 2026): triangular teeth on the slide block's RIGHT
(trailing) edge, 16 px vertical period, 12 px horizontal amplitude,
same fill colour — draw-only, no hazard function, no collision change.
Only L015 sets them (`anim_profile` `"ease_in"`, `serrated` true).
The validators ignore both (no allowance needed).

All platforms: `w >= 48` (harness landing minimum), `h >= 16`, inside
0..1280 / 90..720 — except L009's exact 40 px step rects (rule 2,
polish P-D2-4). Platforms may overlap/touch to form floors and walls.
Optional field `"draw": false` (schema v4 float fix, 24 Nov 2026):
a platform with `"draw": false` is collision-only — the runtime creates
its collision shape but draws nothing. The D01 walk bands use it so the
visible slab bottom is the walk line (y=482), not the band bottom (498).
Every platform except `visual` MUST satisfy the grounding rule (rule 7);
`visual` is exempt (see rule 7).

## Door

Fixed size 36w x 54h. SMALL white rounded-top rectangle with a thin dark
outline. This size is a SCHEMA CONSTANT: the runtime, checker, generator,
and autopilot MUST all use 36x54 from this document. The `tuning.json`
`door` entry (54x84) is DEPRECATED and must not be read. The door rect
may overlap a `visual` rect (schema v4); the door still stands on solid
ground via the walk band beneath it. A cross-check
MUST assert identical door rects across all four implementations on the
shipped file.

## Coins

Collectible coins: `{x, y}` entries in the level's `coins` array (D04
only in the shipped file). A coin is a plain gold circle, r10, drawn by
`TTCoin`; it has no collision body — the game polls `collect_rect()`
against the hero rect. Collecting is optional and can never block the
door/exit. Reachability (real-physics walk/jump trajectory, >= 2 px
overlap on both axes) is harness-only (`tools/check_levels.py`
`check_coins`); the runtime validates shape and bounds only.

Optional per-coin `trigger_x` (hero-centre x at onset in LEVEL space
(720-space, x 0..1280); R-6 Door-4 recheck-fix, 27 Nov 2026): the coin
is hidden (not drawn, not collectible — `collect_rect()` is empty)
until the hero's centre-x reaches it. Only L019 coins[3] sets it
(700 — the official 4th coin appears at hero cx ~706–712 in 720-space
(the recheck REPORT's "353–356" is 360-space: the official video is
640x360) and vanishes at respawn uncollected; 700 is the midpoint of
the onset bracket (688, 706] — FIX2, 27 Nov 2026, Skeptic F1, correcting
the shipped 353, a 360/720 units error). The state is live-evaluated
from the hero position, never latched, so a death-retry (hero back at
spawn) hides the coin again — logically AND visually: `TTCoin._process`
calls `queue_redraw()` before its untriggered early return, so `_draw()`'s
guard clears the coin (FIX2, 27 Nov 2026, verifier V-F1: without the
redraw the canvas kept the last drawn frame, 182 gold px after retreat
/ ~165 after a real death-retry).
Reachability is still evaluated at the coin's position, trigger or not.

Optional level-level `win_sweep` (R-1 Door-4 recheck-fix, 27 Nov 2026):
a decorative, NON-collectible vertical column of coins that slides in
from the left edge late in the stage — NOT gameplay coins, NOT in the
`coins` array, NOT counted by the checker or progress. Shape:
`{trigger_x, start_x, speed, accel, count, y0, spacing}` — the column
appears once the hero's centre-x reaches `trigger_x`, then drifts right
accelerating as `x(t) = start_x + speed*t + 0.5*accel*t^2`. Scoped to
L020 ONLY: `{trigger_x: 900, start_x: 10, speed: 48, accel: 46,
count: 9, y0: 27, spacing: 48}` (trigger = hero reaching tower 4; the
refit matches the official track f0912 x~17 … f0952 x~593 within
3.0 px — FIX2, 27 Nov 2026, Skeptic F2; the shipped 47/45 fit deviated
up to +12.1 px late).
The state is live-evaluated like the coin trigger, so a death-retry
hides the column again. The checker validates the shape only and
ignores the sweep for reachability, density, grounding and dedupe.

## Decorations

Optional rects: `{x, y, w, h}`. Drawn by the runtime builder in the
decoration tint (`trap` lerped 55% toward `bg`), BELOW platforms, hazards,
hero, and door (background layer). NO collision body, NO gameplay effect,
NO grounding requirement — but every rect MUST look attached: it must
touch (edge-adjacent within 4px) a solid platform rect, or another
decoration rect that does (chain to a solid). Decorations MUST respect
the HUD keep-out (rule 8: no drawn pixel y < 90), MUST NOT overlap any
hazard rect (area overlap > 0 fails), and MUST NOT overlap the spawn hero
rect or the door rect. The autopilot and the reachability/connectivity
checks MUST ignore decorations entirely (open space). Dedupe signatures
MUST exclude decorations. The assembler MUST preserve decorations
verbatim and include them in geometry-identity verification.
`w >= 48`, `h >= 16`, inside 0..1280 / 90..720.

## Hazards

Common: `{type, x, y, w, h}` + type params. Contact with a hazard rect/circle
= death. Optional trigger fields on ANY hazard:
`trigger_x` (activates only after the player's x first passes this value),
`delay` (s after trigger before the hazard becomes lethal, >= 0.25).
`retract_trigger_x` (spikes only, Door 7 D7-8, 28 Nov 2026): the INVERSE
of `trigger_x` — the teeth are ON at spawn/respawn and retract, latched
OFF until respawn, when the player's centre-x first reaches this value
(L032 P3 strip [626,422,90,14], `retract_trigger_x: 600`; it retracts
mid-jump over gap 2, before the hero lands on P3). Never reuse
`trigger_x` for this behaviour.
`teeth_platform_colour` (bool, spikes only, Door 9 D9-31, 29 Nov 2026):
draw the teeth in the palette PLATFORM colour instead of the trap colour
(the Door-9 official teeth are platform colour; every other door keeps
trap colour). `draw_block` ([x, y, w, h], spikes only, Door 9 D9-30,
29 Nov 2026): draw-only solid platform-colour block with a serrated
left edge (3 left-pointing prongs) behind the teeth — no collision
change, no hazard change (L041 top-right teeth [1186,52,90,48]).
THERE ARE NO TRIGGER INDICATORS: no dotted lines, no popup lines, no
warning glyphs of any kind anywhere in the game. Triggered hazards are
invisible before they fire. The `dotted_line` type from v2 is REMOVED:
it is an unknown type and MUST hard-error in the checker and the runtime.

Types:

- `spikes` — INTEGRATED TEETH. Tiny teeth growing OUT of a solid surface,
  drawn in the SAME colour as the solid, as part of the silhouette.
  Tooth height ~1/4 hero height (~10px). Extra: `dir`: `"up"` (default),
  `"down"`, `"left"`, `"right"`. The data rect IS the teeth cluster rect:
  lethal rect = drawn teeth rect, no mismatch by construction. Optional
  pop-up timing: `period`, `phase`, `on_time` (lethal only while up;
  same minima as dashed). PHASE SEMANTICS (A1, user decision 26 Nov 2026,
  13:39 PKT — F-AUDIT-3 fix round 2): for pop-up spikes, `phase` is the
  ABSOLUTE first-pop time — first pop at elapsed `phase`, then every
  `period` after — NOT a modulo offset. PRE-PHASE BEHAVIOUR (strict A1):
  the hazard is DOWN until its first pop at `phase`; nothing is up
  before then. This changes 15 shipped popup hazards (L111–L160) whose
  phase + on_time > period: under the old modulo semantics they were UP
  in a wrapped early window [0, phase + on_time − period) at spawn; under
  A1 they are DOWN until `phase`. The only two reachable inside their
  windows, L157/L160, get EASIER at the start, never harder. Enforced
  identically in `godot/scripts/hazard_node.gd` `popup_up()`,
  `tools/check_levels.py` `popup_up_at()`, and
  `tools/autopilot/autopilot.gd` `_popup_up()` — the three must never
  drift. SCOPE: pop-up spikes ONLY. Hanging pillars (`_update_pillar` /
  `pillar_state_at`) and dashed platforms keep the old modulo phase
  semantics; their `phase` is still an offset mod `period`. F-AUDIT-3 CARVE-OUT (user decision, 26 Nov 2026, 01:45 PKT): L010's L strip (on_time 0.5 s) and M strip (on_time 0.7 s) are accepted below the 0.90 s `on_time` floor, scoped to those two exact rects ([144,420,93,14] / [530,420,187,14]) on L010 only; R's 1.0 s passes the floor and needs no exemption. Named in the checker (`tools/check_levels.py` `_check_hazard`, `L010_ON_TIME_EXEMPT`) and mirrored in the runtime validator (`godot/scripts/level_data.gd` `_validate_hazard`, `_l010_on_time_exempt`); the two must never drift. The 0.90 s floor is NOT lowered for any other hazard. POLISH P-D2-10 (27 Nov 2026): L008's R1 pop-up (exact rect [528,516,40,14], on_time 0.3 s, period 2.3 s — the official Mission 2 Stage D right pop-up, first pop t87.6 in the video) is accepted below the 0.90 s floor, scoped to that ONE exact rect on L008 only. Named in the checker (`_check_hazard`, `L008_ON_TIME_EXEMPT` / `_l008_r1_on_time_exempt`) and mirrored in the runtime (`_validate_hazard`, `_l008_on_time_exempt`). Static if no `period`. Triggered teeth pop
  out from inside the solid FAST (~0.1s), invisible before triggering.
  Must be seated on a solid surface (rule 7). Placements: floor
  clusters, wall teeth, ceiling teeth, full stair-edge linings,
  shaft-wall teeth.
- `saw` — small saw blade, seated INTO the geometry. Extra: `r` (radius,
  18..40), `path`: `{"x2", "y2"}` end point + `period` (round trip,
  >= 1.6) for a moving saw, OR `swing`: `{"pivot_x", "pivot_y",
  "arc_deg", "period"}` for a pendulum saw. `x,y` = centre at rest /
  path start. Lethal circle = r. The disc must touch solid geometry
  at at least one point of its sweep (rule 7); a swing pivot must lie
  inside a solid beam. Swing connectors draw as a thin SOLID-COLOUR bar (silhouette-
  consistent); NO gears, brackets, bolts, or machine-like mounts. Saws
  appear ONLY in saw-family + mix/final archetypes (rule 11). The disc
  draws in the solid colour; no extra colours.
- `spiked_column` — static hazard rect (a wall/column with teeth on both
  sides, same colour as the solid). No extra params. Must never fully
  block the only path: at least one route must pass it (over, under, or
  around) per the harness graph. Must be grounded: bottom on a solid
  top/floor, or top attached under a grounded beam (rule 7).
- `hanging_pillar` — block hanging from above that drops. Extra:
  `drop_trigger_x` (drops when player x passes it) OR `period`/`phase`
  (periodic drop + rise). `drop_speed` (px/s, default 700). While hanging
  it is solid; while falling/rising, contact = death. After a periodic
  drop it rises back over 1.0s. Triggered pillars stay down until restart.
  Home rect top >= 90 (rule 8); hung by definition (exempt from rule 7).
  The runtime draws its cable from y=90, not y=0. Drop distance is to
  FLOOR_Y (720); drop timing derives from the drop distance identically
  in the checker, runtime, and autopilot.

## Validation rules

Rules 1–6 are validity rules, enforced identically by the runtime and the
harness (hard fail). Rules 7–8 are validity rules enforced HARD by the
harness (checker) and WARN-AND-LOAD by the runtime: the runtime logs each
violation (`push_warning`) but still loads the level, so a rule-drift
difference can never brick the game on-device. The shipped file MUST
produce ZERO runtime warnings (proven by the load probe on the final
file). Rules 9–11 are generation-quality rules enforced by the harness
only (checker fail + report); the runtime does not check them.

1. Schema/tuning versions match; all required fields present; unknown
   `kind`/`type` = hard error (never skip silently). `dotted_line` is
   unknown in v3; `visual` is a known kind in v4; `collapsing` is a known
   kind in v5 (see Platforms).
2. All geometry inside 0..1280 / 90..720; platform `w >= 48`, `h >= 16`.
   POLISH P-D2-4 (27 Nov 2026): L009's step bands and visual masses are
   exactly 40 px wide (official 40 px steps, 48 px rises), scoped to
   those exact rects on L009 only (`L009_STEP_RECTS` in the checker
   `check_bounds`, `L009_STEP_RECTS` in the runtime `_validate_geometry`).
   The 48 px minimum is NOT lowered for any other platform.
   DOOR 13 D-1 (01 Dec 2026): (a) W<48 MINIMA — 15 exact rects,
   scoped to those rects on L061–L065 only: L061 `[1104,52,46,48]`;
   L062 pillars `[146,388,46,98]`, `[386,388,46,98]`, `[624,388,46,98]`,
   `[864,388,46,98]`, `[1104,388,46,98]`; L063 door block
   `[1152,532,46,48]`; L064 `[288,52,44,50]` (drop_bar),
   `[636,52,24,16]` (nub318), `[48,256,16,26]` (wall nub); L065
   notches `[720,100,46,48]`, `[1008,100,46,48]` + nubs
   `[292,196,44,50]`, `[576,196,46,50]`, `[864,196,46,50]`.
   (Precedent: D08/D09/D11/D12 w<48 carve-outs.) The 48 px minimum is
   NOT lowered for any other platform. (The D13 rule-8 keep-out list
   — 13 rects with tops y52 — is recorded under rule 8, D-1.)
3. Spawn and door safe zones (40px, no hazard rect/circle overlap). F-AUDIT-3 CARVE-OUTS (user decision, 26 Nov 2026, 01:45 PKT — ALL THREE strips on L010 approved): (b) L010's L strip [144,420,93,14] sits 7 px from the door rect (right edge x137) and is accepted inside the 40 px door safe zone, scoped to that ONE exact rect on L010 only; (c) L010's R strip [914,420,284,14] ends 8 px from the spawn (x1206) and is accepted inside the 40 px spawn safe zone, scoped to that ONE exact rect on L010 only. F-AUDIT-3 FIX ROUND 2 (26 Nov 2026): the R strip was narrowed 285 -> 284 px (right edge 1199 -> 1198) so the 15 px-wide hero rect at spawn x[1198.5, 1213.5] clears it by 0.5 px; the old 285 px rect overlapped the spawn rect by 0.5 px (the checker measured only the spawn POINT, 7 px clear). Both are named in the checker (`tools/check_levels.py` `hazard_near_door` / `hazard_near_point`, `L010_STRIP_L_RECT` / `L010_STRIP_R_RECT`) and mirrored in the runtime validator (`godot/scripts/level_data.gd` `_hazard_near_door` / `_hazard_near_point`); the two must never drift. The 40 px floor is NOT lowered for any other level or hazard. POLISH
   P-D2-5 (27 Nov 2026): L008's R2 pop-up [812,516,50,14] sits 1 px from
   the door rect (left edge x863) and is accepted inside the 40 px door
   safe zone, scoped to that ONE exact rect on L008 only. POLISH P-D2-14
   (27 Nov 2026): L009's joined strip [80,420,204,14] sits under the
   spawn (214,434) and is DOWN at spawn (triggered, trigger_x 780) — the
   timing-aware spawn exemption, scoped to that ONE exact rect on L009
   only. Both are named in the checker (`hazard_near_door` /
   `hazard_near_point`, `L008_DOOR_EXEMPT_RECT` / `L009_STRIP_RECT`) and
   mirrored in the runtime validator (`_hazard_near_door` /
   `_hazard_near_point`); the two must never drift.
4. Spawn stands on solid ground (a solid/moving platform top within 4px
   below spawn y, spanning spawn x); door stands on solid ground likewise.
   A `visual` rect is never ground; the door rect may overlap a `visual`
   rect (the door-blocked check exempts it).
5. Harness reachability: platform graph from spawn platform to door
   platform using the v3 envelope (step rise <= 45, gap <= 80, landing
   >= 48, run-up >= 24). POLISH SCOPED ENVELOPE (27 Nov 2026 — official
   parity; NO global envelope change): rise <= 48 on L009 and Door 3
   (L011–L015, P-D2-3 / P-D3-2), gap <= 95 on L012/L013/L015 (94 px
   piston gaps, P-D3-1), landing >= 40 on L009's exact step bands
   (P-D2-4). DOOR 6 SCOPED ENVELOPE (28 Nov 2026 — official parity;
   NO global envelope change): gap <= 98 on L028 only (96 px shaft
   crossings, D7-D3), rise <= 48 on L030 (all 8 rises are the official
   48 px, D7-D5). Named in the checker (`_edge_for_rects`, `RISE48_LEVELS` /
   `GAP95_D03_LEVELS` / `GAP98_D06_LEVELS` / `L009_STEP_RECTS`) and surfaced as `CARVE-OUT`
   lines on every run; the autopilot mount window follows the same
   scope (`tools/autopilot/autopilot.gd` `_plan_max_rise`, 48 on
   L009/L014/L020/L030). The base 45 / 80 / 48 envelope still rejects every
   other edge. DOOR 13 SCOPED ENVELOPE (01 Dec 2026, D-1 — official
   parity; NO global envelope change): the frozen jump envelope (rise
   <= 45, gap <= 80, landing >= 48, run-up >= 24) does NOT apply to
   FLIP edges on L061–L065 — the reachability graph uses
   ceiling-underside nodes + a flip action (rises 108–492 px
   (720-space), gaps 100–146 px (720-space); the flip is
   surface-capped at `rise_speed_px_s` 900, not distance-capped).
   Named in the checker (`_edge_for_rects`, flip branch) and the
   autopilot planner (flips at the §1 flip-up x positions + the D
   drop_bar wait step at cx ≤ 136). The base envelope still rejects
   every non-flip edge on L061–L065 and every edge elsewhere. Timed hazards on the chosen path must leave a
   safe window >= 0.7s. A `collapsing` section's safe window is the race
   margin at its far edge (front time minus hero time from `trigger_x`);
   Door 1's margins are 0.38 s (L004) / 0.42 s (L005) — below the 0.7 s
   floor. **RESOLVED (a) — user decision D1(a), 24 Nov 2026 ("Official
   triggers rakho (tight race)"): a scoped rule-5 carve-out for Door 1
   ONLY (levels L004, L005): their collapsing race windows (0.38 s /
   0.42 s) are accepted below the 0.7 s floor, with the official
   triggers kept (L004 trigger 545, L005 trigger 400). The 0.7 s floor
   is NOT lowered for any other level, door, or kind; any other
   collapsing section below 0.7 s fails. The carve-out is named in the
   checker (`tools/check_levels.py` `RULE5_D01_CARVEOUT_LEVELS`,
   `_check_node_timing`) and is surfaced as a `CARVE-OUT` line in the
   checker summary on every run — never a silent pass. The rule-5
   window probe imports the carve-out from the checker (single
   authority). L004's door-entry margin (~0.14 s) is tighter than its
   far-edge margin and is accepted as part of the same decision.**
   PLUS connectivity: flood-fill of empty space
   (8px grid, 4-connected) from the spawn feet cell to the door base
   cell, with `solid` platforms as walls and all other platforms and
   hazards as open, MUST connect. A `visual` rect is never a blocker in
   the jump-arc test (skipped in the blocker loop, defense-in-depth).
   POLISH P-D3-14 (27 Nov 2026) SUPERSEDES the sentence this replaces:
   `visual` kinds are no longer graph nodes — `build_graph` skips
   endpoints whose kind is `visual` (the L012/L013/L015 piston/stem
   bridges were false positives: the true crossing is the 94 px gap,
   admitted by the gap carve-out above). Visual→band edges no longer
   enter the layout signature's edge set; the signature's NODE set is
   unchanged (visual rects remain nodes, rule 6). Tool-only: the
   runtime never builds a graph. Connectivity: `solid` platforms are walls; `visual` (like
   all other kinds) is open. (The graph alone cannot see solid
   walls sealing a route; connectivity catches sealed pockets.) This
   is a PRE-FILTER only; the autopilot decides. Harness-only: the
   runtime does not implement the graph or connectivity checks. The
   envelope derives from measured probe values x 0.85 (see Physics);
   envelope changes go through the Lead only.
6. Distinctness: canonical signature = platform graph (layout nodes
   include `visual` rects — kind is part of the node tuple — while the
   trap multiset records only `dashed`/`falling`/`tilting`/`moving`/
   `collapsing` (collapsing params: `trigger_x`, `sweep_speed`))
   + hazard multiset
   (type + normalised position bucket) + trap params + solution jump
   sequence, EXCLUDING palette. Two levels are distinct only if signatures
   differ AND they differ in >= 2 of {layout geometry, trap set/params,
   solution path}. Palette-only, mirror-only, or trivial-shift variants
   are duplicates and must be rejected. DUPLICATE EXEMPTION (Door 3,
   Skeptic §7 R-2, 25 Nov 2026, fix cycle 1): the pair (L012, L013)
   ONLY is exempt from the dedupe decision (`tools/check_levels.py`
   `DUPLICATE_EXEMPTIONS`). B and C share spawn/door, empty traps and
   one 80px gap jump, so only layout differs (piston vs two pillars);
   the ≥2 threshold misfires on them. Pair-scoped: any future level
   matching L012 or L013 on ≥ the threshold still clusters and flags;
   the signatures stay as computed. Proof (corrected — the
   coordinator's qb(94,32)=qb(80,32) argument is wrong: at 94px the
   direct edge vanishes and C's solution reroutes): the symmetric
   comparison B@94 vs C@94 is STILL a duplicate (1/3 dims — both
   solutions reroute identically through their visual bridges), so
   the exemption holds at the measured geometry too. VARIETY RULE: each archetype's
   shipped slots MUST span >= 3 distinct shape skeletons (documented skeleton
   table); eyes-on review judges within-group visual diversity every
   loop — 5 copies of one layout are a defect even if signatures differ.
   (Every shipped archetype D01-D33 ships 5 slots, so the >= 3
   skeleton span applies to all of them. POLISH P-D3-14 (27 Nov 2026):
   the signature's edge set no longer includes visual endpoints (see
   rule 5); the node set is unchanged. The full checker run after the
   change confirms no new duplicate clusters appear.
7. GROUNDING — no floating geometry, ever. "Grounded" is the least
   fixpoint: a platform is grounded iff it is a floor (bottom at
   y=720), or rests on grounded support(s), or is pillar-connected to
   grounded support, or has both ends touching grounded supports.
   There is NO shape test: a support counts by groundedness, not by
   looking tall.
   - `solid`: supported iff resting (bottom on supporting platform
     top(s), COMBINED x-overlap >= 48 across supports, gap <= 4) OR
     pillar-connected (a solid pillar w >= 48 whose top touches the
     platform bottom within 4px, whose bottom touches a grounded
     support top within 4px, and whose x-span lies within the
     platform x-span) OR pillar-through (a grounded solid pillar
     w >= 48 whose top edge lies between the platform's top and
     bottom edges, and whose span reaches below the platform bottom,
     with x-overlap >= 48 — the pillar top must NOT poke above the
     platform top; schema v4 float fix, 24 Nov 2026: the D01 stems
     start at the walk line 482 while the walk band bottom is 498,
     so the pillar runs past the band's underside) OR
     floor (bottom at y=720) OR both ends
     touching grounded solids (each end overlapping a grounded solid
     with y-overlap >= 8).
   - `dashed` / `falling` / `tilting` / `moving` / `collapsing`: NO
     under-pillars. Supported iff shaft-flanked (grounded solid columns
     on BOTH sides within 8px of the ends, spanning the platform's full
     y-range / full sweep range) OR resting (ends on solid tops, gap
     <= 4). (`collapsing` grounds via pillar-through resting, rule 7:
     L004 via [336,384], L005 via the narrowed pillar [144,192], both
     48 px overlap.)
   - `spikes`: seated — `up`: bottom within 4px of a solid top;
     `down`: top within 4px of a grounded beam bottom; `left`/`right`:
     side face within 4px of a solid side. Pit-bottom spikes with no
     pit-floor solid are forbidden.
   - `saw`: the disc must touch a solid rect (centre-to-rect distance
     <= r + 4) at AT LEAST ONE swept sample (rest / path endpoint /
     13-sample swing arc) for a MOVING saw (path/swing) — Stage 2 §4.3
     R1: a gap-patrol disc inherently cannot touch solid over the gap,
     so the old every-sample rule made every gap-patrol geometry fail
     by construction. A STATIC saw (single centre) must touch at that
     centre. Swing pivots must lie inside a solid beam.
   - `spiked_column`: bottom on a solid top/floor, or top attached under
     a grounded beam bottom.
   - Rect hazards (`spikes`, `spiked_column`) must not area-overlap
     solid rects beyond the 4px seating tolerance: an intersection
     rect with width > 4 AND height > 4 fails. (A support post hidden
     behind a hazard reads as floating geometry.) Saws (disc geometry)
     and `hanging_pillar` (beam mounts) are exempt. Harness only.
   - `hanging_pillar`: exempt (see Hazard types).
   - FLOATING-SLAB EXCEPTION (v1.0.9 Lane A): the official game's
     floors ARE floating slabs, so the least fixpoint above admits
     one exception: a solid rect is grounded iff it is the level's
     DESIGNATED MAIN FLOOR and w >= 800 and h >= 100 and its top
     lies in y 200..500. "Designated main floor" = the widest solid
     rect in the level (tie -> the slab whose top is lowest on
     screen, i.e. largest y). The checker, the runtime validator,
     and the autopilot implement this designation identically; a
     slab failing any bound is NOT admitted and fails exactly as
     before. All other grounding rules are unchanged.
   - RULE-7 DOOR-2 CARVE-OUT B1(b) (user decision, 25 Nov 2026 —
     "rule change"): L006's upper walk band [672,290,268,16] (the
     official Mission 2 Stage-A upper ledge) is grounded by the
     `visual` mass above it ([672,196,338,94], bottom touches the band
     top with 268 px x-overlap). Scoped to this ONE rect on this ONE
     level: any other floating solid — including a moved or resized
     band on L006 — fails exactly as before. This is the single
     exception to "`visual` can never be a support" below. Named in
     the checker (`tools/check_levels.py`
     `RULE7_D02_UPPER_BAND_LEVEL` / `RULE7_D02_UPPER_BAND_RECT`,
     `_grounded_solids`) and mirrored in the runtime validator
     (`godot/scripts/level_data.gd` `_vis_grounded_flags`); the two
     must never drift.
   - RULE-7 POLISH CARVE-OUTS (27 Nov 2026 — official parity, same
     visual-face seed pattern as B1(b)): (P-D1-1) L003's narrowed walk
     band [288,482,716,16] is seeded grounded iff exactly that rect AND
     a `visual` mass's bottom touches its top with >= 48 px x-overlap
     (visual [288,340,716,142], bottom y482). (P-D2-13) L008's cap perch
     [576,98,144,16] is seeded grounded iff exactly that rect AND a
     `visual` mass's bottom touches its top with >= 48 px x-overlap
     (top-band visual [576,52,144,46], bottom y98). (P-D2-4) On L009
     only, the ten exact step bands rest on 40 px pillar overlap
     (official 40 px steps), not 48 — scoped to those exact rects.
     (P-D3-2) L014's travelling step rect is now [288,530,96,16] (was
     y533 under D7-4(b)); it rides on the visual mass's face (x-overlap
     >= 48, mass y-span contains the step) — the D7-5(a) visual-face
     carve-out, unchanged in kind. (D7-D8) Door 6: the 18 dynamic
     platforms (L026 A x1, L027 B x4, L028 C piston x1, L029 D squares
     x5, L030 E steps x5 + elevator + s8) float over pits/shafts with
     no solid support (official video) — scoped to the exact (level,
     rect) pairs, named in the checker (`D06_GROUNDING_EXEMPT_RECTS`
     / `_rule7_d06_exempt`) and mirrored in the runtime validator
     (`_vis_rule7_d06_exempt`); the two must never drift. All four are named in the checker
     (`_grounded_solids` `RULE7_D01_L003_BAND_RECT` /
     `RULE7_D02_PERCH_RECT`; `_resting_on` `L009_STEP_BAND_RECTS`;
     `_rule7_d03_step_exempt` `RULE7_D03_STEP_RECT`) and mirrored in
     the runtime validator (`_vis_grounded_flags` `L003_BAND_RECT` /
     `L008_PERCH_RECT`; `_vis_resting_on` `L009_STEP_OVERLAP`;
     `_vis_rule7_d03_step_exempt`); the two must never drift.
   - RULE-7 DOOR-13 CARVE-OUT (01 Dec 2026, D-1 — official parity):
     Door 13's rooms are gravity-flip rooms — the platforms, bars,
     notches, ledges and nubs float with no solid support in the
     official video (only 3 rects are floor-grounded: the L062 floor
     mass, the L064 lower bar, the L065 floor mass — all bottom at
     y720 — plus the L062 w48 wall block, which rests on the floor
     mass with 48 px overlap). The following 39 exact rects are
     SEEDED grounded (checker + runtime validator, same pattern as
     D08-6/D09-6/D12 C7; named `D13_GROUNDING_SEED_RECTS` /
     `_rule7_d13_seed`): L061 all 7 rects (`[48,486,144,46]`,
     `[292,486,140,46]`, `[576,486,142,46]` (falling),
     `[864,486,142,46]`, `[1104,486,144,46]`, `[144,52,48,48]`,
     `[1104,52,46,48]`); L062 the 5 w46 pillars (`[146,388,46,98]`,
     `[386,388,46,98]`, `[624,388,46,98]`, `[864,388,46,98]`,
     `[1104,388,46,98]`) + the 4 top bars (`[100,52,140,48]`,
     `[384,52,48,48]`, `[576,52,142,48]`, `[816,52,142,48]`);
     L063 all 9 rects (`[48,532,48,48]` (stub), `[100,52,140,48]`,
     `[384,52,144,48]`, `[672,52,142,48]`, `[960,52,142,48]`,
     `[244,580,140,48]`, `[528,580,142,48]`, `[816,580,142,48]`,
     `[1152,532,46,48]` (door block)); L064 the 2 ledges
     (`[48,534,144,46]`, `[1104,534,144,46]`), the long bar
     (`[480,582,334,46]`), the drop_bar (`[288,52,44,50]`), the
     nub318 (`[636,52,24,16]`), the wall nub (`[48,256,16,26]`);
     L065 the ceiling band (`[48,52,1200,48]`), the 3 notches
     (`[432,100,48,48]`, `[720,100,46,48]`, `[1008,100,46,48]`),
     the long bar (`[48,246,1054,142]`), the 3 nubs
     (`[292,196,44,50]`, `[576,196,46,50]`, `[864,196,46,50]`).
     The B/C pillar and nub resting overlaps are 44–46 px, below
     the rule-7 ≥ 48 px resting overlap, which is why the pillars
     and nubs are seeded rather than rested. Scoped to these exact
     rects; any other floating solid fails exactly as before. (The
     three unseeded floor rects are grounded as floors — bottom at
     y720 — not by the floating-slab exception: the L065 floor mass
     top y532 is outside the exception's y200–500 band.)
   - `visual`: exempt from grounding and can never be a support,
     seat, pillar, or flank (except the single B1 carve-out above).
8. HUD KEEP-OUT — no DRAWN extent in y < 90: no platform rect (including
   `visual` rects, which are drawn extents), hazard
   rect, saw disc (centre ± r over the full sweep), or pillar home rect
   may have any drawn pixel with y < 90. Spawn feet y >= 134. Door base
   y >= 174. POLISH CARVE-OUTS (27 Nov 2026): (P-D2-15) L008's Stage C
   backdrop visuals have tops at y52 (official), scoped to those four
   exact rects on L008 only. (P-D2-13) L008's cap spawn (646,98) is the
   official Stage C start (feet y98 < 134), scoped to that exact spawn
   on L008 only. (D7-D4) Door 6: L026/L027/L028 ceiling beam
   (4,56,1270,140) and L029/L030 pillars (4,56,140,664) /
   (1150,56,124,664) top y56 (official), scoped to those exact rects
   on L026–L030 only. All are named in the checker (`check_hud_keepout`,
   `L008_STAGE_C_EXEMPT_RECTS` / `L008_CAP_SPAWN` /
   `D06_KEEPOUT_PLATFORM_RECTS`) and mirrored in the
   runtime validator (`validate_visual_rules`); the two must never
   drift. DOOR 13 D-1 (01 Dec 2026): RULE-8 KEEP-OUT — 13 exact rects
   with tops y52 < 90, scoped to those rects on L061–L065 only
   (`D13_KEEPOUT_PLATFORM_RECTS` in the checker `check_hud_keepout`,
   mirrored in the runtime validator): L061 `[144,52,48,48]`,
   `[1104,52,46,48]`; L062 `[100,52,140,48]`, `[384,52,48,48]`,
   `[576,52,142,48]`, `[816,52,142,48]`; L063 `[100,52,140,48]`,
   `[384,52,144,48]`, `[672,52,142,48]`, `[960,52,142,48]`; L064
   `[288,52,44,50]` (drop_bar), `[636,52,24,16]` (nub318); L065
   `[48,52,1200,48]` (ceiling band). (Precedent: D06 ceiling beam
   top y56, D7-D4; D11/D12 tops y52.) Spawn feet (486/486/534/534/
   534) are all ≥ 134 and door bases (484/484/534/534/244) all ≥
   174 — no spawn or door-base carve-out is needed for Door 13.
9. DENSITY FLOOR (harness only): `visual` rects are excluded from both
   band counts and the mass metric (solid-only, as today); `collapsing`
   sections are likewise excluded (they are not `solid`). Every level must
   have >= 2 solid rects
   intersecting the middle band y 170..550, with combined intersected
   width >= 160px — EXCLUDING floor slabs (rects touching y=720 and
   spanning >= 50% of the width) and edge walls (x == 0 or x + w ==
   1280), which must not satisfy the floor by themselves. PLUS a
   CORE-MIDDLE floor: excluding floor slabs and edge walls, every level
   must have >= 2 rects (solid platforms AND/OR decorations) intersecting
   y 310..510, with combined width >= 160px. (The middle floor is
   satisfied by ceiling beams alone; the core-middle floor bans the
   visibly empty middle.) The checker ALSO reports a mass metric (solid
   area fraction + per-column solid coverage) for every level; there is
   NO hard mass threshold — silhouette is judged eyes-on against the
   reference frames. Eyes-on screenshot review is the final density
   judge; these floors only ban empty middles mechanically. POLISH
   P-D2-6 (27 Nov 2026): the CORE-MIDDLE floor is waived for L008
   (open ends, no edge towers — its two tower platforms were deleted),
   scoped to that level only (`RULE9_CORE_EXEMPT_LEVELS` in the
   checker `check_density_floor`). The middle-band floor still applies
   to it; the core-middle floor still applies everywhere else.
   (L007 was removed from this waiver in fix cycle 3, 27 Nov 2026:
   its towers were restored in fix cycle 2, so it passes normally.)
   DOOR 13 D-1 (01 Dec 2026): the CORE-MIDDLE floor is waived for
   L063 (both floors — middle band y170–550: stub 48 + door block 46
   = 94 px < 160; core-middle y310–510: 0 rects), L064 (core-middle
   only — 0 rects in y310–510; the middle-band floor passes: ledges
   288 + wall nub 16 = 304 ≥ 160) and L065 (core-middle only — 1
   rect, the long bar; the middle-band floor passes: long bar 1054 +
   nubs 136 = 1190). Scoped to those levels only
   (`RULE9_D13_EXEMPT_LEVELS` in the checker `check_density_floor`).
   L061 and L062 pass both floors (middle 712 / 278, core 712 /
   278). The official stages are sparse by design — the failures
   are real, not measurement errors.
10. DECORATIONS (harness only, except the runtime draw + key acceptance):
    the `decorations` array, if present, MUST satisfy the Decorations
    section (attachment chain, keep-out, no hazard/spawn/door overlap,
    bounds). The runtime MUST accept files with and without the array,
    MUST draw decorations (tint + background layer), and MUST NOT create
    collision for them. The runtime neither validates nor warns on
    decorations. The harness counts solid + decoration rects together
    for the rule 9 core-middle floor. SHIPPED-FILE RULE: the shipped
    file SHOULD contain zero decorations (strict 2-colour discipline);
    any decoration-bearing shipped level needs explicit Lead approval
    with eyes-on evidence recorded.
11. HAZARD-FAMILY PURITY (harness only, ENFORCED): saw hazards
    appear ONLY in saw-family archetypes (D11, D13, D14, D16, D17,
    D21, D28, D29). Spike-family archetypes carry spikes, pits, and
    pillars only — no saws. The generator publishes the
    archetype→family table; the checker enforces it (`SAW_FAMILY`
    in `tools/check_levels.py`, final MAPPING-V109.md §3 list;
    D34-D44 removed by the 33-door trim, 16 Dec 2026). One scoped
    exemption: L072 (D15) carries 5 `saw` hazards (D15-R11).
    DOOR 13 D-1 (01 Dec 2026): L065 (D13S5V1)
    carries 6 `saw` hazards — D13 is in the saw family. The discs are
    STATIC (no `path`/`swing`); rotation and lethality are
    unmeasured, and the lethal circle (r=24, centres in DESIGN-SPEC
    rev. 2 §6) is what the spec pins.

12. SPIKE-STRIP CAP AND CHAINED PAIRS (harness only — checker
    `tools/check_levels.py` `check_spike_strip_cap` /
    `check_chained_pairs`; the runtime does NOT check either rule).
    (a) STRIP CAP: no dir-up `spikes` strip may be wider than 60 px
    (`MAX_UP_SPIKE_W`). Physics: engine-measured clearance window
    84.7 px minus hero half-width 7.5 px (x2) gives max clearable
    flat-ground strip ~69.7 px; the cap is set at 60 px so a strip is
    jumpable with margin. Any wider up-strip is physically unjumpable
    however it is timed or seated; timing (trigger/period) does not
    exempt a strip, and down/left/right spikes are excluded. Boundary:
    w <= 60 passes, w >= 61 fails. (b) CHAINED PAIRS: for any two
    dir-up strips on the SAME platform, if the pair is CHAINED
    (edge-to-edge gap g + second width w2 <= 97.2 px, the game-true air
    distance D), the chained window W_chain = min(69.7 - w1, 69.7 - w2,
    g - 27.5, 166.9 - w1 - w2 - g) must be >= 15 px; decoupled pairs
    (g + w2 > 97.2) are judged as single strips. F-AUDIT-3 CARVE-OUT
    (user decision, 26 Nov 2026, 01:45 PKT — ALL THREE strips on L010
    approved): L010's three strips — L [144,420,93,14], M
    [530,420,187,14], R [914,420,284,14] — are accepted above the 60 px
    cap, scoped to those three exact rects on L010 only, in the checker
    only (`STRIP_CAP_L010_EXEMPT_RECTS`); the 60 px cap is NOT raised
    for any other strip. No chain carve-out was needed: L-M gap 293 px
    and M-R gap 197 px both exceed the 97.2 px chain threshold, so no
    pair is chained. POLISH CARVE-OUTS (27 Nov 2026): (P-D2-16) L009's
   joined strip [80,420,204,14] is accepted above the 60 px cap, scoped
   to that ONE exact rect on L009 only, in the checker only
   (`STRIP_CAP_L009_EXEMPT_RECTS`). (P-D2-1 / P-D2-10) Three chained
   pairs are accepted below the 15 px chained floor, scoped to those
   exact pairs only (`CHAIN_EXEMPT_PAIRS` in the checker
   `check_chained_pairs`): L006 W+E (gap 6),
   L008 R1+P (gap 10) — both are the official chained pairs at
   their measured gaps. FIX CYCLE 2 (27 Nov 2026): the L007 C2L+C2R
   entry was REMOVED — P-D2-1 was reverted (the restored official
   2 px-gap geometry is unjumpable under frozen physics; the
   footprint-boarding route was proven impossible in the real
   runtime: `kills()` is true on any overlap once the trigger fires,
   so the hero can never stand on C2L's footprint). L007 is back on
   its pre-polish 43 px gap with the two-jump crossing and needs no
   exemption. The 60 px cap and the 15 px chained floor are
   NOT lowered for any other strip or pair.

    POP-UP PHASE SEMANTICS (A1, user decision 26 Nov 2026, 13:39 PKT —
    F-AUDIT-3 fix round 2, recorded here per the rule-12 area because
    rule 12 is where the L010 strips are documented): for pop-up spikes,
    `phase` is the ABSOLUTE first-pop time — L010's strips first pop at
    L 4.8 s / M 5.7 s / R 6.5 s, then every 5.4 s after — and the hazard
    is DOWN until its first pop at `phase` (strict A1, see the spikes
    pop-up timing row above for the full statement and the L111–L160
    qualification). F-AUDIT-3 FIX ROUND 2 GEOMETRY: the R strip was
    narrowed 285 -> 284 px (right edge 1199 -> 1198, inside the
    1196-vs-1199 drawn-vs-data measurement noise band) so the hero
    spawn rect x[1198.5, 1213.5] clears it by 0.5 px; period/on_time/
    phase are UNCHANGED measured values. L010 STAR (Q-B B1): the star
    moved (640,399) -> (760,399), method `walk`, y unchanged; 47.85 px
    from the nearest strip (M), ≥ 40 px from all three strips.

## Hero

- Pure-black silhouette, ~15w x 39h, matching the collision rect
  (feet-aligned). Run-cycle leg animation + landing squash are
  DRAW-ONLY (collision shape unchanged by animation). Colour is a code
  constant (pure black), bypassing the frozen tuning hero colours.
- `visual` (schema v4) is an explicit EXCEPTION to draw == collision:
  a drawn rect with deliberately no collision shape. The hero may
  overlap a `visual` rect (it has no collision).
- Visibility: a thin light outline is drawn ONLY when the level
  background is dark (luminance-gated; threshold + affected palette
  list recorded). Screenshots on the darkest palettes MUST prove the
  hero is visible AND that no outline appears on light palettes.
- A brief hero-less beat follows the level-start transition before the
  hero appears.

## HUD / controls (frozen meanings)

- Top-centre: the door-progress indicator — FIVE small SQUARES
  (pips), 23x23px, y 12..35, pitch 30px, centred on the screen
  (5-pip span x 569..712). Filled = completed stages in the current
  door (official: 2 filled + 3 outlined at progress 2/5); every
  door has 5 stages, so five pips always show. Filled pip = yellow
  fill + dark-red border; unfilled pip
  = dark-red border only (transparent interior). The pips are the
  ONLY top-centre element. The old pixel-font level-number chip is
  REMOVED (v1.0.9 Lane A).
- Top-left: pause button + restart button — SMALL dark-red square
  buttons with yellow glyphs (pause = two bars; restart = square +
  circular arrow; original drawings). Top-right: Skip button
  ("SKIP >>", same dark-red/yellow minimal style), visible ONLY after
  >= 3 deaths in the current level. Skip unlocks the next level
  without marking the current one complete, then returns to the map
  with the played door's picker auto-opened.
- HUD accent colours (dark-red + yellow) are FIXED code constants,
  independent of the level palette, and MUST never clash with any
  palette (proven on gold palettes, the v1.0.3 contrast minor).
- Pause: centred panel with 3 icon buttons (exit to map, restart,
  resume); the game tree is frozen behind it; the HUD stays visible.
- Death: NO game-over screen. Sequence: (1) hero vanishes in a burst
  of small black squares (~6-10px, scattered up/out, ~0.3s); (2) THEN
  "TAP TO RETRY" in yellow pixel font, upper centre (~16% down the
  screen); (3) respawn on TAP (tap-only, NO auto-retry) with full trap
  reset. During the death state the pause + restart buttons are HIDDEN;
  only the top-centre indicator stays. The level stays fully visible
  behind. The `deaths` counter increments synchronously in the death
  frame.
- Win: completing a level saves progress (ID marked complete, next
  level unlocked) and returns to the map with the played door's picker
  auto-opened. There is NO auto-chain into the next level: no stage
  ever auto-advances to the next stage.
- Level select is a WORLD MAP: ONE organic island silhouette (original
  shape/colours) with ONE winding trail; 33 door nodes sit ON the
  trail in shipped order, one chapter at a time (Ch.1 doors 1-16,
  Ch.2 17-30, Ch.3 31-33 plus the bonus door as the 34th node;
  scrollable vertically, snake-like but organic
  — varying x, no rigid grid), joined by thin crack-style path lines;
  the current door glows with a triangle marker; completed doors show a
  check; locked doors are dimmed + show a lock + are unclickable.
  Tapping a door opens its stage picker: a dismissible overlay (close X
  + tap-outside to close) listing that door's stages — one stage = one
  level — with the obstacle type as the picker subtitle. There is no
  auto-select and no NEXT button in the picker; tapping a stage plays
  exactly that level. After a win or a skip, the map returns with the
  played door's picker auto-opened (TTState.return_door); pause-exit
  returns to the plain map with no picker open. A stage never
  auto-advances to the next stage. Door state is derived from the save,
  never stored per door: a door is unlocked iff its first stage index
  <= highest_unlocked; the current door is the door of
  highest_unlocked; a door is done iff all of its stage IDs are in the
  completed set. Big chunky pixel-font "TRAP TOWER" title + "Made by
  Ahmed" visible on first view; settings wrench top-right. Settings
  (sound toggle + music volume + close) live on the map screen only.
- Touch controls (EVERY level, overlaying the play area — NO solid
  bar): THREE large transparent outlined shapes in the level's light
  colour (the lighter of bg/trap): left chevron, right chevron, and a
  LARGER up/roof chevron for jump. Transparent fill; fill-on-press
  feedback; generous hitboxes (larger than the drawn outlines). Jump
  chevron is the largest. Multi-touch: move + jump simultaneously. No
  button-occlusion rule: geometry may sit behind the transparent
  outlines (as in the reference); eyes-on review checks bottom-corner
  readability. Never a house/roof shape for jump — the jump control is
  an up CHEVRON.
- Transitions: an ORIGINAL wipe (two panels / iris in the accent
  colour — NOT the reference's mouth shape) between map↔level and on
  level complete. Duration ~0.25s. Probes handle the delay explicitly.
- Pixel font: ALL in-game text (title, TAP TO RETRY, door numbers,
  SKIP, settings labels, map labels) in a chunky code-drawn bitmap
  pixel font with ORIGINAL glyphs (no binary assets). Charset: A-Z,
  0-9, space, `>`, `:`, `-`, `!`, `.`, `'`, `/`, plus any glyph the
  inventoried strings require (glyph inventory + coverage probe
  required). Legibility proven by screenshots at every size used.
- Palette discipline: strictly 2 colours per level (bg + solid) +
  BLACK (hero, particles) + WHITE (door) + fixed dark-red/yellow HUD
  accents. No other colours in level geometry. Teeth and saws draw in
  the solid colour. The map has its own fixed palette (it is not a
  level).
- No other in-level HUD: no deaths, timer, or score on the play screen.

## Structure (v1.0.5 door structure)

- Levels ship grouped into 33 doors on the island map (165 stages
  total; one stage = one level). TRIMMED 16 Dec 2026 by user order:
  doors 34-44 (L166-L216) were built as level data (doors closed
  in verification) and removed by that order; Doors 34-44 are not
  built in the shipped game. Doors 1-33 (L001-L165) are unchanged.
  Each door shares one obstacle type (template) and one palette (door N = palette N-1, doors 31-33 use
  palettes 74-76). All 33 templates are distinct — no two doors
  share an obstacle type. The grouping is the frozen door table in
  `godot/scripts/door_map.gd` (class `TTDoorMap`); never derive a
  door from the level index by arithmetic. Every door has 5 stages;
  door 33 (keyloc, L161-L165) is the final door. Chapters: Ch.1
  doors 1-16, Ch.2 doors 17-30, Ch.3 doors 31-33. Chapter keys:
  12 total (5+5+2; Ch.3 = L153 + L158 after the trim), all 12
  table spots holding a key object since the 16 Dec 2026
  keys-splice (house placements at the 10 formerly missing spots;
  open render, hidden in nightmare, `keys` array not mirrored).
  Fix cycle 2 (17 Dec 2026): all 12 chapter spots + 9 door-local
  keys are exact-pinned in both validators (`KEY_PINS` in
  `tools/check_levels.py` / `godot/scripts/level_data.gd`) —
  deleted/moved/duplicated key, a key on a non-table level, or
  a key inside a solid platform is a hard error; L026's key
  moved to (116,464), behind spawn and clear of its star.
  Bonus door
  is the 34th door (50 stars). Within a door, the stages are
  variants of the one gimmick; no ordering claim is made about the
  slots. Historical counts below (216/44) in dated door records are
  records of their time, not current totals.

| Door | Template | Levels | Palette |
|---|---|---|---|
| D1 | pitfall | L001-005 | 44 |
| D2 | spike-hops | L006-010 | 1 |
| D3 | saw-runs | L011-015 | 2 |
| D4 | popup-spikes | L016-020 | 3 |
| D5 | triggered-spikes | L021-025 | 4 |
| D6 | triggered-pillars | L026-030 | 5 |
| D7 | periodic-pillars | L031-035 | 6 |
| D8 | swing-saws | L036-040 | 7 |
| D9 | patrol-saws | L041-045 | 8 |
| D10 | gap-saws | L046-050 | 9 |
| D11 | spiked-columns | L051-055 | 10 |
| D12 | dashed-chains | L056-060 | 11 |
| D13 | falling-floors | L061-065 | 12 |
| D14 | tilting-blocks | L066-070 | 13 |
| D15 | moving-bridges | L071-075 | 14 |
| D16 | mover-chains | L076-080 | 15 |
| D17 | ceiling-spikes | L081-085 | 16 |
| D18 | wall-spikes | L086-090 | 17 |
| D19 | step-climbs | L091-095 | 18 |
| D20 | double-gaps | L096-100 | 19 |
| D21 | pit-bridges | L101-105 | 20 |
| D22 | gauntlets | L106-110 | 21 |
| D23 | timed-mixes | L111-115 | 22 |
| D24 | pillar-alleys | L116-120 | 23 |
| D25 | pillar-forests | L121-125 | 24 |
| D26 | grand-mixes | L126-130 | 25 |
| D27 | mover-lifts | L131-135 | 26 |
| D28 | tower-descents | L136-140 | 27 |
| D29 | reversed-runs | L141-145 | 28 |
| D30 | skyline-city | L146-150 | 29 |
| D31 | drop-shafts | L151-155 | 30 |
| D32 | zigzag-descents | L156-160 | 31 |
| D33 | keyloc | L161-165 | 76 |

## Part B (v1.0.5) — redesigned doors: mechanics + per-door ramp

The 2026-11-19 type-uniqueness audit found 26 of 44 doors duplicated
another door's mechanic (13 PASS / 5 BORDERLINE / 26 FAIL). Part B
regenerated the flagged doors' builders (same schema kinds/fields, no
new kinds). Template NAMES above are frozen identifiers (they appear in
`godot/scripts/door_map.gd` and in shipped `levels.json`); the MECHANIC
column below is what actually changed. "Distinct" means a different rule
the player must learn, not a different position/shape/count.

### Per-door ramp (new in Part B)

Every regenerated door carries slot-indexed tables inside its
`v3_dXX` builder: hazard count non-decreasing, timing periods
decreasing, speeds/leads tightening, and clear widths shrinking across
slots 1→5. The ramp is per-door (no global ramp parameter exists).
Where a count deviates from monotone (a seat proved unbuildable under
the frozen checker/autopilot), the deviation is recorded honestly
below — the ramp tables are the builders' actual tables, not targets.

| Door | Part B mechanic (rule the player must learn) | Ramp (slots 1→5) |
|---|---|---|
| D01 | Dropping-floor pit + animated stems (v5, Door 1 Option B — the v1.0.9 "Blink pit (dashed)" text is stale and superseded): S1/S2 extend-stems, S3 slide-stem, S4/S5 dropping-floor sections the hero outruns; S4/S5 spikes are checker-forced and out of scope. | extend 600 px/s (S1, S2 stem2) / 300 px/s (S2 stem1); slide 384 px/s, dx −192; collapse sweep 333 px/s, triggers S4 545 / S5 400. |
| D08 | Saw-bridge: a STATIC floor-grazing saw on a narrow bridge over a pit — jump the pit while clearing the saw. (Moving/patrol saws are unbuildable under the frozen checker+autopilot; see run ledger.) | saw r [18,20,20,22,22]; pit_w [160,160,160,140,140]. |
| D09 | Raised walkway: static saws grazing an elevated walkway, gaps below. | n_saws [1,2,2,2,3] (S4 capped at 2: 3 saws at 120px centres make the bot jump into the next disc). |
| D10 | Pier saw: a STATIC saw on a mid-gap solid pier; path is dashed/falling stones. | stone stand [1.4,1.2,1.2,1.0,1.0]; period [3.0,2.8,2.8,2.6,2.6]. |
| D14 | Tilting stone + periodic popup on the same divider, simultaneous. (Distinctness rests on the popup pairing; tilting alone equals D13's falling.) | stand [2.0,1.8,1.8,1.6,1.6]; popup period [3.4,3.0,3.0,2.6,2.6], on [1.6,1.4,1.4,1.2,1.2]. |
| D16 | Chained movers: one horizontal slide + one vertical bob per slot; board the slide by a 40 drop, never flush. | period [3.8,3.6,3.6,3.4,3.4]; bob dy [40,50,50,60,60]. |
| D17 | Ceiling teeth at jump height over raised ground, every level (don't jump high here). | teeth groups [3,5,5,5,5] (S5 lost a group to the beam Blocker law). |
| D18 | Drop-shaft: fall a narrow shaft, climb in, door on the shaft floor; side teeth at jump height in the shaft. | shaft width [260,240,240,220,220] (narrowing); teeth height [40,48,48,56,60]. |
| D20 | Sync pairs: both gap stones crossed in ONE jump arc (linked pair via geometry, no new field). | dashed period [3.0,2.8,2.8,2.6,2.6], on [2.0,2.0,1.8,1.8,1.6]; falling/tilting stand [1.4,1.2,1.2,1.0,1.0]. |
| D21 | Pit-bridge + triggered pillar over the divider (pillar lands as a block to jump over). S3/S5 use a periodic pillar instead (a triggered pillar would land buried / overshoot). | pillar speed [700,750,800,850,900]; stand [1.4,1.2,1.2,1.0,1.0]. |
| D22 | Twin columns + popup: two 24-tall columns 6px apart cleared in ONE jump arc, plus a periodic popup past the landing. (36-tall twin pairs are unjumpable; rule 11 forbids saws here.) | popup period [3.4,3.0,3.0,2.6,2.6], on [1.6,1.4,1.4,1.2,1.2]; pair count [1,1,1,2,2]. |
| D23 | Popup UNDER the pillar's fall column: two different clocks in the same space. | pillar period [4.4,4.0,4.0,3.6,3.6]; popup period [3.4,3.0,3.0,2.6,2.6]. |
| D24 | Overlapping drop zones: a triggered pillar (40w) + a periodic pillar (60w) overlapping 10px — one continuous danger zone, no safe gap. | periodic period [4.4,4.0,4.0,3.6,3.6]; triggered speed [600,650,650,700,700]. |
| D25 | Three overlapping pillars (triggered + periodic + triggered, 120px continuous zone). | same as D24. |
| D26 | Pier + static saw + dashed stone after the pier (saw seated on a solid pier, never over a dashed stone — saw touch is checked against SOLID rects only). | saw r [22,22,24,24,26]; dashed period [3.0,2.8,2.8,2.6,2.6], on [2.0,2.0,1.8,1.8,1.6]. |
| D27 | Elevator restored: a mover (dy=-200) carries the player to a 440 ledge. (Required mover rides are autopilot-provable: strategy 2, 0 deaths.) | mover period [3.8,3.6,3.6,3.4,3.4]; ledge strips tighten per slot. dy stays -200 in every slot (changing it moves the ledge and breaks beam clearance). |
| D29 | Reversed, triggered strips armed from the right DOMINANT in every level + columns. (Mechanic is D05's triggered strip, mirrored; distinctness rests on the reversed route + column pairing.) | triggered count [2,3,3,4,4]; lead [160,140,140,120,120] (decreasing = tighter). |
| D30 | Descending slots (1,3,5) only: tower-floor static strips become periodic popups. Ascending slots (2,4) unchanged. | descending popup count [2,3,4]; period [3.4,3.0,2.6], on [1.6,1.4,1.2]. |
| D32 | Tower floors ALTERNATE solid/dashed (floor1 solid, floor2 dashed, floor3 solid, floor4 dashed). Distinct from D39 (all dashed) and D28 (all solid). | dashed period [3.2,3.0,3.0,2.8,2.8], on [2.2,2.0,2.0,1.8,1.8]. |
| D33 | Keyloc: hidden-key locations episode (same five stages as D32, door-local counter). | template keyloc, palette 76. |

D01 supports (v5, Door 1 Option B): walk bands ground via hidden solid
pillars (draw:false, top 482, bottom 720 = FLOOR_Y), 48 px overlap
except L003's 94/96 px. L001 band [144,1148] via [864,912]; L002 joined
band [146,1148] via [816,864] + [1024,1072]; L003 joined band [144,1004]
via [576,670] + [768,864]; L004 left solid [240,336] via the NEW hidden
pillar [240,482,48,238], collapsing [336,768] via [336,384], right solid
[768,1052] via [864,912]; L005 collapsing [144,718] via the narrowed
hidden pillar [144,482,48,238] (the live block [144,700] w556 narrowed —
a full block would keep solid collision under the whole section), right
solid [718,1148] via [912,960]. Animated stems are `visual` and never
supports; stem rects need not coincide with support rects (L002 stem2
[960,1008] has no support counterpart).

### O2 mass (Part B)

Where a flagged door was regenerated, massive solid slabs are preferred
over thin ~12px beams (steps, plateaus, piers, bridges). Full O2 overhaul
(replacing beams with slabs everywhere) is out of scope — beams are
needed for grounding, and unflagged doors were not redesigned for mass
alone.

### Honest distinctness gaps remaining (Part B)

- D14: distinctness rests on the tilting+popup pairing; if the auditor
  still calls it a duplicate of D13, it needs a coordinator ruling
  (a rising stone needs a NEW kind = schema change).
- D29/D43: the mechanic is D05's triggered strip, mirrored; distinctness
  rests on the reversed route + the second element (columns for D29,
  saws for D43). If the auditor still calls them D05-mirrored, that is
  a coordinator ruling, not a builder fix. (D43 removed in the
  33-door trim, 16 Dec 2026; D29 remains.)
- D37: the mechanic converges with D03 (static saws under a beam); the
  corridor is visual identity. (D37 removed in the 33-door trim.)
- D18: distinctness from D31 rests on the narrow block-gap geometry
  (the shaft is D31's vertical-fall pattern with a climb-in and the
  door on the shaft floor).
- D08: D01 (pit) + D03 (static saw), not a wholly new kind; pendulum
  timing is lost (moving saws are unbuildable).
- Candidate levels carry IDs of the form `D{archetype:02d}S{slot}V{variant}`
  and are assembled into the shipped file by `tools/assemble_levels.py`
  (first passing variant per archetype/slot; incomplete archetypes
  contribute only their passing slots — no whole-group drop).
  Trimmed 16 Dec 2026: archetypes 1-33 only, target/minimum 165,
  no spare top-up; below 165 the assembly FAILS loudly.
  ID ASSIGNMENT IS FROZEN: shipped IDs L001..L165 follow archetype-major
  order (D01S1..D33S5 in order). The assembly mapping file records the exact
  ID→(archetype,slot,variant) table. The shipped file is re-verified
  end-to-end after assembly; the verified count is read from the shipped
  file's own verification report, never from the candidates report.
- Save compatibility: SAVE_VERSION is 5 (bumped 16 Dec 2026 by the 33-door trim: v4 saves can carry L166-L216 entries that would falsely unlock Nightmare/TOWER MASTER/celebration at TOTAL_LEVELS=165, so v4 saves are ignored, fresh progress, never migrated; previously 4, bumped 25 Nov 2026 by the Door-3 renumber, user decision D7-1(d) / coordinator decision §9-1 (A)). Unlock derives from the
  highest unlocked INDEX, which survives regeneration correctly; door
  state is derived from it (see Level select above), so no per-door
  state is stored. The completed-ID checkmarks may map to different
  geometry after a regeneration — accepted as cosmetic (documented in
  the run ledger). A save-version bump wipes the user's unlock
  progress — accepted under (A); the parent must confirm with the user before release that no v1.0.9 progress is worth keeping.

## Example (minimal teaching level)

```json
{
  "id": "L001", "palette": 4, "template": "walk-to-door", "variation": "base",
  "spawn": {"x": 70, "y": 680}, "door": {"x": 1210, "y": 680},
  "platforms": [{"x": 0, "y": 680, "w": 1280, "h": 40, "kind": "solid"}],
  "hazards": []
}
```
