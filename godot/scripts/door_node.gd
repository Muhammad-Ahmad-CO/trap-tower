class_name TTDoor
extends Node2D

# Grey door, NO outline (Doors 1-3 polish P-EW-1, 27 Nov 2026).
# The WIN/TRIGGER rect stays the schema constant 36x54
# (TTuning.DOOR_W / DOOR_H — door_rect() below, used by the
# runtime win check and the checker; widening it would newly
# violate the L010 door safe zone, so it is NOT touched). The
# DRAWN assembly is wider, per Lane C's measurement (official
# inner panel 32x36-40, full assembly ~50x52): a dark frame
# 50x52 with a grey inner panel 32x40, the panel base on the
# walk line (centre.y). Node sits at origin; drawing uses
# level-space coordinates. centre = door centre/base point.
# Trigger rect = win rect only; the visual frame overhangs it
# by 7 px per side (draw-only, no collision).

var centre := Vector2.ZERO
var door_w := TTuning.DOOR_W
var door_h := TTuning.DOOR_H
# Visual assembly (draw-only; door_rect() is unchanged).
const VIS_W := 50.0
# Recheck fix round 3 cycle 2 (F-SK12): the drawn PANEL width is
# a per-door variable, not a constant -- the official D21 doors
# measure a 34 px opening (tight mask; 36-37 with AA edges),
# not the shipped 32. The builder sets panel_w = 34 for L101-L105
# only; every other door keeps 32 (see level_builder.gd).
var panel_w := 32.0
# Door 24 recheck fix round 1 (10 Dec 2026, V-2): the drawn PANEL
# vertical offset (px, 720-space; default 0). The shared renderer
# draws the panel bottom-aligned (base-40..base); only L117's
# official white is top-aligned ([622,654]x[50,86] vs the shipped
# y62-101 at base 102). The builder sets panel_dy = -12 for L117
# only; every other door keeps 0 (draw-only; the trigger rect and
# the frame are untouched).
var panel_dy := 0.0
# Door 10 (30 Nov 2026, DESIGN-SPEC rev. 3.1 §8 #9): the measured
# door is 48x48 (light interior 32x40), NOT the schema 36x54. The
# moving doors (L046-L050) draw at the MEASURED 48 wide -- the
# builder sets draw_w = 48 when door_motion is present; every other
# door keeps the shipped 50. The trigger rect stays 36x54 either
# way (see the header comment -- widening it would newly violate
# the L010 door safe zone). Recorded deviation, not a silent
# resize: see verification/redesign-v110/door10/REPORT.md.
var draw_w := VIS_W
# Door 10: live state, owned by the runtime (level_runtime.gd).
# `active` false = the door is absent (sunk out / not yet
# materialized / dissolved) -- door_rect() is empty so the win
# check cannot fire, and _draw draws nothing. `sink_dy` = how far
# the door has sunk below its base (L049/L050 sink-outs); it shifts
# both the drawn assembly and the trigger rect, so the win
# disables naturally as the door sinks below the floor. `fade` =
# dissolve alpha (L046 final teleport, 0.4 s).
var active := true
var sink_dy := 0.0
var fade := 1.0
# Door 17 D17-4 (03 Dec 2026): sunk door (Stage A only). While sunk
# the door draws as a 22x16 platform-green bump (top 14 px above
# the base line) and door_rect() stays empty (active is false), so
# the win cannot fire. The runtime raises it on flee 2 (set_sunk
# false + set_active true). The builder passes the platform colour
# via set_sunk_colour; the default is the D17 platform green.
var sunk := false
var sunk_col := Color.html("#6E9826")
# R-D2 fix (28 Nov 2026, Door-5 recheck): frame height 48, not 52.
# The official arch rises 8 px above the 32x40 panel (measured fresh
# on official frames for Doors 2, 3, 4 and 5: rise 8 px in 720-space
# on every measurable door); ours rose 12 px. Frame top is now
# centre.y - 48, i.e. 8 px above the panel top (centre.y - 40).
# Draw-only: trigger rect (36x54) and collision are untouched.
const VIS_H := 48.0
const PANEL_H := 40.0
const FRAME_COL := Color(0.25, 0.25, 0.25)
const PANEL_COL := Color(0.78, 0.78, 0.78)
var fill := PANEL_COL
var outline := Color(0.04, 0.12, 0.27)
# Door 20 fix round 1 (F-M1, 05 Dec 2026): a decoy door is drawn
# but never wins. `active` gates BOTH drawing and the trigger rect,
# so the old `set_active(false)` hid the decoy entirely (0 px in the
# rest shot; the official shows it). `visual_only` draws the door
# while keeping door_rect() empty -- the win check still reads only
# the main door. Set by the builder for the L096 decoy only.
var visual_only := false
# Door 20 (spec-fix round, 05 Dec 2026, rev. 3.2 / DATA-20):
# the frame colour. Default FRAME_COL (grey) — every door
# outside Door 20 keeps the grey frame (Doors 1-3 polish
# P-EW-1). The builder overrides it to the platform colour
# for L096-L100 only (set_frame_col): the official D20 doors
# are framed in the platform green #3A6857 (measured fresh on
# all five official stage frames — the frame edges are
# [58,104,87], zero grey pixels in any D20 door frame).
var frame_col := FRAME_COL
# Recheck fix round 4, cycle 1 (R3-A1 / V-R3-3 / SK3-1, 09 Dec 2026):
# the official D21 doors are FLAT-TOPPED, not semicircular arches.
# Measured fresh on all five official stage frames (loose mask):
# frame top at base-46 (not base-48), flat top 34 px wide with
# chamfered shoulders flaring 1 px/row/side to the full 46 px span
# (top-row spans 34, then 36/42/46 at +2/+4/+6 rows -- a straight
# chamfer fits within 1 px; the Verifier's radius-57 circle is 3 px
# too narrow per side at +2 rows, so the chamfer, not the circle,
# ships). Panel top at base-40 (rise 6, not R-D2's 8 -- R-D2 measured
# Doors 2-5, never D21), rounded per the measured profile
# (20/30/34 px wide at +0/+2/+4 rows), extending 2 rows below the
# base; frame legs extend below the base (per-door d21_leg_ext); the
# doorway recess (L102 bg-pale flanks, L105 light band) is overpainted
# from d21_recesses. The whole drawn assembly is shifted +1 px right
# vs the dict centre (measured: official frame [cx-22, cx+23], mine
# was [cx-23, cx+22]); L104 additionally shifts -2 (d21_cx_dx) with
# a further -2 on the left leg only (d21_leg_left_dx) -- official
# L104 frame [662,709] vs the other doors' [cx-22, cx+23]. L105's
# assembly top sits 2 rows lower than the other four doors'
# (frame top base-44, panel top base-38, rise 6 preserved; the
# below-base structure is NOT shifted) -- d21_top_dy = 2, with the
# panel flare [26, 26, 30, 30] (official strict-grey spans y488-492)
# instead of the default [20, 25, 30, 32] (SK4-1, fix round 4
# cycle 2: re-measured fresh from official frames with both the
# strict 3-class mask and a blend-aware subpixel edge estimate;
# the cycle-1 "sampling-phase AA" reading is refuted -- official
# panel-top edge y487.5 vs mine y485.5, frame-top edge y481.5 vs
# mine y479.5, while L101-L103 agree within 0.21 px).
# All D21-only: the builder sets d21_flat for L101-L105 only;
# every other door keeps the shipped circle+rect assembly below.
# Trigger rect and collision are untouched (draw-only).
var d21_flat := false
# Door 31 D31 (15 Dec 2026): flat panel-only door -- rect
# panel 34x40 in `fill`, bottom=base, NO standard arch frame
# (spec 3.5). Builder sets it for L151-L155 only; the L155
# frame border is drawn by d31_layer under this panel.
var d31_flat := false
# Door 26 D26 (11 Dec 2026): inverted door draw (flat top, rounded
# bottom) for the permanent-inversion levels L126-L130.
var door_inverted := false
# Door 26 recheck fix round 1 (11 Dec 2026, F1 / DATA-19):
# the five Invert doors draw the thin flat-top OUTLINE assembly
# (34x40 white panel top-aligned at base-54, 2-px side strips
# + flat 36x4 bottom band, outer span 46) instead of the solid
# 50-wide shield the inverted branch draws. D26 only.
var d26_outline := false
var d21_cx_dx := 0.0
var d21_leg_left_dx := 0.0
var d21_leg_ext := 0
var d21_top_dy := 0
var d21_panel_flare: Array = []
var d21_recesses: Array = []
var d21_recess_col := Color(0.76, 0.84, 0.56)


