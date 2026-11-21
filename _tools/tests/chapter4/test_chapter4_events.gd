## ===== 事件房：真实角色、实体按键、代价持久与原位高难跳转 =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## 延迟读取autoload。
var backend: Script = null ## 延迟加载避免单例预编译依赖。
var room: Node2D = null ## 当前真实房间。
var controller: Node = null ## 世界交互控制器。
var rewards: Script = null ## 事件奖励进入的搜刮清单。

## autoload就绪后开始。
func _initialize() -> void:
	_run.call_deferred()

## 保留所有失败，而不是提前退出掩盖后续断言。
## 打开真实房间并等待队伍恢复/检查点；随后冻结战斗时间便于确定性验证。
func enter(id: String) -> void:
	change_scene_to_file("res://scene/chapter4/chapter4_%s.tscn" % id)
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(10):
		await process_frame
	var squad: Node = room.get_node("MainlineSquad")
	squad.set("cinematic",false)
	room.get_node("UI").set("level_intro_playing",false)
	room.process_mode = Node.PROCESS_MODE_DISABLED
	controller = room.get_node_or_null("Chapter4Event")

## 事件奖励只排进搜刮清单；按种类合计尚未领取的数量。
func queued(kind: String) -> float:
	var total: float = 0.0
	for item: Dictionary in rewards.items(str(controller.get("key"))):
		if str(item["kind"]) == kind and not bool(item["claimed"]):
			total += float(item["amount"]) if kind == "currency" else 1.0
	return total

## 模拟玩家在搜刮面板领完全部奖品，效果项取第一个候选。
func claim_loot(key: String) -> void:
	for item: Dictionary in rewards.items(key):
		if bool(item["claimed"]):
			continue
		if str(item["kind"]) == "effect":
			rewards.claim_effect(key,str(item["id"]),str(item["options"][0]))
		else:
			rewards.claim_item(key,str(item["id"]))

## 当前真实站立主控。
func actor() -> Node2D:
	return controller.call("controlled_actor") as Node2D

## 把主控放在实物脚前，按实际输入函数发送E而非直接调用交易后端。
func approach(action: String) -> void:
	for row: Dictionary in controller.get("props"):
		if str(row["action"]) == action:
			actor().global_position = (row["node"] as Node2D).global_position + Vector2(0,20)
			controller.call("_process",0.0)
			return
	check(false,"requested physical prop exists: " + action)

## 单次按键，echo显式可控用于长按回归。
func press(echo: bool = false, keycode: Key = KEY_E) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	event.echo = echo
	controller.call("_input",event)

## 真实付血：主控限定、二次确认、护盾不参与、不可扣倒、重进不重复。
func dispute_cases() -> void:
	state.reset_run()
	await enter("event_dispute")
	check(bool(room.get("reward_room")) and not bool(room.get_node("WaveSpawner").get("enabled")),"event room stops hostile waves")
	check(not bool(room.get("room_cleared")),"unresolved dispute keeps exits shut")
	check(state.chapter4_loot.is_empty(),"event grants no automatic reward-room collectible")
	var members: Array = room.get_node("MainlineSquad").get("members")
	for member: Node in members:
		member.set("current_hp",2.0)
		member.set("shield_cells",2.0)
	state.originium_ingots = 0
	approach("blood")
	var original_actor: Node2D = actor()
	original_actor.position = Vector2(144,130)
	press()
	check(state.originium_ingots == 0,"E away from props never trades")
	approach("blood")
	press()
	check(state.originium_ingots == 0,"first E only confirms price and consequence")
	press(true)
	check(state.originium_ingots == 0,"key repeat cannot confirm transaction")
	press(false,KEY_ESCAPE)
	check(str(controller.get("pending_action")).is_empty(),"Escape cancels confirmation")
	approach("blood")
	members[1].set("current_hp",0.5)
	press()
	press()
	check(state.originium_ingots == 0 and float(members[0].get("current_hp")) == 2.0,"insufficient party HP refuses entire transaction atomically")
	members[1].set("current_hp",2.0)
	press()
	press()
	check(state.originium_ingots == 0 and is_equal_approx(queued("currency"),12.0),"fourth-layer blood exchange queues configured money in loot")
	for member: Node in members:
		check(is_equal_approx(float(member.get("current_hp")),1.5) and is_equal_approx(float(member.get("shield_cells")),2.0),"blood cost bypasses shield and charges every standing role")
	check(bool(room.get("room_cleared")),"resolved dispute opens physical exits")
	press()
	press()
	check(is_equal_approx(queued("currency"),12.0),"resolved event cannot pay twice")
	state.restore_room_checkpoint()
	await enter("event_dispute")
	check(is_equal_approx(queued("currency"),12.0) and bool(room.get("room_cleared")),"reload retains resolved branch without duplicating loot")
	for member: Node in room.get_node("MainlineSquad").get("members"):
		check(is_equal_approx(float(member.get("current_hp")),1.5),"retry does not refund health price")

