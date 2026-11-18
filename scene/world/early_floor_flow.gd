## ===== 前三层房间接线：复用搜刮、商店和原剧情开门时序 =====
extends Node
class_name EarlyFloorFlow

var room: Node2D = null ## 原关卡根，保持现有名字与资源不变。
var route: EarlyFloorRoute = null ## 空值代表独立场景试玩或第一层线性房。
var chapter: int = 1 ## 所属层。
var loot_key: String = "" ## 整局房间结算身份，重试不重发。
const CHAPTER4_ENTRY: String = "res://scene/chapter4/chapter4_room.tscn" ## 第三章末关出口 → 第四章路线入口。
var loot_ui: Chapter4LootUI = null ## 共用候选、详情和余额界面。
var event_controller: Node = null ## 早层实体事件与普通搜刮互斥。
var shop_ui: Chapter4ShopUI = null ## 共用商品与存钱罐界面。
var options: Array[Dictionary] = [] ## 当前出口真实候选。
var gates: Array[Node2D] = [] ## 旧出口与新增分支出口。
var transitioning: bool = false ## 同帧双出口只能成功一次。
var completed: bool = false ## 清场事件只结算一次。

## UI就绪时安装，早于延迟入场检查点；不改变教程或第四章。
static func install(target: Node2D) -> void:
	if target.get("start_floor") != null and int(target.get("start_floor")) != 3:
		return
	var path: String = RunMode.canonical(target.scene_file_path)
	if target.has_node("EarlyFloorFlow") or not (path.begins_with("res://scene/events/") or path.begins_with("res://scene/floor1/") or path.begins_with("res://scene/floor2/") or path.begins_with("res://scene/chapter3/") or path == "res://scene/pompeii_reward.tscn" or path.get_file().begins_with("chapter4_shop_floor") and not path.ends_with("floor4.tscn")):
		return
	var flow: EarlyFloorFlow = EarlyFloorFlow.new()
	flow.name = "EarlyFloorFlow"
	flow.room = target
	target.add_child(flow)
	flow.prepare()

