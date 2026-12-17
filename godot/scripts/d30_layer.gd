class_name TTD30Layer
extends Node2D

# Door 30 D30 (15 Dec 2026, DESIGN-SPEC rev. 2.4; recheck
# fix round 1 transition timing/manner): Escape carrier
# state machines + draw.
# Runtime owns frame loop/death/door-win; this layer owns the
# five escape_carrier laws (rung_climb push block + feet-only
# proximity dashed + exit fill slide; ball_row parabola bounce;
# diamond_fall homing from ac=0 + visual-only sinking spawn
# block, sink profile approximate MODEL; dot_face 52 dots +
# unlock 51, locked visual none; staircase 5 phases, corridor
# complement collision, shrinking eyes, melt/absent/flash
# transition 0.53+1.5+0.57=2.6 s, morph inside flash).
# Data arrives mirrored/scaled in nightmare
# (nightmare.gd D30 block). Original art only.

var level: Dictionary = {}
var lid := ""
var mode := ""
var carrier: Dictionary = {}
var player: TTPlayer = null
var platforms: Array = []
var door: TTDoor = null
var runtime: Node = null
var plat_col := Color("#15062E")
var bg_col := Color("#933D4A")
var is_nm := false
var attempt_t := 0.0
var pub: Dictionary = {}

var _st: Dictionary = {}
var _flash_overlay: Node2D = null
var _nodes: Array = []
var _lethal_circles: Array = []
var _escape_nodes: Array = []
var _solid_rects: Array = []


# Full-screen purple modal for the L150 flash (own node so
# the modal covers door/hero without raising the corridor
# layer above them).
class FlashOverlay:
	extends Node2D
	var alpha := 0.0

	func _draw() -> void:
		if alpha > 0.003:
			draw_rect(Rect2(0, 0, 1280, 720),
				Color(0.196, 0.059, 0.439, alpha))


func setup(p_level: Dictionary, p_player: TTPlayer,
		p_platforms: Array, p_door: TTDoor, p_runtime: Node,
		p_plat: Color, p_bg: Color, p_nm: bool) -> void:
	level = p_level
	lid = str(level.get("id", ""))
	player = p_player
	platforms = p_platforms
	door = p_door
	runtime = p_runtime
	plat_col = p_plat
	bg_col = p_bg
	is_nm = p_nm
	z_index = 10  # staircase overrides to -1 below (door above corridor)
	# Fix cycle 2 (M3): layer physics runs AFTER the player
	# (priority 1 > player/runtime 0) so the L149 bounds
	# clamp below is the end-of-frame state, not pre-move.
	process_physics_priority = 1
	for h in level.get("hazards", []):
		if typeof(h) == TYPE_DICTIONARY \
				and str(h.get("type", "")) == "escape_carrier":
			carrier = h
			mode = str(h.get("mode", ""))
	for p in level.get("platforms", []):
		if typeof(p) == TYPE_DICTIONARY \
				and str(p.get("kind", "")) == "solid":
			_solid_rects.append(Rect2(float(p["x"]), float(p["y"]),
				float(p["w"]), float(p["h"])))
	for p in platforms:
		var node := p as TTPlatform
		if node != null and node.escape_prox:
			_escape_nodes.append(node)
	if mode == "staircase":
		z_index = -1  # corridor/eyes behind door + hero
		_flash_overlay = FlashOverlay.new()
		_flash_overlay.z_index = 30
		_flash_overlay.z_as_relative = false
		add_child(_flash_overlay)
	_build_nodes()
	reset()


func _mk_node(draw_it: bool = false) -> TTPlatform:
	var node := TTPlatform.new()
	node.setup({"x": -2000.0, "y": -2000.0, "w": 16.0, "h": 16.0,
		"kind": "solid", "draw": draw_it}, plat_col, 3110.0)
	node.player = player
	add_child(node)
	_nodes.append(node)
	return node


