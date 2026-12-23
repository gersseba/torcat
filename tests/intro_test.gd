extends SceneTree

const TEST_PROGRESS_PATH := "user://intro_test_progress.cfg"
const INTRO_PATH := "res://scripts/screens/intro_screen.gd"

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	var state: Node = root.get_node("AppState")
	var saved_path: String = state.progress_path
	state.progress_path = TEST_PROGRESS_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS_PATH))
	state.load_progress()
	root.size = Vector2i(720, 1280)

	_check(not state.intro_seen, "A fresh save has not seen the intro")
	state.mark_intro_seen()
	state.unlock_chapter(2)
	state.load_progress()
	_check(state.intro_seen and state.unlocked_chapters == 3, "Intro flag and progress persist")
	state.reset_progress()
	state.load_progress()
	_check(not state.intro_seen and state.unlocked_chapters == 1 and state.completed_levels.is_empty(), "Reset wipes progress and replays the intro")

	var legacy := ConfigFile.new()
	legacy.set_value("campaign", "unlocked_chapters", 3)
	legacy.save(TEST_PROGRESS_PATH)
	state.load_progress()
	_check(state.intro_seen, "Saves from before the intro do not replay it")
	state.reset_progress()

	var intro_script: GDScript = load(INTRO_PATH)
	var intro: Control = intro_script.new()
	var finished := [false]
	intro.finished.connect(func() -> void: finished[0] = true)
	root.add_child(intro)
	await process_frame
	intro.proceed()
	await create_timer(0.6).timeout
	_check(not intro.is_prompt_ready() and not finished[0], "Taps are ignored before the prompt appears")
	await create_timer(intro_script.PROMPT_DELAY).timeout
	_check(intro.is_prompt_ready(), "The tap prompt appears after a few seconds")
	intro.proceed()
	await create_timer(0.6).timeout
	_check(finished[0], "Tapping finishes the intro")
	intro.queue_free()

	var menu: Control = load("res://scenes/screens/main_menu.tscn").instantiate()
	var resets := [0]
	menu.reset_confirmed.connect(func() -> void: resets[0] += 1)
	root.add_child(menu)
	await process_frame
	var reset_button: Button = menu.find_child("ResetButton", true, false)
	_check(reset_button != null, "The main menu offers a reset button")
	reset_button.pressed.emit()
	_check(resets[0] == 0, "A single tap only arms the reset")
	reset_button.pressed.emit()
	_check(resets[0] == 1, "A second tap confirms the reset")
	menu.queue_free()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS_PATH))
	state.progress_path = saved_path
	state.load_progress()
	print("intro_test: %s" % ("all checks passed" if failures == 0 else "%d failure(s)" % failures))
	quit(1 if failures > 0 else 0)
