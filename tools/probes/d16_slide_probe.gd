# Door 16 probe: build L076 through TTBuilder and print the D16
# runtime state (level id, slide steps, door home) -- diagnoses
# why the door_slide never fires in the autopilot.
extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var tuning: Dictionary = TTuning.load_tuning()
	if tuning.is_empty():
		print("D16_PROBE FAIL: tuning missing")
		quit(1)
		return
	var loaded := TTLevelData.load_levels()
	var levels: Array = loaded["levels"]
	var level := {}
	for lv in levels:
		if str(lv.get("id", "")) == "L076":
			level = lv
			break
	if level.is_empty():
		print("D16_PROBE FAIL: L076 not found")
		quit(1)
		return
	print("D16_PROBE data door_slide type=", typeof(level.get("door_slide")), " size=", (level.get("door_slide", []) as Array).size())
	var builder := TTBuilder.new()
	var rt = builder.build_level(level, tuning) as TTRuntime
	if rt == null:
		print("D16_PROBE FAIL: build returned null")
		quit(1)
		return
	print("D16_PROBE level_id=", rt.get("_d16_level_id"))
	print("D16_PROBE slide_steps=", (rt.get("_d16_slide_steps") as Array).size())
	print("D16_PROBE door_cx=", rt.get("door_cx"), " door_home=", rt.get("_door_home"))
	print("D16_PROBE wave=", rt.get("_d16_wave") != null, " pit_segment=", rt.get("_d16_pit_segment") != null)
	print("D16_PROBE platforms=", (rt.get("platforms") as Array).size(), " hazards=", (rt.get("hazards") as Array).size())
	quit(0)
