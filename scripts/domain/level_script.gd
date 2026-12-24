class_name LevelScript
extends RefCounted

## Parses authored level events and decides which events a state change triggers.
## Event shape: {"id", "trigger": {"type", ...}, "once": true, "actions": [{"type", ...}]}
##
## Optional event fields:
## - "tutorial": true plays the event as a guided demonstration. Controls are locked,
##   a frame marks the screen, dialogue advances on its own and a hold-to-fast-forward
##   button appears. Tutorial actions use the real game rules and controls.
## - "requires": {"enemies_alive": [ids], "shell_items": [ids], "events_not_fired": [ids]}
##   skips the event unless every condition holds. State conditions are only checked
##   when a state is available.
## An enter_tile trigger with "interrupt_walk": true also stops a walk that crosses
## its area, so a scripted moment cannot be skipped by walking straight through it.

const GS = preload("res://scripts/domain/game_state.gd")
const FACTORY = preload("res://scripts/domain/game_world_factory.gd")
const TRIGGER_TYPES := ["level_start", "enter_tile", "enemy_defeated", "victory"]
const ACTION_TYPES := [
	"say", "camera", "camera_reset", "wait", "shake", "move", "face", "animate",
	"spawn_enemy", "remove_enemy", "set_tile", "message", "join_party",
	"walk_to", "approach", "press", "attack", "pounce",
]
## Actions that run the real game rules; only valid inside tutorial events.
const TUTORIAL_ACTION_TYPES := ["walk_to", "approach", "press", "attack", "pounce"]
const TUTORIAL_BUTTONS := ["shell", "pounce", "jump"]
const REQUIREMENT_KEYS := ["enemies_alive", "shell_items", "events_not_fired"]
## Actions that only change the GameState; shared by the gameplay runner and headless solvers.
const STATE_ACTION_TYPES := ["spawn_enemy", "remove_enemy", "set_tile", "join_party"]
const ENEMY_SPECIES := ["mouse", "goose", "hedgehog", "badger", "snake"]
const CUTSCENE_KINDS := ["intro", "outro"]
const CUTSCENE_DIR := "res://resources/cutscenes"


## Tutorial events are parked: they stay in the level files but are not loaded
## (and so never trigger) while this is false.
static var tutorials_enabled := false


static func load_events(level_id: String) -> Array:
	var definition := _load_level_definition(level_id)
	if definition.is_empty():
		return []
	return parse_events(definition.get("events", []))


## Returns the cutscene id a level plays before it starts ("intro") or after it
## is won ("outro"), or "" when the level has none.
static func level_cutscene(level_id: String, kind: String) -> String:
	if kind not in CUTSCENE_KINDS:
		push_error("Unknown level cutscene kind: %s" % kind)
		return ""
	var definition := _load_level_definition(level_id)
	var cutscenes: Variant = definition.get("cutscenes", {})
	if not (cutscenes is Dictionary):
		push_error("Level %s cutscenes must be an object" % level_id)
		return ""
	var cutscene_id := str(cutscenes.get(kind, ""))
	if cutscene_id.is_empty():
		return ""
	if not cutscene_exists(cutscene_id):
		push_error("Level %s references missing %s cutscene %s" % [level_id, kind, cutscene_id])
		return ""
	return cutscene_id


static func level_meta(level_id: String) -> Dictionary:
	if level_id.begins_with(FACTORY.PRACTICE_SCENES.PREFIX):
		return FACTORY.PRACTICE_SCENES.metadata(level_id)
	var meta: Variant = _load_level_definition(level_id).get("meta", {})
	return meta if meta is Dictionary else {}


static func _load_level_definition(level_id: String) -> Dictionary:
	if not FACTORY.LEVEL_PATHS.has(level_id):
		return {}
	var path: String = FACTORY.LEVEL_PATHS[level_id]
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Failed to open level file for events: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("Invalid level JSON for events: %s" % path)
		return {}
	return parsed