## 工作台只陈列尚有负面的效果；移除负面和重构均同步本局与检查点。
func workshop_cases() -> void:
	state.reset_run()
	state.role_effect_levels = {"w":{"w_damage":2},"kingslayer":{},"skull":{}}
	await enter("event_workshop")
	# Use canonical IDs discovered from the actual catalog instead of guessing role prefixes.
	var catalog: Script = load("res://scene/items/effect_catalog.gd") as Script
	var w_series: String = "w_surprise"
	var ks_series: String = str(catalog.call("series_ids_for","kingslayer")[0])
	state.role_effect_levels = {"w":{w_series:2},"kingslayer":{ks_series:1},"skull":{}}
	state.room_checkpoint["role_effects"] = state.role_effect_levels.duplicate(true)
	state.originium_ingots = 20
	check(bool(room.get("room_cleared")),"workshop allows leaving without paying")
	approach("wash_open")
	press()
	check(str(controller.get("display_mode")) == "wash","workbench opens physical floor effect plaques")
	approach("wash:w:"+w_series)
	press()
	press()
	check(state.originium_ingots == 16 and state.owned_effect_level("w",w_series) == 2 and state.effect_drawbacks_removed(w_series),"real workbench removes downside at unchanged workshop price")
	state.restore_room_checkpoint()
	check(state.effect_drawbacks_removed(w_series) and state.owned_effect_level("w",w_series) == 2,"checkpoint retains level and negative removal")
	check(not backend.call("wash",str(controller.get("key")),"w",w_series),"removed downside cannot be charged twice")
	state.role_effect_levels = {"w":{w_series:2},"kingslayer":{ks_series:1},"skull":{}}
	state.room_checkpoint["role_effects"] = state.role_effect_levels.duplicate(true)
	approach("restructure")
	press()
	press()
	var record: Dictionary = backend.call("state",str(controller.get("key")))
	check(bool(record["restructured"]),"real machine performs free restructure once")
	check(state.originium_ingots == 16,"restructure is free")
	var result: Dictionary = record.get("restructure_result",{})
	check(str(result["up"]["series"]) != str(result["down"]["series"]),"upgrade and downgrade cannot select same series")
	var snapshot: Dictionary = state.role_effect_levels.duplicate(true)
	state.restore_room_checkpoint()
	check(state.role_effect_levels == snapshot,"retry retains deliberate downgrade/removal")
	check((backend.call("restructure",str(controller.get("key"))) as Dictionary).is_empty(),"restructure cannot repeat in same room")
	var capacity_series: String = ""
	for candidate: Variant in catalog.call("series_ids_for","w"):
		if float(catalog.call("stat",str(candidate),1,"capacity")) > 0.0:
			capacity_series = str(candidate)
			break
	check(not capacity_series.is_empty(),"canonical W capacity effect exists")
	state.role_effect_levels = {"w":{capacity_series:1},"kingslayer":{},"skull":{}}
	state.originium_ingots = 20
	actor().set("bomb_cells",3)
	check(not backend.call("wash",str(controller.get("key")),"w",capacity_series) and state.originium_ingots == 20,"positive capacity series cannot be charged")
	check(state.owned_effect_level("w",capacity_series) == 1 and int(actor().get("bomb_cells")) == 3,"refused service preserves capacity and current stock")
	state.w_bomb_unlocked = true
	actor().set("bomb_cells",2)
	check(not actor().call("try_place_time_bomb") and int(actor().get("bomb_cells")) == 2,"physical E polling cannot consume W skill in event room")
	state.role_effect_levels = {"w":{w_series:1},"kingslayer":{},"skull":{}}
	check((backend.call("restructure_pairs") as Array).is_empty(),"one series cannot pay its own downgrade")
	var maximum: int = int(catalog.call("max_level",w_series))
	state.role_effect_levels = {"w":{w_series:maximum-1},"kingslayer":{ks_series:1},"skull":{}}
	var pairs: Array = backend.call("restructure_pairs")
	check(pairs.any(func(value: Dictionary) -> bool: return int(value["next"]) == maximum),"event restructure can reach highest rarity even if normal pool disallows it")

