class_name TTD29Layer
extends Node2D

# Door 29 D29 (14 Dec 2026, DESIGN-SPEC rev. 2.3): Sharp carrier
# state machines + draw. The runtime (level_runtime.gd) owns the
# frame loop / death / warp teleport and calls setup/step/reset/
# on_warp_start/on_warp_finish; this layer owns all carrier law
# (cluster_slide, pyramid, chasing_spike, corridor_saw,
# homing_column), dynamic solid nodes (pillar / tiers / trail
# blocks / bottom stations), dashed group state (L145), lethal
# rects/circles, and original-art drawing (palette platform
# colour teeth/mass/disc/column, dashed blue #325376).
# Data fields arrive already mirrored/scaled in nightmare
# (nightmare.gd D29 block); `dir` is the route direction sign
# (+1 normal L141/L143, -1 normal L142; flips in nightmare).

var level: Dictionary = {}
var lid := ""
var mode := ""
var carrier: Dictionary = {}
var player: TTPlayer = null
var platforms: Array = []
var plat_col := Color("#34013D")
var bg_col := Color("#8C6454")
var is_nm := false
var dir := 1.0
var attempt_t := 0.0
var pub: Dictionary = {}
# Occlusion probe hook (G7): draw pass clusters in marker colour;
# the pillar is drawn after them, so marker px inside the pillar
# rect must be 0 during overlap.
var marker_pass := false

var _st: Dictionary = {}
var _nodes: Array = []
var _lethal_rects: Array = []
var _lethal_circles: Array = []
var _items: Array = []
var _prev_cx := 0.0
var _prev_feet := 0.0
var _prev_vx_sign := 0.0
var _teleporting := false
var _entry_feet := 0.0


func setup(p_level: Dictionary, p_player: TTPlayer,
		p_platforms: Array, p_plat: Color, p_bg: Color,
		p_nm: bool) -> void:
	level = p_level
	lid = str(level.get("id", ""))
	player = p_player
	platforms = p_platforms
	plat_col = p_plat
	bg_col = p_bg
	is_nm = p_nm
	z_index = 10
	for h in level.get("hazards", []):
		if typeof(h) == TYPE_DICTIONARY \
				and str(h.get("type", "")) == "sharp_carrier":
			carrier = h
			mode = str(h.get("mode", ""))
	var spawn: Dictionary = level.get("spawn", {})
	var door: Dictionary = level.get("door", {})
	dir = 1.0 if float(door.get("x", 0.0)) >= float(spawn.get("x", 0.0)) else -1.0
	if lid == "L144":
		# Route starts rightward (normal) toward gap 1.
		dir = -1.0 if is_nm else 1.0
	_build_nodes()
	reset()


func _mk_node() -> TTPlatform:
	var node := TTPlatform.new()
	node.setup({"x": -2000.0, "y": -2000.0, "w": 16.0, "h": 16.0,
		"kind": "solid", "draw": false}, plat_col, 3110.0)
	node.player = player
	add_child(node)
	_nodes.append(node)
	return node


func _build_nodes() -> void:
	_nodes = []
	match mode:
		"cluster_slide":
			_mk_node()  # pillar
		"pyramid":
			for i in range(6):
				_mk_node()
		"chasing_spike":
			for i in range(25):
				_mk_node()
		"corridor_saw":
			for i in range(3):
				_mk_node()


func _set_node(node: TTPlatform, r: Rect2, active: bool) -> void:
	if node == null:
		return
	if active and (r.size.x <= 0.0 or r.size.y <= 0.0):
		active = false
	if active and node.visible and node._live_rect == r:
		return
	node.visible = active
	node.set_collision_disabled(not active)
	if active:
		node.set_live_rect(r)
	else:
		node.set_live_rect(Rect2(-2000, -2000, 1, 1))


