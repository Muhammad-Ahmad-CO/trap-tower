extends Control

# Chapter select (simple v2 design, user picked Opening + Icon B
# 16 Dec 2026): flat orange field, plain bold purple TRAP TOWER,
# CHAPTER N, white arch doors with plain numbers on a ground
# line (Chapter 3: three big doors 31/32/33 with names, hero at
# the current door, bonus door 34 at the end of the line;
# Chapters 1/2: same system, two-row grid of 16/14 doors),
# CH 1/2/3 plain text tabs and the plain text menu row at the
# bottom. Locked doors are faded with a padlock and unclickable;
# done doors show a check badge; the hero stands beside the
# current door. Tapping an unlocked door opens the picker
# overlay listing that door's stages. Unlock derives from the
# highest unlocked level index, never from the completed-ID set;
# a door is done only when ALL its stage IDs are completed.
# Cold start: loading -> opening -> map; the opening's menu
# entries arrive via TTState.pending_menu and open their
# existing overlays here. After a win/skip, game.gd sets
# TTState.return_door and the map re-opens that door's picker.
# Chapters: Ch.1 doors 1-16, Ch.2 doors 17-30, Ch.3 doors
# 31-33 (TTFeatures table); tabs switch the view with a chapter
# wipe. All overlays live on _overlay_layer (CanvasLayer above
# the map) so a chapter switch can never draw over them, and
# their interiors use the same plain system (cream panel, plain
# bold purple text). Exactly one overlay shows at a time on map
# entry: an opening menu entry takes precedence and the end-game
# screens / return picker defer to the next plain map entry
# (their seen-flags stay unset, so nothing is lost).

# Dark ink for numbers/locks/checks on light fills (see _number_col_for).
const DARK_INK := Color(0.10, 0.04, 0.35)


# Pixel-level legibility: five palettes have light trap colours
# (#F9FAFB, #FBBF24, #F5D76E, #E0F2FE, #93C5FD) and most locked fills
# lighten past 0.5 luminance, where a white number/lock washes out
# (seen in screenshots: doors 14/21/31/36/41 nearly unreadable).
# Pick the number/lock ink from the fill's luminance instead.
static func _number_col_for(fill: Color, locked: bool) -> Color:
	var lum := 0.2126 * fill.r + 0.7152 * fill.g + 0.0722 * fill.b
	if lum > 0.50:
		return Color(DARK_INK.r, DARK_INK.g, DARK_INK.b, 0.75 if locked else 1.0)
	return Color(1, 1, 1, 0.6 if locked else 1.0)


