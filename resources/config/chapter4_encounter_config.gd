## ===== Authored encounter attached to one fixed chapter-four scene =====
extends Resource
class_name Chapter4EncounterConfig

@export var room_id: String = "" ## Immutable pool identity shared by scene and encounter.
@export var waves: Array[Dictionary] = [] ## Fixed gate formations, actor rosters and formation seeds.
@export var checkpoint_routes: Dictionary = {} ## Gate ID to ordered Checkpoints child names.
@export var post_route_orders: Dictionary = {} ## Fixed doctrine after the authored route.
@export var peak_budget: int = 24 ## Authoring bound for live hostile actors, including reinforcements.
@export var theme: String = "" ## Tactical intent for editor inspection.
