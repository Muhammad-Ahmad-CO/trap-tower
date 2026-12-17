class_name TTD32Layer
extends Node2D

# Door 32 D32 (15 Dec 2026, DESIGN-SPEC rev.4.1): keyrun_saw
# (L160 only). Disc r170 cy-32 rolls at 480 (unscaled in
# nightmare, NEW2-H2) on a grounded crossing trigger (LOW-A:
# current frame grounded feet144+-2, prev frame any feet,
# step<=16 excludes wrap/respawn teleports), one pass,
# inert+undrawn before trigger and after despawn. Despawn
# arms the segment proximity_slide (arm+reentry law in
# platform_node.gd). Original art only: cream disc, violet hub.

var level: Dictionary = {}
var saw: Dictionary = {}
var player: TTPlayer = null
var platforms: Array = []
var plat_col := Color("#F2E3C6")
var bg_col := Color("#6C3483")
var is_nm := false
var pub: Dictionary = {}

var _state := 0  # 0 armed-inert, 1 pass, 2 done
var _cx := 80.0
var _prev_cx := 644.0
var _spawn_cx := 644.0
var _rot := 0.0
var _segment: TTPlatform = null


func setup(p_level: Dictionary, p_player: TTPlayer,
		p_platforms: Array, p_plat: Color, p_bg: Color,
		p_nm: bool) -> void:
	level = p_level
	player = p_player
	platforms = p_platforms
	plat_col = p_plat
	bg_col = p_bg
	is_nm = p_nm
	z_index = 0
	for h in level.get("hazards", []):
		if typeof(h) == TYPE_DICTIONARY \
				and str(h.get("type", "")) == "keyrun_saw":
			saw = h
	_spawn_cx = float((level.get("spawn", {}) as Dictionary).get("x", 644))
	for p in platforms:
		if p is TTPlatform and (p as TTPlatform).prox_arm != "":
			_segment = p
	reset()


func reset() -> void:
	_state = 0
	_cx = float(saw.get("start_cx", 80))
	_prev_cx = _spawn_cx
	_rot = 0.0
	_publish()
	queue_redraw()


func _publish() -> void:
	pub = {"saw_state": _state, "saw_cx": _cx,
		"seg_armed": _segment != null and _segment.prox_armed,
		"seg_seen": _segment != null and _segment.prox_seen,
		"seg_latched": _segment != null and _segment.prox_latched,
		"seg_f": _segment.prox_f() if _segment != null else 0.0}


func step(delta: float) -> bool:
	if player == null or saw.is_empty():
		return false
	var hx := player.feet_pos().x
	var feet := player.feet_pos().y
	if _state == 0:
		var trg: Dictionary = saw.get("trigger", {})
		var cross := float(trg.get("cross_cx", 800))
		var grounded: bool = player.is_on_floor() \
			and absf(feet - float(trg.get("feet_y", 144))) <= 2.0
		var step_ok := absf(hx - _prev_cx) \
			<= float(trg.get("step_max", 16))
		var crossed := false
		if str(trg.get("dir", "left")) == "left":
			crossed = _prev_cx > cross and hx <= cross
		else:
			crossed = _prev_cx < cross and hx >= cross
		if grounded and step_ok and crossed:
			_state = 1
			_cx = float(saw.get("start_cx", 80))
	elif _state == 1:
		var dir := 1.0
		var trg2: Dictionary = saw.get("trigger", {})
		if str(trg2.get("dir", "left")) != "left":
			dir = -1.0
		_cx += dir * float(saw.get("speed", 480)) * delta
		_rot += dir * float(saw.get("speed", 480)) * delta \
			/ float(saw.get("r", 170))
		var despawn := float(saw.get("despawn_cx", 1450))
		if (dir > 0.0 and _cx > despawn) \
				or (dir < 0.0 and _cx < despawn):
			_state = 2
			if _segment != null:
				_segment.arm_saw_despawn()
	_prev_cx = hx
	_publish()
	queue_redraw()
	if _state != 1:
		return false
	var centre := Vector2(hx, feet - 19.5)
	var disc := Vector2(_cx, float(saw.get("cy", -32)))
	return centre.distance_to(disc) <= float(saw.get("r", 170)) + 7.0


func _draw() -> void:
	if _state != 1 or saw.is_empty():
		return
	var c := Vector2(_cx, float(saw.get("cy", -32)))
	var r := float(saw.get("r", 170))
	draw_circle(c, r, plat_col)
	draw_arc(c, r - 6.0, 0.0, TAU, 72, bg_col, 5.0)
	for i in range(8):
		var a := _rot + TAU * float(i) / 8.0
		draw_line(c, c + Vector2(cos(a), sin(a)) * (r - 18.0),
			bg_col, 7.0)
	draw_circle(c, 26.0, bg_col)
	draw_circle(c, 12.0, plat_col)