func setup(door_dict: Dictionary, _tuning: Dictionary) -> void:
	centre = Vector2(float(door_dict.get("x", 0)), float(door_dict.get("y", 0)))
	# Drawing only: door above platforms (z 0), below hazards (z 10).
	z_index = 1
	# Size, fill and outline are schema/code constants; the tuning
	# argument is kept for call compatibility and deliberately unused.
	door_w = TTuning.DOOR_W
	door_h = TTuning.DOOR_H


func door_rect() -> Rect2:
	if not active:
		return Rect2()
	return Rect2(centre.x - door_w * 0.5, centre.y - door_h + sink_dy, door_w, door_h)


# Door 10: runtime setters (level_runtime.gd drives the moving
# door each physics frame). Each one redraws immediately.
func set_live_centre(c: Vector2) -> void:
	centre = c
	queue_redraw()


func set_active(a: bool) -> void:
	active = a
	queue_redraw()


func set_sink(dy: float) -> void:
	sink_dy = dy
	queue_redraw()


func set_fade(f: float) -> void:
	fade = clampf(f, 0.0, 1.0)
	queue_redraw()


# Door 17 D17-4: sunk/raised state (flee_teleport only). The colour
# is set once by the builder; the runtime only flips the flag.
func set_sunk(s: bool) -> void:
	sunk = s
	queue_redraw()