func _build_nodes() -> void:
	_nodes = []
	match mode:
		"rung_climb":
			_mk_node(true)  # push block (drawn by node, plat_col)
			_mk_node(true)  # exit fill
		"staircase":
			for i in range(28):
				_mk_node(false)  # complement collision
			# Fix cycle 2 (Skeptic H1): D30-P2 ledge DELETED.
			# Official P2 corridor bottom is 482 (x40-424) ->
			# 434 (x424-806) -> 386 (x806-1238): two 48 px
			# steps, climbable with rise 57. The old rect-1
			# width 766 was a transcription error; data now
			# [40,384,384,98] and no invented ledge exists.
			for r in carrier.get("ladder_rects", []):
				var node := TTPlatform.new()
				node.setup({"x": float(r[0]), "y": float(r[1]),
					"w": float(r[2]), "h": float(r[3]),
					"kind": "dashed", "escape_prox_feet": 12,
					"escape_dash_colour": "#3B4F78",
					"escape_one_way": true},
					# Ladder dark = bg colour (dark on rose
					# corridor); blue when non-solid.
					bg_col, 3110.0)
				node.player = player
				add_child(node)
				_escape_nodes.append(node)


func _set_node(node: TTPlatform, r: Rect2, active: bool) -> void:
	if node == null:
		return
	if active and (r.size.x <= 0.0 or r.size.y <= 0.0):
		active = false
	node.visible = active
	node.set_collision_disabled(not active)
	if active:
		node.set_live_rect(r)
	else:
		node.set_live_rect(Rect2(-2000, -2000, 1, 1))


