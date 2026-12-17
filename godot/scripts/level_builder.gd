class_name TTBuilder
extends RefCounted

# Builds one level dict into a node tree. build_level(level_dict,
# tuning_dict) returns the level root node (a TTRuntime) with the
# CharacterBody2D player under it. Unknown kind/type is a loud error
# (callers validate with TTLevelData first and fail fast).

# Draw-only background silhouette (LEVEL_SCHEMA.md rule 10): a plain
# Node2D with no collision body and no gameplay effect. One per
# decoration entry, drawn below platforms/hazards/hero/door.
# Lane U2 (M10-full): each entry may carry an OPTIONAL `shape`
# ("rect" | "cloud" | "tree" | "hill" | "palm", default "rect").
# Every shape is drawn COMPOSED of rects/circles in deco_col ONLY
# (same strict 2-colour discipline — no new colours; shapes are
# original silhouettes in the deco tint, never a copy of the
# official's cloud/tree art). Every primitive stays inside the
# entry's bounding rect, which is exactly what the checker
# validates (rule 10: attachment, keep-out, no hazard/spawn/door
# overlap, w >= 48, h >= 16).
const DECO_SHAPES = ["rect", "cloud", "tree", "hill", "palm"]

class DecoRect extends Node2D:
	var rect := Rect2()
	var deco_col := Color.WHITE
	var shape := "rect"

	func setup(d: Dictionary, color: Color) -> void:
		rect = Rect2(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("w", 0.0)), float(d.get("h", 0.0)))
		deco_col = color
		shape = str(d.get("shape", "rect"))
		# Background layer: z 0 draws ABOVE the opaque bg ColorRect
		# (game.gd adds bg before the runtime node, so same-z tree
		# order puts runtime children over it) and BELOW platforms
		# (z 0, added after decorations), door (z 1), hazards
		# (z 10), and the player (z 20). z -1 drew UNDER the bg.
		z_index = 0
		position = rect.position

	func _draw() -> void:
		match shape:
			"cloud":
				_draw_cloud()
			"tree":
				_draw_tree()
			"hill":
				_draw_hill()
			"palm":
				_draw_palm()
			_:
				draw_rect(Rect2(Vector2.ZERO, rect.size), deco_col)

	# Cloud: three overlapping puffs over a flat base slab.
	func _draw_cloud() -> void:
		var w := rect.size.x
		var h := rect.size.y
		draw_rect(Rect2(0, h * 0.55, w, h * 0.45), deco_col)
		draw_circle(Vector2(w * 0.22, h * 0.55), h * 0.32, deco_col)
		draw_circle(Vector2(w * 0.50, h * 0.42), h * 0.38, deco_col)
		draw_circle(Vector2(w * 0.78, h * 0.55), h * 0.30, deco_col)

	# Tree: centred trunk, bottom-anchored, with a three-circle canopy.
	func _draw_tree() -> void:
		var w := rect.size.x
		var h := rect.size.y
		draw_rect(Rect2(w * 0.44, h * 0.55, w * 0.12, h * 0.45), deco_col)
		draw_circle(Vector2(w * 0.30, h * 0.40), h * 0.28, deco_col)
		draw_circle(Vector2(w * 0.50, h * 0.34), h * 0.32, deco_col)
		draw_circle(Vector2(w * 0.70, h * 0.40), h * 0.28, deco_col)

	# Hill: blocky stepped dome, wide at the base, narrow at the crest.
	func _draw_hill() -> void:
		var w := rect.size.x
		var h := rect.size.y
		draw_rect(Rect2(w * 0.30, h * 0.15, w * 0.40, h * 0.20), deco_col)
		draw_rect(Rect2(w * 0.15, h * 0.35, w * 0.70, h * 0.20), deco_col)
		draw_rect(Rect2(w * 0.05, h * 0.55, w * 0.90, h * 0.20), deco_col)
		draw_rect(Rect2(0, h * 0.75, w, h * 0.25), deco_col)

	# Palm: leaning trunk of three stacked rects, a crown circle,
	# and five thin fronds fanning from the crown (rotated rects).
	func _draw_palm() -> void:
		var w := rect.size.x
		var h := rect.size.y
		var crown := Vector2(w * 0.45, h * 0.30)
		var flen := 0.34 * minf(w, h)
		var fth := 0.09 * h
		# Frond angles from straight-up: -55, -25, 0, +25, +55 deg.
		# draw_set_transform rotates around the crown; the frond
		# rect runs from the crown outward along local +x.
		var angles := [-145.0, -115.0, -90.0, -65.0, -35.0]
		for a in angles:
			draw_set_transform(crown, deg_to_rad(a), Vector2.ONE)
			draw_rect(Rect2(0, -fth * 0.5, flen, fth), deco_col)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_circle(crown, h * 0.10, deco_col)
		draw_rect(Rect2(w * 0.38, h * 0.32, w * 0.13, h * 0.26), deco_col)
		draw_rect(Rect2(w * 0.42, h * 0.56, w * 0.13, h * 0.24), deco_col)
		draw_rect(Rect2(w * 0.46, h * 0.78, w * 0.13, h * 0.22), deco_col)


