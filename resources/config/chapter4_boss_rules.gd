## ===== Fixed chapter-four dual-boss battle parameters =====
extends Resource
class_name Chapter4BossRules

@export var platform_execution_seconds: float = 20.0 ## Chen executes a friendly actor camping on the same platform.
@export var chen_hp: float = 260.0 ## Chen ordinary phase health.
@export var chen_defense: float = 1.5 ## Chen physical defense.
@export var chen_magic_resistance: float = 1.0 ## Chen magic resistance.
@export var hoshi_hp: float = 380.0 ## Hoshiguma ordinary phase health.
@export var hoshi_defense: float = 3.5 ## Hoshiguma physical defense.
@export var hoshi_magic_resistance: float = 1.5 ## Hoshiguma magic resistance.
@export var shared_hp: float = 320.0 ## One health pool after the phase transition.
@export var phase_invulnerability_seconds: float = 2.0 ## Transition pause with both bosses protected.
@export var lock_seconds: float = 8.0 ## Gate capture lock duration.
@export var thorns_seconds: float = 6.0 ## Thorns active duration.
@export var effect_seconds: float = 10.0 ## Dragon and spinning shield duration.
@export var hit_repeat_seconds: float = 0.8 ## Per actor contact damage repeat interval.
@export var central_gate_id: String = "Blue5" ## Only source for ordinary phalanxes and groups.
@export var population_cap: int = 24 ## Live ordinary hostiles limit; bosses are excluded.
@export var final_population_cap: int = 18 ## Wave seven ordinary hostile limit.
@export var max_extra_pending: int = 2 ## Bound for pending extra response batches.
@export var unit_spacing_seconds: float = 3.0 ## Minimum spacing between scheduled units.
@export var final_unit_spacing_seconds: float = 4.0 ## Wave seven scheduled unit spacing.
@export var wave_gap_seconds: float = 1.0 ## Pause after the previous wave clears.

@export var squad_checkpoint_routes: Dictionary = {
	"Blue0": ["warehouse_lane", "warehouse_mouth"],
	"Blue1": ["staggered_lane", "northeast_mouth"],
	"Blue2": ["courtyard", "courtyard_mouth"],
	"Blue3": ["south_service_lane", "southeast_mouth"],
	"Blue4": ["staggered_lane", "northeast_mouth"]
} ## Alley patrol preferences; capture goals may override these routes.

@export var escort_initial_count: int = 5 ## 每位Boss一阶段入场的独立护卫人数。
@export var escort_refill_threshold: int = 2 ## 严格少于该人数时补员。
@export var escort_refill_count: int = 4 ## 从最近仍属敌方的蓝门一次补四人。
