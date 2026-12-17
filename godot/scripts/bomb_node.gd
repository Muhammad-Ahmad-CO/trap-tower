class_name TTBombLayer
extends Node2D

# Door 22 (09 Dec 2026, DESIGN-SPEC rev. 4 section 10): the draw-only
# layer for the runtime-managed Bomb visuals -- falling bombs, landed
# blocks, L106 explosion squares, L110 flashes and the L108 roller,
# plus the L106 split bar halves. The runtime (level_runtime.gd
# _d22_step) owns all the state and hands this layer a plain items
# array each frame via set_items(); this node only draws. No physics,
# no killing, no timers -- a bomb that is drawn here is drawn because
# the runtime says it exists this frame.
#
# Items are Dictionaries with a "kind" key:
#   {"kind": "bomb", "cx": float, "cy": float}
#     A falling bomb: the round pot (circle + neck + darker rim),
#     32 wide x 44 tall, centred on (cx, cy).
#   {"kind": "roller", "cx": float, "cy": float, "rot": float}
#     The L108 roller: the same pot, rotated by "rot" radians.
#   {"kind": "block", "rect": Rect2}
#     A landed block: a solid platform-coloured rect (64x48).
#   {"kind": "square", "rect": Rect2}
#     An L106 explosion square (94x92): a bright flash rect with a
#     pale core, lethal while the runtime lists it.
#   {"kind": "flash", "pos": Vector2, "w": float}
#     An L110 terminal flash: a pale disc of diameter "w" at "pos".
#   {"kind": "bar_half", "rect": Rect2}
#     An L106 split bar half: a solid platform-coloured rect.
#
# Colours: the pot / block / bar_half use plat_col (the level's
# platform/bomb teal, palette 65 #256F7E); the pot rim is the darker
# teal #316968 (DESIGN-SPEC section 6, draw only). The explosion
# square and the flash are pale warm (a blast reads bright against
# the teal), never the trap colour (they are not spikes).

var plat_col := Color(0.145, 0.435, 0.494)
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
		if kind == "bomb" or kind == "roller":
			var cx := float(d.get("cx", 0.0))
			var cy := float(d.get("cy", 0.0))
			var rot := float(d.get("rot", 0.0))
			# The round pot: a 32-diameter circle with a short neck
			# above it (total height 44), darker rim ring.
			# Recheck fix round 1 (A3, D22-DATA-56): the neck is 13 px
			# tall so it OVERLAPS the circle top by 1 px (neck ends
			# y-9, circle top y-10). A 12 px neck only MEETS the
			# circle top (shared boundary, zero-width contact) and
			# pixel-centre sampling drops the boundary row whenever
			# the pot sits at a half-pixel offset (falling pots) or
			# is rotated (roller) -- measured as a 1-row bg gap in
			# fresh captures. The 1 px overlap is internal (the neck
			# is 32 wide, the circle narrower there); total pot
			# height stays 44 and the outer silhouette is unchanged
			# to within 1 px at the junction.
			draw_set_transform(Vector2(cx, cy), rot, Vector2.ONE)
			draw_rect(Rect2(-16.0, -22.0, 32.0, 13.0), plat_col)
			draw_circle(Vector2(0, 6.0), 16.0, plat_col)
			draw_arc(Vector2(0, 6.0), 14.0, 0.0, TAU, 4.0, Color(0.192, 0.412, 0.408))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif kind == "block" or kind == "bar_half":
			var r: Rect2 = d.get("rect", Rect2())
			draw_rect(r, plat_col)
		elif kind == "square":
			var r2: Rect2 = d.get("rect", Rect2())
			# Blast: a bright outer square with a pale core.
			draw_rect(r2, Color(1.0, 0.9, 0.6))
			var core := r2.grow(-16.0)
			draw_rect(core, Color(1.0, 1.0, 0.85))
		elif kind == "flash":
			var pos: Vector2 = d.get("pos", Vector2.ZERO)
			var w := float(d.get("w", 0.0))
			draw_circle(pos, w * 0.5, Color(1.0, 1.0, 0.85, 0.9))
			draw_arc(pos, w * 0.5 - 2.0, 0.0, TAU, 2.0, Color(1.0, 0.9, 0.6))