## 无限付费抽奖每次重新确认；大奖三座实体台只允许领取一个。
func lottery_cases() -> void:
	state.reset_run()
	await enter("event_lottery")
	state.originium_ingots = 100
	approach("draw")
	press()
	check(state.originium_ingots == 100,"first E on lottery only shows cost")
	press()
	var key: String = str(controller.get("key"))
	var record: Dictionary = backend.call("state",key)
	check(int(record["draws"]) == 1 and state.originium_ingots < 100,"confirmed E spends coins and creates first draw")
	press()
	press()
	check(int(record["draws"]) == 1,"short animation blocks repeat purchase")
	controller.call("_process",0.7)
	# 首抽的随机奖品先在搜刮领走，未领取奖品会拦下继续投币。
	check((backend.call("draw",key,actor(),"empty") as Dictionary).is_empty() == bool(backend.call("has_unclaimed",key)),"unclaimed prize blocks next coin only while it waits in loot")
	claim_loot(key)
	## 首抽与探测投币都可能真的花掉一次（本局随机盐决定首抽是不是空罐头），基准取当前计数。
	var base_draws: int = int(record["draws"])
	for index: int in range(12):
		## 每次先领走上一抽，验证的是无限付费投币而不是上一抽运气。
		claim_loot(key)
		var draw: Dictionary = backend.call("draw",key,actor(),"empty")
		check(not draw.is_empty(),"unlimited repeated paid draw "+str(index))
		check(int(record["draws"]) == base_draws + index + 1,"each paid draw counts exactly once "+str(index))
	check(int(record["draws"]) == base_draws + 12,"no hidden draw-count cap")
	var before: int = state.originium_ingots
	var prize: Dictionary = backend.call("draw",key,actor(),"jackpot")
	check(str(prize.get("kind","")) == "jackpot" and state.originium_ingots == before-2,"jackpot also pays ordinary entry price")
	var jackpot: Dictionary = {}
	for item: Dictionary in rewards.items(key):
		if str(item["kind"]) == "effect" and not bool(item["claimed"]):
			jackpot = item
	var pending: Array = jackpot.get("options",[]).duplicate()
	check(pending.size() > 0 and pending.size() <= 3,"jackpot offers up to three legal effects")
	controller.call("_build")
	var stands: int = 0
	for row: Dictionary in controller.get("props"):
		stands += 1 if str(row["action"]).begins_with("claim:") else 0
	check(stands == 0 and (record["pending"] as Array).is_empty(),"jackpot choices live in loot, not on floor pedestals")
	check((backend.call("draw",key,actor(),"empty") as Dictionary).is_empty(),"unclaimed jackpot blocks further coin insertion")
	state.restore_room_checkpoint()
	check(rewards.items(key).back()["options"] == pending,"retry cannot reroll pending jackpot")
	check(rewards.claim_effect(key,str(jackpot["id"]),str(pending[0])),"loot claims exactly one jackpot effect")
	check(not rewards.claim_effect(key,str(jackpot["id"]),str(pending[0])),"same jackpot cannot grant a second effect")
	state.originium_ingots = 1
	before = int(record["draws"])
	check((backend.call("draw",key,actor(),"jackpot") as Dictionary).is_empty() and int(record["draws"]) == before,"insufficient money never consumes or rerolls")