static func parse_events(raw_events: Variant) -> Array:
	var events: Array = []
	if not (raw_events is Array):
		push_error("Level events must be an array")
		return events
	var seen_ids: Dictionary = {}
	for raw in raw_events:
		if not tutorials_enabled and raw is Dictionary and raw.get("tutorial", false):
			continue
		var error := validate_event(raw)
		if not error.is_empty():
			push_error("Skipping invalid level event: %s" % error)
			continue
		if seen_ids.has(raw["id"]):
			push_error("Skipping duplicate level event id: %s" % raw["id"])
			continue
		seen_ids[raw["id"]] = true
		events.append(raw)
	return events


static func validate_event(raw: Variant) -> String:
	if not (raw is Dictionary):
		return "event is not an object"
	var event: Dictionary = raw
	var id := str(event.get("id", ""))
	if id.is_empty():
		return "event without id"
	var trigger: Variant = event.get("trigger")
	if not (trigger is Dictionary) or str(trigger.get("type", "")) not in TRIGGER_TYPES:
		return "%s has an unknown trigger" % id
	match str(trigger["type"]):
		"enter_tile":
			if not (trigger.get("area") is Dictionary) and not (trigger.get("position") is Dictionary):
				return "%s enter_tile needs position or area" % id
			if str(trigger.get("character", "any")) not in ["any", "tortoise", "cat"]:
				return "%s enter_tile has unknown character" % id
		"enemy_defeated":
			var group: Variant = trigger.get("enemies")
			if str(trigger.get("enemy", "")).is_empty() and not (group is Array and not group.is_empty()):
				return "%s enemy_defeated needs enemy id or enemies array" % id
	var requires: Variant = event.get("requires", {})
	if not (requires is Dictionary):
		return "%s requires must be an object" % id
	for key in requires:
		if str(key) not in REQUIREMENT_KEYS or not (requires[key] is Array):
			return "%s has an invalid requirement %s" % [id, str(key)]
	var actions: Variant = event.get("actions")
	if not (actions is Array) or actions.is_empty():
		return "%s has no actions" % id
	var tutorial := bool(event.get("tutorial", false))
	for action in actions:
		if not (action is Dictionary) or str(action.get("type", "")) not in ACTION_TYPES:
			return "%s has an unknown action %s" % [id, str(action)]
		var action_type := str(action["type"])
		if action_type in TUTORIAL_ACTION_TYPES and not tutorial:
			return "%s uses %s outside a tutorial event" % [id, action_type]
		match action_type:
			"press":
				if str(action.get("button", "")) not in TUTORIAL_BUTTONS:
					return "%s press needs one of %s" % [id, str(TUTORIAL_BUTTONS)]
			"walk_to":
				if not (action.get("position") is Dictionary) or _actor_name_invalid(action):
					return "%s walk_to needs a character actor and position" % id
			"approach":
				if _actor_name_invalid(action) or not str(action.get("target", "")).begins_with("enemy:"):
					return "%s approach needs a character actor and an enemy:<id> target" % id
			"attack":
				var target := str(action.get("target", ""))
				if _actor_name_invalid(action) or not (target.begins_with("enemy:") or target.begins_with("shell:")):
					return "%s attack needs a character actor and an enemy:<id> or shell:<id> target" % id
			"pounce":
				var pounce_target: Variant = action.get("target")
				if str(action.get("actor", "")) != "cat" or not (
					pounce_target is Dictionary or str(pounce_target).begins_with("enemy:")
				):
					return "%s pounce needs the cat and a position or enemy:<id> target" % id
	return ""


static func _actor_name_invalid(action: Dictionary) -> bool:
	return str(action.get("actor", "")) not in ["tortoise", "cat"]


static func cutscene_path(cutscene_id: String) -> String:
	return "%s/%s.json" % [CUTSCENE_DIR, cutscene_id]


static func cutscene_exists(cutscene_id: String) -> bool:
	return not cutscene_id.is_empty() and FileAccess.file_exists(cutscene_path(cutscene_id))


static func load_cutscene(cutscene_id: String) -> Dictionary:
	var file := FileAccess.open(cutscene_path(cutscene_id), FileAccess.READ)
	if file == null:
		push_error("Missing cutscene: %s" % cutscene_id)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary) or not (parsed.get("shots") is Array) or parsed["shots"].is_empty():
		push_error("Invalid cutscene definition: %s" % cutscene_id)
		return {}
	return parsed