# One door node on the map: white arch door, plain bold purple
# DOOR number (1-33), padlock at the foot when locked, check
# badge when done. State is per door: locked iff its first stage
# is beyond highest_unlocked; current iff it holds
# highest_unlocked; done iff ALL its stage IDs are completed.
class DoorNode extends Control:
	signal pressed

	var door := 1
	var locked := false
	var current := false
	var done := false
	var fill := Color(0.17, 0.04, 0.54)
	var outline_col := Color.WHITE
	var number_col := Color.WHITE
	# P-EW-13 (Doors 1-3 polish, 27 Nov 2026): the current-door
	# glow is pale green/yellow, not gold.
	var glow_col := Color(0.82, 0.95, 0.55, 0.28)
	var marker_col := Color.html("FFD23F")
	var _press_pos := Vector2.ZERO
	var _press_inside := false
	var _pulse_t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		set_process(current)

	func _process(delta: float) -> void:
		if not current:
			set_process(false)
			return
		# Idle animation: glow pulse + triangle bob (current door only).
		_pulse_t += delta
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_inside = true
				_press_pos = event.position
			else:
				var fire: bool = _press_inside and Rect2(Vector2.ZERO, size).has_point(event.position) and event.position.distance_to(_press_pos) <= 16.0
				_press_inside = false
				if fire and not locked:
					pressed.emit()

	func _draw() -> void:
		# Simple system: white arch door, plain bold purple number,
		# small knob. Locked = faded door + padlock; done = check
		# badge; current is marked by the hero beside the door
		# (ChapterArt), not by glow.
		var cx := size.x * 0.5
		var alpha := 0.45 if locked else 1.0
		var door_col := Color(1, 1, 1, alpha)
		var ink := Color(TTSimple.PURPLE.r, TTSimple.PURPLE.g, TTSimple.PURPLE.b, alpha)
		TTSimple.draw_door(self, cx, size.y, size.x, size.y, door_col, ink)
		var font_size := int(size.x * 0.42)
		var f := TTSimple.font(true)
		var label := str(door)
		var tw := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(f, Vector2(cx - tw * 0.5, size.y * 0.34), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		if locked:
			var lock_c := Vector2(cx, size.y - 26.0)
			draw_arc(lock_c, 7.0, PI, TAU, 16, ink, 3.5, true)
			draw_rect(Rect2(lock_c.x - 10, lock_c.y, 20, 15), ink)
		elif done:
			var bc := Vector2(size.x - 4.0, 4.0)
			draw_circle(bc, 13.0, TTSimple.PURPLE)
			draw_line(bc + Vector2(-7, 0), bc + Vector2(-2, 5), Color.WHITE, 3.5, true)
			draw_line(bc + Vector2(-2, 5), bc + Vector2(7, -6), Color.WHITE, 3.5, true)


# One stage button inside the door picker. Release-activated (a drag
# never fires it). Plain bold stage number on the door's flat trap
# colour; done stages show a drawn check, locked stages a padlock.
class StageButton extends Control:
	signal pressed

	var level := 0
	var locked := false
	var done := false
	var fill := Color(0.17, 0.04, 0.54)
	var number_col := Color.WHITE
	var _press_pos := Vector2.ZERO
	var _press_inside := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_inside = true
				_press_pos = event.position
			else:
				var fire: bool = _press_inside and Rect2(Vector2.ZERO, size).has_point(event.position) and event.position.distance_to(_press_pos) <= 16.0
				_press_inside = false
				if fire and not locked:
					pressed.emit()

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = fill
		sb.set_corner_radius_all(14)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		# Stage number: the global level number (1-165), centred,
		# plain bold like the door numbers.
		var f := TTSimple.font(true)
		var label := str(level + 1)
		var tw := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
		var baseline := (size.y + f.get_ascent(40) - f.get_descent(40)) * 0.5
		draw_string(f, Vector2((size.x - tw) * 0.5, baseline), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 40, number_col)
		if locked:
			var lock_c := Vector2(size.x * 0.5, size.y - 16.0)
			draw_arc(lock_c, 5.5, PI, TAU, 12, number_col, 3.0, true)
			draw_rect(Rect2(lock_c.x - 8, lock_c.y, 16, 12), number_col)
		elif done:
			var bc := Vector2(size.x - 16.0, 16.0)
			draw_circle(bc, 10.0, Color.WHITE)
			draw_arc(bc, 10.0, 0, TAU, 24, DARK_INK, 2.0, true)
			draw_line(bc + Vector2(-5, 0), bc + Vector2(-1, 4), DARK_INK, 3.0, true)
			draw_line(bc + Vector2(-1, 4), bc + Vector2(5, -4), DARK_INK, 3.0, true)


# One bonus-door node on the map (Lane F1, v1.0.5 Part B). The 34th
# door, bonus-only: same arch language as DoorNode, number "34", a
# gold star badge when unlocked, a padlock at the foot when locked
# (under 50 stars), a check badge when all 5 bonus stages are done.
# Deliberately NOT a DoorNode and with NO `door` property (it uses
# `bonus_door`): the UI probe counts DoorNodes as exactly 33, and
# this node must never be counted among them.
class BonusDoorNode extends Control:
	signal pressed

	var bonus_door := 34
	var locked := false
	var current := false
	var done := false
	var fill := Color.html("FFD23F")
	var outline_col := Color.WHITE
	var number_col := Color(0.10, 0.04, 0.35)
	var _press_pos := Vector2.ZERO
	var _press_inside := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_inside = true
				_press_pos = event.position
			else:
				var fire: bool = _press_inside and Rect2(Vector2.ZERO, size).has_point(event.position) and event.position.distance_to(_press_pos) <= 16.0
				_press_inside = false
				if fire and not locked:
					pressed.emit()

	func _draw() -> void:
		# Same white arch as DoorNode; gold star badge = bonus door.
		var cx := size.x * 0.5
		var alpha := 0.45 if locked else 1.0
		var door_col := Color(1, 1, 1, alpha)
		var ink := Color(TTSimple.PURPLE.r, TTSimple.PURPLE.g, TTSimple.PURPLE.b, alpha)
		TTSimple.draw_door(self, cx, size.y, size.x, size.y, door_col, ink)
		var font_size := int(size.x * 0.42)
		var f := TTSimple.font(true)
		var tw := f.get_string_size("34", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(f, Vector2(cx - tw * 0.5, size.y * 0.34), "34",
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		if locked:
			var lock_c := Vector2(cx, size.y - 26.0)
			draw_arc(lock_c, 7.0, PI, TAU, 16, ink, 3.5, true)
			draw_rect(Rect2(lock_c.x - 10, lock_c.y, 20, 15), ink)
		elif done:
			var bc := Vector2(size.x - 4.0, 4.0)
			draw_circle(bc, 13.0, TTSimple.PURPLE)
			draw_line(bc + Vector2(-7, 0), bc + Vector2(-2, 5), Color.WHITE, 3.5, true)
			draw_line(bc + Vector2(-2, 5), bc + Vector2(7, -6), Color.WHITE, 3.5, true)
		else:
			var bc := Vector2(size.x - 4.0, 4.0)
			var pts := PackedVector2Array()
			for p in TTStar.star_points(12.0, 5.0):
				pts.append(p + bc)
			draw_colored_polygon(pts, Color.html("FFD23F"))


# One small hidden arched door (Lane U5, M12): the same white arch
# door as the chapter select (thin purple outline so it reads on
# the cream panel), 44x56, NO number and NO label. It sits inside
# the settings panel's bottom-right corner and opens the bonus
# door. Release-activated like the other map nodes, so a drag
# never fires it.
class SecretDoorButton extends Control:
	signal pressed

	var _press_pos := Vector2.ZERO
	var _press_inside := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_inside = true
				_press_pos = event.position
			else:
				var fire: bool = _press_inside and Rect2(Vector2.ZERO, size).has_point(event.position) and event.position.distance_to(_press_pos) <= 16.0
				_press_inside = false
				if fire:
					pressed.emit()

	func _draw() -> void:
		# White arch door with a purple outline + knob, feet on the
		# control's bottom edge (same drawing as the map doors).
		TTSimple.draw_door(self, size.x * 0.5, size.y - 2.0, 42.0, 54.0,
				TTSimple.PURPLE, TTSimple.PURPLE)
		TTSimple.draw_door(self, size.x * 0.5, size.y - 2.0, 36.0, 51.0,
				TTSimple.WHITE, TTSimple.PURPLE)


# Simple chapter-select art: flat ground line(s) + the hero
# standing beside the current door. Never interactive.
class ChapterArt extends Control:
	var ground_lines: Array = []  # Array of Vector3(x0, x1, y)
	var hero_cx := -1.0
	var hero_feet_y := 520.0
	var hero_h := 80.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		position = Vector2.ZERO
		size = Vector2(1280, 720)

	func _draw() -> void:
		for g in ground_lines:
			var v: Vector3 = g
			draw_line(Vector2(v.x, v.z), Vector2(v.y, v.z), TTSimple.PURPLE, 6.0, true)
		if hero_cx >= 0.0:
			TTSimple.draw_hero(self, hero_cx, hero_feet_y, hero_h, Color.BLACK)


# Lane U4 (M2): skull + "n/total" counter for one chapter. Flat
# purple skull (cream eyes) with plain bold purple text
# right-aligned in the control; the skull sits immediately left
# of the text.
class SkullCounter extends Control:
	var n := 0
	var total := 5
	var text_col := Color(1.0, 0.824, 0.247)

	func set_keys(p_n: int, p_total: int) -> void:
		total = maxi(1, p_total)
		n = clampi(p_n, 0, total)
		queue_redraw()

	func keys_text() -> String:
		return str(n) + "/" + str(total)

	func _draw() -> void:
		var t := keys_text()
		var f := TTSimple.font(true)
		var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var tx := size.x - tw
		var sc := Vector2(tx - 24.0, size.y * 0.5 - 2.0)
		draw_circle(sc, 8.0, text_col)
		draw_rect(Rect2(sc.x - 4.0, sc.y + 5.0, 8.0, 6.0), text_col)
		draw_circle(sc + Vector2(-2.8, -1.0), 1.8, TTSimple.CREAM)
		draw_circle(sc + Vector2(2.8, -1.0), 1.8, TTSimple.CREAM)
		draw_line(Vector2(sc.x - 1.0, sc.y + 6.0), Vector2(sc.x - 1.0, sc.y + 10.0), TTSimple.CREAM, 1.5, true)
		draw_line(Vector2(sc.x + 1.0, sc.y + 6.0), Vector2(sc.x + 1.0, sc.y + 10.0), TTSimple.CREAM, 1.5, true)
		var baseline := (size.y + f.get_ascent(20) - f.get_descent(20)) * 0.5
		draw_string(f, Vector2(tx, baseline), t,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 20, text_col)


# Lane U4 (M5): the world-change transition. An ORIGINAL wipe
# variant: two panels slide in from the LEFT and RIGHT edges to
# cover the screen (TTWipe slides top/bottom), then slide back out
# to reveal — with a thin yellow leading edge, in the target
# chapter's trap colour. Our own design (NOT the reference's mouth
# shape). Awaitable like TTWipe: `await wipe.cover()` /
# `await wipe.reveal()`. Never blocks input (mouse_filter IGNORE);
# process_mode ALWAYS so it animates across pause boundaries.
class ChapterWipe extends Control:
	signal cover_finished
	signal reveal_finished

	var panel_col := Color(0.43, 0.04, 0.04)
	var edge_col := Color(1.0, 0.824, 0.247)
	var _frac := 0.0
	var _animating := false
	var _anim_t := 0.0
	var _anim_dur := 0.15
	var _anim_dir := 0  # +1 covering, -1 revealing

	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		position = Vector2.ZERO
		size = Vector2(1280, 720)
		z_index = 200

	func set_colors(col: Color) -> void:
		panel_col = col
		queue_redraw()

	func cover(dur: float = 0.15) -> void:
		_animating = true
		_anim_t = 0.0
		_anim_dur = maxf(0.01, dur)
		_anim_dir = 1
		set_process(true)
		await cover_finished

	func reveal(dur: float = 0.16) -> void:
		_frac = 1.0
		_animating = true
		_anim_t = 0.0
		_anim_dur = maxf(0.01, dur)
		_anim_dir = -1
		set_process(true)
		queue_redraw()
		await reveal_finished

	func _process(delta: float) -> void:
		if not _animating:
			set_process(false)
			return
		_anim_t += delta
		var f := clampf(_anim_t / _anim_dur, 0.0, 1.0)
		var e := 1.0 - (1.0 - f) * (1.0 - f) if _anim_dir == 1 else f * f
		_frac = e if _anim_dir == 1 else 1.0 - e
		queue_redraw()
		if f >= 1.0:
			_animating = false
			set_process(false)
			if _anim_dir == 1:
				cover_finished.emit()
			else:
				reveal_finished.emit()

	func _draw() -> void:
		if _frac <= 0.0:
			return
		var half := 640.0 * _frac
		# Left panel slides in from x=0; right panel from x=1280.
		draw_rect(Rect2(0, 0, half, 720), panel_col)
		draw_rect(Rect2(1280 - half, 0, half, 720), panel_col)
		if _frac < 1.0:
			# Thin yellow leading edges where the panels meet the scene.
			draw_rect(Rect2(half - 2.0, 0, 4.0, 720), edge_col)
			draw_rect(Rect2(1280 - half - 2.0, 0, 4.0, 720), edge_col)


var _levels: Array = []
var _total := 0
var _highest := 0
var _completed: Array = []
var _tuning: Dictionary = {}
var _bg_col := Color.html("E8871E")
var _trap_col := Color.html("2B0A8A")
var _scroll: ScrollContainer = null
var _settings: Control = null
var _sound_btn: TTSimple.PlainButton = null
var _music_slider: HSlider = null
var _wipe: TTWipe = null
var _picker: Control = null
var _picker_panel: Panel = null
var _picker_title: Label = null
var _picker_subtitle: Label = null
var _picker_stages: Control = null
var _picker_door := 0
# Lane F3: achievements + stats overlays (own screens, reachable
# from the map). Built once, re-filled with live save numbers on
# every open — the numbers are always read from the save, never
# placeholders.
var _achievements: Control = null
var _ach_list: Control = null
var _stats: Control = null
var _stats_list: Control = null
# Lane F1: stars / skins / bonus door (own overlays below).
var _stars_count := 0
var _doors_done := 0
var _selected_skin := "default"
var _bonus_highest := 0
var _bonus_completed: Array = []
var _bonus_levels: Array = []
var _stars_label: Label = null
var _skin_picker: Control = null
var _skin_rows: Array = []
var _bonus_picker: Control = null
var _bonus_picker_panel: Panel = null
var _bonus_picker_title: Label = null
var _bonus_picker_subtitle: Label = null
var _bonus_picker_stages: Control = null
# Lane F2: daily challenge + nightmare mode (own overlays below).
var _nightmare_unlocked := false
var _nightmare_armed := false
var _daily_btn: TTSimple.PlainButton = null
var _nightmare_btn: TTSimple.PlainButton = null
var _daily_overlay: Control = null
var _daily_date_label: Label = null
var _daily_status1_label: Label = null
var _daily_status2_label: Label = null
var _nightmare_overlay: Control = null
var _nightmare_status1_label: Label = null
var _nightmare_status2_label: Label = null
var _nightmare_toggle_btn: TTSimple.PlainButton = null
# Lane U5: end screens (M7 credits, M9 celebration) + secret door (M12).
var _credits: Control = null
var _celebration: Control = null
var _celebration_kind_label: Label = null
var _celebration_counts_label: Label = null
var _celebration_kind := ""
var _secret_door: SecretDoorButton = null
# Lane U5 (M4 speedrun): applied after U4's chapter API landed
# (see M4-SPEEDRUN-STUB.md). Overlay + rows built by
# _build_speedrun_overlay; _speedrun_rows holds {"button", "label",
# "chapter"} per chapter row.
var _speedrun_overlay: Control = null
var _speedrun_rows: Array = []
# Lane U4 (M5 chapters + M2 keys + M8 chapter-complete).
var _chapter := 1
var _chapter_tabs: Array = []
var _chapter_switching := false
var _chapter_wipe: ChapterWipe = null
var _skull_counter: SkullCounter = null
var _best_label: Label = null
# P-EW-14 (Doors 1-3 polish, 27 Nov 2026): "PRESS SPACE" /
# "TAP TO PLAY" prompt under the current door. Rebuilt with the
# map content on every chapter switch; null when the current
# door is not in the viewed chapter.
var _prompt_label: Label = null
var _m8: Control = null
var _m8_title: Label = null
var _m8_sub: Label = null
var _m8_line1: Label = null
var _m8_line2: Label = null
var _m8_deaths: Label = null
var _m8_closer: Label = null
var _m8_chapter := 0
var _pending_return_door := -1
# Simple design: every overlay lives on this CanvasLayer above
# the map, so a chapter switch (which rebuilds the scroll
# content) can never draw the island over an open overlay.
var _overlay_layer: CanvasLayer = null
var _chapter_label: Label = null


# Plain overlay label (simple system): same position/width the
# pixel label had, plain bold purple text unless told otherwise.
func _plain_label(text: String, font_size: int, pos: Vector2,
		width: float, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER,
		col: Color = TTSimple.PURPLE, bold: bool = true) -> Label:
	var lab := TTSimple.label(text, font_size, col, bold, align, width)
	lab.position = pos
	return lab


# True while a menu overlay (settings/picker/skins/bonus/
# trophies/stats/daily/nightmare/speedrun) is showing. The
# end-game screens (chapter-complete/credits/celebration) are
# deliberately excluded: their chain already sequences itself.
func _menu_overlay_visible() -> bool:
	for o in [_settings, _picker, _skin_picker, _bonus_picker,
			_achievements, _stats, _daily_overlay,
			_nightmare_overlay, _speedrun_overlay]:
		if o != null and o.visible:
			return true
	return false


func _ready() -> void:
	TTAudio.ensure_audio(get_tree())
	_tuning = TTuning.load_tuning()
	var pal: Dictionary = TTuning.palette(_tuning, 0)
	_bg_col = TTuning.col(str(pal.get("bg", "#E8871E")))
	_trap_col = TTuning.col(str(pal.get("trap", "#2B0A8A")))
	# Simple design (v2): flat orange field, plain bold purple
	# TRAP TOWER, CHAPTER N under it, white arch doors on a ground
	# line, CH 1/2/3 plain text tabs and the plain text menu row
	# at the bottom (same entries as the opening screen).
	var bg := ColorRect.new()
	bg.color = TTSimple.ORANGE
	bg.position = Vector2.ZERO
	bg.size = Vector2(1280, 720)
	add_child(bg)
	# Overlays live on a CanvasLayer above the map (z-order fix:
	# a chapter switch rebuilds the scroll content and must never
	# draw over Settings/Credits/Celebration/Chapter-Complete).
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 10
	add_child(_overlay_layer)
	var title := TTSimple.label("TRAP TOWER", 56, TTSimple.PURPLE)
	title.name = "Title"
	title.position = Vector2(0, 50)
	add_child(title)
	_chapter_label = TTSimple.label("CHAPTER 1", 32, TTSimple.PURPLE, false)
	_chapter_label.name = "ChapterLabel"
	_chapter_label.position = Vector2(0, 130)
	add_child(_chapter_label)
	_build_menu_row()
	_build_chapter_tabs()
	var loaded := TTLevelData.load_levels()
	if str(loaded.get("error", "")) != "":
		var err := TTSimple.label("Level data error", 28, TTSimple.PURPLE)
		err.position = Vector2(0, 200)
		add_child(err)
		_build_settings()
		return
	_levels = loaded["levels"]
	_total = _levels.size()
	var progress := TTProgress.load_progress()
	_highest = clampi(int(progress["highest_unlocked"]), 0, maxi(0, _total - 1))
	_completed = progress["completed"]
	# Lane F1: star/skin/bonus state, read once here from the save.
	_stars_count = (progress["stars_collected"] as Array).size()
	_selected_skin = str(progress.get("selected_skin", "default"))
	_bonus_completed = progress["bonus_completed"]
	_bonus_highest = int(progress["bonus_highest"])
	_doors_done = TTSkins.doors_completed(_completed, _levels)
	var bonus_loaded := TTLevelData.load_levels("res://data/bonus_levels.json")
	_bonus_levels = [] if str(bonus_loaded.get("error", "")) != "" else bonus_loaded["levels"]
	# Lane F2: nightmare unlock is computed from the save (all 165
	# complete) and persisted the first time it is met; the DAILY /
	# NIGHTMARE entries are re-filled with the real state now.
	TTNightmare.refresh_unlock()
	_nightmare_unlocked = TTNightmare.is_unlocked(progress)
	_nightmare_armed = TTState.nightmare_armed and _nightmare_unlocked
	_refresh_mode_buttons()
	# Lane U4: the map opens on the chapter holding the current door
	# (the door `highest_unlocked` sits in — never stored).
	_chapter = TTFeatures.chapter_of_door(TTDoorMap.door_of(_highest))
	_refresh_chapter_tabs()
	# Star count, top-right, plain purple text.
	_stars_label = TTSimple.label("STARS " + str(_stars_count) + "/165", 20,
			TTSimple.PURPLE, true, HORIZONTAL_ALIGNMENT_RIGHT, 280.0)
	_stars_label.position = Vector2(976, 24)
	add_child(_stars_label)
	# Lane U4 (M2): skull n/5 for the viewed chapter, under STARS.
	_skull_counter = SkullCounter.new()
	_skull_counter.position = Vector2(976, 52)
	_skull_counter.size = Vector2(280, 28)
	_skull_counter.text_col = TTSimple.PURPLE
	add_child(_skull_counter)
	_refresh_skull_counter()
	# Best time, top-left, plain purple text.
	_best_label = TTSimple.label("Best --:--", 20, TTSimple.PURPLE, true,
			HORIZONTAL_ALIGNMENT_LEFT, 300.0)
	var _fastest: Dictionary = TTFeatures.fastest_level(progress)
	if not _fastest.is_empty():
		_best_label.text = "Best " + TTFeatures.format_time(float(_fastest.get("time", 0.0)))
	_best_label.position = Vector2(24, 24)
	add_child(_best_label)
	# Unlock derives from highest_unlocked (index), never completed.
	_build_map()
	_build_settings()
	_build_picker()
	_build_skin_picker()
	_build_bonus_picker()
	_build_achievements()
	_build_stats()
	_build_daily_overlay()
	_build_nightmare_overlay()
	_build_credits()
	_build_celebration()
	_build_speedrun_overlay()
	_build_chapter_complete()
	_scroll_to_current()
	_maybe_open_return_door()
	# Original wipe reveal on entering the map (above overlays).
	_wipe = TTWipe.new()
	_overlay_layer.add_child(_wipe)
	_wipe.reveal()
	# Opening-screen menu entry: open its existing overlay.
	_open_pending_menu()
	# Lane U5: end screens (M7/M9) are checked last, in the same
	# frame as the _maybe_open_return_door call above — its 2-frame
	# await has not resumed yet, so stashing return_door inside the
	# check still suppresses the auto-picker.
	_check_end_game_screens()
	# Lane U4 (M5): the chapter wipe (left/right panels) is built
	# once and reused for every chapter switch.
	_chapter_wipe = ChapterWipe.new()
	_overlay_layer.add_child(_chapter_wipe)


# Plain text menu row at the bottom — the same entries as the
# opening screen, wired to the same existing overlays/handlers.
func _build_menu_row() -> void:
	var entries := [
		["DAILY", "daily"], ["NIGHTMARE", "nightmare"],
		["SKINS", "skins"], ["TROPHIES", "trophies"],
		["STATS", "stats"], ["SPEEDRUN", "speedrun"],
		["SETTINGS", "settings"],
	]
	var gap := 36.0
	var widths: Array = []
	var total := gap * float(entries.size() - 1)
	for entry in entries:
		var w := TTSimple.text_width(str(entry[0]), 20)
		widths.append(w)
		total += w
	var x := 640.0 - total * 0.5
	for i in range(entries.size()):
		var key := str(entries[i][1])
		var b := TTSimple.PlainButton.new()
		b.name = "Menu_" + key
		b.text = str(entries[i][0])
		b.font_size = 20
		b.text_col = TTSimple.PURPLE
		b.position = Vector2(x - 8.0, 672)
		b.size = Vector2(float(widths[i]) + 16.0, 40)
		match key:
			"daily":
				_daily_btn = b
				b.pressed.connect(open_daily)
			"nightmare":
				_nightmare_btn = b
				b.pressed.connect(_on_nightmare_button)
			"skins":
				b.pressed.connect(open_skin_picker)
			"trophies":
				b.pressed.connect(open_achievements)
			"stats":
				b.pressed.connect(open_stats)
			"speedrun":
				b.pressed.connect(open_speedrun)
			"settings":
				b.pressed.connect(open_settings)
		add_child(b)
		x += float(widths[i]) + gap


# Consume TTState.pending_menu (set by the opening screen): open
# the matching existing overlay exactly as its menu entry would.
func _open_pending_menu() -> void:
	var menu := TTState.pending_menu
	TTState.pending_menu = ""
	match menu:
		"daily":
			open_daily()
		"nightmare":
			# Opening entry opens the overlay (locked or unlocked),
			# like every sibling entry: no silent arm/disarm, and
			# the visible overlay defers the end-game screens /
			# return picker to the next plain map entry. The
			# map-row entry keeps its pre-existing toggle.
			open_nightmare_overlay()
		"skins":
			open_skin_picker()
		"trophies":
			open_achievements()
		"stats":
			open_stats()
		"speedrun":
			open_speedrun()
		"settings":
			open_settings()

func _build_map() -> void:
	# Simple chapter select: ONE chapter's white arch doors on a
	# ground line (Chapter 3 matches the mockup exactly: three
	# big doors 31/32/33 with names, hero at the current door;
	# Chapters 1/2 use the same system as a two-row grid scaled
	# to 16/14 doors). All 33 doors stay reachable — the tabs
	# switch the view. Unlock derivation (highest_unlocked) is
	# unchanged. The bonus door (34th) sits at the end of the
	# Chapter 3 ground line. Called once in _ready and again on
	# every chapter switch; overlays live on _overlay_layer, so
	# rebuilding the scroll content can never cover them.
	var doors: Array = TTFeatures.chapter_doors(_chapter)
	if _chapter_label != null:
		_chapter_label.text = "CHAPTER " + str(_chapter)
	var scroll_index := -1
	if _scroll != null:
		scroll_index = _scroll.get_index()
		remove_child(_scroll)
		_scroll.queue_free()
		_scroll = null
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2.ZERO
	_scroll.size = Vector2(1280, 720)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The scroll fills the screen but must never block the header
	# controls (menu row, chapter tabs) added before it; the door
	# nodes inside still receive their taps.
	_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scroll)
	if scroll_index >= 0:
		move_child(_scroll, scroll_index)
	var content := Control.new()
	content.custom_minimum_size = Vector2(1280, 720)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(content)

	# Door geometry per chapter: Array of Rect2 (x, y, w, h) with
	# the door's feet on the ground line (y + h).
	var rects: Array = []
	var ground_lines: Array = []
	var bonus_rect := Rect2()
	if _chapter == 3:
		for i in range(doors.size()):
			var cx := 400.0 + float(i) * 240.0
			rects.append(Rect2(cx - 65.0, 310.0, 130.0, 210.0))
		bonus_rect = Rect2(1120.0 - 42.0, 384.0, 84.0, 136.0)
		ground_lines.append(Vector3(240.0, 1180.0, 520.0))
	else:
		var per_row := 8 if _chapter == 1 else 7
		var step := 143.0 if _chapter == 1 else 157.0
		var x0 := 140.0 if _chapter == 1 else 170.0
		for li in range(doors.size()):
			var row := li / per_row
			var col := li % per_row
			var cx := x0 + float(col) * step
			var feet := 400.0 if row == 0 else 600.0
			rects.append(Rect2(cx - 48.0, feet - 150.0, 96.0, 150.0))
		ground_lines.append(Vector3(60.0, 1220.0, 400.0))
		ground_lines.append(Vector3(60.0, 1220.0, 600.0))

	var current_door := TTDoorMap.door_of(_highest)
	var current_li := doors.find(current_door)
	var art := ChapterArt.new()
	art.ground_lines = ground_lines
	if current_li >= 0:
		var r: Rect2 = rects[current_li]
		art.hero_cx = r.position.x - 60.0 if _chapter == 3 else r.position.x - 30.0
		art.hero_feet_y = r.position.y + r.size.y
		art.hero_h = 80.0 if _chapter == 3 else 64.0
	content.add_child(art)

	var door_names := {31: "SECRET STARTUP", 32: "HIDDEN KEYS", 33: "KEY LOCATIONS"}
	for li in range(doors.size()):
		var door: int = doors[li]
		var first := TTDoorMap.door_first_index(door)
		var btn := DoorNode.new()
		btn.door = door
		btn.locked = first > _highest
		btn.current = door == current_door
		# Done only when ALL this door's stage IDs are completed —
		# never derived from highest_unlocked.
		btn.done = true
		for idx in TTDoorMap.door_levels(door):
			if not _completed.has(str(_levels[idx].get("id", ""))):
				btn.done = false
				break
		btn.position = rects[li].position
		btn.size = rects[li].size
		btn.pressed.connect(_on_door_pressed.bind(door))
		content.add_child(btn)
		if door_names.has(door):
			var name_lab := TTSimple.label(str(door_names[door]), 22,
					TTSimple.PURPLE, true, HORIZONTAL_ALIGNMENT_CENTER, 240.0)
			name_lab.position = Vector2(rects[li].position.x + 65.0 - 120.0, 544.0)
			content.add_child(name_lab)
	if _chapter == 3:
		# Bonus door (34th): locked until 50 stars; done when all
		# 5 bonus stages are done.
		var bonus_btn := BonusDoorNode.new()
		bonus_btn.locked = not TTSkins.bonus_unlocked(_stars_count)
		bonus_btn.current = false
		bonus_btn.done = not _bonus_levels.is_empty()
		for idx in range(_bonus_levels.size()):
			if not _bonus_completed.has(str(_bonus_levels[idx].get("id", ""))):
				bonus_btn.done = false
				break
		bonus_btn.position = bonus_rect.position
		bonus_btn.size = bonus_rect.size
		bonus_btn.pressed.connect(_on_bonus_door_pressed)
		content.add_child(bonus_btn)
		var bonus_lab := TTSimple.label("BONUS", 18, TTSimple.PURPLE, true,
				HORIZONTAL_ALIGNMENT_CENTER, 160.0)
		bonus_lab.position = Vector2(1120.0 - 80.0, 544.0)
		content.add_child(bonus_lab)
	_prompt_label = null


func _scroll_to_current() -> void:
	# The simple chapter view fits one screen (no scrolling); kept
	# as a settle-frame no-op for the return-flow callers.
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.scroll_vertical = 0


# The prompt under the current door was part of the old island
# map; the simple design marks the current door with the hero.
func prompt_label_text() -> String:
	return ""

# P-EW-8 / P-EW-14: same mobile-OS touch split as game.gd —
# Android/iOS = touch, anything else = keys. (See game.gd:
# DisplayServer.is_touchscreen_available() returns true under
# Xvfb, so it cannot make this split.)
static func _is_touch_device() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios")


# --- Lane U4: chapters (M5) + map skull counter (M2) ---------------

func _build_chapter_tabs() -> void:
	# Plain text tabs centred above the menu row (mockup: CH 1
	# CH 2 CH 3 at the bottom); selected tab is underlined.
	_chapter_tabs = []
	var labels: Array[String] = ["CH 1", "CH 2", "CH 3"]
	var gap := 64.0
	var widths: Array = []
	var total := gap * 2.0
	for lab in labels:
		var w := TTSimple.text_width(lab, 28)
		widths.append(w)
		total += w
	var x := 640.0 - total * 0.5
	for i in range(3):
		var b := TTSimple.PlainButton.new()
		b.name = "ChapterTab" + str(i + 1)
		b.text = labels[i]
		b.font_size = 28
		b.text_col = TTSimple.PURPLE
		b.position = Vector2(x - 10.0, 618)
		b.size = Vector2(float(widths[i]) + 20.0, 46)
		b.pressed.connect(_on_chapter_tab.bind(i + 1))
		add_child(b)
		_chapter_tabs.append({"button": b, "chapter": i + 1})
		x += float(widths[i]) + gap
	_refresh_chapter_tabs()


func _refresh_chapter_tabs() -> void:
	for entry in _chapter_tabs:
		var b: TTSimple.PlainButton = entry["button"]
		b.underline = int(entry["chapter"]) == _chapter
		b.text_col = TTSimple.PURPLE
		b.queue_redraw()



func _on_chapter_tab(chapter: int) -> void:
	if chapter == _chapter or _chapter_switching:
		return
	await _switch_chapter(chapter, true)


func _switch_chapter(chapter: int, animate: bool = true) -> void:
	if chapter == _chapter or _chapter_switching:
		return
	_chapter_switching = true
	if animate and _chapter_wipe != null:
		# The wipe wears the TARGET chapter's trap colour.
		var ch_pal: Dictionary = TTuning.palette(_tuning, TTFeatures.chapter_palette(chapter))
		_chapter_wipe.set_colors(TTuning.col(str(ch_pal.get("trap", "#2B0A8A"))))
		await _chapter_wipe.cover()
		_apply_chapter(chapter)
		if _chapter_wipe != null and is_instance_valid(_chapter_wipe):
			await _chapter_wipe.reveal()
	else:
		_apply_chapter(chapter)
	_chapter_switching = false


func _apply_chapter(chapter: int) -> void:
	_chapter = clampi(chapter, 1, TTFeatures.chapter_count())
	_build_map()
	_refresh_chapter_tabs()
	_refresh_skull_counter()
	_scroll_to_current()


func _refresh_skull_counter() -> void:
	if _skull_counter == null:
		return
	var data := TTProgress.load_progress()
	_skull_counter.set_keys(
		TTFeatures.chapter_keys_collected(data, _chapter),
		TTFeatures.chapter_keys_total(_chapter))


# Simple-system colours for the two stock controls (music
# slider, trophies scrollbar) so no default grey theme shows.
# Same control size/position/hit area; only theme overrides.
func _disc_texture(col: Color) -> ImageTexture:
	var img := Image.create(28, 28, false, Image.FORMAT_RGBA8)
	for y in range(28):
		for x in range(28):
			var d := Vector2(float(x) - 13.5, float(y) - 13.5).length()
			if d <= 12.5:
				img.set_pixel(x, y, col)
			elif d <= 13.5:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, 0.5))
	return ImageTexture.create_from_image(img)


