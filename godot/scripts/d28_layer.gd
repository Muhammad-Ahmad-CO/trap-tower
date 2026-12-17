class_name TTD28Layer
extends Node2D

# Door 28 D28 (12 Dec 2026; model round rev. 6 + C1-C6):
# draw-only layer for the runtime-managed Jetpack visuals.
# The runtime (level_runtime.gd _d28_step) owns all state and
# hands this layer a plain items array each frame via
# set_items(); no physics, no killing, no timers. Original art
# only: gear discs with centre hole, triangular teeth pitch 16,
# D-arch tabs/blocks, plain blocks -- palette 71 platform
# purple #4D0D6B on salmon #C45A43, bar shade strip dark
# purple (visual only, non-lethal).
#
# Items are Dictionaries with a "kind" key:
#   {"kind":"saw","cx","cy","r","hole_r"}  gear disc + bg hole
#   {"kind":"teeth","rect":Rect2,"dir":"up"|"down","pitch":16}
#   {"kind":"shade","rect":Rect2}          bar shade strip
#   {"kind":"rect","rect":Rect2}           plain platform block
#   {"kind":"tab","core":Rect2,"dir","ext"} D-arch tab + core
#   {"kind":"homing","cx","cy","w","h","angle","grow"}
#   {"kind":"door_block","rect":Rect2}     arch block 44x60
#   {"kind":"trio_block","rect":Rect2}     D-block 40x28
#   {"kind":"bumps","x","w","top","bottom","protrude","first_side"}
#   {"kind":"column_block","rect":Rect2,"clip":bool}
#   {"kind":"column_waist","rect":Rect2,"core_x","core_w","clip"}

var plat_col := Color("#4D0D6B")
var bg_col := Color("#C45A43")
var shade_col := Color("#2E0840")
var _items: Array = []


func set_colours(p_plat: Color, p_bg: Color) -> void:
	plat_col = p_plat
	bg_col = p_bg
	queue_redraw()


func set_items(items: Array) -> void:
	_items = items
	queue_redraw()


func _draw() -> void:
	for it in _items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		match str(d.get("kind", "")):
			"saw":
				_draw_saw(d)
			"teeth":
				_draw_teeth(d)
			"shade":
				draw_rect(d["rect"], shade_col)
			"rect":
				draw_rect(d["rect"], plat_col)
			"tab":
				_draw_tab(d)
			"homing":
				_draw_homing(d)
			"door_block":
				_draw_door_block(d)
			"trio_block":
				_draw_trio_block(d)
			"bumps":
				_draw_bumps(d)
			"column_block":
				var r: Rect2 = d["rect"]
				if bool(d.get("clip", false)):
					r = _clip_wall(r)
				if r.size.x > 0.0:
					draw_rect(r, plat_col)
			"column_waist":
				_draw_column_waist(d)


# Column segments slide in from behind the side wall: clip the
# drawn rect to the interior (x>=36 normal; the nightmare
# segment clips at x<=1244 via clip=false + rect position --
# runtime passes clip=true only for the normal left wall, and
# the mirror segment is clipped here by its right edge).
func _clip_wall(r: Rect2) -> Rect2:
	if r.position.x < 36.0 and r.get_center().x < 640.0:
		var nr := r
		nr.size.x -= 36.0 - r.position.x
		nr.position.x = 36.0
		return nr
	if r.end.x > 1244.0 and r.get_center().x > 640.0:
		var nr2 := r
		nr2.size.x = 1244.0 - r.position.x
		return nr2
	return r


# Gear disc (rev. 6 section 5): solid disc visual_r with bg
# centre hole hole_r (row discs r45/hole9, shaft saw
# visual_r65/hole17, lethal r90; lethal radius is
# runtime-owned and may differ).
# Shallow serration keeps the gear read at the rim.
func _draw_saw(d: Dictionary) -> void:
	var c := Vector2(float(d.get("cx", 0.0)), float(d.get("cy", 0.0)))
	var r := float(d.get("r", 44.0))
	if r <= 0.0:
		return
	var teeth := maxi(12, int(round(TAU * r / 16.0)))
	var pts := PackedVector2Array()
	for i in range(teeth * 2):
		var a := TAU * float(i) / float(teeth * 2)
		var rr := r if i % 2 == 0 else r * float(d.get("serr", 0.96))
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, plat_col)
	var hole := float(d.get("hole_r", 10.0))
	if hole > 0.0:
		draw_circle(c, hole, bg_col)


