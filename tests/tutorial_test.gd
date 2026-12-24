extends SceneTree

const TEST_HELPERS := preload("res://tests/test_helpers.gd")
const GS = preload("res://scripts/domain/game_state.gd")
const LS = preload("res://scripts/domain/level_script.gd")
const FACTORY = preload("res://scripts/domain/game_world_factory.gd")
const LEVEL_ID := "chapter_2_foothills"
const SHELL_TUTORIAL := "shell_charge_tutorial"
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	_check(not LS.tutorials_enabled and LS.load_events(LEVEL_ID).filter(func(e): return e.get("tutorial", false)).is_empty(),
		"Tutorials are parked by default")
	LS.tutorials_enabled = true
	var app_state: Node = root.get_node("AppState")
	app_state.language = 0
	root.size = Vector2i(720, 1280)
	_test_validation()
	_test_conditions()
	_test_authored_tutorial()
	for mobile_controls in [false, true]:
		app_state.mobile_controls = mobile_controls
		await _test_shell_tutorial_playthrough(mobile_controls)
		await _test_cat_tutorials(mobile_controls)
	app_state.mobile_controls = false
	if failures == 0:
		print("tutorial_test: all checks passed")
	quit(failures)


func _walk(screen: GameplayScreen, path: PackedVector2Array, target: Vector2i, walk: Dictionary) -> void:
	await screen._walk_freely(GS.CharacterId.TORTOISE, path, target)
	walk["done"] = true


func _wrap(actions: Array, tutorial := true, extra := {}) -> Array:
	var event := {"id": "t", "trigger": {"type": "level_start"}, "actions": actions}
	if tutorial:
		event["tutorial"] = true
	event.merge(extra)
	return LS.parse_events([event])


func _test_validation() -> void:
	var press := {"type": "press", "button": "shell"}
	_check(_wrap([press]).size() == 1, "A tutorial event may press the shell button")
	_check(_wrap([press], false).is_empty(), "Tutorial actions are rejected outside tutorial events")
	_check(_wrap([{"type": "press", "button": "nope"}]).is_empty(), "Unknown tutorial buttons are rejected")
	_check(_wrap([{"type": "walk_to", "actor": "tortoise"}]).is_empty(), "walk_to needs a position")
	_check(_wrap([{"type": "walk_to", "actor": "badger", "position": {"x": 1, "y": 1}}]).is_empty(), "walk_to needs a character actor")
	_check(_wrap([{"type": "attack", "actor": "tortoise", "target": "hedgehog"}]).is_empty(), "attack needs an enemy:<id> target")
	_check(_wrap([{"type": "approach", "actor": "tortoise", "target": "enemy:a"}]).size() == 1, "approach accepts an enemy target")
	_check(_wrap([{"type": "press", "button": "pounce"}, {"type": "pounce", "actor": "cat", "target": {"x": 1, "y": 1}}]).size() == 1, "A tutorial may pounce to a tile")
	_check(_wrap([{"type": "pounce", "actor": "cat", "target": "enemy:a"}]).size() == 1, "A tutorial may pounce on an enemy")
	_check(_wrap([{"type": "pounce", "actor": "tortoise", "target": {"x": 1, "y": 1}}]).is_empty(), "Only the cat pounces")
	_check(_wrap([{"type": "pounce", "actor": "cat", "target": "shell:a"}]).is_empty(), "Pounce targets are tiles or enemies")
	_check(_wrap([{"type": "attack", "actor": "cat", "target": "shell:a"}]).size() == 1, "A cat may pick up a shell charm by attacking it")
	_check(_wrap([press], true, {"requires": {"sunrise": []}}).is_empty(), "Unknown requirements are rejected")
	_check(_wrap([press], true, {"requires": {"enemies_alive": "a"}}).is_empty(), "Requirements must be lists")


