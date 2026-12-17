class_name TTCoin
extends Node2D

# Coin collectible (Lane U1, M1). Own art, code-drawn like the
# hero/star: a small round gold coin with a darker outline ring, an
# embossed inner ring and a gentle pulse + glint. Deliberately
# distinct from the official's coin art (round coin, no copied
# sprite) and from the star (5-point, r15): this is a plain circle,
# r10. No collision body, no physics: the game polls collect_rect()
# against the hero rect. Collecting is optional and can never block
# the door/exit. No HUD coin counter (the official has none).
# Coins live in the level dict (`coins: [{x, y}]`, D04 only) and are
# built by TTBuilder; persistence is `coins_collected` in TTProgress
# (ids "L016:0" = level id + coin index).

const COIN_R := 10.0

var centre := Vector2.ZERO
var collected := false
var _t := 0.0
# R-6 (Door-4 recheck-fix, 27 Nov 2026): optional approach trigger.
# When the level dict carries `trigger_x` on a coin, the coin is hidden
# (not drawn, not collectible) until the hero's centre-x reaches it.
# The state is LIVE-evaluated from the hero position every frame, never
# latched: TTRuntime._retry resets platforms/hazards only, never coins,
# so a latch would stay visible after a death-retry — live evaluation
# hides the coin again the moment the hero respawns at spawn (x < trigger).
# Official L019: the 4th coin (792,315) appears at hero cx ~706–712 in
# 720-space (the recheck REPORT's "353–356" is 360-space — the official
# video is 640x360; x2 = 706–712) and vanishes at respawn uncollected.
# FIX2 (27 Nov 2026): trigger_x 353 -> 700, midpoint of the onset
# bracket (688, 706] in level space (Skeptic F1).
var trigger_x := -1.0
var has_trigger := false
var triggered := true
var player: TTPlayer = null


func setup(pos: Vector2, p_trigger_x: float = -1.0) -> void:
	centre = pos
	position = pos
	z_index = 15
	trigger_x = p_trigger_x
	has_trigger = p_trigger_x >= 0.0
	triggered = not has_trigger


func collect_rect() -> Rect2:
	if has_trigger and not triggered:
		return Rect2()
	return Rect2(centre - Vector2(COIN_R, COIN_R), Vector2(COIN_R * 2.0, COIN_R * 2.0))


func _process(delta: float) -> void:
	if collected:
		return
	if has_trigger:
		# No player ref (verifier/preview contexts) = visible, old behaviour.
		triggered = player == null or player.feet_pos().x >= trigger_x
		if not triggered:
			# FIX2 (27 Nov 2026, verifier V-F1): queue_redraw() BEFORE
			# the early return. Without it the canvas item keeps its
			# last drawn frame, so a fired coin stayed DRAWN after
			# retreat / death-retry even though triggered=false and
			# collect_rect() was empty. The redraw runs _draw(), whose
			# guard returns immediately when untriggered, clearing
			# the coin. queue_redraw (not visible=false) is the fix:
			# _draw()'s guard is already the single source of truth
			# for the hidden state, and live re-triggering needs no
			# visibility toggling. (The collected path has no such
			# hole: game.gd sets visible=false on collect, which
			# hides immediately.)
			queue_redraw()
			return
	_t += delta
	queue_redraw()


func _draw() -> void:
	if collected:
		return
	if has_trigger and not triggered:
		return
	var pulse := 1.0 + 0.06 * sin(_t * 3.0)
	var r := COIN_R * pulse
	# Darker outline ring first, then the bright gold face.
	draw_circle(Vector2.ZERO, r + 1.5, Color.html("B45309"))
	draw_circle(Vector2.ZERO, r, Color.html("FFD23F"))
	# Embossed inner ring (darker gold arc): the coin's own detail,
	# drawn, not a sprite.
	draw_arc(Vector2.ZERO, r * 0.55, 0.0, TAU, 24, Color.html("D97706"), 2.0, true)
	# Glint: a small white 4-point sparkle, upper-left, fading in/out.
	var a := 0.30 + 0.30 * sin(_t * 3.0 + 1.0)
	var g := 4.0
	var c := Vector2(-r * 0.35, -r * 0.35)
	var glint := PackedVector2Array([
		c + Vector2(0, -g), c + Vector2(g * 0.25, -g * 0.25), c + Vector2(g, 0),
		c + Vector2(g * 0.25, g * 0.25), c + Vector2(0, g), c + Vector2(-g * 0.25, g * 0.25),
		c + Vector2(-g, 0), c + Vector2(-g * 0.25, -g * 0.25)])
	draw_colored_polygon(glint, Color(1, 1, 1, a))