# Triangular teeth band inside rect, pitch 16, tips on the dir
# side. Global grid phase: tooth spans start at 6 mod 16
# (measured tip centres 14+16k); nightmare spans start at
# 10 mod 16 so the raster mirrors. Teeth clip to the rect.
func _draw_teeth(d: Dictionary) -> void:
	var rect: Rect2 = d["rect"]
	var dir := str(d.get("dir", "up"))
	var pitch := float(d.get("pitch", 16.0))
	if pitch <= 0.0 or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var mirror := bool(d.get("mirror", false))
	var phase := 9.0 if mirror else 6.0
	var start := rect.position.x \
		- fposmod(rect.position.x - phase, pitch) - pitch
	var x0 := start
	while x0 < rect.end.x:
		var xc := x0 + pitch * 0.5
		var pts: PackedVector2Array
		if dir == "down":
			pts = PackedVector2Array([
				Vector2(x0, rect.position.y),
				Vector2(x0 + pitch, rect.position.y),
				Vector2(xc, rect.end.y)])
		else:
			pts = PackedVector2Array([
				Vector2(x0, rect.end.y),
				Vector2(x0 + pitch, rect.end.y),
				Vector2(xc, rect.position.y)])
		var clipped := _clip_poly_x(pts, rect.position.x, rect.end.x)
		if clipped.size() >= 3:
			if mirror:
				clipped.reverse()
			draw_colored_polygon(clipped, plat_col)
		x0 += pitch


func _clip_poly_x(pts: PackedVector2Array, xmin: float,
		xmax: float) -> PackedVector2Array:
	var out := pts
	for bound in [[xmin, 1.0], [xmax, -1.0]]:
		var b := float(bound[0])
		var sgn := float(bound[1])
		var inp := out
		out = PackedVector2Array()
		if inp.is_empty():
			break
		var prev: Vector2 = inp[inp.size() - 1]
		var prev_in := (prev.x - b) * sgn >= 0.0
		for cur in inp:
			var cur_in := (cur.x - b) * sgn >= 0.0
			if cur_in != prev_in:
				var f := (b - prev.x) / (cur.x - prev.x)
				out.append(prev.lerp(cur, f))
			if cur_in:
				out.append(cur)
			prev = cur
			prev_in = cur_in
	return out