## 按场景身份恢复路线；直达普通房不捏造正式已选路径。
func prepare() -> void:
	var identity: String = RunMode.canonical(room.scene_file_path)
	var id: String = (identity if identity == RunMode.LAYER1_BOSS_ROOM else RunMode.content_scene(room.scene_file_path)).get_file().get_basename()
	chapter = 3 if id.begins_with("chapter3_") or id.ends_with("shop_floor3") else 2 if id.begins_with("floor2_") or id.ends_with("shop_floor2") else 1
	if room.get("event_floor") != null:
		chapter = int(room.get("event_floor"))
	var candidate: EarlyFloorRoute = EarlyFloorRoute.new()
	var restored: bool = not GameState.early_floor_route_state.is_empty() and candidate.restore(GameState.early_floor_route_state)
	if restored and str(candidate.current_room().get("scene_path", "")) == identity:
		route = candidate
	elif id == "chapter3_reward0":
		var previous_shop: bool = restored and ((candidate.chapter == 2 and candidate.has_visited_shop()) or (candidate.chapter == 3 and candidate.prior_floor_shop))
		var route_version: int = EarlyFloorRoute.BATTLE_LAYER2_VERSION if RunMode.is_battle() else EarlyFloorRoute.ROUTE_VERSION
		candidate.start(chapter, int(Time.get_unix_time_from_system() * 1000.0), true, route_version, previous_shop)
		route = candidate
	if route != null:
		GameState.early_floor_route_state = route.capture()
		GameState.current_level_index = (7 if chapter == 2 else 16) + route.visited.size() - 1
	loot_key = "early:%d:%s" % [chapter, id]
	## 同层第二次进入同一商店时使用新的结算身份，库存重新生成。
	var repeats: int = route.visited.count(route.visited.back()) if route != null and not route.visited.is_empty() else 1
	if repeats > 1:
		loot_key += ":%d" % repeats
	var gate: Node2D = room.get_node_or_null("LevelGate") as Node2D
	if gate != null:
		gates.append(gate)
		gate.connect("gate_activated", _sync_gates)
	var spare: Node = room.get_node_or_null("LevelGateRight")
	if spare != null:
		spare.call("deactivate")
	if id == "floor1_4" and gate != null:
		gate.set("next_level_path", RunMode.AFTER_FLOOR1 if RunMode.is_battle() else _floor1_safety_path())
	if id == "pompeii_reward" and gate != null and RunMode.is_battle():
		var destination: String = _floor1_safety_path()
		var saved_loot: Dictionary = GameState.chapter4_loot.get(loot_key, {})
		## 已开过旧版备战箱的中断局仍可到原补给房领取第二件藏品。
		if destination.ends_with("/floor1_reward.tscn") and str(saved_loot.get("tier", "")) != "reward":
			destination = RunMode.LAYER1_BOSS_ROOM
		gate.set("next_level_path", destination)
	if id in ["floor1_4", "pompeii_reward"] and gate != null and str(gate.get("next_level_path")).contains("/events/"):
		_label_gate(gate, "未知的区域")
	if id in ["floor1_0", "floor1_tutorial_reward"] and gate != null:
		if GameState.floor1_parallel_path.is_empty():
			GameState.floor1_parallel_path = "res://scene/floor1/floor1_%d.tscn" % randi_range(1, 2)
		gate.set("next_level_path", GameState.floor1_parallel_path)
	if id == "floor1_reward" and gate != null and RunMode.is_battle():
		gate.set("next_level_path", _battle_floor1_safety_exit())
	if route != null:
		options = route.choices()
		if not options.is_empty() and gate != null:
			gate.set("next_level_path", str(options[0]["scene_path"]))
			_label_gate(gate, (preload("res://scene/world/room_presentation.gd") as Script).area_label(str(options[0]["tier"])))
		if options.size() > 1 and gate != null:
			var right: Area2D = Area2D.new()
			right.name = "EarlyRouteRight"
			right.set_script(load("res://scene/world/level_gate.gd"))
			var origin: Vector2 = gate.position
			gate.position = _exit_position(origin + Vector2(-56, 0), origin)
			right.position = _exit_position(origin + Vector2(56, 0), origin, gate.position)
			right.set("gate_radius", 12.0)
			right.set("next_level_path", str(options[1]["scene_path"]))
			room.add_child(right)
			gates.append(right)
			_label_gate(right, (preload("res://scene/world/room_presentation.gd") as Script).area_label(str(options[1]["tier"])))
	if id.begins_with("chapter4_shop_floor") and gate != null and options.is_empty():
		gate.set("next_level_path", "res://scene/floor2/floor2_arena.tscn" if chapter == 2 else "res://scene/chapter3/chapter3_heart.tscn")
	if id == "chapter4_shop_floor1" and gate != null:
		gate.set("next_level_path", _floor1_avenue_path())
	if RunMode.canonical(room.scene_file_path) == RunMode.LAYER2_BOSS_ROOM and gate != null and options.is_empty():
		## 第三章末关（百夫长）打完不再弹 VICTORY：出口接第四章路线入口，队伍与成长照常带过去。
		## 进入 2-8 说明本局还没开始第四章，清掉可能残留的旧路线，入口会按新种子开局。
		GameState.chapter4_route_state.clear()
		gate.set("next_level_path", CHAPTER4_ENTRY)
		## 战斗模式：第二层（第3章）Boss之后先进第三层，第三层Boss房再接第四层。
		if RunMode.is_battle():
			GameState.battle_layer3_route_state.clear()
			gate.set("next_level_path", RunMode.LAYER3_START)
	if room.get("room_id") != null and str(room.get("room_id")).begins_with("event_"):
		loot_ui = Chapter4LootUI.new()
		loot_ui.room_key = loot_key
		loot_ui._room = room
		room.add_child(loot_ui)
		if options.is_empty() and gate != null:
			var after_floor1: String = _battle_floor1_safety_exit() if RunMode.is_battle() else "res://scene/floor2/floor2_start.tscn"
			gate.set("next_level_path", after_floor1 if chapter == 1 else "res://scene/floor2/floor2_arena.tscn" if chapter == 2 else "res://scene/chapter3/chapter3_heart.tscn")
		_setup_event()
	elif id.begins_with("chapter4_shop_floor"):
		_setup_shop()
	else:
		loot_ui = Chapter4LootUI.new()
		loot_ui.room_key = loot_key
		loot_ui._room = room
		room.add_child(loot_ui)
		if room.get("reward_room") != true:
			var spawner: Node = room.get_node_or_null("WaveSpawner")
			if spawner != null:
				spawner.connect("all_waves_cleared", complete_combat)
				_install_interlude(spawner, id)

