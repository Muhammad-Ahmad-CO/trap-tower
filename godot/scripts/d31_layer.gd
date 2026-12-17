class_name TTD31Layer
extends Node2D

# Door 31 D31 (15 Dec 2026, DESIGN-SPEC rev. 3.1): Secret
# Startup carrier state machines + draw. Runtime owns frame
# loop/death/door-win; this layer owns the five
# startup_carrier laws (rolling saw chase cy530 r100 lethal92,
# approach-fired falling chunk, pre-raised popup block with
# grounded-feet530 trigger + delay/pop/latch teeth, carrier
# dots, carrier spring pads both contact laws, delayed rising
# mound, falling slot + door retreat slide, L155 door frame
# border). Data arrives mirrored/scaled in nightmare
# (nightmare.gd D31 block); direction flips with is_nm.
# The layer sits BEFORE the platform nodes in tree order at
# z 0 (runtime moves it), so the saw disc draws behind the
# floor mass (semicircle above floor, lower half visible only
# in gaps) and the door panel (z 1) draws over the frame
# border. Original art only.

var level: Dictionary = {}
var lid := ""
var mode := ""
var carrier: Dictionary = {}
var player: TTPlayer = null
var platforms: Array = []
var door: TTDoor = null
var runtime: Node = null
var plat_col := Color("#D14E2A")
var bg_col := Color("#C6CB7B")
var is_nm := false
var attempt_t := 0.0
var pub: Dictionary = {}

var _dir := 1.0
var _saw_cx := -450.0
var _saw_cy := 530.0
var _saw_vy := 0.0
var _saw_rolling := false
var _saw_falling := false
var _saw_gone := false
var _saw_rot := 0.0
var _chunk_fired := false
var _chunk_dy := 0.0
var _popup_state := 0  # 0 armed, 1 delay, 2 popped, 3 done
var _popup_t := 0.0
var _dots: Array = []
var _mound_state := 0  # 0 armed, 1 delay, 2 rising, 3 up
var _mound_t := 0.0
var _mound_frac := 0.0
var _slot_fired := false
var _slot_t := 0.0
var _slot_dx := 0.0
var _slot_dy := 0.0
var _door_home_cx := 0.0
var _prev_feet := 530.0
var _launches := 0
var _block_node: TTPlatform = null
var _chunk_node: TTPlatform = null
var _slot_node: TTPlatform = null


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
	_dir = -1.0 if is_nm else 1.0
	z_index = 0
	for h in level.get("hazards", []):
		if typeof(h) == TYPE_DICTIONARY \
				and str(h.get("type", "")) == "startup_carrier":
			carrier = h
			mode = str(h.get("mode", ""))
	_door_home_cx = float((level.get("door", {}) as Dictionary).get("x", 0))
	if carrier.has("popup_rect"):
		_block_node = _mk_node(_arr_rect(carrier["popup_rect"]))
	if carrier.has("chunk_rect"):
		_chunk_node = _mk_node(_arr_rect(carrier["chunk_rect"]))
	if carrier.has("slot_rect"):
		_slot_node = _mk_node(_arr_rect(carrier["slot_rect"]))
	reset()


func _mk_node(r: Rect2) -> TTPlatform:
	var node := TTPlatform.new()
	node.setup({"x": r.position.x, "y": r.position.y,
		"w": r.size.x, "h": r.size.y, "kind": "solid"},
		plat_col, 3110.0)
	node.player = player
	add_child(node)
	return node


