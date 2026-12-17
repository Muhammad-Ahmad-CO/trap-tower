extends Control

# Loading splash (simple v2 design): flat purple field, plain
# cream TRAP TOWER, small cream hero, thin orange-on-purple bar,
# LOADING under it. Shows ONLY on cold start (main_scene); level
# returns go directly to map.tscn. The bar fills over
# LOAD_DURATION, then the OPENING opens (title.tscn) — cold start
# is loading -> opening -> map. Tap / click / any key skips.
# Safety timer forces the opening at 8 s so the player can never
# be stuck.

const TITLE_SCENE := "res://scenes/title.tscn"
const LOAD_DURATION := 2.2
const SAFETY_TIMEOUT := 8.0
const BAR_X := 490.0
const BAR_Y := 510.0
const BAR_WIDTH := 300.0
const BAR_HEIGHT := 16.0

var _transitioned := false
var _elapsed := 0.0
var _bar_fill: Panel


func _ready() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = TTSimple.PURPLE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title := TTSimple.label("TRAP TOWER", 84, TTSimple.CREAM)
	title.name = "Title"
	title.position = Vector2(0, 242)
	title.pivot_offset = Vector2(640, 0)
	title.scale = Vector2(1.16, 1.0)
	add_child(title)

	# Small cream hero above the bar (feet y 470, height 80).
	var art := TTSimple.SceneArt.new()
	art.name = "Hero"
	art.show_ground = false
	art.show_spikes = false
	art.show_door = false
	art.hero_cx = 640.0
	art.ground_y = 470.0
	art.hero_h = 80.0
	art.hero_col = TTSimple.CREAM
	add_child(art)

	# Thin bar: purple track, orange fill (rounded, like mockup).
	var track := Panel.new()
	track.name = "BarTrack"
	track.position = Vector2(BAR_X, BAR_Y)
	track.size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = TTSimple.TRACK
	tsb.set_corner_radius_all(8)
	track.add_theme_stylebox_override("panel", tsb)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(track)

	_bar_fill = Panel.new()
	_bar_fill.name = "BarFill"
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = TTSimple.ORANGE
	fsb.set_corner_radius_all(8)
	_bar_fill.add_theme_stylebox_override("panel", fsb)
	_bar_fill.position = Vector2(BAR_X, BAR_Y)
	_bar_fill.size = Vector2(0, BAR_HEIGHT)
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar_fill)

	# Regular weight (mockup), glyph top on the mockup row.
	var label := TTSimple.label("LOADING", 24, TTSimple.CREAM, false)
	label.name = "LoadingLabel"
	label.position = Vector2(0, 541)
	add_child(label)


func _process(delta: float) -> void:
	if _transitioned:
		return
	_elapsed += delta
	var frac: float = clampf(_elapsed / LOAD_DURATION, 0.0, 1.0)
	_bar_fill.size = Vector2(BAR_WIDTH * frac, BAR_HEIGHT)
	if frac >= 1.0 or _elapsed >= SAFETY_TIMEOUT:
		_go_to_title()


func _input(event: InputEvent) -> void:
	if _transitioned:
		return
	if event is InputEventScreenTouch and event.pressed:
		_go_to_title()
	elif event is InputEventMouseButton and event.pressed:
		_go_to_title()
	elif event is InputEventKey and event.pressed and not event.echo:
		_go_to_title()


func _go_to_title() -> void:
	if _transitioned:
		return
	_transitioned = true
	get_tree().change_scene_to_file(TITLE_SCENE)
