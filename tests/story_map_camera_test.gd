extends SceneTree

const CAMERA := preload("res://scripts/rendering/gameplay_camera.gd")
const CAMPAIGN := preload("res://scripts/domain/campaign.gd")
const TEST_SAVE := "user://story_map_camera_test.cfg"

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	var state := root.get_node("AppState")
	var saved_path: String = state.progress_path
	var saved_unlocked: int = state.unlocked_chapters
	var saved_completed: Array[String] = state.completed_levels.duplicate()
	state.progress_path = TEST_SAVE
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	_test_progress(state)
	_test_camera_math()
	await _test_fresh_start(state)
	await _test_menu(state)
	await _test_map(state)
	await _test_gameplay_camera()
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	state.progress_path = saved_path
	state.unlocked_chapters = saved_unlocked
	state.completed_levels = saved_completed
	print("story_map_camera_test: %d failure(s)" % failures)
	quit(1 if failures else 0)


func _test_progress(state: Node) -> void:
	state.load_progress()
	_check(state.completed_levels.is_empty() and state.unlocked_chapters == 1, "New saves start without filled level circles")
	state.complete_chapter("chapter_1_meadow")
	state.complete_chapter("chapter_1_meadow")
	state.load_progress()
	_check(state.completed_levels == ["chapter_1_meadow"] and state.unlocked_chapters == 2, "Completion persists exactly once and unlocks the next chapter")
	state.complete_chapter("chapter_5_summit")
	state.load_progress()
	_check(state.is_level_complete("chapter_5_summit"), "The final chapter must also persist completion")
	var old_save := ConfigFile.new()
	old_save.set_value("campaign", "unlocked_chapters", 4)
	_check(old_save.save(TEST_SAVE) == OK, "Legacy fixture must save")
	state.load_progress()
	_check(state.completed_levels == CAMPAIGN.chapter_levels().slice(0, 3) and not state.is_level_complete("chapter_4_cliffs"), "Legacy unlocks imply only earlier chapters were completed")
	state.save_progress()
	state.load_progress()
	_check(state.completed_levels.size() == 3, "Migrated completion survives another launch")
	state.unlocked_chapters = 1
	state.completed_levels.clear()
	state.save_progress()


func _test_camera_math() -> void:
	var board := Vector2(1152, 576)
	for viewport in [Vector2(720, 1280), Vector2(720, 1560), Vector2(1024, 1280)]:
		var usable := Rect2(20, 184, viewport.x - 40, viewport.y - 320)
		for zoom in [1.0, 1.25, 2.0]:
			for focus in [Vector2.ZERO, board, board * 0.5, Vector2(-10000, 10000)]:
				var camera: Vector2 = CAMERA.target(focus, board, viewport, usable, zoom)
				var visible := Rect2(camera + (usable.position - viewport * 0.5) / zoom, usable.size / zoom)
				for axis in 2:
					if board[axis] + 48.0 >= visible.size[axis]:
						_check(visible.position[axis] >= -24.01 and visible.end[axis] <= board[axis] + 24.01, "Large boards must clamp to a small decorative border")
					else:
						_check(is_equal_approx(visible.get_center()[axis], board[axis] * 0.5), "Small boards must be centered in the unobstructed area")
			var middle: Vector2 = CAMERA.target(board * 2, board * 4, viewport, usable, zoom)
			var projected: Vector2 = (board * 2 - middle) * zoom + viewport * 0.5
			_check(projected.is_equal_approx(usable.get_center()), "Follow framing must use the playable area, not full-screen center")
		var overview: float = CAMERA.overview_zoom(board, usable)
		_check((board * overview).x <= usable.size.x and (board * overview).y <= usable.size.y, "Overview must fit the whole board inside usable space")