func _flat_box(col: Color, radius: int, margin: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


func _style_music_slider() -> void:
	var track_col := Color(TTSimple.PURPLE.r, TTSimple.PURPLE.g,
			TTSimple.PURPLE.b, 0.35)
	_music_slider.add_theme_stylebox_override("slider",
			_flat_box(track_col, 6, 5.0))
	_music_slider.add_theme_stylebox_override("grabber_area",
			_flat_box(TTSimple.ORANGE, 6, 5.0))
	_music_slider.add_theme_stylebox_override("grabber_area_highlight",
			_flat_box(TTSimple.ORANGE, 6, 5.0))
	_music_slider.add_theme_icon_override("grabber",
			_disc_texture(TTSimple.PURPLE))
	_music_slider.add_theme_icon_override("grabber_highlight",
			_disc_texture(TTSimple.ORANGE))
	_music_slider.add_theme_icon_override("grabber_disabled",
			_disc_texture(track_col))


func _style_scrollbar(bar: ScrollBar) -> void:
	if bar == null:
		return
	var track_col := Color(TTSimple.PURPLE.r, TTSimple.PURPLE.g,
			TTSimple.PURPLE.b, 0.45)
	bar.add_theme_stylebox_override("scroll", _flat_box(track_col, 6, 4.0))
	bar.add_theme_stylebox_override("scroll_focus",
			_flat_box(track_col, 6, 4.0))
	bar.add_theme_stylebox_override("grabber",
			_flat_box(TTSimple.PURPLE, 6, 4.0))
	bar.add_theme_stylebox_override("grabber_highlight",
			_flat_box(TTSimple.ORANGE, 6, 4.0))
	bar.add_theme_stylebox_override("grabber_pressed",
			_flat_box(TTSimple.ORANGE, 6, 4.0))


func _build_settings() -> void:
	_settings = Control.new()
	_settings.position = Vector2.ZERO
	_settings.size = Vector2(1280, 720)
	_settings.visible = false
	_overlay_layer.add_child(_settings)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280, 720)
	_settings.add_child(dim)
	var panel := Panel.new()
	panel.position = Vector2(290, 160)
	panel.size = Vector2(700, 400)
	var sb := StyleBoxFlat.new()
	sb.bg_color = TTSimple.CREAM
	sb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	_settings.add_child(panel)
	_settings.add_child(_plain_label("SETTINGS", 40, Vector2(290, 182), 700.0))
	_settings.add_child(_plain_label("SOUND", 30, Vector2(340, 276), 200.0,
			HORIZONTAL_ALIGNMENT_LEFT))
	_sound_btn = _make_text_button("ON", Vector2(700, 262), Vector2(200, 64), 30, TTSimple.PURPLE, TTSimple.CREAM)
	_sound_btn.pressed.connect(_on_sound_toggle)
	_settings.add_child(_sound_btn)
	_settings.add_child(_plain_label("MUSIC", 30, Vector2(340, 366), 200.0,
			HORIZONTAL_ALIGNMENT_LEFT))
	_music_slider = HSlider.new()
	_music_slider.position = Vector2(520, 362)
	_music_slider.size = Vector2(380, 48)
	_music_slider.min_value = 0.0
	_music_slider.max_value = 1.0
	_music_slider.step = 0.05
	_music_slider.value = TTAudio.get_music_volume()
	_music_slider.value_changed.connect(_on_music_changed)
	_style_music_slider()
	_settings.add_child(_music_slider)
	# Lane U5 (M12 secret door): a small white arch door inside
	# the panel's bottom-right corner (916, 492, 44x56 — inside
	# the 700x400 panel, clear of CLOSE at x530..750 and the
	# music slider at x520..900/y362..410). No label, no button
	# chrome: it reads as a little door in the panel corner, not
	# a menu item. Opens the existing bonus door (34th, 50
	# stars) when unlocked; while locked it stays shut with no
	# response.
	_secret_door = SecretDoorButton.new()
	_secret_door.name = "SecretDoor"
	_secret_door.position = Vector2(916, 492)
	_secret_door.size = Vector2(44, 56)
	_secret_door.pressed.connect(_on_secret_door_pressed)
	_settings.add_child(_secret_door)
	var close := _make_text_button("CLOSE", Vector2(530, 472), Vector2(220, 64), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_settings)
	_settings.add_child(close)


