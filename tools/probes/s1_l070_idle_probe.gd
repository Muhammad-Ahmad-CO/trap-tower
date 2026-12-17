# S1 probe (Door 14 fix round, cycle 2): idle 3 s on L070 pillar 2.
#
# Loads L070 in the REAL runtime (game scene build_level), spawns the
# hero, applies NO input (input_override 0, never jumps), and prints
# per-0.1s state for up to 3 s (180 frames) or until death. Confirms or
# refutes the Skeptic's S1 mechanism: pillar 2 sinks 150 px/s under the
# stationary hero into solid sliding bar C (y338-382), squeezing him off
# the pillar's right edge (death x = 1006+7.5 = 1013.5).
#
# Usage:
#   godot --headless --fixed-fps 60 --path <project> -s tools/probes/s1_l070_idle_probe.gd [-- --out <path>]
# Exits 0 if the probe ran to death or 3 s (either outcome is data).
extends SceneTree

const STEP_CAP := 180  # 3 s at 60 Hz.

var _out_path := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--out" and i + 1 < args.size():
			_out_path = args[i + 1]
			i += 2
		else:
			i += 1
	call_deferred("_run")

func _run() -> void:
	var tuning: Dictionary = TTuning.load_tuning()
	var loaded := TTLevelData.load_levels()
	if str(loaded.get("error", "")) != "":
		print("S1 FAIL: load_levels error: ", str(loaded["error"]))
		quit(1)
		return
	var level: Dictionary = {}
	for lv in loaded["levels"]:
		if str(lv.get("id", "")) == "L070":
			level = lv
			break
	if level.is_empty():
		print("S1 FAIL: L070 not found")
		quit(1)
		return
	var packed: PackedScene = load("res://scenes/game.tscn")
	var game: Node = packed.instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.call("build_level", level, tuning)
	await physics_frame
	await physics_frame
	var runtime: Node = game.get("runtime")
	var player: Node2D = game.get("player")
	if runtime == null or player == null:
		print("S1 FAIL: no runtime/player")
		quit(1)
		return
	# Find pillar 2 (rect x912 y240) and bar C (rect x952 y338) among
	# the runtime's TTPlatform children (game.gd iterates rt children
	# with `is TTPlatform`).
	var pillar2: Node = null
	var bar_c: Node = null
	for ch in runtime.get_children():
		if ch is TTPlatform:
			var r: Rect2 = ch.get("rect")
			if absf(r.position.x - 912.0) < 1.0 and absf(r.position.y - 240.0) < 1.0:
				pillar2 = ch
			if absf(r.position.x - 952.0) < 1.0 and absf(r.position.y - 338.0) < 1.0:
				bar_c = ch
	print("S1 pillar2=%s bar_c=%s" % [str(pillar2 != null), str(bar_c != null)])
	# No input: stand still, never jump.
	player.set("input_override", 0)
	var deaths_before := int(runtime.get("deaths"))
	var died := false
	var death_t := 0.0
	var death_feet := Vector2.ZERO
	var step := 0
	while step < STEP_CAP:
		await physics_frame
		step += 1
		var t := float(step) / 60.0
		var feet: Vector2 = player.call("feet_pos")
		var floor_now: bool = player.call("is_on_floor")
		var vy: float = float(player.get("velocity").y)
		var p2_top := -1.0
		if pillar2 != null:
			p2_top = float(pillar2.position.y) - float(pillar2.get("rect").size.y) * 0.5
		var bc_x := -1.0
		if bar_c != null:
			bc_x = float(bar_c.position.x)
		if step % 6 == 0 or step == 1:
			print("S1 t=%.2f feet=(%.1f,%.1f) floor=%s vy=%.0f p2_top=%.1f bar_c_x=%.1f" % [t, feet.x, feet.y, str(floor_now), vy, p2_top, bc_x])
		if int(runtime.get("deaths")) > deaths_before or bool(runtime.get("dead")):
			died = true
			death_t = t
			death_feet = feet
			print("S1 DEATH t=%.2f feet=(%.1f,%.1f) p2_top=%.1f bar_c_x=%.1f" % [t, feet.x, feet.y, p2_top, bc_x])
			break
	if not died:
		var feet: Vector2 = player.call("feet_pos")
		print("S1 ALIVE t=3.00 feet=(%.1f,%.1f) floor=%s" % [feet.x, feet.y, str(player.call("is_on_floor"))])
	var summary := {"died": died, "death_t": death_t, "death_feet": [death_feet.x, death_feet.y]}
	if _out_path != "":
		FileAccess.open(_out_path, FileAccess.WRITE).store_string(JSON.stringify(summary))
	print("S1 SUMMARY died=%s t=%.2f feet=(%.1f,%.1f)" % [str(died), death_t, death_feet.x, death_feet.y])
	quit(0)
