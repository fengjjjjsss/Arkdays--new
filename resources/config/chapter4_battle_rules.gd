## ===== Explicit chapter-four battle rules and configured response batches =====
extends Resource
class_name Chapter4BattleRules

const SCHEDULE_PATH: String = "res://resources/config/chapter4_waves.json"
@export var capture_required: int = 10 ## Distinct soldiers entering one blue gate.
@export var last_capture_required: int = 15 ## Remaining hostile gate requires extra soldiers.
@export var recapture_seconds: float = 4.0 ## Uncontested hostile residence.
@export var support_interval: float = 20.0 ## Friendly support interval.
@export var enemy_interval: float = 1.0 ## Legacy door API compatibility.
@export var batch_gap_seconds: float = 1.0 ## Short pause after the previous hostile batch clears.
@export var max_hostile_units: int = 10 ## Atomic batches wait when this deployment budget is too small.
@export var max_support_units: int = 6 ## Friendly formation limit.

## Read explicit per-room wave plans; no runtime formation lottery.
func room_schedule(room_id: String) -> Array:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
	for entry: Dictionary in registry["rooms"]:
		if str(entry["id"]) == room_id and entry.has("encounter_path"):
			var encounter: Chapter4EncounterConfig = load(str(entry["encounter_path"])) as Chapter4EncounterConfig
			return encounter.waves.duplicate(true)
	return []

## Each entry is one mutually exclusive batch; tier one has a weak then strong batch.
func response_batches(tier: String) -> Array:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCHEDULE_PATH))
	return data["occupation_responses"].get(tier, []).duplicate(true)