func open_settings() -> void:
	if _settings == null:
		return
	_sound_btn.text = "ON" if TTAudio.is_sound_enabled() else "OFF"
	_sound_btn.queue_redraw()
	_music_slider.value = TTAudio.get_music_volume()
	_settings.visible = true


func close_settings() -> void:
	if _settings != null:
		_settings.visible = false


func _on_sound_toggle() -> void:
	TTAudio.set_sound_enabled(not TTAudio.is_sound_enabled())
	_sound_btn.text = "ON" if TTAudio.is_sound_enabled() else "OFF"
	_sound_btn.queue_redraw()


func _on_music_changed(value: float) -> void:
	TTAudio.set_music_volume(value)


# Lane U5 (M12): the hidden settings door opens the bonus picker
# (same picker as the 34th door node) — but only while the bonus
# door is unlocked (50 stars). Locked: no response, the door stays
# shut (a hidden door that announced itself would not be hidden).
func _on_secret_door_pressed() -> void:
	if not TTSkins.bonus_unlocked(_stars_count):
		return
	close_settings()
	open_bonus_picker()


func _make_text_button(text: String, pos: Vector2, size: Vector2, font_size: int, fill: Color, font_col: Color) -> TTSimple.PlainButton:
	var b := TTSimple.PlainButton.new()
	b.text = text
	b.position = pos
	b.size = size
	b.font_size = font_size
	b.fill = fill
	b.text_col = font_col
	b.corner_radius = 14
	return b



