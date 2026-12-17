class_name TTSimple
extends RefCounted

# Simple design system (v2 package, user picked Opening + Icon B
# 16 Dec 2026): two flat colours from the game's own palette —
# orange field with purple, or purple field with cream — plain
# bold text, small black round-head hero, white arch door, spikes
# only where they say "trap". No gradients, no chips, no pixel
# lettering on these screens. Original art only; geometry mirrors
# the approved mockups (verification/opening-icon-design/v2-simple).

const ORANGE := Color(232.0 / 255.0, 135.0 / 255.0, 30.0 / 255.0)
const PURPLE := Color(43.0 / 255.0, 10.0 / 255.0, 138.0 / 255.0)
const CREAM := Color(1.0, 250.0 / 255.0, 224.0 / 255.0)
const WHITE := Color.WHITE
const BLACK := Color.BLACK
const TRACK := Color(90.0 / 255.0, 60.0 / 255.0, 180.0 / 255.0)

static var _bold_font: Font = null
static var _regular_font: Font = null


static func font(bold: bool) -> Font:
	if bold:
		if _bold_font == null:
			var fv := FontVariation.new()
			fv.base_font = ThemeDB.fallback_font
			fv.variation_embolden = 0.9
			_bold_font = fv
		return _bold_font
	if _regular_font == null:
		_regular_font = ThemeDB.fallback_font
	return _regular_font


static func text_width(text: String, size: int, bold: bool = true) -> float:
	return font(bold).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


# Plain label: position is the top-left of a full-width (or given
# width) box; text is drawn from the top of the box like the
# mockups' top-anchored text.
static func label(text: String, size: int, col: Color, bold: bool = true,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER,
		width: float = 1280.0) -> Label:
	var lab := Label.new()
	lab.text = text
	lab.horizontal_alignment = align
	lab.add_theme_font_override("font", font(bold))
	lab.add_theme_font_size_override("font_size", size)
	lab.add_theme_color_override("font_color", col)
	lab.size = Vector2(width, float(size) * 1.35)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lab


# Hero: plain round head, simple body (player.gd look). cx = centre
# x, feet_y = ground y, h = total height. Same proportions as the
# mockup drawing.
static func draw_hero(ci: CanvasItem, cx: float, feet_y: float, h: float, col: Color) -> void:
	var r := h * 0.16
	var head_cy := feet_y - h + r
	ci.draw_circle(Vector2(cx, head_cy), r, col)
	var w := maxf(4.0, h * 0.11)
	var neck := head_cy + r * 0.8
	var hip := feet_y - h * 0.42
	ci.draw_line(Vector2(cx, neck), Vector2(cx, hip), col, w, true)
	ci.draw_line(Vector2(cx, neck + h * 0.08), Vector2(cx - h * 0.22, neck + h * 0.30), col, w, true)
	ci.draw_line(Vector2(cx, neck + h * 0.08), Vector2(cx + h * 0.22, neck + h * 0.30), col, w, true)
	ci.draw_line(Vector2(cx, hip), Vector2(cx - h * 0.20, feet_y), col, w, true)
	ci.draw_line(Vector2(cx, hip), Vector2(cx + h * 0.20, feet_y), col, w, true)


# White arch door with a small knob. cx = centre x, feet_y = ground.
static func draw_door(ci: CanvasItem, cx: float, feet_y: float, w: float, h: float,
		col: Color = WHITE, knob: Color = PURPLE) -> void:
	# Single arch polygon (semicircle top + straight sides) so a
	# faded/locked door is one flat tone, never a double-drawn disc.
	var rad := w * 0.5
	var cy := feet_y - h + rad
	var pts := PackedVector2Array()
	pts.append(Vector2(cx - rad, feet_y))
	pts.append(Vector2(cx - rad, cy))
	for i in range(25):
		var a := PI + PI * float(i) / 24.0
		pts.append(Vector2(cx + cos(a) * rad, cy + sin(a) * rad))
	pts.append(Vector2(cx + rad, feet_y))
	ci.draw_colored_polygon(pts, col)
	ci.draw_circle(Vector2(cx + w * 0.22, feet_y - h * 0.45), maxf(3.0, w * 0.045), knob)


static func draw_spikes(ci: CanvasItem, x0: float, feet_y: float, n: int,
		w: float, h: float, col: Color) -> void:
	for i in range(n):
		var x := x0 + float(i) * w
		ci.draw_colored_polygon(PackedVector2Array([
			Vector2(x, feet_y), Vector2(x + w * 0.5, feet_y - h),
			Vector2(x + w, feet_y)]), col)


# One small scene on a ground line: hero -> spikes -> door.
class SceneArt extends Control:
	var ground_x0 := 440.0
	var ground_x1 := 840.0
	var ground_y := 470.0
	var hero_cx := 520.0
	var hero_h := 90.0
	var hero_col := Color.BLACK
	var spikes_x := 590.0
	var spikes_n := 3
	var spike_w := 34.0
	var spike_h := 34.0
	var door_cx := 770.0
	var door_w := 64.0
	var door_h := 110.0
	var ground_col := Color(43.0 / 255.0, 10.0 / 255.0, 138.0 / 255.0)
	var show_ground := true
	var show_spikes := true
	var show_door := true
	var show_hero := true

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		position = Vector2.ZERO
		size = Vector2(1280, 720)

	func _draw() -> void:
		if show_ground:
			draw_line(Vector2(ground_x0, ground_y), Vector2(ground_x1, ground_y),
					ground_col, 6.0, true)
		if show_hero:
			TTSimple.draw_hero(self, hero_cx, ground_y, hero_h, hero_col)
		if show_spikes:
			TTSimple.draw_spikes(self, spikes_x, ground_y, spikes_n,
					spike_w, spike_h, ground_col)
		if show_door:
			TTSimple.draw_door(self, door_cx, ground_y, door_w, door_h)


# Plain text/button: transparent fill = plain text entry (menu
# row, chapter tabs); coloured fill = the one big button.
class PlainButton extends Control:
	signal pressed

	var text := ""
	var font_size := 24
	var text_col := Color(43.0 / 255.0, 10.0 / 255.0, 138.0 / 255.0)
	var fill := Color(0, 0, 0, 0)
	var corner_radius := 14
	var bold := true
	var underline := false
	var _is_pressed := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		mouse_exited.connect(func() -> void:
			_is_pressed = false
			queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_is_pressed = true
				queue_redraw()
				pressed.emit()
				accept_event()
			else:
				_is_pressed = false
				queue_redraw()

	func _draw() -> void:
		if fill.a > 0.0:
			var sb := StyleBoxFlat.new()
			sb.bg_color = fill.darkened(0.18) if _is_pressed else fill
			sb.set_corner_radius_all(corner_radius)
			draw_style_box(sb, Rect2(Vector2.ZERO, size))
		if underline:
			var uw := TTSimple.text_width(text, font_size, bold)
			draw_rect(Rect2((size.x - uw) * 0.5, size.y - 6.0, uw, 4.0), text_col)
		if text != "":
			var f := TTSimple.font(bold)
			var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var ascent := f.get_ascent(font_size)
			var descent := f.get_descent(font_size)
			var baseline := (size.y + ascent - descent) * 0.5
			var col := text_col
			if _is_pressed and fill.a == 0.0:
				col = col.lightened(0.25)
			draw_string(f, Vector2((size.x - tw) * 0.5, baseline), text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)