func _arr_rect(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func _cx() -> float:
	return player.global_position.x if player != null else 0.0


func _feet() -> float:
	return player.feet_pos().y if player != null else 0.0


func _set_win_allowed(v: bool) -> void:
	if runtime != null:
		runtime.set("door_win_allowed", v)


func reset() -> void:
	attempt_t = 0.0
	_lethal_circles = []
	_st = {}
	match mode:
		"rung_climb":
			_st = {"block": _arr_rect(carrier["block_home"]),
				"pushing": 0, "fill_armed": false,
				"fill_t": -1.0, "fill_done": false}
			_set_win_allowed(true)
		"ball_row":
			_st = {"cys": []}
			_set_win_allowed(true)
		"diamond_fall":
			var sp: Array = carrier["spawn"]
			var pos := Vector2(float(sp[0]), float(sp[1]))
			var hero := player.global_position if player != null \
				else Vector2(660, 160)
			_st = {"pos": pos,
				"heading": (hero - pos).angle(), "rot": 0.0,
				"min_sep": 9999.0, "bounces": 0,
				"bounce_cooldown": 0}
			_set_win_allowed(true)
		"dot_face":
			var col: Array = []
			for i in range((carrier["dot_centres"] as Array).size()):
				col.append(false)
			_st = {"collected": col, "count": 0}
			_set_win_allowed(false)
		"staircase":
			_st = {"phase": 0, "next_phase": -1, "trans_t": -1.0,
				"advances": 0}
			if _flash_overlay != null:
				_flash_overlay.set("alpha", 0.0)
				_flash_overlay.queue_redraw()
			_set_win_allowed(false)
			if player != null:
				player.visible = true
			_apply_phase(0)
	for n in _escape_nodes:
		(n as TTPlatform).escape_solid = false
	step(0.0)


# Returns true if the hero dies this frame (carrier contact).
func step(delta: float) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	attempt_t += delta
	_lethal_circles = []
	match mode:
		"rung_climb":
			_step_rung(delta)
		"ball_row":
			_step_balls(delta)
		"diamond_fall":
			_step_diamond(delta)
		"dot_face":
			_step_dots(delta)
		"staircase":
			_step_staircase(delta)
	_publish()
	queue_redraw()
	var prect := player.player_rect()
	for c in _lethal_circles:
		var cv: Vector3 = c
		var closest := Vector2(
			clampf(cv.x, prect.position.x, prect.end.x),
			clampf(cv.y, prect.position.y, prect.end.y))
		if closest.distance_to(Vector2(cv.x, cv.y)) < cv.z:
			return true
	return false


# ---- L146 rung_climb ---------------------------------------------

func _top_rect() -> Rect2:
	return _arr_rect((carrier["platform_rects"] as Array)[0])


func _apply_prox() -> Array:
	var states: Array = []
	var feet := _feet()
	for n in _escape_nodes:
		var node := n as TTPlatform
		var solid: bool = feet <= node.rect.position.y \
			+ float(carrier.get("prox_feet", 12))
		node.escape_solid = solid
		node.queue_redraw()
		states.append(solid)
	return states


func _step_rung(delta: float) -> void:
	_apply_prox()
	var block: Rect2 = _st["block"]
	var top := _top_rect()
	# Fill arming: grounded on the top segment.
	if player.is_on_floor() and absf(_feet() - top.position.y) < 2.0 \
			and _cx() >= top.position.x - 8.0 \
			and _cx() <= top.end.x + 8.0:
		_st["fill_armed"] = true
	# Fill slide trigger: airborne after arming, feet >= trigger.
	if bool(_st["fill_armed"]) and float(_st["fill_t"]) < 0.0 \
			and not player.is_on_floor() \
			and _feet() >= float(carrier["fill_trigger_feet"]):
		_st["fill_t"] = 0.0
	if float(_st["fill_t"]) >= 0.0 and not bool(_st["fill_done"]):
		_st["fill_t"] = float(_st["fill_t"]) + delta \
			/ float(carrier["fill_slide_s"])
		if float(_st["fill_t"]) >= 1.0:
			_st["fill_t"] = 1.0
			_st["fill_done"] = true
	# Push block: grounded, side contact, input toward block.
	_st["pushing"] = 0
	var dir_in := player.input_dir()
	if delta > 0.0 and dir_in != 0 and player.is_on_floor() \
			and _feet() > block.position.y + 20.0:
		var prect := player.player_rect()
		var touching := false
		if dir_in > 0 and absf(prect.end.x - block.position.x) < 4.0:
			touching = true
		if dir_in < 0 and absf(prect.position.x - block.end.x) < 4.0:
			touching = true
		if touching:
			var want := float(dir_in) \
				* float(carrier["push_speed"]) * delta
			var moved := _clamp_push(block, want)
			if absf(moved) > 0.0001:
				block.position.x += moved
				_st["block"] = block
				_st["pushing"] = dir_in
				# Contact-lock carry (incl. nightmare 317).
				player.global_position.x += moved
	_set_node(_nodes[0], block, true)
	# Exit fill live rect (extension toward the door).
	var fill := _arr_rect(carrier["fill_rect"])
	var prog := clampf(float(_st["fill_t"]), 0.0, 1.0)
	if float(_st["fill_t"]) < 0.0 or prog <= 0.0:
		_set_node(_nodes[1], Rect2(), false)
	else:
		var door_x := float((level["door"] as Dictionary)["x"])
		var live := fill
		live.size.x = fill.size.x * prog
		if door_x < fill.get_center().x:
			live.position.x = fill.end.x - live.size.x
		_set_node(_nodes[1], live, true)


func _clamp_push(block: Rect2, want: float) -> float:
	var limit := want
	var obstacles: Array = _solid_rects.duplicate()
	for h in level.get("hazards", []):
		if typeof(h) == TYPE_DICTIONARY \
				and str(h.get("type", "")) == "spikes":
			obstacles.append(Rect2(float(h["x"]), float(h["y"]),
				float(h["w"]), float(h["h"])))
	for o in obstacles:
		var ob: Rect2 = o
		var v_overlap: float = minf(block.end.y, ob.end.y) \
			- maxf(block.position.y, ob.position.y)
		# Floating block bottom == block top also stops the push
		# (spec stop flush with floating-block edge).
		# Fix cycle 2 (H2): the +2 flush allowance must keep
		# the obstacle ENGAGED at the stop (block end 530 vs
		# floating edge 528; NM block left 750 vs edge 752).
		# The old >= end-0.5 test dropped the obstacle once
		# the allowance was consumed and the bump clamp then
		# overshot the stop by 6 px (474 / NM 744).
		var flush_top: bool = absf(ob.end.y - block.position.y) < 0.5
		if v_overlap <= 0.0 and not flush_top:
			continue
		var engage := 2.5 if flush_top else 0.5
		if want > 0.0 and ob.position.x >= block.end.x - engage:
			limit = minf(limit, maxf(0.0,
				ob.position.x - block.end.x
				+ (2.0 if flush_top else 0.0)))
		if want < 0.0 and ob.end.x <= block.position.x + engage:
			limit = maxf(limit, -maxf(0.0,
				block.position.x - ob.end.x
				+ (2.0 if flush_top else 0.0)))
	return limit


# ---- L147 ball_row ------------------------------------------------

func ball_cy(i: int, ac: float) -> float:
	var period := float(carrier["period_s"])
	var off := float((carrier["offsets"] as Array)[i])
	var u := fposmod(ac / period + off, 1.0)
	var apex := float(carrier["cy_apex"])
	var contact := float(carrier["cy_contact"])
	return contact - (contact - apex) * (1.0 - pow(2.0 * u - 1.0, 2.0))


func _step_balls(_delta: float) -> void:
	var cys: Array = []
	var cxs: Array = carrier["ball_cxs"]
	for i in range(cxs.size()):
		var cy := ball_cy(i, attempt_t)
		cys.append(cy)
		_lethal_circles.append(Vector3(float(cxs[i]), cy,
			float(carrier["r"])))
	_st["cys"] = cys


# ---- L148 diamond_fall --------------------------------------------

func _step_diamond(delta: float) -> void:
	var pos: Vector2 = _st["pos"]
	var heading := float(_st["heading"])
	if delta > 0.0:
		var hero := player.global_position
		var want := (hero - pos).angle()
		var turn := deg_to_rad(float(carrier["turn_deg_s"])) * delta
		var diff := wrapf(want - heading, -PI, PI)
		heading += clampf(diff, -turn, turn)
		pos += Vector2(cos(heading), sin(heading)) \
			* float(carrier["speed_px_s"]) * delta
		if int(_st.get("bounce_cooldown", 0)) > 0:
			_st["bounce_cooldown"] = \
				int(_st["bounce_cooldown"]) - 1
		# Bounce off solids, centre offset bounce_offset.
		var off := float(carrier["bounce_offset"])
		for o in _solid_rects:
			var ob: Rect2 = (o as Rect2).grow(off)
			if ob.has_point(pos):
				var dl: float = pos.x - ob.position.x
				var dr: float = ob.end.x - pos.x
				var dt2: float = pos.y - ob.position.y
				var db: float = ob.end.y - pos.y
				var m: float = minf(minf(dl, dr), minf(dt2, db))
				var v := Vector2(cos(heading), sin(heading))
				if m == dl:
					pos.x = ob.position.x
					v.x = -absf(v.x)
				elif m == dr:
					pos.x = ob.end.x
					v.x = absf(v.x)
				elif m == dt2:
					pos.y = ob.position.y
					v.y = -absf(v.y)
				else:
					pos.y = ob.end.y
					v.y = absf(v.y)
				heading = v.angle()
				# Fix cycle 2 (Skeptic L5): corner-snap
				# contact re-fires every frame while homing
				# presses the diamond into a grown-rect
				# corner (43 counted bounces, position
				# frozen). Count one bounce per contact
				# episode (10-frame cooldown); snap/reflect
				# and lethal law unchanged.
				if int(_st.get("bounce_cooldown", 0)) <= 0:
					_st["bounces"] = int(_st["bounces"]) + 1
					_st["bounce_cooldown"] = 10
		_st["rot"] = float(_st["rot"]) \
			+ deg_to_rad(float(carrier["rotation_deg_s"])) * delta
	_st["pos"] = pos
	_st["heading"] = heading
	var prect := player.player_rect()
	var closest := Vector2(clampf(pos.x, prect.position.x, prect.end.x),
		clampf(pos.y, prect.position.y, prect.end.y))
	var sep := closest.distance_to(pos)
	if sep < float(_st["min_sep"]):
		_st["min_sep"] = sep
	_lethal_circles.append(Vector3(pos.x, pos.y,
		float(carrier["lethal_r"])))


func spawn_block_live_rect() -> Rect2:
	var r := _arr_rect(carrier["spawn_block_rect"])
	var sink_ac := float(carrier["spawn_block_sink_ac"])
	var sink_s := float(carrier["spawn_block_sink_s"])
	if attempt_t <= sink_ac:
		return r
	var prog := clampf((attempt_t - sink_ac) / sink_s, 0.0, 1.0)
	var top := r.position.y + r.size.y * prog
	return Rect2(r.position.x, top, r.size.x, r.end.y - top)


# ---- L149 dot_face --------------------------------------------------

func _clamp_bounds() -> void:
	# Chamber bounds law: cx [20,1260], feet >= 78, enforced
	# as end-of-frame state (see _physics_process below).
	if player == null or not is_instance_valid(player):
		return
	var b: Dictionary = carrier["bounds"]
	var cxr: Array = b["cx"]
	var cx := clampf(_cx(), float(cxr[0]), float(cxr[1]))
	if cx != _cx():
		player.global_position.x = cx
		if (cx <= float(cxr[0]) and player.velocity.x < 0.0) \
				or (cx >= float(cxr[1])
				and player.velocity.x > 0.0):
			player.velocity.x = 0.0
	if _feet() < float(b["feet_min"]):
		player.global_position.y += float(b["feet_min"]) - _feet()
		if player.velocity.y < 0.0:
			player.velocity.y = 0.0


func _physics_process(_delta: float) -> void:
	# Fix cycle 2 (M3): post-player bounds enforcement. The
	# runtime step (priority 0, before player physics) alone
	# let the hero end frames at cx1287.6 / feet77.4 (move +
	# solid depenetration after the clamp).
	if mode == "dot_face":
		_clamp_bounds()


func _step_dots(_delta: float) -> void:
	_clamp_bounds()
	var prect := player.player_rect().grow(
		float(carrier["collect_expand"]))
	var centres: Array = carrier["dot_centres"]
	var collected: Array = _st["collected"]
	var count := 0
	for i in range(centres.size()):
		if not bool(collected[i]):
			var c: Array = centres[i]
			# Fix cycle 2: collect edge INCLUSIVE (dot centre
			# exactly at bbox+expand collects; Rect2.has_point
			# excluded the right/bottom edge).
			var px := float(c[0])
			var py := float(c[1])
			if px >= prect.position.x and px <= prect.end.x \
					and py >= prect.position.y \
					and py <= prect.end.y:
				collected[i] = true
		if bool(collected[i]):
			count += 1
	_st["collected"] = collected
	_st["count"] = count
	_set_win_allowed(count >= int(carrier["unlock_count"]))


# ---- L150 staircase -------------------------------------------------

func _complement(corridor: Array) -> Array:
	var rects: Array = [Rect2(0, 0, 1280, 720)]
	for c in corridor:
		var cut := _arr_rect(c)
		var out: Array = []
		for r in rects:
			var rect: Rect2 = r
			if not rect.intersects(cut):
				out.append(rect)
				continue
			if cut.position.x > rect.position.x:
				out.append(Rect2(rect.position.x, rect.position.y,
					cut.position.x - rect.position.x, rect.size.y))
			if cut.end.x < rect.end.x:
				out.append(Rect2(cut.end.x, rect.position.y,
					rect.end.x - cut.end.x, rect.size.y))
			var ix0: float = maxf(rect.position.x, cut.position.x)
			var ix1: float = minf(rect.end.x, cut.end.x)
			if cut.position.y > rect.position.y:
				out.append(Rect2(ix0, rect.position.y, ix1 - ix0,
					cut.position.y - rect.position.y))
			if cut.end.y < rect.end.y:
				out.append(Rect2(ix0, cut.end.y, ix1 - ix0,
					rect.end.y - cut.end.y))
		rects = out
	# Drop <4 px complement slivers (snapped-rect artifacts,
	# e.g. P5 y192-194 slab x950-998 would seal the last
	# step; corridor draw/G5 unchanged, collision only).
	var kept: Array = []
	for r in rects:
		var rect: Rect2 = r
		if rect.size.x >= 4.0 and rect.size.y >= 4.0:
			kept.append(rect)
	return kept


func _apply_phase(phase: int) -> void:
	var corridor: Array = (carrier["corridor_rects"] as Array)[phase]
	var comp := _complement(corridor)
	for i in range(_nodes.size()):
		if i < comp.size():
			_set_node(_nodes[i], comp[i], true)
		else:
			_set_node(_nodes[i], Rect2(), false)
	# Ladder only in phase 3 (index 2).
	for n in _escape_nodes:
		var node := n as TTPlatform
		node.visible = phase == 2
		node.set_collision_disabled(phase != 2)
		if phase != 2:
			node.escape_solid = false
	if door != null:
		door.centre = Vector2(float(carrier["door_cx"]),
			float((carrier["phase_bases"] as Array)[phase]))
		door.fade = 1.0
		door.queue_redraw()
	_set_win_allowed(phase == 4)


func _step_staircase(delta: float) -> void:
	var phase := int(_st["phase"])
	if float(_st["trans_t"]) >= 0.0:
		_st["trans_t"] = float(_st["trans_t"]) + delta
		var t := float(_st["trans_t"])
		var split_s := float(carrier["split_s"])
		var absent_s := float(carrier["absent_s"])
		var flash_s := float(carrier["flash_s"])
		var total := float(carrier["transition_s"])
		# Hero hidden/frozen at next phase spawn.
		var spawns: Array = carrier["phase_spawns"]
		var sp: Array = spawns[int(_st["next_phase"])]
		player.visible = false
		player.velocity = Vector2.ZERO
		player.global_position = Vector2(float(sp[0]),
			float(sp[1]) - player.ph * 0.5)
		# Recheck fix round 1 (MED-2): corridor/eye morph
		# happens INSIDE the flash, under the purple modal
		# peak (official: rose collapses ~flash+0.10 s, peak
		# ~flash+0.23 s, new corridor emerges as it recedes);
		# the new door appears only near flash end
		# (~flash+0.47 s), hero returns at total.
		var morph_t := split_s + absent_s + flash_s * 0.45
		var door_t := split_s + absent_s + flash_s * 0.80
		if t >= morph_t and phase != int(_st["next_phase"]):
			_st["phase"] = int(_st["next_phase"])
			phase = int(_st["phase"])
			_apply_phase(phase)
		if door != null:
			door.fade = 1.0 if t >= door_t else 0.0
			door.queue_redraw()
		# Flash modal alpha profile: ramp to ~0.97 at
		# flash*0.45, recede to 0 at total (official mean
		# B 51 -> 111 peak -> 52).
		if _flash_overlay != null:
			var fa := 0.0
			if t >= split_s + absent_s:
				var fu := clampf((t - split_s - absent_s)
					/ flash_s, 0.0, 1.0)
				fa = (fu / 0.45 if fu < 0.45
					else (1.0 - fu) / 0.55) * 0.97
			_flash_overlay.set("alpha", clampf(fa, 0.0, 0.97))
			_flash_overlay.queue_redraw()
		if t >= total:
			_st["trans_t"] = -1.0
			_st["next_phase"] = -1
			player.visible = true
			if _flash_overlay != null:
				_flash_overlay.set("alpha", 0.0)
				_flash_overlay.queue_redraw()
			if door != null:
				door.fade = 1.0
				door.queue_redraw()
		return
	if phase == 2:
		_apply_prox()
	# Phase advance on door panel overlap (phases 1-4).
	if phase < 4:
		var panel := Rect2(float(carrier["door_cx"]) - 17.0,
			float((carrier["phase_bases"] as Array)[phase]) - 40.0,
			34.0, 40.0)
		if player.player_rect().intersects(panel):
			_st["next_phase"] = phase + 1
			_st["trans_t"] = 0.0
			_st["advances"] = int(_st["advances"]) + 1
			_set_win_allowed(false)


# ---- publish / draw -------------------------------------------------

func _publish() -> void:
	pub = {"mode": mode, "ac": attempt_t, "lid": lid}
	match mode:
		"rung_climb":
			var states: Array = []
			for n in _escape_nodes:
				states.append((n as TTPlatform).escape_solid)
			pub["block"] = _st["block"]
			pub["pushing"] = _st["pushing"]
			pub["fill_armed"] = _st["fill_armed"]
			pub["fill_t"] = _st["fill_t"]
			pub["fill_done"] = _st["fill_done"]
			pub["prox"] = states
		"ball_row":
			pub["ball_cys"] = (_st["cys"] as Array).duplicate()
			pub["ball_cxs"] = (carrier["ball_cxs"] as Array).duplicate()
		"diamond_fall":
			pub["diamond"] = _st["pos"]
			pub["heading_deg"] = rad_to_deg(float(_st["heading"]))
			pub["rot_deg"] = rad_to_deg(float(_st["rot"]))
			pub["min_sep"] = _st["min_sep"]
			pub["bounces"] = _st["bounces"]
			pub["spawn_block"] = spawn_block_live_rect()
		"dot_face":
			pub["dots"] = _st["count"]
			pub["remaining"] = (carrier["dot_centres"] as Array).size() \
				- int(_st["count"])
			pub["unlocked"] = int(_st["count"]) \
				>= int(carrier["unlock_count"])
		"staircase":
			pub["phase"] = int(_st["phase"]) + 1
			pub["transitioning"] = float(_st["trans_t"]) >= 0.0
			pub["trans_t"] = _st["trans_t"]
			pub["advances"] = _st["advances"]
			pub["star_persists"] = carrier["star_persists"]
			# Fix cycle 2 (M2): transition stage + live door
			# base published so probes assert split/absent/
			# flash sub-timing and per-phase bases from the
			# runtime, not hardcoded detail strings.
			var tt := float(_st["trans_t"])
			var stage := "none"
			if tt >= 0.0:
				if tt < float(carrier["split_s"]):
					stage = "split"
				elif tt < float(carrier["split_s"]) \
						+ float(carrier["absent_s"]):
					stage = "absent"
				else:
					stage = "flash"
			pub["trans_stage"] = stage
			pub["door_fade"] = door.fade if door != null else -1.0
			pub["door_base"] = float(
				(carrier["phase_bases"] as Array)[
					int(_st["phase"])])
			pub["door_cx"] = float(carrier["door_cx"])


func _draw() -> void:
	match mode:
		"ball_row":
			var cxs: Array = carrier["ball_cxs"]
			var cys: Array = _st.get("cys", [])
			for i in range(mini(cxs.size(), cys.size())):
				draw_circle(Vector2(float(cxs[i]), float(cys[i])),
					float(carrier["r"]), plat_col)
		"diamond_fall":
			var sb := spawn_block_live_rect()
			if sb.size.y > 0.5:
				draw_rect(sb, plat_col)
			var pos: Vector2 = _st.get("pos", Vector2.ZERO)
			var rot := float(_st.get("rot", 0.0))
			var rad := float(carrier["diag"]) * 0.5
			var pts := PackedVector2Array()
			for k in range(4):
				var a := rot + float(k) * PI * 0.5
				pts.append(pos + Vector2(cos(a), sin(a)) * rad)
			draw_colored_polygon(pts, plat_col)
			draw_circle(pos, 4.0, Color("#3B4F78"))
		"dot_face":
			var centres: Array = carrier["dot_centres"]
			var collected: Array = _st.get("collected", [])
			for i in range(centres.size()):
				if i < collected.size() and bool(collected[i]):
					continue
				var c: Array = centres[i]
				draw_circle(Vector2(float(c[0]), float(c[1])),
					float(carrier["dot_r"]), plat_col)
		"staircase":
			_draw_staircase()


func _draw_staircase() -> void:
	var phase := int(_st.get("phase", 0))
	var corridor: Array = (carrier["corridor_rects"] as Array)[phase]
	for c in corridor:
		draw_rect(_arr_rect(c), plat_col)
	# Eyes (decoration, dark-red on dark bg). Fix cycle 2
	# (M4): measured forms, not smooth ovals -- almond/wing
	# is an angry wing (inner-top peak, outer-bottom tip,
	# concave bottom edge); claw is an inward-pointing body
	# with three trailing streaks (fresh component profiles
	# n6960/n7140/n7380/n7650/n7980). Orientation is toward
	# the PAIR centre, so nightmare mirroring is exact.
	# Polygon v-scale targets the pinned area fraction
	# (area vpx*4 / bbox); bbox itself is the pinned rect.
	var eye_col := Color(str(carrier["eye_colour"]))
	var eyes: Array = (carrier["eye_phases"] as Array)[phase]
	var pair_cx := 0.0
	for e0 in eyes:
		pair_cx += _arr_rect(e0["rect"]).get_center().x
	if eyes.size() > 0:
		pair_cx /= float(eyes.size())
	for e in eyes:
		var r := _arr_rect(e["rect"])
		var shape := str(e["shape"])
		var frac: float = float(e["area"]) * 4.0 \
			/ (r.size.x * r.size.y)
		var inward_right: bool = r.get_center().x < pair_cx
		var polys: Array = []
		var base_frac := 0.353
		if shape == "claw":
			base_frac = 0.532
			polys = [
				[[0.30, 0.18], [0.55, 0.08], [0.82, 0.30],
					[1.0, 0.50], [0.84, 0.66], [0.58, 0.92],
					[0.34, 0.88], [0.28, 0.55]],
				[[0.0, 0.02], [0.30, 0.10], [0.32, 0.22],
					[0.02, 0.20]],
				[[0.0, 0.34], [0.28, 0.38], [0.28, 0.52],
					[0.0, 0.52]],
				[[0.0, 0.72], [0.30, 0.70], [0.32, 0.84],
					[0.02, 0.90]],
			]
		else:
			polys = [
				[[0.0, 0.96], [0.18, 0.72], [0.42, 0.45],
					[0.66, 0.22], [0.84, 0.02], [0.88, 0.30],
					[0.92, 0.62], [0.99, 0.80], [0.72, 0.78],
					[0.45, 0.80], [0.20, 0.88]],
			]
		var vscale := clampf(frac / base_frac, 0.7, 1.25)
		for poly in polys:
			var pts := PackedVector2Array()
			for uv in poly:
				var u := float(uv[0])
				var v := clampf(0.5 + (float(uv[1]) - 0.5)
					* vscale, 0.0, 1.0)
				var px := r.position.x + u * r.size.x \
					if inward_right else \
					r.end.x - u * r.size.x
				pts.append(Vector2(px,
					r.position.y + v * r.size.y))
			draw_colored_polygon(pts, eye_col)
	# Transition visuals (recheck fix round 1, MED-2):
	# door MELTS/sinks -- a dark jagged cap descends over
	# the panel, light extent shrinks in steps toward the
	# floor (official light top base-40 -> -34 -> -24 ->
	# -12 -> gone over split_s); then absent; then a full
	# purple modal flash peaking mid-flash (official mean
	# B 51 -> 111 -> 52, rose -> 0 at peak) with the phase
	# morph inside it (see _step_staircase).
	var t := float(_st.get("trans_t", -1.0))
	if t >= 0.0:
		var split_s := float(carrier["split_s"])
		if t < split_s:
			var base := float(
				(carrier["phase_bases"] as Array)[phase])
			var cx := float(carrier["door_cx"])
			var u := t / split_s
			var h := 34.0
			if u >= 0.92:
				h = 4.0
			elif u >= 0.78:
				h = 12.0
			elif u >= 0.55:
				h = 24.0
			# Remaining light panel (bottom fixed).
			draw_rect(Rect2(cx - 17.0, base - h, 34.0, h),
				Color("#C3C3C3"))
			# Grey centre streak (official melt shading).
			draw_rect(Rect2(cx - 4.0, base - h, 8.0, h),
				Color(0.45, 0.45, 0.45, 0.45))
			# Dark jagged cap descending over the top.
			draw_rect(Rect2(cx - 19.0, base - h - 8.0,
				38.0, 8.0), bg_col)
			for k in range(5):
				var tx := cx - 17.0 + float(k) * 6.8
				draw_colored_polygon(PackedVector2Array([
					Vector2(tx, base - h),
					Vector2(tx + 6.8, base - h),
					Vector2(tx + 3.4, base - h + 7.0)]),
					bg_col)
		# Flash modal drawn by _flash_overlay (z 30).


# ---- probe / shot hooks (not gameplay) ------------------------------

func debug_set_ac(t: float) -> void:
	attempt_t = t
	step(0.0)


func debug_pin_diamond(pos: Vector2) -> void:
	_st["pos"] = pos
	step(0.0)


func debug_set_dots_remaining(remaining: Array) -> void:
	var centres: Array = carrier["dot_centres"]
	var collected: Array = []
	for c in centres:
		collected.append(true)
	for r in remaining:
		for i in range(centres.size()):
			if int(centres[i][0]) == int(r[0]) \
					and int(centres[i][1]) == int(r[1]):
				collected[i] = false
	_st["collected"] = collected
	step(0.0)


func debug_set_block(left_x: float) -> void:
	# Shot-state hook (M1): place push block at the official
	# pushed stop for bottom/top G5 states.
	var block: Rect2 = _st["block"]
	block.position.x = left_x
	_st["block"] = block
	step(0.0)


func debug_set_phase(phase1: int) -> void:
	_st["phase"] = clampi(phase1 - 1, 0, 4)
	_st["next_phase"] = -1
	_st["trans_t"] = -1.0
	if _flash_overlay != null:
		_flash_overlay.set("alpha", 0.0)
		_flash_overlay.queue_redraw()
	if player != null:
		player.visible = true
	_apply_phase(int(_st["phase"]))
	step(0.0)