func _arr_rect(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func _hero_cx() -> float:
	return player.global_position.x if player != null else 0.0


func _hero_feet() -> float:
	return player.feet_pos().y if player != null else 0.0


func reset() -> void:
	_items = []
	_lethal_rects = []
	_lethal_circles = []
	attempt_t = 0.0
	_teleporting = false
	_prev_cx = _hero_cx()
	_prev_feet = _hero_feet()
	_prev_vx_sign = 0.0
	_st = {}
	match mode:
		"cluster_slide":
			_st = {"detach1": false, "detach2": false,
				"tooth1_x": 0.0, "tooth2_x": 0.0,
				"pillar_t": -1.0, "passes": []}
			for p in carrier.get("passes", []):
				_st["passes"].append({"x": 0.0, "active": false,
					"done": false})
		"pyramid":
			_st = {"phase": "pre", "t": 0.0}
		"chasing_spike":
			var sr := _arr_rect(carrier.get("spike_rect", [632, 468, 12, 14]))
			_st = {"spike_cx": sr.get_center().x, "active": false,
				"motion": 0.0, "rev_t": -1.0, "armed": false,
				"disarmed": false, "first_turn": false,
				"reached_arm": false, "filled": {},
				"pending": [], "last_accept": -99.0}
		"corridor_saw":
			_st = {"corr": 0, "saw_state": "waiting",
				"saw_cx": 0.0, "saw_cy": 0.0, "drop_t": 0.0,
				"seg_t": -1.0, "seg_y": 0.0, "seg_vy": 0.0,
				"stations_filled": [false, false, false]}
		"homing_column":
			_st = {"col_cx": float(carrier.get("start_cx", 638.0)),
				"col_dir": 0.0, "ur_slid": false,
				"was_on_tr": false, "segs": []}
			for p in platforms:
				var node := p as TTPlatform
				if node != null and node.sharp_group != "":
					_st["segs"].append({"node": node,
						"group": node.sharp_group,
						"top": node.rect.position.y,
						"purple": node.sharp_group == "bottom",
						"latched": false})
					node.sharp_solid = node.sharp_group == "bottom"
			# UR pad back to rest centre.
			for p in platforms:
				var node2 := p as TTPlatform
				if node2 != null and node2.kind == "warp":
					node2.position.x = node2.rect.get_center().x
					node2.queue_redraw()
	for n in _nodes:
		_set_node(n, Rect2(), false)
	# Bar-4 segment restore (only on death/reset, R-07).
	if mode == "corridor_saw":
		var seg := _segment_node()
		if seg != null:
			seg.visible = true
			seg.set_collision_disabled(false)
			seg.set_live_rect(seg.rect)
	step(0.0, false)


func _segment_node() -> TTPlatform:
	for p in platforms:
		var node := p as TTPlatform
		if node != null and node.sharp_segment:
			return node
	return null


func _ur_pad_node() -> TTPlatform:
	# The UR pad is the warp whose slide target is set in data;
	# identified by rest centre y 264 (mirror-invariant).
	for p in platforms:
		var node := p as TTPlatform
		if node != null and node.kind == "warp" \
				and absf(node.rect.get_center().y - 264.0) < 1.0:
			return node
	return null


func on_warp_start(exit_point: Vector2, entry_feet: float) -> void:
	_teleporting = true
	_entry_feet = entry_feet
	if mode != "homing_column":
		return
	# Group activation at transit start (both segments purple,
	# latch re-armed). Exit group by exit feet-y band.
	var group := "bottom"
	if exit_point.y <= 160.0:
		group = "top"
	elif exit_point.y <= 300.0:
		group = "mid"
	if group != "bottom":
		for sg in _st.get("segs", []):
			if str(sg["group"]) == group:
				sg["purple"] = true
				sg["latched"] = true
	_apply_dashed()
	_publish()


func on_warp_finish(_exit_point: Vector2) -> void:
	_teleporting = false
	_prev_cx = _hero_cx()
	_prev_feet = _hero_feet()
	_prev_vx_sign = 0.0
	_publish()


func _apply_dashed() -> void:
	for sg in _st.get("segs", []):
		var node := sg["node"] as TTPlatform
		if node != null:
			node.sharp_solid = bool(sg["purple"])
			node.queue_redraw()


# Returns true if the hero dies this frame.
func step(delta: float, teleporting: bool) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	attempt_t += delta
	_teleporting = teleporting
	_items = []
	_lethal_rects = []
	_lethal_circles = []
	match mode:
		"cluster_slide":
			_step_cluster(delta)
		"pyramid":
			_step_pyramid(delta)
		"chasing_spike":
			_step_chase(delta)
		"corridor_saw":
			_step_saw(delta)
		"homing_column":
			_step_column(delta)
	_update_visuals()
	_publish()
	_prev_cx = _hero_cx()
	_prev_feet = _hero_feet()
	var vx := player.velocity.x
	if absf(vx) > 1.0:
		_prev_vx_sign = signf(vx)
	if teleporting:
		return false
	var prect := player.player_rect()
	for r in _lethal_rects:
		if prect.intersects(r):
			return true
	for c in _lethal_circles:
		var cv: Vector3 = c
		var closest := Vector2(
			clampf(cv.x, prect.position.x, prect.end.x),
			clampf(cv.y, prect.position.y, prect.end.y))
		if closest.distance_to(Vector2(cv.x, cv.y)) < cv.z:
			return true
	return false


# ---- L141 cluster_slide -------------------------------------------

func _step_cluster(delta: float) -> void:
	var cx := _hero_cx()
	var feet := _hero_feet()
	var airborne := not player.is_on_floor()
	var cl := Rect2(float(carrier.get("x", 328.0)),
		float(carrier.get("y", 370.0)), float(carrier.get("w", 44.0)),
		float(carrier.get("h", 18.0)))
	var tooth_w := float(carrier.get("tooth_w", 14.0))
	var speed := float(carrier.get("slide_speed", 290.0))
	var stations: Array = carrier.get("stations", [232.0, 454.0])
	# Detach triggers (mirrored thresholds arrive in data).
	if not bool(_st["detach1"]):
		var trig := float(carrier.get("detach1_cx", 180.0))
		if (dir > 0.0 and cx >= trig) or (dir < 0.0 and cx <= trig):
			_st["detach1"] = true
			_st["tooth1_x"] = cl.position.x if dir > 0.0 \
				else cl.end.x - tooth_w
	if not bool(_st["detach2"]):
		var trig2 := float(carrier.get("detach2_cx", 320.0))
		var crossed := (dir > 0.0 and cx >= trig2) \
			or (dir < 0.0 and cx <= trig2)
		if crossed and (airborne
				or not bool(carrier.get("detach2_airborne", true))):
			_st["detach2"] = true
			_st["tooth2_x"] = cl.end.x - tooth_w if dir > 0.0 \
				else cl.position.x
	# Slide teeth toward stations.
	if bool(_st["detach1"]):
		_st["tooth1_x"] = move_toward(float(_st["tooth1_x"]),
			float(stations[0]), speed * delta)
	if bool(_st["detach2"]):
		_st["tooth2_x"] = move_toward(float(_st["tooth2_x"]),
			float(stations[1]), speed * delta)
	# Remaining cluster.
	var remain := cl
	if bool(_st["detach1"]):
		remain = Rect2(cl.position.x + 16.0, cl.position.y, 28.0,
			cl.size.y) if dir > 0.0 else Rect2(cl.position.x,
			cl.position.y, 28.0, cl.size.y)
	_lethal_rects.append(remain)
	_items.append({"kind": "teeth", "rect": remain, "pitch": 14.0})
	if bool(_st["detach1"]):
		var t1 := Rect2(float(_st["tooth1_x"]), cl.position.y,
			tooth_w, cl.size.y)
		_lethal_rects.append(t1)
		_items.append({"kind": "teeth", "rect": t1, "pitch": 14.0})
	if bool(_st["detach2"]):
		var t2 := Rect2(float(_st["tooth2_x"]), cl.position.y,
			tooth_w, cl.size.y)
		_lethal_rects.append(t2)
		_items.append({"kind": "teeth", "rect": t2, "pitch": 14.0})
	# Pillar + spike.
	var pil: Dictionary = carrier.get("pillar", {})
	var pil_rect := _arr_rect(pil.get("rect", [662, 336, 48, 52]))
	var rise_s := float(pil.get("rise_s", 0.2))
	if float(_st["pillar_t"]) < 0.0:
		var ptrig := float(pil.get("trigger_cx", 610.0))
		if (dir > 0.0 and cx >= ptrig) or (dir < 0.0 and cx <= ptrig):
			_st["pillar_t"] = 0.0
	var pillar_live := Rect2()
	if float(_st["pillar_t"]) >= 0.0:
		_st["pillar_t"] = float(_st["pillar_t"]) + delta
		var u := clampf(float(_st["pillar_t"]) / rise_s, 0.0, 1.0)
		var top := lerpf(pil_rect.end.y, pil_rect.position.y, u)
		pillar_live = Rect2(pil_rect.position.x, top,
			pil_rect.size.x, pil_rect.end.y - top)
		_set_node(_nodes[0], pillar_live, true)
		# Push a hero overlapping the rising pillar onto its top
		# (never crush; side contact blocks via physics).
		var prect := player.player_rect()
		if prect.intersects(pillar_live) and feet > top + 2.0 \
				and prect.get_center().x > pil_rect.position.x \
				and prect.get_center().x < pil_rect.end.x:
			player.global_position.y = top - player.ph * 0.5
			if player.velocity.y > 0.0:
				player.velocity.y = 0.0
	# Passes (drawn BEFORE the pillar: occluded_by_pillar).
	var pass_defs: Array = carrier.get("passes", [])
	if float(_st["pillar_t"]) >= 0.0:
		for i in range(pass_defs.size()):
			var pd: Dictionary = pass_defs[i]
			var ps: Dictionary = _st["passes"][i]
			if bool(ps["done"]):
				continue
			if not bool(ps["active"]) \
					and float(_st["pillar_t"]) >= float(pd.get("delay_s", 1.4)):
				ps["active"] = true
				ps["x"] = 1280.0 if dir > 0.0 \
					else -float(pd.get("w", 36.0))
			if bool(ps["active"]):
				ps["x"] = float(ps["x"]) \
					- dir * float(pd.get("speed", 596.0)) * delta
				var pr := Rect2(float(ps["x"]), cl.position.y,
					float(pd.get("w", 36.0)), cl.size.y)
				if pr.end.x < 0.0 or pr.position.x > 1280.0:
					ps["active"] = false
					ps["done"] = true
				else:
					_lethal_rects.append(pr)
					_items.append({"kind": "teeth", "rect": pr,
						"pitch": 14.0, "pass": true})
	if pillar_live.size.x > 0.0:
		_items.append({"kind": "rect", "rect": pillar_live})
		if float(_st["pillar_t"]) >= rise_s:
			var spike := _arr_rect(pil.get("spike_rect",
				[728, 370, 14, 18]))
			_lethal_rects.append(spike)
			_items.append({"kind": "teeth", "rect": spike,
				"pitch": 14.0})


# ---- L142 pyramid --------------------------------------------------

func _tier_rects() -> Array:
	# Current tier rects by phase (growth/sink/rise interpolate).
	var sunk: Array = carrier.get("tiers_sunk", [])
	var risen: Array = carrier.get("tiers_risen", [])
	var phase := str(_st.get("phase", "pre"))
	var t := float(_st.get("t", 0.0))
	var out: Array = []
	match phase:
		"pre":
			return out
		"growth":
			var spike := _arr_rect(carrier.get("spike_rect",
				[632, 370, 12, 18]))
			var u := clampf(t / float(carrier.get("growth_s", 2.5)),
				0.0, 1.0)
			for r in risen:
				var rr := _arr_rect(r)
				out.append(Rect2(
					spike.position.lerp(rr.position, u),
					spike.size.lerp(rr.size, u)))
		"risen", "creep":
			for r in risen:
				out.append(_arr_rect(r))
		"sink":
			var u2 := clampf(t / float(carrier.get("sink_s", 0.6)),
				0.0, 1.0)
			for i in range(risen.size()):
				var a := _arr_rect(risen[i])
				var b := _arr_rect(sunk[i])
				out.append(Rect2(a.position.lerp(b.position, u2),
					a.size.lerp(b.size, u2)))
		"sunk":
			for r in sunk:
				out.append(_arr_rect(r))
		"rise":
			var u3 := clampf(t / float(carrier.get("rise_s", 1.4)),
				0.0, 1.0)
			for i in range(sunk.size()):
				var a2 := _arr_rect(sunk[i])
				var b2 := _arr_rect(risen[i])
				out.append(Rect2(a2.position.lerp(b2.position, u3),
					a2.size.lerp(b2.size, u3)))
	return out


func _step_pyramid(delta: float) -> void:
	var cx := _hero_cx()
	var phase := str(_st["phase"])
	_st["t"] = float(_st["t"]) + delta
	var t := float(_st["t"])
	match phase:
		"pre":
			if carrier.has("trigger_cx_le"):
				if cx <= float(carrier["trigger_cx_le"]):
					_st["phase"] = "growth"
					_st["t"] = 0.0
			elif carrier.has("trigger_cx_ge"):
				if cx >= float(carrier["trigger_cx_ge"]):
					_st["phase"] = "growth"
					_st["t"] = 0.0
		"growth":
			if t >= float(carrier.get("growth_s", 2.5)):
				_st["phase"] = "risen"
				_st["t"] = 0.0
		"risen":
			var base := _arr_rect((carrier.get("tiers_risen",
				[[374, 242, 526, 44]]))[0])
			var under := cx >= base.position.x and cx <= base.end.x
			if t >= float(carrier.get("risen_dwell_cap_s", 7.0)) \
					or (t >= float(carrier.get(
						"risen_dwell_min_s", 1.0)) and under):
				_st["phase"] = "creep"
				_st["t"] = 0.0
		"creep":
			if t >= float(carrier.get("creep_s", 0.8)):
				_st["phase"] = "sink"
				_st["t"] = 0.0
		"sink":
			if t >= float(carrier.get("sink_s", 0.6)):
				_st["phase"] = "sunk"
				_st["t"] = 0.0
		"sunk":
			if t >= float(carrier.get("sunk_dwell_s", 5.0)):
				_st["phase"] = "rise"
				_st["t"] = 0.0
		"rise":
			if t >= float(carrier.get("rise_s", 1.4)):
				_st["phase"] = "risen"
				_st["t"] = 0.0
	phase = str(_st["phase"])
	if phase == "pre":
		var spike := _arr_rect(carrier.get("spike_rect",
			[632, 370, 12, 18]))
		_lethal_rects.append(spike)
		_items.append({"kind": "teeth", "rect": spike, "pitch": 12.0})
		for n in _nodes:
			_set_node(n, Rect2(), false)
		return
	var tiers := _tier_rects()
	if phase in ["sunk", "rise"] and tiers.size() > 0:
		# Step-edge boarding assist (named physics exception,
		# DATA-14 as amended fix-round3): corner teeth at every
		# step edge make the 48px steps (and 62px first sunk
		# step) lethal on the jump arc; assist lifts a RISING
		# hero (vy<0 only, fix-round3) in the pinned band near
		# a step edge and clamps cx to the minimum tooth-clear
		# landing (32). Falling heroes are never assisted:
		# slow fall onto a corner tooth and fall beside an
		# edge kill / drop unassisted (spec G7 probed). Tooth
		# contact itself is NOT rescued in any phase.
		# Parameters data-pinned in carrier.boarding_assist.
		var ba: Dictionary = carrier.get("boarding_assist", {})
		var pf := _hero_feet()
		var hrect := Rect2(cx - 7.5, pf - 39.0, 15.0, 39.0)
		var ctw0 := float((carrier.get("corner_tooth",
			{"w": 12, "h": 8}) as Dictionary).get("w", 12.0))
		var cth0 := float((carrier.get("corner_tooth",
			{"w": 12, "h": 8}) as Dictionary).get("h", 8.0))
		for r0 in tiers:
			var rr: Rect2 = r0
			var tooth_l := Rect2(rr.position.x, rr.position.y - cth0,
				ctw0, cth0)
			var tooth_r := Rect2(rr.end.x - ctw0,
				rr.position.y - cth0, ctw0, cth0)
			var band_lo := rr.position.y - float(ba.get("band_above_px", 10.0))
			var band_hi := rr.position.y + float(ba.get("band_below_px", 14.0))
			var cx_tol := float(ba.get("cx_tolerance_px", 8.0))
			# Edge trigger only (fix-round2) + rising only
			# (fix-round3): boarding arcs approach from
			# outside/near an edge while rising; a departing
			# jump from the clamped centre (top tier star
			# jump, cx638) is BETWEEN the edge windows
			# (cx<=628 or cx>=640) and is NOT re-landed.
			# Frozen-physics arc from tier5 cannot thread
			# the 5px tooth-clear centre window cx635.5-
			# 640.5 (12.9px horizontal available while
			# feet<76 vs 27px forbidden width), so rising
			# edge assist is minimum-necessary. Falling
			# (vy>=0) is never assisted; tooth intersection
			# still excludes + kills in all phases.
			if not player.is_on_floor() \
					and (not bool(ba.get("rising_only", true))
						or player.velocity.y < 0.0) \
					and (cx <= rr.position.x + float(ba.get("edge_left_px", 12.0)) \
						or cx >= rr.end.x - float(ba.get("edge_right_px", 20.0))) \
					and cx >= rr.position.x - cx_tol \
					and cx <= rr.end.x + cx_tol \
					and pf >= band_lo and pf <= band_hi \
					and not hrect.intersects(tooth_l) \
					and not hrect.intersects(tooth_r):
				var clamp_px := float(ba.get("horizontal_clamp_px", 32.0))
				var lo := rr.position.x + clamp_px
				var hi := rr.end.x - clamp_px
				player.global_position.x = rr.get_center().x if lo > hi \
					else clampf(cx, lo, hi)
				player.global_position.y = rr.position.y - player.ph * 0.5
				# Landing: zero velocity (fix-round2).
				# Preserving vy relaunches hero from centre
				# into far corner tooth (death cx634 feet79);
				# preserving vx walks him grounded into it
				# before driver can jump (death cx634 feet84).
				# Landed hero departs safely from rest.
				# Data-pinned landing_zero_velocity.
				if bool(ba.get("landing_zero_velocity", true)):
					player.velocity = Vector2.ZERO
				break
	var ct: Dictionary = carrier.get("corner_tooth", {"w": 12, "h": 8})
	var ctw := float(ct.get("w", 12.0))
	var cth := float(ct.get("h", 8.0))
	for i in range(tiers.size()):
		var r: Rect2 = tiers[i]
		_set_node(_nodes[i], r, true)
		_items.append({"kind": "rect", "rect": r})
		# Corner teeth at both step edges (lethal).
		for ex in [r.position.x, r.end.x - ctw]:
			var tooth := Rect2(ex, r.position.y - cth, ctw, cth)
			_lethal_rects.append(tooth)
			# Flush step-edge tooth (fix-round1 L-2): vertical
			# outer edge, apex at inner top -- reads as the
			# official step corner, not a horn. Lethal rect
			# unchanged.
			_items.append({"kind": "corner_tooth", "rect": tooth,
				"left": ex == r.position.x})
	# Bottom edge / teeth (lethal while risen/creep/sink/growth).
	if phase in ["growth", "risen", "creep", "sink", "rise"] \
			and tiers.size() > 0:
		var base2: Rect2 = tiers[0]
		var depth := 0.0
		if phase == "creep":
			depth = float(carrier.get("bottom_teeth_depth", 16.0)) \
				* clampf(float(_st["t"])
					/ float(carrier.get("creep_s", 0.8)), 0.0, 1.0)
		elif phase == "sink":
			depth = float(carrier.get("bottom_teeth_depth", 16.0))
		var bottom := base2.end.y
		_lethal_rects.append(Rect2(base2.position.x, bottom - 2.0,
			base2.size.x, 2.0 + depth))
		if depth > 0.5:
			_items.append({"kind": "teeth_down",
				"rect": Rect2(base2.position.x, bottom,
					base2.size.x, depth),
				"pitch": float(carrier.get(
					"bottom_teeth_pitch", 16.0))})


# ---- L143 chasing_spike ---------------------------------------------

func _step_chase(delta: float) -> void:
	var cx := _hero_cx()
	var vx := player.velocity.x
	var vx_sign := signf(vx) if absf(vx) > 1.0 else 0.0
	var trail: Dictionary = carrier.get("trail", {})
	var arm_cx := float(trail.get("arm_cx", 440.0))
	var act_cx := float(carrier.get("chase_activate_cx", 440.0))
	var turn_cx := float(carrier.get("chase_turn_back_cx", 360.0))
	# Reached-arm tracking (before first turn-back).
	var reached := (dir > 0.0 and cx >= arm_cx) \
		or (dir < 0.0 and cx <= arm_cx)
	if reached and not bool(_st["first_turn"]):
		_st["reached_arm"] = true
		_st["armed"] = true
	# First turn-back: reversal from route dir to -dir after the
	# hero has reached turn_cx.
	var turn_event := false
	if not bool(_st["first_turn"]) and _prev_vx_sign == dir \
			and vx_sign == -dir:
		var past := (dir > 0.0 and _prev_cx >= turn_cx) \
			or (dir < 0.0 and _prev_cx <= turn_cx)
		# Hero must have reached turn_cx at some point: prev_cx is
		# the turn point (max reach on this approach).
		if past:
			turn_event = true
			_st["first_turn"] = true
			if not bool(_st["reached_arm"]):
				_st["disarmed"] = true
				_st["armed"] = false
	# Chase activation: cx440 running route-ward OR turn-back.
	if not bool(_st["active"]):
		var run_act := (dir > 0.0 and cx >= act_cx and vx_sign > 0.0) \
			or (dir < 0.0 and cx <= act_cx and vx_sign < 0.0)
		if run_act or turn_event:
			_st["active"] = true
			_st["motion"] = signf(cx - float(_st["spike_cx"]))
			if float(_st["motion"]) == 0.0:
				_st["motion"] = dir
	# Trail station-line crossings (armed only).
	if bool(_st["armed"]) and not bool(_st["disarmed"]):
		var grid_x0 := float(trail.get("grid_x0", 86.0))
		var grid := float(trail.get("grid", 48.0))
		var rate := float(trail.get("rate_s", 0.8))
		for k in range(25):
			var line := grid_x0 + dir * grid * float(k)
			var crossed := (_prev_cx < line and cx >= line) \
				or (_prev_cx > line and cx <= line)
			if not crossed:
				continue
			if (_st["filled"] as Dictionary).has(k):
				continue
			var pending_k := false
			for pf in _st["pending"]:
				if int(pf["k"]) == k:
					pending_k = true
			if pending_k:
				continue
			if attempt_t - float(_st["last_accept"]) < rate:
				continue  # cooldown: dropped, not queued
			_st["last_accept"] = attempt_t
			(_st["pending"] as Array).append({"k": k,
				"at": attempt_t + float(trail.get("delay_s", 0.2))})
	# Pending fills.
	var still: Array = []
	for pf in _st["pending"]:
		if attempt_t >= float(pf["at"]):
			(_st["filled"] as Dictionary)[int(pf["k"])] = true
		else:
			still.append(pf)
	_st["pending"] = still
	# Trail blocks (solid, non-lethal).
	var exc: Dictionary = trail.get("width_exceptions", {})
	for k in range(25):
		if (_st["filled"] as Dictionary).has(k):
			var w := float(exc.get(str(k),
				trail.get("width_default", 96.0)))
			var line2 := float(trail.get("grid_x0", 86.0)) \
				+ dir * float(trail.get("grid", 48.0)) * float(k)
			var bx := line2 if dir > 0.0 else line2 - w
			var br := Rect2(bx, float(trail.get("y", 386.0)), w,
				float(trail.get("h", 46.0)))
			_set_node(_nodes[k], br, true)
			_items.append({"kind": "rect", "rect": br})
		else:
			_set_node(_nodes[k], Rect2(), false)
	# Spike pursuit with reversal delay (existing motion only).
	if bool(_st["active"]):
		var spike_cx := float(_st["spike_cx"])
		var desired := signf(cx - spike_cx)
		var motion := float(_st["motion"])
		if desired != 0.0 and motion != 0.0 and desired != motion:
			if float(_st["rev_t"]) < 0.0:
				_st["rev_t"] = float(carrier.get(
					"reversal_delay_s", 1.0))
		if float(_st["rev_t"]) >= 0.0:
			_st["rev_t"] = float(_st["rev_t"]) - delta
			if float(_st["rev_t"]) <= 0.0:
				_st["rev_t"] = -1.0
				if desired != 0.0:
					motion = desired
					_st["motion"] = motion
		var speed := float(carrier.get("speed_door_side", 372.0)) \
			if motion == dir else float(carrier.get("speed_away", 152.0))
		spike_cx += motion * speed * delta
		spike_cx = clampf(spike_cx, 18.0, 1262.0)
		_st["spike_cx"] = spike_cx
	var sr := _arr_rect(carrier.get("spike_rect", [632, 468, 12, 14]))
	var spike_rect := Rect2(float(_st["spike_cx"]) - sr.size.x * 0.5,
		sr.position.y, sr.size.x, sr.size.y)
	_lethal_rects.append(spike_rect)
	_items.append({"kind": "teeth", "rect": spike_rect, "pitch": 12.0})


# ---- L144 corridor_saw ----------------------------------------------

func _corridor_floors() -> Array:
	return [144.0, 242.0, 338.0, 434.0, 578.0]


func _hero_corridor() -> int:
	# Corridor index by hero centre band (cy +- 52), -1 if between.
	var cy := player.global_position.y
	var corridors: Array = carrier.get("corridors", [])
	for i in range(corridors.size()):
		if absf(cy - float(corridors[i].get("cy", 0.0))) <= 52.0:
			return i
	return -1


func _step_saw(delta: float) -> void:
	var cx := _hero_cx()
	var feet := _hero_feet()
	var corridors: Array = carrier.get("corridors", [])
	var corr := int(_st["corr"])
	var state := str(_st["saw_state"])
	var head_start := float(carrier.get("entry_head_start", 560.0))
	if corr < corridors.size():
		var cdef: Dictionary = corridors[corr]
		var entry := str(cdef.get("entry", "left"))
		var entry_x := 36.0 if entry == "left" else 1240.0
		var sweep_dir := 1.0 if entry == "left" else -1.0
		match state:
			"waiting":
				var dist := cx - entry_x if entry == "left" \
					else entry_x - cx
				if _hero_corridor() == corr and dist >= head_start:
					_st["saw_state"] = "sweeping"
					_st["saw_cx"] = 48.0 if entry == "left" \
						else 1232.0
					_st["saw_cy"] = float(cdef.get("cy", 118.0))
			"sweeping":
				# Bottom corridor sweeps at bottom_sweep_speed
				# (300 measured: official bottom saw moves
				# 150 px/s in 640-wide video, both attempts;
				# 600 there is infeasible -- DATA-8 deviation).
				var spd := float(carrier.get(
					"bottom_sweep_speed", 300.0)) if corr == 4 \
					else float(carrier.get("sweep_speed", 600.0))
				_st["saw_cx"] = float(_st["saw_cx"]) + sweep_dir \
					* spd * delta
				_st["saw_cy"] = float(cdef.get("cy", 118.0))
				var gap: Variant = cdef.get("gap_cx", null)
				if gap != null:
					var gx := float(gap)
					if (sweep_dir > 0.0
							and float(_st["saw_cx"]) >= gx) \
							or (sweep_dir < 0.0
							and float(_st["saw_cx"]) <= gx):
						_st["saw_cx"] = gx
						_st["saw_state"] = "dropping"
						_st["drop_t"] = 0.0
				else:
					# Bottom corridor: sweep to the far wall.
					if float(_st["saw_cx"]) <= 48.0 \
							or float(_st["saw_cx"]) >= 1232.0:
						_st["saw_state"] = "done"
			"dropping":
				_st["drop_t"] = float(_st["drop_t"]) + delta
				var next_cy := float(corridors[corr + 1].get(
					"cy", 552.0)) if corr + 1 < corridors.size() \
					else float(cdef.get("cy", 118.0))
				var u := clampf(float(_st["drop_t"])
					/ float(carrier.get("gap_drop_s", 0.5)), 0.0, 1.0)
				_st["saw_cy"] = lerpf(float(cdef.get("cy", 118.0)),
					next_cy, u)
				if u >= 1.0:
					_st["corr"] = corr + 1
					_st["saw_state"] = "waiting"
	state = str(_st["saw_state"])
	if state in ["sweeping", "dropping"]:
		var sc := Vector2(float(_st["saw_cx"]), float(_st["saw_cy"]))
		_items.append({"kind": "saw", "cx": sc.x, "cy": sc.y,
			"r": float(carrier.get("r_visual", 48.0))})
		# Lethal r40, same corridor band only (never through bar).
		var hero_cy := player.global_position.y
		if absf(hero_cy - sc.y) <= 52.0:
			_lethal_circles.append(Vector3(sc.x, sc.y,
				float(carrier.get("r_lethal", 40.0))))
	# Bar-4 falling segment.
	var seg := _segment_node()
	if seg != null:
		if float(_st["seg_t"]) < 0.0:
			# Trigger cx arrives in data (1150 normal / 130 NM);
			# hero must be in corridor 4 (feet ~434).
			var trig := 1150.0
			# Read from level data platform fields.
			for p in level.get("platforms", []):
				if typeof(p) == TYPE_DICTIONARY \
						and p.has("sharp_trigger_cx"):
					trig = float(p["sharp_trigger_cx"])
			var in_corr4 := absf(feet - 434.0) <= 56.0
			if in_corr4 and ((not is_nm and cx >= trig)
					or (is_nm and cx <= trig)):
				_st["seg_t"] = 0.0
				_st["seg_y"] = seg.rect.position.y
				_st["seg_vy"] = 0.0
				seg.set_collision_disabled(true)
		else:
			_st["seg_t"] = float(_st["seg_t"]) + delta
			_st["seg_vy"] = float(_st["seg_vy"]) + 3110.0 * delta
			_st["seg_y"] = float(_st["seg_y"]) \
				+ float(_st["seg_vy"]) * delta
			if float(_st["seg_y"]) < 720.0:
				seg.visible = true
				seg.set_live_rect(Rect2(seg.rect.position.x,
					float(_st["seg_y"]), seg.rect.size.x,
					seg.rect.size.y))
			else:
				seg.visible = false
			# Transient non-solid re-drop visual ~0.9 s after fall.
			var redrop := float(carrier.get("segment_redrop_s", 0.9))
			var rt := float(_st["seg_t"]) - redrop
			if rt >= 0.0 and rt < 0.25:
				var piece_y := seg.rect.position.y - 46.0 \
					+ 0.5 * 3110.0 * rt * rt
				_items.append({"kind": "rect",
					"rect": Rect2(seg.rect.position.x, piece_y,
						seg.rect.size.x, seg.rect.size.y)})
	# Bottom trail stations.
	var stations: Array = carrier.get("bottom_stations", [])
	var ahead := float(carrier.get("bottom_fill_ahead_px", 170.0))
	var vx := player.velocity.x
	for i in range(stations.size()):
		var sr := _arr_rect(stations[i].get("rect", [0, 0, 48, 48]))
		if not bool(_st["stations_filled"][i]) and feet >= 500.0:
			var fill := false
			if not is_nm:
				fill = vx < -1.0 and cx <= sr.position.x + ahead
			else:
				fill = vx > 1.0 and cx >= sr.position.x + ahead
			if fill:
				_st["stations_filled"][i] = true
		if bool(_st["stations_filled"][i]):
			_set_node(_nodes[i], sr, true)
			_items.append({"kind": "rect", "rect": sr})
		else:
			_set_node(_nodes[i], Rect2(), false)


# ---- L145 homing_column ---------------------------------------------

func _step_column(delta: float) -> void:
	var cx := _hero_cx()
	var feet := _hero_feet()
	# Column homing (continues toward last side in transit).
	if not _teleporting:
		var d := signf(cx - float(_st["col_cx"]))
		if d != 0.0:
			_st["col_dir"] = d
	var clamp_arr: Array = carrier.get("clamp", [52.0, 1228.0])
	_st["col_cx"] = clampf(float(_st["col_cx"])
		+ float(_st["col_dir"])
		* float(carrier.get("speed", 120.0)) * delta,
		float(clamp_arr[0]), float(clamp_arr[1]))
	var col_cx := float(_st["col_cx"])
	var w_lethal := float(carrier.get("w_lethal", 44.0))
	_lethal_rects.append(Rect2(col_cx - w_lethal * 0.5, 0.0,
		w_lethal, 720.0))
	_items.append({"kind": "column", "cx": col_cx,
		"w": float(carrier.get("w_visual", 52.0)),
		"pitch": float(carrier.get("teeth_pitch", 16.0))})
	# Dashed latch + height-gated persistence. Evaluated
	# every frame with latch feet = entry-pad feet during
	# transit (fix-round2): the latch flag itself is the
	# mechanism holding the destination group purple while
	# entry feet are below its band; a no-latch mutant
	# reverts it mid-transit and fails the probe. Release
	# when latch feet first reach <= top+12 (exit feet).
	var latch_feet := _entry_feet if _teleporting else feet
	for sg in _st.get("segs", []):
		if str(sg["group"]) == "bottom":
			sg["purple"] = true
			continue
		var band := float(sg["top"]) + 12.0
		if bool(sg["purple"]):
			if bool(sg["latched"]):
				if latch_feet <= band:
					sg["latched"] = false
			else:
				sg["purple"] = latch_feet <= band
	_apply_dashed()
	# UR pad slide: hero exits TR segment outward.
	var ur := _ur_pad_node()
	if ur != null and not bool(_st["ur_slid"]) and not _teleporting:
		# TR segment = top group segment on the UR side.
		var tr_rect := Rect2()
		for sg in _st.get("segs", []):
			if str(sg["group"]) == "top":
				var n := sg["node"] as TTPlatform
				if n != null and ((not is_nm
						and n.rect.position.x > 640.0)
						or (is_nm and n.rect.position.x < 640.0)):
					tr_rect = n.rect
		if tr_rect.size.x > 0.0:
			var on_tr := player.is_on_floor() \
				and absf(feet - tr_rect.position.y) <= 4.0 \
				and cx >= tr_rect.position.x - 8.0 \
				and cx <= tr_rect.end.x + 8.0
			if on_tr:
				_st["was_on_tr"] = true
			elif bool(_st["was_on_tr"]) and not player.is_on_floor():
				var outward := (not is_nm and cx > tr_rect.end.x
					and player.velocity.x > 1.0) or (is_nm
					and cx < tr_rect.position.x
					and player.velocity.x < -1.0)
				if outward:
					_st["ur_slid"] = true
					var target := 974.0
					for p in level.get("platforms", []):
						if typeof(p) == TYPE_DICTIONARY \
								and p.has("sharp_slide_to_x"):
							target = float(p["sharp_slide_to_x"])
					_st["ur_target"] = target
	if ur != null and bool(_st["ur_slid"]):
		var target2 := float(_st.get("ur_target", ur.position.x))
		if absf(ur.position.x - target2) > 0.5:
			ur.position.x = move_toward(ur.position.x, target2,
				320.0 * delta)
			ur.queue_redraw()


# ---- visuals / publish / draw ----------------------------------------

func _update_visuals() -> void:
	queue_redraw()


func _publish() -> void:
	pub = {"attempt_t": attempt_t, "mode": mode, "lid": lid,
		"is_nm": is_nm, "lethal_rects": _lethal_rects.duplicate(),
		"lethal_circles": _lethal_circles.duplicate()}
	match mode:
		"cluster_slide":
			pub["detach1"] = bool(_st.get("detach1", false))
			pub["detach2"] = bool(_st.get("detach2", false))
			pub["tooth1_x"] = float(_st.get("tooth1_x", 0.0))
			pub["tooth2_x"] = float(_st.get("tooth2_x", 0.0))
			pub["pillar_t"] = float(_st.get("pillar_t", -1.0))
			var passes: Array = []
			for ps in _st.get("passes", []):
				passes.append({"x": float(ps["x"]),
					"active": bool(ps["active"]),
					"done": bool(ps["done"])})
			pub["passes"] = passes
		"pyramid":
			pub["phase"] = str(_st.get("phase", "pre"))
			pub["phase_t"] = float(_st.get("t", 0.0))
			pub["tiers"] = _tier_rects()
		"chasing_spike":
			pub["spike_cx"] = float(_st.get("spike_cx", 0.0))
			pub["chase_active"] = bool(_st.get("active", false))
			pub["trail_armed"] = bool(_st.get("armed", false))
			pub["trail_disarmed"] = bool(_st.get("disarmed", false))
			var filled: Array = []
			for k in (_st.get("filled", {}) as Dictionary).keys():
				filled.append(int(k))
			filled.sort()
			pub["trail_filled"] = filled
		"corridor_saw":
			pub["corr"] = int(_st.get("corr", 0))
			pub["saw_state"] = str(_st.get("saw_state", "waiting"))
			pub["saw_cx"] = float(_st.get("saw_cx", 0.0))
			pub["saw_cy"] = float(_st.get("saw_cy", 0.0))
			pub["seg_t"] = float(_st.get("seg_t", -1.0))
			pub["stations_filled"] = (_st.get(
				"stations_filled", []) as Array).duplicate()
		"homing_column":
			pub["col_cx"] = float(_st.get("col_cx", 0.0))
			pub["ur_slid"] = bool(_st.get("ur_slid", false))
			var ur := _ur_pad_node()
			pub["ur_cx"] = ur.position.x if ur != null else 0.0
			var segs: Array = []
			var colours := ""
			for sg in _st.get("segs", []):
				var n := sg["node"] as TTPlatform
				segs.append({"group": str(sg["group"]),
					"rect": n.rect if n != null else Rect2(),
					"purple": bool(sg["purple"]),
					"latched": bool(sg["latched"])})
				colours += "P" if bool(sg["purple"]) else "B"
			pub["dashed"] = segs
			pub["dashed_colours"] = colours


func _draw() -> void:
	for it in _items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		match str(d.get("kind", "")):
			"rect":
				draw_rect(d["rect"], plat_col)
			"teeth":
				var col := Color(1, 0, 1) if marker_pass \
					and bool(d.get("pass", false)) else plat_col
				_draw_teeth(d["rect"], float(d.get("pitch", 14.0)),
					true, col)
			"teeth_down":
				_draw_teeth(d["rect"], float(d.get("pitch", 16.0)),
					false, plat_col)
			"corner_tooth":
				var cr: Rect2 = d["rect"]
				if bool(d.get("left", true)):
					draw_colored_polygon(PackedVector2Array([
						Vector2(cr.position.x, cr.end.y),
						Vector2(cr.end.x, cr.end.y),
						Vector2(cr.position.x, cr.position.y)]),
						plat_col)
				else:
					draw_colored_polygon(PackedVector2Array([
						Vector2(cr.position.x, cr.end.y),
						Vector2(cr.end.x, cr.end.y),
						Vector2(cr.end.x, cr.position.y)]),
						plat_col)
			"saw":
				_draw_saw(float(d.get("cx", 0.0)),
					float(d.get("cy", 0.0)),
					float(d.get("r", 48.0)))
			"column":
				_draw_column(float(d.get("cx", 0.0)),
					float(d.get("w", 52.0)),
					float(d.get("pitch", 12.0)))


func _draw_teeth(rect: Rect2, pitch: float, up: bool,
		col: Color) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0 or pitch <= 0.0:
		return
	var x := rect.position.x
	while x < rect.end.x - 0.5:
		var w := minf(pitch, rect.end.x - x)
		var pts: PackedVector2Array
		if up:
			pts = PackedVector2Array([
				Vector2(x, rect.end.y), Vector2(x + w, rect.end.y),
				Vector2(x + w * 0.5, rect.position.y)])
		else:
			pts = PackedVector2Array([
				Vector2(x, rect.position.y),
				Vector2(x + w, rect.position.y),
				Vector2(x + w * 0.5, rect.end.y)])
		draw_colored_polygon(pts, col)
		x += pitch


func _draw_saw(cx: float, cy: float, r: float) -> void:
	# Smooth disc + centre hole (fix-round1 L-2: official is a
	# smooth disc, hole ~14 diameter measured; was toothed blob).
	draw_circle(Vector2(cx, cy), r, plat_col)
	draw_circle(Vector2(cx, cy), 7.0, bg_col)


func _draw_column(cx: float, w: float, pitch: float) -> void:
	# Official silhouette: core w28, teeth to visual w52.
	var core_w := w - 24.0
	draw_rect(Rect2(cx - core_w * 0.5, 0.0, core_w, 720.0), plat_col)
	var y := 0.0
	while y < 720.0:
		var h := minf(pitch, 720.0 - y)
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - core_w * 0.5, y),
			Vector2(cx - core_w * 0.5, y + h),
			Vector2(cx - w * 0.5, y + h * 0.5)]), plat_col)
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx + core_w * 0.5, y),
			Vector2(cx + core_w * 0.5, y + h),
			Vector2(cx + w * 0.5, y + h * 0.5)]), plat_col)
		y += pitch