# R-1 (Door-4 recheck-fix, 27 Nov 2026): the win-sweep coin column,
# L020 only. A decorative (NON-collectible) vertical column of 9 coins
# that slides in from the left edge late in the stage once the hero
# reaches tower 4 (trigger_x), then drifts right accelerating:
# x(t) = start_x + speed*t + 0.5*accel*t^2. Measured official track
# (720-space): first sliver f0911 at hero cx~910, x~17 f0912, ~30 f0915,
# ~88 f0922, ~122 f0925, ~362 f0941, ~593 f0952; the refit
# x = 10 + 48t + 23t^2 matches every point within 3.0 px (least-squares
# on the same 10 points; the shipped 47/45 fit deviated up to +12.1 px
# late — FIX2, 27 Nov 2026, Skeptic F2). The hero
# never collects these coins in the official, so they are plain TTCoin
# children of this node — NEVER appended to TTBuilder.coins, which is
# the only array game.gd's collect poll iterates. Like the R-6 coin
# trigger, the state is LIVE-evaluated from the hero position, never
# latched: hero back left of trigger_x (incl. respawn at spawn) hides
# the column again and re-arms it. Officially the hero never retreats
# past tower 4 after the sweep starts, so the re-arm is unobserved.
class WinSweep extends Node2D:
	var trigger_x := 900.0
	var start_x := 10.0
	var speed := 48.0
	var accel := 46.0
	var player: TTPlayer = null
	var triggered := false
	var _t := 0.0

	func setup(d: Dictionary, p_player: TTPlayer) -> void:
		trigger_x = float(d.get("trigger_x", 900.0))
		start_x = float(d.get("start_x", 10.0))
		speed = float(d.get("speed", 48.0))
		accel = float(d.get("accel", 46.0))
		player = p_player
		name = "WinSweep"
		z_index = 15
		visible = false
		position = Vector2(start_x, 0.0)
		var count := int(d.get("count", 9))
		var y0 := float(d.get("y0", 27.0))
		var spacing := float(d.get("spacing", 48.0))
		for i in range(count):
			var coin := TTCoin.new()
			coin.setup(Vector2(0.0, y0 + spacing * i))
			add_child(coin)

	func _process(delta: float) -> void:
		if player == null:
			return
		# Door 32 D32: mirrored sweep (speed<0, NM L157) hides
		# while the hero is RIGHT of trigger_x.
		if (speed >= 0.0 and player.feet_pos().x < trigger_x) \
				or (speed < 0.0 and player.feet_pos().x > trigger_x):
			if triggered:
				triggered = false
				_t = 0.0
				visible = false
				position.x = start_x
			return
		if not triggered:
			triggered = true
			_t = 0.0
			visible = true
		_t += delta
		position.x = start_x + speed * _t + 0.5 * accel * _t * _t


var root: TTRuntime = null
var player: TTPlayer = null
var platforms: Array = []
var hazards: Array = []
var coins: Array = []
var win_sweep: Node2D = null
var door: TTDoor = null
var palette: Dictionary = {}
var spawn_point := Vector2.ZERO