func _test_fresh_start(state: Node) -> void:
	state.unlocked_chapters = 1
	state.completed_levels.clear()
	state.opening_story_seen = false
	var screen: Node = load("res://scenes/screens/level_select.tscn").instantiate()
	root.add_child(screen)
	await create_timer(1.0).timeout
	_check(screen._story_map.selected_index == 0, "A fresh save must open level select on the first cutscene")
	_check(screen._story_map.destinations[0]["kind"] == "cutscene" and not screen._start_button.disabled, "The first cutscene must be started by pressing the enabled start button")
	_check(screen._story_map.markers[1].disabled, "The first level must stay locked until the opening cutscene is watched")
	screen.queue_free()
	state.mark_opening_story_seen()
	screen = load("res://scenes/screens/level_select.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	_check(not screen._story_map.markers[1].disabled, "Watching the opening cutscene must unlock the first level")
	screen.queue_free()
	state.opening_story_seen = false
	var app_root: GDScript = load("res://scripts/app/app_root.gd")
	_check(app_root._intro_level("story_1_meadow") == "chapter_1_meadow", "The first cutscene must lead into the first level")
	await process_frame


func _test_map(state: Node) -> void:
	root.size = Vector2i(720, 1280)
	state.unlocked_chapters = 2
	state.completed_levels.assign(["chapter_1_meadow"])
	var screen: Node = load("res://scenes/screens/level_select.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	var map = screen._story_map
	_check(map.destinations.size() == 11 and map.markers.size() == 11, "Map needs five level circles and six story stars")
	_check(map.markers[1].completed and not map.markers[3].completed, "Only completed levels have filled circles")
	_check(not map.markers[2].disabled and map.markers[4].disabled and map.markers[10].disabled, "Cutscene access must follow chapter unlocks, with finale locked until victory")
	_check(screen._story_tab.button_pressed and not screen._practice_tab.button_pressed
		and not screen._story_tab.disabled and not screen._practice_tab.disabled,
		"The active tab must remain visibly selected, not disabled")
	_check(map.markers[0].size == Vector2(96, 96), "Map destinations must use enlarged touch targets")
	var first: Button = map.markers[0]
	var second: Button = map.markers[1]
	var first_center := first.position + first.size * 0.5
	var second_center := second.position + second.size * 0.5
	var closer_to_first := first_center.lerp(second_center, 0.45)
	var closer_to_second := first_center.lerp(second_center, 0.55)
	_check(first._has_point(closer_to_first - first.position) and not second._has_point(closer_to_first - second.position)
		and second._has_point(closer_to_second - second.position) and not first._has_point(closer_to_second - first.position),
		"Overlapping touch regions must resolve to the nearest destination")
	await _test_map_stays_fitted(map)
	var started: Array[String] = []
	var watched: Array[String] = []
	screen.level_selected.connect(func(id: String) -> void: started.append(id))
	screen.cutscene_selected.connect(func(id: String) -> void: watched.append(id))
	var origin: Vector2 = map._walker.position
	var overlap_point: Vector2 = map.markers[2].get_global_rect().get_center().lerp(
		map.markers[3].get_global_rect().get_center(), 0.55)
	await _tap(overlap_point)
	_check(map.selected_index == 3, "Touching overlapping map targets must select the nearest destination")
	screen._start_selected()
	_check(started.is_empty() and screen._start_button.disabled, "Selecting a dot must not start a level during travel")
	await create_timer(0.3).timeout
	_check(not map._walker.position.is_equal_approx(origin), "The tortoise must visibly move along the map")
	await create_timer(1.4).timeout
	_check(map.can_start() and not screen._start_button.disabled, "Start enables after arrival")
	_check(map._walker.position.distance_to(map.markers[3].position + map.markers[3].size * 0.5) < 4,
		"The walker stands in the centre of the selected destination")
	await _tap(screen._start_button.get_global_rect().get_center())
	_check(started == ["chapter_2_foothills"], "Start launches the chosen unlocked level")
	map.select_destination(9)
	screen._start_selected()
	_check(map.selected_index == 3 and not started.has("chapter_5_summit"), "Locked dots cannot move the tortoise or start a locked chapter")
	map.select_destination(2)
	await create_timer(0.6).timeout
	screen._start_selected()
	_check(watched == ["story_2_climb"], "Stars replay their cutscene independently")
	screen._show_practice(true)
	_check(not map.visible and screen._practice.visible and not screen._start_button.visible, "Practice stays separate from the Story map")
	_check(screen._practice_tab.button_pressed and not screen._story_tab.button_pressed,
		"Practice must become the visibly selected tab")
	_check(screen._practice_buttons.size() >= 4, "Practice keeps the generators and includes the editable Meadow")
	screen._practice_buttons[0].pressed.emit()
	_check(started.back() == "random", "The forward generated level remains available")
	screen._show_practice(false)
	for viewport in [Vector2i(720, 1560), Vector2i(1024, 1280), Vector2i(720, 960)]:
		root.size = viewport
		await process_frame
		await process_frame
		_check(screen._footer.get_global_rect().end.y <= screen.size.y and screen._header.position.y >= 20, "Map controls must stay inside the portrait viewport")
		for marker in map.markers:
			_check(marker.size.x >= 64 and marker.size.y >= 64, "Small map glyphs still need touch-sized hit targets")
		for index in range(1, map.markers.size()):
			var previous: Rect2 = map.markers[index - 1].get_global_rect()
			var current: Rect2 = map.markers[index].get_global_rect()
			_check(previous.get_center().distance_to(current.get_center()) >= 72, "Adjacent circular touch targets must not overlap")
	screen.queue_free()
	await process_frame
	state.complete_chapter("chapter_5_summit")
	screen = load("res://scenes/screens/level_select.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	_check(not screen._story_map.markers[10].disabled and screen._story_map.markers[9].completed, "Winning the summit fills its circle and unlocks the finale star")
	screen.queue_free()
	await process_frame


func _test_menu(state: Node) -> void:
	root.size = Vector2i(720, 1280)
	var saved_language: int = state.language
	for language in [0, 1]:
		state.language = language
		var menu: Node = load("res://scenes/screens/main_menu.tscn").instantiate()
		root.add_child(menu)
		await process_frame
		await create_timer(0.1).timeout
		_check(menu._panel.size.y < menu.size.y * 0.6, "The menu panel must stay compact after localized text wraps")
		_check(menu._panel.get_global_rect().end.y < menu.size.y - 20, "Main-menu actions must stay in the safe portrait area")
		_check(menu._start_button.size.y >= 80 and menu._settings_button.size.y >= 80, "Main-menu buttons need generous touch targets")
		var primary_style: StyleBoxTexture = menu._start_button.get_theme_stylebox("normal")
		var secondary_style: StyleBoxTexture = menu._settings_button.get_theme_stylebox("normal")
		_check(primary_style.modulate_color.r > secondary_style.modulate_color.r
			and menu._start_button.get_theme_font_size("font_size") > menu._settings_button.get_theme_font_size("font_size"),
			"The journey action must have stronger visual emphasis than Settings")
		for button: Button in [menu._start_button, menu._settings_button]:
			var font_size := button.get_theme_font_size("font_size")
			var line_height := button.get_theme_font("font").get_height(font_size)
			_check(button.size.y - line_height >= 64.0, "Main-menu labels need vertical clearance from the wood trim")
		var requests: Array[String] = []
		menu.start_pressed.connect(func() -> void: requests.append("start"))
		await _tap(menu._start_button.get_global_rect().get_center())
		_check(requests == ["start"], "The primary main-menu action must accept touch input")
		menu.queue_free()
		await process_frame
	state.language = saved_language


func _test_map_stays_fitted(map: Control) -> void:
	var original: Rect2 = map._image_rect
	_check(map.get_child_count() == map.markers.size() + 1, "The selection map must not have zoom buttons")
	var center: Vector2 = map.global_position + map.size * 0.5
	for i in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = i
		touch.position = center + Vector2(-60 if i == 0 else 60, 0)
		touch.pressed = true
		Input.parse_input_event(touch)
		await process_frame
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = center + Vector2(180, 0)
	Input.parse_input_event(drag)
	await process_frame
	for i in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = i
		touch.position = center
		touch.pressed = false
		Input.parse_input_event(touch)
		await process_frame
	var wheel := InputEventMouseButton.new()
	wheel.position = center
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	Input.parse_input_event(wheel)
	await process_frame
	_check(map._image_rect == original, "Pinch and wheel input must not zoom or pan the selection map")


func _tap(point: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.position = point
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.position = point
	release.pressed = false
	Input.parse_input_event(release)
	await process_frame


func _test_gameplay_camera() -> void:
	root.size = Vector2i(720, 1280)
	var screen: GameplayScreen = load("res://scenes/screens/gameplay.tscn").instantiate()
	root.add_child(screen)
	screen.configure({"level_id": "chapter_1_meadow", "scripts": false})
	await process_frame
	screen._update_camera_target(true)
	await _test_gameplay_zoom_input(screen)
	var viewport := screen.get_viewport_rect().size
	var usable := screen._camera_usable_rect()
	var before := screen._board_camera.position
	screen._camera_manual_offset = Vector2(-100000, -100000)
	screen._update_camera_target(true)
	var left := screen._board_camera.position + (usable.position - viewport * 0.5) / screen._board_camera.zoom
	_check(left.x >= -24.1, "Manual pan must not expose broad empty margins")
	screen._pan_camera(Vector2(-100000, 0))
	var edge := screen._board_camera.position.x
	screen._pan_camera(Vector2(50, 0))
	_check(is_equal_approx(screen._board_camera.position.x, edge + 50), "Panning back from a board edge must respond without accumulated dead travel")
	screen._camera_manual_offset = Vector2.ZERO
	screen._set_camera_zoom(1.8)
	_check(screen._board_camera.position != before, "Zoom changes must recompute safe framing")
	screen._show_chapter_overview()
	await process_frame
	_check(screen._overview_running and screen._script_input_catcher.visible, "Chapter overview temporarily locks gameplay input")
	var overview_zoom: Vector2 = screen._board_camera.zoom
	screen._set_camera_zoom(2)
	_check(screen._board_camera.zoom == overview_zoom, "Zoom controls must not interrupt the chapter overview")
	var preview: Array = screen._preview_path.duplicate()
	screen._handle_board_click(Vector2(400, 500))
	_check(screen._preview_path == preview, "Overview must reject accidental board commands")
	await create_timer(1.6).timeout
	_check(not screen._overview_running and not screen._script_camera_active and not screen._script_input_catcher.visible, "Overview restores gameplay camera and input")
	screen.queue_free()
	await process_frame


func _test_gameplay_zoom_input(screen: GameplayScreen) -> void:
	var initial_zoom: float = screen._board_camera.zoom.x
	var selection: int = screen._state.selected_character_id
	var preview: Array = screen._preview_path.duplicate()
	var initial_offset: Vector2 = screen._camera_manual_offset
	var single_touch := InputEventScreenTouch.new()
	single_touch.position = Vector2(260, 500)
	single_touch.pressed = true
	Input.parse_input_event(single_touch)
	await process_frame
	var single_drag := InputEventScreenDrag.new()
	single_drag.position = single_touch.position + Vector2(4, 3)
	single_drag.relative = Vector2(4, 3)
	Input.parse_input_event(single_drag)
	await process_frame
	_check(not screen._touch_moved[0], "Small finger movements must remain eligible for a tap")
	single_drag.position = single_touch.position + Vector2(24, 0)
	single_drag.relative = Vector2(20, -3)
	Input.parse_input_event(single_drag)
	await process_frame
	_check(screen._touch_moved[0], "A drag beyond the threshold must start panning")
	_check(not screen._camera_manual_offset.is_equal_approx(initial_offset), "A real drag must pan the camera")
	single_touch.pressed = false
	single_touch.position = single_drag.position
	Input.parse_input_event(single_touch)
	await process_frame
	_check(screen._state.selected_character_id == selection and screen._preview_path == preview,
		"Panning must not select a character or preview a route")
	single_touch.position = Vector2(260, 500)
	single_touch.pressed = true
	Input.parse_input_event(single_touch)
	await process_frame
	single_touch.pressed = false
	single_touch.canceled = true
	Input.parse_input_event(single_touch)
	await process_frame
	_check(screen._state.selected_character_id == selection and screen._preview_path == preview,
		"A canceled touch must not select a character or preview a route")
	for i in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = i
		touch.position = Vector2(260 + i * 120, 500)
		touch.pressed = true
		Input.parse_input_event(touch)
		await process_frame
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(620, 500)
	drag.relative = Vector2(240, 0)
	Input.parse_input_event(drag)
	await process_frame
	_check(is_equal_approx(screen._board_camera.zoom.x, 2.0), "Spreading two fingers must zoom into the level and respect the upper limit")
	drag.position = Vector2(270, 500)
	drag.relative = Vector2(-350, 0)
	Input.parse_input_event(drag)
	await process_frame
	_check(is_equal_approx(screen._board_camera.zoom.x, 1.0), "Pinching inward must zoom out and respect the lower limit")
	for i in 2:
		var release := InputEventScreenTouch.new()
		release.index = i
		release.position = Vector2(260 + i * 10, 500)
		Input.parse_input_event(release)
		await process_frame
	_check(screen._touch_positions.is_empty() and not screen._touch_gesture_active, "Pinch release must clear gesture state")
	_check(screen._state.selected_character_id == selection and screen._preview_path == preview, "A pinch must not select or command a character")
	for i in 2:
		var active_touch := InputEventScreenTouch.new()
		active_touch.index = i
		active_touch.position = Vector2(260 + i * 120, 500)
		active_touch.pressed = true
		screen._handle_screen_touch(active_touch)
	screen._script_running = true
	screen._unhandled_input(InputEventScreenTouch.new())
	screen._script_running = false
	_check(screen._touch_positions.is_empty() and not screen._touch_gesture_active,
		"A script interrupting a pinch must not leave taps locked out")
	var wheel := InputEventMouseButton.new()
	wheel.position = Vector2(360, 500)
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	Input.parse_input_event(wheel)
	await process_frame
	_check(is_equal_approx(screen._board_camera.zoom.x, 1.1), "Mouse wheel up must zoom into a level")
	wheel = InputEventMouseButton.new()
	wheel.position = Vector2(360, 500)
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	Input.parse_input_event(wheel)
	await process_frame
	_check(is_equal_approx(screen._board_camera.zoom.x, 1.0), "Mouse wheel down must zoom out")
	screen._set_camera_zoom(initial_zoom)
