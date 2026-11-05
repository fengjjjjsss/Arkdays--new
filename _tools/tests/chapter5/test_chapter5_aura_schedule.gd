## ===== 第五层德克萨斯：真实集团、整批反扑、动态预算与独立出兵钟回归 =====
extends SceneTree

const FIELD: String = "res://_tools/data/chapter5_tool_field.gd"
var _field: Script = null
var _room: Node2D = null
var _battle: Node = null
var _checks: int = 0
var _failures: int = 0

## 等待autoload后测试。
func _initialize() -> void:
	_run.call_deferred()

## 记录断言。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("AURA_SCHEDULE_FAIL: " + label)

## 每例真实生成工具战场，冻结自动帧推进后手动调用生产step。
func _setup(texas_wave: bool = false, fortress: bool = false) -> void:
	if _room != null:
		_room.free()
	_room = _field.call("build", self) as Node2D
	_room.set_meta(&"chapter5_boss_aura_room", true)
	_field.call("door", _room, "Blue0", Vector2i(20, 8), true, "front")
	_field.call("door", _room, "Blue1", Vector2i(50, 28), true, "front")
	_field.call("door", _room, "Blue2", Vector2i(52, 8), true, "front")
	_field.call("door", _room, "Red0", Vector2i(4, 18), false)
	if fortress:
		_field.call("fortress", _room, "F0", "steel", Vector2(480, 160))
	var waves: Array = [_field.call("wave", {"Blue0": ["c5_boss_texas_group" if texas_wave else "weak_squad_police4"], "Blue1": []}, "a"),
		_field.call("wave", {"Blue0": ["weak_squad_police4"], "Blue1": []}, "b")]
	_room.set("encounter", _field.call("encounter", waves))
	await physics_frame
	_room.process_mode = Node.PROCESS_MODE_DISABLED
	_battle = _field.call("battle", _room)
	var limits: Dictionary = _battle.get("budget")
	for door: Node in _room.get_children():
		if door is Chapter4Door:
			door.set("support_left", 1000.0)
	_battle.call("_start_next_wave")

## 取得指定来源的真实编队。
func _source(source: String) -> Array[Node]:
	var result: Array[Node] = []
	for unit: Node in _battle.get("units"):
		if is_instance_valid(unit) and str(unit.get_meta(&"chapter5_source", "")) == source:
			result.append(unit)
	return result

## 创建真实德克萨斯集团作为迟出、非活动批光环源。
func _late_texas() -> Node:
	return _battle.call("_spawn_unit", "c5_boss_texas_group", "enemy", Vector2(700, 250)) as Node

## 队内德克萨斯活着时提前一次有来源反扑；整批限流，不推进未来波。
func _test_response() -> void:
	await _setup(true)
	_battle.call("step", 1.0)
	var original: Node = _source("wave")[0]
	var boss: Node = original.get("boss") as Node
	_check(boss != null and boss.get("is_dead") == false, "real Texas alive in exclusive wave")
	var limits: Dictionary = _battle.get("budget")
	limits["hostile_formations"] = 2
	limits["hostile_actors"] = 26
	_check(not bool(_battle.call("_hostile_budget_fits", 3, 1)), "formation cap rejects whole additional batch")
	var actors_before: int = int(_battle.call("hostile_actors"))
	var population: float = float((load("res://scene/chapter5/chapter5_boss_auras.gd") as Script).call("population_scale", _room))
	var scaled: Dictionary = _battle.get("rules").call("scaled_hostile_budget", limits, population) as Dictionary
	_check(not bool(_battle.call("_hostile_budget_fits", 1, int(scaled["hostile_actors"]) - actors_before + 1)), "actor cap rejects whole additional batch")
	_check(int(limits["hostile_formations"]) == 2 and int(limits["hostile_actors"]) == 26, "base budgets remain unchanged")
	_field.call("capture", _room.get_node("Blue1"))
	_battle.call("step", 0.74)
	_check(_source("enemy_gate_response").is_empty(), "response waits full .75 seconds")
	_battle.call("step", 0.02)
	_check(_source("enemy_gate_response").size() == 2, "real live Texas deploys whole queued response at .75")
	_check((_battle.get("_active_batch") as Array).has(original), "original wave retained in merged batch")
	_check(int(_battle.get("_current_wave_index")) == 0, "future planned wave never advances")
	_check(int(_battle.call("hostile_formations")) == 3 and int(_battle.call("hostile_actors")) > actors_before, "both scaled budgets admit complete response")
	limits["hostile_formations"] = 20
	limits["hostile_actors"] = 200
	_field.call("capture", _room.get_node("Blue0"))
	_battle.call("step", 10.0)
	_check(_source("enemy_gate_response").size() == 2 and (_battle.get("response_queue") as Array).size() == 1, "only one early response per active batch even with spare budget")
	_field.call("capture", _room.get_node("Blue2"))
	_battle.call("step", 0.01)
	_check((_battle.get("response_queue") as Array).is_empty(), "all-gate occupation cancels pending early responses")
	limits["hostile_formations"] = 2
	limits["hostile_actors"] = 26
	_check(boss.get("is_dead") == false, "Texas remains alive through accelerated dispatch")
	boss.set("is_dead", true)
	_check(not bool(_battle.call("_hostile_budget_fits", 1, 1)), "death immediately restores baseline admission")
	_check(int(_battle.call("hostile_formations")) == 3, "over-cap existing formations are retained")