## Returns events for a trigger type that does not depend on a state diff (e.g. level_start).
static func events_for(events: Array, fired: Dictionary, trigger_type: String, state = null) -> Array:
	var result: Array = []
	for event in events:
		if str(event["trigger"]["type"]) == trigger_type and _can_fire(event, fired) and requirements_met(event, fired, state):
			result.append(event)
	return result


## Returns the board areas of events that should halt a walk crossing them.
static func walk_interrupt_areas(events: Array, fired: Dictionary, state, character_id: int) -> Array[Rect2i]:
	var areas: Array[Rect2i] = []
	for event in events:
		var trigger: Dictionary = event["trigger"]
		if str(trigger["type"]) != "enter_tile" or not bool(trigger.get("interrupt_walk", false)):
			continue
		if not _can_fire(event, fired) or not requirements_met(event, fired, state):
			continue
		if not _trigger_accepts_character(trigger, character_id):
			continue
		areas.append(_trigger_area(trigger))
	return areas


static func requirements_met(event: Dictionary, fired: Dictionary, state) -> bool:
	var requires: Dictionary = event.get("requires", {})
	for event_id in requires.get("events_not_fired", []):
		if fired.has(str(event_id)):
			return false
	if state == null:
		return true
	var enemy_ids: Dictionary = {}
	for enemy in state.enemies_by_pos.values():
		enemy_ids[enemy.id] = true
	for enemy_id in requires.get("enemies_alive", []):
		if not enemy_ids.has(str(enemy_id)):
			return false
	var shell_ids: Dictionary = {}
	for shell in state.shell_items_by_pos.values():
		shell_ids[shell.id] = true
	for shell_id in requires.get("shell_items", []):
		if not shell_ids.has(str(shell_id)):
			return false
	return true


## arrived_by_character maps GS.CharacterId -> Vector2i of the tile where that
## character's move ended. Tiles merely passed over do not trigger enter_tile.
static func triggered_events(
	events: Array,
	fired: Dictionary,
	previous_state,
	next_state,
	arrived_by_character: Dictionary
) -> Array:
	var defeated_ids := _defeated_enemy_ids(previous_state, next_state)
	var result: Array = []
	for event in events:
		if not _can_fire(event, fired) or not requirements_met(event, fired, next_state):
			continue
		var trigger: Dictionary = event["trigger"]
		match str(trigger["type"]):
			"enter_tile":
				if _arrived_on_trigger_tile(trigger, arrived_by_character):
					result.append(event)
			"enemy_defeated":
				if _enemy_trigger_met(trigger, defeated_ids, next_state):
					result.append(event)
			"victory":
				if next_state.victory and not previous_state.victory:
					result.append(event)
	return result


static func mark_fired(event: Dictionary, fired: Dictionary) -> void:
	fired[event["id"]] = true


static func localize(value: Variant) -> String:
	if value is Dictionary:
		var language := "de" if _current_language_is_german() else "en"
		return str(value.get(language, value.get("en", "")))
	return str(value) if value != null else ""


static func read_pos(value: Variant) -> Vector2i:
	if value is Dictionary:
		return Vector2i(int(value.get("x", 0)), int(value.get("y", 0)))
	if value is Array and value.size() >= 2:
		return Vector2i(int(value[0]), int(value[1]))
	return Vector2i(-1, -1)


static func _can_fire(event: Dictionary, fired: Dictionary) -> bool:
	return not bool(event.get("once", true)) or not fired.has(event["id"])


static func _arrived_on_trigger_tile(trigger: Dictionary, arrived_by_character: Dictionary) -> bool:
	var area := _trigger_area(trigger)
	for character_id in arrived_by_character:
		if _trigger_accepts_character(trigger, character_id) and area.has_point(arrived_by_character[character_id]):
			return true
	return false


static func _trigger_area(trigger: Dictionary) -> Rect2i:
	if trigger.get("area") is Dictionary:
		var raw: Dictionary = trigger["area"]
		return Rect2i(int(raw.get("x", 0)), int(raw.get("y", 0)), int(raw.get("w", 1)), int(raw.get("h", 1)))
	return Rect2i(read_pos(trigger.get("position")), Vector2i.ONE)