## 找到正式路线中的争执房，保留真实种子和当前位置。
func route_to_dispute() -> Dictionary:
	for seed_value: int in range(256):
		var route: RefCounted = (load("res://scene/chapter4/chapter4_route.gd") as Script).new() as RefCounted
		route.call("start",seed_value)
		for step: int in range(7):
			var choices: Array = route.call("choices")
			if choices.is_empty():
				break
			var selected: String = str(choices[0]["id"])
			for option: Dictionary in choices:
				if str(option["id"]) == "event_dispute":
					selected = "event_dispute"
			if not route.call("choose",selected):
				break
			if selected == "event_dispute":
				return route.call("capture")
	return {}

## 真实输入进入高难图，当前槽位/检查点/下一槽保持正式路线含义。
func danger_cases() -> void:
	state.reset_run()
	var initial: Dictionary = route_to_dispute()
	check(not initial.is_empty(),"formal event route found")
	state.chapter4_route_state = initial
	await enter("event_dispute")
	check(not bool(room.get("standalone_preview")),"dispute scene recognizes actual route identity")
	var depth: int = int(initial["depth"])
	var next: Array = room.get("route").call("choices")
	approach("danger")
	press()
	check(str(room.get("room_id")) == "event_dispute","first E does not change map")
	press()
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(10):
		await process_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	check(str(room.get("descriptor")["tier"]) == "extreme","actual destination is high-difficulty authored map")
	check(int(room.get("route").get("depth")) == depth and (room.get("route").get("visited") as Array).size() == depth+1,"replacement consumes current event slot only")
	check((room.get("route").call("choices") as Array) == next,"next room choices are untouched")
	var id: String = str(room.get("room_id"))
	state.restore_room_checkpoint()
	var restored: RefCounted = (load("res://scene/chapter4/chapter4_route.gd") as Script).new() as RefCounted
	check(restored.call("restore",state.chapter4_route_state) and str(restored.call("current_room")["id"]) == id,"destination checkpoint retains replacement after retry")
	if room.get_node_or_null("Chapter4Event") != null:
		check(false,"high-difficulty map cannot keep event controller")

## 汇总全部真实交易与路线结果，退出前释放音频资源。
func _run() -> void:
	state = root.get_node("GameState")
	backend = load("res://scene/chapter4/chapter4_events.gd") as Script
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	await dispute_cases()
	await workshop_cases()
	await lottery_cases()
	await danger_cases()
	await live_walk_case()
	if is_instance_valid(current_scene):
		current_scene.queue_free()
	await process_frame
	state.reset_run()
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	print("CHAPTER4_EVENTS_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)

## 实际物理移动接近工作台，再由Input总线发送E，验证不是仅靠测试瞬移调用。
func live_walk_case() -> void:
	state.reset_run()
	await enter("event_workshop")
	var controlled: Node2D = actor()
	controlled.global_position = Vector2(144,86)
	var ui: Node = room.get_node("UI")
	ui.set_process(false)
	ui.emit_signal("level_intro_finished")
	room.process_mode = Node.PROCESS_MODE_INHERIT
	var before: float = controlled.global_position.x
	Input.action_press("move_left")
	for frame: int in range(60):
		await physics_frame
		if not (controller.call("interaction_target") as Dictionary).is_empty():
			break
	Input.action_release("move_left")
	check(controlled.global_position.x < before-20.0,"normal movement physically approaches event workbench")
	check(str(controller.call("interaction_target").get("action","")) == "wash_open","prop can be reached through authored floor and collisions")
	var event: InputEventKey = InputEventKey.new()
	event.keycode = KEY_E
	event.physical_keycode = KEY_E
	event.pressed = true
	root.push_input(event)
	await process_frame
	await process_frame
	var release: InputEventKey = event.duplicate() as InputEventKey
	release.pressed = false
	root.push_input(release)
	check(str(controller.get("display_mode")) == "wash","real E input reaches world object interaction")
	room.process_mode = Node.PROCESS_MODE_DISABLED