## P4分层战斗插曲：只给本层已审核白名单内的普通/难/高难战斗图冻结一次计划（教程、Boss、事件不在白名单）。
func _install_interlude(spawner: Node, id: String) -> void:
	var tier: String = str(route.current_room().get("tier", "normal")) if route != null else str((preload("res://scene/world/early_floor_route.gd") as Script).call("tier_for_path", RunMode.canonical(room.scene_file_path)))
	if not BattleInterlude.eligible_tier(tier) or BattleInterlude.candidates_for(chapter, id, tier).is_empty():
		return
	var task: BattleInterludeTask = BattleInterludeTask.new()
	task.setup(room, chapter, id, tier, loot_key)
	room.add_child(task)
	task.attach_spawner(spawner)

## 已从一层关底进入安全槽的旧档继续前往二层；新路线由安全槽进入关底。
func _battle_floor1_safety_exit() -> String:
	return RunMode.AFTER_FLOOR1 if GameState.chapter4_loot.has("early:1:floor1_4") else RunMode.LAYER1_BOSS_ROOM

## 一层安全槽按局抽签：剧情模式在关底后，战斗模式在关底前。
func _floor1_safety_path() -> String:
	var key: String = "route:floor1_workshop"
	if not GameState.chapter4_events.has(key):
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EarlyFloorRoute.REGISTRY))
		var rules: Dictionary = data.get("event_rules", {})
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.randomize()
		var chosen: bool = rng.randf() < clampf(float(rules.get("floor1_chance", 0.35)), 0.0, 1.0)
		GameState.chapter4_events[key] = {"scene_path": "res://scene/events/floor1_event_workshop.tscn" if chosen else "res://scene/floor1/floor1_reward.tscn"}
	return str(GameState.chapter4_events[key]["scene_path"])

## 第一层商店之后的大道：剧情模式固定皇后大道；战斗模式在皇后大道与东南巢穴中按局抽一张，重试不重抽。
func _floor1_avenue_path() -> String:
	if not RunMode.is_battle():
		return RunMode.FLOOR1_AVENUES[0]
	var key: String = "route:floor1_avenue"
	if not GameState.chapter4_events.has(key):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.randomize()
		GameState.chapter4_events[key] = {"scene_path": RunMode.FLOOR1_AVENUES[rng.randi_range(0, RunMode.FLOOR1_AVENUES.size() - 1)]}
	return str(GameState.chapter4_events[key]["scene_path"])

## 事件控制器只在本层路线和账目身份就绪后安装。
func _setup_event() -> void:
	room.set("loot_key", loot_key)
	var spawner: Node = room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set("enabled", false)
		spawner.set_process(false)
	event_controller = (load("res://scene/chapter4/chapter4_event.gd") as Script).new()
	event_controller.name = "Chapter4Event"
	room.add_child(event_controller)
	room.set("event_controller", event_controller)
	event_controller.call("setup", room)

## 事件完成只开放现有出口，不生成普通搜刮、治疗与额外源石锭。
func complete_event() -> void:
	completed = true
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("request_reward_exit")
	for gate: Node in gates:
		if not str(gate.get("next_level_path")).is_empty():
			gate.call("activate")