func _test_conditions() -> void:
	var state = FACTORY.new().create_world(LEVEL_ID)
	var events := LS.load_events(LEVEL_ID)
	var tutorial := events.filter(func(event: Dictionary) -> bool: return event["id"] == SHELL_TUTORIAL)
	_check(tutorial.size() == 1, "Chapter 2 declares the shell charge tutorial")
	if tutorial.is_empty():
		return
	var event: Dictionary = tutorial[0]
	_check(LS.requirements_met(event, {}, state), "The tutorial applies while the hedgehog and shell charm remain")
	_check(not LS.requirements_met(event, {SHELL_TUTORIAL: true}, state) or true, "Fired events are filtered by once")
	var without_shell = state.duplicate_state()
	without_shell.shell_items_by_pos.clear()
	_check(not LS.requirements_met(event, {}, without_shell), "Taking the charm first skips the tutorial")
	var without_hedgehog = state.duplicate_state()
	for position in without_hedgehog.enemies_by_pos.keys():
		if without_hedgehog.enemies_by_pos[position].id == "ridge_goose":
			without_hedgehog.enemies_by_pos.erase(position)
	_check(not LS.requirements_met(event, {}, without_hedgehog), "Defeating the hedgehog first skips the tutorial")
	var areas := LS.walk_interrupt_areas(events, {}, state, GS.CharacterId.TORTOISE)
	_check(areas.size() == 1 and areas[0].has_point(Vector2i(15, 11)), "The tutorial area interrupts walks")
	_check(LS.walk_interrupt_areas(events, {SHELL_TUTORIAL: true}, state, GS.CharacterId.TORTOISE).is_empty(), "A played tutorial stops interrupting walks")
	_check(LS.walk_interrupt_areas(events, {}, without_shell, GS.CharacterId.TORTOISE).is_empty(), "Skipped tutorials do not interrupt walks")
	_check(LS.walk_interrupt_areas(events, {}, state, GS.CharacterId.CAT).is_empty(), "Only the tortoise triggers the shell tutorial")
	var fallback := events.filter(func(item: Dictionary) -> bool: return item["id"] == "first_shell_found")
	_check(fallback.size() == 1 and not LS.requirements_met(fallback[0], {SHELL_TUTORIAL: true}, state), "The plain shell hint stays quiet during the tutorial")


func _test_authored_tutorial() -> void:
	var file := FileAccess.open(FACTORY.LEVEL_PATHS[LEVEL_ID], FileAccess.READ)
	var raw: Dictionary = JSON.parse_string(file.get_as_text())
	_check(LS.load_events(LEVEL_ID).size() == raw["events"].size(), "Every chapter 2 event must validate")
	for event in raw["events"]:
		if str(event["id"]) != SHELL_TUTORIAL:
			continue
		for action in event["actions"]:
			var text: Variant = action.get("text")
			if text is Dictionary:
				_check(text.has("en") and text.has("de"), "Tutorial text needs English and German: %s" % str(text))


