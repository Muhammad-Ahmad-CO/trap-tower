extends Control

# Opening screen (simple v2 design, user picked Opening + Icon B
# 16 Dec 2026): flat orange field, plain bold purple TRAP TOWER
# top-centre, one small scene (hero -> 3 purple spikes -> white
# arch door on a ground line), one purple 1 PLAYER button, and a
# plain purple text row of menu entries. Cold-start flow:
# loading -> opening -> map. 1 PLAYER (or Enter/Space) enters the
# map; each text-row entry enters the map and opens its existing
# overlay there (TTState.pending_menu, consumed by map.gd) — no
# dead buttons. Level returns go to the map directly, never here.

const MAP_SCENE := "res://scenes/map.tscn"
const MENU := [
	["DAILY", "daily"],
	["NIGHTMARE", "nightmare"],
	["SKINS", "skins"],
	["TROPHIES", "trophies"],
	["STATS", "stats"],
	["SPEEDRUN", "speedrun"],
	["SETTINGS", "settings"],
]

var _transitioned := false


func _ready() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = TTSimple.ORANGE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title := TTSimple.label("TRAP TOWER", 96, TTSimple.PURPLE)
	title.name = "Title"
	title.position = Vector2(0, 62)
	title.pivot_offset = Vector2(640, 0)
	title.scale = Vector2(1.15, 1.0)
	add_child(title)

	# One small scene: hero, 3 spikes, one door, one ground line.
	var art := TTSimple.SceneArt.new()
	art.name = "Scene"
	add_child(art)

	var play := TTSimple.PlainButton.new()
	play.name = "PlayButton"
	play.text = "1 PLAYER"
	play.font_size = 40
	play.text_col = TTSimple.CREAM
	play.fill = TTSimple.PURPLE
	play.corner_radius = 14
	play.position = Vector2(490, 527)
	play.size = Vector2(300, 76)
	play.pressed.connect(_on_play_pressed)
	add_child(play)

	# Plain text row, centred as one row with even gaps. Each
	# entry gets the same horizontal stretch as the title (the
	# fallback font is narrower than the mockup's), so the row
	# spans the mockup width (~1076px, inside the phone crop).
	var gap := 49.0
	var stretch := 1.10
	var widths: Array = []
	var total := gap * float(MENU.size() - 1)
	for entry in MENU:
		var w := TTSimple.text_width(str(entry[0]), 24) * stretch
		widths.append(w)
		total += w
	var x := 640.0 - total * 0.5
	for i in range(MENU.size()):
		var b := TTSimple.PlainButton.new()
		b.name = "Menu_" + str(MENU[i][1])
		b.text = str(MENU[i][0])
		b.font_size = 24
		b.text_col = TTSimple.PURPLE
		# Tappable box taller than the glyphs; text stays centred
		# on the mockup row (glyph top ~660). The box keeps the
		# unstretched width and scales about its centre, so the
		# glyphs stretch without the hit boxes overlapping.
		var bw := float(widths[i]) / stretch + 16.0
		b.position = Vector2(x + float(widths[i]) * 0.5 - bw * 0.5, 648)
		b.size = Vector2(bw, 48)
		b.pivot_offset = Vector2(bw * 0.5, 24)
		b.scale = Vector2(stretch, 1.0)
		b.pressed.connect(_on_menu_pressed.bind(str(MENU[i][1])))
		add_child(b)
		x += float(widths[i]) + gap


func _input(event: InputEvent) -> void:
	if _transitioned:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER or key.keycode == KEY_SPACE:
			_on_play_pressed()


func _on_play_pressed() -> void:
	_go_to_map("")


func _on_menu_pressed(menu: String) -> void:
	_go_to_map(menu)


func _go_to_map(menu: String) -> void:
	if _transitioned:
		return
	_transitioned = true
	TTState.pending_menu = menu
	get_tree().change_scene_to_file(MAP_SCENE)