func build_level(level: Dictionary, tuning: Dictionary) -> Node:
	var rt := TTRuntime.new()
	rt.name = "Level"
	root = rt
	palette = TTuning.palette(tuning, int(level.get("palette", 0))).duplicate()
	# Door 16 D16-10 (02 Dec 2026): L076 `invert_palette` swaps
	# bg <-> platform ONLY (the trap stays #2E1308): the inverted
	# stage A has a dark bg (#2E1308) and a salmon platform
	# (#CB7446). game.gd reads builder.palette for the bg ColorRect,
	# so swapping the stored dict inverts the render.
	# FIX (02 Dec 2026): TTuning.palette() returns the palette dict
	# BY REFERENCE (the tuning dict's own entry), so the swap below
	# mutated palette 59 in place -- every level built after L076 in
	# the same session (L077-L080, and the real game after playing
	# L076) rendered inverted. .duplicate() keeps the swap local.
	if bool(level.get("invert_palette", false)):
		var _bg: String = str(palette.get("bg", ""))
		palette["bg"] = palette.get("platform", "")
		palette["platform"] = _bg
	var plat_col := TTuning.col(str(palette.get("platform", "#2B0A8A")))
	var trap_col := TTuning.col(str(palette.get("trap", "#2B0A8A")))
	var bg_col := TTuning.col(str(palette.get("bg", "#E8871E")))
	var deco_col := trap_col.lerp(bg_col, 0.55)
	var pl: Dictionary = tuning.get("player", {})
	var gravity := float(pl.get("gravity", 2200.0))
	var floor_y := TTuning.FLOOR_Y
	platforms = []
	hazards = []
	coins = []
	win_sweep = null
	player = TTPlayer.new()
	player.setup(tuning)
	# Door 5 D7-D1/D7-D2: per-level controls inversion + super-launch,
	# read from the level dict (defaults = normal, frozen jump).
	player.apply_level(level)
	# Rev. 4.4 (S-2): pass the palette id so the hero outline gates on
	# the palette, not the (possibly inverted) bg luminance.
	player.set_background(bg_col, int(level.get("palette", 0)))
	# Door 28: jetpack pack draws in the trap colour.
	player.jetpack_pack_col = trap_col
	# Drawing only: keep the player above hazards (z 10), as before
	# (it was added last); z-order only, no physics/behaviour change.
	player.z_index = 20
	var spawn: Dictionary = level.get("spawn", {})
	spawn_point = Vector2(float(spawn.get("x", 70)), float(spawn.get("y", 500)))
	# Door 26 D26: on invert levels the hero hangs BELOW the spawn
	# point (contact = bbox top), so the centre sits +ph/2 below it.
	if bool(level.get("invert", false)):
		player.position = spawn_point + Vector2(0, player.ph * 0.5)
	else:
		player.position = spawn_point + Vector2(0, -player.ph * 0.5)
	# Decorations: draw-only, background layer, never added to the
	# platforms/hazards arrays (no collision, no gameplay effect).
	# Missing array = none. Malformed entries are skipped silently:
	# rule 10 validation is harness-only, the runtime never warns.
	for d in level.get("decorations", []):
		if typeof(d) != TYPE_DICTIONARY:
			continue
		# Unknown shape = hard error (level_data.gd rejects it at
		# load time; this is the second line of defence — never
		# silently draw a rect for a shape we do not know).
		var shp := str(d.get("shape", "rect"))
		if not DECO_SHAPES.has(shp):
			push_error("builder: unknown deco shape '" + shp + "' (hard error)")
			continue
		var deco := DecoRect.new()
		deco.setup(d, deco_col)
		rt.add_child(deco)
	# Lane U1 (M1): coins — code-drawn TTCoin nodes, z 15, no
	# collision, no gameplay effect except the game's collect poll.
	# Missing array = none. Malformed entries are skipped silently:
	# shape validation is harness-only (tools/check_levels.py), the
	# runtime never warns — same treatment as decorations.
	for c in level.get("coins", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var coin := TTCoin.new()
		# R-6: optional per-coin `trigger_x` (approach-triggered coin);
		# the coin also needs the player ref for its live trigger check.
		coin.setup(Vector2(float(c.get("x", 0.0)), float(c.get("y", 0.0))),
			float(c.get("trigger_x", -1.0)))
		coin.player = player
		rt.add_child(coin)
		coins.append(coin)
	# R-1: win-sweep column (L020 only). Decorative TTCoin children,
	# NEVER appended to `coins` (see WinSweep) — no gameplay effect.
	if level.has("win_sweep") and typeof(level["win_sweep"]) == TYPE_DICTIONARY:
		var sweep := WinSweep.new()
		sweep.setup(level["win_sweep"], player)
		rt.add_child(sweep)
		win_sweep = sweep
	for p in level.get("platforms", []):
		var kind := str(p.get("kind", ""))
		# Door 30 D30: L150 platforms are the phase-1 complement
		# frame (data/checker only) -- d30_layer owns per-phase
		# complement collision + corridor draw. Build NO nodes.
		if str(level.get("id", "")) == "L150":
			continue
		if not TTLevelData.PLATFORM_KINDS.has(kind):
			push_error("builder: unknown platform kind '" + kind + "' (hard error)")
			continue
		# Door 25 D25 (11 Dec 2026): `sliding_door` (L124) builds NO
		# node -- the data entry is a data-only instruction and the
		# runtime slides the DOOR node itself (DATA-12).
		if kind == "sliding_door":
			continue
		# Door 28 model round: spawn_block / grille build NO
		# node -- the runtime owns the shrink/vanish state
		# machines (D26/D27 data-only precedent).
		if kind in ["spawn_block", "grille"]:
			continue
		# Door 16 D16-DATA-9 / D16-DATA-2 (02 Dec 2026): builder
		# transformations -- the DATA is unchanged (the checker
		# reads levels.json), but the runtime cannot build these
		# two rects as single solids:
		# - L076 walk band [46,384,1200,16] splits at the pit
		#   x_range into three draw:false segments; the middle one
		#   IS the pit (the runtime disables it on slide step 2).
		# - L077 main bar [92,288,1108,240] splits into the gaps
		#   between the piston columns (computed from the piston
		#   rects); the pistons are built as moving platforms, so a
		#   single solid bar would cover them and the slots could
		#   never open.
		var build_list: Array = [p]
		# Model-round-2 H3: tab_square solid is collision-only;
		# duplicate before draw:false (data dict never mutated,
		# draw never in shipped data).
		if kind == "tab_square":
			var dup: Dictionary = (p as Dictionary).duplicate()
			dup["draw"] = false
			build_list = [dup]
		var lid16 := str(level.get("id", ""))
		if lid16 == "L076" and kind == "solid" and Rect2(float(p.get("x", 0)), float(p.get("y", 0)), float(p.get("w", 0)), float(p.get("h", 0))) == Rect2(46, 384, 1200, 16):
			var pit: Dictionary = level.get("pit", {}) as Dictionary
			var pxr: Variant = pit.get("x_range", [92, 140])
			var x0 := float((pxr as Array)[0])
			var x1 := float((pxr as Array)[1])
			build_list = [
				{"x": 46.0, "y": 384.0, "w": x0 - 46.0, "h": 16.0, "kind": "solid", "draw": false},
				{"x": x0, "y": 384.0, "w": x1 - x0, "h": 16.0, "kind": "solid", "draw": false},
				{"x": x1, "y": 384.0, "w": 1246.0 - x1, "h": 16.0, "kind": "solid", "draw": false},
			]
		if lid16 == "L077" and kind == "solid" and Rect2(float(p.get("x", 0)), float(p.get("y", 0)), float(p.get("w", 0)), float(p.get("h", 0))) == Rect2(92, 288, 1108, 240):
			var cols: Array = []
			for q in level.get("platforms", []):
				if str(q.get("kind", "")) == "piston":
					cols.append(Vector2(float(q.get("x", 0)), float(q.get("x", 0)) + float(q.get("w", 0))))
			cols.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
			var segs: Array = []
			var cur := 92.0
			for c in cols:
				if (c as Vector2).x > cur:
					segs.append({"x": cur, "y": 288.0, "w": (c as Vector2).x - cur, "h": 240.0, "kind": "solid"})
				cur = maxf(cur, (c as Vector2).y)
			if cur < 1200.0:
				segs.append({"x": cur, "y": 288.0, "w": 1200.0 - cur, "h": 240.0, "kind": "solid"})
			build_list = segs
		# Door 25 D25 (11 Dec 2026): `moving_gap` (L123) splits
		# into TWO `moving_gap` segment nodes -- the runtime resizes
		# them via set_live_rect as the gap slides (L076 split
		# precedent; the DATA entry stays one band, the checker
		# reads levels.json).
		if str(level.get("id", "")) == "L123" and kind == "moving_gap":
			var _gx0 := float(p.get("gap_x0", 40.0))
			var _gw := float(p.get("gap_w", 48.0))
			var _bx := float(p.get("x", 0.0))
			var _by := float(p.get("y", 0.0))
			var _bw := float(p.get("w", 0.0))
			var _bh := float(p.get("h", 0.0))
			build_list = [
				{"x": _bx, "y": _by, "w": _gx0 - _bx, "h": _bh, "kind": "moving_gap"},
				{"x": _gx0 + _gw, "y": _by, "w": _bx + _bw - (_gx0 + _gw), "h": _bh, "kind": "moving_gap"},
			]
		# Door 27 D27 (12 Dec 2026): `beat_row` (L133) splits into
		# its dash nodes (kind `beat_row`, ALWAYS solid) + gap-fill
		# nodes (kind `solid`, toggled by the runtime on the beat
		# clock) -- L123 moving_gap split precedent; the DATA entry
		# stays one row, the checker reads levels.json. The dashes
		# come from the data's `dashes` list (arrays [x, y, w, h];
		# row-3 dash 1 is double-width, 84 px); the fills are the
		# ON rect minus the dashes, in x order.
		if str(level.get("id", "")) == "L133" and kind == "beat_row":
			var _on: Array = p.get("on_rect", [0.0, 0.0, 0.0, 0.0])
			var _ox := float(_on[0])
			var _oy := float(_on[1])
			var _ow := float(_on[2])
			var _oh := float(_on[3])
			var _segs: Array = []
			for _d in p.get("dashes", []):
				var _da: Array = _d
				_segs.append({"x": float(_da[0]), "y": float(_da[1]), "w": float(_da[2]), "h": float(_da[3]), "kind": "beat_row"})
			var _cur := _ox
			for _d in p.get("dashes", []):
				var _da2: Array = _d
				var _dx := float(_da2[0])
				if _dx > _cur:
					_segs.append({"x": _cur, "y": _oy, "w": _dx - _cur, "h": _oh, "kind": "solid"})
				_cur = maxf(_cur, _dx + float(_da2[2]))
			if _cur < _ox + _ow:
				_segs.append({"x": _cur, "y": _oy, "w": _ox + _ow - _cur, "h": _oh, "kind": "solid"})
			build_list = _segs
		# Door 31 D31 (15 Dec 2026): the falling chunk (L151)
		# and slot (L155) carve the floor solid span -- split
		# the containing solid around the carrier rect so the
		# sinking chunk / opening slot is visible (d31_layer
		# owns the carved rect node; DATA stays one solid).
		if kind == "solid" and str(level.get("id", "")) in ["L151", "L155"]:
			for _h31 in level.get("hazards", []):
				if typeof(_h31) != TYPE_DICTIONARY \
						or str(_h31.get("type", "")) != "startup_carrier":
					continue
				var _cr31: Array = _h31.get("chunk_rect",
					_h31.get("slot_rect", []))
				if _cr31.size() != 4:
					continue
				var _bx31 := float(p.get("x", 0.0))
				var _bw31 := float(p.get("w", 0.0))
				var _cx31 := float(_cr31[0])
				var _cw31 := float(_cr31[2])
				if float(p.get("y", 0.0)) == float(_cr31[1]) \
						and _cx31 > _bx31 \
						and _cx31 + _cw31 < _bx31 + _bw31:
					build_list = [
						{"x": _bx31, "y": float(p.get("y", 0.0)),
							"w": _cx31 - _bx31,
							"h": float(p.get("h", 0.0)), "kind": "solid"},
						{"x": _cx31 + _cw31, "y": float(p.get("y", 0.0)),
							"w": _bx31 + _bw31 - (_cx31 + _cw31),
							"h": float(p.get("h", 0.0)), "kind": "solid"},
					]
		# Door 28 D28 (12 Dec 2026): a solid carrying
		# `pocket_rect` (L137 door block) splits into the four
		# pieces around the pocket -- the pocket is open air
		# the door sits in (L123/L133 split precedent; DATA
		# stays one rect + pocket_rect).
		if kind == "solid" and p.has("pocket_rect"):
			var _pr: Array = p["pocket_rect"]
			var _px := float(_pr[0])
			var _py := float(_pr[1])
			var _pw := float(_pr[2])
			var _ph := float(_pr[3])
			var _bx2 := float(p.get("x", 0.0))
			var _by2 := float(p.get("y", 0.0))
			var _bw2 := float(p.get("w", 0.0))
			var _bh2 := float(p.get("h", 0.0))
			build_list = [
				{"x": _bx2, "y": _by2, "w": _px - _bx2, "h": _bh2, "kind": "solid"},
				{"x": _px + _pw, "y": _by2, "w": _bx2 + _bw2 - (_px + _pw), "h": _bh2, "kind": "solid"},
				{"x": _px, "y": _by2, "w": _pw, "h": _py - _by2, "kind": "solid"},
				{"x": _px, "y": _py + _ph, "w": _pw, "h": _by2 + _bh2 - (_py + _ph), "kind": "solid"},
			]
		for bp in build_list:
			if float(bp.get("w", 0.0)) <= 0.0 or float(bp.get("h", 0.0)) <= 0.0:
				continue
			var node := TTPlatform.new()
			node.setup(bp, plat_col, gravity)
			node.player = player
			# Door 32 fix round 1 (DATA-11): key_cover covers
			# draw at z16, above key/star (z15) so both stay
			# hidden pre-reveal, below the player (z20).
			if str(bp.get("kind", "")) == "key_cover" \
					and str(bp.get("role", "")) == "cover":
				node.z_index = 16
			rt.add_child(node)
			platforms.append(node)
	door = TTDoor.new()
	door.setup(level.get("door", {}), tuning)
	# Door 20 DATA-20 (spec-fix round, 05 Dec 2026): the official
	# D20 doors are framed in the platform colour (measured fresh
	# on all five official stage frames — the frame edges are
	# [58,104,87] = plat_col, zero grey pixels), NOT the shipped
	# grey FRAME_COL. Scoped to L096-L100 only; every other door
	# keeps the grey frame (Doors 1-3 polish P-EW-1).
	if str(level.get("id", "")) in ["L096", "L097", "L098", "L099", "L100"]:
		door.set_frame_col(plat_col)
	# Door 24 D24 (10 Dec 2026): the D24 doors are framed in the
	# platform colour (gold #E0A94A), same convention as D20.
	# Scoped to L116-L120 only.
	if str(level.get("id", "")) in ["L116", "L117", "L118", "L119", "L120"]:
		door.set_frame_col(plat_col)
	# Door 26 D26 (11 Dec 2026): the D26 doors are framed in the
	# platform colour (D20/D21/D22/D23/D24 precedent) and drawn
	# INVERTED (flat top, rounded bottom -- spec §3.1). Scoped to
	# L126-L130 only.
	if str(level.get("id", "")) in ["L126", "L127", "L128", "L129", "L130"]:
		door.set_frame_col(plat_col)
		door.door_inverted = true
		# Door 26 recheck fix round 1 (11 Dec 2026, F1 / DATA-19):
		# the five Invert doors draw the thin flat-top outline
		# assembly (panel top-aligned at base-54, outer span 46)
		# instead of the solid 50-wide shield. D26 only.
		door.d26_outline = true
		door.draw_w = 46
		door.panel_w = 34
		door.panel_dy = -14
	# Door 27 D27 (12 Dec 2026): the D27 doors are framed in
	# #4A1E7A (spec §4) with a 34 px panel (G9: white 34x40, the
	# D21 precedent for panel_w). Scoped to L131-L135 only.
	# The trigger rect stays 36x54 (draw-only).
	if str(level.get("id", "")) in ["L131", "L132", "L133", "L134", "L135"]:
		door.set_frame_col(TTuning.col("#4A1E7A"))
		door.panel_w = 34
	# Door 28 D28 (12 Dec 2026): D28 doors framed in the
	# platform colour, white panel 34x40 bottom-aligned
	# (panel_w 34), draw_w 48 for ALL five (spec §10: the
	# door_motion levels; L137 has no door_motion but the
	# same measured white). Trigger rect stays 36x54.
	if str(level.get("id", "")) in ["L136", "L137", "L138", "L139", "L140"]:
		door.set_frame_col(plat_col)
		door.panel_w = 34
		# Model round: L139 frame measured 44 wide (white
		# x46-79, frame legs to x40/84); others 48.
		# Fix-round1 (14 Dec 2026): restored -- the D29 block
		# below had replaced this line, regressing L137 to
		# the 50 default (H-2). door_motion override later
		# still wins where present, as in the closed tree.
		door.draw_w = 44 if str(level.get("id", "")) == "L139" else 48
	# Door 29 D29 (14 Dec 2026): doors framed in the platform
	# colour, white panel 34x40 bottom=base-6 (spec section 3.5).
	if str(level.get("id", "")) in ["L141", "L142", "L143", "L144", "L145"]:
		door.set_frame_col(plat_col)
		door.panel_w = 34
		door.draw_w = 44
		# Fix-round1 G9: white panel 34x40 bottom=base-6 (spec
		# 3.5); house renderer bottom-aligns at base, so dy-6.
		door.panel_dy = -6.0
	# Door 30 D30 (15 Dec 2026): measured light panel 34x40
	# #C3C3C3, bottom=base, no dark frame (panel x1047-1081
	# L149 / x1150-1184 L150). Frame colour = panel colour so
	# the assembly is the panel only. Trigger rect unchanged.
	if str(level.get("id", "")) in ["L146", "L147", "L148", "L149", "L150"]:
		door.panel_w = 34
		door.draw_w = 34
		door.fill = Color("#C3C3C3")
		door.set_frame_col(Color("#C3C3C3"))
	# Door 31 D31 (15 Dec 2026): panel 34x40 #C4C6C6 rect,
	# bottom=base530, standard 50x48 arch suppressed (spec
	# 3.5). L151-L154 panel only; L155 frame border is drawn
	# by d31_layer under the panel. Win rect stays 36x54.
	if str(level.get("id", "")) in ["L151", "L152", "L153", "L154", "L155"]:
		door.panel_w = 34
		door.draw_w = 34
		door.fill = Color("#C4C6C6")
		door.d31_flat = true
	# Door 25 D25 (11 Dec 2026): the D25 doors are framed in TAN
	# #C5815F, NOT plat_col (DATA-9) -- the official shows no
	# visible frame around any D25 door white rect (measured fresh
	# on the L121/L122/L125 win frames: tan / tan-block pixels
	# immediately outside the white panel, no blue outline on tan).
	# Scoped to L121-L125 only.
	if str(level.get("id", "")) in ["L121", "L122", "L123", "L124", "L125"]:
		door.set_frame_col(TTuning.col("#C5815F"))
	# Door 24 recheck fix round 1 (10 Dec 2026, V-2): L117's
	# official door white is top-aligned ([622,654]x[50,86]),
	# not bottom-aligned like the other four D24 doors (and the
	# shared renderer). Scoped to L117 only: panel_dy = -12
	# moves the white panel to y50-89 (top exact, bottom within
	# 1-3 px of the official 86-88); every other door keeps 0.
	if str(level.get("id", "")) == "L117":
		door.panel_dy = -12.0
	# Door 10 (30 Nov 2026, DESIGN-SPEC rev. 3.1 §8 #9): the
	# measured moving door is 48x48, not the schema's fixed 36x54
	# -- the moving doors draw 48 wide (the trigger rect stays
	# 36x54; the visual overhangs it by 6 px/side, the same as the
	# existing 50-wide visual vs 36 trigger).
	if level.has("door_motion"):
		door.draw_w = 48
	# Door 21 F-SK12 (recheck fix round 3, cycle 2, 09 Dec 2026):
	# the official D21 doors measure 46 wide with a 34 px opening
	# and teal frame legs (measured fresh on all five official
	# stage frames: outer span 46, opening 34-36, legs 4-6 px
	# teal (49,127,118) -- palette 64 plat_col), NOT the shipped
	# 50-wide grey frame with a 32 px opening and 9 px legs.
	# Scoped to L101-L105 only (same precedent as the D20
	# set_frame_col block above); every other door keeps the
	# shipped assembly. The trigger rect stays 36x54 (draw-only).
	# Runs after the door_motion block so 46 wins for D21.
	if str(level.get("id", "")) in ["L101", "L102", "L103", "L104", "L105"]:
		door.set_frame_col(plat_col)
		door.draw_w = 46
		door.panel_w = 34
		# Recheck fix round 4, cycle 1 (R3-A1 / V-R3-3 / SK3-1, 09 Dec
		# 2026): the flat-topped assembly -- see door_node.gd d21_*.
		# Per-door leg extension below the base (measured fresh on
		# the official frames): L101 4, L102 4, L103 2, L104 4,
		# L105 6 rows. L104 shifts -2 with a further -2 on the left
		# leg (SK3-1: official frame [662,709], 48 wide). L102's
		# doorway recess is bg-pale flanks (measured (193,212,144)
		# in the official) at y142-143; L105's is a light band
		# (measured (164,200,197)) at y528-529.
		door.d21_flat = true
		var lid := str(level.get("id", ""))
		door.d21_leg_ext = {"L101": 4, "L102": 4, "L103": 2, "L104": 4, "L105": 6}[lid]
		if lid == "L104":
			door.d21_cx_dx = -2.0
			door.d21_leg_left_dx = -2.0
		if lid == "L102":
			door.d21_recess_col = bg_col
			door.d21_recesses = [Rect2(-70, 0, 46, 2), Rect2(26, 0, 46, 2)]
		if lid == "L105":
			door.d21_recess_col = Color(164.0 / 255.0, 200.0 / 255.0, 197.0 / 255.0)
			door.d21_recesses = [Rect2(-18, 2, 38, 2)]
			# Fix round 4 cycle 2, SK4-1: L105's assembly top sits
			# 2 rows lower than the other four doors' (frame top
			# base-44, panel top base-38, rise 6 preserved; the
			# below-base structure is NOT shifted), and its panel
			# flare is [26, 26, 30, 30] (official strict-grey
			# spans y488-492), not the default [20, 25, 30, 32].
			door.d21_top_dy = 2
			door.d21_panel_flare = [26, 26, 30, 30]
	# Door 22 D22 (09 Dec 2026): the official D22 doors are
	# framed in the platform colour (palette 65 plat_col
	# #256F7E, same precedent as D20/D21) and measure per
	# level (DESIGN-SPEC rev. 4 section 6): L106 34 wide /
	# 30 opening, L107 42/32, L108 44/30, L109 42/32,
	# L110 44/32. Scoped to L106-L110 only; every other door
	# keeps the shipped assembly. The trigger rect stays
	# 36x54 (draw-only).
	if str(level.get("id", "")) in ["L106", "L107", "L108", "L109", "L110"]:
		door.set_frame_col(plat_col)
		var _d22w: Array = {"L106": [34, 30], "L107": [42, 32], "L108": [44, 30], "L109": [42, 32], "L110": [44, 32]}[str(level.get("id", ""))]
		door.draw_w = _d22w[0]
		door.panel_w = _d22w[1]
	# Door 23 D23 (10 Dec 2026): the official D23 doors are
	# framed in the platform colour (palette 66 plat_col
	# #115490, same precedent as D20/D21/D22). The white
	# window measures 32x38 on all five levels (DESIGN-SPEC
	# rev. 3 section 6); the shipped panel is 32 wide, so no
	# draw_w / panel_w change (the 40 vs 38 panel height is a
	# 2 px documented visual shortfall). Scoped to L111-L115
	# only; every other door keeps the shipped assembly. The
	# trigger rect stays 36x54 (draw-only).
	if str(level.get("id", "")) in ["L111", "L112", "L113", "L114", "L115"]:
		door.set_frame_col(plat_col)
	# Door 17 D17-4: the flee_teleport door starts SUNK (22x16
	# platform-green bump, no win); the runtime raises it on flee 2.
	# Door 18 D18-1 (03 Dec 2026): scoped to the L081 form only
	# (string trigger "crossing") -- the L089 form (dict trigger
	# {kind hero_descend, feet_y}) rests VISIBLE at home and must
	# NOT start sunk.
	if level.has("door_motion") and str((level["door_motion"] as Dictionary).get("kind", "")) == "flee_teleport" and not ((level["door_motion"] as Dictionary).get("trigger") is Dictionary):
		door.set_sunk(true)
		door.set_sunk_colour(plat_col)
		door.set_active(false)
	rt.add_child(door)
	# Door 20 D20-1 (05 Dec 2026): the L096 decoy door (RIGHT,
	# never wins -- the official's second door is a decoy). A
	# second TTDoor, drawn but never winning (set_active(false)
	# keeps its trigger rect empty; the runtime's win check only
	# reads the main door).
	if level.has("decoy_door") and typeof(level["decoy_door"]) == TYPE_DICTIONARY:
		var decoy := TTDoor.new()
		decoy.setup(level.get("decoy_door", {}), tuning)
		decoy.set_active(false)
		# Door 20 fix round 1 (F-M1): DRAW the decoy (visual_only)
		# -- the official shows it in the rest frame. door_rect()
		# stays empty (active is false), so it can never win.
		decoy.visual_only = true
		# Door 20 DATA-20: the decoy is a D20 door too — its frame
		# is the platform colour as well.
		decoy.set_frame_col(plat_col)
		rt.add_child(decoy)
	for h in level.get("hazards", []):
		var htype := str(h.get("type", ""))
		if not TTLevelData.HAZARD_TYPES.has(htype):
			push_error("builder: unknown hazard type '" + htype + "' (hard error)")
			continue
		# Door 26 D26: fleeing_door / slot_door / warp_zone build NO
		# node -- the data entries are data-only instructions and the
		# runtime owns them (D25 sliding_door precedent).
		if htype in ["fleeing_door", "slot_door", "warp_zone"]:
			continue
		# Door 27 D27: rolling_saw / rain_burst build NO node --
		# the data entries are data-only instructions and the
		# runtime owns them (D25 sliding_door / D26 precedent).
		if htype in ["rolling_saw", "rain_burst"]:
			continue
		# Door 28 D28: jetpack_teeth_station / circuit_saw /
		# homing_block build NO node -- runtime + d28_layer own
		# them (D26/D27 precedent).
		if htype in ["jetpack_teeth_station", "circuit_saw", "homing_block"]:
			continue
		# Door 29 D29: sharp_carrier builds NO node -- runtime +
		# d29_layer own it (D26/D27/D28 precedent).
		if htype == "sharp_carrier":
			continue
		# Door 30 D30: escape_carrier builds NO node -- runtime +
		# d30_layer own it (D29 precedent).
		if htype == "escape_carrier":
			continue
		# Door 31 D31: startup_carrier builds NO node -- runtime +
		# d31_layer own it (D30 precedent).
		if htype == "startup_carrier":
			continue
		# Door 32 D32: keyrun_saw builds NO node -- runtime +
		# d32_layer own it (L160 only).
		if htype == "keyrun_saw":
			continue
		var node := TTHazard.new()
		node.setup(h, trap_col, player, floor_y, plat_col)
		rt.add_child(node)
		hazards.append(node)
	# Door 11 fix round 2 (H3): saw hazards are z 0 (see
	# hazard_node.gd setup) and must sit BEFORE the platforms in
	# tree order, so platforms paint over the part of a seated
	# disc below the bar/floor top (only the cap shows, as in the
	# official). Same-z tree order is what puts them behind;
	# z -1 would hide them under the opaque bg ColorRect. The
	# relative order of the saw nodes among themselves is kept,
	# and non-saw hazards stay after the platforms at z 10.
	# Draw-only; physics and the hazards array are untouched.
	# Door 17 D17-1 (03 Dec 2026): balls are z 0 too (same
	# seated-disc reasoning -- a ball dipping toward a floor top
	# shows only the cap above it), so they move with the saws.
	# Door 18 D18-1 (03 Dec 2026): the saw column is z 0 too (the
	# 5th disc's axle-hole is hidden behind the floor band), so it
	# moves with the saws. The square saw keeps z 10 (it floats in
	# the gap between M8 and F2, overlapping no platform).
	var first_plat := -1
	for i in range(rt.get_child_count()):
		if rt.get_child(i) is TTPlatform:
			first_plat = i
			break
	if first_plat >= 0:
		for node in hazards:
			if (node as TTHazard).htype == "saw" or (node as TTHazard).htype == "ball" or (node as TTHazard).htype == "saw_column":
				rt.move_child(node, first_plat)
				first_plat += 1
	rt.add_child(player)
	rt.setup(player, platforms, hazards, door, spawn_point)
	# Door 10: hand the moving-door record to the runtime (the
	# runtime owns the flee / train / slide / roam state machine).
	if level.has("door_motion"):
		rt.set_door_motion(level["door_motion"], level)
	# Door 12 D12: Stage B/C extras (attempt_timers / corridor_close).
	if level.has("corridor_close") or level.has("attempt_timers"):
		rt.set_door12_extras(level)
	# Door 13 D13: L064 drop_bar + teeth (all gravity_flip levels
	# carry the hook; only L064 has the bar/teeth to find).
	if level.has("gravity_flip"):
		rt.set_d13_extras(level)
	# Door 15 D15 (02 Dec 2026): toroidal screen-edge wrap, scoped
	# to L071-L075 ONLY -- the builder enables it by level id, so
	# every other door's physics is untouched. The wrap is the
	# mechanic of the whole Wraparound mission (all five stages
	# fall/wrap; L072/L074/L075 carry no door_slide or exit_bottom
	# field, so the id gate is what enables them).
	# Door 32 D32: +L160; Door 33 D33: +L165 exactly (wrap).
	if str(level.get("id", "")) in ["L071", "L072", "L073", "L074", "L075", "L160", "L165"]:
		rt.d15_wrap_enabled = true
	# Door 15 D15-2: Stage A door slide (L071 only -- the
	# single-object form; L076/L077 carry the ARRAY form, which
	# set_door_slide (typed Dictionary) must never receive).
	if level.has("door_slide") and typeof(level["door_slide"]) == TYPE_DICTIONARY:
		rt.set_door_slide(level["door_slide"], level)
	# Door 16 D16-10 (02 Dec 2026): Palace Final extras (L076-L080
	# only -- set_d16_extras no-ops on other levels by id). The
	# D15 set_door_slide above ALSO runs on L076/L077 (they carry
	# door_slide), but its L071-only guard rejects the array form
	# there -- the D16 slide state machine owns L076/L077.
	if str(level.get("id", "")) in ["L076", "L077", "L078", "L079", "L080"]:
		rt.set_d16_extras(level)
	# Door 17 D17-1/D17-4/D17-6 (03 Dec 2026): Ball extras (L081-L085
	# only -- set_d17_extras no-ops on other levels by id).
	if str(level.get("id", "")) in ["L081", "L082", "L083", "L084", "L085"]:
		rt.set_d17_extras(level)
	# Door 18 D18-1 (03 Dec 2026): Crates extras (L086-L090 only).
	if str(level.get("id", "")) in ["L086", "L087", "L088", "L089", "L090"]:
		rt.set_d18_extras(level)
	# Door 19 D19-3 (04 Dec 2026): Push B extras (L091-L095 only).
	if str(level.get("id", "")) in ["L091", "L092", "L093", "L094", "L095"]:
		rt.set_d19_extras(level)
	# Door 20 D20-1 (05 Dec 2026): Levers extras (L096-L100 only).
	if str(level.get("id", "")) in ["L096", "L097", "L098", "L099", "L100"]:
		rt.set_d20_extras(level)
	# Door 21 D21 (06 Dec 2026): Soko extras (L101-L105 only).
	if str(level.get("id", "")) in ["L101", "L102", "L103", "L104", "L105"]:
		rt.set_d21_extras(level)
	# Door 22 D22 (09 Dec 2026): Bomb extras (L106-L110 only).
	if str(level.get("id", "")) in ["L106", "L107", "L108", "L109", "L110"]:
		rt.set_d22_extras(level)
	# Door 23 D23 (10 Dec 2026): Bullets extras (L111-L115 only).
	if str(level.get("id", "")) in ["L111", "L112", "L113", "L114", "L115"]:
		rt.set_d23_extras(level)
	# Door 24 D24 (10 Dec 2026): Jumping extras (L116-L120 only).
	if str(level.get("id", "")) in ["L116", "L117", "L118", "L119", "L120"]:
		rt.set_d24_extras(level)
	# Door 25 D25 (11 Dec 2026): Updown extras (L121-L125 only).
	if str(level.get("id", "")) in ["L121", "L122", "L123", "L124", "L125"]:
		rt.set_d25_extras(level)
	# Door 26 D26 (11 Dec 2026): Invert extras (L126-L130 only).
	if str(level.get("id", "")) in ["L126", "L127", "L128", "L129", "L130"]:
		rt.set_d26_extras(level)
	# Door 27 D27 (12 Dec 2026): Rhythm extras (L131-L135 only).
	if str(level.get("id", "")) in ["L131", "L132", "L133", "L134", "L135"]:
		rt.set_d27_extras(level)
	# Door 28 D28 (12 Dec 2026): Jetpack extras (L136-L140 only).
	if str(level.get("id", "")) in ["L136", "L137", "L138", "L139", "L140"]:
		rt.set_d28_extras(level)
	# Door 29 D29 (14 Dec 2026): Sharp extras (L141-L145 only).
	if str(level.get("id", "")) in ["L141", "L142", "L143", "L144", "L145"]:
		rt.set_d29_extras(level)
	# Door 30 D30 (15 Dec 2026): Escape extras (L146-L150 only).
	if str(level.get("id", "")) in ["L146", "L147", "L148", "L149", "L150"]:
		rt.set_d30_extras(level)
	# Door 31 D31 (15 Dec 2026): Startup extras (L151-L155 only).
	if str(level.get("id", "")) in ["L151", "L152", "L153", "L154", "L155"]:
		rt.set_d31_extras(level)
	# Door 32/33: keyrun/keyloc extras (L156-L165; saw layer
	# only L160/L165). bg_col from the LEVEL palette (D33:
	# olive, not hardcoded violet).
	if str(level.get("id", "")) in ["L156", "L157", "L158", "L159", "L160", "L161", "L162", "L163", "L164", "L165"]:
		rt.set_d32_extras(level, bg_col)
	return rt
