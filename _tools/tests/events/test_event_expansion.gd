## ===== 新事件真实场景：交易、许愿、单人无惩罚、残血敌人与精英伏击 =====
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var room: Node2D
var controller: Node
var combat: Node
var rewards: Script ## 运行时加载，避免命令行入口提前编译依赖链。

## 单例就绪后加载真实房间。
func _initialize() -> void:
	_run.call_deferred()

## 保留完整断言结果。
## 队伍与事件控制器初始化后冻结世界时间，逐步检验交易。
func enter(path: String, chapter: int = 4) -> void:
	check(change_scene_to_file(path) == OK,"load "+path)
	await adopt(chapter)

## 等待切场完成后接管新房间；伏击战场与返回原房复用。
func adopt(chapter: int = 4) -> void:
	await scene_changed
	room = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		manager.set("cinematic",false)
		manager.set("failed",false)
	room.get_node("UI").set("level_intro_playing",false)
	room.process_mode = Node.PROCESS_MODE_DISABLED
	controller = room.get_node_or_null("Chapter4Event")
	check(controller != null,"world controller installed")
	if controller != null:
		combat = controller.get("combat") as Node
		check(int(controller.get("chapter")) == chapter,"actual chapter context")

## 事件奖励只进入搜刮清单；按种类列出尚未领取的项目。
func loot(kind: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Dictionary in rewards.items(str(controller.get("key"))):
		if str(item["kind"]) == kind and not bool(item["claimed"]):
			result.append(item)
	return result

## 斗蛐蛐由当前主控出战；测试先把主控切到W。
func control_w() -> void:
	var manager: Node = room.get_node("MainlineSquad")
	var members: Array = manager.get("members")
	for index: int in range(members.size()):
		if gs.role_of(members[index]) == "w":
			manager.call("_select_member",index)

## 与真实物件交互两次，确认前不会执行交易。
func choose(action: String) -> void:
	for entry: Dictionary in controller.get("props"):
		if str(entry["action"]) != action:
			continue
		var actor: Node2D = controller.call("controlled_actor") as Node2D
		actor.global_position = (entry["node"] as Node2D).global_position+Vector2(0,20)
		controller.call("_process",0.0)
		check(bool(controller.call("try_interact")),"first physical key "+action)
		check(bool(controller.call("try_interact")),"confirm physical key "+action)
		return
	check(false,"physical choice exists "+action)

## 交换同样式三选一，真实去旧得新且不会重复。
func exchange_cases() -> void:
	gs.reset_run()
	gs.collectibles = {"C001":1,"C005":1,"C034":1}
	await enter("res://scene/events/chapter3_event_exchange.tscn",3)
	var key: String = str(controller.get("key"))
	var offers: Array = gs.chapter4_events[key]["exchange_offers"]
	check(offers.size() == 3,"three physical exchanges")
	var before: Dictionary = gs.collectibles.duplicate()
	await choose("exchange:0")
	check(not gs.collectibles.has(str(offers[0]["give_id"])) and not gs.collectibles.has(str(offers[0]["receive_id"])),"old relic handed over, new relic not dropped into inventory")
	var received: Array[Dictionary] = loot("collectible")
	check(received.size() == 1 and str(received[0]["collectible_id"]) == str(offers[0]["receive_id"]),"new relic waits in loot list")
	check(bool(gs.chapter4_events[key]["resolved"]),"exchange marks room resolved")
	check(gs.collectibles != before and bool(room.get("room_cleared")),"event can leave after one exchange")
	check((controller.get("props") as Array).size() == 1,"trade options disappear after choice")

## 许愿的三个实体选择与后端分类共用冻结候选。
func wish_cases() -> void:
	for index: int in range(3):
		gs.reset_run()
		await enter("res://scene/events/floor2_event_wish.tscn",2)
		check(not bool(room.get("room_cleared")),"wish waits for selection")
		check(str(controller.call("_description","wish:2")) == "ALL！","wish UI keeps chance hidden behind ALL choice")
		await choose("wish:%d" % index)
		var record: Dictionary = gs.chapter4_events[str(controller.get("key"))]
		check(bool(record["resolved"]) and bool(room.get("room_cleared")),"wish resolves and opens correct floor exit")
		check(gs.collectibles.is_empty(),"wish never grants directly")
		check(loot("collectible").size() == (1 if index < 2 else 2 if bool(record.get("wish_success",false)) else 0),"wish loot amount")

## 赛内单人索敌、Q禁用、技能开放与倒地无惩罚恢复。
func duel_cases() -> void:
	for tier: int in range(3):
		gs.reset_run()
		await enter("res://scene/chapter4/chapter4_event_duel.tscn")
		control_w()
		await choose("opponent:%d" % tier)
		var manager: Node = room.get_node("MainlineSquad")
		var members: Array = manager.get("members")
		var fighter: Node2D = combat.get("fighter") as Node2D
		check(bool(combat.get("active")) and not bool(room.get("room_cleared")),"duel starts and locks exits")
		check(get_nodes_in_group(&"player").size() == 1,"only appointed combatant is targetable")
		var controlled: int = int(manager.get("controlled_index"))
		manager.call("switch_control")
		check(int(manager.get("controlled_index")) == controlled,"Q cannot enlist spectators")
		for ai: Node in manager.get("_ais"):
			check(not bool(ai.get("enabled")),"spectator AI disabled")
		var snapshot: Array = combat.get("party_snapshot")
		var hp: float = float(fighter.get("current_hp"))
		fighter.set("current_hp",0.5)
		fighter.set("shield_cells",0.0)
		fighter.set("bomb_cells",0)
		if tier == 0:
			combat.call("_process",21.0)
			check(gs.originium_ingots == 0 and gs.collectibles.is_empty() and rewards.items(str(controller.get("key"))).is_empty(),"timeout has no reward and no charge")
		else:
			for enemy: Node2D in combat.get("enemies"):
				enemy.call("_take_damage",99999.0)
			combat.call("_process",0.0)
		check(not bool(combat.get("active")) and bool(room.get("room_cleared")),"duel ends without wave progression")
		check(is_equal_approx(float(fighter.get("current_hp")),hp),"duel restores entrant health")
		check(get_nodes_in_group(&"player").size() == members.size(),"spectators restored")
		for saved: Dictionary in snapshot:
			check((saved["actor"] as Node2D).visible == bool(saved["visible"]),"spectators return visible")
		var record: Dictionary = gs.chapter4_events[str(controller.get("key"))]
		if tier == 1:
			var effects: Array[Dictionary] = loot("effect")
			check(effects.size() == 1 and (effects[0]["options"] as Array).size() == 4,"middle tier gives one four-choice loot item")
			check(loot("currency").is_empty() and loot("collectible").is_empty(),"middle tier not extra money or relic")
		if tier == 2:
			check(loot("collectible").size() == 1 and loot("currency").is_empty() and gs.collectibles.is_empty(),"top tier gives one rare relic via loot only")
		await process_frame
	gs.reset_run()
	await enter("res://scene/chapter4/chapter4_event_duel.tscn")
	gs.w_bomb_unlocked = true
	control_w()
	await choose("opponent:0")
	var fighter: Node2D = combat.get("fighter") as Node2D
	fighter.set("bomb_cells",1)
	check(bool(fighter.call("try_place_time_bomb")),"event combat opens W skill instead of consuming E as dialogue")
	var enemy: Node2D = combat.get("enemies")[0]
	check(enemy.call("_find_player") == fighter,"real enemy selects sole fighter")
	for node: Node in combat.get("enemies"):
		node.call("_take_damage",99999.0)
	combat.call("_process",0.0)
	var coins: Array[Dictionary] = loot("currency")
	check(coins.size() == 1 and int(coins[0]["amount"]) == 12 and gs.originium_ingots == 0 and loot("collectible").is_empty(),"low tier victory queues money only")
	await process_frame
	for node: Node in room.get_children():
		check(node.get_script() == null or not str(node.get_script().resource_path).ends_with("w_time_bomb.gd"),"duel clears lingering bombs before restoring party")
	gs.reset_run()
	await enter("res://scene/chapter4/chapter4_event_duel.tscn")
	control_w()
	await choose("opponent:0")
	fighter = combat.get("fighter") as Node2D
	fighter.call("force_down")
	await process_frame
	check(not bool(combat.get("active")) and not bool(fighter.get("is_downed")),"defeat revives instead of game over or automatic teammate combat")
	check(not bool(room.get_node("MainlineSquad").get("failed")),"one-person defeat is not campaign failure")

## 放开真实物理帧，用普通射击输入伤害擂台敌人，旁观队友保持不参与。
func live_duel_case() -> void:
	gs.reset_run()
	await enter("res://scene/chapter4/chapter4_event_duel.tscn")
	var manager: Node = room.get_node("MainlineSquad")
	manager.call("_start_combat")
	control_w()
	await choose("opponent:0")
	var fighter: Node2D = combat.get("fighter") as Node2D
	fighter.global_position = Vector2(72,85)
	fighter.set("dev_invincible",true)
	var enemy: Node2D = combat.get("enemies")[0]
	var before: float = float(enemy.get("current_hp"))
	room.get_node("UI").set_process(false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	Input.action_press("shoot_right")
	for frame: int in range(75):
		await physics_frame
	Input.action_release("shoot_right")
	check(is_instance_valid(enemy) and float(enemy.get("current_hp")) < before,"real input and physical projectile damage opponent")
	check(bool(combat.get("active")) and float(combat.get("seconds_left")) < 20.0,"real gameplay advances duel timer")
	check((controller.get("_objective") as Control).visible and (controller.get("prompt") as Label).text.is_empty(), "duel clock replaces the text prompt")
	check(is_equal_approx(float(combat.get("time_limit")), 20.0), "clock uses the chosen duel tier")
	for actor: Node2D in manager.get("members"):
		if actor != fighter:
			check(not actor.visible and actor.process_mode == Node.PROCESS_MODE_DISABLED,"spectators stay disabled during live physics")
	combat.call("finish",false)
	room.process_mode = Node.PROCESS_MODE_DISABLED

## 残血敌人选择前中立，选择战斗即启用原实例，杀光后不追加波次。
func infighting_cases() -> void:
	for floor_number: int in [2,3]:
		gs.reset_run()
		await enter("res://scene/events/%s_event_infighting.tscn" % ("floor2" if floor_number == 2 else "chapter3"),floor_number)
		var ids: Array[int] = []
		for enemy: Node2D in combat.get("enemies"):
			ids.append(enemy.get_instance_id())
			check(not enemy.is_in_group(&"enemy") and float(enemy.get("current_hp")) < float(enemy.get("max_hp")),"wounded enemies visible before choice")
		await choose("infight_fight")
		controller.call("_process", 0.0)
		check(int(combat.get("remaining")) == ids.size() and (controller.get("_objective") as Control).visible, "markers follow the live enemy roster")
		var initial: Dictionary = {"w": 0, "kingslayer": 2, "skull": 9}
		gs.effect_pool_state["starvation"] = initial.duplicate()
		var engine: Script = load("res://scene/items/effect_pool_engine.gd") as Script
		var events: Script = load("res://scene/chapter4/chapter4_events.gd") as Script
		var key: String = str(controller.get("key"))
		var expected: Dictionary = engine.call("generate", {"chapter": floor_number, "stage": "final", "pool_type": "build", "size": 3, "lv4_enabled": false, "role_effects": gs.effect_table(), "unlocked": gs.unlocked_roles(), "starvation": initial}, events.call("random_for", key, 772))
		var index: int = 0
		for enemy: Node2D in combat.get("enemies"):
			check(enemy.get_instance_id() == ids[index] and enemy.is_in_group(&"enemy") and enemy.process_mode == Node.PROCESS_MODE_INHERIT,"same instances immediately become hostile")
			enemy.call("_take_damage",99999.0)
			index += 1
		combat.call("_process",0.0)
		check(bool(room.get("room_cleared")) and loot("currency").size() == 1 and gs.originium_ingots == 0,"only existing enemies needed for completion and reward")
		var effects: Array[Dictionary] = loot("effect")
		check(effects.size() == 1 and (effects[0]["options"] as Array).size() == 3,"infighting offers modest three-choice loot")
		check(effects[0]["options"] == expected["effect_ids"],"combat event uses shared starvation weights")
		check(gs.effect_pool_state["starvation"] == expected["starvation"],"combat event persists generated starvation counters")
		var frozen: Dictionary = gs.effect_pool_state.duplicate(true)
		controller.call("_combat_finished",true)
		check(gs.effect_pool_state == frozen,"resolved combat cannot generate or count twice")
		check(rewards.effect_options(key,str(effects[0]["id"])) == effects[0]["options"] and gs.effect_pool_state == frozen,"combat reward cache does not update counters")
		check(rewards.claim_effect(key,str(effects[0]["id"]),str(effects[0]["options"][0])),"combat event effect can be claimed")
		check(gs.effect_pool_state == frozen,"combat reward claim does not update counters")
		await process_frame

## 不介入内讧的少量受伤不会击倒，也不可能反向治疗。
func infighting_leave_case() -> void:
	gs.reset_run()
	await enter("res://scene/events/floor2_event_infighting.tscn",2)
	var actor: Node2D = controller.call("controlled_actor") as Node2D
	actor.set("current_hp",0.25)
	await choose("infight_leave")
	check(float(actor.get("current_hp")) > 0.0 and float(actor.get("current_hp")) <= 0.25,"leaving at critical health never kills or heals")
	check(bool(room.get("room_cleared")) and not bool(combat.get("active")),"leave bypasses combat safely")

## 少女的救与不救：不救安全离开，救助只刷一波全精英。
func ambush_cases() -> void:
	gs.reset_run()
	await enter("res://scene/chapter4/chapter4_event_ambush.tscn")
	check(str(room.get("room_title")) == "受伤少女","event title does not reveal ambush")
	check(str(controller.call("_description","decline")) == "冷血在战场上是必要的。","leave option uses requested story wording")
	check(str(controller.call("_description","rescue")) == "扶她起来，看看伤势。","rescue does not preview a combat consequence")
	await choose("decline")
	check(bool(room.get("room_cleared")) and not bool(combat.get("active")),"decline leaves without combat")
	gs.reset_run()
	await enter("res://scene/chapter4/chapter4_event_ambush.tscn")
	await choose("rescue")
	await adopt()
	check(room.scene_file_path.ends_with("chapter4_event_ambush_battle.tscn") and room.get("map_size") == Vector2i(24,24),"rescue moves to independent 24x24 battlefield")
	check(room.get_node_or_null("TacticalPlatform") != null,"battlefield has one platform")
	for frame: int in range(4):
		await process_frame
	check(bool(combat.get("active")) and (combat.get("enemies") as Array).size() == 8,"rescue spawns exactly one elite crowd")
	for enemy: Node2D in combat.get("enemies"):
		check(bool(enemy.get("is_elite")),"ambush enemy is real elite")
		enemy.call("_take_damage",99999.0)
	combat.call("_process",0.0)
	await adopt()
	check(room.scene_file_path.ends_with("chapter4_event_ambush.tscn"),"victory returns to original event room")
	check(bool(room.get("room_cleared")) and not bool(combat.get("active")),"no second wave after crowd defeated")
	await process_frame

## 使用所有真实入口，退出前释放音频避免头less驱动退出警告。
func _run() -> void:
	gs = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd")
	await exchange_cases()
	await wish_cases()
	await duel_cases()
	await live_duel_case()
	await infighting_cases()
	await infighting_leave_case()
	await ambush_cases()
	current_scene.queue_free()
	await process_frame
	gs.reset_run()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	print("EVENT_EXPANSION_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