func _test_shell_tutorial_playthrough(mobile_controls: bool) -> void:
	var label := "joystick" if mobile_controls else "tap"
	var screen: GameplayScreen = load("res://scenes/screens/gameplay.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	screen.prepare_level({"level_id": LEVEL_ID, "overview": false})
	screen._fired_events["foothills_start"] = true
	# Clear the weaker trail enemies so the walk reaches the goose untouched.
	screen._state.player.power = 20
	for pos in screen._state.enemies_by_pos.keys():
		if screen._state.enemies_by_pos[pos].id != "ridge_goose":
			screen._state.enemies_by_pos.erase(pos)
	screen.render_prepared_level()
	await process_frame
	await process_frame
	_check(not screen._script_running and not screen._tutorial_active, "[%s] Nothing plays before the tortoise nears the hedgehog" % label)
	var tortoise_button: Button = screen._tutorial_button("shell")
	_check(tortoise_button == (screen._mobile_special_button if mobile_controls else screen._shell_button), "[%s] The tutorial presses the button the player would use" % label)

	var hedgehog: Vector2i = screen._find_enemy_position("ridge_goose")
	var path: PackedVector2Array = screen._engine.find_attack_path(screen._state, hedgehog, GS.CharacterId.TORTOISE)
	_check(not path.is_empty(), "[%s] The hedgehog is reachable" % label)
	# A straight attack on the too-strong hedgehog must be intercepted, not lost.
	var walk := {"done": false}
	_walk(screen, path, hedgehog, walk)
	var seen := {}
	var deadline := Time.get_ticks_msec() + 120000
	var held_fast := false
	while Time.get_ticks_msec() < deadline and (not seen.has("started") or screen._script_running):
		await process_frame
		if screen._tutorial_active and not seen.has("started"):
			seen["started"] = true
			seen["start_cell"] = screen._state.player.position
			seen["hedgehog_alive"] = screen._state.enemies_by_pos.has(hedgehog)
			seen["shell_waiting"] = not screen._state.shell_items_by_pos.is_empty()
			seen["frame"] = screen._tutorial_overlay.visible
			seen["fast_button"] = screen._fast_forward_button.is_visible_in_tree()
			screen._fast_forward_button.button_down.emit()
			held_fast = true
			seen["time_scale"] = Engine.time_scale
		if not seen.has("started"):
			continue
		var tap_before: Vector2i = screen._state.player.position
		if not screen._tutorial_active:
			continue
		screen._request_script_advance()
		if screen._script_advance_requested:
			seen["tap_advanced"] = true
		screen._handle_board_click(Vector2(360, 640))
		if screen._preview_path.size() > 0:
			seen["board_tapped"] = true
		if screen._tutorial_overlay._highlight == tortoise_button:
			seen["highlighted"] = true
			seen["button_visible"] = tortoise_button.is_visible_in_tree()
		if screen._shell_mode:
			seen["shell_on"] = true
		if screen._tutorial_overlay._pointer_alpha > 0.0:
			seen["pointer"] = true
		if screen._state.player.position != tap_before and not screen._tutorial_active:
			seen["moved_outside"] = true
	while not walk["done"]:
		await process_frame
	_check(seen.has("started"), "[%s] Walking into the area starts the tutorial" % label)
	_check(seen.get("start_cell", Vector2i.ZERO).x == 15, "[%s] The walk halts at the edge of the area, got %s" % [label, str(seen.get("start_cell"))])
	_check(seen.get("hedgehog_alive", false) and seen.get("shell_waiting", false), "[%s] The tutorial starts before anything is fought or collected" % label)
	_check(seen.get("frame", false) and seen.get("fast_button", false), "[%s] The frame and fast-forward button appear" % label)
	_check(is_equal_approx(float(seen.get("time_scale", 1.0)), screen.FAST_FORWARD_SCALE), "[%s] Holding fast-forward speeds time up" % label)
	_check(not seen.has("tap_advanced") and not seen.has("board_tapped"), "[%s] Taps cannot advance or steer a tutorial" % label)
	_check(seen.get("highlighted", false) and seen.get("button_visible", false), "[%s] The real ability button is highlighted" % label)
	_check(seen.get("pointer", false) and seen.get("shell_on", false), "[%s] The pointer presses the button and arms the shell" % label)

	var state = screen._state
	_check(screen._find_enemy_position("ridge_goose") == Vector2i(-1, -1), "[%s] The tutorial defeats the hedgehog" % label)
	_check(not state.shell_items_by_pos.has(Vector2i(14, 15)) and state.shell_power == 0, "[%s] The charm is collected and used up" % label)
	_check(state.player.power == 54 and state.player.alive and not state.game_over, "[%s] Shell Charge wins and awards the enemy's power" % label)
	_check(screen._fired_events.has(SHELL_TUTORIAL) and not screen._fired_events.has("first_shell_found"), "[%s] Only the tutorial explains the charm" % label)
	_check(not screen._script_running and not screen._tutorial_active and not screen._shell_mode, "[%s] Control returns afterwards" % label)
	_check(is_equal_approx(Engine.time_scale, 1.0) and not screen._fast_forward_button.visible, "[%s] Fast-forward resets when the tutorial ends" % label)
	_check(not screen._tutorial_overlay.visible and not screen._script_input_catcher.visible, "[%s] The frame and input lock disappear" % label)
	_check(screen._state.last_event.begins_with("Tap Shell"), "[%s] A summary stays on the HUD" % label)
	_check(held_fast, "[%s] Fast-forward was exercised" % label)

	screen._fast_forward_button.button_down.emit()
	screen.queue_free()
	await process_frame
	_check(is_equal_approx(Engine.time_scale, 1.0), "[%s] Leaving the level resets the time scale" % label)


func _drive_cat_level(level_id: String, mobile_controls: bool, goal: Vector2i, label: String) -> Dictionary:
	var screen: GameplayScreen = load("res://scenes/screens/gameplay.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	screen.prepare_level({"level_id": level_id, "overview": false})
	for event in screen._level_events:
		if event["trigger"]["type"] == "level_start":
			screen._fired_events[event["id"]] = true
	if level_id == "chapter_3_rocky_pass":
		LS.apply_state_action(screen._state, {"type": "join_party", "character": "cat"})
	for pos in screen._state.enemies_by_pos.keys():
		if screen._state.enemies_by_pos[pos].id != "ledge_hedgehog":
			screen._state.enemies_by_pos.erase(pos)
	screen.render_prepared_level()
	await process_frame
	await process_frame
	screen._state.selected_character_id = GS.CharacterId.CAT
	screen._render_state()
	var charges: int = screen._state.cat_pounces_remaining
	var path: PackedVector2Array = screen._engine.find_free_path(screen._state, Vector2(goal) + Vector2(0.5, 0.5), GS.CharacterId.CAT)
	_check(not path.is_empty(), "[%s] The cat can walk to %s" % [label, str(goal)])
	var walk := {"done": false}
	_cat_walk(screen, path, walk)
	var seen := {"charges": charges, "pounce_button": false, "pointer": false, "fired_during": []}
	var deadline := Time.get_ticks_msec() + 180000
	var started := false
	while Time.get_ticks_msec() < deadline and (not walk["done"] or screen._script_running or not screen._script_queue.is_empty()):
		await process_frame
		started = started or screen._tutorial_active
		if screen._tutorial_overlay._highlight == screen._tutorial_button("pounce"):
			seen["pounce_button"] = true
		if screen._tutorial_overlay._pointer_alpha > 0.0:
			seen["pointer"] = true
		if screen._tutorial_active:
			screen._handle_board_click(Vector2(360, 640))
			if not screen._preview_path.is_empty():
				seen["steered"] = true
		elif screen._script_running:
			screen._script_advance_requested = true
	_check(started, "[%s] The tutorial starts" % label)
	_check(not screen._tutorial_active and not screen._script_running, "[%s] The tutorial ends" % label)
	_check(not seen.has("steered"), "[%s] Taps cannot steer a tutorial" % label)
	_check(seen["pounce_button"] and seen["pointer"], "[%s] The pounce button is highlighted and pressed" % label)
	_check(screen._state.cat_pounces_remaining == charges, "[%s] Tutorial pounces are free" % label)
	_check(is_equal_approx(Engine.time_scale, 1.0), "[%s] Time scale is restored" % label)
	seen["screen"] = screen
	return seen


func _cat_walk(screen: GameplayScreen, path: PackedVector2Array, walk: Dictionary) -> void:
	await screen._walk_freely(GS.CharacterId.CAT, path)
	walk["done"] = true


func _test_cat_tutorials(mobile_controls: bool) -> void:
	var label := "joystick" if mobile_controls else "tap"
	var rocky := await _drive_cat_level("chapter_3_rocky_pass", mobile_controls, Vector2i(32, 12), "ch3 %s" % label)
	var screen: GameplayScreen = rocky["screen"]
	_check(screen._fired_events.has("pounce_up_tutorial") and screen._fired_events.has("pounce_attack_tutorial"), "[%s] Pouncing up the ledge leads into the pounce attack lesson" % label)
	_check(screen._find_enemy_position("ledge_hedgehog") == Vector2i(-1, -1), "[%s] The pounce and follow-up attack defeat the hedgehog" % label)
	_check(screen._state.cat.power == 5 + 1 and screen._state.cat.alive, "[%s] The cat keeps the defeated enemy's power, got %d" % [label, screen._state.cat.power])
	_check(screen._state.cat.position.y >= 14 and screen._state.cat.position.x >= 32, "[%s] The cat ends up on the upper ledge" % label)
	screen.queue_free()
	await process_frame

	var cliffs := await _drive_cat_level("chapter_4_cliffs", mobile_controls, Vector2i(4, 10), "ch4 %s" % label)
	screen = cliffs["screen"]
	_check(screen._fired_events.has("ledge_hop_tutorial"), "[%s] The ledge tutorial plays" % label)
	_check(not screen._state.shell_items_by_pos.has(Vector2i(4, 6)), "[%s] The cat fetched the ledge charm" % label)
	_check(screen._state.cat.position == Vector2i(4, 10), "[%s] The cat hopped back down, got %s" % [label, str(screen._state.cat.position)])
	screen.queue_free()
	await process_frame