func _build_picker() -> void:
	# Dismissible overlay over the VISIBLE map: dim background,
	# panel with close X; tapping outside the panel dismisses.
	# The dim is a transparent full-screen button UNDER the panel:
	# clicks on the panel (or its buttons) never reach it, clicks
	# anywhere else close the picker.
	_picker = Control.new()
	_picker.position = Vector2.ZERO
	_picker.size = Vector2(1280, 720)
	_picker.visible = false
	_overlay_layer.add_child(_picker)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280, 720)
	_picker.add_child(dim)
	var dim_btn := Button.new()
	dim_btn.position = Vector2.ZERO
	dim_btn.size = Vector2(1280, 720)
	dim_btn.flat = true
	dim_btn.text = ""
	var empty := StyleBoxEmpty.new()
	dim_btn.add_theme_stylebox_override("normal", empty)
	dim_btn.add_theme_stylebox_override("hover", empty)
	dim_btn.add_theme_stylebox_override("pressed", empty)
	dim_btn.add_theme_stylebox_override("focus", empty)
	dim_btn.pressed.connect(close_picker)
	_picker.add_child(dim_btn)
	var panel := Panel.new()
	panel.position = Vector2(290, 160)
	# Content-sized (O5 fix): title (182) + subtitle (248) + stage
	# buttons (330..426) + 24px bottom padding = bottom 450, so the
	# panel is 700x290 — no ~134px of empty peach below the buttons.
	# Stage buttons sit in ONE horizontal row, so the height is the
	# same for a 1-stage door and a 5-stage door; open_picker()
	# re-asserts it from the stage geometry every time it opens.
	panel.size = Vector2(700, 290)
	var sb := StyleBoxFlat.new()
	sb.bg_color = TTSimple.CREAM
	sb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	_picker.add_child(panel)
	_picker_panel = panel
	_picker_title = _plain_label("DOOR 1", 40, Vector2(290, 182), 700.0)
	_picker.add_child(_picker_title)
	# Obstacle type of this door, e.g. "SAW-RUNS": the same type for
	# all stages in the door, a different type for every other door.
	_picker_subtitle = _plain_label("", 26, Vector2(290, 248), 700.0)
	_picker.add_child(_picker_subtitle)
	_picker_stages = Control.new()
	_picker_stages.position = Vector2.ZERO
	_picker_stages.size = Vector2(1280, 720)
	_picker_stages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picker.add_child(_picker_stages)
	var close := _make_text_button("X", Vector2(920, 176), Vector2(56, 56), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_picker)
	_picker.add_child(close)


func open_picker(door: int) -> void:
	if _picker == null:
		return
	if door < 1 or door > TTDoorMap.door_count():
		return
	# Locked doors never open the picker (their tap is a no-op).
	if TTDoorMap.door_first_index(door) > _highest:
		return
	_picker_door = door
	_picker_title.text = "DOOR " + str(door)
	_picker_subtitle.text = TTDoorMap.door_template(door).to_upper()
	for child in _picker_stages.get_children():
		_picker_stages.remove_child(child)
		child.queue_free()
	var stages: Array = TTDoorMap.door_levels(door)
	var bw := 96.0
	var gap := 16.0
	var total_w := float(stages.size()) * bw + float(stages.size() - 1) * gap
	var x0 := 290.0 + (700.0 - total_w) * 0.5
	for i in range(stages.size()):
		var idx: int = stages[i]
		var trap := TTuning.col(str(TTuning.palette(_tuning, TTDoorMap.door_palette(door)).get("trap", "#2B0A8A")))
		var b := StageButton.new()
		b.level = idx
		b.locked = idx > _highest
		b.done = _completed.has(str(_levels[idx].get("id", "")))
		if b.locked:
			b.fill = trap.lerp(_bg_col, 0.45)
			b.number_col = _number_col_for(b.fill, true)
		elif b.done:
			b.fill = trap
			# Gold number only on dark fills; on light fills the
			# luminance-picked dark ink (gold on yellow is unreadable).
			if _number_col_for(b.fill, false) == Color.WHITE:
				b.number_col = Color.html("FFD23F")
			else:
				b.number_col = _number_col_for(b.fill, false)
		else:
			b.fill = trap
			b.number_col = _number_col_for(b.fill, false)
		b.position = Vector2(x0 + float(i) * (bw + gap), 330)
		b.size = Vector2(bw, 96)
		b.pressed.connect(_on_stage_pressed.bind(idx))
		_picker_stages.add_child(b)
	if _picker_panel != null:
		# Content-sized every open (O5): stage buttons end at
		# y=426; panel bottom = 426 + 24px padding = 450.
		_picker_panel.size = Vector2(700, 450.0 - 160.0)
	# No auto-select/highlight of the next stage, no NEXT button:
	# the player picks a stage, or dismisses the picker.
	_picker.visible = true


func close_picker() -> void:
	if _picker != null:
		_picker.visible = false
	_picker_door = 0


# --- Lane U4: chapter-complete end screen (M8) --------------------
# Original humour text (own wording — NOT the official's "YOU
# ESCAPED" line) + the player's death count FOR THAT CHAPTER
# (chapter_deaths). Same dismissible overlay pattern as the picker
# (dim + panel + CLOSE). Order pinned (N4): after L165 this M8
# screen (Ch.3) shows FIRST; closing it sets
# TTState.pending_credits so Lane U5's end-credits open after it.

func _build_chapter_complete() -> void:
	_m8 = Control.new()
	_m8.position = Vector2.ZERO
	_m8.size = Vector2(1280, 720)
	_m8.visible = false
	_overlay_layer.add_child(_m8)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280, 720)
	_m8.add_child(dim)
	var panel := Panel.new()
	panel.position = Vector2(290, 90)
	panel.size = Vector2(700, 540)
	var sb := StyleBoxFlat.new()
	sb.bg_color = TTSimple.CREAM
	sb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	_m8.add_child(panel)
	_m8_title = _plain_label("CHAPTER 1 COMPLETE!", 40, Vector2(290, 112), 700.0)
	_m8.add_child(_m8_title)
	_m8_sub = _plain_label("", 26, Vector2(290, 172), 700.0)
	_m8.add_child(_m8_sub)
	_m8_line1 = _plain_label("", 28, Vector2(290, 232), 700.0)
	_m8.add_child(_m8_line1)
	_m8_line2 = _plain_label("", 28, Vector2(290, 282), 700.0)
	_m8.add_child(_m8_line2)
	_m8_deaths = _plain_label("", 22, Vector2(290, 342), 700.0)
	_m8.add_child(_m8_deaths)
	_m8_closer = _plain_label("", 28, Vector2(290, 402), 700.0)
	_m8.add_child(_m8_closer)
	var close := _make_text_button("CLOSE", Vector2(530, 556), Vector2(220, 56), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(_on_chapter_complete_close)
	_m8.add_child(close)


func open_chapter_complete(chapter: int) -> void:
	if _m8 == null:
		return
	_m8_chapter = clampi(chapter, 1, TTFeatures.chapter_count())
	var data := TTProgress.load_progress()
	var deaths := TTFeatures.chapter_deaths(data, _m8_chapter)
	_m8_title.text = "CHAPTER " + str(_m8_chapter) + " COMPLETE!"
	# Chapter 3's UI label is honestly "CHAPTER 3 - CONTINUATION"
	# (a design label, NOT an official playlist chapter — N3).
	_m8_sub.text = "CHAPTER 3 - CONTINUATION" if _m8_chapter == 3 else ""
	match _m8_chapter:
		1:
			_m8_line1.text = "YOU SURVIVED EVERY TRAP."
			_m8_line2.text = "THE TOWER IS BUILDING MORE."
			_m8_closer.text = "HA! IT COUNTED EVERY ONE."
		2:
			_m8_line1.text = "TWO CHAPTERS DOWN. THE TOWER"
			_m8_line2.text = "IS RUNNING OUT OF TRICKS."
			_m8_closer.text = "OR IS IT? ONE LEFT. HA!"
		_:
			_m8_line1.text = "YOU BEAT THE WHOLE TOWER!"
			_m8_line2.text = "THE DEVIL IS TAKING NOTES."
			_m8_closer.text = "FREE AT LAST. HA HA HA!"
	_m8_deaths.text = "YOU DIED " + str(deaths) + " TIMES IN CHAPTER " + str(_m8_chapter) + "."
	_m8.visible = true


func close_chapter_complete() -> void:
	if _m8 != null:
		_m8.visible = false


func _on_chapter_complete_close() -> void:
	var ch := _m8_chapter
	close_chapter_complete()
	_m8_chapter = 0
	if ch == 3:
		# N4: M8 (Ch.3 complete) FIRST, then M7 end-credits.
		# U5 HOOK: Lane U5's open_credits() consumes
		# TTState.pending_credits (set here, cleared there).
		TTState.pending_credits = true
		open_credits()
		return
	if _pending_return_door >= 1:
		var door := _pending_return_door
		_pending_return_door = -1
		# The win advanced highest_unlocked into the NEXT chapter;
		# go back to the played door's chapter (no wipe — the M8
		# overlay just covered the screen) and open its picker.
		_apply_chapter(TTFeatures.chapter_of_door(door))
		open_picker(door)


func _maybe_open_return_door() -> void:
	# Win/skip return: after the map's 2-frame scroll settle, reopen
	# the played door's picker on top of the map. The flag defaults
	# to -1, so a cold start never auto-opens; it is cleared on
	# consume so a later visit stays plain.
	await get_tree().process_frame
	await get_tree().process_frame
	var door := TTState.return_door
	TTState.return_door = -1
	# Lane U4 (M8): a chapter-complete win opens the M8 overlay
	# INSTEAD of the picker; the picker waits until the overlay
	# closes (the played door is stored in _pending_return_door).
	var ch := TTState.chapter_complete
	TTState.chapter_complete = 0
	# One overlay at a time: if an opening menu entry already
	# opened its overlay, defer the return picker / chapter-
	# complete screen to the next plain map entry (flags
	# restored, nothing lost) instead of stacking on top of it.
	if (door >= 1 or ch >= 1) and _menu_overlay_visible():
		TTState.return_door = door
		TTState.chapter_complete = ch
		return
	if ch >= 1:
		# Keep a door stashed by _check_end_game_screens (M7/M9):
		# its return_door was already consumed there, so door is -1
		# here and must NOT clobber the stash.
		if door >= 1:
			_pending_return_door = door
		open_chapter_complete(ch)
		return
	if door == 34:
		# Lane F1: bonus win/skip returns to the BONUS picker.
		open_bonus_picker()
	elif door >= 1:
		open_picker(door)


func _on_door_pressed(door: int) -> void:
	if door < 1 or door > TTDoorMap.door_count():
		return
	if TTDoorMap.door_first_index(door) > _highest:
		return
	open_picker(door)


func _on_stage_pressed(idx: int) -> void:
	if idx < 0 or idx >= _total or idx > _highest:
		return
	_start_level(idx)


func _start_level(idx: int) -> void:
	TTState.bonus = false
	TTState.daily = false
	TTState.daily_date = ""
	TTState.nightmare = _nightmare_armed
	TTState.speedrun_chapter = 0  # Lane U5 STUB (M4): a normal level never inherits a stale run flag.
	TTState.level_index = idx
	get_tree().paused = false
	# Original wipe covers the map -> level transition.
	if _wipe != null:
		await _wipe.cover()
	get_tree().change_scene_to_file("res://scenes/game.tscn")

# --- Lane F1: skin picker + bonus door picker -------------------------
# Both overlays mirror the door picker's dismissible pattern (dim
# background, panel, X close, tap-outside dismisses).

func _build_skin_picker() -> void:
	_skin_picker = Control.new()
	_skin_picker.position = Vector2.ZERO
	_skin_picker.size = Vector2(1280, 720)
	_skin_picker.visible = false
	_overlay_layer.add_child(_skin_picker)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280, 720)
	_skin_picker.add_child(dim)
	var dim_btn := Button.new()
	dim_btn.position = Vector2.ZERO
	dim_btn.size = Vector2(1280, 720)
	dim_btn.flat = true
	dim_btn.text = ""
	var empty := StyleBoxEmpty.new()
	dim_btn.add_theme_stylebox_override("normal", empty)
	dim_btn.add_theme_stylebox_override("hover", empty)
	dim_btn.add_theme_stylebox_override("pressed", empty)
	dim_btn.add_theme_stylebox_override("focus", empty)
	dim_btn.pressed.connect(close_skin_picker)
	_skin_picker.add_child(dim_btn)
	var panel := Panel.new()
	panel.position = Vector2(290, 140)
	panel.size = Vector2(700, 440)
	var sb := StyleBoxFlat.new()
	sb.bg_color = TTSimple.CREAM
	sb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	_skin_picker.add_child(panel)
	_skin_picker.add_child(_plain_label("SKINS", 40, Vector2(290, 162), 700.0))
	_skin_picker.add_child(_plain_label("HERO LOOK - VISUAL ONLY", 26,
			Vector2(290, 228), 700.0))
	_skin_rows = []
	for i in range(TTSkins.SKINS.size()):
		var skin: Dictionary = TTSkins.SKINS[i]
		var col := i % 3
		var row := i / 3
		var b := TTSimple.PlainButton.new()
		b.text = str(skin["name"])
		b.position = Vector2(330 + col * 210, 280 + row * 110)
		b.size = Vector2(200, 64)
		b.font_size = 26
		b.corner_radius = 14
		b.pressed.connect(_on_skin_pressed.bind(str(skin["id"])))
		_skin_picker.add_child(b)
		var lab := _plain_label("", 20, Vector2(330 + col * 210, 350 + row * 110), 200.0)
		_skin_picker.add_child(lab)
		_skin_rows.append({"button": b, "label": lab, "skin": skin})
	var close := _make_text_button("CLOSE", Vector2(530, 500), Vector2(220, 64), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_skin_picker)
	_skin_picker.add_child(close)