# Tab square: core 44x44 with arch-cut corners on the tab side
# plus the D-arch tab (stem 12 wide, base 28 wide) extending
# ext px in tab_dir. Solid shape is runtime-owned.
func _draw_tab(d: Dictionary) -> void:
	var core: Rect2 = d["core"]
	var dir := str(d.get("dir", "up"))
	var ext := float(d.get("ext", 0.0))
	var cut := 4.0
	# Model-round-2 H3: inset-left 4 before core_expand_t
	# (NM inset-right), flush right/top/bottom, full 44 after
	# expansion; solid rect stays 44x44 runtime-owned. Tab
	# bases pinned to full core edges (independent of inset).
	var x0 := core.position.x + float(d.get("inset_left", 0.0))
	var y0 := core.position.y
	var x1 := core.end.x - float(d.get("inset_right", 0.0))
	var y1 := core.end.y
	var bx0 := core.position.x
	var by0 := core.position.y
	var bx1 := core.end.x
	var by1 := core.end.y
	var pts := PackedVector2Array()
	# Clockwise from top-left, cutting corners on the tab side.
	pts.append(Vector2(x0 + (cut if dir == "up" or dir == "left" else 0.0), y0))
	pts.append(Vector2(x1 - (cut if dir == "up" or dir == "right" else 0.0), y0))
	if dir == "up" or dir == "right":
		pts.append(Vector2(x1, y0 + cut))
	pts.append(Vector2(x1, y1 - (cut if dir == "down" or dir == "right" else 0.0)))
	if dir == "down" or dir == "right":
		pts.append(Vector2(x1 - cut, y1))
	pts.append(Vector2(x0 + (cut if dir == "down" or dir == "left" else 0.0), y1))
	if dir == "down" or dir == "left":
		pts.append(Vector2(x0, y1 - cut))
	pts.append(Vector2(x0, y0 + (cut if dir == "up" or dir == "left" else 0.0)))
	draw_colored_polygon(pts, plat_col)
	if ext <= 0.0:
		return
	var c := core.get_center()
	var tab := PackedVector2Array()
	match dir:
		"up":
			tab = PackedVector2Array([
				Vector2(c.x - 14.0, by0), Vector2(c.x + 14.0, by0),
				Vector2(c.x + 14.0, by0 - minf(4.0, ext)),
				Vector2(c.x + 6.0, by0 - minf(4.0, ext)),
				Vector2(c.x + 6.0, by0 - ext),
				Vector2(c.x - 6.0, by0 - ext),
				Vector2(c.x - 6.0, by0 - minf(4.0, ext)),
				Vector2(c.x - 14.0, by0 - minf(4.0, ext))])
		"down":
			tab = PackedVector2Array([
				Vector2(c.x - 14.0, by1), Vector2(c.x + 14.0, by1),
				Vector2(c.x + 14.0, by1 + minf(4.0, ext)),
				Vector2(c.x + 6.0, by1 + minf(4.0, ext)),
				Vector2(c.x + 6.0, by1 + ext),
				Vector2(c.x - 6.0, by1 + ext),
				Vector2(c.x - 6.0, by1 + minf(4.0, ext)),
				Vector2(c.x - 14.0, by1 + minf(4.0, ext))])
		"right":
			tab = PackedVector2Array([
				Vector2(bx1, c.y - 14.0), Vector2(bx1, c.y + 14.0),
				Vector2(bx1 + minf(4.0, ext), c.y + 14.0),
				Vector2(bx1 + minf(4.0, ext), c.y + 6.0),
				Vector2(bx1 + ext, c.y + 6.0),
				Vector2(bx1 + ext, c.y - 6.0),
				Vector2(bx1 + minf(4.0, ext), c.y - 6.0),
				Vector2(bx1 + minf(4.0, ext), c.y - 14.0)])
		"left":
			tab = PackedVector2Array([
				Vector2(bx0, c.y - 14.0), Vector2(bx0, c.y + 14.0),
				Vector2(bx0 - minf(4.0, ext), c.y + 14.0),
				Vector2(bx0 - minf(4.0, ext), c.y + 6.0),
				Vector2(bx0 - ext, c.y + 6.0),
				Vector2(bx0 - ext, c.y - 6.0),
				Vector2(bx0 - minf(4.0, ext), c.y - 6.0),
				Vector2(bx0 - minf(4.0, ext), c.y - 14.0)])
	if tab.size() >= 3:
		draw_colored_polygon(tab, plat_col)


