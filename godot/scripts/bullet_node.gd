class_name TTBulletLayer
extends Node2D

# Door 23 (10 Dec 2026, DESIGN-SPEC rev. 3 section 10): the draw-only
# layer for the runtime-managed Bullets visuals -- flying bullets,
# the guns that fire them, the L111 trajectory telegraph dashes and
# the L113 hanging guns. The runtime (level_runtime.gd _d23_step)
# owns all the state and hands this layer a plain items array each
# frame via set_items(); this node only draws. No physics, no
# killing, no timers -- a bullet that is drawn here is drawn because
# the runtime says it exists this frame.
#
# Items are Dictionaries with a "kind" key:
#   {"kind": "bullet", "cx": float, "cy": float, "dir": int}
#     A flying bullet: 44 wide x 32 tall, platform blue, rounded
#     nose on the leading side (DESIGN-SPEC section 2 / crop
#     L111_bullet: the nose is a half-round on the front, the tail
#     is flat). The collision rect is the full 44x32 (DATA-19);
#     the draw is the rounded shape (the nose circle overlaps the
#     body rect by its radius, so the silhouette is exact).
#   {"kind": "gun", "rect": Rect2, "tab": Rect2}
#     A gun: the body rect (bar-top 44x36 / ledge-floor 42x34) plus
#     the tab rect below it (14x10 / 10x10), both platform blue.
#     No visible muzzle (DESIGN-SPEC section 4). The corridor gun
#     (L114, behind the left wall) is never listed: it is hidden.
#   {"kind": "hanggun", "rect": Rect2}
#     An L113 hanging gun (under Bar 2 / Bar 3, from the current
#     mirror arrangement): a plain platform-blue rect.
#   {"kind": "telegraph", "x0": float, "x1": float, "y": float,
#    "w": float, "gap": float, "h": float, "colour": Color}
#     The L111 trajectory telegraph: a dashed line ~20 px above the
#     bullet lane (dashes 12 wide, 4 gap, 2 tall, dash colour
#     #214F67, DESIGN-SPEC section 6.1). Drawn always (a static
#     lane marker, not a per-shot flash).
#
# Colours: bullets / guns / hanging guns use plat_col (the level's
# platform blue, palette 66 #115490); the telegraph uses its own
# dash colour (#214F67, DESIGN-SPEC section 6).

var plat_col := Color(0.067, 0.329, 0.565)
var _items: Array = []


func set_colour(c: Color) -> void:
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
		if kind == "bullet":
			var cx := float(d.get("cx", 0.0))
			var cy := float(d.get("cy", 0.0))
			var dirn := 1.0 if int(d.get("dir", 1)) >= 0 else -1.0
			# Body: 28 wide x 32 tall (44 - nose radius 16); nose:
			# a circle of radius 16 centred on the leading edge of
			# the body, so the union spans the full 44x32.
			var nose_x := cx + dirn * 6.0
			if dirn > 0.0:
				draw_rect(Rect2(cx - 22.0, cy - 16.0, 28.0, 32.0), plat_col)
			else:
				draw_rect(Rect2(cx - 6.0, cy - 16.0, 28.0, 32.0), plat_col)
			draw_circle(Vector2(nose_x, cy), 16.0, plat_col)
		elif kind == "gun" or kind == "hanggun":
			var r: Rect2 = d.get("rect", Rect2())
			draw_rect(r, plat_col)
			if d.has("tab"):
				var t: Rect2 = d.get("tab", Rect2())
				draw_rect(t, plat_col)
		elif kind == "telegraph":
			var x0 := float(d.get("x0", 0.0))
			var x1 := float(d.get("x1", 0.0))
			var y := float(d.get("y", 0.0))
			var w := float(d.get("w", 12.0))
			var gap := float(d.get("gap", 4.0))
			var h := float(d.get("h", 2.0))
			var col: Color = d.get("colour", Color(0.129, 0.310, 0.404))
			var x := x0
			while x < x1:
				var dw := minf(w, x1 - x)
				draw_rect(Rect2(x, y, dw, h), col)
				x += w + gap