func open_skin_picker() -> void:
	if _skin_picker == null:
		return
	_fill_skin_picker()
	_skin_picker.visible = true


func close_skin_picker() -> void:
	if _skin_picker != null:
		_skin_picker.visible = false


func _fill_skin_picker() -> void:
	# Live numbers every open: doors/stars may have changed since
	# the map was built (a win returns here with fresh progress) —
	# so completed IDs are re-read from the save too, not just the
	# star/skin fields.
	var progress := TTProgress.load_progress()
	_completed = progress["completed"]
	_stars_count = (progress["stars_collected"] as Array).size()
	_selected_skin = str(progress.get("selected_skin", "default"))
	_doors_done = TTSkins.doors_completed(_completed, _levels)
	for entry in _skin_rows:
		var skin: Dictionary = entry["skin"]
		var b: TTSimple.PlainButton = entry["button"]
		var lab: Label = entry["label"]
		var body := TTuning.col(str(skin.get("body", "#000000")))
		var unlocked := TTSkins.is_unlocked(skin, _doors_done, _stars_count)
		var selected := str(skin["id"]) == _selected_skin
		if selected:
			b.fill = body
			lab.text = "SELECTED"
		elif unlocked:
			b.fill = body
			lab.text = "TAP TO USE"
		else:
			# Locked: show only the short requirement ("5 DOORS",
			# "25 STARS" ...). Longer strings overflow the 200px
			# cell and collide with the neighbours.
			b.fill = body.lerp(_bg_col.lightened(0.45), 0.6)
			lab.text = str(skin.get("rule", ""))
		# Light fills (GOLD, GHOST, FROST) need dark ink; dark
		# fills need white ink — same luminance rule as the map.
		var lum := 0.2126 * b.fill.r + 0.7152 * b.fill.g + 0.0722 * b.fill.b
		b.text_col = Color(0.10, 0.04, 0.35) if lum > 0.50 else Color.WHITE
		b.queue_redraw()


func _on_skin_pressed(skin_id: String) -> void:
	var skin := TTSkins.skin_by_id(skin_id)
	if not TTSkins.is_unlocked(skin, _doors_done, _stars_count):
		return
	TTProgress.set_skin(skin_id)
	_selected_skin = skin_id
	_fill_skin_picker()


func _build_bonus_picker() -> void:
	_bonus_picker = Control.new()
	_bonus_picker.position = Vector2.ZERO
	_bonus_picker.size = Vector2(1280, 720)
	_bonus_picker.visible = false
	_overlay_layer.add_child(_bonus_picker)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280, 720)
	_bonus_picker.add_child(dim)
	var dim_btn := Button.new()
	dim_btn.position = Vector2.ZERO
	dim_btn.size = Vector2(1280, 720)
	dim_btn.flat = true
	dim_btn.text = ""
	var empty := StyleBoxEmpty.new()
	dim_btn.add_theme_stylebox_override("normal", empty)
	dim_btn.add_theme_stylebox_override("hover", empty)
	dim_btn.add_theme_stylebox_override("pressed", empty)
	dim_btn.add_theme_stylebox_override("focus", empty)
	dim_btn.pressed.connect(close_bonus_picker)
	_bonus_picker.add_child(dim_btn)
	var panel := Panel.new()
	panel.position = Vector2(290, 160)
	panel.size = Vector2(700, 290)
	var sb := StyleBoxFlat.new()
	sb.bg_color = TTSimple.CREAM
	sb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	_bonus_picker.add_child(panel)
	_bonus_picker_panel = panel
	_bonus_picker_title = _plain_label("BONUS DOOR", 40, Vector2(290, 182), 700.0)
	_bonus_picker.add_child(_bonus_picker_title)
	_bonus_picker_subtitle = _plain_label("STAR HUNT", 26, Vector2(290, 248), 700.0)
	_bonus_picker.add_child(_bonus_picker_subtitle)
	_bonus_picker_stages = Control.new()
	_bonus_picker_stages.position = Vector2.ZERO
	_bonus_picker_stages.size = Vector2(1280, 720)
	_bonus_picker_stages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bonus_picker.add_child(_bonus_picker_stages)
	var close := _make_text_button("X", Vector2(920, 176), Vector2(56, 56), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_bonus_picker)
	_bonus_picker.add_child(close)


func open_bonus_picker() -> void:
	if _bonus_picker == null or _bonus_levels.is_empty():
		return
	# Locked bonus doors never open the picker (their tap is a no-op).
	if not TTSkins.bonus_unlocked(_stars_count):
		return
	_bonus_picker_title.text = "BONUS DOOR"
	_bonus_picker_subtitle.text = "STAR HUNT - " + str(_stars_count) + " STARS"
	for child in _bonus_picker_stages.get_children():
		_bonus_picker_stages.remove_child(child)
		child.queue_free()
	var trap := Color.html("FFD23F")
	var bw := 96.0
	var gap := 16.0
	var total_w := float(_bonus_levels.size()) * bw + float(_bonus_levels.size() - 1) * gap
	var x0 := 290.0 + (700.0 - total_w) * 0.5
	for i in range(_bonus_levels.size()):
		var b := StageButton.new()
		b.level = i
		b.locked = i > _bonus_highest
		b.done = _bonus_completed.has(str(_bonus_levels[i].get("id", "")))
		if b.locked:
			b.fill = trap.lerp(_bg_col, 0.45)
			b.number_col = _number_col_for(b.fill, true)
		else:
			b.fill = trap
			b.number_col = Color(0.10, 0.04, 0.35)
		b.position = Vector2(x0 + float(i) * (bw + gap), 330)
		b.size = Vector2(bw, 96)
		b.pressed.connect(_on_bonus_stage_pressed.bind(i))
		_bonus_picker_stages.add_child(b)
	if _bonus_picker_panel != null:
		_bonus_picker_panel.size = Vector2(700, 450.0 - 160.0)
	_bonus_picker.visible = true


func close_bonus_picker() -> void:
	if _bonus_picker != null:
		_bonus_picker.visible = false


func _on_bonus_door_pressed() -> void:
	if not TTSkins.bonus_unlocked(_stars_count):
		return
	open_bonus_picker()


func _on_bonus_stage_pressed(idx: int) -> void:
	if idx < 0 or idx >= _bonus_levels.size() or idx > _bonus_highest:
		return
	_start_bonus_level(idx)


func _start_bonus_level(idx: int) -> void:
	TTState.bonus = true
	TTState.daily = false
	TTState.daily_date = ""
	TTState.speedrun_chapter = 0  # Lane U5 STUB (M4): see _start_level.
	TTState.nightmare = false
	TTState.level_index = idx
	get_tree().paused = false
	# Original wipe covers the map -> level transition.
	if _wipe != null:
		await _wipe.cover()
	get_tree().change_scene_to_file("res://scenes/game.tscn")

# --- Lane F3: achievements + stats screens ---------------------------

func _overlay_shell(title_text: String) -> Dictionary:
	# Shared dim + cream panel + plain title + CLOSE for the F3
	# screens. Panel (290, 90) 700x540; title at y 104; content
	# 170..530; CLOSE at (530, 556) 220x56. Returns
	# {"root": Control, "panel": Panel} — the caller adds its own
	# content + close. Root lives on the overlay CanvasLayer.
	var root := Control.new()
	root.position = Vector2.ZERO
	root.size = Vector2(1280, 720)
	root.visible = false
	_overlay_layer.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280, 720)
	root.add_child(dim)
	var panel := Panel.new()
	panel.position = Vector2(290, 90)
	panel.size = Vector2(700, 540)
	var sb := StyleBoxFlat.new()
	sb.bg_color = TTSimple.CREAM
	sb.set_corner_radius_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)
	var title := TTSimple.label(title_text, 40, TTSimple.PURPLE, true,
			HORIZONTAL_ALIGNMENT_CENTER, 700.0)
	title.position = Vector2(290, 104)
	root.add_child(title)
	return {"root": root, "panel": panel}