# Homing block: D-arch 40x32 oriented to velocity heading
# (front corners cut), grow 0..1 while it grows on the tower.
func _draw_homing(d: Dictionary) -> void:
	var c := Vector2(float(d.get("cx", 0.0)), float(d.get("cy", 0.0)))
	var grow := clampf(float(d.get("grow", 1.0)), 0.0, 1.0)
	var w := float(d.get("w", 40.0)) * grow
	var h := float(d.get("h", 32.0)) * grow
	if w <= 0.0:
		return
	var hw := w * 0.5
	var hh := h * 0.5
	var pts := PackedVector2Array([
		Vector2(-hw, -hh), Vector2(hw - 12.0 * grow, -hh),
		Vector2(hw, -hh + 10.0 * grow), Vector2(hw, hh - 10.0 * grow),
		Vector2(hw - 12.0 * grow, hh), Vector2(-hw, hh)])
	draw_set_transform(c, float(d.get("angle", 0.0)), Vector2.ONE)
	draw_colored_polygon(pts, plat_col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# Door-block: arch block 44x60 (top corners cut in two steps).
func _draw_door_block(d: Dictionary) -> void:
	var r: Rect2 = d["rect"]
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x
	var y1 := r.end.y
	var pts := PackedVector2Array([
		Vector2(x0 + 8.0, y0), Vector2(x1 - 8.0, y0),
		Vector2(x1 - 4.0, y0 + 8.0), Vector2(x1, y0 + 14.0),
		Vector2(x1, y1), Vector2(x0, y1),
		Vector2(x0, y0 + 14.0), Vector2(x0 + 4.0, y0 + 8.0)])
	draw_colored_polygon(pts, plat_col)


# Trio D-block 40x28: top corners inset.
func _draw_trio_block(d: Dictionary) -> void:
	var r: Rect2 = d["rect"]
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x
	var y1 := r.end.y
	var pts := PackedVector2Array([
		Vector2(x0 + 6.0, y0), Vector2(x1 - 6.0, y0),
		Vector2(x1, y0 + 6.0), Vector2(x1, y1),
		Vector2(x0, y1), Vector2(x0, y0 + 6.0)])
	draw_colored_polygon(pts, plat_col)


# Pillar side bumps: protrude px (4, rev. 6) alternating sides
# every ~50 px of pillar length (visual only; core is solid).
func _draw_bumps(d: Dictionary) -> void:
	var x := float(d.get("x", 0.0))
	var w := float(d.get("w", 44.0))
	var top := float(d.get("top", 0.0))
	var bottom := float(d.get("bottom", 0.0))
	var protrude := float(d.get("protrude", 4.0))
	var first_right := str(d.get("first_side", "left")) == "right"
	var k := 0
	var y := top + 25.0
	while y < bottom - 6.0:
		if (k % 2 == 0) != first_right:
			draw_rect(Rect2(x - protrude, y - 6.0, protrude, 12.0), plat_col)
		else:
			draw_rect(Rect2(x + w, y - 6.0, protrude, 12.0), plat_col)
		y += 50.0
		k += 1


# Teeth-column waist: 10-wide solid core with side teeth
# triangles tapering into the waist. Lethal bands are the
# outer 12 px each side (runtime-owned).
func _draw_column_waist(d: Dictionary) -> void:
	var rect: Rect2 = d["rect"]
	var core_x := float(d.get("core_x", rect.get_center().x - 5.0))
	var core_w := float(d.get("core_w", 10.0))
	var clip := bool(d.get("clip", false))
	var core_r := Rect2(core_x, rect.position.y, core_w, rect.size.y)
	if clip:
		core_r = _clip_wall(core_r)
	if core_r.size.x > 0.0:
		draw_rect(core_r, plat_col)
	var mid_y := rect.get_center().y
	var polys := [
		PackedVector2Array([
			Vector2(rect.position.x, rect.position.y),
			Vector2(core_x, rect.position.y),
			Vector2(rect.position.x, mid_y)]),
		PackedVector2Array([
			Vector2(rect.position.x, rect.end.y),
			Vector2(core_x, rect.end.y),
			Vector2(rect.position.x, mid_y)]),
		PackedVector2Array([
			Vector2(rect.end.x, rect.position.y),
			Vector2(core_x + core_w, rect.position.y),
			Vector2(rect.end.x, mid_y)]),
		PackedVector2Array([
			Vector2(rect.end.x, rect.end.y),
			Vector2(core_x + core_w, rect.end.y),
			Vector2(rect.end.x, mid_y)])]
	for pts in polys:
		var draw_pts: PackedVector2Array = pts
		if clip:
			var xmin := 36.0 if rect.get_center().x < 640.0 else -10000.0
			var xmax := 1244.0 if rect.get_center().x > 640.0 else 10000.0
			draw_pts = _clip_poly_x(pts, xmin, xmax)
		if draw_pts.size() >= 3:
			draw_colored_polygon(draw_pts, shade_col)