## 无光环时保持原互斥；迟出与离房改变剩余波间等待速率，我方与战斗钟不变。
func _test_dynamic_clocks() -> void:
	await _setup()
	var red: Node = _room.get_node("Red0")
	red.set("support_left", 10.0)
	_battle.call("step", 0.2)
	_check(is_equal_approx(float(_battle.get("_gap_left")), 0.8), "baseline initial wait uses real seconds")
	var texas: Node = _late_texas()
	_battle.call("step", 0.3)
	_check(is_equal_approx(float(_battle.get("_gap_left")), 0.4), "late Texas changes remaining wait immediately")
	_check(is_equal_approx(float(_battle.get("battle_time")), 0.5), "battle total clock is unscaled")
	_check(is_equal_approx(float(red.get("support_left")), 9.5), "friendly natural countdown stays unscaled")
	texas.get_parent().remove_child(texas)
	root.add_child(texas)
	_battle.call("step", 0.3)
	_check(_source("wave").is_empty(), "leaving room immediately returns remaining gap to normal speed")
	_battle.call("step", 0.11)
	_check(_source("wave").size() == 1, "original planned wave spawns after remaining normal wait")
	texas.free()
	_field.call("capture", _room.get_node("Blue1"))
	_battle.call("step", 10.0)
	_check(_source("enemy_gate_response").is_empty(), "no Texas preserves exclusive active batch")

## 堡垒首批与最短冷却只用敌方出兵钟；光环死亡后后续进度恢复一倍。
func _test_sorties() -> void:
	await _setup(false, true)
	var fortress: Node = _room.get_node("Fortress0")
	var config: Resource = (fortress.get("fortress_config") as Resource).duplicate()
	var due_times: Array[float] = [12.0, 13.0]
	config.set("sortie_times", due_times)
	fortress.set("fortress_config", config)
	_battle.call("step", 11.0)
	_check(_source("fortress_sortie").is_empty(), "baseline fortress has not reached 12 seconds")
	var texas: Node = _late_texas()
	_battle.call("step", 0.76)
	_check(_source("fortress_sortie").size() == 1, "live late Texas accelerates real fortress sortie before battle second12")
	_check(float(_battle.get("battle_time")) < 12.0, "sortie does not alter battle clock")
	(_source("fortress_sortie")[0] as Node2D).global_position = Vector2(500, 300)
	_battle.call("step", 6.0)
	_check(_source("fortress_sortie").size() == 1, "fortress minimum cooldown still blocks a due second batch")
	_battle.call("step", 1.51)
	_check(_source("fortress_sortie").size() == 2, "fortress ten-second cooldown expires after 7.5 real seconds under Texas")
	var boss: Node = texas.get("boss") as Node
	boss.set("is_dead", true)
	var clock: float = float(_battle.get("_hostile_spawn_time"))
	_battle.call("step", 1.0)
	_check(is_equal_approx(float(_battle.get("_hostile_spawn_time")), clock + 1.0), "Texas death immediately stops enemy clock acceleration")

## 运行并清理音频，避免退出时资源泄漏。
func _run() -> void:
	_field = load(FIELD) as Script
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	await _test_response()
	await _test_dynamic_clocks()
	await _test_sorties()
	_room.free()
	_room = null
	for index: int in range(4):
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	print("AURA_SCHEDULE_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)