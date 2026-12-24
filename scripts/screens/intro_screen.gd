class_name IntroScreen
extends Control

## Dedication shown on a fresh save: text over a slowly panning meadow scene.
## After a few seconds a tap prompt appears; tapping reports `finished`.

signal finished

const UI := preload("res://scripts/ui/woodland_ui.gd")
const LS := preload("res://scripts/domain/level_script.gd")
const SCENE_TEXTURE := preload("res://resources/assets/cutscenes/story_hill_view.png")
const DEDICATION := {
	"en": "For my beloved wife Sandra,\n\n and in loving memory of our tortoises Speedy and Emmi and our cats Easy and Loki",
	"de": "Für meine geliebte Ehefrau Sandra \n\n und in liebevoller Erinnerung an unsere Schildkröten Speedy und Emmi und unsere Katzen Easy und Loki",
}
const PROMPT := {"en": "Tap to continue", "de": "Zum Fortfahren tippen"}
const TEXT_DELAY := 0.8
const PROMPT_DELAY := 4.0
const PAN_SECONDS := 16.0
## Horizontal focus, as a share of the picture: from the tortoise to the hill.
const PAN_FROM := 0.22
const PAN_TO := 0.68

var _image: TextureRect
var _panel: PanelContainer
var _text: Label
var _prompt: Label
var _pan := 0.0
var _prompt_ready := false
var _done := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	var reduced: bool = AppState.reduced_motion

	_image = TextureRect.new()
	_image.texture = SCENE_TEXTURE
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_SCALE
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_image)

	var glow := ColorRect.new()
	glow.color = Color(1.0, 0.82, 0.45, 0.0)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	if not reduced:
		add_child(_make_pollen())
		var breathe := create_tween().set_loops()
		breathe.tween_property(glow, "color:a", 0.14, 3.0).set_trans(Tween.TRANS_SINE)
		breathe.tween_property(glow, "color:a", 0.0, 3.0).set_trans(Tween.TRANS_SINE)

	var shade := ColorRect.new()
	shade.color = Color(0.05, 0.08, 0.04, 0.28)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UI.panel())
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_panel.modulate.a = 0.0
	add_child(_panel)
	_text = Label.new()
	var text := _text
	text.text = LS.localize(DEDICATION)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_font_size_override("font_size", 30)
	text.add_theme_color_override("font_color", UI.CREAM)
	text.add_theme_color_override("font_shadow_color", Color("172316"))
	text.add_theme_constant_override("shadow_offset_y", 3)
	_panel.add_child(text)

	_prompt = Label.new()
	_prompt.text = LS.localize(PROMPT)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_size_override("font_size", 26)
	_prompt.add_theme_color_override("font_color", UI.CREAM)
	_prompt.add_theme_color_override("font_shadow_color", Color("172316"))
	_prompt.add_theme_constant_override("shadow_offset_y", 3)
	_prompt.add_theme_color_override("font_outline_color", Color("172316"))
	_prompt.add_theme_constant_override("outline_size", 8)
	_prompt.modulate.a = 0.0
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_prompt)

	resized.connect(_layout)
	_layout()
	_layout.call_deferred()

	if reduced:
		_pan = 0.5
		_apply_pan()
	else:
		var pan := create_tween().set_loops()
		pan.tween_method(_set_pan, 0.0, 1.0, PAN_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		pan.tween_method(_set_pan, 1.0, 0.0, PAN_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var reveal := create_tween()
	reveal.tween_interval(TEXT_DELAY)
	reveal.tween_property(_panel, "modulate:a", 1.0, 1.2)
	reveal.tween_interval(PROMPT_DELAY - TEXT_DELAY - 1.2)
	reveal.tween_callback(func() -> void: _prompt_ready = true)
	reveal.tween_property(_prompt, "modulate:a", 1.0, 0.6)
	reveal.tween_callback(_pulse_prompt)


func is_prompt_ready() -> bool:
	return _prompt_ready


## Completes the intro; ignored until the tap prompt is showing.
func proceed() -> void:
	if _done or not _prompt_ready:
		return
	_done = true
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.35)
	fade.tween_callback(func() -> void: finished.emit())


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		proceed()
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		proceed()
		accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		proceed()


func _pulse_prompt() -> void:
	var pulse := create_tween().set_loops()
	pulse.tween_property(_prompt, "modulate:a", 0.45, 0.9).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_prompt, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE)


func _set_pan(value: float) -> void:
	_pan = value
	_apply_pan()


## Scales the picture to cover the screen and slides it from the tortoise to the hill.
func _apply_pan() -> void:
	if _image == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var texture_size := SCENE_TEXTURE.get_size()
	var scale_factor := maxf(size.x / texture_size.x, size.y / texture_size.y) * 1.04
	_image.size = texture_size * scale_factor
	var focus := lerpf(PAN_FROM, PAN_TO, _pan)
	var offset_x := clampf(size.x * 0.5 - focus * _image.size.x, size.x - _image.size.x, 0.0)
	_image.position = Vector2(offset_x, (size.y - _image.size.y) * 0.5)


func _layout() -> void:
	if size.x < 100.0 or size.y < 100.0:
		return
	var margins := UI.safe_margins(size)
	var width := minf(560.0, size.x - margins.x - margins.z)
	_text.custom_minimum_size.x = width - 36.0
	_text.size = Vector2(width - 36.0, 0.0)
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.size = Vector2(width, 0.0)
	_panel.position = Vector2((size.x - width) * 0.5, margins.y + size.y * 0.1)
	_prompt.size = Vector2(size.x, 40.0)
	_prompt.position = Vector2(0.0, size.y - margins.w - 40.0 - size.y * 0.06)
	_apply_pan()


func _make_pollen() -> CPUParticles2D:
	var pollen := CPUParticles2D.new()
	pollen.amount = 50
	pollen.lifetime = 22.0
	pollen.preprocess = 22.0
	pollen.local_coords = false
	pollen.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	pollen.emission_rect_extents = Vector2(420.0, 20.0)
	pollen.position = Vector2(-60.0, 0.0)
	pollen.direction = Vector2(1.0, 1.0)
	pollen.spread = 25.0
	pollen.initial_velocity_min = 20.0
	pollen.initial_velocity_max = 55.0
	pollen.angular_velocity_min = -40.0
	pollen.angular_velocity_max = 40.0
	pollen.scale_amount_min = 3.0
	pollen.scale_amount_max = 6.0
	pollen.color = Color(1.0, 0.95, 0.7, 0.8)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	pollen.color_ramp = fade
	resized.connect(func() -> void:
		pollen.emission_rect_extents = Vector2(size.x * 0.6, 20.0)
		pollen.position = Vector2(size.x * 0.1, -20.0)
	)
	pollen.emission_rect_extents = Vector2(360.0, 20.0)
	pollen.position = Vector2(100.0, -20.0)
	return pollen
