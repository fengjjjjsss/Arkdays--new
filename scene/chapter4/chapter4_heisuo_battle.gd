## ===== 黑蓑隐藏房：只有驻场Boss，死亡后开放既有路线出口 =====
extends Chapter4Battle
var boss: Enemy = null ## Authored resident Boss; never part of ordinary wave spawning.

## Start exactly once after the party finishes the standard room title.
func _start_next_wave() -> void:
	if completed or _current_wave_index >= 0:
		return
	_current_wave_index = 0
	boss = get_parent().get_node_or_null("Heisuo") as Enemy
	if boss == null:
		push_error("黑蓑隐藏房缺少驻场Boss，拒绝空房通关")
		return
	enabled = true
	boss.connect("defeated", _on_boss_defeated)
	boss.call("start_battle")
	wave_started.emit(0)
	objective_changed.emit()

## Boss manages its own finite actions; this room never runs gate or normal-wave scheduling.
func _process(delta: float) -> void:
	if enabled and not completed:
		step(delta)

## Keep manual scheduler callers from turning the zero-wave special room into a free victory.
func step(delta: float) -> void:
	if not enabled or completed:
		return
	_prune_units()
	_process_support_reinforcements(delta)
	for unit: Chapter4Unit in units:
		unit.goal_position = _goal_for(unit)

## Only the real Boss defeat completes this pure encounter.
func _on_boss_defeated() -> void:
	PermanentUnlocks.on_heisuo_defeated()
	finish("boss")

## Debug skip cancels the resident Boss and its child effects before opening exits.
func force_complete_current_wave() -> void:
	var resident: Node = get_parent().get_node_or_null("Heisuo")
	if resident != null:
		resident.queue_free()
	finish("debug")