## 出口标签仅显示区域类别，随信标显示；原始地图名仍留在路线注册表。
func _label_gate(gate: Node2D, title: String) -> void:
	var label: Label = Label.new()
	label.name = "RouteTitle"
	label.position = Vector2(-48, 22)
	label.size = Vector2(96, 36)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
	label.add_theme_font_size_override("font_size", 10)
	label.text = title
	label.hide()
	gate.add_child(label)

## 旧剧情只开启原门；同步开放同一时刻的所有分支。
func _sync_gates() -> void:
	for gate: Node2D in gates:
		var label: CanvasItem = gate.get_node_or_null("RouteTitle") as CanvasItem
		if label != null:
			label.show()
		if not bool(gate.get("gate_active")):
			gate.call("activate")

## 只按本层难度发基础搜刮，没有蓝门就没有据点奖励。
func complete_combat() -> void:
	if completed:
		return
	completed = true
	if loot_ui != null:
		loot_ui.presentation_busy = true
	var tier: String = str(route.current_room().get("tier", "normal")) if route != null else str((preload("res://scene/world/early_floor_route.gd") as Script).call("tier_for_path", RunMode.canonical(room.scene_file_path)))
	if RunMode.canonical(room.scene_file_path) == RunMode.LAYER1_BOSS_ROOM:
		tier = "boss" ## 第一层关底不在选路注册表，按Boss搜刮结算。
	if tier not in ["normal", "hard", "extreme", "boss"]:
		tier = "normal"
	## 奖励与解锁按规则层结算：剧情模式为章节，战斗模式为所在层。
	var loot: Dictionary = Chapter4Rewards.ensure_loot(loot_key, tier, 0, 0, Chapter4Rewards.room_seed(loot_key), RunMode.rule_floor(chapter))
	BattleInterlude.append_loot(loot_key)
	Chapter4Rewards.append_boss_drops(loot_key)
	PermanentUnlocks.on_battle_cleared(tier, RunMode.rule_floor(chapter), false)
	if chapter == 1:
		var kept: Array = []
		var effect_seen: bool = false
		for item: Dictionary in loot.get("items", []):
			if str(item["kind"]) == "effect":
				if effect_seen:
					continue
				effect_seen = true
			kept.append(item)
		loot["items"] = kept
	_apply_clear()
	_open_loot.call_deferred()

## 清房恢复沿用藏品数值，只对实际玩家结算一次。
func _apply_clear() -> void:
	var loot: Dictionary = GameState.chapter4_loot.get(loot_key, {})
	if bool(loot.get("clear_effects_applied", false)):
		return
	loot["clear_effects_applied"] = true
	var amount: float = float(loot.get("clear_heal", 0.0))
	if amount > 0.0:
		for actor: Node in get_tree().get_nodes_in_group("player"):
			if actor is Player:
				(actor as Player).receive_healing(amount, false)

## 先让清场救援和必要剧情结束，再弹出搜刮页。
func _open_loot() -> void:
	while is_inside_tree() and not transitioning:
		var squad: Node = room.get_node_or_null("MainlineSquad")
		var hud: Node = room.get_node_or_null("UI")
		var title_playing: bool = hud != null and bool(hud.get("level_intro_playing"))
		if (squad == null or not bool(squad.get("cinematic"))) and not title_playing:
			break
		await get_tree().process_frame
	if is_inside_tree() and not transitioning and loot_ui != null:
		var path: String = room.scene_file_path
		var story_id: String = "chapter3_outro" if RunMode.content_scene(path) == RunMode.LAYER2_BOSS_ROOM else "ch3_sentinel_outro" if path == RunMode.LAYER2_SENTINEL_ROOM else "ch3_piercer_outro" if path == RunMode.LAYER2_PIERCER_ROOM else ""
		await loot_ui.present_after_clear(story_id)