func _build_achievements() -> void:
	var shell := _overlay_shell("TROPHIES")
	_achievements = shell["root"]
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(320, 170)
	scroll.size = Vector2(640, 360)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_style_scrollbar(scroll.get_v_scroll_bar())
	_achievements.add_child(scroll)
	_ach_list = Control.new()
	_ach_list.custom_minimum_size = Vector2(640, float(TTFeatures.ACHIEVEMENTS.size() * 70))
	_ach_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(_ach_list)
	var close := _make_text_button("CLOSE", Vector2(530, 556), Vector2(220, 56), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_achievements)
	_achievements.add_child(close)


func open_achievements() -> void:
	if _achievements == null:
		return
	_fill_achievements()
	_achievements.visible = true


func close_achievements() -> void:
	if _achievements != null:
		_achievements.visible = false


func _fill_achievements() -> void:
	for child in _ach_list.get_children():
		_ach_list.remove_child(child)
		child.queue_free()
	var data := TTProgress.load_progress()
	var unlocked: Array = data.get("achievements_unlocked", [])
	var y := 0.0
	for a in TTFeatures.ACHIEVEMENTS:
		var ach_id := str(a["id"])
		var done := unlocked.has(ach_id)
		var row := Panel.new()
		row.position = Vector2(0, y)
		row.size = Vector2(640, 62)
		var rsb := StyleBoxFlat.new()
		if done:
			rsb.bg_color = Color(TTSimple.ORANGE.r, TTSimple.ORANGE.g, TTSimple.ORANGE.b, 0.30)
		else:
			rsb.bg_color = Color(0, 0, 0, 0.08)
		rsb.set_corner_radius_all(10)
		row.add_theme_stylebox_override("panel", rsb)
		_ach_list.add_child(row)
		row.add_child(_plain_label(str(a["title"]), 26, Vector2(16, 8), 460.0,
				HORIZONTAL_ALIGNMENT_LEFT,
				TTSimple.PURPLE if done else Color(0.35, 0.30, 0.45)))
		row.add_child(_plain_label(str(a["desc"]), 20, Vector2(16, 36), 560.0,
				HORIZONTAL_ALIGNMENT_LEFT,
				TTSimple.PURPLE if done else Color(0.45, 0.40, 0.55), false))
		row.add_child(_plain_label("DONE" if done else "LOCKED", 24,
				Vector2(16, 8), 640.0 - 32.0, HORIZONTAL_ALIGNMENT_RIGHT,
				Color.html("B8860B") if done else Color(0.45, 0.40, 0.55)))
		y += 70.0


func _build_stats() -> void:
	var shell := _overlay_shell("STATS")
	_stats = shell["root"]
	_stats_list = Control.new()
	_stats_list.position = Vector2.ZERO
	_stats_list.size = Vector2(1280, 720)
	_stats_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats.add_child(_stats_list)
	var close := _make_text_button("CLOSE", Vector2(530, 556), Vector2(220, 56), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_stats)
	_stats.add_child(close)


func open_stats() -> void:
	if _stats == null:
		return
	_fill_stats()
	_stats.visible = true


func close_stats() -> void:
	if _stats != null:
		_stats.visible = false


func _fill_stats() -> void:
	for child in _stats_list.get_children():
		_stats_list.remove_child(child)
		child.queue_free()
	var data := TTProgress.load_progress()
	var rows := TTFeatures.stats_rows(data, TTProgress.ghost_count())
	var y := 170.0
	for r in rows:
		_stats_list.add_child(_plain_label(str(r["label"]), 26,
				Vector2(330, y), 420.0, HORIZONTAL_ALIGNMENT_LEFT))
		_stats_list.add_child(_plain_label(str(r["value"]), 26,
				Vector2(330, y), 620.0, HORIZONTAL_ALIGNMENT_RIGHT))
		y += 38.0


# --- Lane F2: daily challenge + nightmare mode ------------------------
# DAILY (second header row): opens an overlay with today's date, the
# completion + best time FOR THAT DAY, and PLAY. NIGHTMARE (same
# row): locked until all 165 levels are complete (faded purple
# text; tapping it opens an overlay stating the requirement +
# X/165 done); once unlocked the map-row entry toggles nightmare
# mode ON/OFF (purple pill when armed), while the opening entry
# opens the overlay showing the armed state with its own toggle.
# Door-picker stage taps then start nightmare runs when armed.

func _refresh_mode_buttons() -> void:
	if _daily_btn == null or _nightmare_btn == null:
		return
	var data := TTProgress.load_progress()
	var today := TTDaily.today_string()
	var rec: Dictionary = TTDaily.best_for(today, data)
	var done_today := bool(rec.get("completed", false))
	if done_today:
		_daily_btn.text = "DAILY DONE"
		_daily_btn.font_size = 16
	else:
		_daily_btn.text = "DAILY"
		_daily_btn.font_size = 20
	_daily_btn.queue_redraw()
	if not _nightmare_unlocked:
		# Locked: same plain purple text as its siblings and the
		# opening row, only faded (0.72 alpha stays purple over
		# orange, not brown-grey) so it still reads locked.
		_nightmare_btn.text = "NIGHTMARE"
		_nightmare_btn.font_size = 20
		_nightmare_btn.fill = Color(0, 0, 0, 0)
		_nightmare_btn.text_col = Color(TTSimple.PURPLE.r, TTSimple.PURPLE.g,
				TTSimple.PURPLE.b, 0.72)
	elif _nightmare_armed:
		_nightmare_btn.text = "NIGHTMARE ON"
		_nightmare_btn.font_size = 16
		_nightmare_btn.fill = TTSimple.PURPLE
		_nightmare_btn.text_col = TTSimple.CREAM
	else:
		_nightmare_btn.text = "NIGHTMARE"
		_nightmare_btn.font_size = 20
		_nightmare_btn.fill = Color(0, 0, 0, 0)
		_nightmare_btn.text_col = TTSimple.PURPLE
	_nightmare_btn.queue_redraw()



func _build_daily_overlay() -> void:
	var shell := _overlay_shell("DAILY CHALLENGE")
	_daily_overlay = shell["root"]
	_daily_date_label = _plain_label("", 28, Vector2(290, 190), 700.0)
	_daily_overlay.add_child(_daily_date_label)
	# Two status lines (line 1 + line 2), as before.
	_daily_status1_label = _plain_label("", 26, Vector2(290, 250), 700.0)
	_daily_overlay.add_child(_daily_status1_label)
	_daily_status2_label = _plain_label("", 26, Vector2(290, 300), 700.0)
	_daily_overlay.add_child(_daily_status2_label)
	var play := _make_text_button("PLAY", Vector2(530, 370), Vector2(220, 64), 30, TTSimple.PURPLE, TTSimple.CREAM)
	play.pressed.connect(_on_daily_play)
	_daily_overlay.add_child(play)
	var close := _make_text_button("CLOSE", Vector2(530, 460), Vector2(220, 64), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_daily)
	_daily_overlay.add_child(close)


func open_daily() -> void:
	if _daily_overlay == null:
		return
	var data := TTProgress.load_progress()
	var today := TTDaily.today_string()
	var rec: Dictionary = TTDaily.best_for(today, data)
	_daily_date_label.text = "TODAY " + today
	if bool(rec.get("completed", false)):
		_daily_status1_label.text = "DONE - BEST " + TTFeatures.format_time(float(rec.get("best_time", 0.0)))
		_daily_status2_label.text = ""
	else:
		_daily_status1_label.text = "NOT DONE YET"
		_daily_status2_label.text = "NEW LEVEL EVERY DAY"
	_daily_overlay.visible = true


func close_daily() -> void:
	if _daily_overlay != null:
		_daily_overlay.visible = false


func _on_daily_play() -> void:
	close_daily()
	_start_daily()


func _start_daily() -> void:
	TTState.bonus = false
	TTState.daily = true
	TTState.daily_date = TTDaily.today_string()
	TTState.nightmare = false
	TTState.speedrun_chapter = 0  # Lane U5 STUB (M4): see _start_level.
	TTState.level_index = 0
	get_tree().paused = false
	if _wipe != null:
		await _wipe.cover()
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _build_nightmare_overlay() -> void:
	var shell := _overlay_shell("NIGHTMARE")
	_nightmare_overlay = shell["root"]
	# Two status lines, as before.
	_nightmare_status1_label = _plain_label("", 26, Vector2(290, 240), 700.0)
	_nightmare_overlay.add_child(_nightmare_status1_label)
	_nightmare_status2_label = _plain_label("", 26, Vector2(290, 285), 700.0)
	_nightmare_overlay.add_child(_nightmare_status2_label)
	# Explicit toggle inside the overlay (unlocked only): the
	# opening entry shows the armed state here instead of
	# silently toggling it. Same plain button as CLOSE.
	_nightmare_toggle_btn = _make_text_button("TURN ON",
			Vector2(530, 350), Vector2(220, 64), 30,
			TTSimple.PURPLE, TTSimple.CREAM)
	_nightmare_toggle_btn.name = "NightmareToggle"
	_nightmare_toggle_btn.pressed.connect(_on_nightmare_overlay_toggle)
	_nightmare_overlay.add_child(_nightmare_toggle_btn)
	var close := _make_text_button("CLOSE", Vector2(530, 440), Vector2(220, 64), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_nightmare_overlay)
	_nightmare_overlay.add_child(close)


# Map-row entry: pre-existing toggle semantics stay (locked
# opens the overlay; unlocked arms/disarms with the pill).
func _on_nightmare_button() -> void:
	if not _nightmare_unlocked:
		open_nightmare_overlay()
		return
	_nightmare_armed = not _nightmare_armed
	TTState.nightmare_armed = _nightmare_armed
	_refresh_mode_buttons()


# Opening entry (and locked map-row): always opens the overlay,
# showing the locked progress or the armed state with an
# explicit toggle inside. Never changes the armed state itself,
# so the end-game screens / return picker defer exactly like
# SETTINGS and a double-tap lands on the overlay dim.
func open_nightmare_overlay() -> void:
	if _nightmare_overlay == null:
		return
	if not _nightmare_unlocked:
		var data := TTProgress.load_progress()
		var done := (data.get("completed", []) as Array).size()
		_nightmare_status1_label.text = "LOCKED - FINISH ALL 165 LEVELS"
		_nightmare_status2_label.text = "DONE " + str(done) + "/165"
		_nightmare_toggle_btn.visible = false
	else:
		_nightmare_status1_label.text = "NIGHTMARE IS ON" \
				if _nightmare_armed else "NIGHTMARE IS OFF"
		_nightmare_status2_label.text = "MIRRORED LEVELS - FASTER TRAPS"
		_nightmare_toggle_btn.text = "TURN OFF" \
				if _nightmare_armed else "TURN ON"
		_nightmare_toggle_btn.visible = true
		_nightmare_toggle_btn.queue_redraw()
	_nightmare_overlay.visible = true


