## ===== 战斗模式第三层房间：第四层房间流程 + 第五层战场，独立注册表与八房路线 =====
## 门战图、商店、奖励与事件房都用本脚本；路线见 layer3_route.gd，状态存 GameState.battle_layer3_route_state。
## 规则层为3：搜刮、掉落与永久统计按第三层；据点币与全占领奖励按 chapter4_rewards.json 的 layer3_occupation 缩减。
## Boss房是普通据点争夺：本局抽到的干员单人在第3波开始或第2扇蓝门失守时空降（Chapter5BossDrops），
## 标题随干员沿用第五层难图标题；打完列出搜刮，出口进入第四层。
extends Chapter4Room
class_name Layer3Room

const REGISTRY: String = "res://resources/config/battle_layer3_rooms.json" ## 第三层房间注册表。
const RULE_FLOOR: int = 3 ## 规则层：搜刮、掉落与永久统计。
const CHAPTER4_ENTRY: String = "res://scene/chapter4/chapter4_room.tscn" ## Boss房出口：第四层路线入口。
const EXIT_TO_LAYER4: String = "layer3_to_layer4" ## Boss房出口的选项ID。
const BOSS_WAVE: int = 2 ## 干员单人模板挂在第3波（0基），由空降调度接管，不走蓝门。
## 干员 -> 单人Boss模板与Boss房标题（沿用第五层难图标题）。
const BOSS_TEMPLATES: Dictionary = {"exusiai": "l3_boss_exusiai_solo", "texas": "l3_boss_texas_solo", "eyjafjalla": "l3_boss_eyjafjalla_solo", "angelina": "l3_boss_angelina_solo"}
const BOSS_TITLES: Dictionary = {"exusiai": "杀戮天使", "texas": "剑雨连绵", "eyjafjalla": "火山学者", "angelina": "酸橙信使"}

## 先按父类恢复路线与描述，再给Boss房换标题、挂单人Boss空降。
func _enter_tree() -> void:
	super._enter_tree()
	if room_id.begins_with("l3_boss_") and route is Layer3Route:
		var operator: String = (route as Layer3Route).boss_operator()
		room_title = str(BOSS_TITLES[operator])
		_inject_boss(str(BOSS_TEMPLATES[operator]))

## 在遭遇副本的第3波第一扇蓝门后追加单人Boss模板；不改共享资源。
func _inject_boss(template_id: String) -> void:
	if encounter == null or not encounter is Chapter5EncounterConfig:
		return
	var copy: Chapter5EncounterConfig = encounter.duplicate(true) as Chapter5EncounterConfig
	var waves: Array = copy.waves
	if waves.size() <= BOSS_WAVE:
		return
	var wave: Dictionary = waves[BOSS_WAVE] as Dictionary
	var gates: Dictionary = wave.get("gates", {}) as Dictionary
	var gate_ids: Array = gates.keys()
	gate_ids.sort()
	if gate_ids.is_empty():
		return
	var gate_id: String = str(gate_ids[0])
	(gates[gate_id] as Array).append(template_id)
	((wave.get("rosters", {}) as Dictionary).get(gate_id, []) as Array).append(Chapter5BossCatalog.roster(template_id))
	((wave.get("seeds", {}) as Dictionary).get(gate_id, []) as Array).append(float(template_id.hash() % 100000))
	copy.waves = waves
	encounter = copy

## 第三层白名单插曲：普通／难／高难门战图开战前冻结（30%、每房至多一次），候选按规则层3登记、回报按第三层；
## Boss、事件伏击与事件挑战照第四层口径排除。
func _install_interlude(battle: Chapter4Battle, tier: String) -> void:
	if boss_encounter or bool(get_meta(&"event_ambush_battle", false)) or _is_event_challenge():
		return
	if not BattleInterlude.eligible_tier(tier) or BattleInterlude.candidates_for(RULE_FLOOR, room_id, tier).is_empty():
		return
	var task: BattleInterludeTask = BattleInterludeTask.new()
	task.setup(self, RULE_FLOOR, room_id, tier, loot_key)
	add_child(task)
	task.attach_battle(battle)

## 第三层注册表。
func registry_path() -> String:
	return REGISTRY

## 第三层八房路线。
func _new_route() -> Chapter4Route:
	return Layer3Route.new()

## 第三层路线快照。
func _route_state() -> Dictionary:
	return GameState.battle_layer3_route_state

## 写回第三层路线快照。
func _store_route_state(state: Dictionary) -> void:
	GameState.battle_layer3_route_state = state

## 第三层房间序号接在第二层之后。
func _level_index_base() -> int:
	return Layer3Route.LAYER3_LEVEL_BASE

## 搜刮与关内掉落按第三层。
func reward_chapter() -> int:
	return RULE_FLOOR

## 永久统计按第三层。
func _unlock_floor() -> int:
	return RULE_FLOOR

## 第三层没有第四层的开场与博士传闻剧情。
func _entry_stories() -> Array[String]:
	return []

## Boss房出口不走路线候选，清场后固定通往第四层。
func _configure_exits() -> void:
	super._configure_exits()
	if str(descriptor.get("tier", "")) != "boss":
		return
	var gate: Node2D = get_node_or_null("LevelGate") as Node2D
	if gate == null:
		return
	gate.set("option_id", EXIT_TO_LAYER4)
	gate.set("next_level_path", CHAPTER4_ENTRY)
	gate.call("set_option_title", "第四层")
	if not room_cleared:
		gate.call("deactivate")

## Boss房清场后同普通门战一样列出搜刮。
func _on_room_completed(reason: String) -> void:
	var first: bool = not room_cleared
	super._on_room_completed(reason)
	if first and str(descriptor.get("tier", "")) == "boss":
		loot_ui.presentation_busy = true
		_show_loot_when_ready.call_deferred()

## Boss房出口进入第四层（清掉残留的第四层路线，入口按新种子开局）；其余出口走路线候选。
func take_exit(option_id: String, body: Node) -> bool:
	if option_id != EXIT_TO_LAYER4:
		return super.take_exit(option_id, body)
	if (loot_ui != null and loot_ui.presentation_busy) or not room_cleared or transition_started or body == null or not body.is_in_group(&"player"):
		return false
	# lint:ignore node_ref — mainline_level._enter_tree动态安装，真实换房测试验证其存在。
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null and not bool(squad.call("can_exit", body)):
		return false
	if squad != null:
		squad.call("save_party")
	transition_started = true
	loot_ui.close_loot()
	GameState.chapter4_route_state.clear()
	for gate: Node in exits:
		gate.call("deactivate")
	_leave_for_layer4.call_deferred()
	return true

## 换房成功才放弃未领搜刮；失败恢复出口。
func _leave_for_layer4() -> void:
	var error: Error = preload("res://scene/world/room_transition.gd").go(CHAPTER4_ENTRY)
	if error == OK:
		Chapter4Rewards.abandon(loot_key)
		return
	transition_started = false
	_configure_exits()
	push_error("第三层换房失败: %s (%d)" % [CHAPTER4_ENTRY, error])

## 直达试玩：各图独立打，打完回第三层初始房。
func _preview_exit_choices() -> Array[Dictionary]:
	return [{"id": "return_route", "title": "返回第三层初始房", "scene_path": "res://scene/battle/layer3/layer3_start.tscn"}]