## 第一层单人商店和两层路线商店共用库存与永久银行。
func _setup_shop() -> void:
	var spawner: Node = room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set("enabled", false)
		spawner.set_process(false)
	Chapter4Shop.ensure_shop(loot_key, Chapter4Rewards.room_seed(loot_key))
	shop_ui = Chapter4ShopUI.new()
	shop_ui.room_key = loot_key
	shop_ui._room = room
	room.add_child(shop_ui)
	if gates.size() > 1 and options.size() < 2:
		gates[1].call("deactivate")
	if not gates.is_empty():
		gates[0].call_deferred("activate")

## 仅接管正式分支或第一层商店，旧单线出口继续保存原单人状态。
func handles_exit() -> bool:
	return route != null or shop_ui != null or event_controller != null or (loot_ui != null and loot_ui.presentation_busy)

## 校验主控并原子提交，失败恢复路线与出口，禁止物理回调内换树。
func take_exit(gate: Node, body: Node) -> void:
	if event_controller != null and bool(event_controller.call("blocks_exit")):
		return
	if (loot_ui != null and loot_ui.presentation_busy) or transitioning or body == null or not body.is_in_group("player") or not bool(gate.get("gate_active")):
		return
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null and not bool(squad.call("can_exit", body)):
		return
	if squad != null:
		squad.call("save_party")
	else:
		GameState.save_player_state(float(body.get("current_hp")), float(body.get("shield_cells")), body.call("capture_role_state"))
	var previous: Dictionary = GameState.early_floor_route_state.duplicate(true)
	var destination: String = str(gate.get("next_level_path"))
	if route != null and not options.is_empty():
		var index: int = gates.find(gate)
		if index < 0 or index >= options.size() or not route.choose(str(options[index]["id"])):
			return
		GameState.early_floor_route_state = route.capture()
	if destination.is_empty():
		return
	if route != null:
		GameState.current_level_index = (7 if chapter == 2 else 16) + route.visited.size() - 1
	transitioning = true
	_transition.call_deferred(destination, previous)

## 真正换房成功后才放弃未领奖励；失败时保持可再次交互。
func _transition(destination: String, previous: Dictionary) -> void:
	if loot_ui != null:
		loot_ui.close_loot()
	if shop_ui != null:
		shop_ui.close_shop()
	var error: Error = preload("res://scene/world/room_transition.gd").go(destination)
	if error == OK:
		if shop_ui != null:
			Chapter4Shop.award_empty_receipt(loot_key)
		Chapter4Rewards.abandon(loot_key)
	else:
		GameState.early_floor_route_state = previous
		if route != null:
			GameState.current_level_index = (7 if chapter == 2 else 16) + (previous.get("visited", []) as Array).size() - 1
		if route != null:
			route.restore(previous)
		transitioning = false
		push_error("Early floor transition failed: %s (%d)" % [destination, error])

## 商人和存钱罐附近的Enter支持W单人以及实际队伍主控。
func _input(event: InputEvent) -> void:
	if shop_ui != null:
		shop_ui.try_interact(event)

## 从原出口附近的完整三格地面挑选分支，避开墙、高台与重叠触发区。
func _exit_position(desired: Vector2, origin: Vector2, avoid: Vector2 = Vector2.INF) -> Vector2:
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return origin
	var best: Vector2 = origin
	var score: float = INF
	var base: Vector2i = ground.local_to_map(ground.to_local(room.to_global(origin)))
	for y: int in range(base.y - 6, base.y + 7):
		for x: int in range(base.x - 6, base.x + 7):
			var candidate: Vector2 = room.to_local(ground.to_global(ground.map_to_local(Vector2i(x, y))))
			if avoid != Vector2.INF and candidate.distance_to(avoid) < 96.0:
				continue
			var clear: bool = true
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var data: TileData = ground.get_cell_tile_data(Vector2i(x + dx, y + dy))
					if data == null or data.get_collision_polygons_count(0) > 0:
						clear = false
					elif ground.tile_set.get_physics_layers_count() > 1 and data.get_collision_polygons_count(1) > 0:
						clear = false
			if clear and candidate.distance_squared_to(desired) < score:
				best = candidate
				score = candidate.distance_squared_to(desired)
	return best