static func _trigger_accepts_character(trigger: Dictionary, character_id: int) -> bool:
	var character := str(trigger.get("character", "any"))
	if character == "tortoise":
		return character_id == GS.CharacterId.TORTOISE
	if character == "cat":
		return character_id == GS.CharacterId.CAT
	return true


## Applies a state-only script action to `state` in place. Returns false and
## reports an error when the action cannot be applied.
static func apply_state_action(state, action: Dictionary) -> bool:
	match str(action.get("type", "")):
		"join_party":
			if str(action.get("character", "cat")) != "cat":
				push_error("join_party only supports the cat")
				return false
			if state.cat.position == state.player.position:
				push_error("The cat cannot join the party on the tortoise's tile.")
				return false
			state.cat_present = true
			state.cat_in_party = true
			return true
		"remove_enemy":
			var enemy_id := str(action.get("id", ""))
			for position in state.enemies_by_pos.keys():
				if state.enemies_by_pos[position].id == enemy_id:
					state.enemies_by_pos.erase(position)
					if state.enemies_by_pos.is_empty():
						state.victory = true
						state.last_event = "All enemies defeated."
					return true
			push_error("Script cannot remove missing enemy %s" % enemy_id)
			return false
		"spawn_enemy":
			var position := read_pos(action.get("position"))
			var species := str(action.get("species", "mouse"))
			var enemy_id := str(action.get("id", ""))
			if enemy_id.is_empty() or species not in ENEMY_SPECIES or not tile_free(state, position):
				push_error("Script cannot spawn enemy %s (%s) at %s" % [enemy_id, species, str(position)])
				return false
			state.enemies_by_pos[position] = GS.Enemy.new(enemy_id, position, int(action.get("power", 1)), species)
			return true
		"set_tile":
			var position := read_pos(action.get("position"))
			if not state.tile_cells.has(position):
				push_error("Script set_tile outside the board: %s" % str(position))
				return false
			var cell = state.tile_cells[position]
			var tile_id := str(action.get("tile", cell.tile_id))
			var passable := bool(action.get("passable", cell.logic == GS.TileLogicType.PASSABLE))
			state.tile_cells[position] = GS.TileCellState.new(
				tile_id,
				GS.TileLogicType.PASSABLE if passable else GS.TileLogicType.IMPASSABLE,
				int(action.get("height", cell.height_level)),
				str(action.get("assetKey", tile_id)),
				str(action.get("presentationTag", "ground" if passable else "blocker"))
			)
			if passable:
				state.blocked_tiles.erase(position)
			else:
				state.blocked_tiles[position] = true
			return true
	push_error("Not a state-only script action: %s" % str(action))
	return false


static func tile_free(state, position: Vector2i) -> bool:
	return (
		position.x >= 0 and position.y >= 0 and position.x < state.width and position.y < state.height
		and not state.is_blocked(position)
		and not state.enemies_by_pos.has(position)
		and position != state.player.position
		and not (state.cat_present and position == state.cat.position)
	)


static func _enemy_trigger_met(trigger: Dictionary, defeated_ids: Dictionary, next_state) -> bool:
	if not str(trigger.get("enemy", "")).is_empty():
		return defeated_ids.has(str(trigger["enemy"]))
	var remaining: Dictionary = {}
	for enemy in next_state.enemies_by_pos.values():
		remaining[enemy.id] = true
	var any_defeated_now := false
	for enemy_id in trigger["enemies"]:
		if remaining.has(str(enemy_id)):
			return false
		if defeated_ids.has(str(enemy_id)):
			any_defeated_now = true
	return any_defeated_now


static func _defeated_enemy_ids(previous_state, next_state) -> Dictionary:
	var remaining: Dictionary = {}
	for enemy in next_state.enemies_by_pos.values():
		remaining[enemy.id] = true
	var defeated: Dictionary = {}
	for enemy in previous_state.enemies_by_pos.values():
		if not remaining.has(enemy.id):
			defeated[enemy.id] = true
	return defeated


static func _current_language_is_german() -> bool:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return false
	var app_state: Node = loop.root.get_node_or_null("AppState")
	return app_state != null and int(app_state.language) == 1