func _on_nightmare_overlay_toggle() -> void:
	if not _nightmare_unlocked:
		return
	_nightmare_armed = not _nightmare_armed
	TTState.nightmare_armed = _nightmare_armed
	_refresh_mode_buttons()
	open_nightmare_overlay()


func close_nightmare_overlay() -> void:
	if _nightmare_overlay != null:
		_nightmare_overlay.visible = false


# --- Lane U5: end screens (M7 credits, M9 celebration) -------------
# Original art/text throughout; nothing is copied from the official.
# Credits wording is ours ("MADE BY AHMED" is the user's own credit
# line, shown once here). The celebration is the simple v2 screen:
# flat purple, cream TOWER CLEAR!, hero + white door.
func _build_credits() -> void:
	# M7 end-credits: the overlay shell (dim + cream panel +
	# plain title) with our own credit lines. CONTINUE marks the
	# credits seen (one-shot) and opens the return chain.
	var shell := _overlay_shell("THE END")
	_credits = shell["root"]
	var lines: Array = [
		["YOU FINISHED", 36, 190.0],
		["ALL 33 DOORS!", 36, 250.0],
		["ALL 165 LEVELS!", 36, 305.0],
		["THANKS FOR PLAYING", 28, 360.0],
		["TRAP TOWER", 36, 415.0],
		["MADE BY AHMED", 28, 470.0],
	]
	for entry in lines:
		_credits.add_child(_plain_label(str(entry[0]), int(entry[1]),
				Vector2(290, float(entry[2])), 700.0))
	var cont := _make_text_button("CONTINUE", Vector2(530, 556), Vector2(220, 56), 22, TTSimple.PURPLE, TTSimple.CREAM)
	cont.pressed.connect(close_credits)
	_credits.add_child(cont)


func open_credits() -> void:
	TTState.pending_credits = false
	if _credits != null:
		_credits.visible = true


func close_credits() -> void:
	if _credits != null:
		_credits.visible = false
	TTProgress.mark_credits_seen()
	_open_pending_return()


func _build_celebration() -> void:
	# Simple celebration (v2 mockup): flat purple, cream
	# TOWER CLEAR!, counts/kind line, cream hero + white door,
	# orange CONTINUE. Full-screen, on the overlay layer.
	_celebration = Control.new()
	_celebration.position = Vector2.ZERO
	_celebration.size = Vector2(1280, 720)
	_celebration.visible = false
	_overlay_layer.add_child(_celebration)
	var bg := ColorRect.new()
	bg.color = TTSimple.PURPLE
	bg.position = Vector2.ZERO
	bg.size = Vector2(1280, 720)
	_celebration.add_child(bg)
	var title := TTSimple.label("TOWER CLEAR!", 84, TTSimple.CREAM)
	title.position = Vector2(0, 170)
	# Same horizontal stretch as the opening/splash titles so
	# the width matches the mockup (602px -> ~698px, mock 699).
	title.pivot_offset = Vector2(640, 0)
	title.scale = Vector2(1.16, 1.0)
	_celebration.add_child(title)
	_celebration_kind_label = TTSimple.label("33 DOORS \u00b7 165 LEVELS", 34,
			TTSimple.CREAM, false)
	_celebration_kind_label.position = Vector2(0, 290)
	_celebration.add_child(_celebration_kind_label)
	_celebration_counts_label = TTSimple.label("33 DOORS \u00b7 165 LEVELS", 24,
			TTSimple.CREAM, false)
	_celebration_counts_label.position = Vector2(0, 344)
	_celebration_counts_label.visible = false
	_celebration.add_child(_celebration_counts_label)
	var art := TTSimple.SceneArt.new()
	art.show_ground = false
	art.show_spikes = false
	art.hero_cx = 560.0
	art.ground_y = 520.0
	art.hero_h = 100.0
	art.hero_col = TTSimple.CREAM
	art.door_cx = 720.0
	art.door_w = 80.0
	art.door_h = 140.0
	_celebration.add_child(art)
	var cont := TTSimple.PlainButton.new()
	cont.name = "ContinueButton"
	cont.text = "CONTINUE"
	cont.font_size = 32
	cont.text_col = TTSimple.PURPLE
	cont.fill = TTSimple.ORANGE
	cont.corner_radius = 14
	cont.position = Vector2(510, 576)
	cont.size = Vector2(260, 68)
	cont.pressed.connect(close_celebration)
	_celebration.add_child(cont)



# M9 open: kind is "keys" (all 12 chapter keys, PRIMARY) or "stars"
# (all 165 stars, FALLBACK). The screen names which one was achieved
# (N5) — the billboard line is set here, not hard-coded.
func open_celebration(kind: String) -> void:
	if _celebration == null:
		return
	_celebration_kind = kind
	if _celebration_kind_label != null:
		if kind == "keys":
			_celebration_kind_label.text = "ALL 12 KEYS!"
			_celebration_counts_label.visible = true
		else:
			_celebration_kind_label.text = "33 DOORS \u00b7 165 LEVELS"
			_celebration_counts_label.visible = false
	if _best_label != null:
		_best_label.visible = false
	_celebration.visible = true



func close_celebration() -> void:
	if _celebration != null:
		_celebration.visible = false
	if _best_label != null:
		_best_label.visible = true
	TTProgress.mark_celebration_seen(_celebration_kind)
	_celebration_kind = ""
	_open_pending_return()


# N4 PINNED order: M8 chapter-complete (Ch.3) FIRST, then M7 credits.
# Wired by the coordinator after U4 landed (23 Nov 2026): the final
# end screen opens M8 for Chapter 3; M8's close handler chains
# open_credits() via TTState.pending_credits (see
# _on_chapter_complete_close). M8's screen is open_chapter_complete.
func _show_final_end_screens() -> void:
	open_chapter_complete(3)


# Checked once at the end of _ready. M7 trigger: L165 completed +
# credits not yet seen (any map open — the win return AND a veteran
# player's first post-update open). M9 trigger: the N5 kind, when it
# differs from the already-celebrated one. An end screen stashes the
# return door and clears TTState so the auto-picker stays shut; the
# picker opens from _open_pending_return when the screen closes.
func _check_end_game_screens() -> void:
	# One overlay at a time: an opening menu entry (pending_menu)
	# already opened its overlay this entry, so the end-game
	# screen defers to the next plain map entry. The seen-flags
	# are untouched here, so the celebration is never lost.
	if _menu_overlay_visible():
		return
	var data := TTProgress.load_progress()
	var done: Array = data.get("completed", [])
	if done.has("L165") and not bool(data.get("credits_seen", false)):
		_pending_return_door = TTState.return_door
		TTState.return_door = -1
		_show_final_end_screens()
		return
	var kind := TTFeatures.celebration_kind(data)
	if kind != "" and str(data.get("celebration_seen", "")) != kind:
		_pending_return_door = TTState.return_door
		TTState.return_door = -1
		open_celebration(kind)


# After an end screen closes: a still-pending celebration fires
# first (so M7 credits are followed by M9 when both are owed), else
# the stashed return door's picker opens (34 = bonus picker).
func _open_pending_return() -> void:
	var data := TTProgress.load_progress()
	var kind := TTFeatures.celebration_kind(data)
	if kind != "" and str(data.get("celebration_seen", "")) != kind:
		open_celebration(kind)
		return
	var door := _pending_return_door
	_pending_return_door = -1
	if door == 34:
		open_bonus_picker()
	elif door >= 1:
		open_picker(door)


# --- Lane U5 (M4 speedrun) — APPLIED after U4 landed ---------------
# Everything below calls U4's chapter API. Applied by the coordinator
# after U4 landed, in this order: U5 applicable patches,
# U4 chapter API, then this stub. See M4-SPEEDRUN-STUB.md.

func _build_speedrun_overlay() -> void:
	# One row per chapter: name + best speedrun time. Rows are
	# re-filled with live save numbers on every open.
	var shell := _overlay_shell("SPEEDRUN")
	_speedrun_overlay = shell["root"]
	_speedrun_rows = []
	for ch in [1, 2, 3]:
		var y := 190.0 + float(ch - 1) * 110.0
		var b := _make_text_button("CHAPTER " + str(ch), Vector2(330, y), Vector2(280, 64), 26, TTSimple.ORANGE, TTSimple.PURPLE)
		b.pressed.connect(_on_speedrun_chapter.bind(ch))
		_speedrun_overlay.add_child(b)
		var lab := _plain_label("BEST --:--", 26, Vector2(640, y + 16), 300.0,
				HORIZONTAL_ALIGNMENT_RIGHT)
		_speedrun_overlay.add_child(lab)
		_speedrun_rows.append({"button": b, "label": lab, "chapter": ch})
	var close := _make_text_button("CLOSE", Vector2(530, 556), Vector2(220, 56), 30, TTSimple.PURPLE, TTSimple.CREAM)
	close.pressed.connect(close_speedrun)
	_speedrun_overlay.add_child(close)


func open_speedrun() -> void:
	if _speedrun_overlay == null:
		return
	_fill_speedrun()
	_speedrun_overlay.visible = true


func close_speedrun() -> void:
	if _speedrun_overlay != null:
		_speedrun_overlay.visible = false


func _fill_speedrun() -> void:
	var data := TTProgress.load_progress()
	for entry in _speedrun_rows:
		var ch := int(entry["chapter"])
		var lab: Label = entry["label"]
		# U4's API is chapter_label ("Chapter 3 - Continuation"
		# per N3 — hyphen, no em-dash).
		lab.text = "BEST " + TTFeatures.speedrun_best_label(data, ch)
		var b: TTSimple.PlainButton = entry["button"]
		b.text = str(TTFeatures.chapter_label(ch)).to_upper()
		# "CHAPTER 3 - CONTINUATION" overflows the 280px button at
		# 26; same button/hit area, smaller plain text.
		b.font_size = 19 if b.text.length() > 12 else 26
		b.queue_redraw()


func _on_speedrun_chapter(chapter: int) -> void:
	# Doors in order (U4's chapter_doors API).
	var doors: Array = TTFeatures.chapter_doors(chapter)
	if doors.is_empty():
		return
	# A locked chapter cannot start: its first door must be unlocked.
	if TTDoorMap.door_first_index(int(doors[0])) > _highest:
		return
	_start_speedrun(chapter)


func _start_speedrun(chapter: int) -> void:
	# Doors in order (U4's chapter_doors API).
	var doors: Array = TTFeatures.chapter_doors(chapter)
	if doors.is_empty():
		return
	close_speedrun()
	TTState.bonus = false
	TTState.daily = false
	TTState.daily_date = ""
	TTState.nightmare = false
	TTState.speedrun_chapter = chapter
	TTState.level_index = TTDoorMap.door_first_index(int(doors[0]))
	get_tree().paused = false
	if _wipe != null:
		await _wipe.cover()
	get_tree().change_scene_to_file("res://scenes/game.tscn")
