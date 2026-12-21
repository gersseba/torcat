class_name TutorialOverlay
extends Control

## Marks a guided tutorial moment: a wooden frame around the screen, a pulsing
## ring around the control being taught and a touch pointer that "presses" it.
## It never takes input; the gameplay screen locks the board separately.

const FRAME_OUTLINE := Color("3b2416")
const FRAME_WOOD := Color("c9923f")
const FRAME_LIGHT := Color("f3d58b")
const RING_COLOR := Color("fff3cd")
const POINTER_FILL := Color("f7e8c1")
const OUTER_WIDTH := 14.0
const INNER_WIDTH := 6.0
const STUD_SIZE := 22.0
const RING_MARGIN := 10.0
const POINTER_RADIUS := 20.0
const POINTER_TRAVEL := Vector2(70.0, 96.0)
const PRESS_SCALE := 0.9

var _frame_alpha := 0.0
var _time := 0.0
var _highlight: Control
var _pointer_alpha := 0.0
var _pointer_position := Vector2.ZERO
var _pointer_pressed := 0.0
var _ripple := 0.0
var _frame_tween: Tween


func _init() -> void:
	name = "TutorialOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func is_frame_visible() -> bool:
	return visible and _frame_alpha > 0.0


func show_frame(duration := 0.4) -> void:
	visible = true
	set_process(true)
	await _fade_frame(1.0, duration)


func hide_frame(duration := 0.4) -> void:
	clear_highlight()
	await _fade_frame(0.0, duration)
	visible = false
	set_process(false)


## Stops immediately, for when the screen closes mid-tutorial.
func reset() -> void:
	if _frame_tween != null:
		_frame_tween.kill()
	clear_highlight()
	_frame_alpha = 0.0
	_pointer_alpha = 0.0
	visible = false
	set_process(false)


func highlight(control: Control) -> void:
	_highlight = control


func clear_highlight() -> void:
	_highlight = null


## Slides the pointer onto `screen_point`, presses it and releases. When `button`
## is given it also dips like a pressed button. Resolves once the tap has landed.
func tap(screen_point: Vector2, button: Control = null) -> void:
	_pointer_position = screen_point + POINTER_TRAVEL
	_pointer_alpha = 0.0
	_pointer_pressed = 0.0
	_ripple = 0.0
	var approach := create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	approach.tween_property(self, "_pointer_position", screen_point, 0.45)
	approach.tween_property(self, "_pointer_alpha", 1.0, 0.25)
	await approach.finished
	var press := create_tween().set_parallel(true)
	press.tween_property(self, "_pointer_pressed", 1.0, 0.12)
	if button != null:
		button.pivot_offset = button.size * 0.5
		press.tween_property(button, "scale", Vector2.ONE * PRESS_SCALE, 0.12)
	await press.finished
	var release := create_tween().set_parallel(true)
	release.tween_property(self, "_pointer_pressed", 0.0, 0.14)
	release.tween_property(self, "_ripple", 1.0, 0.4).from(0.0)
	if button != null:
		release.tween_property(button, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await release.finished
	var fade := create_tween()
	fade.tween_property(self, "_pointer_alpha", 0.0, 0.2)
	await fade.finished
	if button != null:
		button.scale = Vector2.ONE


func _fade_frame(target: float, duration: float) -> void:
	if _frame_tween != null:
		_frame_tween.kill()
	_frame_tween = create_tween()
	_frame_tween.tween_property(self, "_frame_alpha", target, duration)
	await _frame_tween.finished


func _draw() -> void:
	if _frame_alpha > 0.0:
		_draw_frame()
	if _highlight != null and is_instance_valid(_highlight) and _highlight.is_visible_in_tree():
		_draw_ring(_highlight.get_global_rect())
	if _pointer_alpha > 0.0:
		_draw_pointer()


func _draw_frame() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var pulse := 0.8 + 0.2 * sin(_time * 3.0)
	var outline := FRAME_OUTLINE
	outline.a = _frame_alpha * 0.85
	var wood := FRAME_WOOD
	wood.a = _frame_alpha * pulse
	var light := FRAME_LIGHT
	light.a = _frame_alpha * pulse
	draw_rect(rect.grow(-OUTER_WIDTH * 0.5), outline, false, OUTER_WIDTH)
	draw_rect(rect.grow(-OUTER_WIDTH - INNER_WIDTH * 0.5), wood, false, INNER_WIDTH)
	draw_rect(rect.grow(-OUTER_WIDTH - INNER_WIDTH - 1.0), light, false, 2.0)
	for corner in [Vector2.ZERO, Vector2(size.x - STUD_SIZE, 0), Vector2(0, size.y - STUD_SIZE), size - Vector2.ONE * STUD_SIZE]:
		draw_rect(Rect2(corner, Vector2.ONE * STUD_SIZE), outline)
		draw_rect(Rect2(corner + Vector2.ONE * 4.0, Vector2.ONE * (STUD_SIZE - 8.0)), wood)


func _draw_ring(target: Rect2) -> void:
	var pulse := 0.5 + 0.5 * sin(_time * 5.0)
	var rect := target.grow(RING_MARGIN + pulse * 6.0)
	var ring := RING_COLOR
	ring.a = 0.55 + 0.45 * pulse
	draw_rect(rect.grow(3.0), FRAME_OUTLINE, false, 3.0)
	draw_rect(rect, ring, false, 4.0)


func _draw_pointer() -> void:
	var radius := POINTER_RADIUS * (1.0 - 0.25 * _pointer_pressed)
	var fill := POINTER_FILL
	fill.a = _pointer_alpha * 0.9
	var outline := FRAME_OUTLINE
	outline.a = _pointer_alpha
	draw_circle(_pointer_position, radius + 3.0, outline)
	draw_circle(_pointer_position, radius, fill)
	if _ripple > 0.0 and _ripple < 1.0:
		var ripple := RING_COLOR
		ripple.a = (1.0 - _ripple) * _pointer_alpha
		draw_arc(_pointer_position, POINTER_RADIUS + _ripple * 46.0, 0.0, TAU, 32, ripple, 4.0)
