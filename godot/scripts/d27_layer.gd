class_name TTD27Layer
extends Node2D

# Door 27 (12 Dec 2026, DESIGN-SPEC rev. 3 section 10): the draw-only
# layer for the runtime-managed Rhythm visuals -- the L131 rolling
# saw disc, the L135 rain drops and (rev. 5, recheck fix round 2
# S-1) the L134 pulse-HI serrated teeth strips. The runtime (level_runtime.gd
# _d27_step) owns all the state and hands this layer a plain items
# array each frame via set_items(); this node only draws. No physics,
# no killing, no timers -- a saw / drop that is drawn here is drawn
# because the runtime says it exists this frame. (The D22 TTBombLayer
# precedent: runtime-owned state, draw-only layer, z 10.)
#
# Items are Dictionaries with a "kind" key:
#   {"kind": "saw", "cx": float, "cy": float, "r": float}
#     The rolling saw (rev. 6, recheck fix round 3 N-2): a gear
#     disc -- 36 shallow teeth (inner radius r*0.94; official
#     edge radius 46-50 px in 360 around r~46.5, serration
#     depth ~2-4 px in 360) with a rose centre hole (official
#     hole bbox ~14x14 in 360 = ~28x28 in 720, area ~126 in
#     360). This draw is scoped to the L131 rolling_saw (this
#     layer only); the game-wide hazard_node saw law is NOT
#     touched. Drawn OVER the L131 mass (z 10).
#   {"kind": "drop", "rect": Rect2}
#     A rain drop (rev. 6, N-1): a pot/vase profile (flat rim,
#     neck, round belly, tapered base; official bbox 18x23-24
#     in 360, area ~340, fill ~0.82) inside the 34x44 lethal
#     rect. NOT a solid rect.
#   {"kind": "splash", "cx": float, "top": float, "w": float,
#    "h": float}
#     A landed drop's splash blob (rev. 6, N-1): a wide
#     squarish blob sitting on the surface top (official
#     ~45-58 px wide, up to ~40 px tall in 360, ~0.35 s),
#     shrinking as it ages. Draw-only, non-lethal.
#   {"kind": "teeth", "x0": float, "x1": float, "base_y": float,
#    "depth": float, "pitch": float, "phase": float}
#     One L134 pulse bar's HI teeth strip: triangular teeth
#     (pitch 16, depth 12, apex x = phase + k*pitch, valleys at
#     base_y) clipped to the bar's x-span, in the PLATFORM
#     colour. Draw-only, non-lethal: the bar's collision/stance
#     stays at base_y in both phases (official hero feet
#     unchanged through HI). Teeth over the bumps/plateau sit
#     inside those solids in the same colour, so only the flat
#     sections show the serration, as in the official frames.
#
# Colours: the saw + drops + splashes use the platform purple
# #3A1575 (rev. 6, N-1/N-2 fresh measurement: official saw disc
# and rain pots are exact (58,21,117), the same purple as the
# L135 squares / L131 background -- NOT the trap #2A0E55 the
# rev. 5 build used), passed in by the runtime via set_colour;
# the teeth use the same platform colour via set_plat_colour.
# The saw centre hole is the L131 mass rose #AE5B63 (both
# modes; the hole always sits over the rose mass).

var trap_col := Color(0.227, 0.082, 0.459)
var hole_col := Color("#AE5B63")
var plat_col := Color(0.227, 0.082, 0.459)
var _items: Array = []


func set_colour(c: Color) -> void:
	trap_col = c
	queue_redraw()


func set_plat_colour(c: Color) -> void:
	plat_col = c
	queue_redraw()


func set_items(items: Array) -> void:
	_items = items
	queue_redraw()


func _draw() -> void:
	for it in _items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		var kind := str(d.get("kind", ""))
		if kind == "saw":
			_draw_saw(d)
		elif kind == "drop":
			_draw_drop(d)
		elif kind == "splash":
			_draw_splash(d)
		elif kind == "teeth":
			_draw_teeth(d)


# One bar's HI teeth strip (rev. 5, S-1): triangles with bases
# touching at base_y, apexes at phase + k*pitch, tip depth px
# above base_y, clipped to the bar x-span [x0, x1] so no tooth
# spills into the L134 slot or off-frame.
func _draw_teeth(d: Dictionary) -> void:
	var x0 := float(d.get("x0", 0.0))
	var x1 := float(d.get("x1", 0.0))
	var base_y := float(d.get("base_y", 0.0))
	var depth := float(d.get("depth", 12.0))
	var pitch := float(d.get("pitch", 16.0))
	var phase := float(d.get("phase", 0.0))
	if pitch <= 0.0 or depth <= 0.0 or x1 <= x0:
		return
	var k := int(floor((x0 - phase) / pitch)) - 1
	while true:
		var apex_x := phase + float(k) * pitch
		if apex_x - pitch * 0.5 > x1:
			break
		var pts := PackedVector2Array([
			Vector2(apex_x - pitch * 0.5, base_y),
			Vector2(apex_x + pitch * 0.5, base_y),
			Vector2(apex_x, base_y - depth),
		])
		pts = _clip_x(pts, x0, true)
		pts = _clip_x(pts, x1, false)
		if pts.size() >= 3:
			draw_colored_polygon(pts, plat_col)
		k += 1