func set_sunk_colour(col: Color) -> void:
	sunk_col = col
	queue_redraw()


# Door 20 DATA-20 (spec-fix round, 05 Dec 2026): override the
# frame colour (default FRAME_COL grey). The builder calls this
# for L096-L100 only, with the level's platform colour.
func set_frame_col(col: Color) -> void:
	frame_col = col
	queue_redraw()


func _draw() -> void:
	# Door 17 D17-4: a sunk door draws ONLY the 22x16
	# platform-green bump (top 14 px above the base line, 2 px into
	# the floor); no frame, no panel, no light. Fade 0 hides it
	# entirely (flee-1 hidden window). door_rect() stays empty
	# while sunk (active is false), so the win cannot fire.
	if sunk:
		if fade <= 0.0:
			return
		var sc := sunk_col
		sc.a *= fade
		draw_rect(Rect2(centre.x - 11.0, centre.y - 14.0, 22.0, 16.0), sc)
		return
	if (not active and not visual_only) or fade <= 0.0:
		return
	var base_y := centre.y + sink_dy
	# Recheck fix round 4, cycle 1 (D21 only): flat-topped door
	# assembly -- see the d21_* vars above. Every other door keeps
	# the shipped circle+rect assembly below.
	if d21_flat:
		_draw_d21(base_y)
		return
	if d31_flat:
		var pc31 := fill
		pc31.a *= fade
		draw_rect(Rect2(centre.x - panel_w * 0.5, base_y - PANEL_H,
			panel_w, PANEL_H), pc31)
		return
	# Door 26 D26: inverted door -- flat top, rounded bottom (the
	# arch flipped: rect + bottom circle instead of top circle +
	# rect). Frame and panel keep their shipped sizes.
	if door_inverted:
		# Door 26 recheck fix round 1 (F1 / DATA-19): the five
		# Invert doors draw the thin flat-top outline assembly
		# instead of the solid shield (the official frame is a
		# 46-wide outline, the white panel top-aligned at
		# base-54, not bottom-aligned). D26 only; every other
		# inverted door keeps the shield below.
		if d26_outline:
			_draw_d26(base_y)
			return
		var ifr := draw_w * 0.5
		var ifc := frame_col
		ifc.a *= fade
		draw_rect(Rect2(centre.x - ifr, base_y - VIS_H, draw_w, VIS_H - ifr), ifc)
		draw_circle(Vector2(centre.x, base_y - ifr), ifr, ifc)
		var ipr := panel_w * 0.5
		var ipc := PANEL_COL
		ipc.a *= fade
		draw_rect(Rect2(centre.x - ipr, base_y - PANEL_H, panel_w, PANEL_H - ipr), ipc)
		draw_circle(Vector2(centre.x, base_y - ipr), ipr, ipc)
		return
	# P-EW-1: dark frame arch (50x52) + grey inner panel arch
	# (32x40), both based on the walk line (centre.y). No outline
	# strokes anywhere — the official door has none.
	# Door 10: draw_w 48 for the moving doors (measured); the frame
	# is draw_w wide and VIS_H tall, the panel stays 32x40, and the
	# whole assembly sinks by sink_dy.
	# Door 20 DATA-20: the frame uses frame_col (grey by default;
	# the builder sets it to the platform colour for L096-L100).
	var fr := draw_w * 0.5
	var fcy := base_y - VIS_H + fr
	var fc := frame_col
	fc.a *= fade
	draw_circle(Vector2(centre.x, fcy), fr, fc)
	draw_rect(Rect2(centre.x - fr, fcy, draw_w, VIS_H - fr), fc)
	var pr := panel_w * 0.5
	var pcy := base_y - PANEL_H + pr + panel_dy
	var pc := PANEL_COL
	pc.a *= fade
	draw_circle(Vector2(centre.x, pcy), pr, pc)
	draw_rect(Rect2(centre.x - pr, pcy, panel_w, PANEL_H - pr), pc)