func _arr_rect(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func _cx() -> float:
	return player.global_position.x if player != null else 0.0


func _feet() -> float:
	return player.feet_pos().y if player != null else 0.0


func _past(trigger_cx: float) -> bool:
	# Hero has reached/passed a trigger point in travel dir.
	return _cx() >= trigger_cx if _dir > 0.0 else _cx() <= trigger_cx


func reset() -> void:
	attempt_t = 0.0
	_saw_cx = float(carrier.get("saw_start_cx", -450))
	_saw_cy = float(carrier.get("saw_cy", 530))
	_saw_vy = 0.0
	_saw_rolling = str(carrier.get("saw_trigger", "")) == "ac0"
	_saw_falling = false
	_saw_gone = false
	_saw_rot = 0.0
	_chunk_fired = false
	_chunk_dy = 0.0
	_popup_state = 0
	_popup_t = 0.0
	_dots = []
	for i in range((carrier.get("dots", []) as Array).size()):
		_dots.append(false)
	_mound_state = 0
	_mound_t = 0.0
	_mound_frac = 0.0
	_slot_fired = false
	_slot_t = 0.0
	_slot_dx = 0.0
	_slot_dy = 0.0
	_launches = 0
	_prev_feet = _feet()
	if _block_node != null:
		_block_node.set_collision_disabled(false)
		_block_node.set_live_rect(_arr_rect(carrier["popup_rect"]))
		_block_node.visible = true
	if _chunk_node != null:
		_chunk_node.set_collision_disabled(false)
		_chunk_node.set_live_rect(_arr_rect(carrier["chunk_rect"]))
		_chunk_node.visible = true
	if _slot_node != null:
		_slot_node.set_collision_disabled(false)
		_slot_node.set_live_rect(_arr_rect(carrier["slot_rect"]))
		_slot_node.visible = true
	if door != null:
		door.set_live_centre(Vector2(_door_home_cx, 530.0))
	_publish()
	queue_redraw()


# Returns true if the hero dies this frame (carrier contact).
func step(delta: float) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	attempt_t += delta
	var cx := _cx()
	var feet := _feet()
	_step_saw(delta, cx)
	_step_chunk(delta, cx)
	_step_popup(delta, cx, feet)
	_step_dots()
	_step_springs(delta, feet)
	_step_mound(delta, cx)
	_step_slot(delta, cx)
	_prev_feet = feet
	_publish()
	queue_redraw()
	return _lethal()


func _step_saw(delta: float, cx: float) -> void:
	if _saw_gone:
		return
	if not _saw_rolling:
		if carrier.has("saw_trigger_cx") \
				and _past(float(carrier["saw_trigger_cx"])):
			_saw_rolling = true
		else:
			return
	var speed := float(carrier.get("saw_speed", 120))
	_saw_cx += _dir * speed * delta
	_saw_rot += _dir * speed / float(carrier.get("saw_r", 100)) * delta
	if not _saw_falling and _gap_width_at(_saw_cx) \
			>= float(carrier.get("saw_fall_min_gap", 120)):
		_saw_falling = true
	if _saw_falling:
		_saw_vy += 3110.0 * delta
		_saw_cy += _saw_vy * delta
		if _saw_cy > 760.0:
			_saw_gone = true


func _support_intervals() -> Array:
	# Floor-top (y530) support intervals, chunk/slot carved.
	var out: Array = []
	for p in level.get("platforms", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		if str(p.get("kind", "")) != "solid":
			continue
		if absf(float(p.get("y", 0)) - 530.0) > 0.5:
			continue
		var a := float(p["x"])
		var b := a + float(p["w"])
		var cuts: Array = []
		if _chunk_fired and carrier.has("chunk_rect"):
			var r := _arr_rect(carrier["chunk_rect"])
			cuts.append([r.position.x, r.end.x])
		if _slot_fired and carrier.has("slot_rect"):
			var r2 := _arr_rect(carrier["slot_rect"])
			if _slot_dx >= 0.0:
				cuts.append([r2.position.x, r2.position.x + _slot_dx])
			else:
				cuts.append([r2.end.x + _slot_dx, r2.end.x])
		var segs: Array = [[a, b]]
		for c in cuts:
			var next: Array = []
			for s in segs:
				if c[1] <= s[0] or c[0] >= s[1]:
					next.append(s)
				else:
					if c[0] > s[0]:
						next.append([s[0], c[0]])
					if c[1] < s[1]:
						next.append([c[1], s[1]])
			segs = next
		for s in segs:
			out.append(s)
	return out


func _gap_width_at(x: float) -> float:
	var left_end := 0.0
	var right_start := 1280.0
	for s in _support_intervals():
		if x >= s[0] and x < s[1]:
			return 0.0
		if s[1] <= x:
			left_end = maxf(left_end, s[1])
		if s[0] > x:
			right_start = minf(right_start, s[0])
	return right_start - left_end


func _step_chunk(delta: float, cx: float) -> void:
	if not carrier.has("chunk_rect"):
		return
	if not _chunk_fired:
		if _past(float(carrier.get("chunk_trigger_cx", 446))):
			_chunk_fired = true
			# Support carved at fire; no ride-down law.
			if _chunk_node != null:
				_chunk_node.set_collision_disabled(true)
		else:
			return
	_chunk_dy = minf(_chunk_dy
		+ float(carrier.get("chunk_sink", 600)) * delta, 240.0)
	if _chunk_node != null:
		var r := _arr_rect(carrier["chunk_rect"])
		r.position.y += _chunk_dy
		_chunk_node.set_live_rect(r)
		_chunk_node.visible = _chunk_dy < 200.0


func _step_popup(delta: float, cx: float, feet: float) -> void:
	if not carrier.has("popup_rect"):
		return
	match _popup_state:
		0:
			var zone: Array = carrier.get("popup_trigger_zone", [0, 0])
			var lo := minf(float(zone[0]), float(zone[1]))
			var hi := maxf(float(zone[0]), float(zone[1]))
			# Grounded, feet at popup_trigger_feet_y, approach
			# side only: normal cx in [lo,hi), mirror (lo,hi].
			var in_zone := cx >= lo and cx < hi if _dir > 0.0 \
				else cx > lo and cx <= hi
			if in_zone and player.is_on_floor() and absf(feet
					- float(carrier.get("popup_trigger_feet_y", 530))) <= 2.0:
				_popup_state = 1
				_popup_t = 0.0
		1:
			_popup_t += delta
			if _popup_t >= float(carrier.get("popup_delay_s", 0.33)):
				_popup_state = 2
				_popup_t = 0.0
		2:
			_popup_t += delta
			if _popup_t >= float(carrier.get("popup_pop_s", 0.87)):
				_popup_state = 3
				_popup_t = 0.0


func _step_dots() -> void:
	if not carrier.has("dots"):
		return
	var prect := player.player_rect()
	var cy := float(carrier.get("dot_cy", 502))
	var r := float(carrier.get("dot_r", 8))
	var dots: Array = carrier["dots"]
	for i in range(dots.size()):
		if _dots[i]:
			continue
		var c := Vector2(float(dots[i]), cy)
		var closest := Vector2(
			clampf(c.x, prect.position.x, prect.end.x),
			clampf(c.y, prect.position.y, prect.end.y))
		if closest.distance_to(c) <= r:
			_dots[i] = true


func _step_springs(delta: float, feet: float) -> void:
	if not carrier.has("spring_pads"):
		return
	var prect := player.player_rect()
	for pad in carrier["spring_pads"]:
		var bar := _arr_rect(pad["bar"])
		var x_overlap := prect.position.x < bar.end.x \
			and prect.end.x > bar.position.x
		if not x_overlap:
			continue
		# Contact law (spec 3.4): falling feet cross bar top
		# (520), OR grounded runner feet530 overlapping bar.
		var falling_cross := player.velocity.y > 0.0 \
			and _prev_feet <= bar.position.y \
			and feet >= bar.position.y
		var grounded := player.is_on_floor() \
			and absf(feet - 530.0) <= 2.0 \
			and player.velocity.y >= 0.0
		if falling_cross or grounded:
			# Pinned launch_vy is the first-move velocity:
			# player gravity applies later this frame, so
			# pre-compensate one gravity step (rise 203.8).
			player.velocity.y = float(carrier.get(
				"spring_launch_vy", -1100)) - 3110.0 * delta
			_launches += 1
			return


func _step_mound(delta: float, cx: float) -> void:
	if not carrier.has("mound_rect"):
		return
	match _mound_state:
		0:
			if _past(float(carrier.get("mound_trigger_cx", 755))):
				_mound_state = 1
				_mound_t = 0.0
		1:
			_mound_t += delta
			if _mound_t >= float(carrier.get("mound_delay_s", 0.43)):
				_mound_state = 2
				_mound_t = 0.0
		2:
			_mound_t += delta
			_mound_frac = clampf(_mound_t
				/ float(carrier.get("mound_rise_s", 0.10)), 0.0, 1.0)
			if _mound_frac >= 1.0:
				_mound_state = 3


func _mound_rect_now() -> Rect2:
	var r := _arr_rect(carrier["mound_rect"])
	var top := 530.0 - r.size.y * _mound_frac
	return Rect2(r.position.x, top, r.size.x, 530.0 - top)


func _step_slot(delta: float, cx: float) -> void:
	if not carrier.has("slot_rect"):
		return
	if not _slot_fired:
		if _past(float(carrier.get("slot_trigger_cx", 1028))):
			_slot_fired = true
			_slot_t = 0.0
		else:
			return
	_slot_t += delta
	var slide := float(carrier.get("door_slide_s", 0.13))
	var frac := clampf(_slot_t / slide, 0.0, 1.0)
	_slot_dx = _dir * float(carrier.get("door_retreat_dx", 48)) * frac
	_slot_dy = minf(_slot_dy
		+ float(carrier.get("slot_sink", 600)) * delta, 240.0)
	# Remaining support shrinks as the frame vacates.
	if _slot_node != null:
		var r := _arr_rect(carrier["slot_rect"])
		var support: Rect2
		if _slot_dx >= 0.0:
			support = Rect2(r.position.x + _slot_dx, 530.0,
				r.size.x - _slot_dx, r.size.y)
		else:
			support = Rect2(r.position.x, 530.0,
				r.size.x + _slot_dx, r.size.y)
		if support.size.x <= 0.5:
			_slot_node.set_collision_disabled(true)
			_slot_node.visible = false
		else:
			_slot_node.set_collision_disabled(false)
			_slot_node.visible = true
			_slot_node.set_live_rect(support)
	if door != null:
		door.set_live_centre(Vector2(_door_home_cx + _slot_dx, 530.0))


func _lethal() -> bool:
	var prect := player.player_rect()
	if not _saw_gone:
		var centre := Vector2(_saw_cx, _saw_cy)
		if centre.distance_to(player.global_position) \
				<= float(carrier.get("saw_lethal_r", 92)):
			return true
	if _popup_state == 2 and carrier.has("popup_rect"):
		var r := _arr_rect(carrier["popup_rect"])
		var teeth := Rect2(r.position.x, r.position.y - 13.0,
			r.size.x, 13.0).grow(-1.0)
		if prect.intersects(teeth):
			return true
	if _mound_state >= 2 and carrier.has("mound_rect"):
		# Guard (fix cycle 2, Skeptic LOW-1): at rise start
		# frac=0 the mound rect height is 0, so grow(-1)
		# built a negative-size Rect2 and the engine printed
		# an ERROR every mound rise. Only test once the
		# current height exceeds the 2 px shrink; lethality
		# timing is unchanged (the frac=0 frame never killed;
		# grounded death still lands next frame).
		var mound := _mound_rect_now()
		if mound.size.y > 2.0 \
				and prect.intersects(mound.grow(-1.0)):
			return true
	return false


func _publish() -> void:
	var dots_taken := 0
	for d in _dots:
		if d:
			dots_taken += 1
	pub = {
		"attempt_t": attempt_t,
		"saw_cx": _saw_cx,
		"saw_cy": _saw_cy,
		"saw_rolling": _saw_rolling,
		"saw_falling": _saw_falling,
		"saw_gone": _saw_gone,
		"chunk_fired": _chunk_fired,
		"chunk_dy": _chunk_dy,
		"popup_state": _popup_state,
		"dots_taken": dots_taken,
		"dots_total": _dots.size(),
		"mound_state": _mound_state,
		"mound_frac": _mound_frac,
		"slot_fired": _slot_fired,
		"slot_dx": _slot_dx,
		"door_cx": _door_home_cx + _slot_dx,
		"launches": _launches,
		"mode": mode,
	}


func _draw() -> void:
	# Saw disc (behind floor mass by tree order).
	if not _saw_gone:
		var c := Vector2(_saw_cx, _saw_cy)
		var r := float(carrier.get("saw_r", 100))
		draw_circle(c, r, plat_col)
		# Teeth: triangles inside the rim, rotating with roll.
		for i in range(24):
			var a := _saw_rot + TAU * float(i) / 24.0
			var a2 := a + TAU / 48.0
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(cos(a), sin(a)) * (r - 9.0),
				c + Vector2(cos(a2), sin(a2)) * r,
				c + Vector2(cos(a + TAU / 24.0),
					sin(a + TAU / 24.0)) * (r - 9.0)]), plat_col)
		# Centre axle diamond (bg), orientation rotates.
		var hr := float(carrier.get("saw_hole_r", 13))
		var pts := PackedVector2Array()
		for i in range(4):
			var a := _saw_rot + TAU * float(i) / 4.0
			pts.append(c + Vector2(cos(a), sin(a)) * hr)
		draw_colored_polygon(pts, bg_col)
	# Popup teeth while popped.
	if _popup_state == 2 and carrier.has("popup_rect"):
		var r := _arr_rect(carrier["popup_rect"])
		var teeth_top := r.position.y - 13.0
		var n := 4
		var tw := r.size.x / float(n)
		for i in range(n):
			var x0 := r.position.x + tw * float(i)
			draw_colored_polygon(PackedVector2Array([
				Vector2(x0, r.position.y),
				Vector2(x0 + tw * 0.5, teeth_top),
				Vector2(x0 + tw, r.position.y)]), plat_col)
	# Dots.
	if carrier.has("dots"):
		var cy := float(carrier.get("dot_cy", 502))
		var dots: Array = carrier["dots"]
		for i in range(dots.size()):
			if not _dots[i]:
				draw_circle(Vector2(float(dots[i]), cy),
					float(carrier.get("dot_r", 8)), plat_col)
	# Spring pads: bar + stem, platform colour.
	if carrier.has("spring_pads"):
		for pad in carrier["spring_pads"]:
			draw_rect(_arr_rect(pad["bar"]), plat_col)
			draw_rect(_arr_rect(pad["stem"]), plat_col)
	# Mound dome (current risen rect, domed top).
	if carrier.has("mound_rect") and _mound_frac > 0.0:
		var r := _mound_rect_now()
		var pts2 := PackedVector2Array()
		pts2.append(Vector2(r.position.x, 530.0))
		for i in range(13):
			var f := float(i) / 12.0
			var x := r.position.x + r.size.x * f
			var y := 530.0 - r.size.y * sin(PI * f)
			pts2.append(Vector2(x, y))
		pts2.append(Vector2(r.end.x, 530.0))
		draw_colored_polygon(pts2, plat_col)
	# Slot sinking chunk visual (support node draws the rest).
	if carrier.has("slot_rect") and _slot_fired and _slot_dy < 200.0:
		var r := _arr_rect(carrier["slot_rect"])
		r.position.y += _slot_dy
		draw_rect(r, plat_col)
	# L155 door frame border bands (panel drawn over, z 1).
	if carrier.has("door_frame"):
		var f := _arr_rect(carrier["door_frame"])
		f.position.x += _slot_dx
		var p := _arr_rect(carrier["door_panel"])
		p.position.x += _slot_dx
		draw_rect(Rect2(f.position.x, f.position.y, f.size.x,
			p.position.y - f.position.y), plat_col)
		draw_rect(Rect2(f.position.x, p.position.y,
			p.position.x - f.position.x, p.size.y), plat_col)
		draw_rect(Rect2(p.end.x, p.position.y,
			f.end.x - p.end.x, p.size.y), plat_col)