# Sutherland-Hodgman clip of a polygon against x >= bound
# (keep_above) or x <= bound.
func _clip_x(pts: PackedVector2Array, bound: float,
		keep_above: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.is_empty():
		return out
	var prev: Vector2 = pts[pts.size() - 1]
	var prev_in := prev.x >= bound if keep_above else prev.x <= bound
	for cur in pts:
		var cur_in := cur.x >= bound if keep_above else cur.x <= bound
		if cur_in != prev_in:
			var f := (bound - prev.x) / (cur.x - prev.x)
			out.append(prev.lerp(cur, f))
		if cur_in:
			out.append(cur)
		prev = cur
		prev_in = cur_in
	return out


# The L131 rolling saw (rev. 6, N-2): gear disc, 36 shallow
# teeth (outer r = the lethal radius, inner r*0.94), rose
# centre hole r 13. Scoped to this layer (rolling_saw only).
func _draw_saw(d: Dictionary) -> void:
	var c := Vector2(float(d.get("cx", 0.0)), float(d.get("cy", 0.0)))
	var r := float(d.get("r", 93.0))
	var teeth := 36
	var pts := PackedVector2Array()
	for i in range(teeth):
		var a0 := TAU * float(i) / float(teeth)
		var step := TAU / float(teeth)
		for f in [0.0, 0.38, 0.52, 0.9]:
			var ff: float = f
			var rr: float = r if ff < 0.5 else r * 0.94
			var ang: float = a0 + step * ff
			pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(pts, trap_col)
	var hole := PackedVector2Array()
	for i in range(24):
		var ang := TAU * float(i) / 24.0
		hole.append(c + Vector2(cos(ang), sin(ang)) * 13.0)
	draw_colored_polygon(hole, hole_col)


# The L135 rain pot (rev. 6, N-1): normalised profile measured
# from official frames (rim / neck / belly / tapered base,
# fill ~0.82 of the bbox), scaled into the drop rect.
const _POT_PROFILE := [
	Vector2(0.08, 0.00), Vector2(0.92, 0.00), Vector2(0.92, 0.09),
	Vector2(0.78, 0.16), Vector2(0.78, 0.26), Vector2(0.94, 0.38),
	Vector2(1.00, 0.55), Vector2(0.94, 0.75), Vector2(0.78, 0.90),
	Vector2(0.62, 1.00), Vector2(0.38, 1.00), Vector2(0.22, 0.90),
	Vector2(0.06, 0.75), Vector2(0.00, 0.55), Vector2(0.06, 0.38),
	Vector2(0.22, 0.26), Vector2(0.22, 0.16), Vector2(0.08, 0.09),
]


func _draw_drop(d: Dictionary) -> void:
	var r2: Rect2 = d.get("rect", Rect2())
	if r2.size.x <= 0.0 or r2.size.y <= 0.0:
		return
	var pts := PackedVector2Array()
	for f in _POT_PROFILE:
		pts.append(r2.position + Vector2(f.x * r2.size.x, f.y * r2.size.y))
	draw_colored_polygon(pts, trap_col)


# The splash blob (rev. 6, N-1): squarish superellipse sitting
# on the surface top, width/height handed in by the runtime
# (shrinks with age). Never drawn below the surface top.
func _draw_splash(d: Dictionary) -> void:
	var cx := float(d.get("cx", 0.0))
	var top := float(d.get("top", 0.0))
	var w := float(d.get("w", 104.0))
	var h := float(d.get("h", 68.0))
	if w <= 0.0 or h <= 0.0:
		return
	var c := Vector2(cx, top - h * 0.5)
	var pts := PackedVector2Array()
	for i in range(28):
		var ang := TAU * float(i) / 28.0
		var ca := cos(ang)
		var sa := sin(ang)
		var px := signf(ca) * pow(absf(ca), 0.55) * w * 0.5
		var py := signf(sa) * pow(absf(sa), 0.55) * h * 0.5
		pts.append(c + Vector2(px, py))
	draw_colored_polygon(pts, trap_col)