# Recheck fix round 4, cycle 1 (D21 only): the flat-topped door
# assembly. All coordinates are integer pixel rows in level space;
# base_y is the walk line (the frame's last pixel row is base_y - 1,
# the panel extends 2 rows below it, the legs d21_leg_ext rows).
# Frame: flat top 34 px at base-46 (base-44 for L105, d21_top_dy),
# 1-px rows chamfering 1 px/side per row (clamped per side, so
# L104's extra-long left chamfer works), then the straight leg rect
# to the base. Panel: 1-px rows of widths [20, 25, 30, 32] from the
# base-40 top ([26, 26, 30, 30] from the base-38 top for L105,
# d21_panel_flare), then the body rect (34 px) to base+2. Leg
# strips: 6 px wide at the frame edges, base..base+leg_ext.
# Recess: overpainted first (under legs/panel by construction --
# the rects never overlap them).
func _draw_d21(base_y: float) -> void:
	var dx := d21_cx_dx
	# Integer shifted centre: the official assembly sits +1 px right
	# of the dict centre (frame [cx-22, cx+23]); L104 shifts -2 more.
	var pcxi := int(centre.x) + 1 + int(dx)
	var ftop := int(base_y) - 46 + d21_top_dy
	var ftl := pcxi - 17
	var ftr := pcxi + 16
	var fl := pcxi - 23 + int(d21_leg_left_dx)
	var fr := pcxi + 22
	var fc := frame_col
	fc.a *= fade
	var rc := d21_recess_col
	rc.a *= fade
	for r in d21_recesses:
		var rr := r as Rect2
		draw_rect(Rect2(centre.x + rr.position.x, base_y + rr.position.y, rr.size.x, rr.size.y), rc)
	# Frame: chamfer rows, then the leg rect.
	var n := maxi(ftl - fl, fr - ftr)
	for d in range(n):
		var xl := maxi(ftl - d, fl)
		var xr := mini(ftr + d, fr)
		draw_rect(Rect2(float(xl), float(ftop + d), float(xr - xl + 1), 1.0), fc)
	draw_rect(Rect2(float(fl), float(ftop + n), float(fr - fl + 1), float(int(base_y) - (ftop + n))), fc)
	# Panel: flared rows, then the body rect to base+2.
	var pc := PANEL_COL
	pc.a *= fade
	var ptop := int(base_y) - 40 + d21_top_dy
	var pwidths: Array = [20, 25, 30, 32] if d21_panel_flare.is_empty() else d21_panel_flare
	var plefts: Array = []
	for w in pwidths:
		plefts.append(pcxi - int(w) / 2)
	for i in range(4):
		draw_rect(Rect2(float(plefts[i]), float(ptop + i), float(pwidths[i]), 1.0), pc)
	draw_rect(Rect2(float(pcxi - 17), float(ptop + 4), 34.0, float(int(base_y) + 2 - (ptop + 4))), pc)
	# Leg strips below the base.
	if d21_leg_ext > 0:
		draw_rect(Rect2(float(fl), base_y, 6.0, float(d21_leg_ext)), fc)
		draw_rect(Rect2(float(fr - 5), base_y, 6.0, float(d21_leg_ext)), fc)


# Door 26 recheck fix round 1 (11 Dec 2026, F1 / DATA-19):
# the Invert doors' flat-top outline assembly, measured fresh
# from the official video (recheck/fix-round1/design/
# measure_f1_sides.py, frames.log). Integer rows, same +1
# centre convention as _draw_d21. White panel 34 wide x 40
# tall, top-aligned at base-54 (panel_dy=-14, panel_w=34);
# frame = two 2-px vertical side strips at centre+/-(21-23)
# running base-54..base-12 plus a flat 36x4 bottom band at
# base-12..base-9; outer span 46 (draw_w). No band above the
# white, no bottom semicircle. Draw-only: the collision rect
# and the win trigger are unchanged.
func _draw_d26(base_y: float) -> void:
	# Door 26 recheck fix round 1, CYCLE 2 (G14): the +1 centre
	# convention must be MIRROR-AWARE. The door centre is at a
	# half-integer (L126: 1166.5), so +1 in both modes lands the
	# NM assembly 2 px from the mirrored normal assembly (G14
	# 0.99945, 504 px). +1 normal / -1 nightmare makes the mirror
	# of pcxi exactly 1280 - pcxi, so every rect mirrors exactly;
	# the normal-mode render is unchanged.
	var pcxi := int(centre.x) + (1 if not TTState.nightmare else -1)
	var top := int(base_y) - 54
	var bot := int(base_y) - 12
	var fc := frame_col
	fc.a *= fade
	var pc := PANEL_COL
	pc.a *= fade
	# White panel: [cx-17, base-54, 34, 40].
	draw_rect(Rect2(float(pcxi - 17), float(top), 34.0, 40.0), pc)
	# Side strips: [cx-23, base-54, 2, 42] and [cx+21, base-54, 2, 42].
	draw_rect(Rect2(float(pcxi - 23), float(top), 2.0, float(bot - top)), fc)
	draw_rect(Rect2(float(pcxi + 21), float(top), 2.0, float(bot - top)), fc)
	# Flat bottom band: [cx-18, base-12, 36, 4] -- symmetric about
	# the centre (cycle 2, G14: the old [cx-19, cx+17) was centred
	# at pcxi-1 and mirrored 2 px off). Still 36 wide.
	draw_rect(Rect2(float(pcxi - 18), float(bot), 36.0, 4.0), fc)
